#!/usr/bin/env python3
"""CF-555 — board_read `workable()` must exclude rows under an active deferral.

Handbook III.M4.S1: a deferred row is an *incomplete* state, so the reader
must never present it as dispatchable work. Red control: the future-deferred
fixture below is the exact CF-132 shape measured at commit 4ec99c85
(`deferred: true`, `defer_review_by: 2026-12-04`, still listed by --next) —
remove the deferral filter from `scripts/board_read.py` and this suite fails,
because the future-deferred row would re-enter the returned set.
"""

import importlib.util
import os
import unittest
from datetime import date, timedelta

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

_spec = importlib.util.spec_from_file_location(
    "board_read", os.path.join(ROOT, "scripts", "board_read.py")
)
board_read = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(board_read)

# A fixed "today" so the suite is deterministic across midnight rollovers.
TODAY = date(2026, 11, 30)


def row(rid, status="pending", priority="P1", deferred=None, defer_review_by=None):
    r = {"id": rid, "status": status, "priority": priority}
    if deferred is not None:
        r["deferred"] = deferred
    if defer_review_by is not None:
        r["defer_review_by"] = defer_review_by
    return r


class TestActiveDeferralExclusion(unittest.TestCase):
    def setUp(self):
        self.rows = [
            # The CF-132 shape at 4ec99c85: deferred today, review in the future.
            row("FUT", deferred=True, defer_review_by=str(TODAY + timedelta(days=4))),
            # Review date already passed: re-admitted as dispatchable.
            row("PAST", deferred=True, defer_review_by=str(TODAY - timedelta(days=1))),
            # Review date has arrived (not "later than the current date"):
            # treated as due for review, so it re-admits. Pinned assumption.
            row("DUE", deferred=True, defer_review_by=str(TODAY)),
            # Deferred with no review date: held indefinitely.
            row("NODATE", deferred=True),
            # Deferred with an unparseable review date: held, never admitted.
            row("BADDATE", deferred=True, defer_review_by="not-a-date"),
            # Plain pending row: dispatchable.
            row("PLN"),
            # The boolean-vs-string deferral spellings the board has used.
            row(
                "STRT", deferred="true", defer_review_by=str(TODAY + timedelta(days=2))
            ),
            row(
                "BOOLNO", deferred=False, defer_review_by=str(TODAY + timedelta(days=2))
            ),
            row(
                "STRNO",
                deferred="false",
                defer_review_by=str(TODAY + timedelta(days=2)),
            ),
            # Deferred flag on a terminal row: irrelevant to eligibility.
            row("DONE", status="complete", deferred=True),
        ]

    def test_only_unexpired_deferrals_are_excluded(self):
        out = board_read.workable(self.rows, today=TODAY)
        self.assertEqual(
            [r["id"] for r in out],
            ["BOOLNO", "DUE", "PAST", "PLN", "STRNO"],
            "exactly the past-deferred and non-deferred rows are workable",
        )

    def test_future_and_dateless_deferrals_are_not_dispatchable(self):
        out = board_read.workable(self.rows, today=TODAY)
        ids = {r["id"] for r in out}
        self.assertNotIn("FUT", ids)
        self.assertNotIn("NODATE", ids)
        self.assertNotIn("BADDATE", ids)
        self.assertNotIn("STRT", ids)

    def test_eligibility_reports_held_for_the_census(self):
        nxt, held = board_read.eligibility(self.rows, today=TODAY)
        self.assertEqual([r["id"] for r in held], ["BADDATE", "FUT", "NODATE", "STRT"])
        # every pending row lands in exactly one bucket
        pending = {r["id"] for r in self.rows if r["status"] == "pending"}
        self.assertEqual({r["id"] for r in nxt} | {r["id"] for r in held}, pending)
        self.assertEqual(len(nxt) + len(held), len(pending))

    def test_default_today_uses_system_clock(self):
        # No explicit `today`: the far-future review date still holds.
        out = board_read.workable(
            [row("FUT", deferred=True, defer_review_by="9999-12-31"), row("PLN")]
        )
        self.assertEqual([r["id"] for r in out], ["PLN"])


if __name__ == "__main__":
    unittest.main()
