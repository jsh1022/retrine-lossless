"""Build Clover in pipeline.sh's temporary workspace and verify the final app before packaging."""
import os
import platform
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

from macho_inspect import MachO

SOURCE = "https://github.com/SpyGdev/Clover"
REVISION = "3c1fc529d5a4b653ba562360229e7c3407057da1"
PATCHES = ("clover-lockscreen-hd.patch", "clover-player-lyrics-blur.patch")


def check_host(header, symbols):
    # The companion resolves these functions at runtime, not at link time.
    required = set(re.findall(r"\bX\((SG\w+)\)", header))
    if not required:
        raise ValueError("cannot read Clover's required host API")
    # CSS lock-screen cards use the existing native still encoder, never the zooming wrapper.
    required.add("SGLyricsClipWriteStillBackdrop")
    if {"_SGShaderPortSection", "_SGShaderPortSections"} & symbols:
        raise ValueError("Retrine already contains a shader library")
    missing = sorted(name for name in required if "_" + name not in symbols)
    if missing:
        raise ValueError("missing Retrine exports: " + ", ".join(missing))


def apply_clover_patch(src, patch):
    # Apply only to the verified upstream checkout; fail the build if the patch does not fit.
    subprocess.run(["git", "-C", src, "apply", "--whitespace=error", patch], check=True)


def build(ipa, host, work):
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise ValueError("use an Apple Silicon Mac with full Xcode 26+, Rust, Cargo and rust-src")
    with zipfile.ZipFile(ipa) as archive:
        if any(Path(name).name.lower() in {"shaders.dylib", "clover.dylib"} for name in archive.namelist()):
            raise ValueError("use an input IPA without Clover")
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-version"], text=True)
    if int(sdk.split(".")[0]) < 26:
        raise ValueError("select Xcode with the iPhoneOS 26 SDK or newer")
    sysroot = subprocess.check_output(["rustc", "--print", "sysroot"], text=True).strip()
    if not shutil.which("cargo") or not (Path(sysroot) / "lib/rustlib/src/rust/library").is_dir():
        raise ValueError("install Cargo and rust-src matching the selected Rust toolchain")

    src = work / "Clover"
    subprocess.run(["git", "init", "-q", src], check=True)
    git = ["git", "-C", src]
    subprocess.run(git + ["fetch", "-q", "--no-tags", "--depth=1", SOURCE + ".git", REVISION], check=True)
    if subprocess.check_output(git + ["rev-parse", "FETCH_HEAD"], text=True).strip() != REVISION:
        raise ValueError("unexpected Clover revision")
    subprocess.run(git + ["checkout", "-q", "--detach", REVISION], check=True)

    for patch in PATCHES:
        apply_clover_patch(src, Path(__file__).resolve().with_name(patch))

    companion = src / "harness/shader-port/companion"
    exported = subprocess.check_output(["xcrun", "nm", "-arch", "arm64", "-gUj", host], text=True)
    check_host((companion / "Host.h").read_text(), set(exported.splitlines()))
    # Never reuse an unrelated Rust archive via an ambient CLOVER_RUST_OUT.
    subprocess.run(["bash", companion / "build.sh", work / "Shaders.dylib"], cwd=src, check=True,
                   env={**os.environ, "CLOVER_RUST_OUT": str(work / "rust")})
    bundle = work / "Retrine.bundle"
    shutil.copyfile(src / "LICENSE", bundle / "Clover-LICENSE.txt")
    patches = "".join(f"Retrine patch: scripts/{patch}\n" for patch in PATCHES)
    (bundle / "Clover-source.txt").write_text(f"Clover by SpyGdev (GPL-3.0)\n{SOURCE}/tree/{REVISION}\n{patches}")


def verify(app):
    if not (app / "Frameworks/Shaders.dylib").is_file():
        raise ValueError("Shaders.dylib missing from app")
    libraries = MachO((app / "Spotify").read_bytes()).libraries
    if sum(Path(name).name == "Shaders.dylib" for name in libraries) != 1:
        raise ValueError("expected one Clover dependency in the packaged app")


if __name__ == "__main__":
    try:
        if sys.argv[1:2] == ["build"] and len(sys.argv) == 5:
            build(*(Path(path).resolve() for path in sys.argv[2:]))
        elif sys.argv[1:2] == ["verify"] and len(sys.argv) == 3:
            verify(Path(sys.argv[2]))
        else:
            sys.exit("usage: clover.py build IPA HOST_DYLIB STAGE | verify APP")
    except (OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as error:
        sys.exit(f"Clover: {error}")
