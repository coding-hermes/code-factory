"""CF-310 — a failed fetch is a finding on every run, and `--json` answers refusals.

Three defects, one file, because each one is the same mistake in a different arm:
a probe that *looks* like it measured something it did not.

  1. **The failed fetch was gated on `behind == 0`.** A node that was behind
     origin/main AND whose `git fetch` failed printed only the behind count, so
     the operator was told the lag and never told the comparison ref was stale —
     the failure surfaced in the harmless case and vanished in the dangerous one.
     The `fetch` row is now unconditional: behind=1, behind=None and behind=0 all
     name it.
  2. **`--json` usage errors printed prose on stdout** (`RESULT: FAIL (usage: …)`),
     so a provisioner that runs the probe with `--json` and `json.loads`s stdout
     crashed on a refused argv — including argparse's own errors, which exit
     before any of this file's option checks run. Every refusal now emits ONE
     object on stdout and keeps its human sentence on stderr.
  3. **The `--workdir` docstring and `specs/NODE.md` claimed "no network"**, while
     `probe_local` has always run `git fetch --quiet --no-tags origin`
     (`scripts/node_freshness.py:510`). The code was right; the docs were wrong.

Non-JSON callers are unchanged: the same sentence on stderr and the same
`RESULT: FAIL (usage: …)` line on stdout, byte for byte.

Run: python3 -m unittest -v tests/test_node_freshness_fetch_and_json.py
"""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = ROOT / "scripts"
PROBE = SCRIPTS / "node_freshness.py"

sys.path.insert(0, str(SCRIPTS))
import node_freshness  # noqa: E402

# The 22 keys a provisioner reads. Both answers — a measurement and a refusal —
# must carry all of them, or a consumer keying off one field blanks silently.
SCHEMA = (
    "mode",
    "status",
    "result",
    "reason",
    "kind",
    "exit_code",
    "agent",
    "server",
    "home",
    "path",
    "branch",
    "head",
    "origin_main",
    "comparison_ref",
    "ancestor",
    "behind",
    "dirty_files",
    "differing_files",
    "remotes",
    "fetch_error",
    "error",
    "rows",
)

# Fixture git: never sign, never run a host hook, and never inherit a global
# identity that would make a fixture commit depend on whose box is running this.
GIT = [
    "git",
    "-c",
    "user.name=fixture",
    "-c",
    "user.email=fixture@example.invalid",
    "-c",
    "commit.gpgsign=false",
    "-c",
    "core.hooksPath=/dev/null",
]


def git_env() -> dict:
    env = dict(os.environ)
    env.update(
        {
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_CONFIG_SYSTEM": os.devnull,
            "GIT_CONFIG_NOSYSTEM": "1",
            "LC_ALL": "C",
            "LANG": "C",
        }
    )
    return env


def git(cwd: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run(
        [*GIT, "-C", str(cwd), *args],
        capture_output=True,
        text=True,
        check=False,
        env=git_env(),
    )


def git_ok(cwd: Path, *args: str) -> str:
    result = git(cwd, *args)
    assert result.returncode == 0, (
        f"git {' '.join(args)}: {result.stderr or result.stdout}"
    )
    return result.stdout


def advance(seed: Path, origin: Path, name: str) -> None:
    """One more commit on the seed, pushed to origin: the drift every arm measures."""
    (seed / f"{name}.txt").write_text(f"{name}\n")
    git_ok(seed, "add", f"{name}.txt")
    git_ok(seed, "commit", "-qm", name)
    git_ok(seed, "push", "-q", str(origin), "main")


def make_origin(scratch: Path) -> dict:
    """A bare origin with one commit, and the seed that pushes it."""
    origin = scratch / "origin.git"
    seed = scratch / "seed"
    seed.mkdir()
    git_ok(seed, "init", "-q", "-b", "main")
    (seed / "a.txt").write_text("one\n")
    git_ok(seed, "add", "a.txt")
    git_ok(seed, "commit", "-qm", "one")
    bare = subprocess.run(
        [*GIT, "init", "-q", "--bare", str(origin)],
        capture_output=True,
        text=True,
        check=False,
        env=git_env(),
    )
    assert bare.returncode == 0, bare.stderr
    git_ok(origin, "symbolic-ref", "HEAD", "refs/heads/main")
    git_ok(seed, "push", "-q", str(origin), "main")
    return {"origin": origin, "seed": seed}


def clone(origin: Path, where: Path) -> Path:
    result = subprocess.run(
        [*GIT, "clone", "-q", str(origin), str(where)],
        capture_output=True,
        text=True,
        check=False,
        env=git_env(),
    )
    assert result.returncode == 0, result.stderr
    return where


def run_probe(args, env=None) -> subprocess.CompletedProcess:
    return subprocess.run(
        [sys.executable, str(PROBE), *args],
        capture_output=True,
        text=True,
        check=False,
        env=dict(os.environ) if env is None else env,
    )


def measurement(**kwargs) -> "node_freshness.Measurement":
    """A measurement that would PASS, so every arm differs only in what it asserts."""
    base = dict(
        mode="local",
        target="/fixture",
        path="/fixture",
        exists=True,
        is_git=True,
        branch="main",
        head="a" * 40,
        comparison_ref="origin/main",
        origin_main="b" * 40,
        has_origin=True,
        remotes=["origin"],
        ancestor=True,
        behind=0,
        differing_files=[],
        dirty_files=[],
    )
    base.update(kwargs)
    return node_freshness.Measurement(**base)


def fetch_rows(finding) -> list:
    return [row for row in finding.rows if row.check == "fetch"]


class FailedFetchIsAlwaysReported(unittest.TestCase):
    """Defect 1: the fetch row is not gated on the behind count."""

    def test_failed_fetch_and_behind_one_reports_the_fetch_row(self):
        """The board's case: behind AND the ref stale. The lag alone is not the finding."""
        finding = node_freshness.classify(
            measurement(
                behind=1,
                differing_files=["b.txt"],
                fetch_error="fatal: unable to access 'origin': could not resolve host",
            )
        )
        rows = fetch_rows(finding)
        self.assertEqual(len(rows), 1, [r.check for r in finding.rows])
        self.assertEqual(rows[0].status, "FAIL")
        self.assertIn("git fetch origin failed", rows[0].value)
        self.assertIn("could not resolve host", rows[0].value)
        # The lag is still named: two independent findings, not one replacing the other.
        self.assertTrue(
            any(r.check == "sync" and r.status == "FAIL" for r in finding.rows)
        )
        self.assertEqual(finding.status, "FAIL")
        self.assertEqual(finding.exit_code, 1)
        self.assertIn("behind 1 commit(s)", finding.reason)
        self.assertIn("origin unreachable", finding.reason)

    def test_failed_fetch_and_uncountable_lag_reports_the_fetch_row(self):
        """behind=None used to swallow the fetch row too: nothing was reported at all."""
        finding = node_freshness.classify(
            measurement(
                behind=None,
                comparison_ref="",
                origin_main="",
                ancestor=None,
                fetch_error="timeout after 60s: git fetch",
            )
        )
        rows = fetch_rows(finding)
        self.assertEqual(len(rows), 1, [r.check for r in finding.rows])
        self.assertEqual(rows[0].status, "FAIL")
        self.assertIn("timeout after 60s", rows[0].value)
        self.assertEqual(finding.exit_code, 1)
        self.assertIn("the lag could not be counted", finding.reason)

    def test_failed_fetch_at_behind_zero_is_still_reported(self):
        """The one arm that already worked stays: a matching checkout with stale refs."""
        finding = node_freshness.classify(
            measurement(fetch_error="fatal: could not read from remote repository")
        )
        rows = fetch_rows(finding)
        self.assertEqual(len(rows), 1, [r.check for r in finding.rows])
        self.assertEqual(rows[0].status, "FAIL")
        self.assertEqual(finding.status, "FAIL")
        self.assertEqual(finding.exit_code, 1)
        # Quoted by the handbook: the sentence for the counted case must not drift.
        self.assertIn(
            "origin unreachable (lag counted from stale refs)", finding.reason
        )

    def test_no_fetch_row_when_the_fetch_succeeded(self):
        """The negative control: the row is a finding about the fetch, not a constant."""
        finding = node_freshness.classify(measurement())
        self.assertEqual(fetch_rows(finding), [])
        self.assertEqual(finding.status, "PASS")
        self.assertEqual(finding.exit_code, 0)


class JsonRefusals(unittest.TestCase):
    """Defect 2: with --json, a refused argv is one object on stdout, never prose."""

    def assert_one_object(self, result: subprocess.CompletedProcess) -> dict:
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertNotIn("RESULT:", result.stdout, result.stdout)
        self.assertTrue(result.stdout.lstrip().startswith("{"), result.stdout)
        payload = json.loads(result.stdout)  # trailing prose would fail here
        self.assertEqual(tuple(payload), SCHEMA)
        self.assertEqual(payload["status"], "FAIL")
        self.assertEqual(payload["exit_code"], 2)
        self.assertTrue(payload["rows"], payload)
        self.assertTrue(all(row["status"] == "FAIL" for row in payload["rows"]))
        # The human sentence is still printed — on stderr, where prose belongs.
        self.assertIn("RESULT: FAIL", result.stderr)
        return payload

    def test_json_usage_error_prints_no_mode_refusal_as_an_object(self):
        payload = self.assert_one_object(run_probe(["--json"]))
        self.assertEqual(payload["kind"], "usage")
        self.assertIn("one mode is required", payload["reason"])
        self.assertIn("one mode is required", payload["rows"][0]["value"])

    def test_json_usage_error_for_two_modes_is_an_object(self):
        payload = self.assert_one_object(
            run_probe(["--json", "--workdir", ".", "--agent", "cf-node"])
        )
        self.assertIn("exclusive", payload["reason"])

    def test_json_argparse_error_is_an_object(self):
        """argparse exits before any option check: the object cannot wait for opts."""
        payload = self.assert_one_object(run_probe(["--json", "--bogus"]))
        self.assertIn("unrecognized arguments", payload["reason"])

    def test_json_argparse_bad_value_is_an_object(self):
        payload = self.assert_one_object(
            run_probe(["--json", "--workdir", ".", "--timeout", "abc"])
        )
        self.assertIn("--timeout", payload["reason"])

    def test_json_ceiling_refusal_is_an_object(self):
        """The CF-247 refusal is a refusal too: it must not fall out of the contract."""
        payload = self.assert_one_object(
            run_probe(
                ["--json", "--agent", "cf-node", "--server", "s", "--timeout", "900"]
            )
        )
        self.assertIn("ceiling", payload["reason"])

    def test_non_json_usage_error_keeps_its_bytes(self):
        """Non-JSON callers are untouched: message on stderr, RESULT on stdout."""
        message = "--workdir and --agent/--server are exclusive"
        result = run_probe(["--workdir", ".", "--agent", "cf-node", "--server", "s"])
        self.assertEqual(result.returncode, 2)
        self.assertEqual(result.stdout, f"RESULT: FAIL (usage: {message})\n")
        self.assertEqual(result.stderr, f"{message}\n")

    def test_refusal_object_publishes_the_same_schema_as_a_measurement(self):
        """One schema whichever arm answered — the reason it is built in one place."""
        finding = node_freshness.classify(measurement())
        measured = node_freshness.as_dict(measurement(), finding)
        refused = node_freshness.refusal_object("usage", "a refusal")
        self.assertEqual(tuple(refused), tuple(measured))
        self.assertEqual(tuple(refused), SCHEMA)


class WorkdirModeFixtures(unittest.TestCase):
    """Defect 3 and the regression floor: --workdir still measures a real checkout."""

    def test_a_clone_in_sync_with_its_origin_passes(self):
        with tempfile.TemporaryDirectory() as scratch:
            paths = make_origin(Path(scratch))
            up_to_date = clone(paths["origin"], Path(scratch) / "node")
            result = run_probe(["--workdir", str(up_to_date)])
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("RESULT: PASS", result.stdout)
            self.assertIn("ancestor=true behind=0", result.stdout)
            # --workdir fetches: the row set says the ref was refreshed, and the
            # PASS is a measurement against origin rather than against local refs.
            self.assertNotIn("FAIL  fetch", result.stdout)

    def test_workdir_json_carries_the_measurement(self):
        with tempfile.TemporaryDirectory() as scratch:
            paths = make_origin(Path(scratch))
            up_to_date = clone(paths["origin"], Path(scratch) / "node")
            result = run_probe(["--workdir", str(up_to_date), "--json"])
            self.assertEqual(result.returncode, 0, result.stderr)
            payload = json.loads(result.stdout)
            self.assertEqual(tuple(payload), SCHEMA)
            self.assertEqual(payload["status"], "PASS")
            self.assertEqual(payload["behind"], 0)
            self.assertEqual(payload["branch"], "main")
            self.assertEqual(payload["fetch_error"], "")

    def test_a_behind_checkout_whose_fetch_fails_names_both(self):
        """End to end: behind=1 AND an unreachable origin. The board's exact case.

        The origin ref is advanced while the remote is still reachable, then the
        URL is broken — so the checkout really is one commit behind a ref it can no
        longer refresh. That is what the probe meets when a node loses the network
        after its last successful fetch.
        """
        with tempfile.TemporaryDirectory() as scratch:
            paths = make_origin(Path(scratch))
            behind = clone(paths["origin"], Path(scratch) / "node")
            advance(paths["seed"], paths["origin"], "b")
            # Refresh origin/main while origin still answers, then cut the wire.
            git_ok(behind, "fetch", "-q", "origin", "main:refs/remotes/origin/main")
            gone = str(Path(scratch) / "gone.git")
            git_ok(behind, "remote", "set-url", "origin", gone)

            result = run_probe(["--workdir", str(behind)])
            self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
            self.assertIn("FAIL  fetch — git fetch origin failed", result.stdout)
            self.assertIn("behind=1", result.stdout)
            self.assertIn("RESULT: FAIL", result.stdout)
            self.assertIn("behind 1 commit(s)", result.stdout)
            self.assertIn("origin unreachable", result.stdout)


class MissingSiblingRefusalAnswersJson(unittest.TestCase):
    """The import refusal is outside argv handling, and it must still answer --json."""

    def lone_copy(self, scratch: Path) -> Path:
        directory = scratch / "scripts"
        directory.mkdir()
        target = directory / "node_freshness.py"
        target.write_text(PROBE.read_text(encoding="utf-8"), encoding="utf-8")
        return target

    def test_missing_sibling_with_json_emits_an_object(self):
        with tempfile.TemporaryDirectory() as scratch:
            lone = self.lone_copy(Path(scratch))
            result = subprocess.run(
                [sys.executable, str(lone), "--workdir", ".", "--json"],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
            self.assertNotIn("RESULT:", result.stdout)
            payload = json.loads(result.stdout)
            self.assertEqual(tuple(payload), SCHEMA)
            self.assertEqual(payload["kind"], "missing-sibling")
            self.assertIn("bunker_exec.py", payload["reason"])
            self.assertNotIn("Traceback", result.stdout + result.stderr)

    def test_missing_sibling_without_json_keeps_its_prose(self):
        with tempfile.TemporaryDirectory() as scratch:
            lone = self.lone_copy(Path(scratch))
            result = subprocess.run(
                [sys.executable, str(lone), "--workdir", "."],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn("RESULT: FAIL (missing sibling module", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=2)
