import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import date

HOURS_MONTH = 730


def open_url(url):
    for attempt in range(5):
        try:
            return urllib.request.urlopen(url, timeout=30)
        except urllib.error.HTTPError as e:
            if (e.code != 429 and e.code < 500) or attempt == 4:
                raise
            time.sleep(10 * (attempt + 1))


def hourly(size):
    f = (
        "serviceName eq 'Virtual Machines' and armRegionName eq 'eastus' "
        "and armSkuName eq '" + size + "' and priceType eq 'Consumption'"
    )
    url = "https://prices.azure.com/api/retail/prices?$filter=" + urllib.parse.quote(f)
    with open_url(url) as r:
        items = json.load(r)["Items"]
    for i in items:
        if "Windows" in i["productName"]:
            continue
        if "Spot" in i["skuName"] or "Low Priority" in i["skuName"]:
            continue
        if i["unitOfMeasure"] == "1 Hour":
            return i["retailPrice"]
    raise SystemExit("No price found for " + size)


rows = []
for path in sys.argv[1:]:
    with open(path) as f:
        req = json.load(f)
    size = req.get("size", "")
    if not re.fullmatch(r"[A-Za-z0-9_]+", size):
        continue
    h = hourly(size)
    days = max((date.fromisoformat(req["expires"]) - date.today()).days, 0)
    rows.append(
        "| {name} | {size} | ${h:.3f} | ${m:.2f} | ${q:.2f} | ${y:.2f} | {d} days: ${p:.2f} |".format(
            name=req["name"],
            size=size,
            h=h,
            m=h * HOURS_MONTH,
            q=h * HOURS_MONTH * 3,
            y=h * HOURS_MONTH * 12,
            d=days,
            p=h * 24 * days,
        )
    )

print("### Cost estimate")
print()
if not rows:
    print("No VM request found in this pull request.")
else:
    print("| VM | Size | Per hour | Per month | Per quarter | Per year | Until expiry |")
    print("| --- | --- | --- | --- | --- | --- | --- |")
    print("\n".join(rows))
    print()
    print(
        "Assumes the VM runs 24 hours a day (730 hours a month), East US, Linux, "
        "pay-as-you-go list price. VM compute only. Disk, backup and network are extra and small. "
        "Stopping the VM at night lowers the cost."
    )