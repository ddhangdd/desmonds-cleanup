<h1 align="center">
  <br>
  <img src="Resources/AppIcon.png" alt="Desmond’s Cleanup" width="150">
  <br>
  Desmond’s Cleanup
  <br>
</h1>

<h3 align="center">Find orphaned files left behind by removed Mac apps</h3>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Version-1.5.svg?size=sm&mode=dark"><img alt="Version 1.5" src="https://shieldcn.dev/badge/Version-1.5.svg?size=sm&mode=light"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/macOS-15%2B.svg?variant=secondary&logo=apple&size=sm&mode=dark"><img alt="macOS 15+" src="https://shieldcn.dev/badge/macOS-15%2B.svg?variant=secondary&logo=apple&size=sm&mode=light"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Swift-SwiftUI.svg?variant=secondary&logo=swift&size=sm&mode=dark"><img alt="Swift and SwiftUI" src="https://shieldcn.dev/badge/Swift-SwiftUI.svg?variant=secondary&logo=swift&size=sm&mode=light"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/Full%20Disk%20Access-Off.svg?variant=secondary&size=sm&mode=dark"><img alt="Full Disk Access Off" src="https://shieldcn.dev/badge/Full%20Disk%20Access-Off.svg?variant=secondary&size=sm&mode=light"></picture>
  <a href="LICENSE"><picture><source media="(prefers-color-scheme: dark)" srcset="https://shieldcn.dev/badge/License-Apache%202.0%20%2B%20Commons%20Clause.svg?variant=ghost&size=sm&mode=dark"><img alt="Apache 2.0 + Commons Clause" src="https://shieldcn.dev/badge/License-Apache%202.0%20%2B%20Commons%20Clause.svg?variant=ghost&size=sm&mode=light"></picture></a>
</p>

<p align="center">
  <a href="#first-scan"><b>First scan</b></a> ·
  <a href="#what-it-checks"><b>What it checks</b></a> ·
  <a href="#build-and-test"><b>Build &amp; test</b></a> ·
  <a href="#source-and-licensing"><b>Licensing</b></a>
</p>

**Desmond’s Cleanup is a lightweight, standalone macOS utility that detects leftover files and folders from previously uninstalled apps.** It runs locally on demand, requires no Full Disk Access, uses only native Apple frameworks (SwiftUI, AppKit, Foundation, Security) with zero external dependencies, and complements tools like AppCleaner. Local builds target Apple silicon on macOS 15 or later and are ad hoc signed without Developer ID notarization.

## First scan

1. Open **Desmond’s Cleanup.app**. If you keep apps outside standard folders, connect those drives, open **Scan settings**, and add the folders that hold your apps.
2. Choose **Scan this Mac**. Scanning writes a local history file. It does not change the items it examines. Check **Scan coverage** for inaccessible folders or inventory issues.
3. Choose a row to see the matching rule, path, size, effective modification date (including newer files inside a folder), when the app was **Last seen** in scan history, and any **Related items** belonging to the same app or identifier. Candidates modified within the last 7 days display a caution note. Use **Group by app** to view related leftovers together, or **Reveal in Finder** to check contents. **Ignore this path** remembers exceptions across scans. Manage them from **History → Ignored paths**.
4. Check only the items you recognize and no longer need. **Eligible only** filters out locked items (and hides everything if cleanup is disabled). Choose **Review selection** and check every path, including selections hidden by filters. Moving a folder includes everything inside it. Confirm with the checkbox and **Move to Trash**. Quitting is deferred while a Trash move and history save are in progress.
5. If needed, open **History → Trash log** to **Reveal in Trash** or **Restore…** an item directly back to its original personal Library location (provided the original path is still free), or use Finder’s **Put Back**. Keep a backup and leave the Trash intact until you have checked your apps. Desmond’s Cleanup never empties the Trash.

The first complete app inventory establishes a baseline. Run another scan after uninstalling something. Nothing runs in the background.

## Reading the results

- **High confidence** requires an exact identifier from an earlier complete inventory, no current match and a cache, log or saved state location. An app may have moved or be on a disconnected drive. Confidence is not a guarantee.
- **Needs review** includes possible matches with less evidence, read-only audit findings (such as crash reports, ByHost preferences or LaunchAgents with missing executables) and some broad vendor exclusions. Locked items can only be inspected in Finder.
- **Protected** shows installed app matches, group containers, system and shared locations, browser helper registrations, live launch items and other ambiguous items such as generic folder names. Folders protected before the size check show no size.
- **Ignored** hides a path from future candidate lists. Restoring it changes the filter only.

By default, removal is restricted to eligible caches, logs and saved states. **Allow selection of app data** expands eligibility to certain unmatched identifier-shaped preference files, support folders, app containers and web storage. These can contain profiles, projects or other irreplaceable data. Leave this setting off unless you have verified ownership and have backups. Shared containers and system paths stay locked. A new scan is required after changing scope.

## Browser helper protection and LaunchItem audit

An app can register a browser helper even if the browser isn't installed. Desmond’s Cleanup probes standard `NativeMessagingHosts` locations (`NativeMessagingHosts` and one-level `*/NativeMessagingHosts` profile folders) before walking large directory trees, and also inspects manifests encountered during measurement. One registration with an absolute path to an existing executable protects the enclosing candidate even if the folder exceeds the measurement limit. The inspector names the helper. This check runs with either app data setting and again before any move to Trash. It never launches the helper. A path match does not prove the helper is running or that a browser uses it.

Missing, unreadable, linked, malformed or oversized registrations stay locked for review when no helper can be verified. Individual manifests are limited to 256 KiB. Empty directories and unrelated JSON files do not trigger this rule. Previously ignored paths stay in **Ignored**. Choose **Restore from ignored** after a scan to see the underlying classification. This only changes the filter.

For **LaunchAgents** and (when system scanning is enabled) **`/Library/LaunchAgents`** and **`/Library/LaunchDaemons`**, Desmond’s Cleanup performs a read-only, symlink-safe audit of `.plist` files (capped at 256 KiB, never executing referenced binaries):

- A launch plist whose `Program` or `ProgramArguments[0]` points to an existing executable is **Protected**, even if its identifier appears in scan history.
- A valid launch plist pointing to a missing (or trashed) executable—whose identifier and `Label` are not linked to installed software—is surfaced as locked **Needs review** for Finder inspection only.
- Malformed, oversized, unreadable or symlinked plists stay **Protected**.

## What it checks

Version 1.5 checks **21 personal Library locations** and **13 optional shared locations**. The full list is in `Sources/Locations.swift`. Keep Full Disk Access off. The scanner does not ask for it, bypass access controls or install a privileged helper.

- Personal and system extension/plugin roots (Quick Look, Services, Spotlight, Screen Savers, PreferencePanes, Internet Plug-Ins, Audio Plug-Ins, Input Methods, ColorPickers, Automator, SystemExtensions and PrivilegedHelperTools) are always included in **App inventory** even when system Library scanning is off, so installed plugins and standalone helpers protect their personal data.
- App inventory uses breadth-first traversal and inspects `Contents/Info.plist`, `WrappedBundle/Info.plist` (iOS-on-Mac apps), flat bundle `Info.plist`, `CFBundleDisplayName`, `CFBundleExecutable`, Team IDs, standalone helpers in `PrivilegedHelperTools` and `LaunchServices`, `SMAppService` plists inside `.app/Contents/Library/LaunchAgents` and `LaunchDaemons`, and nested helpers/XPC services under `*.framework/Versions/Current`.
- Application-specific matching rules in `Sources/Conditions.swift` are audited specifically for reverse orphan detection (removing forward-uninstall no-ops and unrelated cross-app shields, binding forced paths to `scope.homeURL`, and covering modern Mac apps such as Cursor, Claude, ChatGPT/Codex, Zed, Warp, Obsidian, Brave, Slack, Spotify, OrbStack, VS Code, Arc, JetBrains and 1Password).
- Read-only audit covers `DiagnosticReports`, personal and system `CrashReporter` (`_<HardwareUUID>.plist`), `Preferences/ByHost` (`.<HardwareUUID>.plist`), `LaunchAgents`/`LaunchDaemons`, and shared `/Library` locations (when **Scan settings → Also check shared and system folders** is enabled).
- Apple's recent-document list stays excluded. Apple-managed `com.apple.*` entries in `/Library/Caches` are listed individually as skipped using the parent directory listing. The scanner avoids opening those entries.

### Finding folders without bundle identifiers

A folder can qualify for inspection when its normalized name matches a single previously seen app that is now missing. A descriptive name can also match a unique unclaimed identifier in a different location, or appear in Application Support and another independent location such as Caches. Generic names, ambiguous historical matches, installed products, Team ID prefixes, shared SDKs (`Crashlytics`, `Firebase`, `PLCrashReporter`, `Sparkle`, `SentryCrash`, `KSCrash`) and shared app groups receive additional protections.

- Multi-developer hosting prefixes (`com.github.*`, `io.github.*`, `com.electron.*`, `net.sourceforge.*`, `com.gitlab.*`, `io.gitlab.*`, `org.bitbucket.*`, `com.vercel.*`) use three-part vendor prefixes so unrelated apps on the same hosting domain do not hide each other, while standard two-part vendor prefixes remain protected.
- Product-name matching ignores generic identifier leaves (`macos`, `desktop`, `browser`, `client`, etc.) and inspects the parent segment on four-part identifiers so renamed apps retain protection without over-claiming generic names.
- Compound suffixes (`.ShipIt`, `.plist.lockfile`, `.LSSharedFileList.plist`, `.cache`, `.savedState`, `.log`, `.binarycookies`) are normalized cleanly before matching and exclusion checks.
- Exclusions consider whole name components. For example, “Pineapple” no longer triggers the “Apple” exclusion on its own. The scanner still locks partial keyword matches and name-only findings. They are **inspection only** even with app data selection enabled. Results depend on what is currently accessible and may include false positives.

### Scan coverage

Choose **Scan coverage** in the results window. Use the search field and status filter on the **Library** and **App inventory** tabs. The report includes each configured root and explains exceptions. The number of rows can exceed the number of roots because individual skipped entries are included. The **Issues** tab lists access failures and incomplete checks. **How it works** explains the matching and size rules.

| Status | Meaning |
| --- | --- |
| Scanned | The folder opened. An empty folder still counts. |
| Not found | The path was absent when checked. |
| Skipped | A setting, protective rule or redirected path kept it out of the scan. |
| No access | macOS denied the request. |
| Partial | The scan opened the folder but could not finish checking some entries. |
| Error | Another error prevented the check. |

**Copy report** copies local paths and explanations to the clipboard. Review the paths before sharing. The detailed report belongs to the current scan. History retains summaries, including issue counts from previous versions.

The scanner checks top-level entries in those folders. It skips hidden entries, looks up installed and running software, reads bundle and signing metadata and considers app identifiers, names, alternate names, Team IDs, app groups and application-specific rules. Only candidate folders are traversed to estimate logical sizes and recursive modification dates. Totals may differ from storage recovered. Partial estimates marked ≥ are locked. Folders exceeding 12,000 entries or 48 levels are treated as partial.

Desmond’s Cleanup cannot establish ownership conclusively. Apps on disconnected volumes, command-line tools, unregistered helpers, aliases, unusual app layouts and nonstandard storage can cause false positives or missed files. App names and identifiers can also collide. If the app inventory reports gaps, removal is disabled. On confirmation, the scanner refreshes the inventory, repeats eligibility checks and compares path, identity and metadata. This is a best-effort check, not a snapshot or byte-for-byte verification of every file. Avoid running cleanup while apps are updating or writing to these folders.

## History and privacy

Version 1.5 keeps the original Remnants bundle identifier (`com.local.remnants`) and backward-compatible data file at `~/Library/Application Support/Remnants/History.json` to preserve settings, history and ignored paths from earlier versions. In addition to legacy identifier records, it stores rich per-app history (`previousNames`, `executableNames`, `teamIdentifier`, `sourceRoots`, `firstSeen` and `lastSeen`), up to 30 scan summaries, up to 200 Trash log entries, ignored paths and scan settings. No remote service, telemetry, accounts or external package downloads are used. The log has no copy of the files. Clearing history from **Scan settings** leaves settings and ignores in place. Removing an extra app folder forgets only apps discovered solely in that folder (plus legacy unrooted entries), preserving your `/Applications` baseline.

## Build and test

Use a recent Swift compiler from Xcode or Apple's Command Line Tools on macOS. From this directory run

```sh
./test.sh
./preview.sh
./build.sh
open ".build/Desmond’s Cleanup.app"
```

The build uses SwiftUI, AppKit, Foundation, Security, iconutil and codesign. It targets the build machine’s architecture. The test suite creates a temporary fixture library in this directory and uses an isolated mock Trash by default. The optional command `./test.sh --trash-fixture` moves a unique test file to the real macOS Trash and restores it. The preview harness renders sample data to `.build/` without using real scan results. It also checks selection, caching, sorting, ignoring, searching, Trash log recovery status and eligibility filtering.

## Source and licensing

The matching logic, app rules and location list were adapted from [Pearcleaner by Alin Lupascu](https://github.com/alienator88/Pearcleaner/tree/7724df7111bff82ae243301cf701992ef05ecf19/Pearcleaner/Logic). The modified source files are marked. See [Credits](Resources/Credits.txt) and the [full Apache 2.0 license with Commons Clause](Resources/Pearcleaner-LICENSE.txt). Preserve the license and applicable notices. The Commons Clause restricts selling software or services that derive substantial value from the covered software. The same notices are bundled with the app.

The test suite uses an isolated fixture library. It includes inaccessible folders, incomplete size checks, missing locations, renamed apps, shared browser helpers, LaunchAgent executable audits, Hardware UUID crash/ByHost records, Trash restore safety checks and ambiguous folder names.
