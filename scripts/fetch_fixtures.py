"""Download the psd-tools test corpus into tests/fixtures/.

The corpus is not distributed with this repository (about 26 MB of binary
files owned by their respective authors). Run this script locally to fetch it,
then run the regression with scripts/corpus.py.

Usage:
    python scripts/fetch_fixtures.py [--out tests/fixtures]
"""

import argparse
import concurrent.futures
import json
import os
import time
import urllib.request

API = "https://api.github.com/repos/psd-tools/psd-tools/contents/tests/psd_files"
UA = {"User-Agent": "moon-psd"}


def get_json(url):
    request = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def download(item, out_dir):
    name = item["name"]
    dest = os.path.join(out_dir, name)
    if os.path.exists(dest) and os.path.getsize(dest) == item["size"]:
        return name, "cached"
    last = None
    for attempt in range(3):
        try:
            request = urllib.request.Request(item["download_url"], headers=UA)
            with urllib.request.urlopen(request, timeout=180) as response:
                data = response.read()
            with open(dest, "wb") as handle:
                handle.write(data)
            return name, "downloaded"
        except Exception as error:  # noqa: BLE001 - retry then report
            last = error
            time.sleep(2 + attempt * 3)
    raise last


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=os.path.join("tests", "fixtures"))
    args = parser.parse_args()
    os.makedirs(args.out, exist_ok=True)

    items = [
        item
        for item in get_json(API)
        if item["type"] == "file" and item["name"].endswith((".psd", ".psb"))
    ]
    print(f"files: {len(items)}")
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as pool:
        futures = [pool.submit(download, item, args.out) for item in items]
        for index, future in enumerate(concurrent.futures.as_completed(futures), 1):
            try:
                name, state = future.result()
            except Exception as error:  # noqa: BLE001 - report and continue
                print(f"failed: {error}")
                continue
            if index % 20 == 0:
                print(f"{index}/{len(items)} ({state} {name})")
    print(f"done: {args.out}")


if __name__ == "__main__":
    main()
