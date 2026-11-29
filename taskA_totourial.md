# Task A Tutorial — Lab 4: Tổng quan và cách chạy

Tài liệu này là điểm bắt đầu cho người tiếp nhận workspace Lab 4. Mục tiêu là giúp kiểm tra môi trường, xác minh dữ liệu đầu vào và tạo các artifact nền trước khi thực hiện Task B, C và D.

> Tất cả lệnh bên dưới chạy bằng **PowerShell tại thư mục gốc của project**: `C:\lab4-bigdata`.

## 1. Tổng quan luồng công việc

Lab 4 được triển khai theo chuỗi phụ thuộc sau:

```text
Task A: chuẩn bị workspace + preflight dữ liệu
        ↓
Task B (T1): fit historical baseline
        ↓
Task C (T2): score event + evaluate + calibrate threshold
        ↓
Task D (T3/T4): semantic action key + human review + outbox/recovery
```

Task A không thay thế phần cài đặt của các task sau. Nó tạo nền tảng để các thành viên có cùng dữ liệu, schema và cách chạy.

| Task | Vai trò chính | Kết quả quan trọng |
|---|---|---|
| A | Chuẩn bị, xác minh input và handoff | `work/input_check.json`, `work/handoff.json`, `work/gold_context.json` |
| B / T1 | Tính baseline lịch sử cho 20 sensor | `work/baseline.json` |
| C / T2 | Chấm điểm event, đánh giá nhãn và chọn threshold | `work/validation_report.json`, `work/candidate_policy.json` |
| D / T3-T4 | Khóa policy, chống tạo ticket trùng, review và recovery | `work/sandbox/`, `evidence/taskD-local/` |

## 2. Chuẩn bị môi trường

Yêu cầu tối thiểu:

- Python `>= 3.11`.
- Có file `Lab4-Student-Starter.zip` tại thư mục gốc nếu workspace chưa có `tools/`, `schemas/` và `data/`.
- Không cần khởi động Spark, Docker hoặc Kubernetes cho các bước offline của A, B và C.

Kiểm tra vị trí hiện tại và Python:

```powershell
Get-Location
python --version
```

Nếu chưa có dữ liệu Starter, giải nén bằng script có sẵn:

```powershell
python setup_starter.py
```

Script này đưa các thư mục `tools/`, `schemas/`, `manifests/`, `data/` vào root và không ghi đè các file code đã có trong `templates/`.

Kiểm tra các file bắt buộc:

```powershell
Test-Path .\tools\run_lab.py
Test-Path .\schemas\decision_contract.json
Test-Path .\data\upstream\silver_lab3.jsonl
Test-Path .\data\upstream\gold_lab3.json
Test-Path .\manifests\inputs_convenience.json
```

Tất cả kết quả cần là `True`. Nếu có `False`, kiểm tra lại đang đứng ở project root và đã chạy `setup_starter.py`.

## 3. Các thư mục và file chính

```text
config/                 cấu hình local
data/                   dữ liệu event, label và dữ liệu upstream
evidence/               bằng chứng chạy kiểm thử/giao nhận
manifests/              manifest dùng để xác minh checksum input
schemas/                contract và schema của policy
src/                    action server, common utilities và runtime
templates/decision_impl.py
                        nơi triển khai các hàm của B, C và D
tests/                  public tests và test riêng của Task B
tools/run_lab.py        CLI cho preflight, baseline và calibrate
tools/init_sandbox.py   khởi tạo sandbox local sau khi policy được khóa
work/                   output sinh ra khi chạy; không xem là source code
```

Các hàm được hoàn thiện theo thứ tự:

1. Task B: `fit_baseline()`.
2. Task C: `score_event()` và `evaluate()`.
3. Task D: `make_action_key()` và các luồng review/dispatch/recovery.

## 4. Chạy Task A: preflight

Đây là bước bắt buộc trước khi sửa hoặc chạy các task sau:

```powershell
python tools/run_lab.py preflight --trusted-manifest manifests/inputs_convenience.json
```

Kết quả thành công:

```text
Inputs verified.
```

Xem các artifact được tạo:

```powershell
Get-Content .\work\input_check.json
Get-Content .\work\handoff.json
Get-Content .\work\gold_context.json
```

Các kiểm tra quan trọng:

- `input_check.json` có danh sách file đã verify, checksum manifest, số dòng Silver/Gold và mốc thời gian lịch sử.
- `handoff.json` cho biết mode upstream, số dòng Silver/Gold và cutoff dùng cho baseline.
- `gold_context.json` là ngữ cảnh Gold được xuất ra để đối chiếu trong Task B.

Với bộ Starter hiện tại, thường kỳ vọng `silver_rows = 9710`, `gold_rows = 20` và `handoff_mode = course-fallback`. Khi dữ liệu hoặc manifest thay đổi, ưu tiên giá trị thực tế từ artifact vừa sinh thay vì chép số từ tài liệu cũ.

## 5. Kiểm tra nhanh sau preflight

Chạy test riêng của Task B:

```powershell
python -m unittest discover -s tests -p 'test_task_b_baseline.py' -v
```

Chạy public tests:

```powershell
python -m unittest discover -s tests -p 'test_public.py' -v
```

Nếu B, C hoặc D chưa hoàn thành, public tests có thể còn lỗi `NotImplementedError`. Đó là trạng thái bình thường trong giai đoạn bàn giao từng task; không nên sửa code của task khác chỉ để ép test đi qua.

## 6. Chạy tiếp các task sau

### 6.1. Task B — baseline

Sau khi `fit_baseline()` đã được triển khai:

```powershell
python tools/run_lab.py baseline --trusted-manifest manifests/inputs_convenience.json
Get-Content .\work\baseline.json
```

Task B cần bàn giao cho C:

- `templates/decision_impl.py` có `fit_baseline()` đúng contract.
- `work/input_check.json`, `work/handoff.json` và `work/baseline.json`.
- Kết quả test Task B.

Không chạy `init_sandbox.py` chỉ với riêng baseline; cần chờ các hàm của C và D hoàn thiện.

### 6.2. Task C — calibrate

Sau khi đã có baseline và triển khai `score_event()`/`evaluate()`:

```powershell
python tools/run_lab.py calibrate `
  --trusted-manifest manifests/inputs_convenience.json `
  --team team-01
```

Kết quả chính:

- `work/validation_report.json`: kết quả của các threshold và comparator.
- `work/validation_predictions.json`: dự đoán theo threshold được chọn.
- `work/candidate_policy.json`: policy ứng viên kèm hash code/baseline/contract.

Sau khi policy được chấp nhận, phải **freeze** `templates/decision_impl.py`; mọi thay đổi sau đó làm mất tính hợp lệ của hash policy.

### 6.3. Task D — sandbox và recovery

Khởi tạo sandbox sau khi B và C đã PASS, policy đã được khóa:

```powershell
python tools/init_sandbox.py
```

Task D tiếp tục với action server và các governance tests. Xem chi tiết lệnh chạy ở `TaskD_Tutorial.md`. Kết quả local thường được lưu dưới `evidence/taskD-local/`.

## 7. Quy tắc làm việc và bàn giao

- Luôn chạy lệnh từ project root.
- Chạy `preflight` lại sau khi thay đổi input, manifest hoặc upstream handoff.
- Không sửa trực tiếp các file sinh trong `work/` để tạo bằng chứng giả; hãy chạy lại CLI.
- Không dùng dữ liệu test label để tùy chỉnh logic hoặc threshold.
- Giữ lại command, output và hash code dùng trong lần chạy.
- Không commit token, credential hoặc file bí mật trong `work/sandbox/tokens/`.
- Khi nhận task mới, đọc artifact của task trước rồi mới chạy bước tiếp theo.

Một mẫu bàn giao ngắn:

```text
Task đã hoàn thành: A/B/C/D
Code chính: <file và hàm đã sửa>
Lệnh đã chạy: <command>
Test: <x/y PASS>
Artifact: <các file work/evidence>
Hash/policy: <nếu có>
Vấn đề còn lại: <nếu có>
```

## 8. Xử lý lỗi thường gặp

| Hiện tượng | Cách kiểm tra |
|---|---|
| `tools/run_lab.py` không tồn tại | Đứng sai thư mục hoặc chưa chạy `python setup_starter.py` |
| Không có `work/input_check.json` | Chạy lại `preflight` và kiểm tra command có báo `Inputs verified.` |
| Checksum không khớp | Không tự sửa manifest; kiểm tra file Starter và nguồn dữ liệu |
| Không có `baseline.json` | Chạy `baseline` sau khi `fit_baseline()` đã hoàn thiện |
| Public test lỗi `NotImplementedError` | Xác định lỗi thuộc B, C hay D; chỉ sửa phần thuộc task hiện tại |
| Kết quả khác tài liệu mẫu | Đối chiếu artifact và dataset thực tế trước; tài liệu mẫu không thay thế bằng chứng chạy mới |

## 9. Checklist trước khi chuyển cho người tiếp theo

- [ ] Đang ở đúng project root.
- [ ] Python đạt phiên bản tối thiểu.
- [ ] Các file Starter bắt buộc tồn tại.
- [ ] Preflight báo `Inputs verified.`.
- [ ] Đã lưu `work/input_check.json` và `work/handoff.json`.
- [ ] Đã chạy test thuộc phạm vi task hiện tại.
- [ ] Đã ghi rõ artifact, command và vấn đề còn lại.
- [ ] Không đưa credential/token vào commit hoặc báo cáo.
