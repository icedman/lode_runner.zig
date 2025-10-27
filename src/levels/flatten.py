#!/usr/bin/env python3
import sys, json

if len(sys.argv) < 2:
    print("Usage: json2text.py <file.json>")
    sys.exit(1)

filename = sys.argv[1]

with open(filename, "r") as f:
    data = json.load(f)

for i, lines in data.items():
    print("\n".join(lines))
    print("~")

