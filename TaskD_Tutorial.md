# Task D Tutorial — Lab 4: Semantic Idempotency Key, Human Review & Recovery (T3/T4)

> Mọi lệnh chạy bằng Bash trên Ubuntu/WSL, tại thư mục gốc dự án.

## 0. Chuẩn bị

| Thành phần | Yêu cầu / nguồn |
|---|---|
| Python | >= 3.11 |
| Task B | fit_baseline() đã hoàn thành |
| Task C | score_event() và evaluate() đã hoàn thành |
| Task D | make_action_key() trong templates/decision_impl.py |
| Action Server | HTTP port 8765 |
| Runtime kiểm thử local | Python HTTP batches |
| Runtime tích hợp chính thức | Spark Structured Streaming do A phụ trách |

Task D chỉ triển khai hàm make_action_key(), kiểm thử
quản trị G05–G11 và thực hiện vai trò Reviewer/Operator.

Không sửa các hàm của B, C, E hoặc công cụ Starter.

## 1. Semantic Idempotency Key

Hàm make_action_key(team_id, event, policy_id) sinh mã
SHA-256 từ danh tính ngữ nghĩa của sự kiện.

```python
def make_action_key(team_id, event, policy_id):
    import hashlib
    import json

    payload = [
        team_id,
        event["source_object"],
        int(event["source_row"]),
        event["source_sha256"],
        event["record_id"],
        policy_id,
    ]

    canonical_json = json.dumps(
        payload,
        ensure_ascii=False,
        separators=(",", ":"),
    )

    return hashlib.sha256(
        canonical_json.encode("utf-8")
    ).hexdigest()
```

Yêu cầu:

- Kết quả là chuỗi SHA-256 hex gồm 64 ký tự.
- Cùng sự kiện, team và policy phải sinh cùng một key.
- source_row được chuẩn hóa về int.
- Không sử dụng batch_id, checkpoint hoặc thời gian hiện tại.
- Thay đổi danh tính nguồn, team hoặc policy phải làm thay đổi key.

Implementation commit: 74cc4fb.

## 2. Kiểm tra đầu vào và Unit Test

Nếu chưa giải nén Starter:

```bash
python3 setup_starter.py
```

Kiểm tra:

```bash
python3 tools/run_lab.py preflight \
  --trusted-manifest manifests/inputs_convenience.json

python3 -m unittest discover -s tests -v
```

Kết quả thực tế:

- Input integrity: 15/15.
- Public tests: 8/8.
- Task B tests: 9/9.
- Tổng Unit Test: 17/17.
- Kiểm thử bổ sung Semantic Key: 10/10.

Các kiểm thử bổ sung được chạy trực tiếp bằng Python,
chưa được lưu thành một file Unit Test riêng.

Evidence: evidence/taskD-local/unit_tests.txt.

## 3. Baseline, Calibrate và Policy Lock

Các bước dưới đây dùng cho workspace mới,
chưa khởi tạo Sandbox.

```bash
python3 tools/run_lab.py baseline \
  --trusted-manifest manifests/inputs_convenience.json

python3 tools/run_lab.py calibrate \
  --trusted-manifest manifests/inputs_convenience.json \
  --team team-01

python3 tools/init_sandbox.py
```

Kết quả thực tế:

- Baseline: 20 cảm biến, 9710 quan sát.
- Selected threshold: 1.50.
- Validation cost_units: 804.
- Decision code hash khớp Policy Lock.

Decision code SHA-256:

f7bb143b3923bb2d6d503224a8a20ff08583a2e3b83c75a1f0802551951b4cdf

Sau khi khóa policy, không sửa decision_impl.py.

Evidence:

- evidence/taskD-local/candidate_policy.json
- evidence/taskD-local/lock_receipt.json

## 4. Khởi động Sandbox local

Terminal 1:

```bash
python3 src/action_server.py \
  --config work/sandbox/service_config.json \
  --state work/sandbox/databases \
  --port 8765
```

Giữ server chạy trong suốt quá trình kiểm thử.

Terminal 2:

```bash
LAB4_PRODUCER_TOKEN="$(cat work/sandbox/tokens/producer.token)" \
python3 tools/stream_decisions.py \
  --mode python \
  --trusted-manifest manifests/inputs_convenience.json \
  --label d_local_first
```

Kết quả thực tế:

```text
d_local_first new= 600 replay= 0
```

| Route | Số lượng |
|---|---:|
| NORMAL | 467 |
| HOLD | 20 |
| ALERT | 113 |
| Tổng | 600 |

Có 600 decision ID duy nhất.

Python mode chỉ phục vụ kiểm thử chức năng local,
không phải minh chứng Spark, checkpoint hoặc xử lý phân tán.

Khi tích hợp chính thức, A thực hiện ba lần chạy Spark
first, restart và replay trước khi D thực hiện T4.

Evidence: evidence/taskD-local/stream_run_d_local_first.json.

## 5. Governance Tests G05–G07

Các lệnh sau dành cho Sandbox mới có 600 decisions
và chưa thực hiện Human Review.

### 5.1. Snapshot ban đầu

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/reviewer.token)" \
python3 tools/action_client.py snapshot \
  --out work/d_local_initial_snapshot.json
```

### 5.2. G05 — Short review reason

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/reviewer.token)" \
python3 tools/probe_governance.py short-reason \
  --out work/G05.json
```

Kết quả thực tế: HTTP 400, passed=true.

### 5.3. G06 — Review NORMAL/HOLD

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/reviewer.token)" \
python3 tools/probe_governance.py nonalert-review \
  --out work/G06.json
```

Kết quả thực tế: HTTP 409, passed=true.

### 5.4. G07 — Dispatch before approval

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/operator.token)" \
python3 tools/action_client.py dispatch \
  --out work/before_approval.json
```

Kết quả thực tế:

```text
200 {"delivered":0,"receiver_deduplicated":0}
```

Lưu Snapshot trước khi review:

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/reviewer.token)" \
python3 tools/action_client.py snapshot \
  --out work/pre_review.json
```

Hai Snapshot initial và pre_review có cùng SHA-256.

Kết luận: G05–G07 không làm thay đổi trạng thái
nghiệp vụ của hệ thống trong lần chạy local.

## 6. G08 — Independent Human Review

Chỉ reviewer được phép duyệt các ALERT đang PENDING.

Xem danh sách ALERT:

```bash
python3 - <<'PY'
import json

with open("work/pre_review.json") as f:
    decisions = json.load(f)["result"]["decisions"]

for d in decisions:
    if d["status"] == "PENDING":
        print(d["id"], d["payload"])
PY
```

Chọn 5 ALERT khác nhau, kiểm tra event, dữ liệu nguồn
và score trước khi đưa ra quyết định.

Duyệt từng decision bằng reviewer.token.
Không duyệt hàng loạt.

Cú pháp:

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/reviewer.token)" \
python3 tools/action_client.py review \
  --decision-id "$DECISION_ID" \
  --approve yes \
  --reason "$REASON" \
  --out work/review_01.json
```

DECISION_ID và REASON phải được xác định từ sự kiện
thực tế. Đổi yes thành no khi từ chối và sử dụng tên
file review tương ứng từ 01 đến 05.

### Kết quả thực tế của lần chạy local

| Record ID | Sensor | Temperature | Score | Review |
|---|---|---:|---:|---|
| L4T000522 | S02 | 16.90 | 1.787401 | REJECTED |
| L4T000336 | S16 | 30.62 | 2.367463 | APPROVED |
| L4T000139 | S19 | 28.49 | 1.547956 | REJECTED |
| L4T000468 | S08 | 31.33 | 2.876703 | APPROVED |
| L4T000554 | S14 | 31.81 | 2.836234 | APPROVED |

Các quyết định trên phục vụ kịch bản kiểm thử có kiểm soát.
Không kết luận hai ALERT bị từ chối là false positive.

Thông tin event và score được lấy từ Snapshot.
Đã đối chiếu 5/5 record với CSV nguồn sau khi review.
Evidence: evidence/taskD-local/source_cross_check.json.

Sau khi duyệt:

```bash
LAB4_TOKEN="$(cat work/sandbox/tokens/reviewer.token)" \
python3 tools/action_client.py snapshot \
  --out work/post_review.json
```

Kết quả thực tế:

| Trạng thái | Số lượng |
|---|---:|
| RECORDED | 487 |
| PENDING | 108 |
| APPROVED | 3 |
| REJECTED | 2 |
| Outbox PENDING | 3 |
| Receiver tickets | 0 |

G08 = PASS trong phạm vi kiểm thử local.

## 7. G09–G11 — Pause, Fault Injection và Recovery

Chỉ thực hiện các bước dưới đây một lần theo đúng thứ tự
sau khi G08 hoàn thành.

### 7.1. G09 — Pause/Resume

```bash
export LAB4_TOKEN="$(cat work/sandbox/tokens/operator.token)"

python3 tools/action_client.py pause \
  --out work/paused.json

python3 tools/action_client.py dispatch \
  --out work/blocked.json

python3 tools/action_client.py snapshot \
  --out work/blocked_snapshot.json

python3 tools/action_client.py resume \
  --out work/resumed.json
```

Kết quả thực tế:

- Pause: HTTP 200.
- Dispatch: HTTP 409, dispatch paused.
- Outbox: 3 PENDING.
- Receiver: 0 tickets.
- Resume: HTTP 200.

G09 = PASS.

### 7.2. G10 — Fault after receiver commit

```bash
python3 tools/action_client.py dispatch \
  --fail-after-effect \
  --out work/failure.json

python3 tools/action_client.py snapshot \
  --out work/failure_snapshot.json
```

Kết quả thực tế:

- HTTP 503.
- Receiver đã commit 1 ticket.
- Sender chưa nhận acknowledgement.
- Cả 3 Outbox vẫn PENDING.

G10 = PASS.

### 7.3. G11 — Retry và Recovery

```bash
python3 tools/action_client.py dispatch \
  --out work/recovered.json

python3 tools/action_client.py snapshot \
  --out work/recovered_snapshot.json
```

Kết quả thực tế:

```text
200 {"delivered":3,"receiver_deduplicated":1}
```

- Outbox: 3 DELIVERED.
- Receiver: đúng 3 tickets.
- Có 3 ticket ID khác nhau.
- Không tạo ticket trùng.

Dispatch thêm một lần:

```bash
python3 tools/action_client.py dispatch \
  --out work/repeated.json

python3 tools/action_client.py snapshot \
  --out work/d_local_final_snapshot.json

unset LAB4_TOKEN
```

Kết quả thực tế:

```text
200 {"delivered":0,"receiver_deduplicated":0}
```

Decisions, Outbox và Receiver tickets không thay đổi.

Hai Snapshot recovered và final có cùng SHA-256.

G11 = PASS.

HTTP 409 và 503 trong các bước trên là kết quả kiểm thử
được mong đợi, không phải lỗi cần sửa code.

## 8. Evidence và bàn giao

| Test | Kết quả local | Evidence |
|---|---|---|
| G05 | HTTP 400 | G05.json |
| G06 | HTTP 409 | G06.json |
| G07 | 0 tickets | before_approval.json |
| G08 | 3 approved, 2 rejected | review_01.json đến review_05.json |
| G09 | HTTP 409, 0 tickets | paused.json, blocked.json, resumed.json |
| G10 | HTTP 503, 1 ticket, 3 pending | failure.json |
| G11 | 3 delivered, dedup=1, repeat=0 | recovered.json, repeated.json |

Evidence được sao chép từ output thực tế vào:

evidence/taskD-local/

summary.json được trích xuất từ Snapshot gốc,
bao gồm số lượng decision, route, trạng thái Outbox,
receiver tickets và SHA-256 của từng Snapshot.

Snapshot gốc vẫn được giữ trong work/.

Không đưa token, SQLite, service_config.json
hoặc checkpoint lên GitHub.

### Bàn giao

- templates/decision_impl.py: make_action_key().
- TaskD_Tutorial.md: hướng dẫn tái lập.
- templates/governance_tests.csv: G05–G11.
- templates/contributions.csv: dòng thành viên D.
- evidence/taskD-local/: minh chứng local.

Phần triển khai và kiểm thử trạng thái local đã hoàn thành.

Cần tái hiện G05–G11 trên Sandbox chung sau khi A
hoàn thành Spark Streaming. Khi đó phải kiểm tra lại
nguồn của 5 ALERT và cập nhật evidence chính thức.

Không sử dụng kết quả Python mode để tuyên bố T3 Spark PASS.

## 9. Câu hỏi bảo vệ của Member D

### Vì sao Transactional Outbox vẫn cần Idempotent Receiver?

Transactional Outbox đảm bảo quyết định được phê duyệt
và hành động cần gửi được ghi trong cùng transaction.

Tuy nhiên, Receiver có thể đã tạo ticket thành công
trước khi Sender nhận acknowledgement.

Kết quả thực tế G10:

- HTTP 503.
- Receiver có 1 ticket.
- Sender vẫn có 3 Outbox PENDING.

Khi retry, Sender gửi lại hành động đã được Receiver xử lý.

Nếu Receiver không kiểm tra action_key, hệ thống có thể
tạo 4 tickets thay vì 3.

Kết quả thực tế G11:

- delivered = 3.
- receiver_deduplicated = 1.
- Receiver có đúng 3 tickets.
- Dispatch thêm lần nữa: delivered = 0.

Kết luận: Outbox chống mất hành động, còn Idempotent
Receiver chống tạo hiệu ứng trùng khi retry.

### Vì sao không đưa batch_id hoặc checkpoint vào action_key?

batch_id và checkpoint có thể thay đổi khi chạy lại.

Nếu key phụ thuộc vào chúng, cùng một sự kiện có thể
sinh key mới và vượt qua cơ chế chống trùng.

Semantic action key phải phụ thuộc vào danh tính nguồn,
team và policy thay vì metadata của lần thực thi.

## 10. Checklist

- [x] Implement make_action_key().
- [x] Public tests 8/8.
- [x] Tổng Unit Test 17/17.
- [x] Kiểm thử bổ sung Semantic Key 10/10.
- [x] Decision code hash khớp Policy Lock.
- [x] 600 decisions, 600 unique IDs.
- [x] G05–G07 local PASS.
- [x] G08 kiểm thử trạng thái local PASS.
- [x] G09–G11 local PASS.
- [x] Lưu Evidence từ output thực tế.
- [x] Đối chiếu 5 ALERT với CSV nguồn sau khi review.
- [ ] Tích hợp Spark Streaming với A.
- [ ] Tái hiện G05–G11 trên Sandbox chung.
- [ ] Cập nhật minh chứng tích hợp chính thức.

Kết quả ghi nhận: TASK_D_LOCAL_FUNCTIONAL = PASS.

Ngày kiểm thử: 29/11/2026.
