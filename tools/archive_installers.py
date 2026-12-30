#!/usr/bin/env python3
"""Archive an explicit installer inventory in GitHub Releases and verify downloads."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

def gh(*args):
    return subprocess.check_output(["gh", *args], text=True).strip()

inventory = json.loads(Path("tools/installer-archive.json").read_text())
repo = os.environ["GITHUB_REPOSITORY"]
tag = inventory["tag"]
files = inventory["files"]
checksums = []
for item in files:
    path = Path(item["path"])
    blob = subprocess.check_output(["git", "hash-object", str(path)], text=True).strip()
    if blob != item["git_blob"] or path.stat().st_size != item["bytes"]:
        raise SystemExit("Installer differs from reviewed inventory: " + str(path))
    item["sha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    checksums.append(item["sha256"] + "  " + path.name)

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    manifest = root / "installer-manifest.json"
    manifest.write_text(json.dumps(inventory, ensure_ascii=False, indent=2) + "\n")
    sums = root / "SHA256SUMS"
    sums.write_text("\n".join(checksums) + "\n")
    existing = json.loads(gh("api", "repos/" + repo + "/releases?per_page=100"))
    release = next((r for r in existing if r["tag_name"] == tag), None)
    if release is None:
        gh("release", "create", tag, "--repo", repo, "--target", inventory["source_commit"],
           "--title", inventory["title"], "--notes", "Установщики перенесены из Git без пересборки. Контрольные суммы: SHA256SUMS. Источник: " + inventory["source_commit"],
           "--latest=false")
    expected = [(Path(i["path"]), i["sha256"]) for i in files]
    expected.extend((p, hashlib.sha256(p.read_bytes()).hexdigest()) for p in (manifest, sums))
    assets = json.loads(gh("api", "repos/" + repo + "/releases/tags/" + tag))["assets"]
    names = {a["name"] for a in assets}
    for path, digest in expected:
        if path.name not in names:
            gh("release", "upload", tag, str(path), "--repo", repo)
        downloaded = root / "verify" / path.name
        downloaded.parent.mkdir(exist_ok=True)
        gh("release", "download", tag, "--pattern", path.name, "--dir", str(downloaded.parent), "--repo", repo)
        if hashlib.sha256(downloaded.read_bytes()).hexdigest() != digest:
            raise SystemExit("Release verification failed: " + path.name)
        print("VERIFIED", path.name, digest)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as out:
            out.write("## Архив проверен\n\n")
            out.write(f"[Открыть Release](https://github.com/{repo}/releases/tag/{tag})\n\n")
            for path, digest in expected:
                out.write(f"- {path.name}: SHA-256 совпадает после скачивания.\n")
