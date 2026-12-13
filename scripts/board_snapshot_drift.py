#!/usr/bin/env python3
"""CF-081 — check docs/BOARD.md's "Current measured state" newest snapshot bullet
against the board at the tip the bullet itself names.

The block's numbers used to be typed by hand and drifted silently: the 2026-11-20 bullet
reported 590 task rows / 930 events while the live tree had moved on. A check that compared
the bullet to the CURRENT tracked board would be wrong in the other direction — the board
moves with every append, so that comparison re-reds the bullet on every board change (the
flappy shape CF-081 forbids). The stable check is HISTORICAL ACCURACY: the newest snapshot
bullet names the tip it was measured at, and this checker verifies that snapshot against
that tip:

  1. the tip label must resolve (`git cat-file -e <tip>`); a label that does not resolve is
     itself a FAIL naming the label (the block documents the `ac844cb` precedent);
  2. the task-row and event counts are derived from `git show <tip>:.coding-hermes/board/
     {tasks,events}.jsonl` and compared to the bullet's pair;
  3. the status split (`complete`/`in_progress`/`pending`/`blocked`), when the bullet states
     one, is derived from the same tip rows and compared;
  4. the `boardctl validate` warning count, when the bullet states one, is derived by
     validating a copy of the tip's board files in a temporary directory and counting
     `[warn]` lines — never by validating the current tracked board. `boardctl` is a
     fleet-host tool: on a host (or hosted CI runner) without it, this one leg prints a
     named skip note instead of failing — the tip label, row/event pair and status split
     stay fully enforced everywhere.

Output: `PASS board-snapshot …` naming every derived value on green; on any staleness
verdict, FAIL rows naming the block, the cited tip and both number pairs, ending with the
literal line `DRIFT: docs/BOARD.md measured-state block is stale`. Exit 0 green, 1 stale or
refused, 2 usage.

Usage: python3 scripts/board_snapshot_drift.py [--board docs/BOARD.md] [--root PATH]
"""

import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

BOARD_REL = ".coding-hermes/board"
DRIFT_LINE = "DRIFT: docs/BOARD.md measured-state block is stale"
SECTION_RE = re.compile(r"^## Current measured state", re.M)
# The newest snapshot bullet is the FIRST match: bullets are newest-first.
BULLET_RE = re.compile(
    r"- \*\*Re-measured (?P<stamp>\S+) at tip `(?P<tip>[0-9a-f]+)`:?\*\*"
    r" \*\*(?P<rows>\d+) task rows, (?P<events>\d+) events\*\*"
)
SPLIT_RE = re.compile(
    r"(?P<complete>\d+) `complete`, (?P<in_progress>\d+) `in_progress`, "
    r"(?P<pending>\d+) `pending`, (?P<blocked>\d+) `blocked`"
)
WARN_RE = re.compile(r"\((?P<warn>\d+) warning\(s\)\)")
STATUSES = ("complete", "in_progress", "pending", "blocked")


class Verdict:
    """Collects FAIL rows; any FAIL makes the run exit 1 and print the DRIFT line."""

    def __init__(self) -> None:
        self.fails: list[str] = []
        self.notes: list[str] = []

    def fail(self, row: str) -> None:
        self.fails.append(row)

    def note(self, row: str) -> None:
        self.notes.append(row)

    @property
    def stale(self) -> bool:
        return bool(self.fails)


def git(root: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", "-C", str(root), *args], capture_output=True, text=True
    )


def newest_bullet(board_path: Path) -> tuple[str, str, str, str, str] | None:
    """(stamp, tip, rows, events, bullet_text) for the first snapshot bullet, or None."""
    text = board_path.read_text(encoding="utf-8")
    section = SECTION_RE.search(text)
    if not section:
        return None
    body = text[section.start() :]
    nxt = re.search(r"^## ", body[1:], re.M)
    if nxt:
        body = body[: nxt.start() + 1]
    match = BULLET_RE.search(body)
    if not match:
        return None
    # The bullet's own text: from its start to the next bullet (older snapshot) or the
    # section end, so the split and warning comparisons read THIS bullet, not another.
    end = BULLET_RE.search(body, match.end())
    bullet_text = body[match.start() : end.start() if end else len(body)]
    return (
        match.group("stamp"),
        match.group("tip"),
        match.group("rows"),
        match.group("events"),
        bullet_text,
    )


def rows_at_tip(root: Path, tip: str, name: str) -> tuple[list[str] | None, str | None]:
    """The JSONL lines of <tip>:<name>, or (None, error text)."""
    proc = git(root, "show", f"{tip}:{BOARD_REL}/{name}")
    if proc.returncode != 0:
        return None, proc.stderr.strip().splitlines()[
            -1
        ] if proc.stderr.strip() else "git show failed"
    return [line for line in proc.stdout.splitlines() if line.strip()], None


def status_counts(lines: list[str]) -> dict[str, int] | None:
    counts = {status: 0 for status in STATUSES}
    for line in lines:
        try:
            row = json.loads(line)
        except (ValueError, UnicodeError):
            return None  # an unparseable row at the cited tip is a refusal, not a split
        if not isinstance(row, dict):
            return None
        status = row.get("status")
        if status in counts:
            counts[status] += 1
    return counts


def warn_count_at_tip(
    root: Path, tip: str, verdict: Verdict, stamp: str, tip_label: str
) -> int | None:
    """Count [warn] lines of `boardctl validate` over a COPY of the tip's board files."""
    boardctl = shutil.which("boardctl")
    if boardctl is None:
        # boardctl is a fleet-host tool, not present on hosted CI runners; the
        # warning-count leg degrades to a named skip there instead of failing the
        # whole check (the pair and split legs stay enforced on every host).
        verdict.note(
            "note  boardctl not on PATH — the snapshot's warning count is not derived on "
            "this host (install the coding-hermes boardctl; the pair and split stay enforced)"
        )
        return None
    tmp = Path(tempfile.mkdtemp(prefix="cf081-snapshot-"))
    try:
        board_dir = tmp / BOARD_REL
        board_dir.mkdir(parents=True)
        for name in ("tasks.jsonl", "events.jsonl"):
            lines, err = rows_at_tip(root, tip, name)
            if lines is None:
                verdict.fail(
                    f"FAIL tip board — {BOARD_REL}/{name} does not exist at {tip_label} "
                    f"({err}); the {stamp} snapshot cannot be graded"
                )
                return None
            (board_dir / name).write_text("\n".join(lines) + "\n", encoding="utf-8")
        proc = subprocess.run(
            [boardctl, "-C", str(tmp), "validate"], capture_output=True, text=True
        )
        out = proc.stdout + proc.stderr
        if proc.returncode != 0 or "RESULT: OK" not in out:
            verdict.fail(
                f"FAIL validate — boardctl validate on {tip_label}'s board did not print "
                f"RESULT: OK (exit {proc.returncode}); the warning count is not derivable"
            )
            return None
        return sum(1 for line in out.splitlines() if line.startswith("[warn]"))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    default_root = Path(__file__).resolve().parent.parent
    parser.add_argument(
        "--root",
        default=str(default_root),
        help="repository root (default: this checkout)",
    )
    parser.add_argument(
        "--board",
        default=None,
        help="path to BOARD.md relative to --root (default docs/BOARD.md)",
    )
    args = parser.parse_args(argv)
    root = Path(args.root).resolve()
    board_path = root / (args.board or "docs/BOARD.md")

    if not board_path.is_file():
        print(
            f"FAIL board file — {board_path.relative_to(root) if board_path.is_relative_to(root) else board_path} is missing"
        )
        print(DRIFT_LINE)
        return 1

    verdict = Verdict()
    bullet = newest_bullet(board_path)
    if bullet is None:
        verdict.fail(
            f"FAIL block — no '## Current measured state' section or no snapshot bullet "
            f"('- **Re-measured <stamp> at tip `<sha>`:** **N task rows, M events**') in "
            f"{board_path.relative_to(root) if board_path.is_relative_to(root) else board_path}"
        )
    else:
        stamp, tip, doc_rows, doc_events, bullet_text = bullet
        tip_label = f"tip `{tip}`"
        resolve = git(root, "cat-file", "-e", tip)
        if resolve.returncode != 0:
            verdict.fail(
                f"FAIL tip — {tip_label} named by the {stamp} snapshot does not resolve "
                f"(git cat-file -e exit {resolve.returncode}); the block is unverifiable "
                f"(the ac844cb precedent)"
            )
        else:
            tasks, err = rows_at_tip(root, tip, "tasks.jsonl")
            events, _ = rows_at_tip(root, tip, "events.jsonl")
            if tasks is None or events is None:
                verdict.fail(
                    f"FAIL tip board — the board files are unreadable at {tip_label} ({err}); "
                    f"the {stamp} snapshot cannot be graded"
                )
            else:
                measured_rows, measured_events = len(tasks), len(events)
                if (doc_rows, doc_events) != (str(measured_rows), str(measured_events)):
                    verdict.fail(
                        f"FAIL snapshot pair — {stamp} at {tip_label}: doc says {doc_rows} task rows / "
                        f"{doc_events} events, the board at {tip_label} carries "
                        f"{measured_rows} / {measured_events}"
                    )
                split = SPLIT_RE.search(bullet_text)
                if split:
                    counts = status_counts(tasks)
                    if counts is None:
                        verdict.fail(
                            f"FAIL snapshot split — a row at {tip_label} is not parseable JSON, so the "
                            f"status split cannot be derived"
                        )
                    else:
                        doc_split = {k: split.group(k) for k in STATUSES}
                        if doc_split != {k: str(v) for k, v in counts.items()}:
                            verdict.fail(
                                f"FAIL snapshot split — {stamp} at {tip_label}: doc says "
                                f"complete={doc_split['complete']} in_progress={doc_split['in_progress']} "
                                f"pending={doc_split['pending']} blocked={doc_split['blocked']}, the tip "
                                f"carries complete={counts['complete']} in_progress={counts['in_progress']} "
                                f"pending={counts['pending']} blocked={counts['blocked']}"
                            )
                else:
                    verdict.note(
                        "note  no status split stated in the newest snapshot; nothing derived for it"
                    )
                doc_warn = WARN_RE.search(bullet_text)
                if doc_warn:
                    measured_warn = warn_count_at_tip(
                        root, tip, verdict, stamp, tip_label
                    )
                    if measured_warn is not None and doc_warn.group("warn") != str(
                        measured_warn
                    ):
                        verdict.fail(
                            f"FAIL snapshot warnings — {stamp} at {tip_label}: doc says "
                            f"{doc_warn.group('warn')} warning(s), boardctl validate over the tip's "
                            f"board prints {measured_warn} [warn] line(s)"
                        )
                else:
                    verdict.note(
                        "note  no warning count stated in the newest snapshot; nothing derived for it"
                    )
                if not verdict.stale:
                    parts = [
                        f"PASS board-snapshot — {stamp} at {tip_label}: "
                        f"tasks={measured_rows} events={measured_events}"
                    ]
                    if split:
                        parts.append(
                            f"split complete={counts['complete']} "
                            f"in_progress={counts['in_progress']} "
                            f"pending={counts['pending']} blocked={counts['blocked']}"
                        )
                    if doc_warn and measured_warn is not None:
                        parts.append(
                            f"warnings={measured_warn} (derived from {tip_label}'s board, "
                            f"never the current tracked board)"
                        )
                    print("; ".join(parts))

    for row in verdict.notes:
        print(row)
    if verdict.stale:
        for row in verdict.fails:
            print(row)
        print(DRIFT_LINE)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
