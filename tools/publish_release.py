#!/usr/bin/env python3
"""
tools/publish_release.py - build (and update) the GitHub Release with the unsigned IPA.

Channels:
  stable           release v1.0.0 (no prerelease), asset Anixra.ipa mapped to latest/download
  beta | rc        prerelease v1.0.0-beta.N, asset Anixra-v1.0.0-beta.N.ipa
  preview          rolling prerelease under tag `preview`: the asset is replaced
                   (--clobber) on every push to main, the release is reused

Uses the gh CLI (GH_TOKEN / GITHUB_TOKEN must be set).
"""

import argparse
import subprocess
import sys
from pathlib import Path

PREVIEW_TAG = "preview"


def run(cmd, check=True):
    print("+", " ".join(cmd), flush=True)
    return subprocess.run(cmd, check=check)


def asset_name(channel, version):
    if channel == "stable":
        return "Anixra.ipa"
    if channel == "preview":
        return "Anixra-preview.ipa"
    return f"Anixra-v{version}.ipa"


def signs_into_installer_ipa(source):
    """Return the app that holds the device binary, warning if it looks like a
    simulator build (whose .ipa an installer can never open)."""
    head = Path(source).read_bytes()[:4096]
    if head.startswith(b"PK\x03\x04"):
        import zipfile

        with zipfile.ZipFile(source) as z:
            names = z.namelist()
        if not any(n.startswith("Payload/") for n in names):
            sys.exit(f"{source} has no Payload/ directory: not an iOS app archive")
        if any("Info.plist" in n for n in names):
            import plistlib

            with zipfile.ZipFile(source) as z:
                plist_name = next(n for n in names if n.endswith("Info.plist"))
                info = plistlib.loads(z.read(plist_name))
            platform = info.get("DTPlatformName", "")
            if platform != "iphoneos":
                print(f"WARNING: {source} is built for {platform or 'unknown'}, "
                      "GBox/AltStore cannot install it", file=sys.stderr)
        return
    sys.exit(f"{source} is not a zip archive")


def main():
    ap = argparse.ArgumentParser(description="Publish the Anixra release")
    ap.add_argument("--channel", required=True, choices=["stable", "beta", "rc", "preview"])
    ap.add_argument("--version", required=True)
    ap.add_argument("--build-number", type=int, required=True)
    ap.add_argument("--commit-sha", default="")
    ap.add_argument("--target", default="main",
                    help="target_commitish for a release that does not exist yet; "
                         "a full sha avoids the API 422 on branch refs")
    ap.add_argument("--repo", required=True, help="OWNER/REPO")
    ap.add_argument("--ipa", default=None)
    ap.add_argument("--app-zip", default=None,
                    help="optional simulator .app archive for GBox previews")
    args = ap.parse_args()

    if not args.ipa:
        sys.exit("Pass --ipa")
    signs_into_installer_ipa(args.ipa)

    channel = args.channel
    version = args.version

    staged = Path("dist_release")
    staged.mkdir(parents=True, exist_ok=True)
    files = []

    dst = staged / asset_name(channel, version)
    dst.write_bytes(Path(args.ipa).read_bytes())
    files.append(str(dst))

    if args.app_zip:
        zst = staged / "Anixra-preview.app.zip"
        zst.write_bytes(Path(args.app_zip).read_bytes())
        files.append(str(zst))

    repo = args.repo
    if channel == "preview":
        tag = PREVIEW_TAG
        title = f"Anixra preview {version}"
        notes = (
            "Rolling dev build of main.\n\n"
            f"Version: {version}\n"
            f"Build: {args.build_number}\n"
            f"Commit: {args.commit_sha}\n\n"
            "The IPA asset is replaced on every push to main."
        )
        exists = run(
            ["gh", "release", "view", tag, "--repo", repo], check=False
        ).returncode == 0
        if not exists:
            run([
                "gh", "release", "create", tag, "--repo", repo,
                "--prerelease", "--title", title, "--notes", notes,
                "--target", args.target,
            ])
        run(["gh", "release", "upload", tag, "--repo", repo, "--clobber", *files])
        run(["gh", "release", "edit", tag, "--repo", repo, "--title", title, "--notes", notes])
    else:
        tag = f"v{version}"
        title = f"Anixra {version}"
        notes = (
            f"Version: {version}\n"
            f"Channel: {channel}\n"
            f"Build: {args.build_number}\n"
            f"Commit: {args.commit_sha}"
        )
        cmd = [
            "gh", "release", "create", tag, "--repo", repo,
            "--title", title, "--notes", notes, "--target", args.target, *files,
        ]
        if channel != "stable":
            cmd.insert(cmd.index("--title"), "--prerelease")
        run(cmd)

    print(f"Published {channel} release {version} with {len(files)} file(s)")


if __name__ == "__main__":
    main()
