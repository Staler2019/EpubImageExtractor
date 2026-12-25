#!/usr/bin/env python3
"""Every [PIN] reference in docs/rules/ and .claude/rules/ resolves to a real `## [PIN]` heading,
and no pin is defined twice. Either finding exits 1.

Ported from git-branch-manager's scripts/check-rule-pins.py; unlike that copy, a duplicate
definition also fails the run instead of only being printed.

Run from the repo root: python3 scripts/check-rule-pins.py
"""
import collections
import glob
import re
import sys

_PIN = r'[A-Z]+-[a-z0-9-]+'
_HEADING = re.compile(rf'^## \[({_PIN})\]')
_REFERENCE = re.compile(rf'\[({_PIN})\]')
_CODE_SPAN = re.compile(r'`[^`]*`')


def main() -> int:
    defined: dict[str, str] = {}
    duplicates: list[str] = []
    refs: dict[str, list[str]] = collections.defaultdict(list)
    for path in sorted(glob.glob('docs/rules/*.md') + glob.glob('.claude/rules/*.md')):
        fenced = False
        with open(path, encoding='utf-8') as f:
            for number, line in enumerate(f, 1):
                if line.startswith('```'):
                    fenced = not fenced  # a format example is a demonstration, not a rule
                    continue
                if fenced:
                    continue
                where = f'{path}:{number}'
                heading = _HEADING.match(line)
                if heading:
                    pin = heading[1]
                    if pin in defined:
                        duplicates.append(f'DUPLICATE pin {pin}: {defined[pin]} and {where}')
                    else:
                        defined[pin] = where
                # a pin inside backticks is a "don't do this" example, not a reference
                for ref in _REFERENCE.findall(_CODE_SPAN.sub('', line)):
                    if not heading or ref != heading[1]:
                        refs[ref].append(where)

    dangling = {ref: places for ref, places in refs.items() if ref not in defined}
    total_refs = sum(len(places) for places in refs.values())
    print(f'{len(defined)} rules, {total_refs} references, {len(dangling)} dangling, '
          f'{len(duplicates)} duplicate')
    for line in duplicates:
        print(f'  {line}')
    for ref, places in sorted(dangling.items()):
        print(f"  DANGLING [{ref}] cited at {', '.join(places)}")
    return 1 if dangling or duplicates else 0


if __name__ == '__main__':
    sys.exit(main())
