# Individual C — Scoring, Evaluation & Threshold Selection (T2)

## Role question

**How can Eligible Recall rise while End-to-End Recall drops?**

## 1. Trả lời

Hai loại recall có **mẫu số khác nhau**:

```text
recall (eligible)  = tp / (tp + fn)          # chỉ tính trên dòng ALERT / NORMAL
end_to_end_recall  = tp / positive_total     # positive_total = tp + fn + held_positive
```

Dòng bị route **HOLD** (trễ > 900 s, giá trị không hợp lệ, thiếu baseline) không bao giờ thành `tp` hay `fn`.
Chúng **biến mất khỏi mẫu số** của eligible recall, nhưng **vẫn nằm trong mẫu số** của end-to-end recall.

Vì vậy, khi nhiều sự cố thật bị HOLD hơn (ví dụ mạng chập chờn làm dữ liệu đến trễ), các ca *khó* (thường là `fn`)
bị đẩy ra khỏi tập eligible. Kết quả: eligible recall **tăng**, còn end-to-end recall **giảm**, vì hệ thống
thực tế bắt được ít sự cố hơn.

Ví dụ 10 sự cố thật:

| Tình huống | tp | fn | held_positive | Eligible recall | End-to-end recall |
|---|---:|---:|---:|---:|---:|
| Ban đầu | 8 | 2 | 0 | 8/10 = **0.80** | 8/10 = **0.80** |
| 2 ca `fn` + 1 ca `tp` bị HOLD vì trễ | 7 | 0 | 3 | 7/7 = **1.00 ↑** | 7/10 = **0.70 ↓** |

Bài học: chỉ báo cáo eligible recall là **tự đánh giá cao chính mình**. Phải báo cáo cả hai, cùng với `coverage` và
`held_positive`, để thấy phần sự cố mà hệ thống "né" bằng cách HOLD.

## 2. Bằng chứng trên Validation (ngưỡng 1.50)

| Chỉ số | Giá trị |
|---|---|
| n / eligible / hold | 600 / 580 / 20 |
| positive_total / held_positive | 90 / 4 |
| tp / fp / tn / fn | 85 / 32 / 462 / 1 |
| **Eligible recall** | 85 / 86 = **0.9884** |
| **End-to-end recall** | 85 / 90 = **0.9444** |
| coverage | 0.9667 |

4 sự cố thật bị HOLD (`LATE_FOR_ACTION`, đều trễ đúng 1.200 s > 900 s). Score **vẫn được giữ**, nhưng không được ALERT:

| record_id | Sensor | °C | score | event → ingest |
|---|---|---:|---:|---|
| L4V000230 | S10 | 13.64 | 3.156617 | 08:55:09 → 09:15:09 |
| L4V000424 | S04 | 17.63 | 1.608660 | 09:45:03 → 10:05:03 |
| L4V000471 | S11 | 34.06 | 3.696209 | 09:55:10 → 10:15:10 |
| L4V000514 | S14 | 30.64 | 2.441657 | 10:05:13 → 10:25:13 |

Cả 4 đều có score ≥ 1.50: nếu đến đúng giờ thì chúng đã là `tp`. Đây chính là khoảng cách 0.9884 → 0.9444.
Ca `fn` duy nhất là `L4V000041` (score 1.379334 < 1.50).

## 3. Chọn ngưỡng bằng chi phí

```text
cost_units = 50·fn + 10·fp + 2·alerts + 10·hold        cost = cost_units / 10
```

| Ngưỡng | tp | fp | fn | alerts | cost_units |
|---|---:|---:|---:|---:|---:|
| **1.50** | 85 | 32 | 1 | 117 | **804** ✅ |
| 2.00 | 82 | 23 | 4 | 105 | 840 |
| 2.50 | 61 | 16 | 25 | 77 | 1764 |
| 3.00 | 47 | 10 | 39 | 57 | 2364 |
| 3.50 | 27 | 4 | 59 | 31 | 3252 |
| `never_alert` | 0 | 0 | 86 | 0 | 4500 |
| `temperature_ge_30` | 38 | 12 | 48 | 50 | 2820 |

Kiểm tra tay: `50·1 + 10·32 + 2·117 + 10·20 = 804`. Ngưỡng 1.50 thắng dù precision thấp nhất (0.7265),
vì bỏ sót 1 sự cố (50) đắt gấp 5 lần báo nhầm 1 lần (10). Hai phương án đối chứng cho thấy quy tắc robust z-score
tốt hơn hẳn "không báo gì" và "chỉ báo khi ≥ 30 °C". Quy tắc thứ hai bỏ sót các ca **lạnh bất thường**,
vì score là hai phía `|temp − median|`.

Tie-break khi hoà `cost_units`: `fn` thấp hơn → `fp` thấp hơn → ngưỡng cao hơn. Ngưỡng chọn **chỉ trên Validation**,
sau đó khoá vào `candidate_policy.json`. Không bao giờ chỉnh lại dựa trên Test.

## 4. `score_event`: thứ tự ưu tiên

| Bước | Điều kiện | route / reason | score |
|---|---|---|---|
| 1 | Không có baseline hoặc `n < 30` | HOLD / `INSUFFICIENT_BASELINE` | `None` |
| 2 | Không đọc được, NaN/Inf, ngoài [-30, 60] | HOLD / `INVALID_VALUE` | `None` |
| — | `score = round_half_up(\|temp − median_c\| / scale_c, 6)` | | |
| 3 | `ingest − event > 900 s` | HOLD / `LATE_FOR_ACTION` | **giữ score** |
| 4 | Đúng hạn, `score ≥ threshold` | ALERT / `THRESHOLD` | score |
| 5 | Đúng hạn, `score < threshold` | NORMAL / `BELOW_THRESHOLD` | score |

Điểm dễ sai: dùng `Decimal`, không dùng `float`; làm tròn **trước** khi so với ngưỡng; `=` ngưỡng vẫn là ALERT;
trễ đúng 900 s vẫn đúng hạn.

`evaluate` raise `ValueError` khi `record_id` trùng, lệch 1-1 với labels, hoặc nhãn ngoài `{0, 1}`.
Mẫu số bằng 0 thì trả `None`. Kết quả có đủ 17 khoá.

## 5. Liên hệ mã nguồn

| File | Vai trò |
|---|---|
| `templates/decision_impl.py` — `score_event()`, `evaluate()` | Hai hàm C viết |
| `tests/test_public.py` | 6 test của C: threshold equality, below, late, missing baseline, denominators, label mismatch |
| `tools/run_lab.py calibrate` | Chạy 5 ngưỡng + 2 comparator |
| `work/validation_report.json`, `work/candidate_policy.json` | Output của T2 |

Commit: `4ee886c` (task C finished).

## 6. Kịch bản demo 2 phút

1. Mở `score_event`, đi qua 5 bước ưu tiên; chỉ chỗ dòng LATE vẫn giữ score.
2. Chạy 6 test của C (`python -m unittest discover -s tests -p test_public.py -v`).
3. Chạy `calibrate`, mở bảng ngưỡng trong `work/validation_report.json`, tính tay `cost_units = 804`.
4. Chỉ 4 ca held_positive và giải thích 0.9884 so với 0.9444.

## 7. Câu hỏi phụ có thể gặp

- *Sao không lấy F1 cao nhất?* F1 coi `fp` và `fn` ngang nhau. Bài toán vận hành thì bỏ sót đắt hơn, nên dùng cost proxy.
- *Sao HOLD lại có cost (10)?* HOLD vẫn cần người xem lại thủ công. HOLD không miễn phí, nên không thể HOLD mọi thứ để né `fn`.
- *Nhãn validation có phải ground truth sự cố thật?* Không. Đó là các episode bất thường tổng hợp (cả nóng lẫn lạnh)
  được chèn vào, nên kết luận chỉ có giá trị trong sandbox.
