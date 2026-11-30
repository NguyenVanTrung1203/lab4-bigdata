# 📦 Hướng dẫn nộp bài Lab 4

> Đọc hết trước khi chạy. Phần lớn lỗi mất điểm đến từ việc **ghép file của nhiều máy** hoặc **sửa code sau khi khoá**.

## 0. Nguyên tắc quan trọng nhất

1. **Một máy, một lần chạy cuối, một sandbox.** Zip nộp chỉ gồm `templates/` + `work/`. Grader đối chiếu chéo:
   `decision_code_sha256` (code ↔ `candidate_policy.json` ↔ `lock_receipt.json`), `policy_id` (snapshot ↔ policy),
   600 decision, 3 ticket, 2 REJECTED, `count/last_hash` của anchor ↔ snapshot. File `work/` của máy khác
   (`evidence/taskA`, `evidence/taskD-local`, `evidence/taskE`) **không được trộn vào**. Chúng chỉ là bằng chứng
   cá nhân trên GitHub.
2. **Máy chạy cuối phải có Spark** (Java 17/21 + PySpark 4.0.1). Máy của A đã chạy được. `--mode python` sẽ thiếu
   `stream_progress_*.json` và bị trừ điểm T3.
3. **Không sửa `templates/decision_impl.py` sau `init_sandbox.py`.** Nếu buộc phải sửa: chạy lại `calibrate`,
   `init_sandbox.py --reset`, rồi chạy lại **toàn bộ** từ bước 4.
4. **Không bao giờ nộp** `work/sandbox/` (token, SQLite) hay `work/checkpoint-*`. Packager tự loại các thư mục này,
   nhưng không được tự nén tay.

## 1. Chuẩn bị máy chạy cuối (A chủ trì, cả nhóm xem)

```powershell
git config --global core.autocrlf false        # tránh lỗi "input mismatch" trên Windows
git clone https://github.com/NguyenVanTrung1203/lab4-bigdata.git
cd lab4-bigdata
git pull                                       # đảm bảo đã merge PR của B, C, D, E vào main
# copy Lab4-Student-Starter.zip vào thư mục gốc
python setup_starter.py
Remove-Item -Recurse -Force work -ErrorAction SilentlyContinue   # bắt đầu sạch
```

## 2. T1–T2: kiểm tra code và khoá policy

```powershell
python -m unittest discover -s tests -v                                       # 29/29 OK
python tools/run_lab.py preflight --trusted-manifest manifests/inputs_convenience.json
python tools/run_lab.py baseline  --trusted-manifest manifests/inputs_convenience.json
python tools/run_lab.py calibrate --trusted-manifest manifests/inputs_convenience.json --team team-01
python tools/init_sandbox.py
```

Kỳ vọng: `Inputs verified.`, `Baseline written.`, `selected threshold = 1.50`.

## 3. Bật Action Server (terminal riêng, để chạy đến hết)

```powershell
python src/action_server.py --config work/sandbox/service_config.json --state work/sandbox/databases --port 8765
```

Từ đây, ở terminal chính, nạp token theo mẫu (đổi tên role cho từng bước):

```powershell
$env:LAB4_TOKEN = (Get-Content work/sandbox/tokens/operator.token).Trim()
```

## 4. Chạy theo **đúng thứ tự** này

| # | Ai | Token | Lệnh | Kỳ vọng |
|---|---|---|---|---|
| 1 | A | `LAB4_PRODUCER_TOKEN` = producer | `stream_decisions.py --mode spark ... --checkpoint work/checkpoint-1 --label first` | `new=600 replay=0` |
| 2 | A | producer | `... --checkpoint work/checkpoint-1 --label restart` (**không xoá checkpoint-1**) | `new=0 replay=0` |
| 3 | A | producer | `... --checkpoint work/checkpoint-2 --label replay` | `new=0 replay=600` |
| 4 | A | analyst (bất kỳ) | `probe_governance.py bad-token --out work/G01.json` | 401 |
| 5 | E | analyst | `probe_governance.py viewer-review --out work/G02.json` | 403 |
| 6 | A | producer | `probe_governance.py self-review --out work/G03.json` | 403 |
| 7 | A | producer | `probe_governance.py changed-payload --out work/G04.json` | 409 |
| 8 | D | reviewer | `probe_governance.py short-reason --out work/G05.json` | 400 |
| 9 | D | reviewer | `probe_governance.py nonalert-review --out work/G06.json` | 409 |
| 10 | D | operator | `action_client.py dispatch --out work/before_approval.json` | `delivered: 0` (G07) |
| 11 | D | reviewer | `action_client.py snapshot --out work/pre_review.json` | 600 decisions |
| 12 | D | reviewer | 5 lệnh `review` → `work/review_01..05.json`: **3 `--approve yes`, 2 `--approve no`**, lý do riêng cho từng record, ≥ 8 ký tự | APPROVED ×3, REJECTED ×2 |
| 13 | D | operator | `pause` → `dispatch --out work/blocked.json` → `resume` | 409 rồi 200 |
| 14 | D | operator | `dispatch --fail-after-effect --out work/failure.json` | 503 |
| 15 | D | operator | `dispatch --out work/recovered.json` rồi `--out work/repeated.json` | `delivered=3, dedup=1` rồi `delivered=0` |
| 16 | E | operator | `snapshot --out work/final_snapshot.json` rồi `anchor --out work/ta_anchor.json` | **làm sau cùng** |
| 17 | E | — | `audit_challenge.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json` | `Four audit cases passed.` |
| 18 | E | — | `build_dashboard.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json` | `audit verified` |

Lệnh đầy đủ của bước 1–3 nằm trong [README.md](README.md#bước-4-t3-3-lần-chạy-spark-a); bước 10–15 nằm trong [TaskD_Tutorial.md](TaskD_Tutorial.md).

> ⚠️ Mọi lệnh gọi server (kể cả probe và lệnh bị từ chối) đều ghi thêm entry audit. Nếu sau bước 16 lỡ gọi thêm
> lệnh nào, phải **chạy lại bước 16–18**, nếu không anchor sẽ lệch snapshot.

## 5. Điền tài liệu nhóm

- **`templates/governance_tests.csv`**: đủ 12 dòng, cột `observed` ghi HTTP và kết quả thật của lần chạy cuối.
  Cột `evidence_path` **phải trỏ vào `work/...`** vì grader chỉ có zip. Các dòng G05–G11 hiện trỏ vào
  `evidence/taskD-local/`; khi chạy cuối hãy đổi sang `work/G05.json`, `work/review_01.json`... và bỏ chữ `LOCAL`.
  G01, G03, G04 còn trống: A điền.
- **`templates/contributions.csv`**: đủ 5 dòng A–E. Dòng A còn trống.
- **`templates/report.md`** (≤ 4 trang): theo 6 mục có sẵn. Lấy số liệu từ chính `work/` của lần chạy cuối;
  ghi rõ đã dùng AI hỗ trợ và mỗi người tự kiểm chứng ra sao. **Không chép token** vào báo cáo.

## 6. Dọn `work/` rồi đóng gói

Packager gom **mọi file** trong `work/` (trừ sandbox/checkpoint), nên xoá file rác trước, ví dụ log server
hay file nháp:

```powershell
Get-ChildItem work -File | Where-Object { $_.Extension -notin '.json','.jsonl','.html' }   # xem có gì lạ
python tools/pack_submission.py --team team-01
```

Lấy đúng tên nhóm Portal cấp thay cho `team-01`, và dùng cùng tên đó ở lệnh `calibrate`.

**Chỉ được nộp khi** packager in:

```text
Created clean Portal submission package: Lab4_Submission_team-01.zip (... files)
All automated pre-submission KPI checks PASSED!
```

Nếu còn dòng `WARNINGS`, sửa cho hết. `stream_progress_*` thiếu nghĩa là chưa chạy Spark; `governance_tests.csv` /
`contributions.csv` còn trống thì điền cho đủ.

Kiểm tra lần cuối là zip không chứa bí mật:

```powershell
Expand-Archive Lab4_Submission_team-01.zip -DestinationPath check_zip -Force
Get-ChildItem check_zip -Recurse | Where-Object { $_.Name -match 'token|sqlite|checkpoint' }   # phải rỗng
Select-String -Path check_zip\* -Pattern (Get-Content work/sandbox/tokens/*.token) -List -Recurse   # phải rỗng
Remove-Item -Recurse check_zip
```

## 7. Nộp lên Portal

1. Upload **`Lab4_Submission_team-01.zip`** (chỉ một người nộp đại diện nhóm, nếu Portal không yêu cầu khác).
2. Phần cá nhân (30 điểm/người):
   - **10 điểm code:** link commit/file trong `contributions.csv`.
   - **10 điểm demo 2 phút:** live hoặc video, theo kịch bản trong `individual/Task{A..E}_Individual.md`.
   - **10 điểm câu hỏi vai trò:** ôn mục 1 của file individual.
3. **Không** upload `Lab4-Student-Starter.zip`, `work/sandbox/` hay thư mục `evidence/`.
4. Sau khi nộp: tag commit cuối trên GitHub (ví dụ `git tag lab4-submitted`) để đối chiếu nếu bị hỏi.

## 8. Checklist cuối

- [ ] Một máy có Spark, `work/` được tạo mới hoàn toàn trong một lần chạy.
- [ ] 29/29 test; ngưỡng 1.50; `decision_impl.py` không sửa sau `init_sandbox.py`.
- [ ] 3 lần Spark: 600 / 0 / replay 600; có đủ `stream_run_*` và `stream_progress_*` (3 + 3 file).
- [ ] G01–G06 pass; G07 = 0; 3 duyệt + 2 từ chối; 503 rồi 3 ticket, `dedup=1`; repeat = 0.
- [ ] Snapshot + anchor xuất **sau cùng**; G12 4/4; dashboard 6 phần; lineage 2 event.
- [ ] `governance_tests.csv` 12/12, `contributions.csv` 5/5, `report.md` ≤ 4 trang, đường dẫn evidence trỏ `work/`.
- [ ] `pack_submission.py` in `All automated pre-submission KPI checks PASSED!`.
- [ ] Zip không có token / SQLite / checkpoint.
