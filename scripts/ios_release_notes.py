"""Assemble the full player-facing change list for one published IPA."""
import json
from pathlib import Path
import re


def ordinal(version):
    if not re.fullmatch(r"\d+\.\d\.\d", version):
        raise ValueError(f"Invalid decimal release number {version}")
    major, minor, patch = map(int, version.split("."))
    return 100 * major + 10 * minor + patch


def player_notes(catalog, changelog, version, build):
    sections = re.split(r"(?m)^(?=## )", changelog)[1:]
    if not catalog or catalog[0]["version"] != version:
        raise ValueError("The client and release versions differ")
    first = catalog[0].get("batchFrom", version)
    count = ordinal(version) - ordinal(first) + 1
    if not 1 <= count <= min(20, len(catalog), len(sections)):
        raise ValueError("Missing or reversed release range")
    bullets = []
    for i in range(count):
        entry, section = catalog[i], sections[i].strip()
        ver = entry["version"]
        if ordinal(ver) != ordinal(version) - i or section.splitlines()[0] != f"## {ver} / build {int(build) - i}":
            raise ValueError(f"Missing or mismatched changelog entry {ver}")
        # One top-level bullet per build. Older mobile update services read at most 20 bullets.
        lines = [re.sub(r"^【[^】]+】", "", line).strip() for line in entry["lines"]]
        if not lines or not all(lines) or lines != [s[2:].strip() for s in section.splitlines() if s.startswith("- ")]:
            raise ValueError(f"Client notes differ from the changelog for {ver}")
        bullets.append(f"- v{ver}　" + " ".join(lines))
    if count == 1:
        return sections[0].strip()
    return (f"## {version} / build {build}\n\n本次包含 {first} 至 {version} 共 {count} 版。"
            "只需下载本页的一个安装包，分享给签名工具并完成安装。\n\n" + "\n\n".join(bullets))


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    app = json.loads((root / "ios-native/Resources/Catalog/release_notes.json").read_text(encoding="utf-8"))
    server = json.loads((root / "server-deploy/platform/release_notes.json").read_text(encoding="utf-8"))
    if app != server:
        raise ValueError("Server and app notes differ")
    changelog = (root / "CHANGELOG.md").read_text(encoding="utf-8")
    project = (root / "ios-native/project.yml").read_text(encoding="utf-8")
    version = re.search(r'MARKETING_VERSION:\s*"([0-9.]+)"', project)[1]
    build = re.search(r'CURRENT_PROJECT_VERSION:\s*"(\d+)"', project)[1]
    text = player_notes(app, changelog, version, build)
    print(f"PASS IPA {version} build {build}, {len(text)} characters")
