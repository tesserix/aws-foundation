"""Render the tested policy into CloudFormation without storing user data."""
from pathlib import Path
from textwrap import indent

root = Path(__file__).parent
template = (root / "stack.yaml").read_text()
print(template.replace("          # INLINE_GUARD", indent((root / "access.cjs").read_text(), " " * 10)))
