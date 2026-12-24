#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""PocketVGM updater, pupdate-style. Lives in the ROOT of the SD card as a
file named `pocketvgm` (no extension) — on macOS double-clicking opens it in
Terminal; or run manually: python3 pocketvgm. Downloads the latest release of
M4chanic/pocketvgm and unpacks it over the card (Cores/, Assets/,
Platforms/). Your music in Assets/pocketvgm/common is kept (release files are
overwritten, everything else is left alone).

The repository is public — no token needed. If one is provided (GH_TOKEN /
GITHUB_TOKEN environment variable, or a pocketvgm_token.txt file next to the
script) it is used, which helps against GitHub API rate limits.

Run without arguments for the pupdate-style interactive menu.
Options: --force — reinstall even if the version matches;
         --tag vX.Y.Z — install a specific release instead of the latest;
         --channel stable|dev — latest stable release or prerelease;
         --index — only rebuild the music index;
         --no-index — update the core without rebuilding the index.
"""

import argparse
import io
import json
import os
import ssl
import sys
import urllib.error
import urllib.request
import zipfile

REPO = "M4chanic/pocketvgm"
API = "https://api.github.com/repos/" + REPO
DEFAULT_CHANNEL = "stable"
ROOT = os.path.dirname(os.path.abspath(__file__))
TOKEN_FILES = (os.path.join(ROOT, "pocketvgm_token.txt"),
               os.path.join(ROOT, "m4pocket_token.txt"))     # old name
VERSION_FILE = os.path.join(ROOT, ".pocketvgm_version")
OLD_VERSION_FILE = os.path.join(ROOT, ".m4pocket_version")   # old name
SETTINGS_FILE = os.path.join(ROOT, ".pocketvgm_settings.json")


class _StripAuthRedirect(urllib.request.HTTPRedirectHandler):
    """GitHub serves assets via a redirect to S3; S3 rejects the request if
    the Authorization header is still present. Drop it on redirect."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None:
            new.remove_header("Authorization")
        return new


def _ssl_context(insecure=False):
    """CA chain: use certifi when available (framework Python on macOS has no
    system CAs until Install Certificates.command has been run)."""
    if insecure:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        return ctx
    try:
        import certifi
        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        return ssl.create_default_context()


_OPENER = urllib.request.build_opener(_StripAuthRedirect())


def set_opener(insecure):
    global _OPENER
    _OPENER = urllib.request.build_opener(
        urllib.request.HTTPSHandler(context=_ssl_context(insecure)),
        _StripAuthRedirect(),
    )


def http_get(url, token, accept):
    req = urllib.request.Request(url)
    req.add_header("Accept", accept)
    req.add_header("User-Agent", "pocketvgm-updater")
    if token:
        req.add_header("Authorization", "Bearer " + token)
    return _OPENER.open(req, timeout=60)


def get_token():
    """Optional token (the repo is public): helps against API rate limits."""
    for var in ("GH_TOKEN", "GITHUB_TOKEN"):
        if os.environ.get(var):
            return os.environ[var].strip(), var + " variable"
    for path in TOKEN_FILES:
        if os.path.isfile(path):
            with open(path, "r", encoding="utf-8") as f:
                tok = f.read().strip()
            if tok:
                return tok, path
    return None, None


def pick_release(token, tag, channel="stable"):
    if tag:
        with http_get(API + "/releases/tags/" + tag, token, "application/vnd.github+json") as r:
            rel = json.load(r)
    elif channel == "dev":
        with http_get(API + "/releases?per_page=30", token, "application/vnd.github+json") as r:
            releases = json.load(r)
        rel = next((r for r in releases
                    if r.get("prerelease") and not r.get("draft")), None)
        if rel is None:
            raise SystemExit("No prerelease found")
    else:
        with http_get(API + "/releases/latest", token, "application/vnd.github+json") as r:
            rel = json.load(r)
    assets = [a for a in rel.get("assets", []) if a["name"].endswith(".zip")]
    if not assets:
        raise SystemExit("Release %s has no zip asset" % rel.get("tag_name"))
    return rel["tag_name"], assets[0]


def available_versions(token):
    with http_get(API + "/releases/latest", token,
                  "application/vnd.github+json") as r:
        stable = json.load(r)["tag_name"]
    with http_get(API + "/releases?per_page=30", token,
                  "application/vnd.github+json") as r:
        releases = json.load(r)
    dev = next((r["tag_name"] for r in releases
                if r.get("prerelease") and not r.get("draft")), None)
    return {"stable": stable, "dev": dev or "none"}


def installed_version():
    for path in (VERSION_FILE, OLD_VERSION_FILE):
        try:
            with open(path, "r", encoding="utf-8") as f:
                return f.read().strip()
        except OSError:
            continue
    return None


def load_settings():
    settings = {"channel": DEFAULT_CHANNEL, "insecure": False}
    try:
        with open(SETTINGS_FILE, "r", encoding="utf-8") as f:
            saved = json.load(f)
        if saved.get("channel") in ("stable", "dev"):
            settings["channel"] = saved["channel"]
        settings["insecure"] = bool(saved.get("insecure", False))
    except (OSError, ValueError, TypeError):
        pass
    return settings


def save_settings(settings):
    try:
        with open(SETTINGS_FILE, "w", encoding="utf-8") as f:
            json.dump(settings, f, indent=2)
            f.write("\n")
    except OSError as e:
        print("Warning: cannot save settings: %s" % e)


def download(asset, token):
    print("Downloading %s (%.1f MB)..." % (asset["name"], asset["size"] / 1e6))
    # asset url via the API + Accept: octet-stream also works for private repos
    with http_get(asset["url"], token, "application/octet-stream") as r:
        return r.read()


def extract(data):
    n = 0
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for m in z.infolist():
            name = m.filename
            if name.startswith("/") or ".." in name.replace("\\", "/").split("/"):
                raise SystemExit("Suspicious path in archive: " + name)
            z.extract(m, ROOT)
            if not name.endswith("/"):
                n += 1
    return n


def migrate_old_core():
    """Migrate from the old core name agg23.RISCV/riscv -> M4chanic.PocketVGM."""
    old_core = os.path.join(ROOT, "Cores", "agg23.RISCV")
    old_assets = os.path.join(ROOT, "Assets", "riscv", "common")
    if not os.path.isdir(old_core) and not os.path.isdir(old_assets):
        return
    print("Found the old core agg23.RISCV (before the rename to M4chanic.PocketVGM).")
    ans = input("Move music to Assets/pocketvgm/common and remove the old core? [y/N]: ")
    if not ans.strip().lower().startswith("y"):
        print("Left as is; the music can be moved manually.")
        return
    import shutil
    new_assets = os.path.join(ROOT, "Assets", "pocketvgm", "common")
    os.makedirs(new_assets, exist_ok=True)
    if os.path.isdir(old_assets):
        for name in os.listdir(old_assets):
            src = os.path.join(old_assets, name)
            dst = os.path.join(new_assets, name)
            if name == "boot.bin" or os.path.exists(dst):
                continue
            shutil.move(src, dst)
        shutil.rmtree(os.path.join(ROOT, "Assets", "riscv"), ignore_errors=True)
    shutil.rmtree(old_core, ignore_errors=True)
    for p in (os.path.join(ROOT, "Platforms", "riscv.json"),
              os.path.join(ROOT, "Platforms", "_images", "riscv.bin")):
        try:
            os.remove(p)
        except OSError:
            pass
    print("Migration done: music in Assets/pocketvgm/common, old core removed.")


MUSIC_DIR = os.path.join(ROOT, "Assets", "pocketvgm", "common")
# .sid и .mid убраны вместе со слотом Computer: плейлист из них ядро
# всё равно не откроет.
PLAYABLE = (".vgm", ".vgz", ".gym", ".nsf", ".gbs", ".spc")


def _natural(name):
    """Sort key that puts 9 before 10 even without zero padding."""
    out, digits = [], ""
    for ch in name.lower():
        if ch.isdigit():
            digits += ch
        else:
            if digits:
                out.append((1, int(digits), ""))
                digits = ""
            out.append((0, 0, ch))
    if digits:
        out.append((1, int(digits), ""))
    return out


def make_playlists(quiet=False):
    """Write playlist.m3u into every music folder that has none.

    The core cannot do this itself: APF gives a core nine commands and
    none of them lists a directory, so a core only ever learns the one
    path the user picked. It does look for playlist.m3u next to an
    opened track, so writing that file here is what makes left/right and
    the Select browser work on a folder of loose files.

    A folder that already holds any .m3u is left alone — that playlist
    is someone's own ordering and outranks a generated one.
    """
    if not os.path.isdir(MUSIC_DIR):
        return 0
    written = 0
    for folder, _dirs, files in os.walk(MUSIC_DIR):
        if any(f.lower().endswith(".m3u") for f in files):
            continue
        tunes = sorted((f for f in files if f.lower().endswith(PLAYABLE)),
                       key=_natural)
        if len(tunes) < 2:
            continue          # одиночному файлу список ни к чему
        path = os.path.join(folder, "playlist.m3u")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(tunes) + "\n")
        written += 1
        if not quiet:
            rel = os.path.relpath(path, ROOT)
            print("  playlist: %s (%d tracks)" % (rel, len(tunes)))
    return written


INDEX_NAME = "index.txt"


def make_index(quiet=False):
    """Write one index of every tune on the card: Assets/pocketvgm/common/index.txt.

    One path per line, relative to that folder, forward slashes, folders
    and files in natural order (9 before 10). The core opens this file by
    name when a tune starts, finds the line the tune's own path ends
    with, and takes the other lines of the same folder as its neighbours.
    That is what makes left/right and the Select browser walk a folder
    without a playlist in it — APF gives a core no way to list a
    directory, so somebody has to, and this is the one file that does it
    for the whole card.
    """
    if not os.path.isdir(MUSIC_DIR):
        return 0
    lines = []
    for folder, dirs, files in os.walk(MUSIC_DIR):
        dirs.sort(key=_natural)
        tunes = sorted((f for f in files
                        if f.lower().endswith(PLAYABLE) and not f.startswith("._")),
                       key=_natural)
        rel = os.path.relpath(folder, MUSIC_DIR).replace(os.sep, "/")
        for t in tunes:
            lines.append(t if rel == "." else rel + "/" + t)
    path = os.path.join(MUSIC_DIR, INDEX_NAME)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("# PocketVGM index: one tune per line, relative to this folder. "
                "Written by pocketvgm_update.py; run it again after adding music.\n")
        f.write("\n".join(lines) + "\n")
    if not quiet:
        print("  index: %s (%d tunes)" % (os.path.relpath(path, ROOT), len(lines)))
    return len(lines)


def update_core(channel, tag=None, force=False, insecure=False, rebuild_index=False):
    set_opener(insecure)
    token, source = get_token()
    if token:
        print("Token: %s...%s (%s)" % (token[:8], token[-4:], source))

    try:
        tag, asset = pick_release(token, tag, channel)
    except urllib.error.HTTPError as e:
        if e.code == 401:
            raise SystemExit("GitHub replied 401: the token is invalid "
                             "(typo, revoked or expired).")
        if e.code == 403:
            raise SystemExit("GitHub replied 403 — likely an API rate limit.\n"
                             "Wait a bit, or put a GitHub token into "
                             "pocketvgm_token.txt (any token, no special scopes).")
        if e.code == 404:
            raise SystemExit("GitHub replied 404 — release/repository not found.")
        raise
    except urllib.error.URLError as e:
        if "CERTIFICATE_VERIFY_FAILED" in str(e):
            raise SystemExit(
                "Python TLS certificates are not set up (typical for the "
                "python.org build on macOS).\nOptions:\n"
                "  1) run: /Applications/Python*/Install Certificates.command\n"
                "  2) pip3 install certifi\n"
                "  3) retry with --insecure (no certificate verification)")
        raise

    cur = installed_version()
    print("Installed: %s, available: %s" % (cur or "nothing", tag))
    updated = False
    if cur == tag and not force:
        print("Core is already up to date.")
    else:
        n = extract(download(asset, token))
        with open(VERSION_FILE, "w", encoding="utf-8") as f:
            f.write(tag + "\n")
        try:
            os.remove(OLD_VERSION_FILE)
        except OSError:
            pass
        migrate_old_core()
        updated = True
        print("Core installed: %s, files extracted: %d, card: %s" % (tag, n, ROOT))

    made = make_index() if rebuild_index else 0
    if made:
        print("Index written: %d tunes — open any tune and D-pad left/right "
              "walks its folder." % made)
    print("Insert the SD card into the Pocket — core M4chanic.PocketVGM, "
          "music in Assets/pocketvgm/common.")
    return updated


def choose(options):
    for i, label in enumerate(options, 1):
        print("  %d. %s" % (i, label))
    while True:
        ans = input("Select [0=back]: ").strip()
        if ans == "0":
            return 0
        try:
            choice = int(ans)
            if 1 <= choice <= len(options):
                return choice
        except ValueError:
            pass
        print("Enter a number from 1 to %d, or 0 to go back." % len(options))


def pause():
    input("\nPress Enter to return to the menu...")


def menu_action(action):
    try:
        action()
    except SystemExit as e:
        if e.code:
            print("Error: %s" % e.code)
    except (urllib.error.URLError, OSError) as e:
        print("Error: %s" % e)
    pause()


def maintenance_menu(settings):
    while True:
        print("\nPocket Maintenance")
        choice = choose([
            "Reinstall Core (force, even if the version matches)",
            "Install Specific Release",
            "Write Legacy playlist.m3u Files",
            "Go Back",
        ])
        if choice == 1:
            menu_action(lambda: update_core(settings["channel"], force=True,
                                            insecure=settings["insecure"]))
        elif choice == 2:
            tag = input("Release tag (for example v0.2.51, empty=cancel): ").strip()
            if tag:
                if not tag.startswith("v"):
                    tag = "v" + tag
                menu_action(lambda: update_core(settings["channel"], tag=tag, force=True,
                                                insecure=settings["insecure"]))
        elif choice == 3:
            n = make_playlists()
            print("Playlists written: %d" % n if n else
                  "Nothing to do: every folder already has a playlist or one tune.")
            pause()
        else:
            return


def settings_menu(settings):
    while True:
        print("\nSettings")
        choice = choose([
            "Release Channel: %s" % settings["channel"],
            "TLS Certificate Verification: %s" %
                ("off (insecure)" if settings["insecure"] else "on"),
            "Go Back",
        ])
        if choice == 1:
            settings["channel"] = "dev" if settings["channel"] == "stable" else "stable"
            save_settings(settings)
            print("Channel saved: %s" % settings["channel"])
        elif choice == 2:
            settings["insecure"] = not settings["insecure"]
            save_settings(settings)
            if settings["insecure"]:
                print("Warning: TLS certificate verification is disabled.")
            else:
                print("TLS certificate verification is enabled.")
        else:
            return


def interactive_menu(settings, versions):
    try:
        while True:
            print("\nPocketVGM Updater")
            print("  Installed: %s | Channel: %s" %
                  (installed_version() or "nothing", settings["channel"]))
            print("  Available: stable %s | prerelease %s" %
                  (versions["stable"], versions["dev"]))
            print("  Card: %s" % ROOT)
            choice = choose([
                "Update All (core + music index)",
                "Update Core",
                "Rebuild Music Index",
                "Pocket Maintenance",
                "Settings",
                "Exit",
            ])
            if choice == 1:
                menu_action(lambda: update_core(settings["channel"], rebuild_index=True,
                                                insecure=settings["insecure"]))
            elif choice == 2:
                menu_action(lambda: update_core(settings["channel"],
                                                insecure=settings["insecure"]))
            elif choice == 3:
                n = make_index()
                print("Index written: %d tunes" % n if n else
                      "No music found under %s" % MUSIC_DIR)
                pause()
            elif choice == 4:
                maintenance_menu(settings)
            elif choice == 5:
                settings_menu(settings)
            else:
                return
    except (EOFError, KeyboardInterrupt):
        print("\nExit.")


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")
    ap = argparse.ArgumentParser(description="Update the PocketVGM core on the SD card")
    ap.add_argument("--force", action="store_true",
                    help="reinstall even if the version matches")
    ap.add_argument("--tag", help="specific release (vX.Y.Z) instead of the latest")
    ap.add_argument("--channel", choices=("stable", "dev"), default=None,
                    help="override the saved stable/dev release channel")
    ap.add_argument("--insecure", action="store_true",
                    help="skip TLS certificate verification (when macOS CAs are not set up)")
    ap.add_argument("--index", action="store_true",
                    help="only rebuild the music index, do not update")
    ap.add_argument("--no-index", action="store_true",
                    help="update the core without rebuilding the music index")
    ap.add_argument("--playlists", action="store_true",
                    help="write playlist.m3u into music folders instead (the old way)")
    args = ap.parse_args()
    settings = load_settings()
    if len(sys.argv) == 1:
        set_opener(settings["insecure"])
        token, _source = get_token()
        try:
            versions = available_versions(token)
        except (urllib.error.URLError, OSError, ValueError, KeyError) as e:
            print("Could not check available releases: %s" % e)
            versions = {"stable": "unknown", "dev": "unknown"}
        interactive_menu(settings, versions)
        return
    if args.index:
        n = make_index()
        print("Index written: %d tunes" % n if n else "No music found under %s" % MUSIC_DIR)
        return
    if args.playlists:
        n = make_playlists()
        print("Playlists written: %d" % n if n else
              "Nothing to do: every folder already has a playlist or one tune.")
        return
    update_core(args.channel or settings["channel"], tag=args.tag, force=args.force,
                insecure=args.insecure or settings["insecure"],
                rebuild_index=not args.no_index)


if __name__ == "__main__":
    main()
