"""Check that every skills/*/SKILL.md has frontmatter with a matching name and a description."""

import sys
from pathlib import Path


def frontmatter(text: str) -> dict[str, str]:
    """Return the top-level keys of a SKILL.md frontmatter block, with folded values joined."""
    lines = text.splitlines()
    if not lines or lines[0] != "---":
        return {}
    fields: dict[str, str] = {}
    key = None
    for line in lines[1:]:
        if line == "---":
            return fields
        if line and not line[0].isspace() and ":" in line:
            key, _, value = line.partition(":")
            key = key.strip()
            fields[key] = value.strip().lstrip(">|").strip()
        elif key:
            fields[key] = f"{fields[key]} {line.strip()}".strip()
    return {}


def main() -> int:
    errors = []
    for skill in sorted(Path("skills").glob("*/SKILL.md")):
        fields = frontmatter(skill.read_text(encoding="utf-8"))
        if not fields:
            errors.append(f"{skill}: no frontmatter between --- lines")
            continue
        if fields.get("name") != skill.parent.name:
            errors.append(f"{skill}: name {fields.get('name')!r} does not match folder {skill.parent.name!r}")
        if not fields.get("description"):
            errors.append(f"{skill}: no description")
    for error in errors:
        print(error)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
