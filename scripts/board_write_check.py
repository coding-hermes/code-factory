#!/usr/bin/env python3
"""Check recorded board write sequences against Write rule 6 (III.M4.S1).

Pass --fixture DIR to read DIR/sequence.jsonl, or --transcript FILE. Each JSONL
record describes an observed step, in order: write {id, exit_code}; counts
{files: {tasks.jsonl: {before, after, expected_delta}, events.jsonl: ...}};
show {command: "scripts/boardctl show", id, exit_code}; and validate {command:
"scripts/boardctl validate", exit_code}. Every write requires its own subsequent
successful counts, show and validate steps before the next write. Counts must be
nonnegative integers and the observed deltas must equal the expected deltas.

This checks the supplied transcript, not unrecorded operations or the truth of
self-reported measurements; callers must capture those from the actual commands.
"""

import argparse
import json
import sys
from pathlib import Path


FILES = ("tasks.jsonl", "events.jsonl")


def valid_counts(record):
    files = record.get("files")
    if not isinstance(files, dict):
        return False
    for name in FILES:
        item = files.get(name)
        if not isinstance(item, dict):
            return False
        before, after, expected = (
            item.get(k) for k in ("before", "after", "expected_delta")
        )
        if any(type(value) is not int for value in (before, after, expected)):
            return False
        if before < 0 or after < 0 or after - before != expected:
            return False
    return True


def check(records):
    """Return named missing obligations for each recorded write."""
    findings = []
    current = None
    writes = 0

    def finish():
        if current is not None:
            for obligation, satisfied in current["steps"].items():
                if not satisfied:
                    findings.append((current["id"], obligation))

    for record in records:
        if not isinstance(record, dict):
            raise ValueError("every transcript record must be an object")
        kind = record.get("step")
        if kind == "write":
            finish()
            row_id = record.get("id")
            if (
                not isinstance(row_id, str)
                or not row_id.strip()
                or type(record.get("exit_code")) is not int
                or record["exit_code"] != 0
            ):
                raise ValueError("write requires a nonempty id and exit_code 0")
            current = {
                "id": row_id,
                "steps": {
                    "no-line-count-delta": False,
                    "no-show-reread": False,
                    "no-validate": False,
                },
            }
            writes += 1
        elif current is not None:
            if kind == "counts" and valid_counts(record):
                current["steps"]["no-line-count-delta"] = True
            elif (
                kind == "show"
                and record.get("command") == "scripts/boardctl show"
                and record.get("id") == current["id"]
                and type(record.get("exit_code")) is int
                and record["exit_code"] == 0
            ):
                current["steps"]["no-show-reread"] = True
            elif (
                kind == "validate"
                and record.get("command") == "scripts/boardctl validate"
                and type(record.get("exit_code")) is int
                and record["exit_code"] == 0
            ):
                current["steps"]["no-validate"] = True
    finish()
    if not writes:
        raise ValueError("transcript contains no write")
    return findings


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument(
        "--fixture", type=Path, help="directory containing sequence.jsonl"
    )
    source.add_argument("--transcript", type=Path, help="JSONL transcript file")
    args = parser.parse_args(argv)
    path = args.transcript if args.transcript else args.fixture / "sequence.jsonl"
    try:
        with path.open(encoding="utf-8") as stream:
            records = [json.loads(line) for line in stream if line.strip()]
        findings = check(records)
    except (OSError, UnicodeError, ValueError) as exc:
        print(f"READBACK-ERROR {exc}", file=sys.stderr)
        return 1
    for row_id, missing in findings:
        print(f"READBACK-MISSING {missing} id={row_id}")
    if findings:
        return 1
    print("READBACK: PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
