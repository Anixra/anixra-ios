#!/usr/bin/env python3
"""
tools/make_site.py - build the public GitHub Pages site for Anixra.

The site is what people actually open, so it has to work without GitHub Pages
Jekyll settings, and it has to hand out an installable URL instead of an IPA the
user has to move around by hand.

Output (deployed to gh-pages):
  index.html   landing page: channel cards, "Install in GBox/AltStore" link,
               direct IPA download, version and date
  apps.json    AltStore/GBox source, merged with what is already published
  version.json stable in-app update feed (only on the stable channel)

The IPA stays on the GitHub release (see tools/publish_release.py); this page
only links to it, so no large binary lands in the repository.
"""

import argparse
import html
import json
import sys
from datetime import datetime, timezone
from pathlib import Path

BUNDLE_ID = "app.anixra.ios"
APP_NAME = "Anixra"
TAGLINE = "Anixra for iOS - native client for anixart."
DESCRIPTION = (
    "Releases, search, schedule, bookmarks and playback in a Liquid Glass UI. "
    "Guest mode works without an account."
)
TINT = "#6B5CE7"
ICON_URL = "https://raw.githubusercontent.com/{repo}/main/docs/appicon.png"

CHANNEL_APP_NAMES = {
    "stable": "Anixra",
    "beta": "Anixra (Beta)",
    "rc": "Anixra (RC)",
    "preview": "Anixra (Dev)",
}
CHANNEL_ORDER = ["stable", "rc", "beta", "preview"]
CHANNEL_NOTE = {
    "stable": "Tagged release, tested build.",
    "rc": "Release candidate, frozen feature branch.",
    "beta": "Beta build, features may change.",
    "preview": "Rolling build of main. Replaced on every green CI run.",
}


def asset_urls(repo, channel, version):
    base = f"https://github.com/{repo}/releases"
    if channel == "stable":
        return {
            "release_url": f"{base}/latest",
            "ipa_url": f"{base}/latest/download/Anixra.ipa",
        }
    if channel in ("beta", "rc"):
        tag = f"v{version}"
        return {
            "release_url": f"{base}/tag/{tag}",
            "ipa_url": f"{base}/download/{tag}/Anixra-{tag}.ipa",
        }
    return {
        "release_url": f"{base}/tag/preview",
        "ipa_url": f"{base}/download/preview/Anixra-preview.ipa",
    }


def build_app_entry(repo, channel, version, build_number, when, size=0):
    urls = asset_urls(repo, channel, version)
    return {
        "name": CHANNEL_APP_NAMES[channel],
        "bundleIdentifier": BUNDLE_ID,
        "developerName": APP_NAME,
        "localizedDescription": (
            f"{TAGLINE}\n\n{DESCRIPTION}\n\n"
            f"Channel: {channel}\n"
            f"Version: {version} ({build_number})\n"
            f"Published: {when.strftime('%Y-%m-%d %H:%M UTC')}"
        ),
        "iconURL": ICON_URL.format(repo=repo),
        "version": version,
        "versionDate": when.isoformat(),
        "downloadURL": urls["ipa_url"],
        "tintColor": TINT.lstrip("#"),
        "channel": channel,
        "buildVersion": str(build_number),
        # AltStore shows this next to the install button, so it is the real
        # IPA size in bytes; 0 only when the file was not at hand.
        "size": size,
    }


def fetch_published_apps(repo):
    """Merge with the published source so an unknown channel is never dropped."""
    url = f"https://raw.githubusercontent.com/{repo}/gh-pages/apps.json"
    try:
        import urllib.request

        with urllib.request.urlopen(url, timeout=15) as r:
            data = json.loads(r.read().decode("utf-8"))
        apps = data.get("apps", [])
        return apps if isinstance(apps, list) else []
    except Exception as e:  # noqa: BLE001 - a first deploy has nothing to fetch
        print(f"WARN: cannot fetch published apps.json ({e}); starting fresh", file=sys.stderr)
        return []


def build_source(repo, channel, version, build_number, when, size=0):
    entry = build_app_entry(repo, channel, version, build_number, when, size)
    apps = [a for a in fetch_published_apps(repo)
            if isinstance(a, dict) and a.get("channel") in CHANNEL_ORDER
            and a.get("channel") != channel]
    apps.append(entry)
    apps.sort(key=lambda a: CHANNEL_ORDER.index(a["channel"]))
    return {
        "name": APP_NAME,
        "identifier": "anixra",
        "sourceURL": f"https://raw.githubusercontent.com/{repo}/gh-pages/apps.json",
        "apps": apps,
    }


def render_index(repo, source, channel, version, build_number, when):
    pages = f"https://{repo.split('/')[0].lower()}.github.io/{repo.split('/')[1]}"
    source_url = f"https://raw.githubusercontent.com/{repo}/gh-pages/apps.json"
    rows = []
    for app in source["apps"]:
        active = app["channel"] == channel
        rows.append(f"""
        <article class="card{' active' if active else ''}">
          <div class="head">
            <h2>{html.escape(app['name'])}</h2>
            <span class="badge">{html.escape(app['channel'])}</span>
          </div>
          <p class="ver">v{html.escape(app['version'])} <span>({html.escape(str(app['buildVersion']))})</span></p>
          <p class="note">{html.escape(CHANNEL_NOTE.get(app['channel'], ''))}</p>
          <p class="date">{html.escape(app['versionDate'][:16].replace('T', ' '))} UTC</p>
          <a class="btn" href="{html.escape(app['downloadURL'])}">Download IPA</a>
        </article>""")

    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{APP_NAME} for iOS</title>
<meta name="description" content="{html.escape(TAGLINE)}">
<meta property="og:title" content="{APP_NAME} for iOS">
<meta property="og:description" content="{html.escape(TAGLINE)}">
<meta property="og:image" content="{html.escape(ICON_URL.format(repo=repo))}">
<link rel="apple-touch-icon" href="{html.escape(ICON_URL.format(repo=repo))}">
<style>
  :root {{
    color-scheme: dark;
    --bg: #0d0b1a;
    --card: rgba(255,255,255,.06);
    --line: rgba(255,255,255,.14);
    --fg: #f4f2ff;
    --muted: #a9a3c9;
    --accent: {TINT};
  }}
  * {{ box-sizing: border-box; }}
  body {{
    margin: 0;
    min-height: 100vh;
    font: 16px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", system-ui, sans-serif;
    color: var(--fg);
    background:
      radial-gradient(1200px 600px at 20% -10%, rgba(107,92,231,.55), transparent 60%),
      radial-gradient(900px 500px at 100% 0%, rgba(58,43,140,.45), transparent 55%),
      var(--bg);
  }}
  main {{ max-width: 880px; margin: 0 auto; padding: 56px 20px 80px; }}
  .hero {{ display: flex; gap: 20px; align-items: center; margin-bottom: 40px; }}
  .icon {{
    width: 84px; height: 84px; border-radius: 20px; flex: none;
    box-shadow: 0 12px 40px rgba(107,92,231,.45);
    background: url("{html.escape(ICON_URL.format(repo=repo))}") center/cover;
    background-color: #2e2474;
  }}
  h1 {{ margin: 0 0 6px; font-size: 34px; letter-spacing: -.02em; }}
  .tagline {{ margin: 0; color: var(--muted); }}
  .install {{
    display: flex; flex-wrap: wrap; gap: 12px; margin: 26px 0 42px;
  }}
  .btn, .btn-ghost {{
    display: inline-flex; align-items: center; justify-content: center;
    padding: 13px 22px; border-radius: 14px; text-decoration: none;
    font-weight: 600; letter-spacing: -.01em; transition: transform .15s ease, filter .15s ease;
  }}
  .btn {{ background: var(--accent); color: #fff; box-shadow: 0 8px 24px rgba(107,92,231,.4); }}
  .btn-ghost {{ background: var(--card); color: var(--fg); border: 1px solid var(--line); }}
  .btn:hover, .btn-ghost:hover {{ filter: brightness(1.12); transform: translateY(-1px); }}
  h2 {{ font-size: 18px; margin: 0; }}
  .grid {{ display: grid; grid-template-columns: repeat(auto-fill, minmax(250px, 1fr)); gap: 16px; }}
  .card {{
    background: var(--card); border: 1px solid var(--line); border-radius: 20px;
    padding: 20px; backdrop-filter: blur(20px);
    display: flex; flex-direction: column; gap: 4px;
  }}
  .card.active {{ border-color: rgba(107,92,231,.85); box-shadow: 0 0 0 1px rgba(107,92,231,.35) inset; }}
  .head {{ display: flex; align-items: center; justify-content: space-between; gap: 10px; }}
  .badge {{
    font-size: 11px; text-transform: uppercase; letter-spacing: .08em;
    color: var(--muted); border: 1px solid var(--line); border-radius: 999px; padding: 3px 9px;
  }}
  .ver {{ margin: 8px 0 0; font-size: 20px; font-weight: 600; font-variant-numeric: tabular-nums; }}
  .ver span {{ font-size: 13px; color: var(--muted); font-weight: 400; }}
  .note {{ margin: 2px 0 0; color: var(--muted); font-size: 14px; }}
  .date {{ margin: 0 0 14px; color: var(--muted); font-size: 12px; font-variant-numeric: tabular-nums; }}
  .card .btn {{ margin-top: auto; }}
  .faq {{ margin-top: 44px; }}
  .faq h3 {{ font-size: 15px; margin: 18px 0 6px; }}
  .faq p {{ margin: 0; color: var(--muted); font-size: 14px; }}
  code {{
    font-family: ui-monospace, "SF Mono", Consolas, monospace; font-size: 13px;
    background: rgba(255,255,255,.08); padding: 2px 6px; border-radius: 6px;
    overflow-wrap: anywhere;
  }}
  footer {{ margin-top: 48px; color: var(--muted); font-size: 13px; }}
  footer a {{ color: var(--muted); }}
</style>
</head>
<body>
<main>
  <header class="hero">
    <div class="icon" role="img" aria-label="{APP_NAME} icon"></div>
    <div>
      <h1>{APP_NAME} for iOS</h1>
      <p class="tagline">{html.escape(TAGLINE)}</p>
    </div>
  </header>

  <div class="install">
    <a class="btn" href="{html.escape(asset_urls(repo, channel, version)['ipa_url'])}">Download {html.escape(version)}</a>
    <a class="btn-ghost" href="gbsource://{html.escape(source_url)}">Add to GBox / AltStore</a>
  </div>

  <section class="grid">{''.join(rows)}
  </section>

  <section class="faq">
    <h3>Install without moving files around</h3>
    <p>Add this source once and the app appears in your installer; updates show up there.</p>
    <p><code>{html.escape(source_url)}</code></p>
    <h3>Direct install</h3>
    <p>Open this page on the iPhone and tap the download button. The IPA goes straight to
    Files; share it into GBox, AltStore or SideStore to install it.</p>
    <h3>Signing</h3>
    <p>The build is unsigned. Your installer signs it with your own certificate, which is why
    the IPA cannot be tapped directly from Safari.</p>
  </section>

  <footer>
    Source: <a href="https://github.com/{html.escape(repo)}">{html.escape(repo)}</a> ·
    bundle <code>{BUNDLE_ID}</code> ·
    built {html.escape(when.strftime('%Y-%m-%d %H:%M UTC'))}
  </footer>
</main>
</body>
</html>
"""


def main():
    ap = argparse.ArgumentParser(description="Generate the Anixra GitHub Pages site")
    ap.add_argument("--channel", required=True, choices=CHANNEL_ORDER)
    ap.add_argument("--version", required=True)
    ap.add_argument("--build-number", required=True)
    ap.add_argument("--commit-sha", default="")
    ap.add_argument("--repo", required=True, help="OWNER/REPO")
    ap.add_argument("--out-dir", default="dist_site")
    ap.add_argument("--ipa", default="",
                    help="built IPA; its size is published in apps.json")
    args = ap.parse_args()

    when = datetime.now(timezone.utc)
    out = Path(args.out_dir)
    out.mkdir(parents=True, exist_ok=True)

    ipa_size = 0
    if args.ipa:
        ipa_path = Path(args.ipa)
        if ipa_path.is_file():
            ipa_size = ipa_path.stat().st_size
        else:
            print(f"WARN: no IPA at {ipa_path}; apps.json gets size 0",
                  file=sys.stderr)

    source = build_source(args.repo, args.channel, args.version,
                          args.build_number, when, ipa_size)
    source_json = json.dumps(source, indent=2, ensure_ascii=False)

    written = []
    (out / "apps.json").write_text(source_json, encoding="utf-8")
    written.append("apps.json")

    if args.channel == "stable":
        urls = asset_urls(args.repo, args.channel, args.version)
        feed = {
            "version": args.version,
            "build": args.build_number,
            "critical": False,
            "min_supported_build": 1,
            "changelog": "See the release notes on GitHub.",
            "changelog_url": urls["release_url"],
            "download_url": urls["release_url"],
            "ipa_url": urls["ipa_url"],
            "channel": "stable",
            "prerelease": False,
            "updated_at": when.isoformat(),
        }
        if args.commit_sha:
            feed["commit_sha"] = args.commit_sha
        (out / "version.json").write_text(
            json.dumps(feed, indent=2, ensure_ascii=False), encoding="utf-8")
        written.append("version.json")

    (out / "index.html").write_text(
        render_index(args.repo, source, args.channel, args.version,
                     args.build_number, when),
        encoding="utf-8")
    written.append("index.html")

    # No Jekyll: keeps the files byte-identical to what the script wrote.
    (out / ".nojekyll").write_text("", encoding="utf-8")
    written.append(".nojekyll")

    print(f"Generated in {out}: {', '.join(written)}")


if __name__ == "__main__":
    main()
