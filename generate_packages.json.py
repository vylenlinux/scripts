#!/usr/bin/env python3

from __future__ import annotations

import json
import locale
import os
import subprocess
import sys
import tempfile

from datetime import datetime
from pathlib import Path
from typing import Generator, Any

ALL_REPOS: tuple[str, str, str] = ("core", "extra", "community")

def read_dependencies(package_dir: Path) -> list[str]:
    depends_file: Path = package_dir / "depends"

    if not depends_file.is_file():
        return []

    dependencies: list[str] = []

    for line in depends_file.read_text(encoding="utf-8").splitlines():
        if not line or line.startswith("#"):
            continue

        dependency: str = line.replace(" ", "")

        if dependency:
            dependencies.append(dependency)

    return sorted(dependencies, key=str.casefold)

def load_build_metadata(buildfile: Path) -> dict[str, str]:
    """Source build.eme in a shell and emit values separated by NUL bytes."""
    shell_script: str = r'''
set -eu
build() { :; }
. "$1"
printf '%s\0' "${name:-}" "${version:-}" "${release:-}" "${description:-}" "${homepage:-}" "${maintainer:-}" "${source:-}"
'''

    result: subprocess.CompletedProcess[bytes] = subprocess.run(["sh", "-c", shell_script, "generate-packages", str(buildfile)], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    values: list[bytes] = result.stdout.split(b"\0")

    if values and (values[-1] == b""):
        values.pop()

    if len(values) != 7:
        raise ValueError(f"Unexpected metadata output from {buildfile}")

    decoded: list[str] = [value.decode("utf-8", errors="replace") for value in values]
    keys: tuple[str, ...] = ("name", "version", "release", "description", "homepage", "maintainer", "source")

    return dict(zip(keys, decoded))

def all_package_dirs(repo_dir: Path) -> Generator[Path, Any, None]:
    if not repo_dir.is_dir():
        return

    # Shell glob expansion follows the active locale's collation rules.
    locale.setlocale(locale.LC_COLLATE, "")

    for package_dir in sorted(repo_dir.iterdir(), key=lambda path: locale.strxfrm(path.name)):
        if package_dir.is_dir() and (package_dir / "build.eme").is_file():
            yield package_dir

def build_dependency_index(ports_dir: Path) -> dict[str, list[str]]:
    index: dict[str, list[str]] = {}

    for repo in ALL_REPOS:
        for package_dir in all_package_dirs(ports_dir / repo) or ():
            index[package_dir.name] = read_dependencies(package_dir)

    return index

def build_required_by_index(dependency_index: dict[str, list[str]]) -> dict[str, list[str]]:
    """Invert package dependencies once instead of scanning all packages repeatedly."""
    required_by: dict[str, list[str]] = {}

    for (package_name, dependencies) in dependency_index.items():
        for dependency in set[str](dependencies):
            required_by.setdefault(dependency, []).append(package_name)

    for packages in required_by.values():
        packages.sort(key=str.casefold)

    return required_by

def source_entries(source: str, repo: str, package_name: str) -> list[dict[str, str]]:
    entries: list[dict[str, str]] = []

    for item in source.split():
        if "::" in item:
            url: str = item.split("::", 1)[1]

            entries.append({
                "type": "ext",
                "url": url
            })

            continue

        if "://" in item:
            entries.append({
                "type": "ext",
                "url": item
            })

            continue

        #url: str = f"https://gitlab.com/vylen/ports/{repo}/-/blob/main/{package_name}/{item}"
        url: str = f"https://git.disroot.org/vylen/{repo}/raw/branch/main/{package_name}/{item}"

        entries.append({
            "type": "own",
            "url": url
        })

    return entries

def package_entry(package_dir: Path, repo: str, required_by_index: dict[str, list[str]]) -> dict[str, str | list[str] | list[dict[str, str]] | None]:
    metadata: dict[str, str] = load_build_metadata(package_dir / "build.eme")
    package_name: str = package_dir.name
    timestamp: float | int = (package_dir / "build.eme").stat().st_mtime
    last_update: str = datetime.fromtimestamp(timestamp).strftime("%Y-%m-%d %H:%M:%S")
    required_by: list[str] = required_by_index.get(package_name, [])

    return {
        "name": metadata["name"],
        "version": metadata["version"],
        "release": metadata["release"],
        "description": metadata["description"],
        "homepage": metadata["homepage"] or None,
        "maintainer": metadata["maintainer"] or None,
        "depends": read_dependencies(package_dir),
        "source": source_entries(metadata["source"], repo, package_name),
        "required_by": required_by,
        "last_update": last_update
    }

def write_json_atomically(repo_dir: Path, entries: list[dict]) -> None:
    (fd, temp_name) = tempfile.mkstemp(prefix=".packages.", suffix=".json", dir=repo_dir)

    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            json.dump(entries, output, ensure_ascii=False, separators=(",", ":"))

        os.replace(temp_name, repo_dir / "packages.json")
    except Exception:
        try:
            os.unlink(temp_name)
        except FileNotFoundError:
            pass

        raise

def main(argv: list[str]) -> int:
    script_path: Path = Path(__file__).resolve()
    root: Path = script_path.parent.parent
    ports_dir: Path = root / "ports"
    repos: list[str] = argv if argv else list[str](ALL_REPOS)

    print("Building global dependency index...")
    dependency_index: dict[str, list[str]] = build_dependency_index(ports_dir)
    required_by_index: dict[str, list[str]] = build_required_by_index(dependency_index)

    for repo in repos:
        repo_dir: Path = ports_dir / repo

        if not repo_dir.is_dir():
            print(f"repo '{repo}' not found, skipping")
            continue

        entries: list[dict[str, str | list[str] | list[dict[str, str]] | None]] = [package_entry(package_dir, repo, required_by_index) for package_dir in all_package_dirs(repo_dir) or ()]
        write_json_atomically(repo_dir, entries)

        print(f"{repo} updated")

    return 0

if __name__ == "__main__":
    try:
        raise SystemExit(main(sys.argv[1:]))
    except subprocess.CalledProcessError as exc:
        detail: str = exc.stderr.decode("utf-8", errors="replace").strip() if exc.stderr else str(exc)
        print(f"Error while reading build.eme: {detail}", file=sys.stderr)

        raise SystemExit(1)
