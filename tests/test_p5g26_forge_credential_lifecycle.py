#!/usr/bin/env python3
"""Check the P5G-26 design artifact, not a deployed credential issuer or broker."""

import re
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHAPTER = ROOT / "docs/handbook/parts/I-system-arrangement.md"
HEADER = "#### 1.9.7b Forge credential least privilege lifecycle (P5G-26)"
PIN = "6d469deaed0d4c754d789ec20be26bc6eed74717"
# leg -> (github_scope, gitlab_scope, holder)
LEGS = {
    "clone/fetch": (
        "`contents:read`",
        "`read_repository`, Reporter (20)",
        "node runtime credential, read-only",
    ),
    "worker-branch push": (
        "`contents:write`",
        "`write_repository`, Developer (30)",
        "broker only",
    ),
    "protected-main publication": (
        "`contents:write` plus a protected-branch rule authorizing only the broker identity",
        "`write_repository`, Developer (30) plus the same broker-only rule",
        "broker only; force-push and bypass-admin disabled",
    ),
}
# case -> (exchange, provider_result probe substring, end_state, reissue)
CASES = {
    "enroll_verified": ("enrollment", "`cf.forge-trust.v1`", "ISSUABLE", "0"),
    "scope_excess_refused": (
        "scope",
        "refused before any provider call",
        "CAPABILITY_UNMAPPED",
        "0",
    ),
    "issue_equal_scope": ("issue", "equal to the requested leg scope", "active", "0"),
    "protected_rule_refused": (
        "issue",
        "broker-only protected-branch rule",
        "PROTECTED_REF_UNSUPPORTED",
        "0",
    ),
    "verify_allowed_and_denied": (
        "verification",
        "out-of-scope probe denied",
        "active",
        "0",
    ),
    "renew_overlap": ("renewal", "before old expiry", "active", "0"),
    "expiry_issuer_time": ("expiry", "trusted issuer clock", "expired", "0"),
    "revoke_confirmed": ("revocation", "revoked-or-404", "revoked", "0"),
    "mint_unknown_reconciled": ("issue", "`ISSUANCE_UNKNOWN`", "mint_unknown", "1"),
}
REFUSALS = {"CAPABILITY_UNMAPPED", "PROTECTED_REF_UNSUPPORTED"}
STATES = {"ISSUABLE", "active", "expired", "revoked", "mint_unknown"}
EXCHANGES = {
    "enrollment",
    "scope",
    "issue",
    "verification",
    "renewal",
    "expiry",
    "revocation",
}
SWEEP = (
    "missing=$(sed -n '/^#### 1\\.9\\.7b /,/^### 1\\.9\\.8 /p' docs/handbook/parts/I-system-arrangement.md "
    "| grep -oE '(docs|scripts|specs|tests)/[A-Za-z0-9_./-]+' | sort -u "
    '| while read -r p; do [ -e "$p" ] || echo "MISSING $p"; done); '
    'printf \'%s\\n\' "$missing"; test -z "$missing"'
)


def section_of(text):
    assert text.count(HEADER) == 1
    return text.split(HEADER, 1)[1].split("\n### ", 1)[0]


def validate(text):
    section = section_of(text)
    assert PIN in section
    assert "TARGET-UNIMPLEMENTED / UNVERIFIED" in section
    for label in (
        "Actor",
        "Data shape",
        "Ordering",
        "Failure behavior",
        "Recovery rule",
    ):
        hits = re.findall(rf"^{re.escape(label)}: .+", section, re.MULTILINE)
        assert len(hits) == 1, label
    for token in (
        "X-GitHub-Api-Version: 2022-11-28",
        "forge write tokens never reach a Bunker",
        "never a blind second mint",
        "never resurrects a recorded-revoked credential",
        "`mint_intent`, `mint_unknown`, `staged`, `active`, `revoke_pending`, `revoked`",
        "PROVIDER_MODE_UNSUPPORTED",
        "CAPABILITY_UNMAPPED",
        "PROTECTED_REF_UNSUPPORTED",
        "PROVIDER_CAPABILITY_UNSUPPORTED",
        "cf.forge-mapping.v1",
        "cf.forge-credential-result.v1",
        "tests/test_p5g26_forge_credential_lifecycle.py",
    ):
        assert token in section, token
    legs = {}
    cases = {}
    for line in section.splitlines():
        if not line.startswith("| "):
            continue
        cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
        if cells[0] in LEGS:
            assert len(cells) == 4 and cells[0] not in legs, cells
            legs[cells[0]] = cells
        if cells[0] in CASES:
            assert len(cells) == 5 and cells[0] not in cases, cells
            cases[cells[0]] = cells
    assert set(legs) == set(LEGS), "missing leg scope row"
    for name, (github, gitlab, holder) in LEGS.items():
        row = legs[name]
        assert row[1] == github and row[2] == gitlab and row[3] == holder, name
    assert set(cases) == set(CASES), "missing lifecycle vector"
    for name, (exchange, probe, end_state, reissue) in CASES.items():
        row = cases[name]
        assert row[1] == exchange, name
        assert probe in row[2], name
        assert row[3] == end_state and row[4] == reissue, name
        # End state is either a refusal code or an M7 S16 lifecycle state.
        assert end_state in REFUSALS | STATES, name
        # A refusal never carries a reissue bit; only a reconciled mint_unknown may reissue.
        assert reissue == ("1" if name == "mint_unknown_reconciled" else "0"), name
    # Every one of the seven exchanges is independently checkable as a row.
    assert {row[1] for row in cases.values()} == EXCHANGES


class ForgeCredentialLifecycleContractTest(unittest.TestCase):
    def test_vectors_and_negative_controls(self):
        text = CHAPTER.read_text(encoding="utf-8")
        validate(text)
        for old, new in (
            # A reconciled mint_unknown is the only reissuable outcome.
            (
                "| mint_unknown_reconciled | issue | lost provider response, classified `ISSUANCE_UNKNOWN` | mint_unknown | 1 |",
                "| mint_unknown_reconciled | issue | lost provider response, classified `ISSUANCE_UNKNOWN` | active | 1 |",
            ),
            # Verification must prove a denied out-of-scope probe, not an allowed one.
            (
                "| verify_allowed_and_denied | verification | allowed-operation probe passes; out-of-scope probe denied | active | 0 |",
                "| verify_allowed_and_denied | verification | allowed-operation probe passes; out-of-scope probe allowed | active | 0 |",
            ),
            # Write scope stays broker-side; weakening the rule breaks the contract.
            (
                "forge write tokens never reach a Bunker",
                "forge write tokens always reach a Bunker",
            ),
            # A lost response is reconciled, never blindly re-minted.
            (
                "never a blind second mint",
                "always a blind second mint",
            ),
            # Restore never brings a revoked credential back.
            (
                "never resurrects a recorded-revoked credential",
                "always resurrects a recorded-revoked credential",
            ),
            # The protected-main leg keeps force-push disabled.
            (
                "broker only; force-push and bypass-admin disabled",
                "broker only; force-push and bypass-admin enabled",
            ),
            # Scoped labels appear exactly once inside the section.
            (
                "Actor: The controller-side issuer",
                "Actor: duplicate\nActor: The controller-side issuer",
            ),
        ):
            with self.subTest(old=old):
                self.assertIn(old, text)
                with self.assertRaises(AssertionError):
                    validate(text.replace(old, new))

    def test_section_paths_exist_and_sweep_exits_zero(self):
        text = CHAPTER.read_text(encoding="utf-8")
        section = section_of(text)
        paths = set(
            re.findall(r"(?:docs|scripts|specs|tests)/[A-Za-z0-9_./-]+", section)
        )
        self.assertTrue(paths)
        self.assertEqual([], sorted(p for p in paths if not (ROOT / p).exists()))
        result = subprocess.run(
            ["bash", "-c", SWEEP],
            cwd=ROOT,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)
        self.assertNotIn("MISSING", result.stdout)

    def test_source_pin_covers_pinned_paths(self):
        for path in (
            "docs/handbook/parts/I-system-arrangement.md",
            "docs/handbook/parts/II-flows.md",
            "docs/handbook/chapters/M7-github.md",
            "docs/handbook/parts/V-settings.md",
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
