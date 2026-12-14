#!/usr/bin/env python3
"""Tests for the installer's plan: what a harness gets, and what it never gets.

Run: python3 tool/test_install.py
"""
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
INSTALL = os.path.join(HERE, "install.py")


class InstallPlanTest(unittest.TestCase):
    def plan(self):
        # --dry-run prints the plan and changes nothing, which is exactly what
        # the question "what would a harness receive?" needs.
        harness = tempfile.mkdtemp(prefix="harness-")
        out = subprocess.run([sys.executable, INSTALL, "--dry-run", "--harness-dir", harness],
                             capture_output=True, text=True)
        self.assertEqual(out.returncode, 0, out.stderr)
        return out.stdout

    def test_the_install_carries_the_skill_the_builder_and_its_vocabulary(self):
        dry = self.plan()
        self.assertIn("SKILL.md", dry)
        self.assertIn("mindmap-graph.py", dry)
        self.assertIn("types.default.json", dry,
                      "a builder without its vocabulary cannot build anything")

    def test_no_bank_code_is_ever_installed_or_shipped(self):
        """Bank access is the owner's grant, made through their own adapter.

        A collector is bank-specific: an endpoint, an account key, a signed-in
        browser. Shipping one would publish one person's bank details and promise
        an integration this project does not maintain.
        """
        dry = self.plan()
        for name in ("bank-collect.py", "bank-ingest.py", "bank-statement.py"):
            self.assertNotIn(name, dry, f"{name} is bank access and must never ship")
            self.assertFalse(os.path.exists(os.path.join(ROOT, "tool", name)),
                             f"{name} must not exist in the public repository")

    def test_the_skill_states_the_money_contract(self):
        with open(os.path.join(ROOT, "skill", "pistisai-mindmap", "SKILL.md"),
                  encoding="utf-8") as fh:
            doc = fh.read()
        for token in ("off", "statements", "account", "Balance", "Amount"):
            self.assertIn(token, doc, "the skill documents how money reaches the map")


if __name__ == "__main__":
    unittest.main(verbosity=2)
