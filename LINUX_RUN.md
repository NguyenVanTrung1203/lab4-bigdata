# 🐧 Chạy Lab 4 từ đầu đến cuối trên Linux / WSL

Tài liệu này dùng cho **lần chạy cuối có Spark**. Mọi lệnh gõ trong terminal **bash** (WSL Ubuntu), không phải PowerShell.

## 1. Cài đặt một lần

### 1.1. Vào đúng môi trường

Mở **Ubuntu** (WSL) từ Start menu. Dấu nhắc phải có dạng `ten@MAY:~$`. Nếu bạn thấy `PS D:\...>` thì đó là PowerShell, chưa phải Linux.

Làm việc trong thư mục nhà `~`, **không** làm trong `/mnt/d/...` (ổ D của Windows). Spark ghi checkpoint trên `/mnt/d` rất chậm và hay lỗi quyền.

### 1.2. Java 17 + Python venv

```bash
sudo apt update
sudo apt install -y openjdk-17-jdk python3-venv python3-pip git
java -version          # phải là 17.x
python3 --version      # cần >= 3.10
```

### 1.3. Lấy code

```bash
cd ~
git clone https://github.com/NguyenVanTrung1203/lab4-bigdata.git   # nếu đã có thì: cd ~/lab4-bigdata && git pull
cd ~/lab4-bigdata
```

Nếu `git pull` báo *"Your local changes ... would be overwritten"* và bạn không cần các thay đổi đó:

```bash
git stash push -m "wsl-backup" && git pull
```

### 1.4. Tạo venv và cài PySpark

```bash
cd ~/lab4-bigdata
python3 -m venv .venv
source .venv/bin/activate          # mỗi lần mở terminal mới phải chạy lại dòng này
pip install --upgrade pip
pip install pyspark==4.0.1
python -c "import pyspark; print(pyspark.__version__)"    # phải in 4.0.1
```

Khi venv đang bật, dấu nhắc có `(.venv)` ở đầu.

### 1.5. Các lỗi cài đặt hay gặp

| Lỗi | Nguyên nhân | Cách sửa |
|---|---|---|
| `error: externally-managed-environment` | Gọi `pip install` ngoài venv (Ubuntu 23.04+) | Chạy `source .venv/bin/activate` rồi cài lại |
| `No module named 'pyspark'` | Quên bật venv, hoặc gõ `python3` của hệ thống | `source .venv/bin/activate` |
| `JAVA_GATEWAY_EXITED` / `Java gateway process exited` | Chưa có Java hoặc Java < 17 | `sudo apt install -y openjdk-17-jdk`; nếu có nhiều bản: `sudo update-alternatives --config java` chọn 17 |
| `UnsupportedClassVersionError` | Java 8/11 | Như trên, chọn Java 17 |
| `UnsupportedOperationException: getSubject is not supported` | Java quá mới (23/24/25) | `sudo apt install -y openjdk-17-jdk`; `run_linux.sh` tự chọn Java 17. Chạy tay: `export JAVA_HOME=$(ls -d /usr/lib/jvm/java-17-openjdk-*) && export PATH=$JAVA_HOME/bin:$PATH` |
| Spark lỗi khi dùng Python 3.14 | PySpark 4.0.1 hỗ trợ Python 3.9–3.13 | Tạo venv bằng `python3.12` hoặc `python3.13` nếu có |
| `ensurepip is not available` khi tạo venv | Thiếu gói venv | `sudo apt install -y python3-venv` (hoặc `python3.12-venv` theo đúng phiên bản) |
| `input mismatch: data/...csv` | Ký tự xuống dòng của CSV khác manifest | Script ở bước 2 tự sửa; chạy tay thì xem mục 3 |
| `Address already in use` (port 8765) | Server cũ còn chạy | `pkill -f action_server.py` |
| Spark báo `Cannot assign requested address` | Hostname WSL không phân giải | `export SPARK_LOCAL_IP=127.0.0.1` rồi chạy lại |

## 2. Chạy toàn bộ bằng một lệnh

```bash
cd ~/lab4-bigdata
source .venv/bin/activate
bash run_linux.sh team-01          # thay team-01 bằng tên nhóm Portal cấp
```

Script `run_linux.sh` làm lần lượt:

| # | Việc | Kỳ vọng |
|---|---|---|
| 0 | Kiểm tra Python, Java ≥ 17, PySpark 4.0.1, port 8765 trống | dừng sớm nếu thiếu, kèm cách sửa |
| 1 | Đồng bộ xuống dòng 15 file input với manifest (CSV = CRLF, JSON = LF) | `đã sửa N file` |
| 2 | Hỏi rồi xoá `work/` cũ | chạy mới hoàn toàn |
| 3 | Unit test, preflight, baseline, calibrate, init_sandbox | 29 test OK, `Inputs verified.`, ngưỡng 1.50 |
| 4 | Bật Action Server chạy nền (log ở `/tmp/lab4_server.log`, ngoài `work/`) | |
| 5 | Spark first / restart / replay | `600/0`, `0/0`, `0/600` |
| 6 | G01–G06 bằng đúng token từng vai | 401 / 403 / 403 / 409 / 400 / 409 |
| 7 | G07 dispatch trước duyệt, snapshot `pre_review` | `delivered: 0` |
| 8 | G08: reviewer duyệt 3 ALERT điểm cao nhất, từ chối 2 ALERT sát ngưỡng, mỗi record một lý do riêng | 3 APPROVED, 2 REJECTED |
| 9 | G09–G11: pause → blocked → resume → lỗi 503 → recovered → repeated | 409, 503, `delivered=3 dedup=1`, `delivered=0` |
| 10 | Snapshot + anchor **sau cùng**, rồi tắt server | |
| 11 | G12 audit_challenge + dashboard | `Four audit cases passed.` |
| 12 | Tự kiểm tra mọi KPI, in bảng `[OK]/[SAI]` | `TẤT CẢ ĐẠT` |
| 13 | `pack_submission.py` | tạo `Lab4_Submission_team-01.zip` |

Lệnh `blocked` (409) và `failure` (503) **cố ý bị từ chối**. Dòng `(409 là ĐÚNG ...)` / `(503 là ĐÚNG ...)` là bình thường.

Bước 8 sinh lý do từ dữ liệu thật của từng record (sensor, nhiệt độ, score, độ trễ, dòng nguồn). D nên đọc lại `work/review_01..05.json`
để có thể giải thích khi demo.

Nếu script dừng giữa chừng, đọc dòng `LỖI:` cuối cùng, sửa nguyên nhân, rồi **chạy lại cả script**. Script sẽ hỏi xoá `work/`,
trả lời `y`. Không ghép nửa kết quả cũ với nửa kết quả mới.

## 3. Nếu muốn chạy tay từng bước

Bật venv, rồi:

```bash
tok() { tr -d '[:space:]' < "work/sandbox/tokens/$1.token"; }
M=manifests/inputs_convenience.json

python -m unittest discover -s tests
python tools/run_lab.py preflight --trusted-manifest $M
python tools/run_lab.py baseline  --trusted-manifest $M
python tools/run_lab.py calibrate --trusted-manifest $M --team team-01
python tools/init_sandbox.py
```

Nếu `preflight` báo `input mismatch` ở file `.csv`, đổi CSV sang CRLF:

```bash
python - <<'EOF'
import json, pathlib
for e in json.load(open("manifests/inputs_convenience.json"))["files"]:
    if e["path"].endswith(".csv"):
        p = pathlib.Path(e["path"]); b = p.read_bytes().replace(b"\r\n", b"\n")
        p.write_bytes(b.replace(b"\n", b"\r\n"))
EOF
```

**Terminal 2** (để chạy suốt):

```bash
cd ~/lab4-bigdata && source .venv/bin/activate
python src/action_server.py --config work/sandbox/service_config.json --state work/sandbox/databases --port 8765
```

**Terminal 1**:

```bash
export LAB4_PRODUCER_TOKEN="$(tok producer)"
python tools/stream_decisions.py --mode spark --trusted-manifest $M --checkpoint work/checkpoint-1 --label first
python tools/stream_decisions.py --mode spark --trusted-manifest $M --checkpoint work/checkpoint-1 --label restart
python tools/stream_decisions.py --mode spark --trusted-manifest $M --checkpoint work/checkpoint-2 --label replay

LAB4_TOKEN="$(tok analyst)"  python tools/probe_governance.py bad-token       --out work/G01.json
LAB4_TOKEN="$(tok analyst)"  python tools/probe_governance.py viewer-review   --out work/G02.json
LAB4_TOKEN="$(tok producer)" python tools/probe_governance.py self-review     --out work/G03.json
LAB4_TOKEN="$(tok producer)" python tools/probe_governance.py changed-payload --out work/G04.json
LAB4_TOKEN="$(tok reviewer)" python tools/probe_governance.py short-reason    --out work/G05.json
LAB4_TOKEN="$(tok reviewer)" python tools/probe_governance.py nonalert-review --out work/G06.json

LAB4_TOKEN="$(tok operator)" python tools/action_client.py dispatch --out work/before_approval.json
LAB4_TOKEN="$(tok reviewer)" python tools/action_client.py snapshot --out work/pre_review.json
```

Xem các ALERT đang chờ duyệt:

```bash
python - <<'EOF'
import json
for d in json.load(open("work/pre_review.json"))["result"]["decisions"]:
    p = d["payload"]
    if d["status"] == "PENDING" and p["route"] == "ALERT":
        e = p["event"]; print(d["id"], e["record_id"], e["sensor_id"], e["temperature_c"], p["score"])
EOF
```

Duyệt 5 cái (3 `yes`, 2 `no`, lý do riêng ≥ 8 ký tự), đổi `review_01` → `05`:

```bash
LAB4_TOKEN="$(tok reviewer)" python tools/action_client.py review \
  --decision-id "<id>" --approve yes --reason "<lý do cụ thể cho record này>" --out work/review_01.json
```

Khôi phục, rồi audit:

```bash
export LAB4_TOKEN="$(tok operator)"
python tools/action_client.py pause    --out work/paused.json
python tools/action_client.py dispatch --out work/blocked.json                      # 409 là đúng
python tools/action_client.py resume   --out work/resumed.json
python tools/action_client.py dispatch --fail-after-effect --out work/failure.json  # 503 là đúng
python tools/action_client.py dispatch --out work/recovered.json                    # delivered=3 dedup=1
python tools/action_client.py dispatch --out work/repeated.json                     # delivered=0
python tools/action_client.py snapshot --out work/final_snapshot.json               # 2 lệnh này SAU CÙNG
python tools/action_client.py anchor   --out work/ta_anchor.json
unset LAB4_TOKEN
```

Tắt server (Ctrl+C ở Terminal 2), rồi:

```bash
python tools/audit_challenge.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
python tools/build_dashboard.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
python tools/pack_submission.py --team team-01
```

## 4. Sau khi chạy xong

1. Điền `templates/governance_tests.csv` (12 dòng, `evidence_path` trỏ `work/...`), `templates/contributions.csv` (5 dòng), `templates/report.md`.
2. Chạy lại `python tools/pack_submission.py --team team-01` cho đến khi thấy `All automated pre-submission KPI checks PASSED!`.
3. Kiểm tra zip không lộ token:

```bash
unzip -l Lab4_Submission_team-01.zip | grep -Ei 'token|sqlite|checkpoint'     # phải không in gì
```

4. Copy zip sang Windows để upload Portal: `cp Lab4_Submission_team-01.zip /mnt/c/Users/<tên>/Desktop/`.

Các bước nộp còn lại xem [SUBMISSION.md](SUBMISSION.md).
