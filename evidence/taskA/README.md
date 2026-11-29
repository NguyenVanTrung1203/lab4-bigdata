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

Do not commit tokens, SQLite databases, `work/sandbox/`, or checkpoint directories.
