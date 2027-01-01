# Decision records — how to file one

Modeled on git-branch-manager's scheme. CLAUDE.md's `## Memory filing` section is
the short filing rule; this file is the format. Nothing here is auto-loaded.

```
CLAUDE.md                         filing rule + imports. No rule text.
  ├─ docs/rules/<category>.md     rules a session needs before it opens a file. @imported, so short.
  ├─ docs/records/<date>-<slug>.md   rulings and bugs, read on demand. STAR.
  └─ docs/ledger/<date>-<branch>.md  one round's narrative and evidence. STAR. + one line in INDEX.md
```

| Layer | Holds | Auto-loaded | Written with |
|---|---|---|---|
| `CLAUDE.md` + `docs/rules/*.md` | filing rule, current constraints | yes | `memory.py migrate` / `l0-*` |
| `docs/records/*.md` | a ruling or bug that outlives its round | no | `memory.py record` |
| `docs/ledger/*.md` | one round's narrative | no | `memory.py ledger-round` (also appends `INDEX.md`) |

The `memory.py` writer is the memory-steward skill's
(`~/.claude-harness/skills/memory-steward/scripts/memory.py`); a guard hook refuses direct
edits to these files. Code and the user's current judgment win over any record.

## Ledger — one round, one file

`docs/ledger/<YYYY-MM-DD>-<branch>.md`, branch `/` replaced by `-`. Date first because branch
names are too arbitrary to find a round by; the branch stays because rules cite it. One file
per round, so two parallel rounds never edit the same file. Sections: `## Situation`,
`## Task`, `## Action`, `## Result` — what changed, which premises did not survive the source,
what was found by running rather than reading, what was reduced or left open.

## Records — rulings and bugs

| Kind | What |
|---|---|
| `ruling` | a user decision someone might later "fix back": a rejected alternative, a constraint on how code is written |
| `bug` | symptom, root cause, the test that now pins it |
| `measurement` | a number a decision was settled by |
| `round` | a round-shaped fact that belongs with a ruling rather than the ledger |

`docs/records/<YYYY-MM-DD>-<slug>.md`, STAR, with a `Kind` / `Pins` / `Code` header. A ruling
is defended by a test and a one-line comment at the code site
(`// ruling: docs/records/<file>`); the record explains why, the test stops the regression.

## Rules — distilled, four fields

Only what a future session must know *before* it starts. One rule per `##` heading:

```markdown
## [EPUB-example-pin] One-line claim

- **Rule**: the fact or constraint.
- **Consequence**: what breaks when it is ignored.
- **Do**: the action to take instead.
- **Evidence**: [ledger: <branch>](../ledger/<date>-<branch>.md)
```

- Four fields, in this order; drop one only when it would repeat another.
- One fact, one line; never re-wrap a neighbouring bullet.
- `Evidence` is required and points down, to a ledger round or a record.
- A pin is a semantic slug (`[EPUB-public-api-only]`), never a running number: two parallel
  branches both take the next number, but agree on a slug. A pin never changes once written.
- A superseded rule is rewritten in place, saying what was overruled.

| Prefix | File |
|---|---|
| `EPUB-` | `docs/rules/epub-parsing.md` |

A new category gets a new file, a row here, and an `@` import in CLAUDE.md.

Check pins from the repo root: `python3 scripts/check-rule-pins.py` — every `[PIN]` reference
in `docs/rules/` resolves to a `## [PIN]` heading and no pin is defined twice.

## Correcting a record

Never rewrite one silently. Rewrite the wrong sentence where it stands, keeping only the correct
text (no `~~...~~`), and say in the commit message what was corrected (`memory.py migrate`, after
a memory-steward verdict).
