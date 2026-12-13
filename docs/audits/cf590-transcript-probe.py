import importlib.util
from pathlib import Path

root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "node_bus_worker", root / "scripts/node-bus-worker.py"
)
worker = importlib.util.module_from_spec(spec)
spec.loader.exec_module(worker)
for name, digest, audience, expected in [
    ("unbound", "", "", 3),
    ("unbound-audience", "", "recipient", 3),
    ("body-bound", "abc", "", 4),
    ("body-audience", "abc", "recipient", 5),
]:
    value = worker.transcript("POST", "/inbox", "123", digest, audience).decode()
    assert len(value.splitlines()) == expected, (name, value)
    assert ("audience:recipient" in value) == (bool(digest) and bool(audience))
    print(
        f"{name}: {len(value.splitlines())} lines; audience={'audience:recipient' in value}"
    )
print("PASS: actual worker transcript forms")
