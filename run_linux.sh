#!/usr/bin/env bash
# Lab 4: chạy toàn bộ T1 -> T5 trên Linux/WSL trong MỘT lần, rồi đóng gói nộp bài.
# Cách dùng (trong thư mục repo, venv đã bật):   bash run_linux.sh team-01
# Xem LINUX_RUN.md để cài Java 17 + PySpark 4.0.1 trước.
set -euo pipefail

TEAM="${1:-team-01}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
MANIFEST="manifests/inputs_convenience.json"
PORT=8765
URL="http://127.0.0.1:$PORT"
SERVER_LOG="${TMPDIR:-/tmp}/lab4_server.log"   # để NGOÀI work/ để không bị đóng gói
PY="${PYTHON:-python3}"
SERVER_PID=""

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die()  { printf '\n\033[1;31mLỖI: %s\033[0m\n' "$*" >&2; exit 1; }
tok()  { tr -d '[:space:]' < "work/sandbox/tokens/$1.token"; }

cleanup() {
  if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# ---------------------------------------------------------------- 0. Môi trường
step "0. Kiểm tra môi trường"
command -v "$PY" >/dev/null || die "không thấy $PY"
"$PY" - <<'EOF' || die "cần Python >= 3.10"
import sys; print("Python", sys.version.split()[0]); sys.exit(sys.version_info < (3, 10))
EOF
# Spark 4.0.1 chỉ chạy với Java 17 hoặc 21. Java 23+ lỗi "getSubject is not supported".
java_major() { "$1" -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1; }
JAVA_BIN=""
for cand in "${JAVA_HOME:+$JAVA_HOME/bin/java}" /usr/lib/jvm/java-17-openjdk-*/bin/java \
            /usr/lib/jvm/java-21-openjdk-*/bin/java "$(command -v java || true)"; do
  [[ -n "$cand" && -x "$cand" ]] || continue
  case "$(java_major "$cand")" in 17|21) JAVA_BIN="$cand"; break ;; esac
done
[[ -n "$JAVA_BIN" ]] || die "Spark 4.0.1 cần Java 17 hoặc 21 (Java 23+ báo 'getSubject is not supported').
  Cài: sudo apt install -y openjdk-17-jdk   rồi chạy lại script."
export JAVA_HOME="$(dirname "$(dirname "$(readlink -f "$JAVA_BIN")")")"
export PATH="$JAVA_HOME/bin:$PATH"
echo "Java $(java_major "$JAVA_BIN")  (JAVA_HOME=$JAVA_HOME)"
"$PY" -c "import sys; sys.exit(sys.version_info >= (3, 14))" \
  || echo "CẢNH BÁO: PySpark 4.0.1 chính thức hỗ trợ Python 3.9-3.13; nếu Spark lỗi hãy dùng venv Python 3.12/3.13"
"$PY" -c "import pyspark,sys; print('PySpark', pyspark.__version__); sys.exit(pyspark.__version__!='4.0.1')" \
  || die "cần PySpark 4.0.1 trong venv: pip install pyspark==4.0.1"
if "$PY" - "$PORT" <<'EOF'
import socket, sys
s = socket.socket(); s.settimeout(1)
sys.exit(0 if s.connect_ex(("127.0.0.1", int(sys.argv[1]))) == 0 else 1)
EOF
then die "port $PORT đang bị chiếm (server cũ còn chạy?). Tắt nó: pkill -f action_server.py"; fi

# ------------------------------------------------- 1. Sửa xuống dòng cho input
step "1. Đồng bộ ký tự xuống dòng của 15 file input với manifest"
# Manifest cần CSV dạng CRLF và JSON dạng LF; git trên Linux checkout tất cả dạng LF.
"$PY" - "$MANIFEST" <<'EOF'
import hashlib, json, pathlib, sys
fixed = 0
for e in json.load(open(sys.argv[1]))["files"]:
    p = pathlib.Path(e["path"]); raw = p.read_bytes()
    ok = lambda b: len(b) == e["bytes"] and hashlib.sha256(b).hexdigest() == e["sha256"]
    if ok(raw):
        continue
    lf = raw.replace(b"\r\n", b"\n")
    for cand in (lf, lf.replace(b"\n", b"\r\n")):
        if ok(cand):
            p.write_bytes(cand); fixed += 1; break
    else:
        sys.exit(f"{e['path']} khác manifest cả khi đổi LF/CRLF -> dữ liệu bị sửa, hãy git checkout lại")
print(f"đã sửa {fixed} file")
EOF

# --------------------------------------------------------- 2. Bắt đầu sạch
step "2. Xoá work/ cũ để chạy mới hoàn toàn"
if [[ -d work ]]; then
  read -r -p "Xoá thư mục work/ hiện có? [y/N] " ans
  [[ "$ans" =~ ^[Yy]$ ]] || die "dừng theo yêu cầu"
  rm -rf work
fi

# ------------------------------------------------------- 3. T1 + T2 + khoá
step "3. Unit test, preflight, baseline, calibrate, init_sandbox"
"$PY" -m unittest discover -s tests
"$PY" tools/run_lab.py preflight --trusted-manifest "$MANIFEST"
"$PY" tools/run_lab.py baseline  --trusted-manifest "$MANIFEST"
"$PY" tools/run_lab.py calibrate --trusted-manifest "$MANIFEST" --team "$TEAM"
"$PY" tools/init_sandbox.py

# ------------------------------------------------------------ 4. Server
step "4. Bật Action Server (log: $SERVER_LOG)"
"$PY" src/action_server.py --config work/sandbox/service_config.json \
  --state work/sandbox/databases --port "$PORT" >"$SERVER_LOG" 2>&1 &
SERVER_PID=$!
for _ in $(seq 1 30); do
  if "$PY" - "$URL" <<'EOF'
import sys, urllib.request, urllib.error
try: urllib.request.urlopen(sys.argv[1] + "/snapshot", timeout=1)
except urllib.error.HTTPError: sys.exit(0)   # 401 = server đã lên
except Exception: sys.exit(1)
EOF
  then break; fi
  kill -0 "$SERVER_PID" 2>/dev/null || { cat "$SERVER_LOG"; die "server thoát sớm"; }
  sleep 1
done
echo "server PID $SERVER_PID"

# ------------------------------------------------------------ 5. T3 Spark
step "5. T3: 3 lần chạy Spark (first / restart / replay)"
export LAB4_PRODUCER_TOKEN="$(tok producer)"
"$PY" tools/stream_decisions.py --mode spark --trusted-manifest "$MANIFEST" --checkpoint work/checkpoint-1 --label first
"$PY" tools/stream_decisions.py --mode spark --trusted-manifest "$MANIFEST" --checkpoint work/checkpoint-1 --label restart
"$PY" tools/stream_decisions.py --mode spark --trusted-manifest "$MANIFEST" --checkpoint work/checkpoint-2 --label replay
unset LAB4_PRODUCER_TOKEN

# ------------------------------------------------------- 6. T4 G01-G06
step "6. T4: probe G01-G06"
probe() { LAB4_TOKEN="$(tok "$1")" "$PY" tools/probe_governance.py "$2" --out "work/$3.json"; }
probe analyst  bad-token       G01
probe analyst  viewer-review   G02
probe producer self-review     G03
probe producer changed-payload G04
probe reviewer short-reason    G05
probe reviewer nonalert-review G06

# ------------------------------------------------ 7. G07 + snapshot trước duyệt
step "7. G07: dispatch trước khi duyệt (phải delivered=0), snapshot pre_review"
LAB4_TOKEN="$(tok operator)" "$PY" tools/action_client.py dispatch --out work/before_approval.json
LAB4_TOKEN="$(tok reviewer)" "$PY" tools/action_client.py snapshot --out work/pre_review.json

# ------------------------------------------------------------ 8. G08 review
step "8. G08: reviewer duyệt 3 ALERT, từ chối 2 ALERT"
PLAN="$(mktemp)"
"$PY" - work/pre_review.json >"$PLAN" <<'EOF'
import json, sys
from datetime import datetime
ds = json.load(open(sys.argv[1]))["result"]["decisions"]
alerts = [d for d in ds if d["status"] == "PENDING" and d["payload"]["route"] == "ALERT"]
alerts.sort(key=lambda d: float(d["payload"]["score"]), reverse=True)
if len(alerts) < 5:
    sys.exit("không đủ 5 ALERT đang PENDING")
def lag(e):
    t = lambda s: datetime.fromisoformat(s.replace("Z", "+00:00"))
    return int((t(e["ingest_time_utc"]) - t(e["event_time_utc"])).total_seconds())
picks = [("yes", d) for d in alerts[:3]] + [("no", d) for d in alerts[-2:]]
for approve, d in picks:
    p, e = d["payload"], d["payload"]["event"]
    if approve == "yes":
        reason = (f"Approve {e['record_id']}: {e['sensor_id']} at {e['site']} read {e['temperature_c']} C, "
                  f"robust score {p['score']} far above 1.50, on time ({lag(e)} s), source row {e['source_row']} checked")
    else:
        reason = (f"Reject {e['record_id']}: {e['sensor_id']} at {e['site']} read {e['temperature_c']} C, "
                  f"score {p['score']} only marginally above 1.50; not strong enough to dispatch a ticket")
    print(f"{d['id']}\t{approve}\t{reason}")
EOF
i=0
while IFS=$'\t' read -r did approve reason; do
  i=$((i + 1))
  echo "review_0$i: approve=$approve  $reason"
  LAB4_TOKEN="$(tok reviewer)" "$PY" tools/action_client.py review \
    --decision-id "$did" --approve "$approve" --reason "$reason" --out "work/review_0$i.json"
done <"$PLAN"
rm -f "$PLAN"
[[ $i -eq 5 ]] || die "chỉ có $i review"

# ------------------------------------------------- 9. G09-G11 khôi phục
step "9. G09-G11: pause/blocked/resume, lỗi sau effect, khôi phục, dispatch lặp"
export LAB4_TOKEN="$(tok operator)"
"$PY" tools/action_client.py pause    --out work/paused.json
"$PY" tools/action_client.py dispatch --out work/blocked.json || echo "(409 là ĐÚNG: đang pause)"
"$PY" tools/action_client.py resume   --out work/resumed.json
"$PY" tools/action_client.py dispatch --fail-after-effect --out work/failure.json || echo "(503 là ĐÚNG: lỗi sau khi receiver commit)"
"$PY" tools/action_client.py dispatch --out work/recovered.json
"$PY" tools/action_client.py dispatch --out work/repeated.json

# ------------------------------------------------- 10. T5 snapshot + anchor
step "10. T5: snapshot + anchor (SAU CÙNG, không gọi server nữa)"
"$PY" tools/action_client.py snapshot --out work/final_snapshot.json
"$PY" tools/action_client.py anchor   --out work/ta_anchor.json
unset LAB4_TOKEN
cleanup; SERVER_PID=""
echo "đã tắt server"

step "11. G12 audit_challenge + dashboard"
"$PY" tools/audit_challenge.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json
"$PY" tools/build_dashboard.py --snapshot work/final_snapshot.json --anchor work/ta_anchor.json

# ---------------------------------------------------------- 12. Kiểm tra
step "12. Tự kiểm tra kết quả"
"$PY" - <<'EOF'
import json, pathlib
W = pathlib.Path("work"); J = lambda n: json.loads((W / n).read_text())
rows = []
def chk(name, cond, detail): rows.append((name, bool(cond), detail))
runs = {l: J(f"stream_run_{l}.json") for l in ("first", "restart", "replay")}
tot = lambda r, k: sum(b.get(k, 0) for b in r["batches"])
for l, r in runs.items():
    chk(f"T3 {l}", r["runtime"]["mode"] == "spark",
        f"mode={r['runtime']['mode']} new={tot(r,'new_decisions')} replay={tot(r,'replays')}")
chk("T3 first=600", tot(runs["first"], "new_decisions") == 600, "")
chk("T3 restart=0", tot(runs["restart"], "new_decisions") == 0 and tot(runs["restart"], "replays") == 0, "")
chk("T3 replay=600", tot(runs["replay"], "replays") == 600, "")
for l in ("first", "restart", "replay"):
    chk(f"stream_progress_{l}", (W / f"stream_progress_{l}.json").exists(), "")
for g in ("G01", "G02", "G03", "G04", "G05", "G06"):
    d = J(f"{g}.json"); chk(g, d["passed"], f"HTTP {d['observed']}")
chk("G07", J("before_approval.json")["result"].get("delivered") == 0, str(J("before_approval.json")["result"]))
chk("G09", J("blocked.json")["http_status"] == 409, f"HTTP {J('blocked.json')['http_status']}")
chk("G10", J("failure.json")["http_status"] == 503, f"HTTP {J('failure.json')['http_status']}")
rec = J("recovered.json")["result"]
chk("G11 recovered", rec.get("delivered") == 3 and rec.get("receiver_deduplicated") == 1, str(rec))
chk("G11 repeated", J("repeated.json")["result"].get("delivered") == 0, str(J("repeated.json")["result"]))
snap = J("final_snapshot.json")["result"]
st = [d["status"] for d in snap["decisions"]]
chk("600 decisions", len(st) == 600, str(len(st)))
approved = st.count("APPROVED") + st.count("DISPATCHED")   # sau dispatch, APPROVED -> DISPATCHED
chk("3 duyệt / 2 từ chối", approved == 3 and st.count("REJECTED") == 2,
    f"{approved} / {st.count('REJECTED')}")
chk("3 tickets", len(snap["tickets"]) == 3, str(len(snap["tickets"])))
anc = J("ta_anchor.json")["result"]
chk("anchor == audit", anc["count"] == len(snap["audit"]), f"count={anc['count']} audit={len(snap['audit'])}")
ac = J("audit_challenge.json")
chk("G12 4/4", all(c["pass"] for c in ac) and len(ac) == 4, ", ".join(f"{c['case']}={c['observed']}" for c in ac))
chk("dashboard", (W / "dashboard.html").exists(), "")
for name, ok, detail in rows:
    print(f"  [{'OK ' if ok else 'SAI'}] {name:26} {detail}")
bad = [n for n, ok, _ in rows if not ok]
print("\nTẤT CẢ ĐẠT" if not bad else f"\nCÒN {len(bad)} MỤC SAI: {', '.join(bad)}")
raise SystemExit(1 if bad else 0)
EOF

step "13. Đóng gói"
"$PY" tools/pack_submission.py --team "$TEAM"
echo
echo "Xong. Việc còn lại: điền templates/governance_tests.csv, contributions.csv, report.md (đường dẫn trỏ work/),"
echo "rồi chạy lại:  $PY tools/pack_submission.py --team $TEAM"
