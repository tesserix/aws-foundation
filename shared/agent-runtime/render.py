from pathlib import Path
from textwrap import indent

root = Path(__file__).parent
print((root / "stack.yaml").read_text().replace(
    "          # INLINE_CONTROLLER", indent((root / "runtime.py").read_text(), " " * 10)
))
