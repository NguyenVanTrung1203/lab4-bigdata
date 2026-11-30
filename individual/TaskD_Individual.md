# Individual D — Reviewer / Operator

## Role question

**Why does Transactional Outbox still require an Idempotent Receiver?**

## 1. Trả lời

Transactional Outbox bảo đảm việc cập nhật trạng thái nghiệp vụ và ghi nhận hành động cần gửi diễn ra trong cùng một transaction của Sender. Trong Lab 4, khi một decision được approve, trạng thái `APPROVED` và bản ghi Outbox `PENDING` được lưu cùng nhau. Điều này tránh tình trạng decision đã được duyệt nhưng hành động cần gửi bị mất do lỗi giữa hai thao tác lưu.

Tuy nhiên, transaction này không bao gồm giao dịch tạo ticket ở Receiver. Nếu Receiver đã commit ticket nhưng Sender gặp lỗi trước khi nhận hoặc ghi nhận ACK, Outbox vẫn `PENDING`. Sender sẽ gửi lại hành động khi retry.

Transactional Outbox hỗ trợ at-least-once delivery khi có cơ chế retry và hệ thống nhận khả dụng; nó không tự bảo đảm exactly-once delivery. Vì vậy, Receiver cần dùng một `action_key` ổn định để nhận diện hành động đã xử lý. Việc kiểm tra chống trùng và tạo ticket phải được bảo vệ nguyên tử tại Receiver, chẳng hạn bằng ràng buộc duy nhất và transaction.

Khi cùng action được gửi lại, Receiver xác nhận kết quả đã tồn tại thay vì tạo thêm ticket. Sự kết hợp này hướng tới exactly-once business effect cho cùng một semantic action key, không có nghĩa request chỉ được truyền một lần.

## 2. Luồng xử lý và failure window

```mermaid
sequenceDiagram
    participant V as Reviewer
    participant S as Sender / Outbox
    participant R as Receiver
    V->>S: Approve decision
    Note over S: Commit APPROVED + PENDING
    S->>R: Dispatch action_key
    Note over R: Commit ticket
    R--xS: ACK not recorded (injected failure)
    Note over S: Outbox remains PENDING
    S->>R: Retry same action_key
    Note over R: Deduplicate; no new ticket for this key
    R-->>S: Confirm success
    Note over S: Mark DELIVERED
```

## 3. Liên hệ với mã nguồn

|File / thành phần|Vai trò|
|-|-|
|`templates/decision_impl.py` — `make_action_key()`|Sinh semantic action key tất định|
|`src/action_core.py` — `review()`|Review decision và tạo Outbox khi approve|
|`src/action_core.py` — `dispatch()`|Dispatch, xử lý lỗi và retry|
|`control.sqlite`|Lưu decisions và Outbox|
|`receiver.sqlite`|Lưu tickets ở Receiver|

## 4. Evidence thực tế — G10 và G11

Kết quả local functional verification của Task D:

|Giai đoạn|Outbox PENDING|Outbox DELIVERED|Receiver tickets|
|-|-:|-:|-:|
|G08: Sau 3 approvals, 2 rejections|3|0|0|
|G10: Fault after receiver commit|3|0|1|
|G11: Retry and recovery|0|3|3|
|G11: Repeated dispatch|0|3|3|

G10 trả về HTTP 503: Receiver đã tạo một ticket nhưng Sender chưa ghi nhận thành công.

G11 recovery trả về HTTP 200 với kết quả:

```json
{"delivered": 3, "receiver_deduplicated": 1}
```

Ba hành động được xác nhận đã chuyển giao, trong đó một hành động đã được Receiver xử lý từ lần trước. Chỉ có hai ticket mới được tạo trong lần recovery. Nếu không có chống trùng, tình huống này có thể tạo bốn ticket thay vì ba.

Lần dispatch tiếp theo trả về HTTP 200:

```json
{"delivered": 0, "receiver_deduplicated": 0}
```

Không phát sinh ticket mới. Kết quả chứng minh cơ chế recovery và chống trùng trong phạm vi kiểm thử local.

## 5. Minh chứng tham chiếu

* [Task D Tutorial](../TaskD_Tutorial.md)
* [Summary](../evidence/taskD-local/summary.json)
* [G10 failure](../evidence/taskD-local/failure.json)
* [G11 recovery](../evidence/taskD-local/recovered.json)
* [G11 repeated dispatch](../evidence/taskD-local/repeated.json)
* [Unit tests](../evidence/taskD-local/unit_tests.txt)
* [Source cross-check](../evidence/taskD-local/source_cross_check.json)

## 6. Demo đề xuất (2 phút)

|Thời gian|Nội dung|
|-|-|
|0:00–0:25|Mở `make_action_key()` và giải thích khóa ổn định khi retry|
|0:25–0:50|Chỉ trạng thái sau review: 3 approved, 2 rejected, 3 pending outbox|
|0:50–1:15|Trình bày G10: HTTP 503, 1 ticket, 3 pending outbox|
|1:15–1:45|Trình bày G11 recovery: delivered=3, dedup=1, 3 tickets|
|1:45–2:00|Dispatch lại: delivered=0; kết luận không có side effect mới|
