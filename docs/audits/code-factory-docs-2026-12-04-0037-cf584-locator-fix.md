# CF-584 — handbook unit 14: three stale D-1 shim locators corrected

## Largest false claim made by last week's commits

`43e5fe40` (CF-325, 2026-12-02) shifted the back-compat shim in `scripts/github-app-token.py` from the old `:763-773` span to the live `:768-776` span. Five citations in `docs/handbook/appendices/units/14-scripts-github-app-token-py.md` still pointed at the old span, which is now the subparser block.

## Claims corrected

| File | Line | Old citation | New citation | Code path that proves it |
|---|---|---|---|---|
| `docs/handbook/appendices/units/14-scripts-github-app-token-py.md` | 41 | `[scripts/github-app-token.py:763-773]` | `[scripts/github-app-token.py:768-776]` | `sed -n '768,776p' scripts/github-app-token.py` shows the shim that drops the consumed flag |
| `docs/handbook/appendices/units/14-scripts-github-app-token-py.md` | 85 | `[scripts/github-app-token.py:763-773]` | `[scripts/github-app-token.py:768-776]` | same as above |
| `docs/handbook/appendices/units/14-scripts-github-app-token-py.md` | 371 | `[scripts/github-app-token.py:763-773]` | `[scripts/github-app-token.py:768-776]` | same as above |
| `docs/handbook/appendices/units/14-scripts-github-app-token-py.md` | 526 | `[scripts/github-app-token.py:763-773]` | `[scripts/github-app-token.py:768-776]` | same as above |
| `docs/handbook/appendices/units/14-scripts-github-app-token-py.md` | 590 | `[scripts/github-app-token.py:763-773]` | `[scripts/github-app-token.py:768-776]` | same as above |

## Claims I could not verify

None. Every corrected citation was verified by reading the live code at the cited span.

## Verification commands

```bash
cd /home/kara/code-factory
# 1. Master doc check — unit 14 passes
python3 scripts/master_doc_check.py --repo . --only 14- --strict
# output: VERIFIED ok, MASTER-DOC: PASS

# 2. Live code path — shim at :768-776
sed -n '768,776p' scripts/github-app-token.py
# output:
#     elif "--jwt" in argv:
#         argv = ["jwt"] + [a for a in argv if a != "--jwt"]
#     elif "--out" in argv or "--if-older" in argv:
#         argv = ["token"] + argv
#     else:
#         argv = ["check"] + [a for a in argv if a != "--check"]
#
#     args = parser.parse_args(argv)
```

## Board row

Filed as CF-584 (depends on CF-580). The five corrected locators are a subset of the ~180 stale locators tracked by CF-581 (full re-derivation owed).

ch:trace row=CF-584 spec=docs/handbook/appendices/units/14-scripts-github-app-token-py.md wave=none:serial-tick test=none:doc-audit-no-arm doc=docs/handbook/appendices/units/14-scripts-github-app-token-py.md prompt=none:ephemeral-brief evidence=docs/audits/code-factory-docs-2026-12-04-0037-cf584-locator-fix.md witness=path@origin:scripts/github-app-token.py:768-776 verdict=none:doc-edit commit=none:open memory=/code-factory/tick/docs/2026-12-04-0037
