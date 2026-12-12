"""Render and health tests for the agent-substrate addon's definitions.

Run: uv run --no-project --with pyyaml python3 tests/run_tests.py [filter]
The cases and their format: hack/addons/definition-tests/definition_tests.py.
"""

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.dont_write_bytecode = True  # no __pycache__ in the catalog tree
sys.path.insert(0, os.path.join(HERE, "..", "..", "..", "..", "hack", "addons", "definition-tests"))

from definition_tests import main  # noqa: E402

if __name__ == "__main__":
    main(os.path.dirname(HERE))
