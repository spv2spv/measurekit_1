#!/usr/bin/env python3
"""Проверка iOS-проекта перед push в CI. Работает без macOS и без зависимостей.

Ловит ровно тот класс ошибок, из-за которого первый прогон CI падал бы уже
после оплаченных минут macOS-раннера:

  * недопустимый SWIFT_VERSION (Xcode принимает только 4.0/4.2/5.0/6.0);
  * путь артефакта не совпадает с PRODUCT_NAME;
  * отсутствующие каталоги исходников / Info.plist;
  * отсутствующие обязательные ключи Info.plist;
  * схема, на которую ссылается workflow, не объявлена в project.yml.

Usage: python tools/preflight_ios.py [--root <repo>]
Exit code 0 — всё сходится, 1 — есть ошибки.
"""
import plistlib
import re
import sys
from pathlib import Path

SWIFT_VERSION_OK = {"4.0", "4.2", "5.0", "6.0"}

REQUIRED_PLIST_KEYS = [
    "CFBundleIdentifier",
    "CFBundleExecutable",
    "CFBundlePackageType",
    "CFBundleShortVersionString",
    "CFBundleVersion",
    "NSBluetoothAlwaysUsageDescription",
    "UIRequiredDeviceCapabilities",
]


def read(p: Path) -> str:
    return p.read_text(encoding="utf-8", errors="replace")


def check(root: Path) -> list[str]:
    errors: list[str] = []

    project_yml = root / "project.yml"
    workflow = root / ".github" / "workflows" / "ios.yml"
    plist = root / "App" / "MeasureKitApp" / "Resources" / "Info.plist"

    if not project_yml.exists():
        return [f"нет {project_yml}"]
    proj = read(project_yml)

    # 1. SWIFT_VERSION
    versions = set(re.findall(r'SWIFT_VERSION:\s*"?([0-9.]+)"?', proj))
    for v in sorted(versions - SWIFT_VERSION_OK):
        errors.append(
            f'SWIFT_VERSION "{v}" недопустим: Xcode принимает '
            f'{", ".join(sorted(SWIFT_VERSION_OK))}'
        )

    # 2. PRODUCT_NAME и путь артефакта в workflow
    m = re.search(r'PRODUCT_NAME:\s*"?([A-Za-z0-9_]+)"?', proj)
    product = m.group(1) if m else None
    if product and workflow.exists():
        wf = read(workflow)
        for path in re.findall(r"path:\s*(\S+)", wf):
            if path.startswith("artifacts/") and path.endswith(".app") and "*" not in path:
                expected = f"artifacts/{product}.app"
                if path != expected:
                    errors.append(
                        f"артефакт в workflow: {path}, а PRODUCT_NAME даёт {expected}"
                    )

    # 3. каталоги исходников из project.yml
    for src in re.findall(r"- path:\s*(\S+)", proj):
        if src.startswith("."):
            continue
        if not (root / src).exists():
            errors.append(f"в project.yml указан несуществующий путь: {src}")

    # 4. Info.plist
    m = re.search(r"INFOPLIST_FILE:\s*(\S+)", proj)
    plist_path = root / m.group(1) if m else plist
    if not plist_path.exists():
        errors.append(f"нет Info.plist: {plist_path}")
    else:
        try:
            data = plistlib.loads(plist_path.read_bytes())
        except Exception as exc:  # noqa: BLE001
            errors.append(f"Info.plist не парсится: {exc}")
            data = {}
        for key in REQUIRED_PLIST_KEYS:
            if key not in data:
                errors.append(f"в Info.plist нет обязательного ключа {key}")
        if "bluetooth-le" not in (data.get("UIRequiredDeviceCapabilities") or []):
            errors.append("в UIRequiredDeviceCapabilities нет bluetooth-le")

    # 5. схемы из workflow объявлены в project.yml
    if workflow.exists():
        wf = read(workflow)
        schemes = set(re.findall(r"-scheme\s+(\S+)", wf))
        declared = set(re.findall(r"^  ([A-Za-z0-9_]+):\s*$", proj, re.M))
        for scheme in sorted(schemes - declared):
            errors.append(f"workflow собирает схему {scheme}, её нет в project.yml")

    # 6. цели Swift Package на месте
    pkg = root / "Package.swift"
    if not pkg.exists():
        errors.append("нет Package.swift")
    else:
        for name in re.findall(r'\.target\(name:\s*"([^"]+)"', read(pkg)):
            if not (root / "Sources" / name).is_dir():
                errors.append(f"нет каталога Sources/{name}")

    return errors


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:  # noqa: BLE001 — старые интерпретаторы без reconfigure
        pass
    root = Path(__file__).resolve().parent.parent
    if "--root" in sys.argv:
        root = Path(sys.argv[sys.argv.index("--root") + 1]).resolve()
    errors = check(root)
    if errors:
        print(f"FAIL — {len(errors)} проблем(ы):")
        for e in errors:
            print("  -", e)
        return 1
    print("PASS — конфигурация iOS-сборки согласована")
    return 0


if __name__ == "__main__":
    sys.exit(main())
