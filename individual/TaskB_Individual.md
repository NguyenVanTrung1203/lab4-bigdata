# Individual B — Historical Baseline (T1)

## Role question

**Why must the cutoff check `ingest_time_utc` in addition to `event_time_utc`?**

## 1. Trả lời

Baseline phải được xây chỉ từ những gì hệ thống **thực sự đã biết** tại thời điểm cutoff
`2026-02-09T00:00:00Z`. Một quan sát có hai mốc thời gian:

- `event_time_utc`: lúc cảm biến **đo**;
- `ingest_time_utc`: lúc dữ liệu **đến** Lakehouse.

Nếu chỉ lọc theo `event_time_utc`, một dòng đo lúc `2026-02-08T23:00:00Z` (trước cutoff) nhưng do mất mạng
mà đến lúc `2026-02-10T08:00:00Z` (sau cutoff) vẫn lọt vào baseline. Ở thời điểm cutoff, dòng đó **chưa tồn tại**
trong hệ thống. Đưa nó vào là **rò rỉ dữ liệu tương lai (leakage)**: baseline "biết trước" điều mà một hệ thống
chạy thật không thể biết. Khi tái hiện (replay) hoặc đánh giá, kết quả sẽ đẹp hơn thực tế và không lặp lại được.

Vì vậy điều kiện đúng là **cả hai**:

```text
event_time_utc  < cutoff   AND   ingest_time_utc < cutoff
```

Ngược lại, dòng **trễ nhưng cũ** (`is_late = True`, cả hai mốc đều trước cutoff, ví dụ ngày 02/02) là dữ liệu quá khứ
hợp lệ và **phải giữ lại**. Bỏ chúng đi sẽ làm baseline lệch về phía dữ liệu đến đúng giờ.

Đây là nguyên tắc **bitemporal**: "đúng về thời gian sự kiện" chưa đủ, còn phải "đúng về thời gian hệ thống biết".

## 2. Ví dụ và bằng chứng thực tế

| Dòng | event_time_utc | ingest_time_utc | Lọc chỉ theo event | Lọc theo cả hai (đúng) |
|---|---|---|---|---|
| R000381 (late hợp lệ) | 2026-02-02T03:10:30Z | 2026-02-02T03:40:30Z | giữ | **giữ** |
| Dòng đến muộn sau sự cố mạng | 2026-02-08T23:00:00Z | 2026-02-10T08:00:00Z | giữ ❌ (leak) | **ValueError** |

Chạy thật `fit_baseline` với Silver + 1 dòng đến muộn như trên:

```text
ValueError: timestamp at or after cutoff
```

`fit_baseline` **raise `ValueError`**, không âm thầm bỏ dòng. Silver đầu vào phải sạch sẵn; nếu có dòng vi phạm
thì đó là lỗi pipeline cần lộ ra, không phải chuyện để "lọc giúp".

Trên dữ liệu Silver thật (9.710 dòng): mốc lớn nhất `history_max_event = 2026-02-06T01:40:00Z`,
`history_max_ingest = 2026-02-06T01:41:00Z`, đều trước cutoff. **220 dòng `is_late` hợp lệ được giữ.**

## 3. Thuật toán `fit_baseline`

1. Duyệt từng dòng. `raise ValueError` nếu: `record_id` trùng; `event_time_utc` **hoặc** `ingest_time_utc` ≥ cutoff;
   nhiệt độ NaN/Inf hoặc ngoài `[-30, 60]`. Timestamp phải có múi giờ và được đổi về UTC trước khi so sánh.
2. Gom theo `sensor_id`, toàn bộ bằng `Decimal`:

```text
median_s = median(temperature_c)                      # số chẵn: trung điểm 2 giá trị giữa
MAD_s    = median(|temperature_c - median_s|)
scale_s  = max(Decimal("1.4826") * MAD_s, Decimal("0.50"))
```

3. Chỉ làm tròn `ROUND_HALF_UP` **khi xuất chuỗi**: `median_c`, `mad_c` 2 chữ số; `scale_c` 6 chữ số.
   Không loại cảm biến `n < 30` (việc HOLD là của `score_event`).

Vì sao Median/MAD: một vài giá trị đột biến làm Mean/Std lệch mạnh, còn Median/MAD hầu như không đổi.
Hệ số `1.4826 × MAD` xấp xỉ độ lệch chuẩn khi dữ liệu phân phối chuẩn. Floor `0.50` tránh chia cho số quá nhỏ
khi cảm biến gần như không dao động.

## 4. Kết quả

| Chỉ tiêu | Giá trị |
|---|---|
| Preflight | 15/15 checksum |
| Silver | 9.710 dòng → 20/20 cảm biến, tổng `n = 9.710` |
| S01 | `n = 486`, `median_c = 22.10`, `mad_c = 2.00`, `scale_c = 2.965200` |
| Late hợp lệ giữ lại | 220 |
| Test Task B | 9/9 OK |
| Gold weighted mean | zone-1 22.312346 · zone-2 22.813580 · zone-3 23.313196 · zone-4 23.397938 |

Gold được tính **có trọng số**: `site_mean = Σ sum_temperature_c / Σ n_observations`, không lấy trung bình của các
trung bình ngày. 20/20 nhóm (site × ngày) khớp Silver.

## 5. Liên hệ mã nguồn

| File | Vai trò |
|---|---|
| `templates/decision_impl.py` — `fit_baseline()` | Hàm B viết |
| `tests/test_task_b_baseline.py` | 9 test: median chẵn/lẻ, floor, half-up, cutoff từng timestamp + múi giờ, trùng ID, nhiệt độ lỗi, giữ late |
| `schemas/decision_contract.json` | `fit_cutoff_utc`, `mad_scale`, `scale_floor_c`, khoảng nhiệt độ |
| `work/baseline.json`, `work/input_check.json` | Output dùng cho C (T2) |

Commit: `4d4df4f` (feat: complete task B historical baseline), `5091134` (simplify, có sự đồng ý của B).

## 6. Kịch bản demo 2 phút

1. Mở `fit_baseline`, chỉ dòng kiểm tra **hai** timestamp với cutoff.
2. Chạy `python -m unittest tests.test_task_b_baseline -v` (9/9), nhấn vào `test_cutoff_each_timestamp_and_timezone`.
3. Chạy `python tools/run_lab.py baseline --trusted-manifest manifests/inputs_convenience.json` và mở S01 trong `work/baseline.json`.
4. Kể ví dụ dòng đo 08/02 23:00 nhưng đến 10/02 08:00 → `ValueError`.

## 7. Câu hỏi phụ có thể gặp

- *Sao không lọc bỏ dòng xấu cho tiện?* Lọc âm thầm che giấu lỗi upstream. Contract yêu cầu fail rõ ràng.
- *Sao không làm tròn median trước rồi mới tính MAD?* Làm tròn sớm sai số lan sang MAD và scale; chỉ làm tròn khi xuất.
- *Sao S01 là 486 mà đề ghi 485?* Số trong đề chỉ là ví dụ; dữ liệu thật có 486 dòng cho S01.
