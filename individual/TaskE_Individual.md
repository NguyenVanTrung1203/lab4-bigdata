# Individual E — Analyst / Audit Verifier

## Role question

**If an attacker edits Entry 1 and rehashes the whole chain, how is it caught?**

## 1. Trả lời

Hash chain chỉ chứng minh được **tính nhất quán nội bộ**: mỗi entry chứa `prev_hash` của entry trước,
và `hash` của nó là SHA-256 của toàn bộ nội dung còn lại. Nếu chỉ sửa Entry 1, hash của Entry 1 đổi,
Entry 2 không còn trỏ đúng, nên chain gãy ngay.

Kẻ tấn công có quyền ghi toàn bộ log có thể sửa Entry 1 rồi **tính lại hash cho cả chain**. Khi đó mọi
liên kết `prev_hash` đều khớp và `verify_audit(forged, anchor_of(forged))` trả về `True`. Vì vậy chain
tự nó không đủ.

Điều bắt được tấn công là **Anchor độc lập**: `{"count", "last_hash"}` được xuất ra *trước* khi bị tấn công
và lưu ngoài tầm với của người sửa log (file `ta_anchor.json` riêng, do role `owner` xuất, có thể
gửi cho giảng viên, commit vào git, in ra giấy…). Vì `last_hash` phụ thuộc vào mọi byte của mọi entry
trước nó, sửa Entry 1 bắt buộc đổi hash cuối. `verify_audit` so sánh hash cuối tính lại với
`anchor["last_hash"]`, nên lệch → `False`.

Bằng chứng thật trong lần chạy của E:

| | `last_hash` |
|---|---|
| Anchor độc lập | `f90f6af3c592c2d1…` |
| Chain đã sửa `actor` Entry 1 + rehash | `d927544664f6dfb5…` |

Giới hạn: nếu kẻ tấn công **cũng sửa được anchor** thì không phát hiện được. Anchor chỉ có giá trị khi
được lưu ở nơi tách biệt về quyền (separation of duties), lý tưởng là nhiều bản ở nhiều nơi.

## 2. Bốn trường hợp G12

```mermaid
flowchart LR
    A[events, anchor] --> B{count == len?}
    B -- no --> F[False: truncated]
    B -- yes --> C{each prev_hash and seq ok?}
    C -- no --> F2[False: reorder / delete]
    C -- yes --> D{recomputed hash == stored?}
    D -- no --> F3[False: edited]
    D -- yes --> E{final hash == anchor.last_hash?}
    E -- no --> F4[False: full rehash]
    E -- yes --> T[True]
```

## 3. Liên hệ mã nguồn

| File | Vai trò |
|---|---|
| `templates/audit_impl.py` — `verify_audit()` | Hàm E tự viết |
| `tests/test_task_e_audit.py` | 11 test, dùng `common.digest` của server làm oracle |
| `src/action_core.py` — `append()` / `anchor()` | Cách server ghi chain và xuất anchor |
| `tools/audit_challenge.py` | Tạo 4 bản sửa và gọi `verify_audit` |
| `tools/build_dashboard.py` | Từ chối render nếu `verify_audit` = False; ghi OpenLineage |

## 4. Kết quả

- Unit test: 29/29 OK (11 của E).
- G02: analyst review → HTTP 403 `role required: reviewer`.
- G12: 4/4 case pass, anchor `count = 619`.
- Dashboard: 6/6 section, 3 ticket, lineage START/COMPLETE chung `runId`.
- 0 token trong evidence.

## 5. Kịch bản demo 2 phút

1. Mở `templates/audit_impl.py`, giải thích 4 kiểm tra (count, prev_hash/seq, hash, last_hash).
2. Chạy `python -m unittest tests.test_task_e_audit -v`.
3. Chạy `audit_challenge.py`, chỉ ra `rehash_with_old_anchor = False`.
4. Mở `dashboard.html`, đi qua 6 section và 2 dòng lineage.

## 6. Hỗ trợ bên ngoài

Có dùng trợ lý AI (Claude Code) để soạn code và tài liệu. E tự kiểm chứng bằng: chạy lại toàn bộ test,
đối chiếu cách tính hash với `src/action_core.py::append`, và chạy `audit_challenge.py` trên log thật của server.
