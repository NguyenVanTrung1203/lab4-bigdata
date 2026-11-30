"""Task E unit tests for templates/audit_impl.py::verify_audit."""
import copy
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
from common import digest, load_impl  # server-side hashing helper, used as the oracle

impl = load_impl(str(ROOT / "templates/audit_impl.py"))
verify_audit = impl.verify_audit
GENESIS = "0" * 64


def build_chain(n=3):
    """Build a chain exactly the way src/action_core.py::append does."""
    chain, prev = [], GENESIS
    for seq in range(1, n + 1):
        entry = {
            "seq": seq,
            "time_utc": f"2026-02-11T00:00:0{seq}+00:00",
            "actor": "member-D" if seq % 2 else "sim-operator",
            "action": "review" if seq % 2 else "dispatch",
            "object_id": f"obj-{seq}",
            "details": {"reason": "Nhiệt độ S01 vượt ngưỡng", "n": seq},
            "prev_hash": prev,
        }
        entry["hash"] = digest(entry)
        prev = entry["hash"]
        chain.append(entry)
    return chain


def anchor_of(chain):
    return {"count": len(chain), "last_hash": chain[-1]["hash"] if chain else GENESIS}


def rehash(chain):
    prev = GENESIS
    for entry in chain:
        entry["prev_hash"] = prev
        entry["hash"] = digest({k: v for k, v in entry.items() if k != "hash"})
        prev = entry["hash"]
    return chain


class VerifyAuditTests(unittest.TestCase):
    def setUp(self):
        self.chain = build_chain()
        self.anchor = anchor_of(self.chain)

    # --- the four G12 challenge cases --------------------------------------
    def test_original_passes(self):
        self.assertIs(verify_audit(self.chain, self.anchor), True)

    def test_edited_entry_fails(self):
        edited = copy.deepcopy(self.chain)
        edited[0]["actor"] = "forged"
        self.assertIs(verify_audit(edited, self.anchor), False)

    def test_truncated_fails(self):
        self.assertIs(verify_audit(self.chain[:-1], self.anchor), False)

    def test_rehash_with_old_anchor_fails(self):
        forged = copy.deepcopy(self.chain)
        forged[0]["actor"] = "forged"
        rehash(forged)
        self.assertIs(verify_audit(forged, self.anchor), False)
        # The forged chain is internally consistent: only the external anchor catches it.
        self.assertIs(verify_audit(forged, anchor_of(forged)), True)

    # --- empty log ---------------------------------------------------------
    def test_empty_log(self):
        self.assertIs(verify_audit([], {"count": 0, "last_hash": GENESIS}), True)
        self.assertIs(verify_audit([], {"count": 1, "last_hash": GENESIS}), False)
        self.assertIs(verify_audit([], {"count": 0, "last_hash": "a" * 64}), False)

    # --- other tamper / malformed inputs -----------------------------------
    def test_details_edit_fails(self):
        edited = copy.deepcopy(self.chain)
        edited[1]["details"]["reason"] = "ok"
        self.assertIs(verify_audit(edited, self.anchor), False)

    def test_reordered_entries_fail(self):
        swapped = [self.chain[1], self.chain[0], self.chain[2]]
        self.assertIs(verify_audit(swapped, self.anchor), False)

    def test_bad_seq_fails(self):
        for bad in (0, 2, "1", True, 1.0, None):
            broken = copy.deepcopy(self.chain)
            broken[0]["seq"] = bad
            self.assertIs(verify_audit(broken, self.anchor), False, bad)

    def test_bad_genesis_prev_hash_fails(self):
        broken = copy.deepcopy(self.chain)
        broken[0]["prev_hash"] = "1" * 64
        rehash_from_second = broken  # hash of entry 1 is now stale as well
        self.assertIs(verify_audit(rehash_from_second, self.anchor), False)

    def test_missing_or_extra_field_fails(self):
        missing = copy.deepcopy(self.chain)
        del missing[2]["object_id"]
        self.assertIs(verify_audit(missing, self.anchor), False)
        extra = copy.deepcopy(self.chain)
        extra[2]["note"] = "x"
        self.assertIs(verify_audit(extra, self.anchor), False)

    def test_malformed_values_return_false(self):
        cases = []
        bad_hash = copy.deepcopy(self.chain)
        bad_hash[0]["hash"] = None
        cases.append(bad_hash)
        nan_details = copy.deepcopy(self.chain)
        nan_details[0]["details"] = {"x": float("nan")}
        cases.append(nan_details)
        cases.append([None, *self.chain[1:]])
        cases.append("not a list")
        for candidate in cases:
            self.assertIs(verify_audit(candidate, self.anchor), False)

    def test_malformed_anchor_returns_false(self):
        for bad in (
            {},
            None,
            [],
            {"count": 3},
            {"last_hash": self.anchor["last_hash"]},
            {"count": "3", "last_hash": self.anchor["last_hash"]},
            {"count": True, "last_hash": self.chain[0]["hash"]},
            {"count": 3, "last_hash": None},
            {"count": 3, "last_hash": self.anchor["last_hash"].upper()},
        ):
            self.assertIs(verify_audit(self.chain, bad), False, bad)
        self.assertIs(
            verify_audit(self.chain[:1], {"count": True, "last_hash": self.chain[0]["hash"]}),
            False,
        )


if __name__ == "__main__":
    unittest.main()
