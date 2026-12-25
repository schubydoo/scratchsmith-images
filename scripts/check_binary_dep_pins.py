#!/usr/bin/env python3
"""Check each pinned release file against the SHA-256 that GitHub publishes for it.

Renovate changes only the version. It then runs this script with --fix, which writes the new hash,
and for a tool the licence files of the new tag. The comment after a hash names the version that
the hash is for. If that version did not change but the published hash did, someone replaced the
file: then the script fails, and writes nothing.
"""

import json
import os
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# File, name of the pin, repository, tag and release file. {} is the version.
PINS = [
    (
        "ci/setup.sh",
        "SCRATCHSMITH",
        "schubydoo/scratchsmith",
        "v{}",
        "scratchsmith-v{}-linux-amd64.tar.gz",
    ),
    ("ci/setup.sh", "SYFT", "anchore/syft", "v{}", "syft_{}_linux_amd64.tar.gz"),
    (".github/workflows/ci.yml", "ARBITRE", "jdx/arbitre", "v{}", "arbitre_{}_linux_amd64.tar.gz"),
]


def find(pattern: str, text: str, path: str) -> re.Match[str]:
    found = list(re.finditer(pattern, text, re.M))
    if len(found) != 1:
        raise ValueError(f"{path}: {len(found)} matches for {pattern}, not 1")
    return found[0]


def get(url: str) -> bytes:
    request = urllib.request.Request(url)
    if url.startswith("https://api.github.com/") and (token := os.environ.get("GITHUB_TOKEN")):
        request.add_header("Authorization", f"Bearer {token}")
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.read()
    except OSError as error:
        raise ValueError(f"{url}: {error}") from error


def with_hash(path: str, text: str, key: str, version: str, repo: str, tag: str, asset: str) -> str:
    """Return the text of the file with the published hash of the release file."""
    pin = find(rf'^\s*{key}\s*[:=]\s*"([0-9a-f]{{64}})" # for (\S+)$', text, path)
    release = json.loads(get(f"https://api.github.com/repos/{repo}/releases/tags/{tag}"))
    digests = [a.get("digest") for a in release["assets"] if a["name"] == asset]
    if len(digests) != 1 or not re.fullmatch(r"sha256:[0-9a-f]{64}", digests[0] or ""):
        raise ValueError(f"{path}: GitHub publishes no SHA-256 for {asset} of {repo} {tag}")
    published = digests[0].removeprefix("sha256:")
    if version == pin[2] and published != pin[1]:
        raise ValueError(
            f"{path}: {asset} of {repo} {tag} was replaced. It has {published}, not {pin[1]}."
            " Find out why before you change the hash."
        )
    return f'{text[: pin.start(1)]}{published}" # for {version}{text[pin.end(2) :]}'


def wanted() -> dict[Path, bytes]:
    """Return what each file with a pin, and each licence file, should hold."""
    files: dict[Path, str] = {}
    licences: dict[Path, bytes] = {}
    for path, name, repo, tag, asset in PINS:
        text = files.get(ROOT / path) or (ROOT / path).read_text()
        version = find(rf'^\s*{name}_VERSION\s*[:=]\s*"([^"]+)"$', text, path)[1]
        files[ROOT / path] = with_hash(
            path, text, f"{name}_SHA256", version, repo, tag.format(version), asset.format(version)
        )
    configs = sorted(ROOT.glob("tools/*/scratchsmith.toml"))
    if not configs:
        raise ValueError("no tools/*/scratchsmith.toml")
    for config in configs:
        path, text = str(config.relative_to(ROOT)), config.read_text()
        source = find(r'^source = "([^"@]+)@([^"]+)"$', text, path)
        asset = find(r'^asset = "([^"]+)"$', text, path)[1]
        repo, tag = source[1], source[2]
        files[config] = with_hash(path, text, "sha256", tag, repo, tag, asset)
        for licence in sorted(config.parent.glob("LICENSE*")):
            url = f"https://raw.githubusercontent.com/{repo}/{tag}/{licence.name}"
            licences[licence] = get(url)
    return {path: text.encode() for path, text in files.items()} | licences


def main() -> int:
    if sys.argv[1:] not in ([], ["--fix"]):
        print("usage: check_binary_dep_pins.py [--fix]")
        return 2
    fix = bool(sys.argv[1:])
    try:
        stale = {path: new for path, new in wanted().items() if path.read_bytes() != new}
    except (OSError, ValueError, KeyError) as error:
        print(f"error: {error}")
        return 1
    for path, new in stale.items():
        if fix:
            path.write_bytes(new)
        print(f"{'updated' if fix else 'stale'}: {path.relative_to(ROOT)}")
    return 1 if stale and not fix else 0


if __name__ == "__main__":
    sys.exit(main())
