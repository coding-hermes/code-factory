#!/usr/bin/env python3
"""Canonical code-factory admission cadence and bounded failure backoff policy.

The scheduler DB and fleet.toml are projections of this module's policy.  Keep
this file free of host-specific paths so it can be imported by provisioning
scripts and exercised in hermetic tests.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass
import re
from typing import Mapping, Sequence

PRIMARY_CADENCE_S = 1800
FAILURE_BACKOFF_BASE_S = 300
FAILURE_BACKOFF_MAX_S = 1800

# These are role policy values, not copies of a live DB.  A role's cadence is
# also its default floor; its ceiling is the maximum safe cooldown pin.
ROLE_POLICY: Mapping[str, tuple[int, int]] = {
    "primary": (PRIMARY_CADENCE_S, PRIMARY_CADENCE_S),
    "qa": (43200, 345600),
    "pm": (86400, 691200),
    "sync": (21600, 172800),
    "dogfood": (259200, 2073600),
    "releng": (86400, 691200),
    "docs": (604800, 4838400),
    "readme": (604800, 4838400),
    "perf": (604800, 4838400),
    "review": (604800, 4838400),
    "duckbrain": (21600, 172800),
}

_ROLE_SUFFIXES = tuple(sorted(ROLE_POLICY, key=len, reverse=True))
_LANE_RE = re.compile(r"^code-factory(?:-[a-z0-9]+)*$")


class CooldownPolicyError(ValueError):
    """A malformed or unsafe lane policy input."""


def role_for_lane(name: str) -> str:
    """Return the policy role for a code-factory lane or refuse it."""
    if not isinstance(name, str) or not _LANE_RE.fullmatch(name):
        raise CooldownPolicyError(f"unsafe code-factory lane name: {name!r}")
    if name == "code-factory":
        return "primary"
    suffix = name.removeprefix("code-factory-").split("-")
    for candidate in _ROLE_SUFFIXES:
        if candidate in suffix:
            return candidate
    raise CooldownPolicyError(f"no cooldown role for lane: {name}")


def policy_for_lane(name: str) -> dict[str, int | str]:
    role = role_for_lane(name)
    cadence_s, ceiling_s = ROLE_POLICY[role]
    return {
        "name": name,
        "role": role,
        "cadence_s": cadence_s,
        "floor_s": cadence_s,
        "ceiling_s": ceiling_s,
    }


def ceiling_for_lane(name: str) -> int:
    return int(policy_for_lane(name)["ceiling_s"])


def validate_pin(name: str, pin_s: int | None, reason: str | None = None) -> None:
    """Reject invalid pins and unexplained values above the role ceiling."""
    if pin_s is None:
        return
    if type(pin_s) is not int or pin_s < 0:
        raise CooldownPolicyError(f"invalid cooldown_pin_s for {name}: {pin_s!r}")
    ceiling = ceiling_for_lane(name)
    if pin_s > ceiling and not (isinstance(reason, str) and reason.strip()):
        raise CooldownPolicyError(
            f"cooldown_pin_s {pin_s} exceeds {name} role ceiling {ceiling} without a reason"
        )


def bounded_failure_delay(failures: int) -> int:
    """Return exponential failure delay, capped at the recovery bound."""
    if type(failures) is not int or failures < 0:
        raise CooldownPolicyError(f"invalid consecutive failure count: {failures!r}")
    if failures == 0:
        return 0
    return min(FAILURE_BACKOFF_MAX_S, FAILURE_BACKOFF_BASE_S * (2 ** (failures - 1)))


# One incident may contain retries for at most an hour from its first failure.
INCIDENT_SPAN_S = 3600


@dataclass(frozen=True)
class WindowDecision:
    attempts: int
    failures: int
    incidents: int
    dominant_error: str | None
    dominant_share: float  # fraction of all attempts, including successes
    raw_failure_rate: float
    incident_rate: float
    disable: bool
    single_cause_burst: bool

    @property
    def event(self) -> str:
        action = "auto-disable" if self.disable else "failure-window"
        return (
            f"{action}: dominant_error={self.dominant_error!r} "
            f"share={self.dominant_share:.4f} "
            f"incidents={self.incidents}/{self.attempts}"
        )


def classify_failure_window(
    attempts: Sequence[tuple[int, str | None]],
    threshold: float,
) -> WindowDecision:
    """Classify a caller-supplied window; None means success, strings are classes.

    Timestamps are seconds. Same-class retries within an hour of the first
    failure form one incident; after that they form a new incident. The caller
    owns window selection and must provide stable, nonempty error class strings.
    Threshold comparison is inclusive and rates use all attempts as denominator.
    """
    if (
        isinstance(threshold, bool)
        or not isinstance(threshold, (int, float))
        or not 0 < threshold <= 1
    ):
        raise CooldownPolicyError(f"invalid failure threshold: {threshold!r}")
    for timestamp, error in attempts:
        if type(timestamp) is not int or timestamp < 0:
            raise CooldownPolicyError(f"invalid attempt timestamp: {timestamp!r}")
        if error is not None and (not isinstance(error, str) or not error.strip()):
            raise CooldownPolicyError(f"invalid error class: {error!r}")
    ordered = sorted(attempts, key=lambda item: item[0])
    counts = Counter(error for _, error in ordered if error is not None)
    starts: dict[str, int] = {}
    incidents = 0
    for timestamp, error in ordered:
        if error is not None and (
            error not in starts or timestamp - starts[error] > INCIDENT_SPAN_S
        ):
            incidents += 1
            starts[error] = timestamp
    total = len(ordered)
    failures = sum(counts.values())
    dominant = (
        min(counts, key=lambda error: (-counts[error], error)) if counts else None
    )
    share = counts[dominant] / total if dominant is not None else 0.0
    raw_rate = failures / total if total else 0.0
    incident_rate = incidents / total if total else 0.0
    burst = bool(total and raw_rate >= threshold and incidents == 1 and failures > 1)
    return WindowDecision(
        total,
        failures,
        incidents,
        dominant,
        share,
        raw_rate,
        incident_rate,
        bool(total and incident_rate >= threshold),
        burst,
    )


@dataclass
class FailureBackoff:
    """Small state machine used by admission callers to pace repeated failures.

    Clearing the cause resets the failure state and makes the lane eligible at
    the clear timestamp. Thus a stale failure state cannot keep a lane blocked.
    """

    consecutive_failures: int = 0
    blocked_until_s: int = 0
    cause_cleared_at_s: int | None = None

    def assess_window(
        self,
        attempts: Sequence[tuple[int, str | None]],
        threshold: float,
        now_s: int,
    ) -> WindowDecision:
        """Apply the window decision to this local admission backoff.

        The external daemon must persist and enforce its own disable state.
        """
        if type(now_s) is not int or now_s < 0:
            raise CooldownPolicyError(f"invalid assessment timestamp: {now_s!r}")
        decision = classify_failure_window(attempts, threshold)
        if decision.disable or decision.single_cause_burst:
            self.record_failure(now_s)
        return decision

    def record_failure(self, now_s: int) -> int:
        if type(now_s) is not int or now_s < 0:
            raise CooldownPolicyError(f"invalid failure timestamp: {now_s!r}")
        self.consecutive_failures += 1
        self.cause_cleared_at_s = None
        self.blocked_until_s = now_s + bounded_failure_delay(self.consecutive_failures)
        return self.blocked_until_s

    def clear_cause(self, now_s: int) -> int:
        if type(now_s) is not int or now_s < 0:
            raise CooldownPolicyError(f"invalid clear timestamp: {now_s!r}")
        self.cause_cleared_at_s = now_s
        self.consecutive_failures = 0
        self.blocked_until_s = now_s
        return self.eligible_at_s

    @property
    def eligible_at_s(self) -> int:
        return self.blocked_until_s

    def eligible(self, now_s: int) -> bool:
        if type(now_s) is not int or now_s < 0:
            raise CooldownPolicyError(f"invalid eligibility timestamp: {now_s!r}")
        return now_s >= self.eligible_at_s
