"""Build and publish a Heatpaper release. Installed apps pick it up automatically.

  python tools/release.py 1.0.1 --notes "Faster wallpaper, bug fixes"
      bumps pubspec.yaml to 1.0.1+<next build>, builds signed APKs, commits,
      tags v1.0.1, pushes, and creates the GitHub Release with latest.json.

  python tools/release.py 1.0.1 --notes "..." --local http://10.0.2.2:8000
      same build, but writes everything to build/release/ with URLs pointing at
      a local web server (for testing the updater on the emulator). Publishes nothing.

Every release MUST be signed with the same key (android/key.properties) or
phones refuse the update. Keep a backup of that key.
"""
import argparse
import os
import hashlib
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REPO = "mallesh-bot/Heatpaper"
ABIS = ["arm64-v8a", "armeabi-v7a", "x86_64"]
FLUTTER = shutil.which("flutter") or "flutter"
ISCC = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs" / "Inno Setup 6" / "ISCC.exe"


def run(*cmd, **kw):
    print("+", " ".join(cmd))
    subprocess.run(cmd, cwd=ROOT, check=True, shell=(sys.platform == "win32" and cmd[0] == FLUTTER), **kw)


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("version", help="e.g. 1.0.1")
    ap.add_argument("--notes", default="", help="What's new (shown in the update dialog)")
    ap.add_argument("--local", metavar="BASE_URL", help="test mode: no git, no GitHub")
    ap.add_argument("--no-windows", action="store_true", help="skip the Windows installer")
    a = ap.parse_args()

    if not re.fullmatch(r"\d+\.\d+\.\d+", a.version):
        sys.exit("version must look like 1.2.3")
    if not a.no_windows and not ISCC.exists():
        sys.exit(f"Inno Setup not found at {ISCC} (winget install JRSoftware.InnoSetup), or pass --no-windows")
    if not (ROOT / "android" / "key.properties").exists():
        sys.exit("android/key.properties missing: release builds must use the Heatpaper signing key")

    pubspec = ROOT / "pubspec.yaml"
    text = pubspec.read_text(encoding="utf-8")
    m = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$", text, re.M)
    if not m:
        sys.exit("couldn't read version from pubspec.yaml")
    old_build = int(m.group(2))
    build = old_build + 1
    tag = f"v{a.version}"

    if not a.local:
        if subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True).stdout.strip():
            sys.exit("commit or stash your changes first")
        if subprocess.run(["git", "rev-parse", "-q", "--verify", f"refs/tags/{tag}"], cwd=ROOT, capture_output=True).returncode == 0:
            sys.exit(f"tag {tag} already exists")

    pubspec.write_text(text[: m.start()] + f"version: {a.version}+{build}" + text[m.end():], encoding="utf-8")

    # Same versionCode for every ABI (no 1000*abi offset), so any APK can update any other.
    # Google sign-in clients (the desktop one has a secret, so it lives outside the repo next to the signing key).
    google = Path.home() / ".heatpaper" / "google.json"
    if not google.exists():
        sys.exit(f"Missing {google}: the Google sign-in client IDs for sync. Restore it from the key backup.")
    defines = [f"--dart-define-from-file={google}"]
    common = ["--release", f"--build-name={a.version}", f"--build-number={build}", "-P", "force-version-code-ignoring-abi=true", *defines]
    try:
        run(FLUTTER, "build", "apk", "--split-per-abi", *common)
        run(FLUTTER, "build", "apk", *common)
        if not a.no_windows:
            run(FLUTTER, "build", "windows", "--release", f"--build-name={a.version}", f"--build-number={build}", *defines)
    except subprocess.CalledProcessError:
        pubspec.write_text(text, encoding="utf-8")
        raise

    apk_dir = ROOT / "build" / "app" / "outputs" / "flutter-apk"
    out = ROOT / "build" / "release"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    files = {abi: apk_dir / f"app-{abi}-release.apk" for abi in ABIS}
    files["universal"] = apk_dir / "app-release.apk"

    base = a.local.rstrip("/") if a.local else f"https://github.com/{REPO}/releases/download/{tag}"
    android = {}
    for key, src in files.items():
        name = "Heatpaper.apk" if key == "universal" else f"Heatpaper-{a.version}-{key}.apk"
        dst = out / name
        shutil.copy2(src, dst)
        android[key] = {"url": f"{base}/{name}", "sha256": sha256(dst), "size": dst.stat().st_size}

    manifest = {"version": a.version, "build": build, "notes": a.notes, "android": android}

    # Galaxy Store copy: same app and key, minus the self-updater (the store updates it).
    # Built after the copies above because it overwrites app-release.apk. Not uploaded to GitHub.
    store_dir = ROOT / "build" / "store"
    shutil.rmtree(store_dir, ignore_errors=True)
    store_dir.mkdir(parents=True)
    run(FLUTTER, "build", "apk", *common, "-P", "store=galaxy", "--dart-define=STORE=galaxy")
    shutil.copy2(apk_dir / "app-release.apk", store_dir / f"Heatpaper-{a.version}-galaxy.apk")

    # Web version (iPhone and any browser), served by Cloudflare Pages from docs/app.
    if not a.local:
        run(FLUTTER, "build", "web", "--release", "--no-wasm-dry-run", "--base-href", "/app/",
            f"--build-name={a.version}", f"--build-number={build}", *defines)
        web_out = ROOT / "docs" / "app"
        shutil.rmtree(web_out, ignore_errors=True)
        shutil.copytree(ROOT / "build" / "web", web_out, ignore=shutil.ignore_patterns("*.map", "*.symbols"))
        subprocess.run(["git", "checkout", "analysis_options.yaml"], cwd=ROOT)  # flutter build web rewrites it

    if not a.no_windows:
        run(str(ISCC), "/Q", f"/DAppVersion={a.version}", f"/DOutputDir={out}", str(ROOT / "windows" / "installer" / "heatpaper.iss"))
        setup = out / "Heatpaper-Setup.exe"
        manifest["windows"] = {"url": f"{base}/Heatpaper-Setup.exe", "sha256": sha256(setup), "size": setup.stat().st_size}
    (out / "latest.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(json.dumps(manifest, indent=2))

    if a.local:
        pubspec.write_text(text, encoding="utf-8")  # test builds don't move the real version
        print(f"\nLocal release in {out}. Serve it with:  python -m http.server 8000 -d build/release")
        return

    run("git", "add", "pubspec.yaml", "docs/app")
    run("git", "commit", "-m", f"Release {a.version}")
    run("git", "tag", tag)
    run("git", "push", "origin", "HEAD", tag)
    assets = [str(p) for p in sorted(out.iterdir())]
    run("gh", "release", "create", tag, *assets, "--repo", REPO, "--title", f"Heatpaper {a.version}",
        "--notes", a.notes or f"Heatpaper {a.version}", "--latest")
    print("\nPublished. Download links for friends:")
    print(f"  Android: https://github.com/{REPO}/releases/latest/download/Heatpaper.apk")
    if not a.no_windows:
        print(f"  Windows: https://github.com/{REPO}/releases/latest/download/Heatpaper-Setup.exe")
    print(f"  Mac (GitHub adds it a few minutes later): https://github.com/{REPO}/releases/latest/download/Heatpaper-macOS.zip")
    print(f"\nGalaxy Store: upload the APK in {store_dir} (Seller Portal > Heatpaper > Binary)")


if __name__ == "__main__":
    main()
