"""Puts the faces, voices and online library into src/game.html and writes the finished game to index.html.

Run from anywhere:  python3 build.py
"""
import hashlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent
read = lambda name: (ROOT / "src" / name).read_text(encoding="utf-8")
page = read("game.html")
# Players can only meet online when they have the same version, so the version is a fingerprint of the code.
version = hashlib.sha256(page.encode()).hexdigest()[:8]
for slot, text in (
    ("/*BUILD*/", version),
    ("/*FACES*/{}", read("faces.json")),
    ("/*VOX*/{}", read("voices.json")),
    ("/*PEERJS*/", read("peerjs.min.js")),
):
    if page.count(slot) != 1:
        raise SystemExit(f"src/game.html should contain {slot} exactly once")
    page = page.replace(slot, text)
(ROOT / "index.html").write_text(page, encoding="utf-8")
print(f"index.html written ({len(page) // 1024} KB, version {version})")
