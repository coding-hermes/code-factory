#!/usr/bin/env python3
"""dispatch_probe.py — measure whether this host can spawn a one-shot agent.

CF-561: control-host worker dispatch died while the gateway session store
contended. Every foreman tick in the code-factory family dispatches workers
through `hermes chat` / `hermes -z`, so when `session.create` cannot write, the
whole family goes quiet and nothing in the repository notices: the refusal is
just an empty worker log and a tick that reports "no progress".

This probe is the standing recurrence instrument. It runs ONE bare one-shot
spawn, classifies the result, appends a dated record, and exits non-zero on
refusal so a scheduled runner (cron) accumulates evidence instead of silence.

Binary resolution (CF-565): the probe does NOT trust the caller's PATH. The
scheduled cron runner inherits a minimal environment whose PATH misses
`~/.local/bin`, so every early firing minted rc=127 "hermes not found on PATH"
records instead of measuring. Resolution order:

  1. ``HERMES_BIN`` — absolute path to the hermes launcher; when set it must
     be an existing executable file, else the probe records a resolution
     failure (no silent fall-through to other candidates).
  2. ``hermes`` on ``$PATH`` (the pre-CF-565 behaviour, preserved for
     interactive callers).
  3. Well-known fleet install locations: ``~/.local/bin/hermes`` (the
     documented launcher wrapper), then the real binary inside the
     hermes-agent checkout behind that wrapper.

Each record names the resolved binary and how it was found
(``resolved_via``), so a scheduled record proves which arm fired.

Classification is deliberately conservative: an answer only counts when the
child exits 0 AND the answer text arrives. A spawn that returns nothing at the
timeout is a retry loop on a wedged admission path, not a slow model, and it is
recorded as `timeout` — never as success.

Usage:
  python3 scripts/dispatch_probe.py                 # probe, append, exit 0/1
  python3 scripts/dispatch_probe.py --timeout 45    # bounded probe
  python3 scripts/dispatch_probe.py --no-record     # probe only
  python3 scripts/dispatch_probe.py --stub-refusal  # RED CONTROL

The red control points the probe at a stub `hermes` that reproduces the refusal
class ("Gateway connection failed; no local fallback", exit 1) without touching
the live gateway. It passes only when the probe reports a refusal — an
instrument that cannot fail is not an instrument.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

DEFAULT_MODEL = os.environ.get("HERMES_PROBE_MODEL", "z-ai/glm-5.3-flashx")
DEFAULT_PROVIDER = os.environ.get("HERMES_PROBE_PROVIDER", "commandcode")
DEFAULT_RECORD = Path.home() / ".hermes/logs/code-factory-dispatch-probe.jsonl"
PROMPT = "reply with exactly OK"
REFUSAL_STUB = """#!/bin/sh
echo "Error: Gateway connection failed; no local fallback" >&2
exit 1
"""
STORE_CANDIDATES = ("state.db", "state.db-wal")
NOT_FOUND = "hermes not found on PATH"


def hermes_fallback_candidates() -> tuple[Path, ...]:
    """Well-known install locations tried after $PATH (CF-565)."""
    hermes_home = Path(os.environ.get("HERMES_HOME") or (Path.home() / ".hermes"))
    return (
        Path.home() / ".local" / "bin" / "hermes",
        hermes_home / "hermes-agent" / ".hermes" / "bin" / "hermes",
    )


def resolve_binary() -> tuple[str | None, str]:
    """Locate the hermes launcher without trusting the caller's PATH.

    Returns ``(executable_or_None, how_it_was_resolved)``. The second element
    is recorded verbatim so a scheduled record proves which arm fired.
    """
    override = os.environ.get("HERMES_BIN")
    if override:
        path = Path(override).expanduser()
        if path.is_file() and os.access(path, os.X_OK):
            return str(path), f"HERMES_BIN={override}"
        return None, f"HERMES_BIN={override} (not an executable file)"
    found = shutil.which("hermes")
    if found:
        return found, "PATH"
    for candidate in hermes_fallback_candidates():
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate), f"fallback:{candidate}"
    return None, "PATH+fallbacks"


def store_sizes() -> dict:
    """Byte sizes of the gateway session store and its WAL, if present."""
    root = Path(os.environ.get("HERMES_HOME") or (Path.home() / ".hermes"))
    out = {}
    for name in STORE_CANDIDATES:
        path = root / name
        try:
            out[name] = path.stat().st_size
        except OSError:
            out[name] = None
    return out


def classify(rc: int, text: str) -> str:
    """Map a completed child to one of ok / refused / timeout / no_answer."""
    if rc == 124 or (rc != 0 and not text.strip()):
        return "timeout"
    if rc != 0:
        return "refused"
    return "ok" if text.strip() else "no_answer"


def run_probe(timeout: int, path_prefix: str | None = None) -> dict:
    if path_prefix:
        exe = shutil.which("hermes", path=path_prefix)
        resolved_via = f"PATH({path_prefix})"
    else:
        exe, resolved_via = resolve_binary()
    env = dict(os.environ)
    if path_prefix:
        env["PATH"] = path_prefix + os.pathsep + env.get("PATH", "")
    cmd = [
        exe or "hermes",
        "-z",
        PROMPT,
        "-m",
        DEFAULT_MODEL,
        "--provider",
        DEFAULT_PROVIDER,
    ]
    started = time.time()
    rc = 0
    text = ""
    if not exe:
        rc, text = 127, "hermes not found on PATH"
    else:
        try:
            done = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=timeout,
                env=env,
                check=False,
            )
            rc = done.returncode
            text = (done.stdout or "") + (done.stderr or "")
        except subprocess.TimeoutExpired:
            rc, text = 124, ""
    return {
        "ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "host": os.uname().nodename,
        "model": DEFAULT_MODEL,
        "provider": DEFAULT_PROVIDER,
        "binary": exe,
        "resolved_via": resolved_via,
        "rc": rc,
        "outcome": classify(rc, text),
        "elapsed_s": round(time.time() - started, 1),
        "answer": " ".join(text.split())[:200],
        "store_bytes": store_sizes(),
    }


def red_control(timeout: int) -> int:
    """Prove the probe reports a refusal: stub `hermes` reproducing the fault."""
    with tempfile.TemporaryDirectory(prefix="cf561-red-") as tmp:
        stub = Path(tmp) / "hermes"
        stub.write_text(REFUSAL_STUB, encoding="utf-8")
        stub.chmod(0o755)
        rec = run_probe(timeout, path_prefix=tmp)
    rec["mode"] = "red-control"
    print(json.dumps(rec, indent=2))
    if rec["outcome"] == "refused":
        print("RED CONTROL: PASS — the probe reports the refusal class")
        return 0
    print(f"RED CONTROL: FAIL — probe reported {rec['outcome']!r}, not 'refused'")
    return 1


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument(
        "--timeout", type=int, default=120, help="seconds to wait (default 120)"
    )
    ap.add_argument("--record", default=str(DEFAULT_RECORD), help="JSONL record path")
    ap.add_argument("--no-record", action="store_true", help="do not append a record")
    ap.add_argument("--stub-refusal", action="store_true", help="run the red control")
    a = ap.parse_args(argv)

    if a.stub_refusal:
        return red_control(a.timeout)

    rec = run_probe(a.timeout)
    print(json.dumps(rec, indent=2))
    if not a.no_record:
        path = Path(a.record).expanduser()
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(rec, sort_keys=True) + "\n")
        print(f"recorded: {path}")
    return 0 if rec["outcome"] == "ok" else 1


if __name__ == "__main__":
    sys.exit(main())
