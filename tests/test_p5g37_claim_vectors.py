#!/usr/bin/env python3
"""Check the board group-claim vector's bytes and its conflict/repair cases."""

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def canonical(value):
    # The fixture contains only ASCII strings, integers, booleans and null;
    # for this subset these bytes agree with RFC 8785.
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def digest(value):
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def check(vectors):
    v = {item["id"]: item for item in vectors}
    group = v["CV-04-D"]
    request = json.loads(group["canonical_json"])
    assert canonical(request) == group["canonical_json"]
    assert digest(group["canonical_json"]) == group["canonical_sha256"]
    marker = group["expected_marker"]
    assert marker["schema_version"] == "board-transaction.v1"
    assert marker["operation_id"] == request["operation_id"]
    assert set(marker) == {
        "schema_version",
        "operation_id",
        "project_id",
        "board_id",
        "transition",
        "claim_group_id",
        "group_claim",
        "wave_plan_digest",
        "tasks_digest",
        "events_digest",
    }
    assert group["jsonl_header"] == {
        "schema_version": "cf.board.v1",
        "kind": "header",
        "project_id": request["project_id"],
        "board_id": request["board_id"],
    }
    assert (
        len(request["claims"])
        == len(marker["group_claim"])
        == len(group["expected_rows"])
        == len(group["expected_events"])
        == 3
    )
    for precondition, member, row, event in zip(
        request["claims"],
        marker["group_claim"],
        group["expected_rows"],
        group["expected_events"],
    ):
        assert (
            precondition["task_id"]
            == member["task_id"]
            == row["id"]
            == event["subject_id"]
        )
        assert row["revision"] == member["new_revision"] == event["new_revision"]
        assert row["claim"]["claim_id"] == member["claim_id"]
        assert row["claim"]["claim_generation"] == member["claim_generation"]
        assert digest(canonical(row)) == member["row_digest"] == event["row_digest"]
        assert digest(canonical(event)) == member["event_digest"]
    for suffix, field in (("rows", "tasks_digest"), ("events", "events_digest")):
        objects = (
            [group["jsonl_header"]]
            + group["prior_" + suffix]
            + group["expected_" + suffix]
        )
        assert (
            digest("".join(canonical(obj) + "\n" for obj in objects)) == marker[field]
        )
    assert (
        digest(canonical(group["wave_plan_digest_input"])) == marker["wave_plan_digest"]
    )
    assert group["expected_readback"]["members"] == marker["group_claim"]
    for vid, index in (("CV-04-B", 0), ("CV-04-E", 1)):
        case = v[vid]
        assert case["base"] == "CV-04-D" and case["base_field"] == "canonical_json"
        assert case["mutate"] == {f"/claims/{index}/expected_revision": 0}
        assert request["claims"][index]["expected_revision"] == 1
        assert case["expected"]["error"] == "CLAIM_CONFLICT"
        assert case["expected"]["native_start"] is False
    repair = v["CV-04-G"]
    assert repair["base"] == "CV-04-D"
    assert repair["expected_before_repair"]["error"] == "PARTIAL_WRITE"
    assert repair["expected_before_repair"]["journal"] == "REPAIR_REQUIRED"
    assert repair["expected_before_repair"]["read_status"] == "UNAVAILABLE"
    assert repair["expected_after_repair"]["claimed"] == []
    assert repair["expected_after_repair"]["native_start"] is False


if __name__ == "__main__":
    document = json.loads((ROOT / "docs/handbook/contract-vectors.json").read_text())
    check(document["vectors"])
    print("P5G-37 claim vectors: PASS")
