#!/usr/bin/env python3
"""Non-destructive repository integrity checks used locally and in CI."""

from __future__ import annotations

import json
import re
import sys
import urllib.parse
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]


class VaultSafeLoader(yaml.SafeLoader):
    """Parse Ansible Vault scalars without decrypting them."""


def _vault_constructor(loader: VaultSafeLoader, node: yaml.Node) -> str:
    return loader.construct_scalar(node)


VaultSafeLoader.add_constructor("!vault", _vault_constructor)


def relative(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def validate_yaml(errors: list[str]) -> int:
    count = 0
    for path in sorted(ROOT.rglob("*")):
        if path.suffix.lower() not in {".yml", ".yaml"}:
            continue
        count += 1
        try:
            list(yaml.load_all(path.read_text(encoding="utf-8"), Loader=VaultSafeLoader))
        except Exception as exc:  # noqa: BLE001 - aggregate diagnostics
            errors.append(f"YAML {relative(path)}: {exc}")
    return count


def validate_json(errors: list[str]) -> int:
    count = 0
    for path in sorted(ROOT.rglob("*.json")):
        count += 1
        try:
            json.loads(path.read_text(encoding="utf-8"))
        except Exception as exc:  # noqa: BLE001
            errors.append(f"JSON {relative(path)}: {exc}")
    return count


def validate_python(errors: list[str]) -> int:
    count = 0
    for base in (ROOT / "app", ROOT / "scripts"):
        if not base.exists():
            continue
        for path in sorted(base.rglob("*.py")):
            count += 1
            try:
                source = path.read_text(encoding="utf-8")
                compile(source, str(path), "exec")
            except (SyntaxError, UnicodeError) as exc:
                errors.append(f"Python {relative(path)}: {exc}")
    return count


def validate_markdown_links(errors: list[str]) -> int:
    count = 0
    link_pattern = re.compile(r"(?<!!)\[[^\]]*\]\(([^)]+)\)")

    for path in sorted(ROOT.rglob("*.md")):
        text = path.read_text(encoding="utf-8")
        in_fence = False
        offset = 0
        for line_number, line in enumerate(text.splitlines(keepends=True), 1):
            if line.lstrip().startswith("```"):
                in_fence = not in_fence
                offset += len(line)
                continue
            if in_fence:
                offset += len(line)
                continue

            for match in link_pattern.finditer(line):
                count += 1
                raw = match.group(1).strip()
                if not raw or raw.startswith(("#", "http://", "https://", "mailto:")):
                    continue
                target_text = urllib.parse.unquote(raw.split("#", 1)[0])
                target = (path.parent / target_text).resolve()
                try:
                    target.relative_to(ROOT)
                except ValueError:
                    continue
                if not target.exists():
                    errors.append(
                        f"Markdown {relative(path)}:{line_number}: missing target {raw}"
                    )
            offset += len(line)
    return count


def validate_forbidden_artifacts(errors: list[str]) -> int:
    forbidden_exact = {
        ".env",
        "backend.hcl",
        "terraform.tfvars",
        "id_rsa",
        "id_ed25519",
    }
    forbidden_suffixes = (
        ".tfstate",
        ".tfstate.backup",
        ".pem",
        ".key",
        ".pfx",
        ".p12",
    )
    checked = 0

    for path in sorted(ROOT.rglob("*")):
        if not path.is_file():
            continue
        checked += 1
        rel = path.relative_to(ROOT)
        parts = set(rel.parts)
        name = path.name

        if name == ".env.example" or name.endswith(".example"):
            continue
        if ".git" in parts:
            continue
        if ".terraform" in parts or ".aegis" in parts or "__pycache__" in parts:
            errors.append(f"Forbidden generated path: {rel.as_posix()}")
            continue
        if name.endswith(".pyc"):
            errors.append(f"Forbidden generated artifact: {rel.as_posix()}")
            continue
        if name in forbidden_exact or name.endswith(forbidden_suffixes):
            errors.append(f"Forbidden sensitive artifact: {rel.as_posix()}")

    return checked


def validate_required_files(errors: list[str]) -> int:
    required = (
        "README.md",
        "ARCHITECTURE.md",
        "CONTRIBUTORS.md",
        "SECURITY.md",
        "CONTRIBUTING.md",
        "docs/KNOWN_LIMITATIONS.md",
        ".github/workflows/quality.yml",
        ".github/workflows/security.yml",
    )
    for item in required:
        if not (ROOT / item).exists():
            errors.append(f"Required file is missing: {item}")
    return len(required)


def main() -> int:
    errors: list[str] = []
    stats = {
        "yaml": validate_yaml(errors),
        "json": validate_json(errors),
        "python": validate_python(errors),
        "markdown_links": validate_markdown_links(errors),
        "files": validate_forbidden_artifacts(errors),
        "required": validate_required_files(errors),
    }

    if errors:
        print("Repository validation failed:", file=sys.stderr)
        for error in errors:
            print(f"- {error}", file=sys.stderr)
        return 1

    print("Repository validation passed.")
    print(
        "Checked: "
        + ", ".join(f"{name}={value}" for name, value in stats.items())
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
