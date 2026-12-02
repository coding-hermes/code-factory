#!/usr/bin/env python3
"""Read-only, offline census of a checkout's board against its published copy.

Both board files are parsed, not merely hashed (CF-326): a corrupt record on
either side is a FAIL naming the parse error, so identical corruption on both
sides cannot pass. Usage mistakes (an unknown flag, a missing argument, a
--workdir/--repo/--published-dir path that is not a readable directory) print
usage and exit 2, distinct from drift (exit 1) and a clean board (exit 0).

`--committed` (CF-476) measures the COMMITTED tree — HEAD's board files against
the published ref — and reports an uncommitted worktree difference as a named
`NOTE` line instead of drift, so a sibling lane's in-flight row cannot red a
criterion that is about the committed change.
"""

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
import sys


BOARD = Path(".coding-hermes/board")
FILES = ("tasks.jsonl", "events.jsonl")
STATUSES = {"pending", "in_progress", "blocked", "complete"}


class UsageError(Exception):
    """An invocation mistake — exits 2 with usage, never counted as drift."""


class Report:
    def __init__(self):
        self.failed = 0

    def row(self, passed, check, value):
        self.failed += not passed
        print(f"{'PASS' if passed else 'FAIL'}  {check} — {value}")

    def note(self, check, value):
        """A measured condition that is not a verdict — never counted as a failure."""
        print(f"NOTE  {check} — {value}")

    def finish(self):
        print(f"RESULT: DRIFT ({self.failed} failed)" if self.failed else "RESULT: OK")
        return int(bool(self.failed))


def git(repo, *args):
    try:
        result = subprocess.run(
            ["git", "-C", str(repo), *args],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=30,
            check=False,
        )
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        raise ValueError(f"git {' '.join(args)}: {exc}") from exc
    if result.returncode:
        reason = result.stderr.decode("utf-8", errors="replace").strip()
        raise ValueError(
            f"git {' '.join(args)}: exit {result.returncode}; {reason or 'not an ancestor'}"
        )
    return result.stdout


def read_board(directory, side, report):
    contents = {}
    for name in FILES:
        try:
            contents[name] = (directory / name).read_bytes()
        except (OSError, ValueError) as exc:
            report.row(False, f"{side} files", f"{name}: {exc}")
        else:
            report.row(True, f"{side} files", f"{name}: {len(contents[name])} bytes")
    return contents


def read_board_from_git(repo, rev, side, report):
    """Read the board files out of a COMMITTED tree (`<rev>:<path>`), not the disk."""
    contents = {}
    for name in FILES:
        try:
            contents[name] = git(repo, "show", f"{rev}:{BOARD / name}")
        except ValueError as exc:
            report.row(False, f"{side} files", f"{name}: {exc}")
        else:
            report.row(
                True,
                f"{side} files",
                f"{rev}:{BOARD / name}: {len(contents[name])} bytes",
            )
    return contents


def _ids_in(data):
    """Every row/event id a board file carries; unparseable lines contribute nothing."""
    found = set()
    for line in data.splitlines():
        if not line.strip():
            continue
        try:
            record = json.loads(line.decode("utf-8"))
        except (ValueError, UnicodeError, RecursionError):
            continue
        if isinstance(record, dict) and record.get("id") is not None:
            found.add(record["id"])
    return found


def note_worktree_delta(workdir, committed, report):
    """CF-476: name a worktree copy that differs from HEAD; never fail on it.

    A shared checkout routinely carries another lane's uncommitted board row. In
    committed mode that difference is a measurement, not drift: the line says
    which file differs and which ids the worktree carries that HEAD does not.
    """
    board = workdir / BOARD
    for name in FILES:
        try:
            on_disk = (board / name).read_bytes()
        except (OSError, ValueError) as exc:
            report.note("worktree", f"{name}: unreadable on disk ({exc})")
            continue
        committed_bytes = committed.get(name)
        if committed_bytes is None:
            report.note("worktree", f"{name}: no committed copy to compare")
            continue
        if on_disk == committed_bytes:
            report.note("worktree", f"{name}: identical to HEAD")
            continue
        ids = sorted(
            str(value) for value in _ids_in(on_disk) - _ids_in(committed_bytes)
        )
        named = ", ".join(ids) if ids else "none identified (bytes differ only)"
        report.note(
            "worktree",
            f"{name}: differs from HEAD — uncommitted ids: {named}",
        )


def parse_tasks(data, side, report):
    lines = data.splitlines()
    records = {}
    unresolved = []
    for number, line in enumerate(lines, 1):
        check = f"{side} tasks.jsonl line {number}"
        try:
            record = json.loads(line.decode("utf-8"))
        except (ValueError, UnicodeError, RecursionError) as exc:
            report.row(False, check, f"invalid JSON: {exc}")
            continue
        if not isinstance(record, dict):
            report.row(False, check, "expected JSON object")
            unresolved.append((number, "expected JSON object"))
            continue
        row_id = record.get("id")
        status = record.get("status")
        if not isinstance(row_id, str) or not row_id:
            report.row(False, check, "missing or invalid id")
            unresolved.append((number, "missing or invalid id"))
            continue
        if row_id in records:
            report.row(False, check, f"duplicate id {row_id}")
            continue
        if not isinstance(status, str) or status not in STATUSES:
            report.row(False, check, f"{row_id}: missing or invalid status")
            continue
        records[row_id] = status
    return len(lines), records, unresolved


def parse_events(data, side, report):
    """Parse an events.jsonl copy: every line must be a JSON object.

    An unparseable line is always a failure, so two identically corrupt copies
    cannot share a `RESULT: OK`. The store also carries legacy rows with no
    `id` (the live board has two `{"type": ...}` audit rows) and repeated ids
    from historical renumbering, so those shapes are named in the summary but
    are not failures; an `id` that is present but unusable is.

    Returns (clean, ids) where clean means every line parsed; the caller only
    compares id sequences when both sides are clean.
    """
    lines = data.splitlines()
    ids = []
    without_id = 0
    bad = 0
    for number, line in enumerate(lines, 1):
        check = f"{side} events.jsonl line {number}"
        if not line.strip():
            report.row(False, check, "blank line")
            bad += 1
            continue
        try:
            record = json.loads(line.decode("utf-8"))
        except (ValueError, UnicodeError, RecursionError) as exc:
            report.row(False, check, f"invalid JSON: {exc}")
            bad += 1
            continue
        if not isinstance(record, dict):
            report.row(False, check, "expected JSON object")
            bad += 1
            continue
        if "id" not in record:
            without_id += 1
            continue
        event_id = record["id"]
        if (
            isinstance(event_id, bool)
            or not isinstance(event_id, (int, str))
            or (isinstance(event_id, str) and not event_id)
        ):
            report.row(False, check, "invalid id")
            bad += 1
            continue
        ids.append(event_id)
    if bad:
        value = f"{len(lines) - bad} of {len(lines)} lines usable; {len(ids)} ids"
    elif without_id:
        value = f"{len(lines)} events, {len(ids)} ids ({without_id} rows without an id)"
    else:
        value = f"{len(lines)} events, {len(ids)} ids"
    report.row(not bad, f"events {side}", value)
    return not bad, ids


def _ids_summary(counter):
    unique = sorted(counter, key=repr)
    shown = ", ".join(repr(key) for key in unique[:5])
    if len(unique) > 5:
        shown += f", … +{len(unique) - 5} more"
    return shown or "none"


def check(args, report):
    workdir = Path(args.workdir).expanduser().resolve()
    repo = Path(args.repo).expanduser().resolve() if args.repo else workdir
    # CF-476: committed mode reads Git trees on both sides, so fixture files
    # cannot participate; that combination is a usage mistake, not drift.
    if args.committed and args.published_dir:
        raise UsageError(
            "--committed measures the committed tree; it cannot be combined with --published-dir"
        )
    # CF-326: an invocation mistake must be distinguishable from drift — an
    # explicitly named path that is not a readable directory is a usage error
    # (exit 2 with usage), never a FAIL row.
    for flag, path in (
        ("--workdir", workdir),
        (
            "--published-dir",
            Path(args.published_dir).expanduser().resolve()
            if args.published_dir
            else None,
        ),
        ("--repo", repo if args.repo else None),
    ):
        if path is not None and not path.is_dir():
            raise UsageError(f"{flag}: not a readable directory: {path}")
    work_label = "committed" if args.committed else "workdir"

    def label(side):
        return work_label if side == "workdir" else side

    if args.committed:
        # CF-476: both compared sides are COMMITTED trees (HEAD vs the published
        # ref), so a sibling lane's uncommitted row cannot turn a correct change
        # into drift. The worktree copy is measured and named, never graded.
        work = read_board_from_git(repo, "HEAD", work_label, report)
        note_worktree_delta(workdir, work, report)
    else:
        work = read_board(workdir / BOARD, "workdir", report)
    if args.published_dir:
        published = read_board(
            Path(args.published_dir).expanduser().resolve(), "published", report
        )
    else:
        published = {}
        for name in FILES:
            try:
                published[name] = git(repo, "show", f"{args.ref}:{BOARD / name}")
            except ValueError as exc:
                report.row(False, "published ref", str(exc))
            else:
                report.row(True, "published ref", f"{args.ref}:{BOARD / name} resolved")
    for name in FILES:
        for side, contents in (("workdir", work), ("published", published)):
            if name in contents:
                report.row(
                    True,
                    f"sha256 {label(side)} {name}",
                    hashlib.sha256(contents[name]).hexdigest(),
                )
        available = name in work and name in published
        report.row(
            available and work[name] == published[name],
            f"byte parity {name}",
            "identical"
            if available and work[name] == published[name]
            else "bytes differ"
            if available
            else "unavailable board file",
        )
    # CF-326: events.jsonl is parsed, not merely hashed — a corrupt record on
    # either side is a FAIL naming the parse error, so two identically corrupt
    # copies cannot share a `RESULT: OK` verdict on byte parity alone.
    parsed_events = {}
    for side, contents in (("workdir", work), ("published", published)):
        if "events.jsonl" in contents:
            parsed_events[side] = parse_events(
                contents["events.jsonl"], label(side), report
            )
    if len(parsed_events) == 2 and all(ok for ok, _ in parsed_events.values()):
        work_ids = parsed_events["workdir"][1]
        pub_ids = parsed_events["published"][1]
        if work_ids == pub_ids:
            report.row(
                True, "event ids", f"{len(work_ids)} event ids identical on both sides"
            )
        else:
            only_work = Counter(work_ids) - Counter(pub_ids)
            only_pub = Counter(pub_ids) - Counter(work_ids)
            report.row(
                False,
                "event ids",
                f"workdir {len(work_ids)} vs published {len(pub_ids)} event ids; "
                f"workdir-only: {_ids_summary(only_work)}; "
                f"published-only: {_ids_summary(only_pub)}",
            )
    census = {}
    for side, contents in (("workdir", work), ("published", published)):
        if "tasks.jsonl" in contents:
            census[side] = parse_tasks(contents["tasks.jsonl"], label(side), report)
    if len(census) != 2:
        report.row(False, "board rows", "census unavailable: missing tasks.jsonl")
    elif not census["workdir"][0] or not census["published"][0]:
        # CF-326: a zero-row board gets exactly ONE verdict — never a FAIL row
        # followed by a `0 vs 0` PASS from the row-by-row census.
        empty = " and ".join(
            label(side) for side in ("workdir", "published") if not census[side][0]
        )
        report.row(False, "board rows", f"tasks.jsonl has 0 rows on {empty}")
    else:
        work_count, work_rows, work_unresolved = census["workdir"]
        pub_count, pub_rows, pub_unresolved = census["published"]
        divergent = sorted(
            key
            for key in work_rows.keys() & pub_rows.keys()
            if work_rows[key] != pub_rows[key]
        )
        missing = sorted(pub_rows.keys() - work_rows.keys())
        extra = sorted(work_rows.keys() - pub_rows.keys())
        for key in divergent:
            report.row(
                False,
                "board status",
                f"{key}: workdir={work_rows[key]} published={pub_rows[key]}",
            )
        report.row(not missing, "board missing ids", ",".join(missing) or "none")
        report.row(not extra, "board extra ids", ",".join(extra) or "none")
        # CF-326: a row whose id is missing or unparseable carries no comparable
        # id, so it is counted as divergent with its line and reason named.
        unresolved = [
            f"{side}:line {number} {reason}"
            for side, bad in (
                ("workdir", work_unresolved),
                ("published", pub_unresolved),
            )
            for number, reason in bad
        ]
        all_ids = sorted(divergent + missing + extra)
        report.row(
            not all_ids and not unresolved and work_count == pub_count,
            "board rows",
            f"{work_count} vs {pub_count} rows; {len(all_ids) + len(unresolved)} divergent ids: "
            f"{','.join(all_ids + unresolved) or 'none'}",
        )
    if not args.no_head and not args.published_dir:
        try:
            # CF-326: the ancestry probe measures the repository --repo names,
            # like the published-bytes leg — the flag moves the whole git
            # surface, not only `git show`.
            head = git(repo, "rev-parse", "HEAD").decode().strip()
            report.row(True, "HEAD", f"git rev-parse HEAD: {head}")
            ref_sha = git(repo, "rev-parse", "--verify", f"{args.ref}^{{commit}}")
            ref_sha = ref_sha.decode().strip()
            try:
                git(repo, "merge-base", "--is-ancestor", "HEAD", args.ref)
            except ValueError as exc:
                report.row(
                    False, "HEAD ancestry", f"HEAD={head} {args.ref}={ref_sha}; {exc}"
                )
            else:
                report.row(
                    True,
                    "HEAD ancestry",
                    f"git merge-base --is-ancestor HEAD {args.ref}: exit 0; "
                    f"HEAD={head} {args.ref}={ref_sha}",
                )
        except (ValueError, UnicodeError) as exc:
            report.row(False, "HEAD ancestry", str(exc))


def main():
    report = Report()
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    command = commands.add_parser("check", help="compare workdir and published boards")
    command.add_argument(
        "--workdir", default=str(Path(__file__).resolve().parent.parent)
    )
    command.add_argument("--ref", default="origin/main")
    command.add_argument("--repo")
    command.add_argument("--published-dir")
    command.add_argument(
        "--committed",
        action="store_true",
        help="compare HEAD's committed board against --ref, naming worktree-only deltas",
    )
    command.add_argument("--no-head", action="store_true")
    try:
        check(parser.parse_args(), report)
    except UsageError as exc:
        # CF-326: usage mistakes exit 2 with usage, so a typo'd flag or path is
        # never indistinguishable from genuine drift (exit 1). argparse errors
        # reach the same verdict through argparse's own error path above.
        print(f"board_drift: {exc}", file=sys.stderr)
        command.print_usage(sys.stderr)
        return 2
    except Exception as exc:
        # Bad paths, malformed input and unavailable tools must never emit tracebacks.
        report.row(False, "input", f"{type(exc).__name__}: {exc}")
    return report.finish()


if __name__ == "__main__":
    sys.exit(main())
