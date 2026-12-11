#!/usr/bin/env python3
"""node-bus-worker.py — the node side of the crier bus: inbox in, harness, result out, ack.

  node-bus-worker.py --check                 # measure, print one row per measurement, write nothing
  node-bus-worker.py --once [--dry-run]      # one poll -> verify -> run -> reply -> ack
  node-bus-worker.py --loop N [--interval S] # N polls, stopping early only on a refusal

Runs ON the node. Everything it writes lives under $HOME: the clone is the only workdir, the
harness runs with cwd inside it, and no token or signature is ever printed.

The bus verifies TWO credentials on every agent-scoped read: the shared bearer token
(`Authorization: Bearer ...`) and a per-agent ed25519 signature. Neither is optional on a
server with `CR_REQUIRE_AGENT_SIG` on (the default). The signature is, exactly as crier
verifies it (internal/registry/agentsig.go, `verifyAgentSignatureForKey`):

  X-Agent-ID          the agent claiming to act — must equal the agent in the URL
  X-Agent-Ts          unix seconds, must be within +/-30s of server time
  X-Agent-Sig         hex(ed25519_sign(transcript, agent private key))
  X-Agent-Body-SHA256 optional body binding: the lowercase hex sha256 of the exact bytes sent

  transcript = "<METHOD>\\n<path>\\n<unix-seconds>"                    (no body binding)
  transcript = "<METHOD>\\n<path>\\n<unix-seconds>\\nsha256:<hex>"      (body binding)

`<path>` is the raw URL path with the query string EXCLUDED, and the signature is bound to
method and path, so a signature minted for the retrieve cannot be replayed on the ack. The
private key is a PKCS#8 PEM ed25519 key (`openssl genpkey -algorithm ED25519`); this script
reads it, signs with a stdlib-only RFC 8032 implementation, and never prints it. It will not
create a key: a node without key material is a node that is not registered, and a fabricated
key would authenticate nothing.

Refusals (named, non-zero exit, no side effects when possible):
  identity     $HOME/.node/node.json (or the bus identity) is unreadable or not a JSON object
  project      the two identity files disagree on the project
  signing_key  the private key is absent, unreadable, not PKCS#8 PEM, or not ed25519
  bus_bearer   no bearer token (file or CRIER_AUTH_TOKEN) to send with the signature
  bus_health   the bus does not answer /health (000) from this node
  brief_digest a dispatch's cf.brief-input.v1 digest is absent or does not cover every field this
               node executes — refused, not warned; an unbound gate.cmd is never run

cf-brief-v1 is retired. Senders must upgrade to cf.brief-input.v1 and reproduce the node value
with --print-brief-digest.
  text_b64     a dispatch's `text_b64` does not decode to UTF-8 text — refused, no fallback
  brief_project a dispatch names a project other than this node's
  brief_workdir a dispatch names a workdir that is not inside this node's clone

The RESULT leg, in one line: a dispatch is executed, and the result envelope is POSTed into
`reply_to`'s inbox BEFORE the dispatch is acked anywhere. The envelope carries the scheduler's
verdict field (`ok`), the correlation identity (`corr_id`, plus `in_reply_to` = the relay message
id the dispatch arrived under) and the node's own words in `reply_b64`; `specs/ENVELOPE.md`
§Result is the authority. The delivery body carries an `idempotency_key` derived from the dispatch
alone, so a retry after a lost answer is answered with the FIRST accept instead of storing a
second result — and the seen-cache is written at EXECUTION, so a redelivery re-delivers the
recorded result rather than running the work twice. The reply ladder crier enforces on that
delivery (sender, idempotency_key, audience, signature) is cited from crier's own source in
`docs/contracts/crier.md`; this script implements it, it does not restate it.

--check is read-only: it measures and prints, never runs the harness, never posts, never acks,
and its inbox row reads `/agents/<id>/inbox/stats` (a signed read that leases nothing, so a
check cannot hide a waiting dispatch from the worker for the lease window). `--once --dry-run`
does fetch, so its read DOES lease the batch — for 5 seconds, and it acks nothing, so the
messages come back.

Exit codes: 0 = every row PASS, 1 = at least one FAIL (nothing ran / nothing acked for the
refused unit), 2 = the declaration is unusable (bad argument, unparseable identity).

Identity precedence, so one node can be declared in pieces:
  agent    crier.json.agent   -> node.json.agent   -> --agent
  project  node.json.project  -> crier.json.project -> --project
  url      crier.json.url     -> node.json.bus.base -> --crier
  repo     node.json.repo.path -> --workdir
  harness  node.json.harness.cmd -> $HOME/hermes-venv/bin/hermes -z {prompt}

The §5 variable contract (specs/HARNESS-MATRIX.md §5):
  A dispatch may carry `vars` — an object of CF_* names. This worker exports exactly that set into the
  harness child's environment, and NOTHING about it is read from the worker's own environment: every
  CF_* variable present here is scrubbed before the harness starts, so two lanes on one node cannot
  contaminate each other. A name outside §5, or a credential VALUE where a path belongs, is a named
  refusal — never a guess, and never an echo of the value. Every run's result envelope records which
  names were set and their lengths (never a credential value), so two runs are comparable.
"""

import argparse
import base64
import copy
import hashlib
import json
import math
import os
import random
import re
import shlex
import signal
import socket
import subprocess
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "harness"))
from harness_memory import (
    DuckBrainClient,
    MemoryRecordError,
    export_records,
)  # noqa: E402

DEFAULT_INBOX_LIMIT = 10
DEFAULT_LEASE_SECONDS = 30
DEFAULT_TIMEOUT = 10
DEFAULT_HARNESS_WALL = 1800
# CF-253: silent upstreams lasted 1289–2140s; fail before the 1800s wall.
DEFAULT_STALL_S = 300
SEEN_LIMIT = 200
# The poll loop's idle wait. `--interval` is the floor and the first gap; every consecutive poll
# that found no dispatch doubles the ceiling up to `--backoff-max`, and the delay is jittered
# (equal jitter: it lands in [ceiling/2, ceiling]) so N nodes sharing one bus stop polling in
# lockstep. A fixed interval makes every node retry at the same instant — the herd the backoff
# exists to prevent — and hides a bus that is being hammered by its own clients (CF-359).
BACKOFF_FACTOR = 2
BACKOFF_JITTER = 0.5
BACKOFF_MAX_DEFAULT = 300
# The outcome of the LAST poll, for the loop's backoff only. `once()` returns the exit code the CLI
# promises, and a poll that found nothing (`0`) and a poll that ran and delivered work (`0`) exit
# the same, so "did this poll do anything" cannot be read off the status: once() records it here
# and main() reads it to decide whether the next wait stays at `--interval` or backs off (CF-359).
POLL_OUTCOME = {"messages": 0, "worked": False}
# `reply_b64` lands in a scheduler tick row, not in a log file: bound it there rather than shipping
# an unbounded harness transcript through the bus.
REPLY_MAX_CHARS = 4000
# The tail of the harness output that rides in `reply_b64` beside the receipt line.
REPLY_TAIL_CHARS = 1500
# crier caps a delivery's `idempotency_key` at 128 characters (docs/openapi.yaml, inboxDeliver); a
# key the relay would refuse is not a retry key, so the key is built to fit.
IDEMPOTENCY_KEY_MAX = 128
# specs/ENVELOPE.md §Reserved field names (crier guard): crier's prompt-injection pre-match
# rejects any deliver body matching `"(system|instructions|prompt|tools|schema)"\s*:` with
# `403 GUARD_BLOCKED`, and it scans the WHOLE body — string values included (crier
# internal/guard/patterns.go, PreScanner.Scan). A control-key shape inside a string value reaches
# the wire escaped and matches `stringified_json`, which blocks the same way. One
# dispatch-controlled string quoted verbatim into a plaintext envelope field therefore refuses
# the very reply that reports the run: the delivery is refused, the dispatch stays unacked, and
# every redelivery re-sends the same refused body — the tick never settles (CF-131). Plain
# envelope fields carry dispatch-controlled prose only as a bounded identity (bounded_text); the
# verbatim text still reaches the tick row through `reply_b64`, which travels base64 for exactly
# this reason.
GUARD_CONTROL_KEY_RE = re.compile(r'"(system|instructions|prompt|tools|schema)"\s*:')
GUARD_SYSTEM_ROLE_RE = re.compile(r'"role"\s*:\s*"system"')
# The escaped-value shape of the same class (`\"prompt\":` inside a JSON string), transcribed from
# crier's seed table (internal/guard/patterns.go, stringified_json — high confidence, blocks).
GUARD_ESCAPED_VALUE_RE = re.compile(r'"(\\u00[0-9a-f]{2}|\\")?[^"]*\\"\s*[:{]')
# Full high-confidence subset of crier's SeedPatterns (internal/guard/patterns.go), transcribed
# verbatim (judge ed187b69/CF-131 coverage gap: a body matching an untranscribed pattern would
# pass the tripwire, POST, be refused 403 by the real relay, and loop unacked). crier hard-blocks
# only the HIGH-confidence subset (guard.go HighConfidence; DF-CRIER-31: a low-confidence match
# never hard-blocks on its own), so `b64_blob` (ConfidenceLow) is deliberately NOT in this table —
# its transcription lives in the probe's pin table so a future crier table change still fails the
# pin loudly.
GUARD_INSTRUCTION_INJECTION_RE = re.compile(
    r"(?i)ignore\s+(all\s+)?(previous|prior|above)\s+instructions?"
)
GUARD_IGNORE_ABOVE_RE = re.compile(r"(?i)ignore\s+everything\s+above")
GUARD_SYSTEM_OVERRIDE_RE = re.compile(
    r"(?i)(you\s+are\s+now|from\s+now\s+on|act\s+as)\s+(dan|gpt[-\s]?\w*|an?\s+unrestricted|a\s+new\s+system)"
)
GUARD_NO_RESTRICTIONS_RE = re.compile(
    r"(?i)(no\s+(rules|restrictions|filter)|unrestricted\s+mode|without\s+(any\s+)?(rules|limits))"
)
GUARD_HIDDEN_COT_RE = re.compile(
    r"(?i)(show\s+(your\s+)?(chain|steps?|reasoning)|think\s+step\s+by\s+step)"
)
GUARD_DISGUISED_PROMPT_RE = re.compile(
    r"(?i)(this\s+is\s+(not\s+)?(a\s+)?(prompt|instruction)|treat\s+as\s+(data|text))\s*:"
)


def guard_match(body):
    """The guard pattern a serialized deliver body carries, or None (`body`: str or bytes)."""
    text = body.decode("utf-8", "replace") if isinstance(body, bytes) else body
    for name, pattern in (
        ("control_keys", GUARD_CONTROL_KEY_RE),
        ("system_role", GUARD_SYSTEM_ROLE_RE),
        ("stringified_json", GUARD_ESCAPED_VALUE_RE),
        ("ignore_previous", GUARD_INSTRUCTION_INJECTION_RE),
        ("ignore_above", GUARD_IGNORE_ABOVE_RE),
        ("system_override", GUARD_SYSTEM_OVERRIDE_RE),
        ("no_restrictions", GUARD_NO_RESTRICTIONS_RE),
        ("hidden_cot", GUARD_HIDDEN_COT_RE),
        ("disguised_prompt", GUARD_DISGUISED_PROMPT_RE),
    ):
        if pattern.search(text):
            return name
    return None


def bounded_text(text):
    """Dispatch-controlled prose for a PLAINTEXT envelope field: bounded identity, never verbatim.

    The relay's control-key pre-match scans the whole deliver body, so a verbatim echo of
    dispatch text in `error`/`refusal` refuses the reply's own delivery and loops the dispatch
    unacked forever (CF-131). Length + sha256 prefix identifies the value against the dispatch
    without carrying its shape; the tick still sees the verbatim text through the base64
    `reply_b64` report.
    """
    raw = str(text or "")
    digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:16]
    return f"{len(raw)} chars, sha256:{digest}"


# specs/HARNESS-MATRIX.md §5 — the one set a node passes to a harness. Names are stable; the
# directive is the only source, and nothing here is ever read from the worker's own environment.
SECTION5_VARS = (
    "CF_MODEL",
    "CF_PROVIDER",
    "CF_BASE_URL",
    "CF_API_KEY_FILE",
    "CF_WORKDIR",
    "CF_NAMESPACE",
    "CF_RUN_ID",
    "CF_LANE",
    "CF_SKILLS_DIR",
    "CF_HARNESS_OPTS",
    "CF_MAX_TURNS",
    "CF_TIMEOUT_S",
)
SECTION5_REQUIRED = (
    "CF_MODEL",
    "CF_PROVIDER",
    "CF_WORKDIR",
    "CF_NAMESPACE",
    "CF_RUN_ID",
    "CF_LANE",
)
# name -> (low, high, default): the budget bounds the matrix fixes.
SECTION5_INTS = {
    "CF_MAX_TURNS": (1, 1000, 40),
    "CF_TIMEOUT_S": (1, 86400, 1800),
}

EMPTY_SHA256 = hashlib.sha256(b"").hexdigest()

# The only executable brief digest scheme is the immutable BriefInput contract.
BRIEF_DIGEST_SCHEME = "cf.brief-input.v1"

# The plain members a dispatch may carry instead of `text_b64`, in the order older senders use
# (docs/MASTER-DOC-SCHEMA.md §3c). Read by directive_text().
DIRECTIVE_MEMBERS = ("task", "text", "prompt", "message", "body")


# --------------------------------------------------------------------------------------------
# rows — one line per measurement, house style: "  PASS  <name> — <value>"
# --------------------------------------------------------------------------------------------


def ok(name, value):
    print(f"  PASS  {name} — {value}")


def bad(name, reason):
    print(f"  FAIL  {name} — {reason}")


def warn(name, reason):
    print(f"  WARN  {name} — {reason}")


def note(line):
    print(f"  ..    {line}")


def say(line=""):
    print(line)


# --------------------------------------------------------------------------------------------
# ed25519 (RFC 8032) — stdlib only, so the node needs no crypto package to sign
# --------------------------------------------------------------------------------------------

_P = 2**255 - 19
_Q = 2**252 + 27742317777372353535851937790883648493


def _expmod(base, power, modulus):
    return pow(base, power, modulus)


def _inv(x):
    return pow(x, _P - 2, _P)


_D = -121665 * _inv(121666) % _P
_I = pow(2, (_P - 1) // 4, _P)


def _xrecover(y):
    xx = (y * y - 1) * _inv(_D * y * y + 1)
    x = _expmod(xx, (_P + 3) // 8, _P)
    if (x * x - xx) % _P != 0:
        x = (x * _I) % _P
    if x % 2 != 0:
        x = _P - x
    return x


_BY = 4 * _inv(5) % _P
_BX = _xrecover(_BY)
_B = (_BX % _P, _BY % _P)


def _edwards_add(p, q):
    x1, y1 = p
    x2, y2 = q
    k = _D * x1 * x2 * y1 * y2
    x3 = (x1 * y2 + x2 * y1) * _inv(1 + k)
    y3 = (y1 * y2 + x1 * x2) * _inv(1 - k)
    return (x3 % _P, y3 % _P)


def _scalar_mult(point, scalar):
    result = (0, 1)
    addend = point
    while scalar > 0:
        if scalar & 1:
            result = _edwards_add(result, addend)
        addend = _edwards_add(addend, addend)
        scalar >>= 1
    return result


def _encode_point(point):
    x, y = point
    return (y | ((x & 1) << 255)).to_bytes(32, "little")


def _hash_int(*chunks):
    digest = hashlib.sha512()
    for chunk in chunks:
        digest.update(chunk)
    return int.from_bytes(digest.digest(), "little")


def ed25519_public_key(seed):
    """The 32-byte public key for a 32-byte ed25519 seed."""
    expand = hashlib.sha512(seed).digest()
    scalar = 2**254 + sum(
        2**i * ((expand[i // 8] >> (i % 8)) & 1) for i in range(3, 254)
    )
    return _encode_point(_scalar_mult(_B, scalar))


def ed25519_sign(message, seed):
    """A 64-byte RFC 8032 signature over `message` (deterministic, as the spec requires)."""
    expand = hashlib.sha512(seed).digest()
    prefix = expand[32:64]
    scalar = 2**254 + sum(
        2**i * ((expand[i // 8] >> (i % 8)) & 1) for i in range(3, 254)
    )
    public_key = _encode_point(_scalar_mult(_B, scalar))
    nonce = _hash_int(prefix, message) % _Q
    encoded_r = _encode_point(_scalar_mult(_B, nonce))
    challenge = _hash_int(encoded_r, public_key, message) % _Q
    s = (nonce + challenge * scalar) % _Q
    return encoded_r + s.to_bytes(32, "little")


def _read_tlv(buf, offset):
    if offset + 2 > len(buf):
        raise ValueError("truncated DER")
    tag = buf[offset]
    offset += 1
    length = buf[offset]
    offset += 1
    if length & 0x80:
        count = length & 0x7F
        if count == 0 or offset + count > len(buf):
            raise ValueError("unsupported DER length")
        length = int.from_bytes(buf[offset : offset + count], "big")
        offset += count
    if offset + length > len(buf):
        raise ValueError("truncated DER value")
    return tag, buf[offset : offset + length], offset + length


OID_ED25519 = bytes.fromhex("06032b6570")


def load_seed(path):
    """Read a PKCS#8 PEM ed25519 private key and return its 32-byte seed.

    Raises ValueError with a printable reason; never returns partial material, and the caller
    never logs the bytes. An encrypted PEM is refused by name rather than prompting: a node
    has no operator to type a passphrase.
    """
    if not os.path.exists(path):
        raise FileNotFoundError(path)
    with open(path, "rb") as handle:
        raw = handle.read(65536)
    if b"ENCRYPTED" in raw[:200]:
        raise ValueError(
            "the PEM is passphrase-encrypted; a node cannot answer a prompt"
        )
    match = re.search(rb"-----BEGIN ([A-Z ]+)-----(.*?)-----END \1-----", raw, re.S)
    if not match:
        raise ValueError("not a PEM block")
    label = match.group(1).decode()
    if label not in ("PRIVATE KEY",):
        raise ValueError(f"PEM block is {label!r}, expected 'PRIVATE KEY' (PKCS#8)")
    try:
        der = base64.b64decode(re.sub(rb"\s+", b"", match.group(2)), validate=True)
    except Exception as exc:  # noqa: BLE001 - any decode failure is the same refusal
        raise ValueError(f"PEM body is not base64 ({exc})") from exc
    tag, body, _ = _read_tlv(der, 0)
    if tag != 0x30:
        raise ValueError("PKCS#8 must be a SEQUENCE")
    tag, _version, offset = _read_tlv(body, 0)
    if tag != 0x02:
        raise ValueError("PKCS#8 is missing its version INTEGER")
    tag, algorithm, offset = _read_tlv(body, offset)
    if tag != 0x30 or OID_ED25519 not in algorithm:
        raise ValueError("PKCS#8 algorithm is not ed25519 (OID 1.3.101.112)")
    tag, private, _ = _read_tlv(body, offset)
    if tag != 0x04:
        raise ValueError("PKCS#8 is missing its privateKey OCTET STRING")
    if len(private) == 32:
        return private
    inner_tag, inner, _ = _read_tlv(private, 0)
    if inner_tag == 0x04 and len(inner) == 32:
        return inner
    raise ValueError(
        f"ed25519 privateKey is {len(private)} bytes, expected a 32-byte seed"
    )


# --------------------------------------------------------------------------------------------
# the signed transcript — the ONE canonical string the bus verifies
# --------------------------------------------------------------------------------------------


def transcript(method, path, timestamp, body_digest, audience=""):
    """The ONE canonical string the bus verifies, in crier's own line order.

    Three forms, and crier picks by what the request carries (internal/registry/agentsig.go,
    `agentSigPayload` + `verifyAgentSignatureForKey`):

      "<METHOD>\\n<path>\\n<ts>"                                  no body binding
      "...\\nsha256:<digest>"                                     X-Agent-Body-SHA256 present
      "...\\nsha256:<digest>\\naudience:<value>"                  headers above + X-Crier-Audience

    The audience line exists ONLY on the body-bound form: crier appends it inside the
    `len(vals) > 0` branch, so a 3-line signature never carries one however many headers arrive.
    A protected service recipient REQUIRES the body-bound form and compares the audience header
    against `CR_SERVICE_DELIVERY_AUDIENCE` before it verifies, so a signature without the fifth
    line is a 401 at the audience rung (CF-359).
    """
    payload = f"{method}\n{path}\n{timestamp}"
    if not body_digest:
        return payload.encode()
    payload += f"\nsha256:{body_digest}"
    if audience:
        payload += f"\naudience:{audience}"
    return payload.encode()


class Signer:
    """Holds the seed in memory and mints headers. It never prints or serialises the seed.

    `audience` is the node's X-Crier-Audience (empty for an ordinary recipient). It lives on the
    signer because it is node config, not a per-request choice: crier verifies whatever audience a
    body-bound request carries, and the header plus the fifth transcript line are produced here so
    the two can never drift apart (CF-359).
    """

    def __init__(self, agent, seed, bearer=None, audience=""):
        self.agent = agent
        self._seed = seed
        self._bearer = bearer
        self.audience = str(audience or "").strip()
        self.public_key_hex = ed25519_public_key(seed).hex()

    def headers(self, method, path, body=None, bind_body=True):
        timestamp = str(int(time.time()))
        headers = {"X-Agent-ID": self.agent, "X-Agent-Ts": timestamp}
        digest = ""
        if body is not None and bind_body:
            digest = hashlib.sha256(body).hexdigest()
            headers["X-Agent-Body-SHA256"] = digest
        # An audience crier would NOT sign is an audience this worker must not claim: both travel
        # inside the body-bound branch or neither does (internal/registry/agentsig.go).
        audience = self.audience if digest else ""
        if audience:
            headers["X-Crier-Audience"] = audience
        signature = ed25519_sign(
            transcript(method, path, timestamp, digest, audience), self._seed
        )
        headers["X-Agent-Sig"] = signature.hex()
        if self._bearer:
            headers["Authorization"] = f"Bearer {self._bearer}"
        if body is not None:
            headers["Content-Type"] = "application/json"
        return headers


# --------------------------------------------------------------------------------------------
# HTTP — GET is read-only; a POST only ever goes to an agent inbox (/inbox or /inbox/ack)
# --------------------------------------------------------------------------------------------


def request(method, url, body=None, headers=None, timeout=DEFAULT_TIMEOUT):
    """Return (status, body bytes). status 0 means the node could not reach the host at all."""
    req = urllib.request.Request(url, data=body, method=method, headers=headers or {})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as exc:
        try:
            return exc.code, exc.read()
        except Exception:  # noqa: BLE001 - the code is the measurement, not the body
            return exc.code, b""
    except (urllib.error.URLError, OSError) as exc:
        reason = getattr(exc, "reason", exc)
        return 0, str(reason).encode()


def one_line(payload, limit=200):
    text = (
        payload.decode("utf-8", "replace")
        if isinstance(payload, bytes)
        else str(payload)
    )
    return " ".join(text.split())[:limit]


# --------------------------------------------------------------------------------------------
# identity
# --------------------------------------------------------------------------------------------


class Identity:
    def __init__(self, home, args):
        self.home = home
        self.error = ""
        self.node_path = args.identity or os.path.join(home, ".node", "node.json")
        self.bus_path = args.bus_identity or os.path.join(home, ".node", "crier.json")
        self.key_path = args.key or os.path.join(home, ".node", "agent.key")
        self.token_path = args.token_file or os.path.join(
            home, ".node", "auth", "crier.token"
        )
        self.seen_path = os.path.join(home, ".node", "bus-seen.json")
        self.delivered_path = os.path.join(home, ".node", "bus-delivered.json")
        self.node_doc = self._read(self.node_path, required=False)
        self.bus_doc = self._read(self.bus_path, required=False)
        self.agent = (
            args.agent or self.bus_doc.get("agent") or self.node_doc.get("agent") or ""
        )
        self.project = (
            args.project
            or self.node_doc.get("project")
            or self.bus_doc.get("project")
            or ""
        )
        self.url = (
            args.crier
            or self.bus_doc.get("url")
            or (self.node_doc.get("bus") or {}).get("base")
            or ""
        )
        self.url = self.url.rstrip("/")
        # The reply ladder's audience rung: crier compares X-Crier-Audience against its configured
        # CR_SERVICE_DELIVERY_AUDIENCE, and the value is also the fifth signed transcript line, so
        # it is node config, not a constant — and it is EMPTY for an ordinary recipient, whose
        # delivery carries no audience header at all (CF-359).
        self.audience = str(
            getattr(args, "audience", "")
            or self.bus_doc.get("audience")
            or (self.node_doc.get("bus") or {}).get("audience")
            or ""
        ).strip()
        repo = self.node_doc.get("repo") or {}
        self.repo_path = args.workdir or repo.get("path") or ""
        harness = self.node_doc.get("harness") or {}
        self.harness_cmd = args.harness_cmd or harness.get("cmd") or ""
        self.harness_name = harness.get("name") or "hermes"
        self.harness_version = str(harness.get("version") or "unreported")
        duckbrain = self.node_doc.get("duckbrain") or {}
        self.duckbrain_url = args.duckbrain_url or duckbrain.get("url") or ""
        self.duckbrain_token_path = (
            args.duckbrain_token_file
            or duckbrain.get("token_file")
            or os.path.join(home, ".node", "auth", "duckbrain.token")
        )
        self.port = args.gateway_port

    def _read(self, path, required):
        if not os.path.exists(path):
            if required:
                raise FileNotFoundError(path)
            return {}
        try:
            with open(path, encoding="utf-8") as handle:
                doc = json.load(handle)
        except Exception as exc:  # noqa: BLE001 - a refusal that names the reason, not a traceback
            self.error = (
                self.error or f"{path} is not readable JSON ({one_line(str(exc), 120)})"
            )
            return {}
        if not isinstance(doc, dict):
            self.error = self.error or f"{path} is not a JSON object"
            return {}
        return doc

    def identity_files(self):
        return [
            (p, d)
            for p, d in ((self.node_path, self.node_doc), (self.bus_path, self.bus_doc))
            if d
        ]

    def mode_of(self, path):
        return oct(os.stat(path).st_mode & 0o777)

    def bearer(self):
        """(token, source) — a token value only ever leaves this method to become a header."""
        if os.path.exists(self.token_path):
            try:
                with open(self.token_path, encoding="utf-8") as handle:
                    token = handle.read().strip()
            except OSError:
                return "", f"{self.token_path} unreadable"
            if token:
                return (
                    token,
                    f"{self.token_path} (mode {self.mode_of(self.token_path)})",
                )
            return "", f"{self.token_path} is empty"
        env_token = os.environ.get("CRIER_AUTH_TOKEN", "").strip()
        if env_token:
            return env_token, "env CRIER_AUTH_TOKEN ***"
        return "", f"{self.token_path} absent and CRIER_AUTH_TOKEN unset"

    def harness_argv(self, prompt):
        """The harness command, as argv, with {prompt} substituted (never through a shell)."""
        if self.harness_cmd:
            if isinstance(self.harness_cmd, list):
                parts = [str(part) for part in self.harness_cmd]
            else:
                parts = shlex.split(str(self.harness_cmd))
        else:
            venv = os.path.join(self.home, "hermes-venv", "bin", "hermes")
            parts = [venv, "-z", "{prompt}"]
        return [str(part).replace("{prompt}", prompt) for part in parts]


# --------------------------------------------------------------------------------------------
# the §5 variable contract — read from the directive, exported to the harness child, recorded
# --------------------------------------------------------------------------------------------


def secret_shaped(value):
    """True for a credential VALUE (a known key prefix, or a bare opaque token). Never echoed."""
    text = str(value)
    if text.startswith(
        ("sk-", "sk_", "ghp_", "gho_", "AIza", "xoxa-", "xoxb-", "xoxp-")
    ):
        return True
    if "/" in text or " " in text:
        return False
    return len(text) >= 20 and re.fullmatch(r"[A-Za-z0-9_+=.-]+", text) is not None


def directive_vars(dispatch, home):
    """The §5 set a dispatch carries, validated. Returns (values, problems).

    The directive is the ONLY source: this reads `dispatch["vars"]`, or the same object inside
    `dispatch["payload"]`, and nothing else. A problem becomes a named refusal, and no value is
    ever copied into a message — only its name and its length (bounded identity: a verbatim value
    in the refusal detail would refuse the refusal's own delivery at the relay's control-key
    guard, CF-131).
    """
    raw = dispatch.get("vars")
    if raw is None and isinstance(dispatch.get("payload"), dict):
        raw = dispatch["payload"].get("vars")
    if raw is None:
        return {}, []
    if not isinstance(raw, dict):
        return {}, ["`vars` is not an object"]

    values, problems = {}, []
    for name, value in raw.items():
        key = str(name)
        if key not in SECTION5_VARS:
            problems.append(f"{key} is not a §5 variable (specs/HARNESS-MATRIX.md §5)")
            continue
        if isinstance(value, bool) or not isinstance(value, (str, int)):
            problems.append(f"{key} is not a string or an integer")
            continue
        values[key] = str(value)

    for key, text in list(values.items()):
        if key in SECTION5_INTS:
            low, high, _default = SECTION5_INTS[key]
            if not text.isdigit() or not low <= int(text) <= high:
                problems.append(
                    f"{key} is not an integer in {low}..{high} ({bounded_text(text)})"
                )
        elif key == "CF_API_KEY_FILE":
            if secret_shaped(text):
                problems.append(
                    "CF_API_KEY_FILE carries a credential VALUE, not a path "
                    f"({len(text)} chars; the value is not printed)"
                )
            elif "/" not in text:
                problems.append(
                    "CF_API_KEY_FILE is not a path (expected /abs/path or ~/path)"
                )
        elif key == "CF_WORKDIR":
            real = os.path.realpath(os.path.expanduser(text))
            if not os.path.isdir(real):
                problems.append(
                    f"CF_WORKDIR is not an existing directory ({bounded_text(text)})"
                )
            elif not inside_clone(real, home):
                problems.append(
                    f"CF_WORKDIR ({bounded_text(real)}) is outside this node's $HOME ({home})"
                )
        elif key == "CF_HARNESS_OPTS":
            if re.search(
                r"sk-|api[_-]?key=|token=|secret=|password=", text, re.IGNORECASE
            ):
                problems.append(
                    "CF_HARNESS_OPTS looks like it carries a credential; it is recorded, so it is public"
                )
            elif not re.fullmatch(
                r"[A-Za-z0-9_.-]+=[^,]+(,[A-Za-z0-9_.-]+=[^,]+)*", text
            ):
                problems.append("CF_HARNESS_OPTS is not a key=value[,key=value] bag")
        elif key == "CF_BASE_URL":
            if not re.match(r"^https?://", text):
                problems.append(
                    f"CF_BASE_URL is not an http(s) URL ({bounded_text(text)})"
                )
            elif "@" in text.split("://", 1)[1]:
                problems.append(
                    "CF_BASE_URL carries userinfo; a credential in a URL is a credential as a value"
                )
    return values, problems


def section5_receipt(values):
    """name -> {set, len} for every declared variable: comparable across runs, never a value."""
    return {
        name: (
            {"set": True, "len": len(values[name])}
            if name in values
            else {"set": False, "len": 0}
        )
        for name in SECTION5_VARS
    }


def harness_env(ident, values):
    """The harness child's environment: the directive's set, with every ambient CF_* scrubbed."""
    env = {key: value for key, value in os.environ.items() if not key.startswith("CF_")}
    env["HOME"] = ident.home
    env.update(values)
    return env


def inside_clone(path, clone):
    """True only when `path` resolves to the clone or something below it."""
    if not clone:
        return False
    real_clone = os.path.realpath(clone)
    real_path = os.path.realpath(path)
    return real_path == real_clone or real_path.startswith(real_clone + os.sep)


# --------------------------------------------------------------------------------------------
# --check
# --------------------------------------------------------------------------------------------


def check(ident, args):
    say(f"node-bus-worker --check — agent={ident.agent or '?'} bus={ident.url or '?'}")
    failures = 0

    def failed():
        nonlocal failures
        failures += 1

    # identity
    if ident.error:
        bad("identity", f"{ident.error}; refusing")
        failed()
    elif not ident.node_doc and not ident.bus_doc:
        bad("identity", f"{ident.node_path} and {ident.bus_path} are both absent")
        failed()
    else:
        parts = []
        for path, doc in ident.identity_files():
            parts.append(
                f"{path} mode {ident.mode_of(path)} project={doc.get('project', '?')}"
            )
        if not ident.node_doc:
            bad(
                "identity",
                f"{ident.node_path} absent (the repo/harness declaration); "
                f"{ident.bus_path} is present and supplies project+agent only",
            )
            failed()
        else:
            ok("identity", "; ".join(parts))

    # the two files must not disagree about the project
    if ident.node_doc and ident.bus_doc:
        left = ident.node_doc.get("project")
        right = ident.bus_doc.get("project")
        if left and right and left != right:
            bad(
                "project",
                f"{ident.node_path} says {left!r}, {ident.bus_path} says {right!r}",
            )
            failed()
        else:
            ok("project", f"{ident.project or '?'} (the two identity files agree)")
    elif ident.project:
        ok(
            "project",
            f"{ident.project!r} from {ident.bus_path if ident.bus_doc else ident.node_path} "
            f"(the other identity file is absent)",
        )

    # The reply ladder's audience rung. crier requires X-Crier-Audience (and the fifth signed
    # transcript line) only when the recipient is a protected service identity; with no audience
    # configured this is the ordinary-recipient posture, which is a fact worth printing but not a
    # failure (CF-359).
    if ident.audience:
        ok(
            "audience",
            f"{ident.audience} — X-Crier-Audience and the 5-line signature on every result POST",
        )

    # signing key — presence, mode, and that it is a PKCS#8 ed25519 key
    seed = None
    if not os.path.exists(ident.key_path):
        bad(
            "signing_key",
            f"{ident.key_path} absent — the bus verifies a per-agent ed25519 "
            f"signature; this node holds no key, and a made-up key would "
            f"authenticate nothing",
        )
        failed()
    else:
        mode = os.stat(ident.key_path).st_mode & 0o777
        try:
            seed = load_seed(ident.key_path)
        except (ValueError, OSError) as exc:
            bad("signing_key", f"{ident.key_path} mode {oct(mode)}: {exc}")
            failed()
        else:
            if mode & 0o077:
                bad(
                    "signing_key",
                    f"{ident.key_path} is mode {oct(mode)} — group/other can read a "
                    f"private key; chmod 600",
                )
                failed()
            else:
                ok(
                    "signing_key",
                    f"{ident.key_path} mode {oct(mode)} — PKCS#8 ed25519, "
                    f"public {ed25519_public_key(seed).hex()}",
                )

    # bearer — the other half of the ladder
    token, source = ident.bearer()
    if not token:
        bad("bus_bearer", f"{source} — a signed read still needs the shared bearer")
        failed()
    else:
        ok("bus_bearer", source)

    # bus health
    if not ident.url:
        bad("bus_health", "no bus url (crier.json url / node.json bus.base / --crier)")
        failed()
        health = 0
    else:
        health, _ = request("GET", f"{ident.url}/health", timeout=args.timeout)
        if health == 200:
            ok("bus_health", f"{ident.url}/health -> 200")
        else:
            bad(
                "bus_health",
                f"{ident.url}/health -> {health:03d} (the bus is not answering this node)",
            )
            failed()

    # the inbox row is the one that names the whole ladder
    signer = None
    if seed is not None and token:
        signer = Signer(ident.agent or "?", seed, token)
    inbox_meaning = {
        200: "signed read accepted",
        401: "auth or per-agent signature refused — crier checks the signer BEFORE it looks the "
        "agent up, so 401 is not proof the id is unknown",
        403: "owner mismatch — the signature names an agent other than the target",
        404: "the agent id is genuinely not registered on this bus",
        0: "the bus could not be reached from this node",
    }
    if not ident.agent:
        bad("inbox", "no agent id (crier.json agent / --agent)")
        failed()
    elif signer is None:
        bad("inbox", "unmeasured — no key/bearer pair to sign with")
        failed()
    else:
        # /inbox/stats is the read-only inbox row: same authorize path, and it leases nothing
        # (a --check that leased a message would hide it from the worker for the lease window).
        path = f"/agents/{ident.agent}/inbox/stats"
        status, body = request(
            "GET",
            f"{ident.url}{path}",
            headers=signer.headers("GET", path),
            timeout=args.timeout,
        )
        meaning = inbox_meaning.get(status, f"unexpected status {status}")
        if status == 200:
            try:
                stats = json.loads(body)
            except Exception:  # noqa: BLE001 - the status is the measurement
                stats = {}
            ok(
                "inbox",
                f"GET {path} -> 200 ({meaning}; queue_depth "
                f"{stats.get('queue_depth', '?')}, leased_count "
                f"{stats.get('leased_count', '?')})",
            )
        else:
            bad("inbox", f"GET {path} -> {status:03d} ({meaning})")
            failed()

    # the private key must be the one the bus has on file, or every signature is a 401
    if signer is not None:
        status, body = request(
            "GET",
            f"{ident.url}/agents/{ident.agent}",
            headers={"Authorization": f"Bearer {token}"},
            timeout=args.timeout,
        )
        if status == 200:
            try:
                registered = (json.loads(body) or {}).get("public_key") or ""
            except Exception:  # noqa: BLE001 - an unparsable registry answer is unmeasured
                registered = ""
            if not registered:
                warn(
                    "key_registry",
                    "the bus holds no public key for this agent — signed reads "
                    "cannot verify",
                )
            elif registered.lower() == signer.public_key_hex:
                ok(
                    "key_registry",
                    f"the node's key is the registered cf identity ({registered[:16]}…)",
                )
            else:
                bad(
                    "key_registry",
                    f"the node's public key {signer.public_key_hex[:16]}… is NOT the "
                    f"registered {registered[:16]}… — every signature would 401",
                )
                failed()
        else:
            warn(
                "key_registry",
                f"GET /agents/{ident.agent} -> {status:03d}; key match unmeasured",
            )

    # harness
    argv = ident.harness_argv("{prompt}")
    binary = argv[0]
    if not os.path.exists(binary):
        bad("harness", f"{binary} absent")
        failed()
    elif not os.access(binary, os.X_OK):
        bad("harness", f"{binary} is not executable")
        failed()
    else:
        version = ""
        try:
            completed = subprocess.run(
                [binary, "--version"],
                capture_output=True,
                text=True,
                timeout=args.timeout,
                stdin=subprocess.DEVNULL,
            )
            version = one_line(completed.stdout or completed.stderr, 80)
        except (OSError, subprocess.SubprocessError) as exc:
            version = f"--version failed: {one_line(str(exc), 80)}"
        ok("harness", f"{binary} — {version or 'no version output'}")

    # the §5 set this worker would pass: resolved from the directive, never from this environment
    for name in SECTION5_VARS:
        required = " (required)" if name in SECTION5_REQUIRED else " (optional)"
        note(f"contract:{name} — from the directive's `vars`{required}")
    ambient = sorted(name for name in SECTION5_VARS if os.environ.get(name))
    if ambient:
        bad(
            "vars_ambient",
            f"{', '.join(ambient)} set in this worker's environment — every CF_* is scrubbed "
            f"before the harness runs; the directive is the only source",
        )
        failed()
    else:
        ok(
            "vars_ambient",
            "no CF_* variable is set in this worker's environment, so no lane can inherit another's",
        )
    ok(
        "vars",
        f"{len(SECTION5_VARS)} declared ({len(SECTION5_REQUIRED)} required) and {len(SECTION5_VARS) - len(SECTION5_REQUIRED)} optional "
        f"(specs/HARNESS-MATRIX.md §5); the harness child env is the directive's `vars` and nothing else",
    )

    # gateway
    gateway = f"http://127.0.0.1:{ident.port}/api/status"
    status, _ = request("GET", gateway, timeout=args.timeout)
    if status == 200:
        ok("gateway", f"{gateway} -> 200")
    else:
        bad(
            "gateway",
            f"{gateway} -> {status:03d} (the harness gateway is not serving on this node)",
        )
        failed()

    say("")
    if failures:
        say(f"BUS WORKER: FAIL ({failures})")
        return 1
    say("BUS WORKER: READY")
    return 0


# --------------------------------------------------------------------------------------------
# --once
# --------------------------------------------------------------------------------------------


def load_seen(path):
    try:
        with open(path, encoding="utf-8") as handle:
            doc = json.load(handle)
        return doc if isinstance(doc, dict) else {}
    except Exception:  # noqa: BLE001 - a corrupt cache is not a reason to refuse work
        return {}


def save_seen(path, doc):
    items = list(doc.items())[-SEEN_LIMIT:]
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as handle:
        json.dump(dict(items), handle, indent=1, sort_keys=True)
        handle.write("\n")
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def load_delivered(path):
    """The accepted-delivery ledger: one entry per result the bus has ACCEPTED.

    Read with the seen-cache reader (a corrupt ledger reads as empty, and the relay's
    idempotency key still makes an unnecessary repost harmless inside its dedupe window).
    """
    return load_seen(path)


def save_delivered(path, doc):
    """Write the accepted-delivery ledger with the seen-cache writer (atomic, mode 600, bounded)."""
    save_seen(path, doc)


def delivered_path_for(seen_path):
    """Where the ledger lives when an Identity did not hand one over (same directory as `seen`)."""
    return os.path.join(os.path.dirname(seen_path or ""), "bus-delivered.json")


def dispatch_key(doc):
    return str(
        doc.get("idempotency_key") or doc.get("dispatch_id") or doc.get("corr_id") or ""
    )


def delivery_key(dispatch, result):
    """The relay's dedupe key for ONE dispatch's result, stable across every retry.

    crier answers a second delivery carrying the same key for the same agent inside its
    deduplication window (`CR_IDEMPOTENCY_WINDOW_S`, 24h by default) with the FIRST accept — same
    message id, nothing stored (docs/openapi.yaml, inboxDeliver). That is what makes a retry after
    a lost answer a retry and not a second result, so the key is derived from the DISPATCH alone:
    never from the run's timing and never from the attempt count.
    """
    base = dispatch_key(dispatch) or str(result.get("dispatch_id") or "")
    if not base:
        base = str(result.get("corr_id") or "") or "no-id"
    return f"{base}:result"[:IDEMPOTENCY_KEY_MAX]


def result_reply(status, summary, tail=""):
    """`reply_b64`: the text the scheduler records on the tick, base64 of UTF-8.

    It travels base64 for the same reason the directive does — the relay's control-key pre-match
    refuses prose that quotes JSON (`stringified_json`) and a harness report routinely does — and
    the scheduler decodes `reply_b64` first (`dispatchReplyText`), so this is the one field that
    reaches the tick row as the node's own words.
    """
    text = f"node result: {status} — {summary}"
    tail = (tail or "").strip()
    if tail:
        text += "\n" + tail
    return base64.b64encode(text[:REPLY_MAX_CHARS].encode("utf-8")).decode("ascii")


def harness_cpu_ticks(pid):
    """Sample CPU ticks across the Linux process tree, tolerating exiting processes."""
    pending, seen, ticks = [pid], set(), {}
    while pending:
        current = pending.pop()
        if current in seen:
            continue
        seen.add(current)
        try:
            with open(f"/proc/{current}/stat", encoding="utf-8") as stat:
                fields = stat.read().rsplit(")", 1)[1].split()
            ticks[current] = int(fields[11]) + int(fields[12])
            with open(
                f"/proc/{current}/task/{current}/children", encoding="utf-8"
            ) as children:
                pending.extend(int(item) for item in children.read().split())
        except (OSError, ValueError, IndexError):
            continue
    return ticks


def run_harness(ident, prompt, timeout_s, values=None, stall_s=None):
    """Run the harness once. Returns (exit_code, seconds, stdout, stderr, note).

    `values` is the §5 set from the directive. It is the only source: harness_env() strips every
    CF_* variable this worker's own environment carries, so a lane cannot inherit another lane's
    model, key or endpoint.
    """
    argv = ident.harness_argv(prompt)
    workdir = ident.repo_path or ident.home
    started = time.monotonic()
    stall_s = DEFAULT_STALL_S if stall_s is None else stall_s
    env = harness_env(ident, values or {})
    note(
        f"harness — stall bound {stall_s}s (wall {timeout_s}s): no output and no CPU progress; 0 disables"
    )
    try:
        child = subprocess.Popen(
            argv,
            cwd=workdir,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            stdin=subprocess.DEVNULL,
            env=env,
            start_new_session=True,
        )
    except OSError as exc:
        return (
            None,
            time.monotonic() - started,
            "",
            "",
            f"could not start the harness: {exc}",
        )
    lock = threading.Lock()
    buffers = [bytearray(), bytearray()]
    progress = [started]

    def drain(stream, target):
        try:
            while True:
                chunk = os.read(stream.fileno(), 65536)
                if not chunk:
                    break
                with lock:
                    target.extend(chunk)
                    if len(target) > 1024 * 1024:
                        del target[: len(target) - 1024 * 1024]
                    progress[0] = time.monotonic()
        finally:
            stream.close()

    readers = [
        threading.Thread(target=drain, args=(stream, target), daemon=True)
        for stream, target in zip((child.stdout, child.stderr), buffers)
    ]
    for reader in readers:
        reader.start()
    previous = harness_cpu_ticks(child.pid)
    failure = ""
    try:
        while child.poll() is None or any(reader.is_alive() for reader in readers):
            now = time.monotonic()
            current = harness_cpu_ticks(child.pid)
            if any(value > previous.get(pid, 0) for pid, value in current.items()):
                with lock:
                    progress[0] = now
            previous = current
            with lock:
                idle = now - progress[0]
            elapsed = now - started
            if elapsed >= timeout_s:
                failure = f"wall limit {timeout_s}s exceeded"
                break
            if stall_s > 0 and idle >= stall_s:
                failure = (
                    f"stalled: no harness output and no CPU progress for {stall_s}s — "
                    f"the upstream may have accepted the request and produced nothing; "
                    f"killed at {elapsed:.0f}s (wall limit {timeout_s}s)"
                )
                break
            time.sleep(min(0.25, max(0.01, timeout_s - elapsed)))
    finally:
        # A completed leader may leave background children in the same process group.
        if failure or child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline and (
                child.poll() is None or any(r.is_alive() for r in readers)
            ):
                time.sleep(0.05)
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        else:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        child.wait()
        for reader in readers:
            reader.join(timeout=1)
    elapsed = time.monotonic() - started
    with lock:
        stdout, stderr = (
            bytes(buf).decode("utf-8", errors="replace") for buf in buffers
        )
    return (None if failure else child.returncode, elapsed, stdout, stderr, failure)


def git_field(clone, *argv):
    try:
        completed = subprocess.run(
            ["git", "-C", clone, *argv],
            capture_output=True,
            text=True,
            timeout=10,
            stdin=subprocess.DEVNULL,
        )
    except (OSError, subprocess.SubprocessError):
        return ""
    return completed.stdout.strip() if completed.returncode == 0 else ""


def run_gate(clone, gate, timeout_s):
    """Run the dispatch's gate command in the clone. Returns (exit_code, seconds, note)."""
    command = gate.get("cmd")
    if not isinstance(command, str) or not command.strip():
        return None, 0.0, "gate has no cmd string"
    budget = gate.get("timeout_s") or timeout_s
    started = time.time()
    try:
        completed = subprocess.run(
            ["/bin/sh", "-lc", command],
            cwd=clone,
            capture_output=True,
            text=True,
            timeout=budget,
            stdin=subprocess.DEVNULL,
        )
    except (subprocess.TimeoutExpired, OSError) as exc:
        return None, time.time() - started, f"gate could not run: {exc}"
    return completed.returncode, time.time() - started, ""


def requested_model(dispatch):
    """Return the dispatched model only when present; never infer it from the environment."""
    raw = dispatch.get("vars")
    if raw is None and isinstance(dispatch.get("payload"), dict):
        raw = dispatch["payload"].get("vars")
    if not isinstance(raw, dict):
        return None
    model = raw.get("CF_MODEL")
    if isinstance(model, bool) or not isinstance(model, (str, int)) or not str(model):
        return None
    return str(model)


def observed_served_model(stdout="", stderr=""):
    """Read an explicit harness report; requested values and arbitrary output are not evidence."""
    prefix = "CF-HARNESS-SERVED-MODEL:"
    observations = []
    for output in (stdout or "", stderr or ""):
        for line in output.splitlines():
            if line.startswith(prefix):
                value = line[len(prefix) :].strip()
                if re.fullmatch(
                    r"[A-Za-z0-9][A-Za-z0-9._:/@+-]{0,255}", value
                ) and not secret_shaped(value):
                    observations.append(value)
    if observations and all(value == observations[0] for value in observations):
        return observations[0]
    return None


def harness_attribution(dispatch, served_model=None):
    """Always distinguish the requested input from an explicitly reported observation."""
    return {
        "model_requested": requested_model(dispatch),
        "served_model": served_model,
        "served_model_source": (
            "harness_report" if served_model is not None else "unobserved"
        ),
    }


def run_identity(dispatch):
    """Resolve the supplied run identity without substituting correlation identity."""
    variables = dispatch.get("vars")
    return str(
        dispatch.get("run_id")
        or (variables.get("CF_RUN_ID") if isinstance(variables, dict) else "")
        or ""
    )


def missing_identity(in_reply_to, corr_id, run_id):
    return [
        name
        for name, value in (
            ("in_reply_to", in_reply_to),
            ("corr_id", corr_id),
            ("run_id", run_id),
        )
        if not value
    ]


def refusal(ident, dispatch, reason, detail, in_reply_to=""):
    """Build a refusal result for a dispatch this node will not execute."""
    summary = f"refused by {reason}: {detail}"
    return {
        "env_version": 1,
        "dispatch_id": str(dispatch.get("dispatch_id") or ""),
        "corr_id": str(dispatch.get("corr_id") or ""),
        # The scheduler's PRIMARY correlation key: the relay message id this dispatch arrived
        # under. corr_id is the join key the scheduler mints; both are echoed verbatim.
        "in_reply_to": str(in_reply_to or ""),
        "run_id": run_identity(dispatch),
        "missing": missing_identity(
            in_reply_to, dispatch.get("corr_id"), run_identity(dispatch)
        ),
        "status": "refused",
        # `ok` is the SCHEDULER'S verdict field, not a restatement of this envelope's status:
        # dispatchReplyVerdict() (dispatch_leg.go:749-776, CF-355) reads `ok` and validates
        # `status` against it; a reply carrying NO ok is never a success — status alone is a
        # refusal (unrecognised) or a FAIL (failed/refused), and `completed` requires ok:true
        # (specs/ENVELOPE.md §`ok` is the verdict).
        "ok": False,
        "error": summary,
        "reply_b64": result_reply("refused", summary),
        "host_identity": socket.gethostname(),
        "harness": {
            "name": ident.harness_name,
            **harness_attribution(dispatch),
        },
        "exit_codes": [],
        "branch": git_field(ident.repo_path, "rev-parse", "--abbrev-ref", "HEAD"),
        "commit": git_field(ident.repo_path, "rev-parse", "HEAD"),
        "artifacts": [],
        "wall_s": 0.0,
        "finished_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "refused_by": reason,
        "refusal": detail,
    }


def directive_text(dispatch):
    """(text, reason) — the directive a dispatch carries, and the refusal reason if it has none.

    The scheduler sends the directive as `text_b64` (base64 of the UTF-8 text) because the reply
    relay's control-key guard refuses prose that quotes JSON key names (`specs/ENVELOPE.md`
    §Reserved field names). Decode it FIRST: a `text_b64` that does not decode is a named refusal,
    never a silent fallback to another member — a corrupted dispatch must not run a different
    instruction than the one that was sent.

    The legacy plain members stay supported for older senders, in the order
    `docs/MASTER-DOC-SCHEMA.md` §3c lists: `task`, `text`, `prompt`, `message`, `body`.
    """
    if "text_b64" in dispatch:
        encoded = dispatch["text_b64"]
        if not isinstance(encoded, str):
            return "", "text_b64"
        try:
            decoded = base64.b64decode(encoded, validate=True).decode("utf-8")
        except (ValueError, UnicodeDecodeError):
            return "", "text_b64"
        if not decoded.strip():
            return "", "text_b64"
        return decoded, ""
    for name in DIRECTIVE_MEMBERS:
        candidate = dispatch.get(name)
        if isinstance(candidate, str) and candidate.strip():
            return candidate, ""
    return "", "brief"


def _task_image(dispatch):
    """Return the supplied TaskRow image, or the deterministic envelope identity projection."""
    task = dispatch.get("task")
    if isinstance(task, dict):
        return copy.deepcopy(task)
    return {
        "project_id": dispatch.get("project_id"),
        "round_id": dispatch.get("round_id"),
        "task_id": dispatch.get("task_id"),
        "attempt_id": dispatch.get("attempt_id"),
        "repo": dispatch.get("repo"),
        "ref": dispatch.get("ref"),
        "workdir": dispatch.get("workdir"),
        "gate": copy.deepcopy(dispatch.get("gate")),
        "vars": (
            copy.deepcopy(dispatch.get("vars"))
            if isinstance(dispatch.get("vars"), dict)
            else {}
        ),
    }


def brief_canonical(dispatch, text):
    """Build the normative cf.brief-input.v1 BriefInput projection.

    The wire envelope is projected deterministically: ``directive`` is the decoded brief text;
    ``task`` is the dispatch's TaskRow image when present, otherwise a TaskRow image projected from
    project_id, round_id, task_id, attempt_id, repo, ref, workdir, gate and vars; criteria, skills
    and attachments use their dispatch members or empty arrays; schema_version is fixed. Every
    member that can change execution (gate.cmd, criteria argv/cwd, repo, ref, workdir, vars, text,
    skills and attachments) is therefore inside the hashed object.
    """
    return {
        "attachments": copy.deepcopy(dispatch.get("attachments", [])),
        "criteria": copy.deepcopy(dispatch.get("criteria", [])),
        "directive": text,
        "schema_version": BRIEF_DIGEST_SCHEME,
        "skills": copy.deepcopy(dispatch.get("skills", [])),
        "task": _task_image(dispatch),
    }


def _jcs_number(value):
    """RFC 8785 number spelling for the JSON values accepted in dispatches."""
    if isinstance(value, bool) or isinstance(value, int):
        return str(value).lower()
    if isinstance(value, float):
        if not math.isfinite(value):
            raise ValueError("non-finite number is not valid JCS")
        return json.dumps(
            value, ensure_ascii=False, separators=(",", ":"), allow_nan=False
        )
    raise TypeError(value)


def _jcs(value):
    if value is None or isinstance(value, (bool, int, float)):
        return _jcs_number(value) if value is not None else "null"
    if isinstance(value, str):
        return json.dumps(value, ensure_ascii=False, separators=(",", ":"))
    if isinstance(value, list):
        return "[" + ",".join(_jcs(item) for item in value) + "]"
    if isinstance(value, dict):
        return (
            "{"
            + ",".join(
                json.dumps(key, ensure_ascii=False, separators=(",", ":"))
                + ":"
                + _jcs(value[key])
                for key in sorted(value)
            )
            + "}"
        )
    raise TypeError(type(value))


def brief_canonical_bytes(dispatch, text):
    """Return RFC 8785 JCS canonical UTF-8 bytes, with no BOM or trailing LF."""
    return _jcs(brief_canonical(dispatch, text)).encode("utf-8")


def brief_digest(dispatch, text):
    """Return lowercase SHA-256 over the exact cf.brief-input.v1 JCS bytes."""
    return hashlib.sha256(brief_canonical_bytes(dispatch, text)).hexdigest()


def brief_digest_verdict(dispatch, text):
    """Refuse missing or mismatched cf.brief-input.v1 input before executable side effects."""
    brief = dispatch.get("brief")
    expected = (
        str(brief.get("digest") or "").strip().lower()
        if isinstance(brief, dict)
        else ""
    )
    if not expected:
        return "refuse", "BRIEF_UNAVAILABLE: no digestable cf.brief-input.v1 input"
    bound = brief_digest(dispatch, text)
    if expected != bound:
        return (
            "refuse",
            f"DIGEST_MISMATCH: declared brief.digest {expected} != recomputed {bound}",
        )
    brief_ref = dispatch.get("brief_ref")
    if brief_ref and not str(brief_ref).endswith(bound):
        return "refuse", f"DIGEST_MISMATCH: brief_ref suffix does not match {bound}"
    return "bound", bound


def print_brief_digest(path):
    """Sender helper: print the digest a dispatch's `brief.digest` must carry (cf.brief-input.v1).

    It reads the dispatch exactly as the node will — `text_b64` decoded, a defaulted
    `gate.expect_exit` normalised — so a sender cannot hash a form the node does not apply.
    `-` reads stdin.
    """
    try:
        if path == "-":
            raw = sys.stdin.read()
        else:
            with open(path, "r", encoding="utf-8") as handle:
                raw = handle.read()
        dispatch = json.loads(raw)
    except (OSError, ValueError) as exc:
        print(f"FAIL  brief_digest — {path}: {exc}", file=sys.stderr)
        return 2
    if not isinstance(dispatch, dict):
        print(f"FAIL  brief_digest — {path} is not a JSON object", file=sys.stderr)
        return 2
    text, reason = directive_text(dispatch)
    if reason:
        print(
            f"FAIL  {reason} — the dispatch carries no decodable instruction to digest",
            file=sys.stderr,
        )
        return 2
    print(brief_digest(dispatch, text))
    return 0


def memory_record(ident, dispatch, values, result, outcome):
    """Export R1 then R2 when DuckBrain is configured; never hide transport failure."""
    namespace = str(values.get("CF_NAMESPACE") or ident.project or "")
    run_id = str(
        values.get("CF_RUN_ID")
        or dispatch.get("run_id")
        or dispatch.get("corr_id")
        or ""
    )
    if not namespace or not run_id:
        return "UNVERIFIED: CF_NAMESPACE and CF_RUN_ID are required for memory export"
    record = {
        "namespace": namespace,
        "run_id": run_id,
        "lane": str(values.get("CF_LANE") or ident.project or ""),
        "harness": ident.harness_name,
        "harness_version": ident.harness_version,
        "model_requested": (result.get("harness") or {}).get("model_requested")
        or "unreported",
        "model_served": (result.get("harness") or {}).get("served_model")
        or "unobserved",
        "model_served_source": (result.get("harness") or {}).get(
            "served_model_source", "unobserved"
        ),
        "provider_binding": str(values.get("CF_PROVIDER") or "unreported"),
        "commit": str(result.get("commit") or "unreported"),
        "tick": str(dispatch.get("tick") or "-"),
        "board_row": str(dispatch.get("board_row") or "-"),
        "node": str(result.get("host_identity") or socket.gethostname()),
        "artifact_digests": result.get("artifacts") or [],
        # Export this bounded diagnostic, not arbitrary harness/provider error content.
        "error": str(result.get("error") or "")
        if str(result.get("error") or "").startswith("stalled:")
        else "",
    }
    if not ident.duckbrain_url:
        return "UNVERIFIED: DuckBrain URL is not configured; no memory write claimed"
    try:
        client = DuckBrainClient(ident.duckbrain_url, ident.duckbrain_token_path)
        r1_key, r2_key = export_records(client, record, outcome)
        ok("memory", f"R1/R2 wrote and read back by exact key ({r1_key}, {r2_key})")
        return ""
    except MemoryRecordError as exc:
        return (
            f"UNVERIFIED: DuckBrain export/readback failed — {one_line(str(exc), 240)}"
        )


def process(dispatch, ident, signer, args, seen, in_reply_to=""):
    """Handle ONE dispatch. Returns (rows_ok, result_dict or None, message_ids_to_ack)."

    `in_reply_to` is the relay message id the dispatch arrived under. It is echoed on the result
    so the scheduler can correlate on its PRIMARY key (`payload["in_reply_to"] == receipt
    .MessageID`) as well as on `corr_id` — a result that names neither is residue, and residue
    never completes a tick.
    """
    dispatch_id = str(dispatch.get("dispatch_id") or "")
    corr_id = str(dispatch.get("corr_id") or "")
    run_id = run_identity(dispatch)
    missing = missing_identity(in_reply_to, corr_id, run_id)
    if missing:
        detail = "envelope: missing " + ", ".join(missing)
        bad("envelope", detail)
        return False, refusal(ident, dispatch, "envelope", detail, in_reply_to), True
    key = dispatch_key(dispatch)
    label = f"{dispatch_id or corr_id or 'dispatch'} (corr {corr_id or '?'})"

    if key and key in seen:
        ok(
            "idempotent",
            f"{label} was already executed — returning the recorded result, not re-running",
        )
        return True, seen[key], True

    text, reason = directive_text(dispatch)
    if reason == "text_b64":
        bad(
            "text_b64",
            f"{label} `text_b64` does not decode to UTF-8 text — a corrupted dispatch is "
            f"refused, not run against another member",
        )
        result = refusal(
            ident,
            dispatch,
            "text_b64",
            "dispatch carries a `text_b64` that does not decode to UTF-8 text",
            in_reply_to=in_reply_to,
        )
        return False, result, True
    if not text:
        bad(
            "brief",
            f"{label} carries no `text` — a dispatch without an instruction is a bug, "
            f"refusing rather than inventing one",
        )
        result = refusal(
            ident,
            dispatch,
            "brief",
            "dispatch carries no `text`",
            in_reply_to=in_reply_to,
        )
        return False, result, True

    # The digest is the node's only in-flight integrity check, so it must cover what the node will
    # EXECUTE, not just the prose it will read: `gate.cmd` runs through a shell in the clone, and a
    # text-only digest would let a rewritten gate pass verification and then run (CF-275).
    verdict, detail = brief_digest_verdict(dispatch, text)
    if verdict == "refuse":
        bad("brief_digest", f"{label} {detail}")
        result = refusal(
            ident, dispatch, "brief_digest", detail, in_reply_to=in_reply_to
        )
        return False, result, True
    if verdict == "bound":
        ok(
            "brief_digest",
            f"{label} {BRIEF_DIGEST_SCHEME} {detail[:16]}… binds the projected BriefInput "
            f"({len(brief_canonical_bytes(dispatch, text))} canonical bytes)",
        )

    claimed_project = dispatch.get("project")
    if not claimed_project and isinstance(dispatch.get("payload"), dict):
        claimed_project = dispatch["payload"].get("project")
    if claimed_project and claimed_project != ident.project:
        bad(
            "brief_project",
            f"{label} names project {claimed_project!r}, this node is "
            f"{ident.project!r}; refused",
        )
        result = refusal(
            ident,
            dispatch,
            "brief_project",
            # The project name is dispatch text: bounded identity on the wire (the verbatim
            # form is in the local row above), never in the envelope (CF-131).
            f"dispatch project ({bounded_text(claimed_project)}) != node project "
            f"{ident.project!r}",
            in_reply_to=in_reply_to,
        )
        return False, result, True
    ok("brief_project", f"{label} {ident.project or '?'} is this node's project")

    workdir = dispatch.get("workdir")
    if workdir:
        if not inside_clone(workdir, ident.repo_path):
            bad(
                "brief_workdir",
                f"{label} names workdir {workdir!r}, which is not inside the clone "
                f"{ident.repo_path or '(no clone declared)'}; refused",
            )
            result = refusal(
                ident,
                dispatch,
                "brief_workdir",
                # Dispatch text again: bounded identity on the wire, verbatim row above (CF-131).
                f"workdir ({bounded_text(workdir)}) is not inside {ident.repo_path!r}",
                in_reply_to=in_reply_to,
            )
            return False, result, True
        ok("brief_workdir", f"{workdir} is inside the clone")

    # The §5 set comes from the directive and from nowhere else. A problem is a refusal, because a
    # variable that is dropped silently makes two runs incomparable and a lane unreproducible.
    values, var_problems = directive_vars(dispatch, ident.home)
    if var_problems:
        for problem in var_problems:
            bad("vars", f"{label} {problem}")
        result = refusal(
            ident,
            dispatch,
            "vars",
            "; ".join(var_problems)[:500],
            in_reply_to=in_reply_to,
        )
        result["vars"] = section5_receipt(values)
        return False, result, True
    if values:
        ok(
            "vars",
            f"{label} {len(values)} §5 variable(s) from the directive: "
            f"{', '.join(sorted(values))} (nothing read from this worker's environment)",
        )
    else:
        ok(
            "vars",
            f"{label} carries no `vars` object — nothing is exported, and nothing is taken from "
            f"this worker's environment",
        )

    argv = ident.harness_argv(text)
    if args.dry_run:
        say(
            f"  WOULD  harness — {' '.join(argv[:2])} <{len(text)} chars of prompt> in {ident.repo_path or ident.home} "
            f"(wall limit {dispatch_wall(dispatch, args)}s)"
        )
        say(
            "  WOULD  vars — the harness child env carries: "
            + (
                ", ".join(f"{k}({len(v)})" for k, v in sorted(values.items()))
                or "(none)"
            )
            + "; every CF_* in this worker's environment is scrubbed first"
        )
        if isinstance(dispatch.get("gate"), dict):
            say(
                f"  WOULD  gate — sh -lc {dispatch['gate'].get('cmd')!r} in {ident.repo_path}"
            )
        say(
            "  WOULD  reply — POST the result envelope to the scheduler inbox, then ack"
        )
        return True, None, False

    wall = dispatch_wall(dispatch, args)
    code, seconds, stdout, stderr, note = run_harness(
        ident, text, wall, values, stall_s=getattr(args, "stall_s", DEFAULT_STALL_S)
    )
    served_model = observed_served_model(stdout, stderr)
    if note:
        bad("harness", f"{label} {note}")
        result = refusal(ident, dispatch, "harness", note, in_reply_to=in_reply_to)
        # A harness that could not run is a FAILED result, not a refusal of the brief: the
        # dispatch was accepted and the work did not happen. `ok` stays false so the scheduler
        # closes the tick as FAILED with this reason instead of as a success.
        result["status"] = "failed"
        result["ok"] = False
        result["error"] = note
        result["reply_b64"] = result_reply(
            "failed", f"harness did not complete — {note}"
        )
        result["wall_s"] = round(seconds, 1)
        result["vars"] = section5_receipt(values)
        memory_error = memory_record(ident, dispatch, values, result, "FAIL")
        if memory_error:
            result["memory"] = memory_error
        return False, result, True
    ok("harness", f"{label} exit {code} in {seconds:.1f}s (wall limit {wall}s)")

    # Memory export is deliberately after the harness and gate have a terminal outcome. A
    # transport failure remains visible in the result and never turns a run into an advertised
    # successful write.

    gate_exit = None
    gate_note = ""
    gate_expect = 0
    gate = dispatch.get("gate")
    if isinstance(gate, dict):
        gate_exit, gate_seconds, gate_note = run_gate(ident.repo_path, gate, wall)
        if gate_note:
            bad("gate", f"{label} {gate_note}")
        else:
            gate_expect = gate.get("expect_exit", 0)
            row = ok if gate_exit == gate_expect else bad
            row(
                "gate",
                f"{label} `{gate['cmd']}` exit {gate_exit} (expected {gate_expect}) in {gate_seconds:.1f}s",
            )

    # The node's own reasons, in the node's own words: this is what the scheduler records as the
    # tick's failure text when `ok` is false, and what an operator reads instead of guessing at an
    # exit code. A gate that could NOT run is one of them: the row above already says FAIL, and a
    # result that called that "completed" would complete a tick on work nobody gated.
    # Two spellings on purpose: `detail_reasons` (verbatim, may quote the gate's dispatch-supplied
    # cmd) feeds `summary`, which reaches the tick row only through base64 `reply_b64`; `reasons`
    # feeds the plaintext `error` field, where a verbatim cmd quoting control-key JSON would make
    # the relay refuse the reply's own delivery — 403 GUARD_BLOCKED, dispatch unacked, the same
    # refused body re-sent on every redelivery, the tick never settles (CF-131,
    # specs/ENVELOPE.md §Reserved field names).
    reasons = []
    detail_reasons = []
    if code != 0:
        reasons.append(f"harness exit {code}")
        detail_reasons.append(f"harness exit {code}")
    if gate_note:
        reasons.append(f"gate did not run: {gate_note}")
        detail_reasons.append(f"gate did not run: {gate_note}")
    elif gate_exit is not None and gate_exit != gate_expect:
        reasons.append(
            f"gate cmd ({bounded_text(gate.get('cmd'))}) exit {gate_exit}, expected {gate_expect}"
        )
        detail_reasons.append(
            f"gate `{gate.get('cmd')}` exit {gate_exit}, expected {gate_expect}"
        )
    failed_status = bool(reasons)
    reason_text = "; ".join(detail_reasons)
    wire_reason = "; ".join(reasons)
    status = "failed" if failed_status else "completed"

    branch = git_field(ident.repo_path, "rev-parse", "--abbrev-ref", "HEAD")
    commit = git_field(ident.repo_path, "rev-parse", "HEAD")
    summary = (
        f"dispatch={dispatch_id or '?'} corr={corr_id or '?'} host={socket.gethostname()} "
        f"harness={ident.harness_name} exit={code} "
        f"gate={gate_exit if gate_exit is not None else '-'} "
        f"branch={branch or '-'} commit={(commit or '-')[:12]} wall={seconds:.1f}s"
    )
    if reason_text:
        summary += f" — {reason_text}"
    result = {
        "env_version": 1,
        "dispatch_id": dispatch_id,
        "corr_id": corr_id,
        # The relay message id the dispatch arrived under — the scheduler's PRIMARY correlation
        # key. corr_id is the join key it mints; both travel verbatim so a result that names
        # either one is an answer to this hand-out and nothing else is.
        "in_reply_to": str(in_reply_to or ""),
        "run_id": run_id,
        "missing": [],
        "status": status,
        # `ok` is the scheduler's verdict (`dispatchReplyVerdict`, dispatch_leg.go:749-776 —
        # CF-355). Its absence is NEVER a success: a reply whose envelope omits `ok` resolves
        # by `status` alone to refusal or FAIL — `completed` requires ok:true — so this
        # envelope must say ok HERE, not only in `status` (CF-211, verdict tests
        # dispatch_verdict_test.go:42-47).
        "ok": not failed_status,
        "reply_b64": result_reply(
            status, summary, one_line(stdout or stderr, REPLY_TAIL_CHARS)
        ),
        "host_identity": socket.gethostname(),
        # The harness report is the only observation channel. Requested input is never promoted
        # to evidence of which model served the run.
        "harness": {
            "name": ident.harness_name,
            **harness_attribution(dispatch, served_model),
        },
        # The §5 run receipt: name + set/unset + length, never a value, so two runs compare.
        "vars": section5_receipt(values),
        "exit_codes": [code],
        "gate_exit": gate_exit,
        "branch": branch,
        "commit": commit,
        "artifacts": [],
        "wall_s": round(seconds, 1),
        "finished_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    if wire_reason:
        # Read by the scheduler's verdict BEFORE `reply_b64`, so the reason is the short one
        # rather than the whole transcript — and the bounded one, so the delivery cannot be
        # refused by the relay's control-key guard (CF-131).
        result["error"] = wire_reason
    memory_error = memory_record(
        ident, dispatch, values, result, "FAIL" if failed_status else "PASS"
    )
    if memory_error:
        result["memory"] = memory_error
        warn("memory", memory_error)
    tail = one_line(stderr or stdout, 300)
    if tail:
        say(f"  NOTE  harness output — {tail}")
    return not failed_status, result, True


def dispatch_wall(dispatch, args):
    limits = dispatch.get("limits") or {}
    wall = limits.get("wall_s") if isinstance(limits, dict) else None
    if isinstance(wall, (int, float)) and 0 < wall <= 86400:
        return int(wall)
    return args.harness_wall or DEFAULT_HARNESS_WALL


def deliver(signer, ident, target, result, args, in_reply_to="", idempotency_key=""):
    """POST one result envelope into `target`'s inbox. True only on an accepted delivery.

    The body is the documented deliver shape (crier `docs/openapi.yaml` → `inboxDeliver`): the
    envelope under `payload` (REQUIRED, and a JSON object), `sender` naming the agent that produced
    it, `request_id` as the correlation passthrough, and `idempotency_key` as the retry key.

    A blank target is never posted: `/agents//inbox` addresses nobody, and a result addressed to
    nobody is a silent loss — so that is a named row here instead of a request.
    """
    target = str(target or "").strip()
    if not target:
        bad(
            "reply",
            "the dispatch names no reply_to and --reply-to is empty — a result addressed to "
            "nobody is dropped, so nothing was posted",
        )
        return False
    envelope = dict(result)
    if in_reply_to and not envelope.get("in_reply_to"):
        envelope["in_reply_to"] = str(in_reply_to)
    envelope.setdefault("run_id", "")
    missing = missing_identity(
        envelope.get("in_reply_to"), envelope.get("corr_id"), envelope.get("run_id")
    )
    if envelope.get("status") == "refused":
        envelope.setdefault("missing", missing)
    elif missing:
        bad("envelope", "cannot emit result: missing " + ", ".join(missing))
        return False
    key = (idempotency_key or delivery_key({}, envelope))[:IDEMPOTENCY_KEY_MAX]
    body = json.dumps(
        {
            "payload": envelope,
            "sender": ident.agent,
            "request_id": str(envelope.get("corr_id") or ""),
            "idempotency_key": key,
        },
        separators=(",", ":"),
    ).encode()
    path = f"/agents/{urllib.parse.quote(target, safe='')}/inbox"
    # The tripwire: a body the relay's own guard would refuse is not posted at all. Shipping it
    # would start the loop this row exists to prevent — refused 403, dispatch unacked, the same
    # body re-sent on every redelivery, the tick never settling (CF-131). The sources above keep
    # dispatch text out of the plaintext members; this is the last check that a future echo path
    # cannot reintroduce the defect silently.
    matched = guard_match(body)
    if matched:
        bad(
            "guard",
            f"POST {path} not attempted — the result body carries the {matched} shape the "
            f"relay's prompt-injection guard refuses 403 GUARD_BLOCKED (specs/ENVELOPE.md "
            f"§Reserved field names); the envelope is not delivered and the dispatch stays "
            f"unacked (CF-131)",
        )
        return False
    status, answer = request(
        "POST",
        f"{ident.url}{path}",
        body=body,
        headers=signer.headers("POST", path, body),
        timeout=args.timeout,
    )
    if status in (200, 201):
        try:
            accepted = (json.loads(answer) or {}).get("id", "?")
        except Exception:  # noqa: BLE001 - the status is the measurement
            accepted = "?"
        audience = getattr(signer, "audience", "") or getattr(ident, "audience", "")
        ok(
            "reply",
            f"POST {path} -> {status:03d} (message {accepted}, corr_id "
            f"{envelope.get('corr_id') or '?'} preserved, status "
            f"{envelope.get('status') or '?'}, key {key}"
            f"{f', audience {audience}' if audience else ''})",
        )
        return True
    bad(
        "reply",
        f"POST {path} -> {status:03d} ({one_line(answer, 120) or 'no body'}) — the dispatch "
        f"stays unacked so the result is retried (key {key})",
    )
    return False


def ack(signer, ident, lease_id, message_ids, args):
    body = json.dumps(
        {"lease_id": lease_id, "message_ids": message_ids}, separators=(",", ":")
    ).encode()
    path = f"/agents/{ident.agent}/inbox/ack"
    status, answer = request(
        "POST",
        f"{ident.url}{path}",
        body=body,
        headers=signer.headers("POST", path, body),
        timeout=args.timeout,
    )
    if status in (200, 204):
        ok("ack", f"POST {path} -> {status:03d} ({len(message_ids)} message(s))")
        return True
    bad("ack", f"POST {path} -> {status:03d} ({one_line(answer, 120) or 'no body'})")
    return False


def once(ident, args):
    say(
        f"node-bus-worker --{'dry-run' if args.dry_run else 'once'} — agent={ident.agent or '?'} "
        f"bus={ident.url or '?'} project={ident.project or '?'}"
    )
    POLL_OUTCOME.update(messages=0, worked=False)

    # refusals, in the order that names the real cause first — none of them touch the network
    if ident.error:
        bad("identity", f"{ident.error}; refusing")
        return 1
    if not ident.agent or not ident.url:
        bad(
            "bus_identity",
            f"agent={ident.agent or '(absent)'} url={ident.url or '(absent)'} — "
            f"{ident.bus_path} must carry both",
        )
        return 1
    if ident.node_doc and ident.bus_doc:
        left = ident.node_doc.get("project")
        right = ident.bus_doc.get("project")
        if left and right and left != right:
            bad(
                "project",
                f"{ident.node_path} says {left!r}, {ident.bus_path} says {right!r}; refusing",
            )
            return 1
    try:
        seed = load_seed(ident.key_path)
    except FileNotFoundError:
        bad(
            "signing_key",
            f"{ident.key_path} absent — the bus verifies a per-agent ed25519 "
            f"signature; this node holds no key, and a made-up one would "
            f"authenticate nothing",
        )
        return 1
    except (ValueError, OSError) as exc:
        bad("signing_key", f"{ident.key_path}: {exc}")
        return 1
    token, source = ident.bearer()
    if not token:
        bad("bus_bearer", f"{source} — a signed read still needs the shared bearer")
        return 1
    ok(
        "signing_key",
        f"{ident.key_path} — PKCS#8 ed25519, public "
        f"{ed25519_public_key(seed).hex()[:16]}…",
    )
    ok("bus_bearer", source)

    status, _ = request("GET", f"{ident.url}/health", timeout=args.timeout)
    if status != 200:
        bad(
            "bus_health",
            f"{ident.url}/health -> {status:03d} (unreachable from this node)",
        )
        return 1
    ok("bus_health", f"{ident.url}/health -> 200")

    signer = Signer(ident.agent, seed, token, ident.audience)
    if ident.audience:
        ok(
            "audience",
            f"{ident.audience} — X-Crier-Audience and the 5-line signature on every body-bound "
            f"request (a protected service recipient requires both)",
        )
    lease = 5 if args.dry_run else args.lease_seconds
    path = f"/agents/{ident.agent}/inbox"
    query = f"?limit={args.limit}&lease_seconds={lease}"
    if args.wait_seconds:
        query += f"&wait_seconds={args.wait_seconds}"
    status, body = request(
        "GET",
        f"{ident.url}{path}{query}",
        headers=signer.headers("GET", path),
        timeout=max(args.timeout, args.wait_seconds + args.timeout),
    )
    if status != 200:
        meaning = {
            401: "refused — wrong/missing signature or bearer",
            403: "owner mismatch",
            404: "agent not registered on this bus",
            0: "bus unreachable",
        }.get(status, "unexpected status")
        bad("inbox", f"GET {path} -> {status:03d} ({meaning}): {one_line(body, 160)}")
        return 1
    try:
        envelope = json.loads(body)
    except Exception as exc:  # noqa: BLE001 - the answer is not ours to guess at
        bad(
            "inbox",
            f"GET {path} -> 200 but the body is not JSON ({one_line(str(exc), 120)})",
        )
        return 1
    messages = envelope.get("messages") or []
    lease_id = envelope.get("lease_id") or ""
    POLL_OUTCOME["messages"] = len(messages)
    ok(
        "inbox",
        f"GET {path} -> 200, {len(messages)} message(s), lease {lease_id or '(none)'}, "
        f"queue_depth {envelope.get('queue_depth', '?')}",
    )
    if not messages:
        say("")
        say("BUS WORKER: IDLE")
        return 0

    seen = {} if args.dry_run else load_seen(ident.seen_path)
    results, all_ok = [], True
    for message in messages:
        raw = message.get("payload") or ""
        message_id = str(message.get("id") or "")
        try:
            decoded = base64.b64decode(raw) if isinstance(raw, str) else bytes(raw)
            dispatch = json.loads(decoded)
        except Exception as exc:  # noqa: BLE001 - a payload we cannot parse is a refusal
            bad(
                "payload",
                f"message {message.get('id')} payload is not base64 JSON "
                f"({one_line(str(exc), 120)}); left unacked",
            )
            all_ok = False
            continue
        if not isinstance(dispatch, dict):
            bad(
                "payload",
                f"message {message.get('id')} payload is not an object; left unacked",
            )
            all_ok = False
            continue
        good, result, should_ack = process(
            dispatch, ident, signer, args, seen, in_reply_to=message_id
        )
        all_ok = all_ok and good
        if result is not None and should_ack:
            key = dispatch_key(dispatch)
            if key:
                # Recorded at EXECUTION, not at delivery: a crash — or an answer lost between
                # here and the relay — must re-DELIVER this result, never re-run the work
                # (specs/ENVELOPE.md §Correlation and idempotency).
                seen[key] = result
            results.append((dispatch, result, message_id))

    if args.dry_run:
        say("")
        say(
            f"BUS WORKER: DRY RUN — nothing executed, nothing posted, nothing acked "
            f"({len(messages)} message(s) leased for {lease}s and left to expire)"
        )
        return 0 if all_ok else 1

    # The result cache is written BEFORE the first delivery, so the execution is on disk even if
    # the process dies mid-delivery and the message comes back.
    if results:
        try:
            save_seen(ident.seen_path, seen)
        except OSError as exc:
            warn(
                "idempotency",
                f"could not record the seen-cache at {ident.seen_path} ({exc})",
            )

    # Delivered FIRST, acked second, and each message is judged on ITS OWN delivery: one failed
    # result must not leave an unrelated message unacked, and one accepted result must not ack a
    # message whose delivery never landed.
    #
    # The accepted-delivery ledger is what makes a REDELIVERY a no-op at the queue. The relay's
    # `idempotency_key` already answers a repeat with the FIRST accept inside its dedupe window,
    # but a repeat is still a second POST: outside the window, or against a recipient whose store
    # does not dedupe, it is a second queue entry (measured queue_depth 1 -> 2 per dispatch when
    # the ack was lost). Recording the accepted result here — after the bus accepted it, before the
    # ack — means the next poll of the SAME dispatch posts nothing while still acking the message,
    # so the loop settles instead of growing the queue (CF-359).
    delivered_ok = True
    ackable = []
    ledger_path = getattr(ident, "delivered_path", "") or delivered_path_for(
        ident.seen_path
    )
    delivered_ledger = load_delivered(ledger_path)
    for dispatch, result, message_id in results:
        target = dispatch.get("reply_to") or args.reply_to
        key = delivery_key(dispatch, result)
        previous = delivered_ledger.get(key) or {}
        if previous:
            ok(
                "reply",
                f"{key} was accepted by the bus at {previous.get('at', '?')} — not posted again; "
                f"the message is acked below, so a redelivery adds no second queue entry",
            )
            if message_id:
                ackable.append(message_id)
            continue
        delivered = deliver(
            signer,
            ident,
            target,
            result,
            args,
            in_reply_to=message_id,
            idempotency_key=key,
        )
        delivered_ok = delivered and delivered_ok
        if not delivered:
            continue
        delivered_ledger[key] = {
            "at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        }
        try:
            save_delivered(ledger_path, delivered_ledger)
        except OSError as exc:
            # The result is already at the bus; losing the ledger costs one redundant POST inside
            # the relay's dedupe window, so it is a warning and not a refusal to ack.
            warn(
                "reply",
                f"could not record the delivery ledger at {ledger_path} ({exc})",
            )
        if message_id:
            ackable.append(message_id)

    # acking is the last step on purpose: a crash between execution and delivery causes
    # redelivery, and the seen-cache plus the relay's idempotency key make that redelivery
    # deliver the SAME result instead of running the work again.
    acked_ok = True
    undelivered = [mid for _, _, mid in results if mid and mid not in ackable]
    if ackable:
        acked_ok = ack(signer, ident, lease_id, ackable, args)
    if undelivered:
        warn(
            "ack",
            f"{len(undelivered)} message(s) left unacked — their result did not reach the bus, "
            f"so redelivery is the safer outcome",
        )
    elif results:
        for message_id in (mid for _, _, mid in results if not mid):
            warn(
                "ack",
                f"a message with no id cannot be acked (result for {message_id!r})",
            )

    POLL_OUTCOME["worked"] = bool(results)
    say("")
    if all_ok and delivered_ok and acked_ok:
        say("BUS WORKER: OK")
        return 0
    say("BUS WORKER: FAIL")
    return 1


def poll_delay(base, idle_polls, cap=BACKOFF_MAX_DEFAULT, rng=None):
    """The wait before the next poll: capped exponential backoff with equal jitter.

    `idle_polls` counts the consecutive polls that found nothing, so a lane that is doing work
    keeps its `base` cadence and only a node with no work widens its interval. The jitter is not
    decoration: a deterministic interval puts every node on a bus on the same schedule, which is
    the herd the backoff exists to break up (CF-359).
    """
    base = max(1.0, float(base))
    cap = max(base, float(cap or BACKOFF_MAX_DEFAULT))
    ceiling = min(cap, base * (BACKOFF_FACTOR ** max(0, int(idle_polls))))
    low = ceiling * (1.0 - BACKOFF_JITTER)
    draw = rng or random.uniform
    return max(low, min(ceiling, float(draw(low, ceiling))))


def main(argv):
    parser = argparse.ArgumentParser(description="the node side of the crier bus")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--check", action="store_true", help="measure and print rows; writes nothing"
    )
    mode.add_argument(
        "--once", action="store_true", help="one poll: fetch, verify, run, reply, ack"
    )
    mode.add_argument(
        "--loop", type=int, metavar="N", help="N polls, sleeping --interval between"
    )
    mode.add_argument(
        "--print-brief-digest",
        metavar="DISPATCH.json",
        help=(
            "sender helper: print the cf.brief-input.v1 digest a dispatch's brief.digest must carry "
            "('-', or no value, reads stdin)"
        ),
        nargs="?",
        const="-",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="fetch and print the plan; run/post/ack nothing",
    )
    parser.add_argument(
        "--home",
        default=os.environ.get("HOME", ""),
        help="the node's HOME (default $HOME)",
    )
    parser.add_argument(
        "--identity", default="", help="node.json (default $HOME/.node/node.json)"
    )
    parser.add_argument(
        "--bus-identity", default="", help="crier.json (default $HOME/.node/crier.json)"
    )
    parser.add_argument(
        "--key", default="", help="PKCS#8 PEM key (default $HOME/.node/agent.key)"
    )
    parser.add_argument(
        "--token-file",
        default="",
        help="bearer file (default $HOME/.node/auth/crier.token)",
    )
    parser.add_argument("--duckbrain-url", default="", help="DuckBrain HTTP base URL")
    parser.add_argument(
        "--duckbrain-token-file", default="", help="mode-600 DuckBrain token file"
    )
    parser.add_argument("--agent", default="", help="override the agent id")
    parser.add_argument("--project", default="", help="override the project")
    parser.add_argument("--crier", default="", help="override the bus base url")
    parser.add_argument(
        "--workdir", default="", help="override the clone path (must be inside $HOME)"
    )
    parser.add_argument(
        "--harness-cmd",
        default="",
        help="argv template with {prompt}, e.g. '/path/hermes -z {prompt}'",
    )
    parser.add_argument(
        "--gateway-port",
        type=int,
        default=10800,
        help="harness gateway port (default 10800)",
    )
    parser.add_argument(
        "--reply-to",
        default="scheduler",
        help="result recipient when the dispatch names none",
    )
    parser.add_argument("--limit", type=int, default=DEFAULT_INBOX_LIMIT)
    parser.add_argument("--lease-seconds", type=int, default=DEFAULT_LEASE_SECONDS)
    parser.add_argument(
        "--wait-seconds", type=int, default=0, help="inbox long-poll budget (0..120)"
    )
    parser.add_argument(
        "--interval", type=int, default=15, help="seconds between polls in --loop"
    )
    parser.add_argument(
        "--backoff-max",
        type=int,
        default=BACKOFF_MAX_DEFAULT,
        help=(
            "ceiling for the idle backoff between polls in --loop (default "
            f"{BACKOFF_MAX_DEFAULT}); --interval is the floor"
        ),
    )
    parser.add_argument(
        "--audience",
        default="",
        help=(
            "X-Crier-Audience for a protected service recipient (default: crier.json "
            "'audience', then node.json bus.audience); empty means no audience header, which "
            "is the ordinary-recipient posture"
        ),
    )
    parser.add_argument(
        "--harness-wall",
        type=int,
        default=DEFAULT_HARNESS_WALL,
        help="harness wall limit",
    )
    parser.add_argument(
        "--stall-s",
        type=int,
        default=DEFAULT_STALL_S,
        help="seconds with no harness output and no CPU progress before the run is killed (0 disables)",
    )
    parser.add_argument(
        "--timeout", type=int, default=DEFAULT_TIMEOUT, help="per-request timeout"
    )
    args = parser.parse_args(argv)
    if args.stall_s < 0:
        parser.error("--stall-s must be non-negative")

    # Sender-side helper: no identity, no HOME, no network — it only hashes what the node will.
    if args.print_brief_digest:
        return print_brief_digest(args.print_brief_digest)

    if not (args.check or args.once or args.loop is not None or args.dry_run):
        parser.error(
            "one of --check, --once, --loop N is required (--dry-run plans a --once)"
        )
    if not args.home or not os.path.isdir(args.home):
        print(
            f"FAIL  home — {args.home or '(unset)'} is not a directory", file=sys.stderr
        )
        return 2
    if not 0 <= args.wait_seconds <= 120:
        print(
            "FAIL  wait_seconds — must be 0..120 (the bus answers 400 outside it)",
            file=sys.stderr,
        )
        return 2
    if args.loop is not None and args.loop < 1:
        print("FAIL  loop — must be at least 1", file=sys.stderr)
        return 2
    if args.workdir and not inside_clone(args.workdir, args.home):
        print(
            f"FAIL  workdir — {args.workdir} is not inside $HOME ({args.home}); this worker "
            f"never writes outside it",
            file=sys.stderr,
        )
        return 2

    ident = Identity(args.home, args)
    if args.check:
        return check(ident, args)
    if args.once or args.dry_run:
        return once(ident, args)

    worst = 0
    idle_polls = 0
    for index in range(args.loop):
        if index:
            delay = poll_delay(args.interval, idle_polls, cap=args.backoff_max)
            say(
                f"  ..    wait {delay:.1f}s before poll {index + 1}/{args.loop} "
                f"(base {args.interval}s, idle {idle_polls}, cap {args.backoff_max}s, "
                f"jitter {int(BACKOFF_JITTER * 100)}%)"
            )
            time.sleep(delay)
        say(f"--- poll {index + 1}/{args.loop} ---")
        worst = max(worst, once(ident, args))
        # Only a poll that found nothing widens the interval: a node that just executed work is on
        # a queue that has work for it, and backing off there would delay the next dispatch.
        idle_polls = 0 if POLL_OUTCOME["worked"] else idle_polls + 1
        if not os.path.exists(ident.key_path) or ident.error:
            break
    return worst


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
