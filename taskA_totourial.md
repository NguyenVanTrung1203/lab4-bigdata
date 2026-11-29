# Task A Tutorial - Lab 4: Producer, Spark Streaming và bàn giao

Tài liệu này là hướng dẫn chạy lại phần việc của Member A và là tài liệu bàn giao cho các task tiếp theo.

Tất cả lệnh dưới đây chạy bằng **PowerShell tại project root**:

```powershell
Set-Location C:\lab4-bigdata
```

## 1. Phạm vi chính thức của Task A - Producer

Theo bảng phân vai của đề bài, Task A là vai trò **Producer** và có đúng bốn nhiệm vụ chính:

| Nhiệm vụ của A | Kết quả cần có |
|---|---|
| Chạy `preflight` | Input được xác minh, có `work/input_check.json` và `work/handoff.json` |
| Bật Action Server | Server lắng nghe ở `http://127.0.0.1:8765` |
| Chạy 3 lần Spark Structured Streaming (T3) | `first`, `restart`, `replay` chứng minh checkpoint và idempotency |
| Chạy probe G03 và G04 | G03 trả `403`, G04 trả `409`, cả hai có `passed: true` |

Câu hỏi bảo vệ của A:

> Vì sao checkpoint của Spark không đủ để chặn phiếu trùng ở hệ thống bên ngoài?

B và C không phải phần code mà A phải viết. Tuy nhiên A phải sử dụng artifact do B/C tạo ra: baseline, candidate policy và lock receipt. Dưới đây là toàn bộ pipeline để người tiếp theo biết điều kiện đầu vào và thứ tự chạy.

## 1.1. Task A nằm ở đâu trong toàn bộ Lab 4?

Thứ tự phụ thuộc của toàn hệ thống là:

```text
A - Chuẩn bị input và handoff
        |
        v
B/T1 - Tạo baseline từ Silver
        |
        v
C/T2 - Chấm điểm, đánh giá và chọn threshold
        |
        v
Khóa policy bằng init_sandbox.py
        |
        v
A - Chạy Spark Streaming trên Test data
        |
        v
D/T4 - Human review, dispatch và recovery
        |
        v
E/T5 - Audit chain và dashboard
```

### Vai trò của từng task

| Phần | Việc chính | Đầu ra người sau cần dùng |
|---|---|---|
| A - Preflight / Preparation | Kiểm tra Starter, checksum và upstream handoff | `work/input_check.json`, `work/handoff.json`, `work/gold_context.json` |
| B/T1 - Baseline | Tính trạng thái bình thường cho 20 sensor | `work/baseline.json` |
| C/T2 - Evaluation | Tính score, đánh giá 600 validation rows, chọn policy | `work/validation_report.json`, `work/candidate_policy.json` |
| A - Producer/T3 | Chạy Spark 3 lần và kiểm tra G03/G04 | `work/stream_run_*.json`, `work/G03.json`, `work/G04.json` |
| D/T4 - Reviewer/Operator | Duyệt ALERT, dispatch và recovery sau lỗi | `work/review_*.json`, `work/recovered.json`, `work/repeated.json` |
| E/T5 - Analyst/Auditor | Kiểm tra audit chain và tạo dashboard | `work/audit_challenge.json`, `work/dashboard.html` |

Task A không tự chọn lại threshold. A sử dụng policy đã được Task C chọn và khóa.

## 2. Các file quan trọng

```text
data/upstream/silver_lab3.jsonl
    9.710 dòng lịch sử, dùng để tạo baseline ở B/T1

data/events/validation.csv
data/labels/validation_labels.csv
    600 dòng có nhãn, dùng để chọn threshold ở C/T2

data/events/test/part-*.csv
    600 dòng Test, dùng để chạy Spark ở A/T3

schemas/decision_contract.json
    Các luật và hằng số cố định của hệ thống

templates/decision_impl.py
    Code của fit_baseline, score_event, evaluate và make_action_key

tools/run_lab.py
    Chạy preflight, baseline và calibrate

tools/init_sandbox.py
    Khóa policy và tạo sandbox local

tools/stream_decisions.py
    Chạy Spark Structured Streaming

src/action_server.py
    HTTP server nhận và lưu decisions

work/
    Artifact sinh ra trong quá trình chạy; không commit thư mục này
```

## 3. Chuẩn bị workspace

Kiểm tra Python và project root:

```powershell
Get-Location
python --version
```

Python cần từ `3.11` trở lên.

Nếu project chưa có Starter, đặt `Lab4-Student-Starter.zip` tại root rồi chạy:

```powershell
python setup_starter.py
```

Kiểm tra các file bắt buộc:

```powershell
Test-Path .\tools\run_lab.py
Test-Path .\tools\stream_decisions.py
Test-Path .\src\action_server.py
Test-Path .\schemas\decision_contract.json
Test-Path .\manifests\inputs_convenience.json
Test-Path .\data\upstream\silver_lab3.jsonl
Test-Path .\data\events\test
```

Tất cả phải trả về `True`.

## 4. Cấu hình Spark trên Windows

PySpark 4.0.1 của workspace sử dụng Hadoop 3.4.1. Windows cần `winutils.exe`, `hadoop.dll` và `hdfs.dll`.

Gói native đã được đặt ở:

```text
.hadoop/package/hadoop-3.4.1/bin/
```

Trong **mỗi PowerShell chạy Spark**, thiết lập lại biến môi trường:

```powershell
$env:HADOOP_HOME = `
  (Resolve-Path .\.hadoop\package\hadoop-3.4.1).Path

$env:Path = "$env:HADOOP_HOME\bin;$env:Path"
$env:PYSPARK_PYTHON = "python"
$env:PYSPARK_DRIVER_PYTHON = "python"
```

Kiểm tra:

```powershell
Test-Path "$env:HADOOP_HOME\bin\winutils.exe"
Get-Command winutils.exe
```

Kết quả cần là `True` và hiển thị đúng `winutils.exe`.

Nếu workspace mới không có `.hadoop`, cần lấy lại gói Hadoop 3.4.1 native từ release đã dùng cho workspace này, rồi đặt đúng cấu trúc `hadoop-3.4.1/bin/`.

## 5. Chuẩn bị input và policy

### 5.1. Preflight

```powershell
python tools/run_lab.py preflight `
  --trusted-manifest manifests/inputs_convenience.json
```

Kết quả cần có:

```text
Inputs verified.
```

Artifact cần bàn giao:

```powershell
Get-Content .\work\input_check.json
Get-Content .\work\handoff.json
Get-Content .\work\gold_context.json
```

Giá trị tham khảo của bộ Starter:

```text
silver_rows = 9710
gold_rows = 20
handoff_mode = course-fallback
fit_cutoff_utc = 2026-02-09T00:00:00Z
```

### 5.2. Kiểm tra và tạo baseline

```powershell
python -m unittest discover -s tests -p 'test_task_b_baseline.py' -v
```

Kỳ vọng:

```text
Ran 9 tests
OK
```

Tạo baseline:

```powershell
python tools/run_lab.py baseline `
  --trusted-manifest manifests/inputs_convenience.json
```

Kiểm tra:

```powershell
Get-Content .\work\baseline.json
```

Kỳ vọng:

```text
20 sensor
Tổng n = 9710
S01 n = 486
```

### 5.3. Calibrate và chọn policy

Sau khi B và C đã hoàn thiện:

```powershell
python -m unittest discover -s tests -p 'test_public.py' -v
```

Kỳ vọng là `8/8`.

Chạy calibrate:

```powershell
python tools/run_lab.py calibrate `
  --trusted-manifest manifests/inputs_convenience.json `
  --team team-01
```

Kết quả tham khảo:

```text
selected threshold = 1.50
cost_units = 804
```

Các artifact:

```text
work/validation_report.json
work/validation_predictions.json
work/candidate_policy.json
```

### 5.4. Khóa policy

```powershell
python tools/init_sandbox.py
```

Lệnh này tạo:

```text
work/lock_receipt.json
work/sandbox/service_config.json
work/sandbox/tokens/
work/sandbox/databases/
```

Sau bước này không sửa `templates/decision_impl.py`. Nếu sửa code sau khi khóa, phải chạy lại `calibrate` và tạo lại sandbox bằng `--reset`.

## 6. Chạy Action Server

Mở **PowerShell thứ nhất** và giữ cửa sổ này chạy:

```powershell
python src/action_server.py `
  --config work/sandbox/service_config.json `
  --state work/sandbox/databases `
  --port 8765
```

Kết quả cần có:

```text
Sandbox Action Server listening on http://127.0.0.1:8765
```

Kiểm tra từ PowerShell thứ hai:

```powershell
Test-NetConnection 127.0.0.1 -Port 8765
```

`TcpTestSucceeded` phải là `True`.

Không đóng Action Server trong khi chạy các lệnh Spark, G03 hoặc G04.

## 7. Chạy Spark Structured Streaming - T3

Mở **PowerShell thứ hai**. Thiết lập token Producer trong đúng cửa sổ này:

```powershell
$env:LAB4_PRODUCER_TOKEN = `
  (Get-Content .\work\sandbox\tokens\producer.token).Trim()
```

### 7.1. Lần đầu - first

```powershell
python tools/stream_decisions.py `
  --mode spark `
  --trusted-manifest manifests/inputs_convenience.json `
  --checkpoint work/checkpoint-1 `
  --label first
```

Kỳ vọng:

```text
first new=600 replay=0
```

Spark tự tạo `work/checkpoint-1`. Không tự tạo hoặc xóa thư mục này.

### 7.2. Chạy lại - restart

Giữ nguyên `checkpoint-1` và chạy:

```powershell
python tools/stream_decisions.py `
  --mode spark `
  --trusted-manifest manifests/inputs_convenience.json `
  --checkpoint work/checkpoint-1 `
  --label restart
```

Kỳ vọng:

```text
restart new=0 replay=0
```

Checkpoint giúp Spark nhớ rằng các file đã được đọc.

### 7.3. Replay bằng checkpoint mới

```powershell
python tools/stream_decisions.py `
  --mode spark `
  --trusted-manifest manifests/inputs_convenience.json `
  --checkpoint work/checkpoint-2 `
  --label replay
```

Kỳ vọng:

```text
replay new=0 replay=600
```

Spark đọc lại 600 dòng vì `checkpoint-2` mới, nhưng Action Server không tạo decision trùng vì `action_key` vẫn giống lần đầu.

### Checkpoint và action key khác nhau thế nào?

```text
Checkpoint  = Spark nhớ file/batch đã đọc
action_key  = Action Server nhận diện cùng một sự kiện
```

Nếu checkpoint bị mất, Spark có thể đọc lại dữ liệu. `action_key` mới là lớp bảo vệ cuối cùng để không tạo quyết định/ticket trùng ở hệ thống bên ngoài.

## 8. Chạy G03 và G04 - T4 phần của A

Token của Member A là `producer.token`. Token này có các role `producer`, `reviewer` và `reader`, nên dùng được cho hai probe dưới đây.

```powershell
$env:LAB4_TOKEN = `
  (Get-Content .\work\sandbox\tokens\producer.token).Trim()
```

### G03 - self-review

Kiểm tra người tạo proposal không được tự duyệt:

```powershell
python tools/probe_governance.py self-review `
  --out work/G03.json
```

Kết quả cần có:

```text
self-review 403
```

### G04 - changed-payload

Kiểm tra payload bị sửa sau policy lock:

```powershell
python tools/probe_governance.py changed-payload `
  --out work/G04.json
```

Kết quả cần có:

```text
changed-payload 409
```

Kiểm tra evidence:

```powershell
Get-Content .\work\G03.json
Get-Content .\work\G04.json
```

Mỗi file cần có:

```json
"passed": true
```

## 9. Evidence cần bàn giao

Các file quan trọng cho người làm D/E:

```text
work/input_check.json
work/handoff.json
work/gold_context.json
work/baseline.json
work/validation_report.json
work/candidate_policy.json
work/lock_receipt.json

work/stream_run_first.json
work/stream_run_restart.json
work/stream_run_replay.json
work/stream_progress_first.json
work/stream_progress_restart.json
work/stream_progress_replay.json

work/G03.json
work/G04.json
```

Kiểm tra nhanh:

```powershell
Get-ChildItem .\work -Filter 'stream_*.json'
Get-ChildItem .\work -Filter 'G0[34].json'
```

Nếu dùng PySpark 4.0.1 và gặp lỗi `not JSON serializable` khi ghi `stream_progress_*.json`, phần ghi progress trong `tools/stream_decisions.py` cần chuyển mỗi `StreamingQueryProgress` qua JSON:

```python
progress = [json.loads(item.json) for item in query.recentProgress]
write_json(work_dir / f"stream_progress_{args.label}.json", progress)
```

Lỗi này xảy ra ở bước ghi evidence sau khi Spark đã xử lý dữ liệu; không được dùng nó làm lý do chạy lại `first` nếu database đã có 600 decisions. Trước khi chạy lại, kiểm tra số decisions và checkpoint.

## 10. Bàn giao cho Task D và E

### Bàn giao cho D

Người làm D cần biết:

- Action Server đang chạy ở `http://127.0.0.1:8765`.
- Policy đã khóa trong `work/lock_receipt.json`.
- Có 600 decisions trong sandbox.
- A đã kiểm tra G03/G04.
- D tiếp tục với `reviewer.token`, `operator.token` và các G05-G11.
- Không chạy lại `init_sandbox.py --reset` nếu không có yêu cầu rõ ràng vì sẽ xóa sandbox local.

Tài liệu tiếp theo:

```text
TaskD_Tutorial.md
```

### Bàn giao cho E

Sau khi D hoàn thành review, dispatch và recovery, E dùng snapshot cuối để:

- Kiểm tra hash chain và anchor.
- Chạy audit challenge.
- Tạo dashboard.

Không commit các file sau:

```text
work/sandbox/tokens/
work/sandbox/databases/
work/checkpoint-*/
```

Đây là credential, SQLite state và runtime checkpoint local.

## 11. Các lỗi thường gặp

| Lỗi | Nguyên nhân và cách xử lý |
|---|---|
| `tools/run_lab.py not found` | Đang đứng sai thư mục hoặc chưa chạy `setup_starter.py`. |
| `HADOOP_HOME ... unset` | Thiết lập lại `HADOOP_HOME` trong đúng PowerShell chạy Spark. |
| `NativeIO$Windows.access0` | Windows chưa nhận `winutils.exe`/native Hadoop binaries. |
| `KeyError: LAB4_PRODUCER_TOKEN` | Thiết lập lại token trong đúng PowerShell chạy Spark. |
| `KeyError: LAB4_TOKEN` | Thiết lập token Producer/Reviewer cho governance probe. |
| `Connection refused` | Action Server chưa chạy hoặc sai port. |
| `process ... terminated` sau khi có prompt | Thường là Spark đã đóng các process con; kiểm tra checkpoint, database và output trước khi kết luận lỗi. |
| `not JSON serializable` | PySpark 4 trả về progress object có UUID; chuyển `item.json` thành dict trước khi ghi JSON. |
| Muốn chạy `restart` | Không xóa `work/checkpoint-1`. |
| Muốn chạy `replay` | Dùng checkpoint mới, ví dụ `work/checkpoint-2`. |

## 12. Checklist bàn giao Task A

- [ ] Đang ở project root và Python đạt yêu cầu.
- [ ] Starter files tồn tại.
- [ ] `preflight` báo `Inputs verified.`.
- [ ] Task B tests đạt `9/9`.
- [ ] Public tests đạt `8/8` trước khi khóa policy.
- [ ] `calibrate` chọn threshold `1.50`, `cost_units = 804`.
- [ ] `lock_receipt.json` tồn tại và hash code khớp policy.
- [ ] Action Server đang chạy ở port `8765`.
- [ ] Spark `first`: `new=600 replay=0`.
- [ ] Spark `restart`: `new=0 replay=0`.
- [ ] Spark `replay`: `new=0 replay=600`.
- [ ] G03: HTTP `403`, `passed=true`.
- [ ] G04: HTTP `409`, `passed=true`.
- [ ] Đã lưu các file `stream_run_*`, `stream_progress_*`, `G03.json`, `G04.json`.
- [ ] Không commit token, SQLite hoặc checkpoint.

## 13. Mẫu handoff ngắn

```text
Task A/T3: PASS

Policy:
- threshold: 1.50
- cost_units: 804

Spark:
- first: new=600, replay=0
- restart: new=0, replay=0
- replay: new=0, replay=600

Governance:
- G03 self-review: HTTP 403, passed=true
- G04 changed-payload: HTTP 409, passed=true

Artifacts:
- work/stream_run_first.json
- work/stream_run_restart.json
- work/stream_run_replay.json
- work/stream_progress_first.json
- work/stream_progress_restart.json
- work/stream_progress_replay.json
- work/G03.json
- work/G04.json

Next owner:
- D tiếp tục G05-G11 với reviewer/operator token.
- E tiếp tục audit chain và dashboard sau khi D hoàn thành.

Lưu ý:
- Không commit token, SQLite hoặc checkpoint.
```
