#!/usr/bin/env python3
"""Аппаратные эталоны MDFourier для калибровки звучания.

Записи и музыкальный корпус нельзя публиковать вместе с ядром: они живут в
Test/reference, который исключён из Git и релизов. Этот скрипт восстанавливает
их с официальной страницы MDFourier и распаковывает только FLAC.

    python3 scripts/references.py list
    python3 scripts/references.py fetch          # обе платформы
    python3 scripts/references.py fetch pce      # только PC Engine

Для PC Engine стимул уже генерируется локально:
    python3 scripts/mdfourier_vgm.py pce.vgm --system pce
"""

import json
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEST = ROOT / "Test" / "reference"
PAGE = "https://junkerhq.net/MDFourier/"

ARCHIVES = {
    "megadrive": "MDFourier-Genesis-SegaCD-Recordings-14062020.zip",
    "pce": "MDFourier-PCE-SCD-Recordings-14062020.zip",
}


def fetch(platform):
    target = DEST / platform
    target.mkdir(parents=True, exist_ok=True)
    name = ARCHIVES[platform]
    url = f"{PAGE}files/{name}"
    archive = target / name
    if not archive.exists():
        print(f"{platform}: скачивание {url}", flush=True)
        part = archive.with_suffix(".part")
        result = subprocess.run([
            "curl", "-sSL", "--fail", "--max-time", "300",
            "-o", str(part), url,
        ])
        if result.returncode:
            part.unlink(missing_ok=True)
            return f"{platform}: загрузка не удалась"
        part.rename(archive)
    try:
        with zipfile.ZipFile(archive) as z:
            names = [n for n in z.namelist() if n.lower().endswith(".flac")]
            z.extractall(target, members=names)
    except zipfile.BadZipFile:
        return f"{platform}: {name} не является ZIP"
    sources = target / "sources.json"
    data = json.loads(sources.read_text()) if sources.exists() else {}
    data["mdfourier"] = {"page": PAGE, "archive": name, "files": len(names)}
    sources.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    return f"{platform}: {len(names)} записей, {target}"


def main():
    command = sys.argv[1] if len(sys.argv) > 1 else "list"
    only = sys.argv[2] if len(sys.argv) > 2 else None
    if only and only not in ARCHIVES:
        sys.exit(f"известны: {', '.join(ARCHIVES)}")
    for platform in ARCHIVES:
        if only and platform != only:
            continue
        target = DEST / platform
        if command == "list":
            count = len(list(target.rglob("*.flac"))) if target.exists() else 0
            print(f"{platform:10} записей: {count:3}  {target}")
        elif command == "fetch":
            print(fetch(platform), flush=True)
        else:
            sys.exit(__doc__)


if __name__ == "__main__":
    main()
