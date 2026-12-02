#!/usr/bin/env python3
"""master_doc_check.py — the gate between "a model wrote a section" and "the section is true".

Run it before committing any master-document change, and run it in the quorum brief as the shared
checklist. It refuses a document that lost structure, cites a line that does not exist, claims
VERIFIED without locators, states a fact that is not in the ledger, or cites a FACT-nn whose claim
shares nothing with the sentence citing it.

  python3 scripts/master_doc_check.py                        # resolve the root, check every module
  python3 scripts/master_doc_check.py docs/master            # explicit root
  python3 scripts/master_doc_check.py --only 09- --strict

Exit 0 = pass, 1 = at least one error (or a warning under --strict, or a root that holds no
module), 2 = no master-document root exists at all.

CF-311: existence was never correspondence. A draft cited FACT-09/FACT-10 while the real anchors
were one line down, and citing the wrong fact still passed, because the only question the gate asked
was "is this id in the ledger?". It now also asks "is this sentence about that fact?" — a content-word
overlap between the citing sentence (widened to its paragraph when the sentence alone shares nothing,
because a wrapped bullet borrows its subject from the line above) and the ledger's claim text — and
validates the optional `anchor` column when a row carries one.
"""

import argparse
import os
import pathlib
import re
import sys

# The eight headings the skeleton actually ships. The first version of this list was invented, so
# every document failed for the wrong reason — a template that teaches a shape the gate rejects is a
# defect (coding-hermes-nasa-spec, pitfalls). Derive this from the template, never from the method.
REQUIRED_SECTIONS = [
    "Purpose and why it matters",
    "Dependencies and library contracts",
    "Verification",
    "Metrics emitted",
    "Log lines it can generate",
    "Failure modes",
    "Environment and settings it reads",
    "Evidence of record",
]

# The leading lookbehind must allow a DOT: `.coding-hermes/board/tasks.jsonl:7` is a real
# locator, and a \b before the character class silently dropped the dot and reported a
# missing file — a checker bug that failed a correct document.
LOCATOR = re.compile(
    r"(?<![\w/.-])([\w./-]*\.(?:py|sh|md|go|yaml|yml|jsonl|json|toml)):(\d+)"
)
FACT_REF = re.compile(r"\bfact:\s*(FACT-\d+)\b")
STATUS = re.compile(
    r"\|\s*Status\s*\|\s*\*\*(VERIFIED|UNVERIFIED|FAILING|RED)[^*]*\*\*"
)

# --- CF-311: correspondence, not existence ------------------------------------------------------
# The correspondence test is a content-word overlap, and it has to be mechanical: a writer must be
# able to predict the verdict from the ledger text alone, and no model may sit inside the gate. So
# the token rule is one line each — lowercase, drop stopwords and anything shorter than four
# characters, collapse the plural/verb suffix (`close`/`closes`/`closed` -> `clos`) so two spellings
# of the same word still count as the same word, and then compare stems by prefix.
WORD = re.compile(r"[A-Za-z][A-Za-z0-9]*")
STOPWORDS = frozenset(
    """about above after again against all also and another any are because been before being
    below between both but can could did does doing down during each either else even ever every
    fact facts for from further had has have having here hers him his how however into itself just
    like made make many more most much must never only other our ours out over own same shall she
    should since some such than that the their theirs them then there these they this those
    through too under until upon very was were what when where which while who whom why will with
    within without would you your yours""".split()
)
# A ledger row's optional `anchor` cell: one `path:line` locator, or several separated by `;`.
ANCHOR_SPLIT = re.compile(r"[;,]")


def content_tokens(text):
    """The content words of a sentence or a claim: the vocabulary the overlap test compares.

    Deliberately blunt (no NLP, no fuzzy match): a shared stem is the whole test. Suffixes are
    stripped in longest-first order and a trailing `e` goes too, so `close`/`closes`/`closed` and
    `measure`/`measured` collapse together; nothing is expanded, so the check can only under-match,
    never invent a match.
    """
    out = set()
    for raw in WORD.findall(text):
        t = raw.lower()
        if len(t) < 4 or t in STOPWORDS:
            continue
        for suf in ("ing", "ies", "ed", "es", "s"):
            if t.endswith(suf) and len(t) - len(suf) >= 3:
                t = t[: -len(suf)] + ("y" if suf == "ies" else "")
                break
        if t.endswith("e") and len(t) > 3:
            t = t[:-1]
        out.add(t)
    return out


def shared_token(left, right):
    """True when two token sets name the same word, allowing an inflection to differ.

    Equality is not enough on its own: `close`/`closes`/`closure` stem to `clos` and `closur`, and a
    document that writes "the closure law" is talking about the fact whose claim says "a row closes
    only with…". So a four-character-or-longer prefix of the other counts as the same word. This can
    only turn a FALSE REFUSAL into a pass — it never matches two unrelated words of that length.
    """
    for a in left:
        for b in right:
            if a == b:
                return True
            shorter, longer = (a, b) if len(a) <= len(b) else (b, a)
            if len(shorter) >= 4 and longer.startswith(shorter):
                return True
    return False


def resolve_locator(repo, fname):
    """The file a bare locator names, or None. Shared by file:line citations and ledger anchors."""
    base = pathlib.Path(fname).name
    cand = [
        repo / fname,
        repo / "specs" / base,
        repo / "docs" / base,
        repo / "scripts" / base,
        pathlib.Path(fname),
    ]
    return next((c for c in cand if c.is_file()), None)


def citing_sentence(text, start, end):
    """The sentence (or table row) holding a citation: the claim the citation is standing on.

    Table rows are the common case in this document set and a row is one sentence for this purpose,
    so all of its cells are the context. Prose is cut at a blank line, at the paragraph's sentence
    boundary before the citation, and at the one after it.
    """
    ls = text.rfind("\n", 0, start) + 1
    le = text.find("\n", end)
    if le < 0:
        le = len(text)
    if text[ls:le].lstrip().startswith("|"):
        return " ".join(c.strip() for c in text[ls:le].strip().strip("|").split("|"))
    # prose: back up to the previous sentence end on this line, forward to the next one
    head = text[ls:start]
    cut = max(head.rfind(". "), head.rfind("; "), head.rfind(" — "))
    if cut >= 0:
        ls = ls + cut + 1
    tail = text[end:le]
    cut = tail.find(". ")
    if cut >= 0:
        le = end + cut
    return text[ls:le]


def citing_paragraph(text, start):
    """The blank-line-delimited block holding the citation — one wrapped bullet or one paragraph."""
    ls = text.rfind("\n\n", 0, start) + 2
    le = text.find("\n\n", start)
    if le < 0:
        le = len(text)
    return text[ls:le]


def status_row_spans(text):
    """The `| Status |` row of each module's field table.

    That row is a manifest of the citations the module makes — it is where rule 3 counts its three
    locators and its FACT-nn — not itself a claim about what the module stands on. So it is checked
    as a manifest (may it name a fact nothing here stands on?) instead of as a sentence.
    """
    return [
        (m.start(), m.end()) for m in re.finditer(r"^\|\s*Status\s*\|.*$", text, re.M)
    ]


# Where the module set lives, relative to --repo, in discovery order. docs/master is the layout
# MASTER-DOC-SCHEMA.md was written for; the Apollo re-arrange moved the modules under
# docs/handbook, and the gate went on reading the old directory. A root that does not exist yields
# an empty glob, and an empty glob used to print PASS; a gate that cannot fail. CF_MASTER_DIR is
# the same override master_doc_fill.py reads, so one variable moves both halves of the pipeline.
DEFAULT_ROOTS = ("docs/master", "docs/handbook/appendices/units")


def resolve_root(explicit, repo):
    """Return (root, tried). root is None when no candidate is an existing directory.

    An explicit positional root wins outright: an explicit caller named one directory and gets it,
    and if that directory is absent it is a named failure rather than a silent empty run. With no
    positional argument the candidates are CF_MASTER_DIR (when set and non-empty), then the two
    shipped layouts; the first one that is an existing directory wins.
    """
    if explicit is not None:
        path = pathlib.Path(explicit)
        return (path if path.is_dir() else None), [path]
    tried = []
    from_env = os.environ.get("CF_MASTER_DIR", "").strip()
    if from_env:
        tried.append(pathlib.Path(from_env))
    tried.extend(repo / rel for rel in DEFAULT_ROOTS)
    for cand in tried:
        if cand.is_dir():
            return cand, tried
    return None, tried


def _cells(line):
    """The cells of one markdown table row, split on unescaped pipes."""
    return [c.strip() for c in re.split(r"(?<!\\)\|", line.strip().strip("|"))]


def facts_ledger(root: pathlib.Path):
    """FACT-nn -> {"claim": text, "anchor": raw cell}, from _facts.md.

    A document may only cite facts that exist, and (CF-311) the claim text is what the citing
    sentence must be about. Columns are read from the header row instead of fixed positions, so the
    ledger can carry the optional `anchor` column without displacing `claim`; a row that predates the
    column simply has no anchor. The original five-column shape is the fallback for a ledger written
    without a header.
    """
    p = root / "_facts.md"
    out = {}
    if not p.is_file():
        return out
    cols = ["id", "claim", "how measured", "measured at", "confidence"]
    for line in p.read_text(encoding="utf-8").splitlines():
        if not line.lstrip().startswith("|"):
            continue
        cells = _cells(line)
        if cells and cells[0].lower() == "id":
            cols = [c.lower() for c in cells]
            continue
        if not cells or not re.match(r"FACT-\d+$", cells[0]):
            continue
        row = dict(zip(cols, cells))
        out[cells[0]] = {
            "claim": (row.get("claim") or "").strip(),
            "anchor": (row.get("anchor") or "").strip(),
            "anchor_ok": False,
        }
    return out


def anchor_errors(facts: dict, repo: pathlib.Path):
    """CF-311: every present `anchor` cell must resolve to a line that exists.

    The column is optional — a row without one is left exactly as it was — but a present anchor is a
    claim about where the fact was measured, and a claim the gate never reads is the defect this row
    is about. Anchors resolve through the same search a `file:line` locator uses, so the two cannot
    disagree about whether a path exists. Sets `anchor_ok` on each row: an accepted citation of a
    fact whose claim shares no word with its sentence is only legal when that flag is true.
    """
    errs = []
    for fid in sorted(facts):
        # The cell is markdown, so a writer will normally write it as `path:line` in code ticks;
        # the ticks are formatting, not part of the anchor.
        raw = facts[fid]["anchor"].replace("`", "").strip()
        if not raw or raw.lower() in ("-", "—", "n/a", "none"):
            continue
        ok = True
        for piece in (p.strip() for p in ANCHOR_SPLIT.split(raw)):
            if not piece:
                continue
            fname, _, line = piece.rpartition(":")
            if not fname or not line.isdigit():
                errs.append("%s anchor is not path:line: %s" % (fid, piece))
                ok = False
                continue
            f = resolve_locator(repo, fname)
            if f is None:
                errs.append("%s anchor names no file: %s" % (fid, piece))
                ok = False
                continue
            try:
                n = sum(1 for _ in f.open("r", encoding="utf-8", errors="replace"))
            except OSError:
                errs.append("%s anchor file unreadable: %s" % (fid, piece))
                ok = False
                continue
            if int(line) < 1 or int(line) > n:
                errs.append(
                    "%s anchor past EOF: %s (file has %d lines)" % (fid, piece, n)
                )
                ok = False
        facts[fid]["anchor_ok"] = ok
    return errs


def check(path: pathlib.Path, repo: pathlib.Path, facts: dict):
    text = path.read_text(encoding="utf-8")
    errs, warns = [], []

    # 1. structure: every required section present, in order-independent form
    h2 = [
        m.group(1).strip() for m in re.finditer(r"^##\s+(?:\d+\.\s*)?(.+)$", text, re.M)
    ]
    for want in REQUIRED_SECTIONS:
        if not any(want.lower() in h.lower() for h in h2):
            errs.append("missing section: %s" % want)

    # 2. locators: every file:line must exist and the line must be inside the file
    locs = LOCATOR.findall(text)
    for fname, line in locs:
        f = resolve_locator(repo, fname)
        if f is None:
            errs.append("locator names no file: %s:%s" % (fname, line))
            continue
        try:
            n = sum(1 for _ in f.open("r", encoding="utf-8", errors="replace"))
        except OSError:
            errs.append("locator file unreadable: %s" % fname)
            continue
        if int(line) > n:
            errs.append(
                "locator past EOF: %s:%s (file has %d lines)" % (fname, line, n)
            )

    # 3. VERIFIED is earned: it needs locators and every cited fact must exist
    m = STATUS.search(text)
    status = m.group(1) if m else "RED"
    if status == "VERIFIED":
        if len(locs) < 3:
            errs.append("VERIFIED with %d locator(s) — needs at least 3" % len(locs))
        cited = set(FACT_REF.findall(text))
        missing = sorted(c for c in cited if c not in facts)
        if missing:
            errs.append("cites unknown fact(s): %s" % ", ".join(missing))
        if not cited:
            errs.append("VERIFIED without citing a single FACT-nn from _facts.md")

    # 3b. CF-311: every citation is a correspondence claim, not just a name.
    # Existence (rule 3) says FACT-09 is in the ledger; it never said the sentence stands on FACT-09.
    # A wrong id therefore anchored silently, and a draft that cited FACT-09/FACT-10 one line off its
    # real anchors read as VERIFIED. So each citation's own sentence must share at least one content
    # word with the ledger's claim text. Two widenings, both counted and both deterministic: a wrapped
    # bullet may borrow the term from its paragraph, and a row carrying a validated `anchor` in the
    # ledger is accepted on that anchor. Everything else is refused, naming the citation.
    spans = status_row_spans(text)
    borrowed = anchored = 0

    # The Status row is a manifest, so it is graded against the body: it may name only facts that
    # some sentence of this module actually stands on.
    body_ok = set()
    for m in FACT_REF.finditer(text):
        row = facts.get(m.group(1))
        if row is None or any(s <= m.start() < e for s, e in spans):
            continue
        if shared_token(
            content_tokens(row["claim"]),
            content_tokens(citing_sentence(text, m.start(), m.end())),
        ):
            body_ok.add(m.group(1))

    for m in FACT_REF.finditer(text):
        fid = m.group(1)
        row = facts.get(fid)
        if row is None:
            continue  # unknown ids are rule 3's finding, and only under VERIFIED
        claim_tokens = content_tokens(row["claim"])
        line_no = text.count("\n", 0, m.start()) + 1
        if shared_token(
            claim_tokens, content_tokens(citing_sentence(text, m.start(), m.end()))
        ):
            continue
        if any(s <= m.start() < e for s, e in spans):
            if fid in body_ok:
                continue
            errs.append(
                "the Status row cites %s (line %d) but no sentence in this module stands on it"
                % (fid, line_no)
            )
            continue
        if shared_token(
            claim_tokens, content_tokens(citing_paragraph(text, m.start()))
        ):
            borrowed += 1
            continue
        if row["anchor_ok"]:
            anchored += 1
            continue
        errs.append(
            "fact: %s (line %d) does not match the ledger claim (no shared content word): "
            '"%s..." — cite the fact this sentence stands on, or anchor %s in _facts.md'
            % (fid, line_no, row["claim"][:70], fid)
        )

    # 4. the field contract's hard rule: an empty required field is the finding, not a blank
    for heading in ("Failure modes", "Metrics emitted", "Log lines"):
        block = re.search(
            r"^##\s+(?:\d+\.\s*)?%s.*?(?=^##\s|\Z)" % re.escape(heading),
            text,
            re.M | re.S,
        )
        if block:
            body = re.sub(r"^##.*$", "", block.group(0), flags=re.M).strip()
            if len(body) < 40:
                warns.append("field looks empty: %s" % heading)

    # 5. placeholders are findings
    for token in ("UNKNOWN", "TODO", "TBD"):
        if token in text and status == "VERIFIED":
            errs.append("%s in a VERIFIED document" % token)

    return status, errs, warns, borrowed, anchored


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument(
        "root",
        nargs="?",
        default=None,
        help="module root; omitted = resolve CF_MASTER_DIR, docs/master, "
        "docs/handbook/appendices/units under --repo",
    )
    ap.add_argument("--repo", default=".")
    ap.add_argument("--only", default="")
    ap.add_argument("--strict", action="store_true")
    a = ap.parse_args()
    repo = pathlib.Path(a.repo).resolve()
    root, tried = resolve_root(a.root, repo)
    if root is None:
        # Nothing to check is not a pass. Name every candidate that was tried, so a reader can see
        # which directory the gate looked for instead of wondering why the summary was empty.
        for cand in tried:
            print("   FAIL  no master doc root at %s" % cand)
        print("MASTER-DOC: FAIL")
        return 2
    print("root: %s" % root.resolve())
    facts = facts_ledger(root)
    # CF-311: ledger anchors are read before the modules, once, so a broken anchor is one finding
    # against _facts.md rather than the same finding repeated on every module that cites the fact.
    anchor_failures = anchor_errors(facts, repo)
    only = tuple(x.strip() for x in a.only.split(",") if x.strip())

    found = [
        f
        for f in sorted(root.glob("[0-9][0-9]-*.md"))
        if not f.name.startswith("00-INDEX")
    ]
    # An empty selection is a named failure, not a silent pass. The summary still prints, with
    # zero modules in it, so the reader sees both the count and the reason it is zero.
    vacuous = None
    files = found
    if not found:
        vacuous = (
            "   FAIL  no module files (NN-*.md) in the resolved root: %s"
            % root.resolve()
        )
    elif only:
        files = [f for f in found if f.name.startswith(only)]
        if not files:
            vacuous = "   FAIL  --only %s selected none of the %d module(s) in %s" % (
                a.only,
                len(found),
                root.resolve(),
            )
    if vacuous:
        print(vacuous)
    total_err = total_warn = 0
    verified = 0
    computed = {}
    borrowed = anchored = 0
    for e in anchor_failures:
        total_err += 1
        print("   FAIL  _facts.md %s" % e)
    for f in files:
        status, errs, warns, br, an = check(f, repo, facts)
        borrowed += br
        anchored += an
        computed[f.name] = status
        verified += status == "VERIFIED"
        total_err += len(errs)
        total_warn += len(warns)
        if errs or warns:
            print(
                "%-46s %-10s %d error(s) %d warning(s)"
                % (f.name, status, len(errs), len(warns))
            )
            for e in errs:
                print("   FAIL  %s" % e)
            for w in warns:
                print("   WARN  %s" % w)
        else:
            print("%-46s %-10s ok" % (f.name, status))

    # The index is part of the document, not a summary of it: a status column that disagrees with the
    # page it links to is the same lie as a page that stamps VERIFIED without earning it, and the gate
    # used to accept it because it never read the index at all.
    index = root / "00-INDEX.md"
    if index.exists() and not only:
        text = index.read_text(encoding="utf-8", errors="replace")
        rows = re.findall(
            r"\[`[^`]+`\]\((\d\d-[^)]+\.md)\)\s*\|\s*[^|]*\|\s*([A-Z]+)\s*\|", text
        )
        seen = set()
        for name, claimed in rows:
            seen.add(name)
            actual = computed.get(name)
            if actual and actual != claimed:
                total_err += 1
                print(
                    "   FAIL  00-INDEX.md claims %s is %s; this gate computed %s"
                    % (name, claimed, actual)
                )
        unlisted = sorted(set(computed) - seen)
        if unlisted:
            total_err += 1
            print(
                "   FAIL  00-INDEX.md has no row for %d module(s): %s"
                % (len(unlisted), ", ".join(unlisted[:4]))
            )

    # A widening that stays invisible is a weakening: the two accepted-not-matched counts are printed
    # even when the run is green, so a reader can see how much of the correspondence is on the
    # paragraph's word rather than the sentence's.
    if borrowed or anchored:
        print(
            "\ncorrespondence: %d citation(s) matched on their paragraph, %d on a ledger anchor"
            % (borrowed, anchored)
        )
    print(
        "\n%d module(s): %d VERIFIED, %d error(s), %d warning(s), %d fact(s) in the ledger"
        % (len(files), verified, total_err, total_warn, len(facts))
    )
    bad = total_err or (a.strict and total_warn) or bool(vacuous)
    print("MASTER-DOC: %s" % ("FAIL" if bad else "PASS"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
