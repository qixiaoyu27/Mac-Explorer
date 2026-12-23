# Mac Explorer contributor guide

Mac Explorer is a native Swift and AppKit file manager for Apple Silicon Macs running macOS 13 or later. Preserve familiar Windows File Explorer workflows while respecting macOS permissions, file associations and system settings.

## Before you start

- Check `git status -sb` and `git worktree list`. Work in the requested checkout and preserve unrelated changes. `main` maintains the native app, `性能优化` holds performance experiments, and `electron` preserves the legacy implementation.
- **Run all native builds and checks in the background.** Never open, raise or activate app windows. Do not use `open`, `--foreground` or `--direct-launch` to validate the app. Skip checks that require a visible or active window and report the gap.
- Keep generated output out of Git, including `native/output/`, `native/.build/` and `release/`. Never commit credentials, private paths, live server addresses or personal files.

## Where to make changes

Use [the native guide](native/README.md) for implementation details and [Package.swift](native/Package.swift) for target dependencies.

| Area | Location |
| --- | --- |
| Directory reads, search, sorting, file actions, transfers, Trash and version control | [ExplorerCore](native/Sources/ExplorerCore) |
| Windows, tabs, navigation, selection, settings, shortcuts, icons and motion | [MacExplorerNative](native/Sources/MacExplorerNative) |
| SMB integration | [SMBTransport](native/Sources/SMBTransport) and [pinned libsmb2 sources](native/Vendor/libsmb2/README.mac-explorer.md) |
| Archive helper | [ArchiveReader.c](native/Helpers/ArchiveReader.c) |
| UI translations | [Native locales](native/Resources/locales) |
| Builds, checks and packaging | [Native scripts](native/scripts) and [core tests](native/Tests/ExplorerCoreTests) |

The native app does not require an Electron runtime. Its build still uses `electron/native/FileIcon.swift`, `electron/templates/` and `design/icon-selected-mirrored.png`. Check dependencies before moving or removing legacy resources.

## Implementation rules

- Match nearby Swift code: two-space indentation, UpperCamelCase types and lowerCamelCase members. Keep filesystem logic in ExplorerCore and AppKit updates on the main actor. Avoid blocking the UI with directory scans, network requests or thumbnail generation.
- Follow [DESIGN.md](DESIGN.md) for Explorer layouts and interactions. Preserve keyboard access, selection, scroll position, light and dark appearances, the animation toggle and Reduce Motion. Do not use triangle characters for expand or collapse controls.
- Keep visible copy to labels, data, concise status or error messages and essential confirmations. Put optional help behind a question-mark control available on hover or keyboard focus. Avoid persistent instructions, marketing and implementation details.
- Use the existing `NL(...)` localization pattern. Keep Simplified Chinese source strings, [Traditional Chinese](native/Resources/locales/zh-TW.json) and [English](native/Resources/locales/en.json) in sync, including interpolation slots.
- Never overwrite an existing file on a name collision or permanently delete user files. Preserve transfer verification, cancellation, undo and recovery paths. Do not weaken path, identity or symlink checks to speed up an operation.
- Do not replace Finder, enable desktop integration, change system defaults or connect to personal shares without explicit authorization. Keep Finder imports read-only.
- For legacy Electron work only, use strict TypeScript, two-space indentation, single quotes and semicolons. Keep Node access in the main process, validate IPC arguments and preserve context isolation and CSP.

## Build and verify

Run from the repository root on macOS with Xcode Command Line Tools and Python 3. Use the relevant checks for the change. For native changes, the standard sequence is:

```sh
python3 -I native/scripts/build.py
python3 -I native/scripts/check-core.py
python3 -I native/scripts/smoke.py --validation
```

The build creates a local ad-hoc-signed app, not an installation. Use `build.py --validation` for a separate validation bundle. The default [smoke runner](native/scripts/smoke.py) delegates to headless navigation checks; it does **not** verify a launched app, DMG or ZIP.

| Change | Focused check from the repository root |
| --- | --- |
| File operations, rename or metadata | `python3 -I native/scripts/check-core.py FileActionChecks BatchRenameChecks MetadataTransferChecks` |
| Trash or archives | `python3 -I native/scripts/check-trash.py` or `python3 -I native/scripts/check-archives.py` |
| Git or SVN | `python3 -I native/scripts/check-vcs.py` |
| UI strings and errors | `python3 -I native/scripts/check-localization.py` |
| Native installer | `python3 -I native/scripts/check-native-install.py` |

Use fresh temporary directories for destructive tests, never the real Trash or a user's working files. Cover collisions, symlinks, partial failures, cancellation and source preservation. Use isolated preferences, repositories and network fixtures. Clearly distinguish fixture captures, source checks and packaged-app verification.

For documentation-only changes, run `git diff --check`, verify links, assets and command examples, and inspect affected Markdown rendering. Do not run installers or launch the app just to check documentation.

## Performance experiments

On `性能优化`, read the [benchmark report](docs/PERFORMANCE_BENCHMARK.md) before changing the measurements or quoting results.

- [Browsing and UI](native/scripts/perf-bench.py) and [20,000-file operations](native/scripts/perf-bench-20k.py) are separate suites. Use fresh, dedicated fixture and output directories. Do not mix cached measurements from different revisions.
- Record the commit, baseline, optimization switches, hardware, filesystem, cache state, workload, trial count and summary statistic. Compare equivalent outputs as well as elapsed time.
- Distinguish the unmodified source from the all-off configuration. Do not pair times from one baseline with a speedup computed against another. Separate whole-folder operations from selecting individual files.
- Label experimental results as such. Foundation `FileManager` timings are not Finder UI measurements. Local fixtures do not establish performance on a physical NAS, external volume or system Trash.

## Documentation and pull requests

- Keep [简体中文](README.md), [繁體中文](README.zh-TW.md) and [English](README.en.md) aligned on features, requirements, installation, updates and benchmark scope. Use matching localized screenshots with non-personal sample data. Preserve the installation and version-policy anchors used by other documents.
- The README uses one command for both installation and updates. Verify it against [install-native.sh](native/scripts/install-native.sh). Keep the confirmation, notarization and quarantine disclosures accurate. Do not present a stable installer as a way to install an experimental branch.
- Use concise imperative commit subjects, for example `Add directory navigation`. Keep each PR focused on one task. Explain why, link relevant issues, list checks and gaps, and include safe screenshots for visual changes.

## Releases and attribution

- Use the [project release skill](.agents/skills/mac-explorer-release/SKILL.md) for packaging, installation, source pushes and GitHub releases. Treat these as separate actions requiring authorization. A branch push is not permission to merge, tag or publish.
- For native builds, [native/VERSION](native/VERSION) supplies the app version. [package-release.py](native/scripts/package-release.py) packages the native app; it does not install or publish it. Do not substitute legacy Electron packaging commands.
- From 1.0.0, follow the SemVer policy in [README.md](README.md#版本策略): PATCH for compatible fixes, MINOR for compatible features, MAJOR for incompatible changes. Choose versions from accumulated release scope, not build count; never overwrite published versions.
- Keep public release notes focused on changes, contributor credit, and installation. Do not include a validation section or test inventory; still perform necessary release checks internally.
- Credit contributions inline after each update item: `（#123，@author）`, linking the PR and its author. Credit the actual contributors rather than only the person who merged the PR.
- Verify attribution against the commits and merged PRs included since the previous release; do not present older contributions as new changes.
- For direct commits without a PR, use `（@author，abc1234）` with links to the author and commit. Never invent a PR number or author.
- Add a separate `贡献者` section when needed to acknowledge verified testing, feedback, or other contributions not already credited in the update items.
- Reopen the published GitHub Release and verify the saved notes and attribution links after publishing or editing.
