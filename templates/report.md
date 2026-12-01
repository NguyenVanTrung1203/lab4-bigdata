# Lab 4 group report — team-01

> Số liệu trong báo cáo lấy từ **một lần chạy cuối duy nhất** trên WSL Ubuntu (máy `MSI`) ngày 2026-12-01, bằng Spark 4.0.1,
> Java 17 và Python 3.14.4. Mọi đường dẫn bằng chứng đều nằm trong `work/` của gói nộp.

## 1. Identity and mode

| Mục | Giá trị |
|---|---|
| Nhóm | `team-01`, 5 thành viên A–E (vai trò ở mục 6) |
| Nguồn Lab 3 | **Declared fallback** `course-fallback`: bản export logic giống từng byte từ `Lab3-TA-Reference.zip` (sha256 `7459f993…`), không phải snapshot Delta trực tiếp (`silver_delta_version = null`) |
| Silver / Gold | 9.710 dòng (sha256 `d0e76f8b…`) / 20 dòng (sha256 `095c9b84…`) |
| Kiểm tra đầu vào | 15/15 file khớp manifest tin cậy (sha256 manifest `1a4a8475…`), `work/input_check.json` |
| History cutoff | `2026-02-09T00:00:00Z` áp cho **cả** `event_time_utc` và `ingest_time_utc`; mốc lớn nhất thực tế: event `2026-02-06T01:40:00Z`, ingest `2026-02-06T01:41:00Z` |
| Khoá policy | `policy_id f698dc48…`, `decision_code_sha256 f7bb143b…` trùng giữa `candidate_policy.json`, `lock_receipt.json` và code nộp |
| Chế độ T3 | **Spark Structured Streaming** `local[2]`, không dùng functional fallback |

## 2. Policy selection

Baseline theo từng cảm biến dùng Median/MAD bằng `Decimal`: `scale = max(1.4826·MAD, 0.50)`. Kết quả cho S01: `n=486, median 22.10, MAD 2.00,
scale 2.965200`. Score là `|temp − median| / scale` làm tròn 6 chữ số, hai phía (bắt cả nóng lẫn lạnh).
Ngưỡng chọn trên lưới cố định `{1.50, 2.00, 2.50, 3.00, 3.50}`, **chỉ dùng Validation** (600 dòng).

| Ngưỡng | tp | fp | tn | fn | alerts | precision | recall (eligible) | end-to-end recall | cost_units |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **1.50 (chọn)** | 85 | 32 | 462 | 1 | 117 | 0.7265 | 0.9884 | 0.9444 | **804** |
| 2.00 | 82 | 23 | 471 | 4 | 105 | 0.7810 | 0.9535 | 0.9111 | 840 |
| 2.50 | 61 | 16 | 478 | 25 | 77 | 0.7922 | 0.7093 | 0.6778 | 1764 |
| 3.00 | 47 | 10 | 484 | 39 | 57 | 0.8246 | 0.5465 | 0.5222 | 2364 |
| 3.50 | 27 | 4 | 490 | 59 | 31 | 0.8710 | 0.3140 | 0.3000 | 3252 |
| `never_alert` | 0 | 0 | 494 | 86 | 0 | — | 0.0000 | 0.0000 | 4500 |
| `temperature_ge_30` | 38 | 12 | 482 | 48 | 50 | 0.7600 | 0.4419 | 0.4222 | 2820 |

**Mẫu số.** `n = 600 = eligible 580 + hold 20`, nên `coverage = 580/600 = 0.9667`.
- `precision = tp/alerts`.
- `recall = tp/(tp+fn)` chỉ tính trên 580 dòng eligible, mẫu số là 86.
- `end_to_end_recall = tp/positive_total` có mẫu số **90**, gồm cả 4 sự cố thật bị HOLD (`held_positive = 4`, đều trễ 1.200 s > 900 s).

Vì vậy hai recall chênh nhau: 0.9884 so với 0.9444. Hệ thống không được "né" sự cố bằng cách HOLD.

**Chi phí.** `cost_units = 50·fn + 10·fp + 2·alerts + 10·hold`. Ở ngưỡng 1.50: `50·1 + 10·32 + 2·117 + 10·20 = 804`.
- **HOLD burden** là 200 units, giống nhau ở mọi ngưỡng, vì HOLD vẫn cần người xem lại.
- **False negative** bị phạt 50, gấp 5 lần một báo nhầm (10). Do đó ngưỡng thấp nhất thắng dù precision thấp nhất.
- Ngưỡng này thắng rõ cả hai comparator: 804 so với 4500 và 2820. Quy tắc `≥ 30 °C` bỏ sót các ca lạnh bất thường.
- Tie-break nếu hoà: `fn` thấp → `fp` thấp → ngưỡng cao.

**Khoá độc lập.** Sau `calibrate`, `init_sandbox.py` ghi `lock_receipt.json` (`2026-12-01T03:38:08Z`) với hash code quyết định. Không sửa
`decision_impl.py` sau thời điểm này. Nhãn Test không được cung cấp và không được dùng để chỉnh ngưỡng.

## 3. Replay and review

| Lần chạy | Checkpoint | query_id | Kết quả | Thời gian |
|---|---|---|---|---:|
| first | `checkpoint-1` | `5dc9b7e3…` | 3 batch × 200 dòng, `new=600 replay=0` | 15.4 s |
| restart | `checkpoint-1` (giữ nguyên) | `5dc9b7e3…` (cùng query, runId mới) | 0 batch, `new=0 replay=0`: checkpoint đã ghi offset | 11.8 s |
| replay | `checkpoint-2` (mới) | `b8eda437…` | 3 batch × 200 dòng, `new=0 replay=600`: server nhận ra 600 decision đã có | 18.1 s |

Kết quả cuối vẫn đúng **600 decision** (NORMAL 467 / ALERT 113 / HOLD 20). Bằng chứng: `work/stream_run_*.json` và `work/stream_progress_*.json`.

**Semantic key.** `make_action_key` băm SHA-256 của JSON `[team_id, source_object, int(source_row), source_sha256, record_id, policy_id]`.
Key **không** chứa `batch_id`, đường dẫn checkpoint, thứ tự đến hay đồng hồ hệ thống. Nhờ vậy cùng một sự kiện, qua checkpoint mới,
vẫn ra cùng key và cùng decision.

**Năm alert được chọn.** Reviewer (vai `reviewer`, độc lập với producer) chọn 3 alert có score cao nhất để duyệt và 2 alert sát ngưỡng nhất để từ chối:

| # | Record | Sensor / site | °C | score | Quyết định | Lý do (rút gọn) |
|---|---|---|---:|---:|---|---|
| 1 | L4T000461 | S01 / zone-1 | 5.81 | 5.493727 | APPROVED | Lạnh bất thường, score gấp 3,7 lần ngưỡng, đến sau 60 s |
| 2 | L4T000231 | S11 / zone-3 | 38.72 | 5.267773 | APPROVED | Nóng bất thường, đến sau 90 s, đã đối chiếu dòng nguồn 231 |
| 3 | L4T000175 | S15 / zone-3 | 8.40 | 5.092405 | APPROVED | Lạnh bất thường, đến sau 90 s, đã đối chiếu dòng nguồn 175 |
| 4 | L4T000548 | S08 / zone-2 | 18.31 | 1.514232 | REJECTED | Chỉ vượt ngưỡng 0,014; chưa đủ mạnh để mở ticket |
| 5 | L4T000340 | S20 / zone-4 | 26.46 | 1.504114 | REJECTED | Chỉ vượt ngưỡng 0,004; chưa đủ mạnh để mở ticket |

Lý do đầy đủ ghi trong `work/review_0{1..5}.json`. Hai ca từ chối là **quyết định vận hành có kiểm soát**: không kết luận chúng là false positive,
vì Test không có nhãn. Kiểm tra quyền:
- Producer tự duyệt bị chặn (G03, 403).
- Analyst duyệt bị chặn (G02, 403).
- Lý do ngắn hơn 8 ký tự bị chặn (G05, 400).
- Duyệt NORMAL/HOLD bị chặn (G06, 409).
- Payload bị sửa score bị chặn (G04, 409).

## 4. Failure and accountability

| Thời điểm | Control | Outbox | Receiver | Bằng chứng |
|---|---|---|---|---|
| Trước duyệt | chạy | 0 | 0 ticket (`delivered=0`) | `before_approval.json` |
| Sau 5 review | chạy | 3 PENDING (chỉ các decision APPROVED) | 0 | `review_0*.json` |
| PAUSE + dispatch | `paused=true` | 3 PENDING | 0, HTTP **409** `dispatch paused` | `paused.json`, `blocked.json` |
| RESUME | `paused=false` | 3 PENDING | 0 | `resumed.json` |
| Dispatch lỗi | chạy | 3 PENDING | 1 ticket đã commit, sender nhận HTTP **503** | `failure.json` |
| Retry | chạy | 3 DELIVERED | **3** ticket, `receiver_deduplicated=1` | `recovered.json` |
| Dispatch lần nữa | chạy | 3 DELIVERED | 3 ticket, `delivered=0` | `repeated.json` |

**Cửa sổ commit/ack.**
- Lỗi được tiêm *sau* khi receiver commit ticket đầu tiên nhưng *trước* khi sender ghi nhận đã gửi, nên outbox vẫn PENDING.
- Khi retry, sender gửi lại cả 3 mục. Receiver tra `action_key` (unique), thấy mục đầu đã có ticket, trả lại ticket cũ (`dedup=1`) và chỉ tạo 2 ticket mới.
- Kết quả là đúng 3 ticket khác nhau (`TICKET-41ebccce…`, `TICKET-61c4770c…`, `TICKET-c6f6f0e1…`), **không có ticket thứ tư**. Lần dispatch sau không còn gì PENDING nên `delivered=0`.

**PAUSE không phải undo.** PAUSE chỉ chặn *dispatch mới*. Nó không xoá decision, review, outbox hay ticket đã tạo, và mọi
thao tác (kể cả bị từ chối) đều được ghi audit: 1 PAUSE, 1 RESUME, 1 FAULT_AFTER_EFFECT, 5 DENIED. Muốn đảo một hành động đã gửi
thì phải tạo hành động bù có review riêng.

## 5. Dashboard and limitations

`work/dashboard.html` có 6 phần.
- **Historical Gold context**: 20 nhóm site×ngày. Trung bình có trọng số theo `n_observations`, không lấy trung bình của trung bình.
- **Thời gian xử lý thực đo**: 6 callback, p95 = 0,069 s. Đây là thời gian callback có giới hạn, *không phải* độ trễ event→action hay SLO.
- **Policy metrics**: lấy từ Validation ở mục 2. Không có test metrics vì không có nhãn Test độc lập.
- **Audit**: 622 entry, hash chain SHA-256 xác minh bằng `verify_audit` với anchor ngoài `count=622, last_hash df870ddf…`.
  G12 4/4: bản gốc `True`; sửa, cắt, rehash toàn bộ với anchor cũ đều `False`.
- **Source-to-ticket trace**: CSV nguồn (dòng, sha256) → decision → review → outbox → ticket.
- **Lineage**: OpenLineage START/COMPLETE chung `runId` (`lineage_dashboard.jsonl`).

Giới hạn:
1. **Bounded driver collection.** Mỗi micro-batch được `collect` về driver (200 dòng) rồi gửi HTTP. Cách này đúng ở quy mô lab, không mở rộng được cho luồng lớn.
2. **Nhãn tổng hợp.** Nhãn Validation là các episode bất thường được chèn vào, không phải sự cố thật. Lab 2 QA agreement không phải nhãn sự cố.
3. **Không có HA.** Một node `local[2]`, một server, SQLite. Không có bằng chứng failover, replication hay chạy đồng thời nhiều producer.
4. **Fallback Lab 3.** Dữ liệu là export logic, không gắn với phiên bản Delta cụ thể.
5. **Python 3.14.4.** PySpark 4.0.1 chính thức hỗ trợ đến Python 3.13. Lần chạy thành công trọn vẹn, nhưng đây là cấu hình ngoài khuyến nghị.

## 6. Individual contributions and assistance

| Thành viên | Vai trò | Code / commit | Tự kiểm chứng |
|---|---|---|---|
| A | Input integrity, producer, 3 lần chạy Spark, G01/G03/G04 | `62e7ee2`, `9d6c0e9`, `8a8b677` | 15/15 checksum; first/restart/replay 600/0/600 |
| B | `fit_baseline`, cutoff hai mốc thời gian, đối chiếu Gold | `4d4df4f`, `5091134` | 9/9 test Task B; S01 khớp; 20/20 nhóm Gold |
| C | `score_event`, `evaluate`, chọn ngưỡng | `4ee886c` | Tính tay cost 804; 4 held positive |
| D | `make_action_key`, G05–G11, review và khôi phục | `74cc4fb`, `e3948a1` | 17 test; 3 ticket, `dedup=1`, repeat 0 |
| E | `verify_audit`, G02, G12, dashboard | `b17af36` | 12 test Task E; G12 4/4 trên lần chạy cuối |

Chi tiết từng người ở `templates/contributions.csv` và `individual/Task{A..E}_Individual.md`.

**Hỗ trợ bên ngoài / AI.** Nhóm dùng trợ lý AI (Claude Code) cho các việc sau.
- Phần E: `verify_audit` và test, tài liệu README/SUBMISSION/individual B, C, script vận hành `run_linux.sh`.
- Script đó tự chọn 5 alert theo quy tắc ở mục 3 và sinh lý do từ dữ liệu của chính record (sensor, nhiệt độ, score, độ trễ, dòng nguồn).
  Reviewer D chịu trách nhiệm xác nhận từng lý do.

Mọi con số trong báo cáo được đối chiếu với file trong `work/` qua bảng tự kiểm tra của script (26/26 OK) và `pack_submission.py`.
Mỗi thành viên kiểm chứng phần của mình bằng cách chạy test tương ứng (`python -m unittest discover -s tests`, 29/29 OK) và đối chiếu số liệu
trong `individual/Task{A..E}_Individual.md` với `work/`. Báo cáo không chứa token hay thông tin đăng nhập.
