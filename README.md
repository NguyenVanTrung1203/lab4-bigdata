# 🛡️ Lab 4 — Decision Support & Data-Driven Action

Hệ thống ra quyết định vận hành cho 20 cảm biến nhiệt độ: chấm điểm bất thường minh bạch, duyệt độc lập
trước khi tạo ticket `INSPECT_SENSOR` trong sandbox, chống trùng side effect khi retry, và kiểm toán
chống sửa log bằng hash chain SHA-256.

`Python 3.11+` `PySpark 4.0.1` `Structured Streaming` `SQLite` `HTTP Action Server` `SHA-256 Hash Chain` `OpenLineage`

---

## 1. 📖 Giới thiệu (Introduction)

Tiếp nối Silver/Gold Lakehouse của Lab 3 (20 cảm biến **S01–S20**, 4 khu `zone-1..zone-4`), Lab 4 chuyển từ
phân tích thụ động sang **hệ thống hành động có kiểm soát**, chạy hoàn toàn local trong sandbox.

**Các tính năng cốt lõi:**

- **Baseline thống kê bền vững:** Median / MAD bằng `Decimal`, có cutoff hai mốc thời gian
  (`event_time_utc` **và** `ingest_time_utc` < `2026-02-09T00:00:00Z`) để không rò rỉ dữ liệu tương lai.
- **Chấm điểm và định tuyến:** robust z-score hai phía, route `ALERT / NORMAL / HOLD`. Dữ liệu trễ hơn 900 giây,
  không hợp lệ hoặc thiếu baseline được giữ lại (HOLD), không tự hành động.
- **Chọn ngưỡng theo chi phí:** so sánh 5 ngưỡng + 2 phương án đối chứng trên Validation bằng `cost_units`.
  Phân biệt Eligible Recall và End-to-End Recall.
- **Hành động idempotent:** Semantic Action Key + Transactional Outbox + Idempotent Receiver trên **hai DB tách biệt**.
  Replay hay ACK lỗi (HTTP 503) đều không tạo ticket trùng.
- **Quản trị:** RBAC, tách quyền (người đề xuất ≠ người duyệt), lý do duyệt ≥ 8 ký tự, pause/resume.
- **Kiểm toán:** hash chain SHA-256 đối chiếu với Anchor độc lập; dashboard HTML 6 phần + cặp sự kiện OpenLineage.

> **Ranh giới sandbox:** không kết nối cảm biến thật, không gửi email, không gọi webhook bên ngoài.

---

## 2. 🏛️ Kiến trúc (Architecture)

Luồng dữ liệu:

```text
[Lab 3 Silver 9.710 dòng] ──► fit_baseline (T1) ──► baseline.json
                                                      │
[validation.csv 600 dòng + labels] ──► score_event + evaluate ──► calibrate (T2)
                                                      │            └─► candidate_policy.json (ngưỡng đã khóa)
                                                      ▼
[test/part-000..002.csv] ──► Spark Structured Streaming (foreachBatch + checkpoint) (T3)
                                │  make_action_key()  →  POST /proposals  (producer.token)
                                ▼
                    ┌────────── Action Server :8765 ──────────┐
                    │  control.sqlite                          │
                    │   ├─ decisions  (600, khóa = action_key) │
                    │   ├─ outbox     (APPROVED + PENDING      │
                    │   │              trong cùng 1 transaction)│
                    │   └─ audit      (hash chain SHA-256)     │
                    │            │  dispatch (operator.token)  │
                    │            ▼                             │
                    │  receiver.sqlite                         │
                    │   └─ tickets (id = action_key → dedup)   │
                    └──────────────────────────────────────────┘
                        ▲ review (reviewer.token, T4)      │ snapshot + anchor
                        │                                  ▼
                 Member D duyệt 3 / từ chối 2     verify_audit + dashboard + OpenLineage (T5)
```

| Thành phần | Vai trò |
|---|---|
| `templates/decision_impl.py` | 4 hàm chấm điểm: `fit_baseline`, `score_event`, `evaluate`, `make_action_key`. **Đóng băng** sau `init_sandbox.py` |
| `templates/audit_impl.py` | `verify_audit(events, anchor)`, kiểm tra hash chain |
| `src/action_server.py`, `src/action_core.py` | HTTP Action Server, RBAC, outbox, receiver, audit log |
| `tools/*.py` | CLI: `run_lab`, `init_sandbox`, `stream_decisions`, `action_client`, `probe_governance`, `audit_challenge`, `build_dashboard`, `pack_submission` |
| `schemas/decision_contract.json` | Hằng số bắt buộc (read-only): cutoff, floor 0.50, late 900 s, khoảng [-30, 60], trọng số cost |

---

## 3. ⚙️ Yêu cầu hệ thống (Prerequisites)

- **Python 3.11+**. 5 hàm được chấm chỉ dùng thư viện chuẩn (`decimal`, `hashlib`, `json`).
- **Java 17/21 + PySpark 4.0.1** (như Lab 3) cho T3 `--mode spark`.
  Không có Spark thì chỉ được dùng `--mode python` để debug; **evidence chính thức phải là Spark**.
- File `Lab4-Student-Starter.zip` của giảng viên (chứa `tools/`, `src/`, `schemas/`, `manifests/`, `data/`).

```powershell
pip install -r requirements.txt
```

---

## 4. 🚀 Hướng dẫn cài đặt và chạy (Installation & Run)

> Lệnh viết cho PowerShell. Với Bash, đổi `$env:X = ...` thành `export X=...`.

### Bước 1: Clone và giải nén Starter

```powershell
git clone https://github.com/NguyenVanTrung1203/lab4-bigdata.git
cd lab4-bigdata
# copy Lab4-Student-Starter.zip vào thư mục gốc rồi:
python setup_starter.py
```

`setup_starter.py` **không ghi đè** file đã có, ví dụ `templates/decision_impl.py` của nhóm.

> ⚠️ **Windows:** nếu `preflight` báo `input mismatch: data/upstream/gold_lab3.json`, nguyên nhân là git đổi LF→CRLF.
> Chạy `git config core.autocrlf false` rồi checkout lại, hoặc chuyển các file `data/upstream/*.json*` và `schemas/*.json` về LF.

### Bước 2: T1 + T2: Baseline và chọn ngưỡng (B, C)

```powershell
python tools/run_lab.py preflight --trusted-manifest manifests/inputs_convenience.json
python tools/run_lab.py baseline  --trusted-manifest manifests/inputs_convenience.json
python -m unittest discover -s tests -v
python tools/run_lab.py calibrate --trusted-manifest manifests/inputs_convenience.json --team team-01
```

### Bước 3: Khởi tạo sandbox và Action Server

```powershell
python tools/init_sandbox.py          # lock_receipt + 4 token: producer / reviewer / analyst / operator
python src/action_server.py --config work/sandbox/service_config.json --state work/sandbox/databases --port 8765
```

Giữ server chạy ở một terminal riêng suốt T3–T5. Từ đây **không sửa** `decision_impl.py` nữa.
Nếu buộc phải sửa: chạy lại `calibrate`, rồi `init_sandbox.py --reset`.

### Bước 4: T3: 3 lần chạy Spark (A)

```powershell
$env:LAB4_PRODUCER_TOKEN = (Get-Content work/sandbox/tokens/producer.token).Trim()
python tools/stream_decisions.py --mode spark --trusted-manifest manifests/inputs_convenience.json --checkpoint work/checkpoint-1 --label first
python tools/stream_decisions.py --mode spark --trusted-manifest manifests/inputs_convenience.json --checkpoint work/checkpoint-1 --label restart
python tools/stream_decisions.py --mode spark --trusted-manifest manifests/inputs_convenience.json --checkpoint work/checkpoint-2 --label replay
```

### Bước 5: T4: Probe, duyệt và khôi phục (A, D, E)

| Probe | Token | Lệnh |
|---|---|---|
| G01 bad-token | bất kỳ | `python tools/probe_governance.py bad-token --out work/G01.json` |
| G02 viewer-review | analyst | `python tools/probe_governance.py viewer-review --out work/G02.json` |
| G03 self-review | producer | `python tools/probe_governance.py self-review --out work/G03.json` |
| G04 changed-payload | producer | `python tools/probe_governance.py changed-payload --out work/G04.json` |
| G05 short-reason | reviewer | `python tools/probe_governance.py short-reason --out work/G05.json` |
| G06 nonalert-review | reviewer | `python tools/probe_governance.py nonalert-review --out work/G06.json` |

Tiếp theo, chạy G07 → G11 theo [TaskD_Tutorial.md](TaskD_Tutorial.md): dispatch trước khi duyệt, duyệt 3 + từ chối 2,
pause/resume, rồi `--fail-after-effect` (HTTP 503) và retry. Kết quả cuối phải là **3 ticket**, `deduplicated=1`.

### Bước 6: T5: Audit và dashboard (E)

```powershell
$env:LAB4_TOKEN = (Get-Content work/sandbox/tokens/operator.token).Trim()
python tools/action_client.py snapshot --out work/final_snapshot.json
python tools/action_client.py anchor   --out work/ta_anchor.json
python tools/audit_challenge.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
python tools/build_dashboard.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
```

Mở `work/dashboard.html` trên trình duyệt để xem 6 phần.

### Bước 7: Đóng gói nộp bài

Xem chi tiết ở [SUBMISSION.md](SUBMISSION.md).

```powershell
python tools/pack_submission.py --team team-01
```

---

## 5. 📊 Kết quả chính (KPI Scorecard)

| Hạng mục | Kết quả của nhóm |
|---|---|
| Unit test | 29/29 OK (8 public + 9 Task B + 12 Task E) |
| T1 Baseline | 15/15 checksum; 20/20 cảm biến từ 9.710 dòng; S01 `n=486, median 22.10, MAD 2.00, scale 2.965200` |
| T2 Validation | Ngưỡng **1.50**, `cost_units = 804` (< `never_alert` 4500, < `temperature_ge_30` 2820) |
| T3 Spark | first `new=600`, restart `new=0`, replay `replay=600`, vẫn 600 decision |
| T4 Governance | G01–G06 pass (401/403/403/409/400/409); G07 = 0 ticket; 3 duyệt + 2 từ chối; sau 503 → **3 ticket** |
| T5 Audit | G12 4/4 (True/False/False/False); dashboard 6/6 phần; lineage START/COMPLETE chung `runId` |

---

## 6. 👥 Phân công (Team Roles)

| Thành viên | Token | Nhiệm vụ | Tài liệu |
|---|---|---|---|
| A | `producer` | Preflight, Action Server, 3 lần chạy Spark, G03/G04 | [taskA_totourial.md](taskA_totourial.md) · [individual](individual/TaskA_Individual.md) |
| B | — | `fit_baseline`, đối chiếu weighted mean Gold | [TaskB_Tutorial.md](TaskB_Tutorial.md) · [individual](individual/TaskB_Individual.md) |
| C | — | `score_event`, `evaluate`, calibrate | [TaskC_Tutorial.md](TaskC_Tutorial.md) · [individual](individual/TaskC_Individual.md) |
| D | `reviewer` (+ operator) | `make_action_key`, G05–G11, duyệt 5 alert | [TaskD_Tutorial.md](TaskD_Tutorial.md) · [individual](individual/TaskD_Individual.md) |
| E | `analyst` | `verify_audit`, G02, G12, dashboard | [TaskE_Tutorial.md](TaskE_Tutorial.md) · [individual](individual/TaskE_Individual.md) |

---

## 7. 📂 Cấu trúc thư mục cốt lõi (Core Structure)

```text
lab4-bigdata/
├── README.md                 # File này
├── SUBMISSION.md             # Hướng dẫn nộp bài
├── setup_starter.py          # Giải nén Starter vào root, không ghi đè
├── templates/                # ★ Phần nhóm viết và nộp
│   ├── decision_impl.py      #   4 hàm T1–T3 (đóng băng sau init_sandbox)
│   ├── audit_impl.py         #   verify_audit (T5)
│   ├── contributions.csv     #   5 thành viên
│   ├── governance_tests.csv  #   G01–G12
│   └── report.md             #   Báo cáo nhóm ≤ 4 trang
├── tests/
│   ├── test_public.py        # 8 test của giảng viên
│   ├── test_task_b_baseline.py
│   └── test_task_e_audit.py
├── evidence/taskA|taskD-local|taskE/   # Bản sao evidence đã làm sạch (work/ bị gitignore)
├── individual/Task{A..E}_Individual.md # Câu hỏi bảo vệ từng vai
├── Task{B,C,D,E}_Tutorial.md, taskA_totourial.md
│
│  ── từ Starter (gitignore, không push) ──
├── src/                      # action_server.py, action_core.py, common.py
├── tools/                    # CLI workflow + pack_submission.py
├── schemas/                  # decision_contract.json (read-only)
├── manifests/                # inputs_convenience.json (SHA-256 15 file input)
├── data/                     # upstream (Silver/Gold), events (validation, test), labels
└── work/                     # Output khi chạy; sandbox/ chứa token + SQLite, KHÔNG nộp
```

---

## 8. 📚 Tham khảo

- [R1] Spark 4.0.1 Structured Streaming: <https://spark.apache.org/docs/4.0.1/streaming/apis-on-dataframes-and-datasets.html>
- [R2] SQLite Transactions: <https://www.sqlite.org/lang_transaction.html>
- [R3] OpenLineage Object Model: <https://openlineage.io/docs/spec/object-model/>
- [R4] scikit-learn Data Leakage: <https://scikit-learn.org/stable/common_pitfalls.html>
