#!/usr/bin/env python3
"""Prints the GitHub Actions secret values for the private NEO-QBANK Next key.
Run locally; do not commit or paste the resulting values into source files.
"""
from __future__ import annotations
import argparse, base64
from pathlib import Path

p = argparse.ArgumentParser()
p.add_argument('key', type=Path)
p.add_argument('--password-file', type=Path, required=True)
a = p.parse_args()
raw = a.key.read_bytes()
password = a.password_file.read_text().strip()
print('NEO_QBANK_NEXT_KEY_B64=')
print(base64.b64encode(raw).decode())
print('\nNEO_QBANK_NEXT_KEY_PASSWORD=')
print(password)
