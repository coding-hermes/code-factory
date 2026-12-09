#!/usr/bin/env python3
"""Verify the CF-461 partition against every verdict in both history stores."""

import json
import os
import subprocess
import sys

REPO = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else ".")
sys.path.insert(0, os.path.join(REPO, "scripts"))
import board_evidence_check as checker  # noqa: E402


def verdicts(history):
    if not os.path.isdir(history):
        return
    for day in sorted(os.listdir(history)):
        day_path = os.path.join(history, day)
        if not os.path.isdir(day_path):
            continue
        for run in sorted(os.listdir(day_path)):
            path = os.path.join(day_path, run, "verdict.json")
            if not os.path.isfile(path):
                continue
            try:
                with open(path, encoding="utf-8") as handle:
                    verdict = json.load(handle)
            except (OSError, ValueError) as exc:
                print("INVALID_VERDICT %s %s" % (path, exc))
                continue
            yield history, day, run, verdict


def ancestry(row_commit, graded_commit):
    if not row_commit or not graded_commit:
        return "missing-commit"
    if row_commit == graded_commit:
        relation = "exact"
    else:
        relation = "ancestor"
    proc = subprocess.run(
        ["git", "-C", REPO, "merge-base", "--is-ancestor", row_commit, graded_commit],
        check=False,
    )
    return "%s=%s" % (
        relation,
        "yes" if proc.returncode == 0 else "no(rc=%d)" % proc.returncode,
    )


def main():
    board = os.path.join(REPO, ".coding-hermes", "board", "tasks.jsonl")
    rows, ignored = checker._load_rows(board)
    histories = checker._default_history_roots(REPO)
    by_task = {}
    verdict_count = 0
    for history, day, run, verdict in sum(
        (list(verdicts(root)) for root in histories), []
    ):
        verdict_count += 1
        task_id = verdict.get("task_id") or verdict.get("id") or ""
        by_task.setdefault(task_id, []).append(
            {
                "store": history,
                "day": day,
                "run": run,
                "passed": verdict.get("passed"),
                "commit": verdict.get("commit"),
            }
        )

    complete = [row for row in rows if row.get("status") == "complete"]
    counts = {
        "resolvable": 0,
        "artifact-lost": 0,
        "never-judged": 0,
        "zero-evidence": 0,
    }
    print(
        "rows=%d complete=%d ignored=%d history_roots=%d verdict_files=%d"
        % (len(rows), len(complete), ignored, len(histories), verdict_count)
    )
    for history in histories:
        print("STORE %s run_dirs=%d" % (history, checker._history_run_count(history)))

    for row in sorted(complete, key=lambda item: str(item.get("id"))):
        row_id = str(row.get("id"))
        shape, references = checker._evidence_references(row)
        if not references:
            counts["zero-evidence"] += 1
            classification = "zero-evidence"
        else:
            events_text, _ = checker._load_events(
                os.path.join(REPO, ".coding-hermes", "board", "events.jsonl")
            )
            unresolved = [
                value
                for kind, value in references
                if not checker._reference_resolves(
                    REPO, kind, value, events_text, histories
                )
            ]
            finding = bool(unresolved) and (
                shape == "list" or len(unresolved) == len(references)
            )
            if not finding:
                counts["resolvable"] += 1
                continue
            classification = "artifact-lost" if by_task.get(row_id) else "never-judged"
            counts[classification] += 1

        print(
            "%s %s row_commit=%s evidence=%s"
            % (
                row_id,
                classification,
                row.get("commit_hash") or "-",
                json.dumps(row.get("detail", {}).get("evidence"), sort_keys=True),
            )
        )
        candidates = by_task.get(row_id, [])
        if classification == "never-judged" and candidates:
            raise AssertionError("never-judged row has candidates: %s" % row_id)
        for candidate in candidates:
            graded = candidate["commit"] or ""
            print(
                "  CANDIDATE %s/%s run=%s passed=%r graded=%s %s"
                % (
                    candidate["day"],
                    candidate["run"],
                    candidate["run"],
                    candidate["passed"],
                    graded or "-",
                    ancestry(row.get("commit_hash"), graded),
                )
            )
        for kind, value in references:
            if kind != "run":
                continue
            bare = os.path.basename(value.rstrip("/"))
            for history in histories:
                if not os.path.isdir(history):
                    continue
                for day in os.listdir(history):
                    run_path = os.path.join(history, day, bare)
                    if not os.path.isdir(run_path):
                        continue
                    verdict = {}
                    try:
                        with open(
                            os.path.join(run_path, "verdict.json"), encoding="utf-8"
                        ) as handle:
                            verdict = json.load(handle)
                    except (OSError, ValueError) as exc:
                        print(
                            "  RUN_DIR %s/%s/%s task_id=%s passed=%r commit=%s VERDICT_UNREADABLE=%s"
                            % (
                                history,
                                day,
                                bare,
                                verdict.get("task_id") or "-",
                                verdict.get("passed"),
                                verdict.get("commit") or "-",
                                exc,
                            )
                        )
                        continue
                    task_id = verdict.get("task_id") or verdict.get("id") or ""
                    graded = verdict.get("commit") or ""
                    marker = "task-id-exact" if task_id == row_id else "task-id-variant"
                    print(
                        "  RUN_DIR %s day=%s run=%s task_id=%s (%s) passed=%r graded=%s %s"
                        % (
                            history,
                            day,
                            bare,
                            task_id or "-",
                            marker,
                            verdict.get("passed"),
                            graded or "-",
                            ancestry(row.get("commit_hash"), graded),
                        )
                    )

    print(
        "COUNTS resolvable=%d artifact_lost=%d never_judged=%d zero_evidence=%d total=%d"
        % (
            counts["resolvable"],
            counts["artifact-lost"],
            counts["never-judged"],
            counts["zero-evidence"],
            sum(counts.values()),
        )
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
