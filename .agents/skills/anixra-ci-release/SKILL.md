---
name: anixra-ci-release
description: >-
  Windows PowerShell 5.1 pre-push static checks, XcodeGen project.yml rules,
  and autonomous GitHub Actions macOS CI monitoring (gh run watch) for Anixra.
  Use before committing/pushing changes or when diagnosing CI build/test failures.
---

# Anixra Windows → macOS CI & Release Workflow

There is no local Xcode on this Windows workstation. Every push to `main` builds, runs Swift Testing on iOS Simulator, packages `Anixra-unsigned.ipa`, and publishes a GitHub Release on macOS runners.

## 1. Pre-Push Static Checks (Windows PowerShell 5.1)

Remember: this shell is **Windows PowerShell 5.1** (no `&&`/`||`, no POSIX `grep`/`head`, and `Select-String -Path Anixra\**\*.swift` is NOT recursive!).

- Always use `;` and check `$LASTEXITCODE`.
- Recursive Swift search pattern:
  ```powershell
  Get-ChildItem -Path Anixra, AnixraTests -Recurse -Filter *.swift | Select-String -Pattern "YourPattern"
  ```
- Before pushing new/edited views or models, verify:
  1. All `.api.<method>(` calls exist in `AnixartAPIClient.swift`.
  2. No cross-file helper/extension is marked `private` (e.g., `BookmarkStatus.tintColor` must stay internal).
  3. No `body` stacks 10+ modal/dialog/onChange modifiers in a single expression (prevents Xcode 26 type-checker timeout).
  4. Any new Info.plist privacy key is added in `project.yml`.

## 2. Autonomous Background CI Watchdog (Mandatory After Push)

Immediately after `git push origin main`, launch this background command (`WaitMsBeforeAsync: 500`, `NotificationTimeoutSeconds: 480`) and stop calling tools so the reactive wakeup notifies you upon completion:

```powershell
Start-Sleep -Seconds 6; $sha = (git rev-parse HEAD).Trim(); $match = $null; for ($i = 0; $i -lt 10; $i++) { $runs = gh run list --limit 5 --json databaseId,headSha,status | ConvertFrom-Json; $match = $runs | Where-Object { $_.headSha -eq $sha } | Select-Object -First 1; if ($match) { break }; Start-Sleep -Seconds 4 }; if (-not $match) { Write-Error "No CI run found for $sha"; exit 1 }; Write-Output "Watching CI run $($match.databaseId) for $sha"; gh run watch $match.databaseId --exit-status
```

## 3. Diagnosing CI Failures Automatically

Never ask the user to inspect CI. If `gh run watch` exits non-zero, immediately fetch the failure lines:

```powershell
gh run view <RUN_ID> --log-failed | Select-String -Pattern "error:|failed|FAILED" -Context 1,2 | Select-Object -First 80
```

Fix the root cause, commit, push, and re-run the background `gh run watch` until `resolve`, `build` (`Test` + `.ipa`), and `release` are 100% green.
