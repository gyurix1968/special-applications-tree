#!/usr/bin/env python3
"""Writes setup.sh into setup-nextcloudmcp.json, the only file type the platform deploys.

Run it after every change of setup.sh. With --check it changes nothing and fails
if the JSON file is not up to date.
"""
import json
import pathlib
import re
import sys

here = pathlib.Path(__file__).resolve().parent
target = here / "setup-nextcloudmcp.json"
lines = (here / "setup.sh").read_text(encoding="utf-8").splitlines()

# The platform replaces "#KEY" in every deployed JSON file with a form value.
bad = [n for n, line in enumerate(lines, 1) if re.search(r"#[A-Z]", line)]
if bad:
    sys.exit(f"setup.sh: hash sign followed by a capital letter in line {bad}")

content = json.dumps({"script": lines}, indent=2, ensure_ascii=False) + "\n"
if "--check" in sys.argv:
    if target.read_text(encoding="utf-8") != content:
        sys.exit("setup-nextcloudmcp.json is out of date. Run: python3 build-setup.py")
    print("up to date")
else:
    target.write_text(content, encoding="utf-8", newline="\n")
    print(f"wrote {target.name}, {len(lines)} lines")
