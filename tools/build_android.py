"""Build the two public Android editions. Requires flutter pub get and Android build tools."""

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import zipfile


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build/app/outputs/apk/release"
ABIS = ("universal", "armeabi-v7a", "arm64-v8a", "x86_64")


def build_tools():
    sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
    if not sdk:
        props = (ROOT / "android/local.properties").read_text()
        sdk = re.search(r"^sdk\.dir=(.+)$", props, re.M)[1].strip()
    versions = [p for p in (Path(sdk) / "build-tools").iterdir()
                if re.fullmatch(r"\d+\.\d+\.\d+", p.name)]
    return max(versions, key=lambda p: tuple(map(int, p.name.split("."))))


def verify(apk, edition, abi, code, tools, require_signed, *, dragon=True):
    def check(ok, issue):
        if not ok:
            raise SystemExit(f"{apk.name}: {issue}")

    def read(tool, *args):
        return subprocess.check_output([tools / tool, *args], text=True, errors="replace")

    package = "com.github.gwx90.revenera." + edition
    info = read("aapt", "dump", "badging", apk)
    check(f"package: name='{package}' versionCode='{code}'" in info, "wrong package or version")
    check(f"application-label:'ReVenera {edition.upper()}'" in info, "wrong launcher label")
    resources = read("aapt2", "dump", "resources", apk)
    check(not re.search(r"string/(google_api_key|google_app_id|gcm_defaultSenderId|project_id)\b",
                        resources), "private Firebase configuration in public APK")
    alternate = "dragon" if dragon else "classic"
    check(re.search(rf'string/alternate_icon_id\s+\(\) "{alternate}"', resources),
          "wrong artwork variant")
    for layer in ("color", "mono"):
        check((f"drawable/ic_dragon_{layer}" in resources) == dragon,
              f"unexpected dragon {layer} layer")
    if not dragon:
        check("/ic_dragon_" not in resources, "non-commercial artwork in stripped build")
    manifest = read("aapt", "dump", "xmltree", apk, "AndroidManifest.xml")
    for alias in ("LauncherWrite", "LauncherAlternate", "LauncherDragon"):
        check(f"com.github.wgh136.venera.{alias}" in manifest, f"missing {alias}")
    check("androidx.work.WorkManagerInitializer" in manifest, "missing WorkManager")
    check("FirebaseInitProvider" not in manifest, "automatic Firebase initialization")
    with zipfile.ZipFile(apk) as archive:
        names = archive.namelist()
        arch = {n.split("/")[1] for n in names if n.startswith("lib/") and n.endswith("/libapp.so")}
        check(arch == (set(ABIS[1:]) if abi == "universal" else {abi}), "wrong native libraries")
        check(not any(Path(n).name in ("google-services.json", "revenera_push.json")
                      for n in names), "private file")
        if require_signed:
            # Flutter can embed the generated registrant URI, and native libraries
            # can embed the local Cargo registry path. Inspect the actual binaries.
            for name in names:
                if name.startswith("lib/") and name.endswith(".so"):
                    check(not re.search(rb"/(?:Users|home)/(?!runner/)[^/\x00]+/",
                                        archive.read(name)),
                          f"personal home path in {name}. Build outside your home directory")
        if edition == "foss":
            check(not re.search(r"com\.google\.(firebase|android\.(gms|c2dm|play))|FollowMessagingService",
                                manifest), "FCM or Play services in manifest")
            forbidden = re.compile(rb"Lcom/google/(firebase|android/(gms|play)|mlkit)/")
            for name in names:
                if re.fullmatch(r"classes\d*\.dex", name):
                    check(not forbidden.search(archive.read(name)), f"Google SDK in {name}")
        else:
            for marker in ("PairedFcmApplication", "FollowMessagingService",
                           "com.google.firebase.MESSAGING_EVENT", "FirebaseInstanceIdReceiver"):
                check(marker in manifest, f"missing {marker}")
            check(re.search(r'firebase_messaging_auto_init_enabled[^\n]*\n[^\n]*\(type 0x12\)0x0\b',
                            manifest), "FCM auto-registration must be disabled")
    if require_signed:
        cert = read("apksigner", "verify", "--print-certs", apk)
        check("CN=Android Debug" not in cert, "debug certificate in release")


def build(edition, require_signed, *, dragon=True):
    env = dict(os.environ, ORG_GRADLE_PROJECT_reveneraEdition=edition,
               ORG_GRADLE_PROJECT_reveneraDragonIcon=str(dragon).lower())
    if os.name == "posix" and "RUSTFLAGS" not in env:
        env.setdefault("CARGO_ENCODED_RUSTFLAGS", f"--remap-path-prefix={Path.home()}=/build")
    subprocess.run(["flutter", "build", "apk", "--release", "--no-pub"],
                   cwd=ROOT, env=env, check=True)
    tools = build_tools()
    version, build_no = re.search(r"^version: ([\d.]+)\+(\d+)$",
                                  (ROOT / "pubspec.yaml").read_text(), re.M).groups()
    files = []
    for offset, abi in enumerate(ABIS):
        apk = OUTPUT / f"ReVenera-{version}-{edition}-{abi}.apk"
        verify(apk, edition, abi, int(build_no) * 10 + offset, tools, require_signed,
               dragon=dragon)
        files.append(apk)
    # Copy only the verified artifacts, never stale outputs from another edition.
    dest = ROOT / "build" / ("public" if dragon else "public-no-dragon") / edition / version
    dest.mkdir(parents=True, exist_ok=True)
    for apk in files:
        shutil.copy2(apk, dest / apk.name)
        print(f"Verified {dest / apk.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("edition", choices=["foss", "fcm", "both"], default="both", nargs="?")
    parser.add_argument("--require-signed", action="store_true", help="reject unsigned and debug APKs")
    parser.add_argument("--no-dragon", action="store_true",
                        help="omit the non-commercial White Dragon artwork and unlock action")
    args = parser.parse_args()
    for item in (["foss", "fcm"] if args.edition == "both" else [args.edition]):
        build(item, args.require_signed, dragon=not args.no_dragon)
