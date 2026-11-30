# Individual A — Producer / Streaming

## Role question

**Why can external tickets still duplicate despite Spark checkpoints?**

## 1. Trả lời

Spark Structured Streaming sử dụng checkpoint để lưu tiến độ xử lý, offset nguồn dữ liệu và trạng thái cần thiết để khôi phục truy vấn. Tuy nhiên, checkpoint không tạo ra một giao dịch nguyên tử chung giữa Spark và hệ thống bên ngoài như HTTP API hoặc Ticket Receiver.

Nếu hệ thống bên ngoài đã xử lý thành công request nhưng Spark gặp lỗi trước khi ghi nhận micro-batch hoàn thành, micro-batch có thể được xử lý lại. Request được gửi lại và có thể tạo ticket trùng nếu hệ thống nhận không có cơ chế idempotency.

Do đó, checkpoint hỗ trợ recovery nhưng không tự bảo đảm exactly-once external side effects. Cần sử dụng khóa định danh ổn định và cơ chế chống trùng bền vững ở hệ thống nhận.

## 2. Ví dụ failure window

|Bước|Spark|Hệ thống bên ngoài|
|-|-|-|
|1|Gửi request của batch 5|Nhận request|
|2|Chưa ghi nhận batch hoàn thành|Đã tạo ticket T001|
|3|Crash|Ticket T001 vẫn tồn tại|
|4|Khởi động lại từ checkpoint, replay batch 5|Nhận lại request|
|5|Hoàn thành batch|Có thể tạo T002 nếu không chống trùng|

Đây là tình huống giả định để giải thích giới hạn của checkpoint, không phải kết quả quan sát ticket trùng trong Lab 4.

## 3. Liên hệ với Lab 4

Theo cấu trúc mã nguồn đã phân tích của nhánh `Hanh/task-A`:

|File / hàm|Vai trò|
|-|-|
|`tools/stream\\_decisions.py` — `submit\\_batch()`|Gửi decision proposals từ Spark qua HTTP|
|`src/action\\_server.py`|Tiếp nhận HTTP request|
|`src/action\\_core.py` — `propose()`|Xử lý proposal và chống trùng decision|
|`templates/decision\\_impl.py` — `make\\_action\\_key()`|Tạo khóa định danh hành động nghiệp vụ|
|`src/action\\_core.py` — `dispatch()`|Chuyển hành động đã được duyệt tới Receiver|

Luồng xử lý:

```mermaid
flowchart TD
    A\\[Spark micro-batch] --> B\\[HTTP decision proposal]
    B --> C\\[Action Server: decision\\_id]
    C --> D\\[Independent review and approval]
    D --> E\\[Transactional Outbox]
    E --> F\\[Idempotent Receiver: action\\_key]
    F --> G\\[Ticket]
```

Spark không trực tiếp tạo ticket trong luồng Lab 4. Proposal phải được review, approve và dispatch trước khi tạo ticket. `decision\\_id` bảo vệ cấp proposal, còn `action\\_key` bảo vệ cấp hành động nghiệp vụ. Hai khóa này phục vụ hai ranh giới xử lý khác nhau.

## 4. Demo đề xuất

* 0:00–0:30: Chỉ vị trí gửi proposal và cấu hình checkpoint trong `tools/stream\\_decisions.py`.
* 0:30–1:15: Giải thích failure window giữa HTTP request thành công và Spark commit batch; trình bày kết quả replay nếu đã chạy trên môi trường tích hợp.
* 1:15–2:00: Chỉ cơ chế chống trùng trong `propose()` và giải thích vì sao Receiver còn cần `action\\_key`.

Khi chạy demo, đối chiếu số decision duy nhất trước và sau khi gửi lại cùng proposal. Không xóa checkpoint của môi trường chung để thử nghiệm. Chỉ trình bày kết quả thực sự quan sát được.
