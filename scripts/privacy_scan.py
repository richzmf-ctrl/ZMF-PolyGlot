#!/usr/bin/env python3
"""Fails the build if the repository contains secrets or private user data.

Looks for signing material, private keys, voice recordings, model weights, and
personal heritage profiles. Test fixtures must be clearly synthetic.
"""
import os, re, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
files = subprocess.run(["git", "ls-files"], cwd=ROOT, capture_output=True, text=True).stdout.split()
forbidden_ext = (".p12", ".pfx", ".mobileprovision", ".cer", ".pem", ".key", ".gguf", ".wav", ".m4a", ".caf", ".aiff", ".mp3", ".safetensors", ".mlpackage", ".ipa")
problems = []
for f in files:
    low = f.lower()
    if low.endswith(forbidden_ext):
        problems.append(f"forbidden file type committed: {f}")
    if re.search(r"heritage[-_]?profile", low) and "synthetic" not in low and not low.endswith(".swift"):
        problems.append(f"possible personal heritage profile committed: {f}")
    path = os.path.join(ROOT, f)
    try:
        if os.path.getsize(path) > 5_000_000:
            problems.append(f"file larger than 5 MB committed: {f}")
        text = open(path, encoding="utf-8", errors="ignore").read()
    except (OSError, IsADirectoryError):
        continue
    if re.search(r"-----BEGIN (RSA |EC |OPENSSH |ENCRYPTED )?PRIVATE KEY-----", text):
        problems.append(f"private key material in {f}")
    if re.search(r"(?i)(api[_-]?key|secret|password)\s*[:=]\s*['\"][A-Za-z0-9_\-]{16,}['\"]", text):
        problems.append(f"possible hard-coded credential in {f}")
    if re.search(r"hf_[A-Za-z0-9]{30,}", text):
        problems.append(f"Hugging Face token in {f}")
for p in problems:
    print("::error::" + p)
print(f"privacy scan: {len(files)} files checked, {len(problems)} problems")
sys.exit(1 if problems else 0)
