"""Game version: one source of truth, semantic versioning, changelog.

The version lives in project.godot (application/config/version); the game reads it at run time
(ProjectSettings), the web build writes it into version.json, CHANGELOG.md keeps the history.

    py tools/bump_version.py show                 # current version
    py tools/bump_version.py patch                # 1.2.3 -> 1.2.4  fixes, balance, small tweaks
    py tools/bump_version.py minor                # 1.2.3 -> 1.3.0  new content or features
    py tools/bump_version.py major                # 1.2.3 -> 2.0.0  saves / multiplayer protocol break, big overhaul
    py tools/bump_version.py set 1.4.0            # exact version
    py tools/bump_version.py note "Текст"         # add a line under "Не выпущено" in the changelog

A bump moves everything under "## [Не выпущено]" into a new "## [X.Y.Z] — date" section, so write
the notes first (note ...) or edit CHANGELOG.md by hand, then bump.
"""
import datetime
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROJECT = ROOT / "project.godot"
CHANGELOG = ROOT / "CHANGELOG.md"
UNRELEASED = "## [Не выпущено]"
KEY = re.compile(r'^config/version="([^"]*)"$', re.M)


def current() -> str:
    found = KEY.search(PROJECT.read_text(encoding="utf-8"))
    return found.group(1) if found else "0.0.0"


def write_version(version: str) -> None:
    text = PROJECT.read_text(encoding="utf-8")
    if KEY.search(text):
        text = KEY.sub(f'config/version="{version}"', text, count=1)
    else:
        text = text.replace('[application]\n', f'[application]\n\nconfig/version="{version}"\n', 1)
    PROJECT.write_text(text, encoding="utf-8", newline="\n")


def bumped(version: str, part: str) -> str:
    major, minor, patch = (int(n) for n in version.split("."))
    if part == "major":
        return f"{major + 1}.0.0"
    if part == "minor":
        return f"{major}.{minor + 1}.0"
    return f"{major}.{minor}.{patch + 1}"


def changelog() -> str:
    if CHANGELOG.exists():
        return CHANGELOG.read_text(encoding="utf-8")
    return f"# Журнал изменений\n\n{UNRELEASED}\n"


def release_notes(version: str) -> None:
    text = changelog()
    if f"## [{version}]" in text:
        return          # already released (set to an existing version)
    if UNRELEASED not in text:
        text = text.replace("\n## [", f"\n{UNRELEASED}\n\n## [", 1)
    head, rest = text.split(UNRELEASED, 1)
    following = rest.find("\n## [")
    notes = (rest if following < 0 else rest[:following]).strip()
    tail = "" if following < 0 else rest[following:]
    if not notes:
        notes = "- Без описания."
    today = datetime.date.today().isoformat()
    text = f"{head}{UNRELEASED}\n\n## [{version}] — {today}\n\n{notes}\n{tail}"
    CHANGELOG.write_text(text.rstrip() + "\n", encoding="utf-8", newline="\n")


def add_note(line: str) -> None:
    text = changelog()
    if UNRELEASED not in text:
        text = text.replace("\n## [", f"\n{UNRELEASED}\n\n## [", 1) if "\n## [" in text else text + f"\n{UNRELEASED}\n"
    head, rest = text.split(UNRELEASED, 1)
    following = rest.find("\n## [")
    block = (rest if following < 0 else rest[:following]).rstrip()
    tail = "" if following < 0 else rest[following:]
    text = f"{head}{UNRELEASED}{block}\n- {line}\n{tail}"
    CHANGELOG.write_text(text, encoding="utf-8", newline="\n")


def main() -> None:
    args = sys.argv[1:]
    if not args or args[0] == "show":
        print(current())
        return
    command = args[0]
    if command == "note":
        add_note(" ".join(args[1:]))
        print("note added")
        return
    if command == "set":
        version = args[1]
    elif command in ("major", "minor", "patch"):
        version = bumped(current(), command)
    else:
        sys.exit(__doc__)
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        sys.exit(f"not a version: {version}")
    old = current()
    write_version(version)
    release_notes(version)
    print(f"{old} -> {version}")


if __name__ == "__main__":
    main()
