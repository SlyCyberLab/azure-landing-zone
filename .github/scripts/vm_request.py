import json
import os
import re
import sys
from datetime import date, timedelta

SIZES = {"Standard_F1als_v7", "Standard_F2als_v7"}
OSES = {"Ubuntu 24.04 LTS"}
DAYS = {7, 14, 30, 90}


def finish(ok, **out):
    with open(os.environ["GITHUB_OUTPUT"], "a") as f:
        f.write("ok=" + ("true" if ok else "false") + "\n")
        for k, v in out.items():
            f.write(k + "=" + str(v) + "\n")
    sys.exit(0)


def reject(msg):
    finish(False, error=msg)


body = os.environ["ISSUE_BODY"]
author = os.environ["ISSUE_AUTHOR"]

parts = [p.strip() for p in re.split(r"^### .*$", body, flags=re.M)[1:]]
if len(parts) < 5:
    reject("The form was incomplete.")
name, size, os_name, days, _purpose = parts[:5]

if not re.fullmatch(r"[a-z0-9]{3,12}", name):
    reject("Name must be 3 to 12 lowercase letters and numbers.")
if os.path.exists("requests/" + name + ".json"):
    reject("That name is already in use.")

size = size.split()[0] if size else ""
if size not in SIZES:
    reject("That size is not allowed.")
if os_name not in OSES:
    reject("That operating system is not allowed.")
try:
    days = int(days.split()[0])
except (ValueError, IndexError):
    days = 0
if days not in DAYS:
    reject("Days needed must be 7, 14, 30 or 90.")

request = {
    "name": name,
    "size": size,
    "os": os_name,
    "owner": author,
    "expires": (date.today() + timedelta(days=days)).isoformat(),
    "issue": int(os.environ["ISSUE_NUMBER"]),
}
with open("requests/" + name + ".json", "w") as f:
    json.dump(request, f, indent=2)
    f.write("\n")
finish(True, name=name)