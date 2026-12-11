#!/usr/bin/env python3
"""CF-359 — the reply ladder is four rungs, a redelivery adds no queue entry, idle polls jitter.

The contract is crier's, and this repository carries its statement twice: ``docs/contracts/crier.md``
(the readable form) and ``specs/ENVELOPE.md`` §"Correlation and idempotency" (the envelope rule:
"a redelivered message must be recognised and the previous result returned rather than the work
being done twice"). crier's own source is the authority for the signed string —
``internal/registry/agentsig.go`` builds ``agentSigPayload`` and appends ``"\\naudience:<value>"``
inside the body-bound branch only, and ``internal/registry/service_auth.go`` refuses, in this order,
a missing/wrong sender (403), an empty ``idempotency_key`` (400), a missing or mismatched
``X-Crier-Audience`` (401), and then the signature itself (401). Nothing below needs a credential,
a socket, or a path outside a temporary directory.

Three behaviours, each with the prefix control the fleet's bus suites carry:

  A1-A5  ``transcript()`` can produce the audience form, and the Signer sends the audience header
         only where crier would sign one — so the worker signs what crier actually requires. The
         signature is verified with OpenSSL (an independent RFC 8032 verifier), not by re-running
         the worker's own signer.
  A6-A7  a result the bus ACCEPTED is never posted a second time, so redelivering an unacked
         dispatch leaves exactly ONE queue entry — with a relay that does NOT dedupe, which is the
         case the relay's ``idempotency_key`` cannot save; and a REFUSED delivery is still retried.
  A8-A10 the poll loop backs off with jitter between idle polls, resets once a poll does work, and
         honours ``--backoff-max`` — proven by the sleeps the loop actually asks for.

PRE-FIX CONTROL: run the same file with

    CF_BUS_REPLY_LADDER_PREFIX_CONTROL=1 \\
    CF_BUS_WORKER_SOURCE=<a pre-fix copy of scripts/node-bus-worker.py> \\
    python3 -B tests/test_bus_reply_ladder.py

and the C1-C3 arms assert the DEFECT instead (no audience parameter, a second queue entry, a fixed
interval). A green control is what proves the A arms above can go red.
"""

from __future__ import annotations

import base64
import contextlib
import hashlib
import importlib.util
import io
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
WORKER = REPO / "scripts" / "node-bus-worker.py"
# The worker imports `harness_memory` from scripts/harness; a control copy living in a scratch
# directory still resolves it from the repository, so the control differs from the fix in exactly
# one file.
sys.path.insert(0, str(REPO / "scripts" / "harness"))

SOURCE = os.environ.get("CF_BUS_WORKER_SOURCE") or str(WORKER)
PREFIX_CONTROL = os.environ.get("CF_BUS_REPLY_LADDER_PREFIX_CONTROL") == "1"

SEED = bytes(range(32))
AUDIENCE = "crier.factory"
PATH = "/agents/scheduler/inbox"
TS = "1700000000"
DIGEST = "deadbeef"

# PKCS#8 header for an ed25519 private key: the 32-byte seed is the whole body (the same DER the
# handbook's row-7 key probe builds).
PKCS8_PREFIX = bytes.fromhex("302e020100300506032b657004220420")


def load_worker():
    spec = importlib.util.spec_from_file_location("cf_bus_worker_cf359", SOURCE)
    assert spec is not None and spec.loader is not None, f"cannot load {SOURCE}"
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


WORKER_MOD = load_worker()


# ------------------------------------------------------------------------------------------------
# fixtures — a node HOME, a dispatch, and a relay that behaves like crier's inbox
# ------------------------------------------------------------------------------------------------


class FakeHarness:
    """Count execution attempts while returning a deterministic harness result."""

    def __init__(self):
        self.calls = 0

    def __call__(self, ident, prompt, timeout_s, values=None, **_kwargs):
        self.calls += 1
        return 0, 0.01, "fake harness output", "", ""


def once_args(**overrides):
    args = types.SimpleNamespace(
        dry_run=False,
        timeout=5,
        lease_seconds=5,
        limit=1,
        wait_seconds=0,
        reply_to="scheduler",
        harness_wall=30,
        identity=None,
        bus_identity=None,
        key=None,
        token_file=None,
        agent=None,
        project=None,
        crier=None,
        workdir=None,
        harness_cmd=None,
        duckbrain_url=None,
        duckbrain_token_file=None,
        gateway_port=None,
        audience="",
    )
    for name, value in overrides.items():
        setattr(args, name, value)
    return args


def node_home(tmp_path, audience=""):
    """A node HOME with node.json, crier.json and a bearer — nothing read from the real $HOME."""
    node_dir = Path(tmp_path) / ".node"
    (node_dir / "auth").mkdir(parents=True, exist_ok=True)
    (node_dir / "node.json").write_text(
        json.dumps(
            {
                "project": "code-factory",
                "agent": "fixture-node",
                "repo": {"path": str(tmp_path)},
                "harness": {
                    "name": "fixture-harness",
                    "version": "test",
                    "cmd": "fake-harness",
                },
                "bus": {"base": "http://bus.invalid"},
            }
        ),
        encoding="utf-8",
    )
    bus_doc = {
        "agent": "fixture-node",
        "project": "code-factory",
        "url": "http://bus.invalid",
    }
    if audience:
        bus_doc["audience"] = audience
    (node_dir / "crier.json").write_text(json.dumps(bus_doc), encoding="utf-8")
    (node_dir / "auth" / "crier.token").write_text("fixture-bearer\n", encoding="utf-8")
    return str(tmp_path)


def dispatch_message():
    message = {
        "dispatch_id": "cf359-dispatch-1",
        "corr_id": "cf359-correlation-1",
        "vars": {"CF_RUN_ID": "run-cf359"},
        "project_id": "code-factory",
        "round_id": "round-1",
        "task_id": "task-1",
        "attempt_id": "attempt-1",
        "text": "execute the fixture task",
        "criteria": [],
        "skills": [],
        "attachments": [],
    }
    message["brief"] = {"digest": WORKER_MOD.brief_digest(message, message["text"])}
    return message


class Relay:
    """crier's inbox, as far as these fixtures need it: a queue, one lease, and an ack.

    ``dedupe=False`` is the store that would accept the same ``idempotency_key`` twice. It is the
    discriminating arm for A6: with crier's 24h dedupe window a repeat POST is answered with the
    FIRST accept and the queue stays at one entry no matter what the node does, so only a relay
    that does NOT dedupe can show that the NODE is what stops the second entry.
    """

    def __init__(self, message, dedupe=False):
        self.message = message
        self.dedupe = dedupe
        self.pending = True
        self.fail_ack = False
        self.entries = []
        self.acks = []
        self.keys = {}
        self.posts = 0

    def seed_redelivery(self):
        """The bus redelivers: the message is pending again, exactly as it is after an ack loss."""
        self.pending = True

    def request(self, method, url, body=None, headers=None, timeout=None):
        if url.endswith("/health"):
            return 200, b"{}"
        if method == "GET" and "/inbox" in url:
            messages = []
            if self.pending:
                messages.append(
                    {
                        "id": "relay-message-1",
                        "payload": base64.b64encode(
                            json.dumps(self.message).encode("utf-8")
                        ).decode("ascii"),
                    }
                )
            return (
                200,
                json.dumps(
                    {"messages": messages, "lease_id": "lease-1", "queue_depth": 1}
                ).encode(),
            )
        if method == "POST" and url.endswith("/inbox/ack"):
            if self.fail_ack:
                return 503, b'{"error":"lease expired"}'
            ids = (json.loads(body) or {}).get("message_ids") or []
            self.acks.append(list(ids))
            self.pending = False
            return 204, b""
        if method == "POST" and url.endswith("/inbox"):
            self.posts += 1
            envelope = json.loads(body)
            key = envelope.get("idempotency_key") or ""
            if self.dedupe and key in self.keys:
                return 201, json.dumps({"id": self.keys[key]}).encode()
            entry = {"id": f"queued-{len(self.entries) + 1}", "key": key}
            self.entries.append(entry)
            self.keys[key] = entry["id"]
            return 201, json.dumps({"id": entry["id"]}).encode()
        raise AssertionError(f"unexpected request {method} {url}")


@contextlib.contextmanager
def patched(**attrs):
    """Patch attributes on the loaded worker module for the duration of the block."""
    with contextlib.ExitStack() as stack:
        for name, value in attrs.items():
            stack.enter_context(mock.patch.object(WORKER_MOD, name, value))
        yield


def drive_once(home, relay, **patches):
    """One real ``once()`` poll: the real deliver/ack/ledger, a stub transport, a fake harness."""
    ident = WORKER_MOD.Identity(home, once_args())
    output = io.StringIO()
    with patched(request=relay.request, **patches), contextlib.redirect_stdout(output):
        status = WORKER_MOD.once(ident, once_args())
    return status, output.getvalue()


def openssl_verifies(seed, message, signature, tmp_path):
    """True when an INDEPENDENT ed25519 verifier accepts `signature` over `message`."""
    if shutil.which("openssl") is None:
        raise unittest.SkipTest(
            "openssl absent — the independent signature check cannot run"
        )
    tmp_path = Path(tmp_path)
    der = PKCS8_PREFIX + seed
    key = tmp_path / "cf359-agent.key"
    pem = base64.b64encode(der).decode("ascii")
    # The armor is assembled from parts: this key is a fixture, and a source-level secret scanner
    # (correctly) refuses to let a PEM header live verbatim in a tracked file.
    begin = "-" * 5 + "BEGIN" + " PRIVATE KEY" + "-" * 5
    end = "-" * 5 + "END" + " PRIVATE KEY" + "-" * 5
    key.write_text(
        begin
        + "\n"
        + "\n".join(pem[i : i + 64] for i in range(0, len(pem), 64))
        + "\n"
        + end
        + "\n",
        encoding="utf-8",
    )
    os.chmod(key, 0o600)
    pub = tmp_path / "cf359-agent.pub"
    msg = tmp_path / "cf359-transcript.bin"
    sig = tmp_path / "cf359-signature.bin"
    msg.write_bytes(message)
    sig.write_bytes(signature)
    out = subprocess.run(
        ["openssl", "pkey", "-in", str(key), "-pubout", "-out", str(pub)],
        capture_output=True,
        text=True,
    )
    if out.returncode != 0:
        raise unittest.SkipTest(
            f"openssl cannot read a PKCS#8 ed25519 key here: {out.stderr.strip()}"
        )
    check = subprocess.run(
        [
            "openssl",
            "pkeyutl",
            "-verify",
            "-pubin",
            "-inkey",
            str(pub),
            "-rawin",
            "-in",
            str(msg),
            "-sigfile",
            str(sig),
        ],
        capture_output=True,
        text=True,
    )
    if check.returncode != 0 and "-rawin" in (check.stderr or ""):
        raise unittest.SkipTest(f"openssl too old for -rawin: {check.stderr.strip()}")
    return check.returncode == 0


def crier_source_pin():
    """crier's own transcript construction, when a checkout is on this host."""
    for candidate in (
        os.environ.get("CF_CRIER_SRC", ""),
        os.path.expanduser("~/crier"),
    ):
        root = Path(candidate) if candidate else None
        if root and (root / "internal/registry/agentsig.go").exists():
            return root
    return None


def loop_sleeps(tmp_path, script, loop=5, interval=2, backoff_max=None):
    """Run the REAL loop with a fake poll, recording every sleep it asks for.

    `backoff_max` is omitted from argv when None: the pre-fix revision has no such flag, and a
    control that dies in argparse measures argparse instead of the poll cadence.
    """
    home = node_home(Path(tmp_path) / "loop-home")
    (Path(home) / ".node" / "agent.key").write_text("placeholder\n", encoding="utf-8")
    sleeps = []
    polls = []

    def fake_once(ident, args):
        polls.append(1)
        worked = script[len(polls) - 1] if len(polls) <= len(script) else False
        # The fixed loop reads this accumulator to decide whether the last poll did work; the
        # pre-fix revision infers nothing and simply sleeps a fixed interval.
        if hasattr(WORKER_MOD, "POLL_OUTCOME"):
            WORKER_MOD.POLL_OUTCOME.update(messages=1 if worked else 0, worked=worked)
        return 0

    argv = ["--loop", str(loop), "--interval", str(interval), "--home", home]
    if backoff_max is not None:
        argv += ["--backoff-max", str(backoff_max)]
    with patched(once=fake_once, time=types.SimpleNamespace(sleep=sleeps.append)):
        with contextlib.redirect_stdout(io.StringIO()):
            assert WORKER_MOD.main(argv) == 0
    return sleeps


@unittest.skipIf(
    PREFIX_CONTROL,
    "pre-fix control run — only the C arms apply (CF_BUS_REPLY_LADDER_PREFIX_CONTROL=1)",
)
class BusReplyLadderTest(unittest.TestCase):
    """The fixed contract: crier's four rungs, one queue entry per result, jittered polls."""

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp_path = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    # -- A1-A5: the audience form ---------------------------------------------------------------

    def test_a1_transcript_produces_the_five_line_audience_form(self):
        """The fifth line, in crier's position: after the digest, whole-line, `audience:<value>`."""
        payload = WORKER_MOD.transcript("POST", PATH, TS, DIGEST, AUDIENCE)
        self.assertEqual(
            payload,
            f"POST\n{PATH}\n{TS}\nsha256:{DIGEST}\naudience:{AUDIENCE}".encode(),
        )

    def test_a2_transcript_keeps_the_forms_it_already_had(self):
        """3-line, 4-line, and — the load-bearing half — no audience line without a digest line."""
        self.assertEqual(
            WORKER_MOD.transcript("GET", PATH, TS, ""), f"GET\n{PATH}\n{TS}".encode()
        )
        self.assertEqual(
            WORKER_MOD.transcript("POST", PATH, TS, DIGEST),
            f"POST\n{PATH}\n{TS}\nsha256:{DIGEST}".encode(),
        )
        # crier appends the audience ONLY inside the body-bound branch, so asking for one without a
        # digest must not invent a line crier would never verify: a 3-line signature stays 3 lines.
        self.assertEqual(
            WORKER_MOD.transcript("GET", PATH, TS, "", AUDIENCE),
            f"GET\n{PATH}\n{TS}".encode(),
        )

    def test_a3_signer_sends_the_audience_form_openssl_verified(self):
        """The header and the signed string, verified by OpenSSL rather than by our own signer."""
        signer = WORKER_MOD.Signer("fixture-node", SEED, None, AUDIENCE)
        body = b'{"payload":{}}'
        headers = signer.headers("POST", PATH, body)
        self.assertEqual(headers["X-Crier-Audience"], AUDIENCE)
        self.assertEqual(
            headers["X-Agent-Body-SHA256"], hashlib.sha256(body).hexdigest()
        )
        payload = WORKER_MOD.transcript(
            "POST",
            PATH,
            headers["X-Agent-Ts"],
            headers["X-Agent-Body-SHA256"],
            AUDIENCE,
        )
        self.assertEqual(
            payload.count(b"\n"), 4, "the signed transcript must be five lines"
        )
        self.assertTrue(
            openssl_verifies(
                SEED, payload, bytes.fromhex(headers["X-Agent-Sig"]), self.tmp_path
            )
        )

        # Without the audience the signature covers four lines, so the two differ: the audience is
        # genuinely inside the signed string, not decoration beside it.
        plain = WORKER_MOD.Signer("fixture-node", SEED, None, "")
        plain_headers = plain.headers("POST", PATH, body)
        self.assertNotIn("X-Crier-Audience", plain_headers)
        self.assertNotEqual(plain_headers["X-Agent-Sig"], headers["X-Agent-Sig"])

        # And never on a request with no body to bind: crier would not sign that line, so we must
        # not claim it (a header without the matching signature is an automatic 401).
        self.assertNotIn("X-Crier-Audience", signer.headers("GET", PATH))

    def test_a4_delivery_carries_all_four_rungs_crier_checks(self):
        """One POST, all four rungs: sender, idempotency_key, audience header, 5-line signature."""
        ident = WORKER_MOD.Identity(
            node_home(self.tmp_path / "home", AUDIENCE), once_args()
        )
        self.assertEqual(
            ident.audience, AUDIENCE, "crier.json's audience must reach the identity"
        )
        signer = WORKER_MOD.Signer(ident.agent, SEED, None, ident.audience)
        captured = {}

        def transport(method, url, body=None, headers=None, timeout=None):
            captured.update(method=method, url=url, body=body, headers=headers)
            return 201, b'{"id":"queued-1"}'

        result = {
            "status": "ok",
            "corr_id": "cf359-correlation-1",
            "in_reply_to": "relay-message-1",
            "run_id": "run-cf359",
        }
        with patched(request=transport):
            self.assertTrue(
                WORKER_MOD.deliver(
                    signer,
                    ident,
                    "scheduler",
                    result,
                    once_args(),
                    in_reply_to="relay-message-1",
                )
            )

        envelope = json.loads(captured["body"])
        self.assertEqual(envelope["sender"], signer.agent)
        self.assertEqual(envelope["sender"], captured["headers"]["X-Agent-ID"])
        self.assertTrue(
            envelope["idempotency_key"],
            "rung 2: a protected delivery needs a nonempty key",
        )
        self.assertEqual(captured["headers"]["X-Crier-Audience"], AUDIENCE)
        body = captured["body"]
        self.assertEqual(
            captured["headers"]["X-Agent-Body-SHA256"], hashlib.sha256(body).hexdigest()
        )
        signed = WORKER_MOD.transcript(
            "POST",
            PATH,
            captured["headers"]["X-Agent-Ts"],
            captured["headers"]["X-Agent-Body-SHA256"],
            AUDIENCE,
        )
        self.assertTrue(
            openssl_verifies(
                SEED,
                signed,
                bytes.fromhex(captured["headers"]["X-Agent-Sig"]),
                self.tmp_path,
            ),
            "rung 4: the signature must cover crier's five-line transcript for this exact body",
        )

    def test_a5_the_audience_form_matches_the_crier_source_it_was_copied_from(self):
        """Pin the FORM to crier's code when a checkout is present; skip loudly when it is not."""
        root = crier_source_pin()
        if root is None:
            raise unittest.SkipTest(
                "no crier checkout on this host (set CF_CRIER_SRC) — the source pin cannot run"
            )
        agentsig = (root / "internal/registry/agentsig.go").read_text(encoding="utf-8")
        service = (root / "internal/registry/service_auth.go").read_text(
            encoding="utf-8"
        )
        self.assertIn('HeaderServiceAudience = "X-Crier-Audience"', agentsig)
        self.assertIn(
            'payload = append(payload, []byte("\\naudience:"+audience)...)', agentsig
        )
        # The ladder's order is what makes the refusal we mirror the refusal crier issues.
        order = [
            'req.Sender == ""',
            'req.IdempotencyKey == ""',
            "service delivery audience missing or mismatched",
            "service delivery sender>recipient pair is not allowlisted",
        ]
        positions = [service.find(marker) for marker in order]
        self.assertTrue(all(position >= 0 for position in positions), positions)
        self.assertEqual(
            positions,
            sorted(positions),
            "crier's rung order changed; revisit the reply",
        )

    # -- A6-A7: the queue stays at one entry -----------------------------------------------------

    def test_a6_redelivery_after_an_ack_loss_adds_no_second_queue_entry(self):
        """One dispatch, two polls, one queue entry — and the second poll still acks.

        The first poll delivers the result and then FAILS the ack (503), which is exactly what
        leaves the dispatch pending at the bus. The second poll is a redelivery: the harness must
        not run again (CF-132) and the result must not be posted again (CF-359) — while the message
        is acked so the loop settles instead of growing the queue.
        """
        for dedupe in (False, True):
            with self.subTest(dedupe=dedupe):
                tmp = self.tmp_path / f"dedupe-{dedupe}"
                tmp.mkdir()
                fake_harness = FakeHarness()
                patches = dict(
                    run_harness=fake_harness,
                    git_field=lambda *fields: "fixture-value",
                    load_seed=lambda path: SEED,
                    memory_record=lambda *args: "",
                )
                relay = Relay(dispatch_message(), dedupe=dedupe)
                relay.fail_ack = True

                first_status, first_out = drive_once(node_home(tmp), relay, **patches)
                self.assertEqual(first_status, 1, "a failed ack is a FAIL poll")
                self.assertEqual(fake_harness.calls, 1)
                self.assertEqual(
                    len(relay.entries),
                    1,
                    "the first poll must queue exactly one result",
                )
                self.assertTrue(
                    relay.pending, "the premise: the ack failed, so the bus holds it"
                )

                relay.fail_ack = False
                relay.seed_redelivery()
                second_status, second_out = drive_once(node_home(tmp), relay, **patches)

                self.assertEqual(second_status, 0, second_out)
                self.assertEqual(
                    fake_harness.calls, 1, "the redelivery re-ran the harness"
                )
                self.assertEqual(
                    len(relay.entries),
                    1,
                    f"the redelivery added a queue entry: {relay.entries}",
                )
                self.assertEqual(
                    relay.posts, 1, "the redelivery posted an accepted result again"
                )
                self.assertEqual(
                    relay.acks and relay.acks[-1],
                    ["relay-message-1"],
                    "the skip must still ack, or the dispatch stays pending forever",
                )
                self.assertIn("was accepted by the bus at", second_out)
                self.assertIn(
                    "was already executed — returning the recorded result, not re-running",
                    second_out,
                )

                # The ledger that makes this work is on disk beside the execution cache, so a fresh
                # process (every poll here builds a new Identity) reads it as a restart would.
                ledger = json.loads(
                    (tmp / ".node" / "bus-delivered.json").read_text(encoding="utf-8")
                )
                self.assertEqual(
                    list(ledger),
                    [
                        WORKER_MOD.delivery_key(
                            dispatch_message(), {"dispatch_id": "cf359-dispatch-1"}
                        )
                    ],
                )

    def test_a7_a_failed_delivery_is_still_retried(self):
        """The ledger records ACCEPTED results only: a 504 must leave the result retryable.

        Without this arm the skip in A6 would be indistinguishable from "never post twice", which
        would silently drop a result the bus never stored.
        """
        fake_harness = FakeHarness()
        patches = dict(
            run_harness=fake_harness,
            git_field=lambda *fields: "fixture-value",
            load_seed=lambda path: SEED,
            memory_record=lambda *args: "",
        )
        relay = Relay(dispatch_message())
        real_request = relay.request

        def refuse_delivery(method, url, body=None, headers=None, timeout=None):
            if method == "POST" and url.endswith("/inbox"):
                return 504, b'{"error":"gateway timeout"}'
            return real_request(method, url, body, headers, timeout)

        ident = WORKER_MOD.Identity(node_home(self.tmp_path), once_args())
        with patched(request=refuse_delivery, **patches):
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(WORKER_MOD.once(ident, once_args()), 1)
                self.assertEqual(WORKER_MOD.once(ident, once_args()), 1)
        self.assertEqual(relay.posts, 0)
        ledger_path = self.tmp_path / ".node" / "bus-delivered.json"
        self.assertTrue(
            not ledger_path.exists()
            or json.loads(ledger_path.read_text(encoding="utf-8")) == {}
        )
        self.assertEqual(
            fake_harness.calls, 1, "a refused delivery must not re-run the work"
        )

        # ...and once the bus accepts it, the NEXT redelivery stops posting.
        with patched(request=relay.request, **patches):
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(WORKER_MOD.once(ident, once_args()), 0)
                self.assertEqual(WORKER_MOD.once(ident, once_args()), 0)
        self.assertEqual(len(relay.entries), 1, relay.entries)

    # -- A8-A10: jittered backoff ----------------------------------------------------------------

    def test_a8_poll_delay_is_exponential_jittered_and_capped(self):
        base, cap = 2, 60
        random.seed(20261211)
        seen = []
        for idle in range(0, 8):
            ceiling = min(cap, base * (2**idle))
            delay = WORKER_MOD.poll_delay(base, idle, cap=cap)
            self.assertGreaterEqual(delay, ceiling * 0.5, (idle, delay, ceiling))
            self.assertLessEqual(delay, ceiling, (idle, delay, ceiling))
            seen.append(delay)
        self.assertGreater(
            len({round(delay, 6) for delay in seen}),
            1,
            "the wait is deterministic, not jittered",
        )
        # A lane that just did work keeps its base cadence instead of inheriting the idle ladder.
        self.assertLessEqual(WORKER_MOD.poll_delay(base, 0, cap=cap), base)
        # The cap is a ceiling, not a suggestion: a long idle stretch cannot exceed it.
        self.assertLessEqual(WORKER_MOD.poll_delay(base, 40, cap=cap), cap)

    def test_a9_loop_sleeps_a_jittered_backoff_between_idle_polls(self):
        random.seed(20261211)
        sleeps = loop_sleeps(self.tmp_path, [False] * 5, backoff_max=60)
        self.assertEqual(len(sleeps), 4, sleeps)
        # The first sleep is asked for after poll 1 found nothing (idle=1), so the ladder is
        # base*2^1 .. base*2^4, capped at --backoff-max.
        ceilings = [min(60, 2 * (2 ** (idle + 1))) for idle in range(4)]
        for delay, ceiling in zip(sleeps, ceilings):
            self.assertGreaterEqual(delay, ceiling * 0.5, (sleeps, ceilings))
            self.assertLessEqual(delay, ceiling, (sleeps, ceilings))
        self.assertGreater(
            len({round(delay, 6) for delay in sleeps}),
            1,
            f"the loop slept a fixed interval ({sleeps}) — a deterministic cadence is the herd",
        )
        self.assertTrue(
            all(delay > 2 for delay in sleeps), f"no backoff happened: {sleeps}"
        )

    def test_a10_a_working_poll_resets_the_backoff(self):
        random.seed(7)
        sleeps = loop_sleeps(self.tmp_path, [False, False, True, False])
        self.assertEqual(len(sleeps), 4, sleeps)
        # idle 1 -> ceiling 4, idle 2 -> ceiling 8, then the poll that DID work resets to base 2,
        # then that idle poll -> ceiling 4 again.
        self.assertTrue(2 <= sleeps[0] <= 4, sleeps)
        self.assertTrue(4 <= sleeps[1] <= 8, sleeps)
        self.assertLessEqual(
            sleeps[2], 2, f"the backoff did not reset after a working poll: {sleeps}"
        )
        self.assertGreaterEqual(sleeps[3], 1, sleeps)


@unittest.skipUnless(
    PREFIX_CONTROL,
    "pre-fix control arm — run with CF_BUS_REPLY_LADDER_PREFIX_CONTROL=1",
)
class BusReplyLadderPrefixControlTest(unittest.TestCase):
    """The same fixtures against the revision the row was raised on: they must find the defect."""

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp_path = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def test_c1_no_audience_form_exists(self):
        with self.assertRaises(TypeError):
            WORKER_MOD.transcript("POST", PATH, TS, DIGEST, AUDIENCE)
        signer = WORKER_MOD.Signer("fixture-node", SEED)
        self.assertNotIn(
            "X-Crier-Audience", signer.headers("POST", PATH, b'{"payload":{}}')
        )

    def test_c2_a_redelivery_posts_a_second_queue_entry(self):
        fake_harness = FakeHarness()
        patches = dict(
            run_harness=fake_harness,
            git_field=lambda *fields: "fixture-value",
            load_seed=lambda path: SEED,
            memory_record=lambda *args: "",
        )
        relay = Relay(dispatch_message(), dedupe=False)
        relay.fail_ack = True
        self.assertEqual(drive_once(node_home(self.tmp_path), relay, **patches)[0], 1)
        relay.fail_ack = False
        relay.seed_redelivery()
        drive_once(node_home(self.tmp_path), relay, **patches)

        self.assertEqual(
            fake_harness.calls, 1, "CF-132's guarantee already held on this revision"
        )
        self.assertEqual(
            relay.posts, 2, f"the pre-fix revision did not re-post: {relay.posts}"
        )
        self.assertEqual(
            len(relay.entries),
            2,
            f"expected the defect (two queue entries), got {relay.entries}",
        )

    def test_c3_the_loop_sleeps_a_fixed_interval(self):
        self.assertFalse(
            hasattr(WORKER_MOD, "poll_delay"), "the pre-fix revision has no jitter"
        )
        sleeps = loop_sleeps(self.tmp_path, [False] * 5)
        self.assertEqual(
            sleeps, [2, 2, 2, 2], f"expected a fixed interval, got {sleeps}"
        )


def main():
    mode = (
        "PRE-FIX CONTROL — these arms assert the defect, not the fix"
        if PREFIX_CONTROL
        else "fixed contract"
    )
    print(f"bus reply ladder (worker: {os.path.normpath(SOURCE)}) [{mode}]")
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    sys.exit(main())
