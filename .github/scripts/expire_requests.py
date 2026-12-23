import json
import os
import re
from datetime import date
from pathlib import Path

as_of = os.environ.get("AS_OF", "").strip()
today = date.fromisoformat(as_of) if as_of else date.today()

expired = []
for path in sorted(Path("requests").glob("*.json")):
    name = path.stem
    if not re.fullmatch(r"[a-z0-9]{3,12}", name):
        continue
    try:
        req = json.loads(path.read_text())
        expires = date.fromisoformat(req["expires"])
    except (KeyError, ValueError):
        continue
    if expires < today:
        expired.append(name)

Path("expired.txt").write_text("".join(n + "\n" for n in expired))
print("Checked on " + today.isoformat() + ". Expired: " + (", ".join(expired) or "none"))