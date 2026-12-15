#!/usr/bin/env python3
"""Resolve gitignored local files from the main checkout when running inside a linked git worktree."""

from __future__ import annotations

import argparse
import os
from pathlib import Path
import subprocess

_GIT_ENV_KEYS = ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR")


def _clean_git_env() -> dict[str, str]:
    return {k: v for k, v in os.environ.items() if k not in _GIT_ENV_KEYS}


def _resolve_git_path(base: Path, raw: str) -> Path:
    path = Path(raw)
    return (path if path.is_absolute() else base / path).resolve()


def main_checkout_root(root: Path | str) -> Path | None:
    try:
        canon_root = Path(root).resolve()
    except OSError:
        return None
    if not canon_root.is_dir():
        return None

    env = _clean_git_env()
    try:
        proc = subprocess.run(
            ["git", "-C", str(canon_root), "rev-parse", "--git-dir", "--git-common-dir", "--show-toplevel"],
            capture_output=True,
            text=True,
            env=env,
        )
    except OSError:
        return None
    if proc.returncode != 0:
        return None

    lines = proc.stdout.splitlines()
    if len(lines) != 3:
        return None

    try:
        git_dir = _resolve_git_path(canon_root, lines[0])
        common_dir = _resolve_git_path(canon_root, lines[1])
        toplevel = _resolve_git_path(canon_root, lines[2])
    except OSError:
        return None

    if not git_dir.is_dir() or not common_dir.is_dir() or not toplevel.is_dir():
        return None
    if toplevel != canon_root:
        return None
    if git_dir == common_dir:
        return None
    if common_dir.name != ".git":
        return None

    try:
        bare = subprocess.run(
            ["git", f"--git-dir={common_dir}", "rev-parse", "--is-bare-repository"],
            capture_output=True,
            text=True,
            env=env,
        )
    except OSError:
        return None
    if bare.returncode != 0 or bare.stdout.strip() != "false":
        return None

    main_root = common_dir.parent.resolve()
    if not main_root.is_dir() or main_root == canon_root:
        return None
    return main_root


def resolve_local_file(root: Path | str, rel: str | Path) -> Path:
    base = Path(root)
    local = base / rel
    if local.exists():
        return local
    main = main_checkout_root(base)
    if main is not None:
        fallback = main / rel
        if fallback.exists():
            return fallback
    return local


def _find_ipa_in_dir(ipa_dir: Path, preferred_name: str | None) -> Path | None:
    if preferred_name:
        preferred = ipa_dir / preferred_name
        if preferred.is_file():
            return preferred
    if not ipa_dir.is_dir():
        return None
    for candidate in sorted(ipa_dir.glob("*.ipa")):
        if candidate.is_file():
            return candidate
    return None


def resolve_default_ipa(root: Path | str, preferred_name: str | None = None) -> Path | None:
    base = Path(root)
    found = _find_ipa_in_dir(base / "ipa", preferred_name)
    if found is not None:
        return found
    main = main_checkout_root(base)
    if main is not None:
        return _find_ipa_in_dir(main / "ipa", preferred_name)
    return None


def resolve_ipa_dir(root: Path | str) -> Path:
    base = Path(root)
    local_dir = base / "ipa"
    if local_dir.is_dir() and any(p.is_file() for p in local_dir.glob("*.ipa")):
        return local_dir
    main = main_checkout_root(base)
    if main is not None:
        main_dir = main / "ipa"
        if main_dir.is_dir() and any(p.is_file() for p in main_dir.glob("*.ipa")):
            return main_dir
    return local_dir


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parent.parent)
    parser.add_argument("--default-ipa", nargs="?", const="", default=None, metavar="PREFERRED")
    args = parser.parse_args()
    if args.default_ipa is not None:
        found = resolve_default_ipa(args.root, args.default_ipa or None)
        if found is not None:
            print(found)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
