#!/usr/bin/env python3
"""
tools/update_version_feed.py - generate the AltStore / GBox source files for gh-pages.

Output:
  apps.json   AltStore/GBox source (one entry per channel, merged with what
              is already published so a preview deploy never drops a stable entry)
  version.json in-app update feed for the stable channel

tools/make_site.py generates the same apps.json plus a landing page; this
script stays for CI jobs that only need the feed.

Asset naming mirrors tools/publish_release.py:
  stable   -> latest/download/Anixra.ipa
  beta|rc  -> download/v<version>/Anixra-v<version>.ipa
  preview  -> download/preview/Anixra-preview.ipa
"""

import argparse
import json
import sys
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

BUNDLE_ID = "app.anixra.ios"
DEVELOPER_NAME = "Anixra"
TINT_COLOR = "6B5CE7"
APP_DESCRIPTION = (
    "Anixra - a native iOS client for anixart: releases, "
    "search, schedule, bookmarks and playback in a Liquid Glass UI."
)

ICON_PATH = "docs/appicon.png"

CHANNEL_APP_NAMES = {
    "stable": "Anixra",
    "beta": "Anixra (Beta)",
    "rc": "Anixra (RC)",
    "preview": "Anixra (Dev)",
}
CHANNEL_ORDER = ["stable", "rc", "beta", "preview"]


def asset_urls(repo, channel, version):
    base = f"https://github.com/{repo}/releases"
    if channel == "stable":
        return {
            "download_url": f"{base}/latest",
            "ipa_url": f"{base}/latest/download/Anixra.ipa",
        }
    if channel in ("beta", "rc"):
        tag = f"v{version}"
        return {
            # The release page, not the asset: /download/v1.0.0-beta.1/...
            # would name a tag that only exists as v1.0.0-beta.1.ipa.
            "download_url": f"{base}/tag/{tag}",
            "ipa_url": f"{base}/download/{tag}/Anixra-{tag}.ipa",
        }
    return {
        "download_url": f"{base}/download/preview/Anixra-preview.ipa",
        "ipa_url": f"{base}/download/preview/Anixra-preview.ipa",
    }


def build_app_entry(repo, channel, version, build_number):
    now = datetime.now(timezone.utc)
    entry = {
        "name": CHANNEL_APP_NAMES[channel],
        "bundleIdentifier": BUNDLE_ID,
        "developerName": DEVELOPER_NAME,
        "localizedDescription": (
            f"{APP_DESCRIPTION}\n\n"
            f"Channel: {channel}\n"
            f"Version: {version} ({build_number})\n"
            f"Published: {now.strftime('%Y-%m-%d %H:%M UTC')}"
        ),
        "iconURL": f"https://raw.githubusercontent.com/{repo}/main/{ICON_PATH}",
        "version": version,
        "versionDate": now.isoformat(),
        "downloadURL": asset_urls(repo, channel, version)["ipa_url"],
        "tintColor": TINT_COLOR,
        "channel": channel,
    }
    # Modern GBox reads these two to pick the right installer for an unsigned build.
    entry["buildVersion"] = str(build_number)
    return entry


def fetch_published_apps(repo):
    url = f"https://raw.githubusercontent.com/{repo}/gh-pages/apps.json"
    try:
        with urllib.request.urlopen(url, timeout=15) as r:
            data = json.loads(r.read().decode("utf-8"))
        apps = data.get("apps", [])
        return apps if isinstance(apps, list) else []
    except Exception as e:
        print(f"WARN: cannot fetch published apps.json ({e}); starting fresh", file=sys.stderr)
        return []


def build_source(repo, channel, version, build_number):
    entry = build_app_entry(repo, channel, version, build_number)
    apps = []
    for a in fetch_published_apps(repo):
        if (isinstance(a, dict)
                and a.get("channel") in CHANNEL_ORDER
                and a.get("channel") != channel
                and a.get("name") != entry["name"]):
            a = dict(a)
            a["bundleIdentifier"] = BUNDLE_ID
            a["developerName"] = DEVELOPER_NAME
            apps.append(a)
    apps.append(entry)
    apps.sort(key=lambda a: CHANNEL_ORDER.index(a.get("channel"))
              if a.get("channel") in CHANNEL_ORDER else len(CHANNEL_ORDER))
    return {
        "name": "Anixra",
        "identifier": "anixra",
        "sourceURL": f"https://raw.githubusercontent.com/{repo}/gh-pages/apps.json",
        "apps": apps,
    }


def main():
    ap = argparse.ArgumentParser(description="Generate the AltStore/GBox source")
    ap.add_argument("--channel", required=True, choices=["stable", "beta", "rc", "preview"])
    ap.add_argument("--version", required=True)
    ap.add_argument("--build-number", type=int, required=True)
    ap.add_argument("--commit-sha", default="")
    ap.add_argument("--repo", required=True, help="OWNER/REPO")
    ap.add_argument("--out-dir", default="dist_version")
    args = ap.parse_args()

    repo = args.repo
    channel = args.channel
    urls = asset_urls(repo, channel, args.version)
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    written = []

    if channel in ("stable", "beta", "rc"):
        feed = {
            "version": args.version,
            "build": args.build_number,
            "critical": False,
            "min_supported_build": 1,
            "changelog": "See the release notes on GitHub.",
            "changelog_url": urls["download_url"],
            "download_url": urls["download_url"],
            "ipa_url": urls["ipa_url"],
            "channel": channel,
            "prerelease": channel != "stable",
            "updated_at": datetime.now(timezone.utc).isoformat(),
        }
        if args.commit_sha:
            feed["commit_sha"] = args.commit_sha
        feed_name = "version.json" if channel == "stable" else "beta.json"
        (out_dir / feed_name).write_text(
            json.dumps(feed, indent=2, ensure_ascii=False), encoding="utf-8")
        written.append(feed_name)

    source = build_source(repo, channel, args.version, args.build_number)
    source_json = json.dumps(source, indent=2, ensure_ascii=False)
    for filename in ("apps.json", "apps-beta.json"):
        (out_dir / filename).write_text(source_json, encoding="utf-8")
        written.append(filename)

    print(f"Generated in {out_dir}: {', '.join(written)}")


if __name__ == "__main__":
    main()
