#!/usr/bin/env python3
"""Tests for check-rule-pins.py. Run from anywhere: python3 scripts/test_check_rule_pins.py"""
import os
import subprocess
import sys
import tempfile
import textwrap
import unittest

SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'check-rule-pins.py')


def run_in(files: dict[str, str]) -> tuple[int, str]:
    """Write {relative path: text} into a fresh repo root and run the checker there."""
    with tempfile.TemporaryDirectory() as root:
        for rel, text in files.items():
            path = os.path.join(root, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, 'w', encoding='utf-8') as f:
                f.write(textwrap.dedent(text))
        proc = subprocess.run([sys.executable, '-I', SCRIPT], cwd=root,
                              capture_output=True, text=True, encoding='utf-8')
        return proc.returncode, proc.stdout


class CheckRulePinsTest(unittest.TestCase):
    def test_a_reference_to_a_defined_pin_passes(self):
        code, out = run_in({
            'docs/rules/a.md': '''\
                ## [EPUB-one-rule] One
                - **Rule**: see [EPUB-two-rule].
                ## [EPUB-two-rule] Two
                ''',
        })
        self.assertEqual(code, 0, out)

    def test_a_dangling_reference_fails_and_names_it(self):
        code, out = run_in({'docs/rules/a.md': '## [EPUB-one-rule] One\n- see [EPUB-missing-rule]\n'})
        self.assertEqual(code, 1, out)
        self.assertIn('DANGLING [EPUB-missing-rule]', out)

    def test_a_pin_defined_twice_fails(self):
        code, out = run_in({
            'docs/rules/a.md': '## [EPUB-same-rule] One\n',
            'docs/rules/b.md': '## [EPUB-same-rule] Two\n',
        })
        self.assertEqual(code, 1, out)
        self.assertIn('DUPLICATE pin EPUB-same-rule', out)

    def test_fenced_blocks_and_code_spans_are_neither_definitions_nor_references(self):
        code, out = run_in({
            'docs/rules/a.md': '''\
                ```markdown
                ## [EPUB-example-pin] Example
                - see [EPUB-fenced-ref]
                ```
                Not `[EPUB-003]`.
                ''',
        })
        self.assertEqual(code, 0, out)
        self.assertIn('0 rules', out)

    def test_path_scoped_rules_are_checked_too(self):
        code, out = run_in({
            'docs/rules/a.md': '## [EPUB-one-rule] One\n- see [FLU-scoped-rule]\n',
            '.claude/rules/b.md': '---\npaths:\n  - "lib/**"\n---\n## [FLU-scoped-rule] Scoped\n',
        })
        self.assertEqual(code, 0, out)


if __name__ == '__main__':
    unittest.main()
