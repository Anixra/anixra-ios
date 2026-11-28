#!/usr/bin/env python3
"""
tools/versioning.py - resolve the build version for the Anixra CI.

Modelled on Noctwave's tool of the same name, adapted to a native Swift app
whose release version lives in `project.yml` (MARKETING_VERSION).

Channels:
  tag       v1.0.0 / v1.0.1 / v1.0.0-beta.1 / v1.0.0-rc.1  -> stable, beta, rc
  dev       push to main                                    -> {release}-dev.<n>

BUILD_ID (iOS CFBundleVersion) is the epoch second of the resolve step so that
App Store Connect never sees the same build twice. It fits in Int32.

Config overrides reach the build through `xcodebuild` build settings
(MARKETING_VERSION, CURRENT_PROJECT_VERSION) so `project.yml` stays the source
of truth for the checked-out version.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

PROJECT_FILE = "project.yml"

# v1.0.0 | v1.0 | v1.0.0-beta.1 | v1.0.0-rc.2
TAG_RE = re.compile(r"^v(\d+\.\d+(?:\.\d+)?)(?:-(beta|rc)\.(\d+))?$")
# A published version: 1.0.0 | 1.0.0-dev.13 | 1.0.0-beta.2
VERSION_RE = re.compile(r"^(\d+\.\d+\.\d+)(?:-(dev|beta|rc)\.(\d+))?$")
MAX_BUILD_ID = 2_147_483_647


def read_release_version():
    content = Path(PROJECT_FILE).read_text(encoding="utf-8")
    m = re.search(r"^\s*MARKETING_VERSION:\s*\"?([\d.]+)\"?\s*$", content, re.MULTILINE)
    if not m:
        sys.exit(f"MARKETING_VERSION not found in {PROJECT_FILE}")
    parts = m.group(1).split(".")
    while len(parts) < 3:
        parts.append("0")
    return ".".join(parts)


def short_sha():
    # A workflow_run checkout sits on a synthetic merge commit; prefer the
    # commit the build actually came from.
    for env in ("GITHUB_SHA",):
        sha = os.environ.get(env)
        if sha:
            return sha[:7]
    try:
        return subprocess.check_output(
            ["git", "rev-parse", "--short", "HEAD"], text=True
        ).strip()
    except Exception:
        return "local"


def compute_build_id(build_time):
    if build_time:
        dt = datetime.fromisoformat(build_time.replace("Z", "+00:00"))
        bid = int(dt.timestamp())
    else:
        bid = int(datetime.now(timezone.utc).timestamp())
    if bid > MAX_BUILD_ID:
        sys.exit(f"build id {bid} exceeds Int32 max ({MAX_BUILD_ID})")
    return bid


def next_dev_number(prev_version, release_version):
    """Rolling dev number on main: 1.0.0-dev.17 -> 18; new release -> 1."""
    m = prev_version and VERSION_RE.match(prev_version.strip())
    if m and m.group(1) == release_version and m.group(2) == "dev":
        return int(m.group(3)) + 1
    return 1


def next_prerelease_number(repo, release_version, channel):
    """Highest N already published for {release_version}-{channel}.N, plus one."""
    try:
        out = subprocess.check_output(
            ["gh", "release", "list", "--repo", repo, "--limit", "100",
             "--json", "tagName", "--jq", ".[].tagName"],
            text=True, stderr=subprocess.DEVNULL)
    except Exception:
        return 1
    highest = 0
    for tag in out.split():
        m = re.fullmatch(rf"v{re.escape(release_version)}-(?:beta|rc)\.(\d+)", tag.strip())
        if m and tag.strip().startswith(f"v{release_version}-{channel}."):
            highest = max(highest, int(m.group(1)))
    return highest + 1


def resolve(channel, tag, build_id, prev_version=None):
    release_version = read_release_version()
    if tag:
        m = TAG_RE.match(tag.strip())
        if not m:
            sys.exit(
                f"Bad tag '{tag}'. Expected v1.0.0, v1.0.1, v1.0.0-beta.1 or v1.0.0-rc.1"
            )
        version = m.group(1)
        channel = m.group(2) or "stable"
        if m.group(2):
            version += f"-{m.group(2)}.{m.group(3)}"
    elif channel == "dev":
        version = f"{release_version}-dev.{next_dev_number(prev_version, release_version)}"
    else:
        sys.exit("Use --tag for stable/beta/rc, --channel dev for dev builds")

    # CFBundleShortVersionString must stay numeric-only: strip the prerelease tail.
    numeric_core = version.split("-")[0]

    return {
        "version": version,
        "numeric_version": numeric_core,
        "channel": channel,
        "prerelease": "true" if channel != "stable" else "false",
        "build_id": str(build_id),
        "commit_sha": short_sha(),
        # `gh release create --target` needs a full SHA or a valid ref: a 7-char
        # SHA makes the API answer 422 "target_commitish is invalid".
        "full_sha": os.environ.get("GITHUB_SHA", ""),
        "prev_version": prev_version or "",
    }


def emit(info):
    out_file = os.environ.get("GITHUB_OUTPUT")
    if out_file:
        with open(out_file, "a", encoding="utf-8") as f:
            for k, v in info.items():
                f.write(f"{k}={v}\n")
    print("======================================")
    print("VERSION RESOLVED")
    print(json.dumps(info, indent=2, ensure_ascii=False))
    print("======================================")


def main():
    ap = argparse.ArgumentParser(description="Resolve the Anixra CI version")
    ap.add_argument("command", choices=["resolve"])
    ap.add_argument("--channel", default=None, help="dev (rolling builds on main)")
    ap.add_argument("--tag", default=None, help="v1.0.0 | v1.0.0-beta.1 | v1.0.0-rc.1")
    ap.add_argument("--prev-version", default=None,
                    help="previous rolling version, used to bump the dev number")
    ap.add_argument("--build-id", type=int, default=None,
                    help="explicit BUILD_NUMBER override")
    ap.add_argument("--build-time", default=None, help="ISO8601 timestamp for BUILD_NUMBER")
    args = ap.parse_args()

    if not args.tag and not args.channel:
        sys.exit("Pass --tag or --channel")

    build_id = args.build_id if args.build_id else compute_build_id(args.build_time)
    emit(resolve(args.channel, args.tag, build_id, args.prev_version))


if __name__ == "__main__":
    main()
