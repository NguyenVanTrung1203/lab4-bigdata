"""Fifth assessed function, kept separate from the frozen decision_impl.py module."""
import hashlib
import json

GENESIS_HASH = "0" * 64
ENTRY_FIELDS = frozenset(
    {"seq", "time_utc", "actor", "action", "object_id", "details", "prev_hash", "hash"}
)


def _entry_digest(entry: dict) -> str:
    body = {key: value for key, value in entry.items() if key != "hash"}
    text = json.dumps(
        body,
        sort_keys=True,
        separators=(",", ":"),
        ensure_ascii=False,
        allow_nan=False,
    )
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def _is_hex64(value) -> bool:
    return (
        isinstance(value, str)
        and len(value) == 64
        and all(ch in "0123456789abcdef" for ch in value)
    )


def verify_audit(events: list[dict], anchor: dict) -> bool:
    """Verify an append-only SHA-256 hash chain against an external audit anchor.

    Requirements:
        - Check seq == 1..N in order, with initial prev_hash == "0" * 64.
        - Recompute each entry's SHA-256 digest over the canonical JSON of the entry
          WITHOUT its "hash" key (sort_keys=True, separators=(",", ":"),
          ensure_ascii=False, allow_nan=False) and verify it matches entry["hash"].
        - Verify anchor["count"] == len(events) and anchor["last_hash"] == final hash.
        - An empty log ([]) is valid only when anchor["count"] == 0 and
          anchor["last_hash"] == "0" * 64.
        - Return False cleanly on any missing field, type mismatch, or tamper attempt.
    """
    try:
        if not isinstance(events, list) or not isinstance(anchor, dict):
            return False

        count = anchor.get("count")
        last_hash = anchor.get("last_hash")
        # bool is a subclass of int; True must not pass as count == 1.
        if type(count) is not int or count < 0 or not _is_hex64(last_hash):
            return False
        if count != len(events):
            return False

        expected_prev = GENESIS_HASH
        for position, entry in enumerate(events, start=1):
            if not isinstance(entry, dict) or set(entry) != ENTRY_FIELDS:
                return False
            if type(entry["seq"]) is not int or entry["seq"] != position:
                return False
            if not _is_hex64(entry["prev_hash"]) or not _is_hex64(entry["hash"]):
                return False
            if entry["prev_hash"] != expected_prev:
                return False
            if _entry_digest(entry) != entry["hash"]:
                return False
            expected_prev = entry["hash"]

        return expected_prev == last_hash
    except (KeyError, TypeError, ValueError, AttributeError, RecursionError):
        return False
