# Task E Tutorial — Lab 4: Audit Hash-Chain, Viewer Review & Dashboard (T5)

> Mọi lệnh chạy tại thư mục gốc dự án. Lệnh shell viết cho Git Bash; bản PowerShell ghi chú bên dưới.

## 0. Chuẩn bị

| Thành phần | Yêu cầu / nguồn |
|---|---|
| Python | >= 3.11, chỉ dùng thư viện chuẩn (`hashlib`, `json`) |
| Task E | `verify_audit()` trong `templates/audit_impl.py` |
| Token | `analyst.token` (G02), `operator.token` (snapshot + anchor) |
| Phụ thuộc | Server nhóm đã đi hết G11 (3 ticket) của D |

Task E **không** sửa `templates/decision_impl.py` (đã freeze), chỉ thêm `audit_impl.py`
và test `tests/test_task_e_audit.py`.

> **Lưu ý Windows:** nếu `preflight` báo `input mismatch: data/upstream/gold_lab3.json`, đó là do
> `core.autocrlf=true` đổi LF→CRLF cho các file JSON khi checkout. Chuyển 7 file
> (`data/upstream/*.json*`, `schemas/*.json`) về LF là hash khớp lại; git không thấy diff nội dung.

## 1. Cấu trúc một audit entry

Server ghi log ở `src/action_core.py::append`:

```text
seq, time_utc, actor, action, object_id, details, prev_hash, hash
hash = sha256( canonical(entry without "hash") )
canonical = json.dumps(sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False)
prev_hash(entry 1) = "0" * 64 ;  prev_hash(entry i) = hash(entry i-1)
```

Anchor (`/anchor`, chỉ role `owner` = `operator.token`) = `{"count": N, "last_hash": hash(entry N)}`.

## 2. Thuật toán `verify_audit(events, anchor)`

1. `events` là list, `anchor` là dict; `count` là `int` thật (không nhận `bool`), `last_hash` là hex 64 ký tự.
2. `anchor["count"] == len(events)` → bắt **truncated**.
3. Duyệt từng entry, `expected_prev = "0"*64`:
   - đúng 8 key; `seq == vị trí` (1..N, int);
   - `prev_hash == expected_prev` → bắt **xoá / chèn / đổi thứ tự**;
   - tính lại hash, so với `entry["hash"]` → bắt **edited**;
   - `expected_prev = entry["hash"]`.
4. `expected_prev == anchor["last_hash"]` → bắt **rehash_with_old_anchor**.
5. `[]` hợp lệ chỉ khi `count == 0` và `last_hash == "0"*64` (tự đúng vì vòng lặp không chạy).
6. Mọi `KeyError/TypeError/ValueError/...` → `return False` (không văng lỗi).

## 3. Kiểm thử đơn vị

```bash
python -m unittest discover -s tests -v      # 29/29 OK: 8 public + 10 B + 11 E
```

Test E dựng chain bằng chính `common.digest` của server rồi kiểm tra: original, edited,
truncated, rehash với anchor cũ, log rỗng, sửa `details`, đổi thứ tự, `seq` sai
(`0, 2, "1", True, 1.0, None`), thiếu/thừa field, giá trị NaN, anchor hỏng.
Kết quả lưu ở `evidence/taskE/unit_tests.txt`.

## 4. G02 — viewer-review (analyst.token)

```bash
export LAB4_TOKEN=$(tr -d '\r\n' < work/sandbox/tokens/analyst.token)
# PowerShell: $env:LAB4_TOKEN = (Get-Content work/sandbox/tokens/analyst.token).Trim()
python tools/probe_governance.py viewer-review --out work/G02.json
```

Kết quả: HTTP **403** `role required: reviewer`, `passed: true`. Analyst chỉ có role `reader`.

## 5. Snapshot, anchor, G12 và dashboard (operator.token, sau G11)

```bash
export LAB4_TOKEN=$(tr -d '\r\n' < work/sandbox/tokens/operator.token)
python tools/action_client.py snapshot --out work/final_snapshot.json
python tools/action_client.py anchor   --out work/ta_anchor.json
python tools/audit_challenge.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
python tools/build_dashboard.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
```

Xuất snapshot và anchor **cuối cùng**, khi không còn thao tác ghi audit nào nữa; nếu không `count` sẽ lệch.

| Case G12 | Kỳ vọng | Quan sát | Cơ chế phát hiện |
|---|---|---|---|
| original | True | True | chain + anchor khớp |
| edited (`actor` entry 1 = "forged") | False | False | hash entry 1 tính lại ≠ `hash` lưu |
| truncated (bỏ entry cuối) | False | False | `count` 619 ≠ 618 |
| rehash_with_old_anchor | False | False | chain tự khớp nhưng `last_hash` `d9275446…` ≠ anchor `f90f6af3…` |

Dashboard (`work/dashboard.html`) có đủ 6 section: Gold context (weighted mean), bảng
validation + 2 comparator, decisions/review queue, observability (callback p95), sealed test,
source-to-ticket trace. `work/lineage_dashboard.jsonl` có 2 event `START` / `COMPLETE`
chung `runId`, 9 input dataset, 2 output (`dashboard.html`, `dashboard_summary.json`).

## 6. Kết quả local (Python mode)

| Chỉ số | Giá trị |
|---|---|
| Decisions | 600 (NORMAL 467 · ALERT 113 · HOLD 20) |
| Status | RECORDED 487 · PENDING 108 · DISPATCHED 3 · REJECTED 2 |
| Receiver tickets | 3 |
| Audit entries / anchor | 619 / `f90f6af3c592…` |
| G02 | 403 PASS |
| G12 | 4/4 PASS |
| Leaked tokens trong evidence | 0 |

Bản chạy này dùng `stream_decisions.py --mode python` vì máy E không có PySpark/Java;
bằng chứng Spark chính thức là của A. Khi nhóm chạy lại trên server chung, E chỉ cần lặp lại
mục 4–5 với token của server đó.

## 7. Evidence

`evidence/taskE/`: `G02.json`, `final_snapshot.json`, `ta_anchor.json`, `audit_challenge.json`,
`dashboard.html`, `dashboard_summary.json`, `lineage_dashboard.jsonl`, `unit_tests.txt`,
`summary.json` (kèm SHA-256 từng file).
