#!/usr/bin/env python3
"""Check the P5G-25 design artifact, not a deployed evidence resolver."""

import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHAPTER = ROOT / "docs/handbook/chapters/M1-provisioning.md"
HEADER = "### III.M1.S8 — Evidence custody and retention (P5G-25)"
PIN = "42b4ee61420aa36e886f13f16c3bebd5cd941f6e"
# case -> (surviving copy, digest readback, verdict)
RESOLUTION_CASES = {
    "copy_verified": ("yes", "exact digest readback", "authenticated"),
    "copy_corrupt": ("yes", "digest mismatch", "refused"),
    "no_copy": ("no", "not computable", "unverified"),
}
VERDICT_FROM_DIGEST = {
    "exact digest readback": "authenticated",
    "digest mismatch": "refused",
    "not computable": "unverified",
}
# case -> (hold_live, tombstone_signed, backup_verified, grace_elapsed, delete_allowed)
RETENTION_CASES = {
    "accepted_rooted": ("1", "0", "1", "0", "0"),
    "accepted_tombstoned_no_grace": ("1", "1", "1", "0", "0"),
    "accepted_released_no_backup": ("0", "1", "0", "1", "0"),
    "accepted_released_ready": ("0", "1", "1", "1", "1"),
    "unrooted_unexpired": ("0", "0", "1", "0", "0"),
    "unrooted_no_backup": ("0", "0", "0", "1", "0"),
    "unrooted_ready": ("0", "0", "1", "1", "1"),
}


def validate(text):
    assert text.count(HEADER) == 1
    section = text.split(HEADER, 1)[1].split("\n## ", 1)[0]
    assert PIN in section
    assert "target contract" in section
    assert "TARGET-UNIMPLEMENTED" in section
    for label in (
        "Actor",
        "Data shape",
        "Ordering",
        "Failure behavior",
        "Recovery rule",
    ):
        assert re.search(rf"^{re.escape(label)}: .+", section, re.MULTILINE), label
    for token in (
        "cas+sha256://<project_id>/<64-lowercase-hex>",
        "cf.evidence-receipt.v1",
        "cf.evidence-backup.v1",
        "CF2A-EVIDENCE-1",
        "CF2A-BACKUP-1",
        "--evidence-run-id",
        "DIGEST_MISMATCH",
        "EVIDENCE_UNAVAILABLE",
        "PUBLICATION_DRIFT",
        "two verified copies in distinct failure domains",
        "at least one controller-readable after Bunker destruction",
        "exact digest readback and signed receipt verification are required even on HTTP 200",
        "non-expiring retention hold",
        "owner-signed tombstone",
        "checks all bytes, receipts, holds and board markers before scheduling resumes",
        "An age-only reaper never removes rooted evidence",
    ):
        assert token in section, token
    resolution = {}
    retention = {}
    for line in section.splitlines():
        if not line.startswith("| "):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cells[0] in RESOLUTION_CASES:
            assert len(cells) == 5 and cells[0] not in resolution, cells
            resolution[cells[0]] = cells
        elif cells[0] in RETENTION_CASES:
            assert len(cells) == 6 and cells[0] not in retention, cells
            retention[cells[0]] = cells
    assert set(resolution) == set(RESOLUTION_CASES), "missing resolution vectors"
    assert set(retention) == set(RETENTION_CASES), "missing retention vectors"
    for name, (found, digest, verdict) in RESOLUTION_CASES.items():
        row = resolution[name]
        assert row[1] == found and row[2] == digest and row[3] == verdict, name
        # The verdict must agree with the readback outcome it tabulates.
        assert row[3] == VERDICT_FROM_DIGEST[row[2]], name
    deletable = []
    for name, vector in RETENTION_CASES.items():
        row = retention[name]
        assert tuple(row[1:6]) == vector, name
        hold, _tombstone, backup, grace, delete = row[1:6]
        # The table must agree with the rule it tabulates: no live hold,
        # a verified backup receipt and the elapsed grace, together.
        expected = "1" if (hold == "0" and backup == "1" and grace == "1") else "0"
        assert delete == expected, name
        # No age-only reaper: elapsed time alone never deletes.
        if grace == "1" and backup == "0":
            assert delete == "0", name
        if delete == "1":
            assert backup == "1", name  # never destroy the last copy
            deletable.append(name)
    assert sorted(deletable) == ["accepted_released_ready", "unrooted_ready"]
    # The literal answer to the row's question: the live hold bars accepted
    # evidence even when a verified backup exists.
    assert retention["accepted_rooted"][1] == "1"
    assert retention["accepted_rooted"][5] == "0"


class EvidenceCustodyContractTest(unittest.TestCase):
    def test_vectors_and_negative_controls(self):
        text = CHAPTER.read_text(encoding="utf-8")
        validate(text)
        for old, new in (
            # Lifting the accepted-evidence hold bar must break the rule.
            (
                "| accepted_rooted | 1 | 0 | 1 | 0 | 0 |",
                "| accepted_rooted | 1 | 0 | 1 | 0 | 1 |",
            ),
            # The rule must not degenerate into "delete nothing".
            (
                "| unrooted_ready | 0 | 0 | 1 | 1 | 1 |",
                "| unrooted_ready | 0 | 0 | 1 | 1 | 0 |",
            ),
            # A delete without a verified backup receipt must stay refused.
            (
                "| accepted_released_no_backup | 0 | 1 | 0 | 1 | 0 |",
                "| accepted_released_no_backup | 0 | 1 | 0 | 1 | 1 |",
            ),
            # Corrupt bytes must never authenticate.
            (
                "| copy_corrupt | yes | digest mismatch | refused |",
                "| copy_corrupt | yes | digest mismatch | authenticated |",
            ),
            # A lost reference must never silently authenticate.
            (
                "| no_copy | no | not computable | unverified |",
                "| no_copy | no | not computable | authenticated |",
            ),
            # The no-age-only-reaper rule is load-bearing prose, not decoration.
            (
                "An age-only reaper never removes rooted evidence",
                "An age-only reaper may remove rooted evidence",
            ),
        ):
            with self.subTest(old=old):
                self.assertIn(old, text)
                with self.assertRaises(AssertionError):
                    validate(text.replace(old, new))

    def test_repository_paths_and_source_pin(self):
        text = CHAPTER.read_text(encoding="utf-8")
        paths = set(re.findall(r"(?:scripts|tests|specs|docs)/[A-Za-z0-9_./-]+", text))
        self.assertTrue(paths)
        self.assertEqual([], sorted(p for p in paths if not (ROOT / p).exists()))
        for path in (
            "docs/handbook/chapters/M1-provisioning.md",
            "docs/handbook/parts/I-system-arrangement.md",
            "docs/handbook/parts/IV-contract-register.md",
            "docs/handbook/parts/VI-failure-risk.md",
            "docs/handbook/chapters/M3-repository.md",
            "docs/handbook/chapters/M4-board.md",
        ):
            result = subprocess.run(
                ["git", "cat-file", "-e", f"{PIN}:{path}"],
                cwd=ROOT,
                capture_output=True,
                check=False,
            )
            self.assertEqual(0, result.returncode, (path, result.stderr))


if __name__ == "__main__":
    unittest.main(verbosity=2)
