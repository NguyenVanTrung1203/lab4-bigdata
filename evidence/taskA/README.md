# Task A Evidence Handoff

These files are sanitized Task A evidence copied from `work/` for the next task member.

## Verified results

```text
first:   new=600, replay=0
restart: new=0,   replay=0
replay:  new=0,   replay=600
```

The Action Server still contains 600 unique decisions after all three Spark controls.

Governance probes owned by Member A:

```text
G03 self-review:     HTTP 403, passed=true
G04 changed-payload: HTTP 409, passed=true
```

## Artifact map

| File | Meaning |
|---|---|
| `input_check.json` | Input checksum/preflight result |
| `handoff.json` | Upstream handoff and cutoff metadata |
| `gold_context.json` | Gold context for baseline handoff |
| `baseline.json` | Per-sensor baseline used by scoring |
| `validation_report.json` | Validation metrics and threshold comparison |
| `candidate_policy.json` | Selected policy and code/data hashes |
| `lock_receipt.json` | Policy-lock receipt |
| `stream_run_*.json` | Spark batch/new/replay summaries |
| `stream_progress_*.json` | Spark Structured Streaming progress |
| `G03.json`, `G04.json` | Producer governance probe results |

## Next owner

Task D should continue with the running Action Server and use the reviewer/operator roles for G05-G11. Task E can use the final post-recovery snapshot for audit and dashboard work.

## Restoring the handoff in a fresh clone

The `work/` directory is intentionally ignored. To let the tools consume the non-secret handoff artifacts in a fresh clone, run from the project root:

```powershell
New-Item -ItemType Directory -Force .\work | Out-Null
Copy-Item .\evidence\taskA\input_check.json .\work\input_check.json
Copy-Item .\evidence\taskA\handoff.json .\work\handoff.json
Copy-Item .\evidence\taskA\gold_context.json .\work\gold_context.json
Copy-Item .\evidence\taskA\baseline.json .\work\baseline.json
Copy-Item .\evidence\taskA\validation_report.json .\work\validation_report.json
Copy-Item .\evidence\taskA\candidate_policy.json .\work\candidate_policy.json
python tools/init_sandbox.py
```

`init_sandbox.py` creates fresh local tokens, SQLite databases and `work/lock_receipt.json`. Do not copy tokens, SQLite files or checkpoints from another machine.

The Spark progress/run files and `G03.json`/`G04.json` in this directory are immutable handoff evidence; the next member does not need to copy them into `work/` unless a local tool explicitly asks for them.

Do not commit tokens, SQLite databases, `work/sandbox/`, or checkpoint directories.
