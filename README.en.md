<p align="center">
  <a href="README.md">简体中文</a> · <a href="README.zh-TW.md">繁體中文</a> · <b>English</b>
</p>

<p align="center">
  <img src="design/icon-selected-mirrored.png" width="92" alt="Mac Explorer icon">
</p>

<h1 align="center">Mac Explorer</h1>

<p align="center">
  <b>A native macOS file manager that never waits on the disk — and never silently overwrites your files.</b><br>
  Written from scratch in Swift &amp; AppKit for Apple Silicon. Zero Electron, zero WebView.<br>
  Windows 11 muscle memory, kernel-level speed, and 6-pass tamper-verified file transfers.
</p>

<p align="center">
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/github/v/release/qixiaoyu27/Mac-Explorer?style=flat-square&label=release&labelColor=2b3137&color=0078d4" alt="Latest release"></a>
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/stargazers"><img src="https://img.shields.io/github/stars/qixiaoyu27/Mac-Explorer?style=flat-square&label=stars&labelColor=2b3137&color=0078d4" alt="GitHub Stars"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon-3d444d?style=flat-square&labelColor=2b3137" alt="macOS 13+ Apple Silicon">
  <a href="native/README.md"><img src="https://img.shields.io/badge/Swift%20%2B%20AppKit-0%20Electron-3d444d?style=flat-square&labelColor=2b3137" alt="Swift + AppKit"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0-3d444d?style=flat-square&labelColor=2b3137" alt="AGPL-3.0"></a>
</p>

<p align="center">
  <a href="#install"><img src="https://img.shields.io/badge/Download_for_macOS-0078D4?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS"></a>
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/badge/GitHub_Releases-2b3137?style=for-the-badge&logo=github&logoColor=white" alt="GitHub Releases"></a>
  <a href="#how-fast"><img src="https://img.shields.io/badge/Benchmarks-2b3137?style=for-the-badge&logo=speedtest&logoColor=white" alt="Benchmarks"></a>
  <br>
  <sub><a href="#install">One-line install &amp; Homebrew</a> · <a href="docs/PERFORMANCE_BENCHMARK.md">Full Benchmark Paper (ZH)</a> · <a href="#faq">FAQ</a></sub>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/explorer-dark-0.1.25.png">
  <img src="docs/images/explorer-light-0.1.53.png" width="100%" alt="Mac Explorer window with tabs, editable breadcrumb address bar, folder tree, thumbnails, and status bar">
</picture>

<p align="center"><sub>Automatically adapts to system Light and Dark appearances (screenshots show earlier releases; current builds include 6-tab settings, ProMotion spring motion, batch rename, SMB server-side copy, and custom columns).</sub></p>

<table align="center">
  <tr>
    <td align="center" width="25%"><h3>11 ms</h3>to read 10,000 files<br><sub>30,000 files in 37 ms · 6.5× faster</sub></td>
    <td align="center" width="25%"><h3>1.49 s</h3>to copy 20,000 loose files<br><sub>matches unverified FileManager · with 6-pass verification</sub></td>
    <td align="center" width="25%"><h3>0.23 s</h3>to empty a 20,000-file folder<br><sub>2.27× faster than FileManager · 20k loose files in 0.39 s</sub></td>
    <td align="center" width="25%"><h3>0</h3>telemetry, accounts, or ads<br><sub>zero Electron · pure Swift · AGPL-3.0 open source</sub></td>
  </tr>
</table>

<br>

<table>
  <tr>
    <td width="33%" valign="top">
      <b>Never waits on the disk</b><br>
      Powered by Darwin <code>getattrlistbulk(2)</code> bulk enumeration, two-stage 6-thread parallel search, 4-worker batch transfers, and an in-process concurrent icon pipeline. 30,000 files read in 37 ms; 20,000-file recursive search in 4.9 ms.
    </td>
    <td width="33%" valign="top">
      <b>Paranoid about your data</b><br>
      Never silently overwrites collisions (<code>RENAME_EXCL</code>). Cross-directory transfers stage privately, run 6 tamper-verification passes, preserve nanosecond timestamps &amp; explicit ACLs, and publish atomically — for just +0.43 s on 20k files.
    </td>
    <td width="33%" valign="top">
      <b>Native, lean, and truly yours</b><br>
      Pure Swift &amp; AppKit with ProMotion spring motion — no Electron, Node.js, or WebView, 59 MiB Core Peak RSS. Real Cut &amp; Paste, editable UNC SMB address bar, archives as folders, Git/SVN, and peaceful coexistence with Finder.
    </td>
  </tr>
</table>

<p align="center">If Mac Explorer saves you time every day, a ⭐ <b>Star</b> on GitHub helps more Mac users coming from Windows discover it.</p>

<table>
  <tr>
    <td align="center" width="112"><a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="72" alt="Qingyu API"></a></td>
    <td>
      <strong>Qingyu API</strong><br>
      This is our own AI API gateway. Get more calls for less, and feel free to compare our prices with other providers. Write code, run scripts, or get through your daily work without sweating the bill.<br>
      <a href="https://llm.ching-jade.com/home"><strong>Just curious? Come take a look at the prices.</strong></a>
    </td>
  </tr>
</table>

---

## Why Mac Explorer (vs macOS Finder)

| Everyday Workflow | macOS Finder | Mac Explorer |
| --- | --- | --- |
| **Cut & Paste files** | No true Cut; requires `⌘C` + `⌥⌘V` | Real `⌘X` → `⌘V` Cut & Paste; failed moves preserve clipboard for retry |
| **Path navigation & NAS** | Separate `⇧⌘G` modal sheet | Editable breadcrumb path bar + suggestions + native `\\server\share` UNC SMB support |
| **Tree + Tabs + View memory** | Disjoint tree & views | Independent tab history + tear-off windows + resizable folder tree + 8 views remembered per folder (up to 5,000) |
| **Archives (ZIP/7z/RAR/tar)** | Double-click auto-extracts everything; legacy CJK ZIPs garble | Built-in `libarchive` streaming engine: browse like a folder, drag-extract items, auto-decodes legacy GB18030 ZIP names |
| **Batch rename** | Basic find/replace | Live per-item preview: prefix/suffix, replace, casing, strip brackets, numbering, extensions, collision-safe & undoable |
| **20,000-file batch ops** | Single-threaded, no per-item tamper verification | **Copy 20k loose files in 1.49 s, cut in 0.97 s, empty in 0.39 s** (1.30× geomean faster than `FileManager`) |
| **Verified transfers & NAS copy** | No mid-flight source/target tamper guard | 6-pass tamper verification + nanosecond dates/readonly/ACLs + **SMB server-side copy** (`libsmb2`) across shares |
| **Developer tools** | No built-in Git/SVN or terminal picker | Built-in Git/SVN badges, branch, diff, stage, commit, backup-protected discard + Terminal/Warp/iTerm2/Ghostty |
| **System footprint** | — | **Zero default system changes**; coexists with Finder; optional Desktop Mode & file viewer integration, 1-click reversible |

---

## How Fast

We benchmark both **20,000-file copy, move, trash & empty workloads** (78.1 MiB, 4 KiB/file) directly against unverified single-threaded macOS `FileManager` primitives (Finder's underlying lower bound), and a **14-configuration × 23-workload ablation study** across directory reading, sorting, grouping, icons, search, and AppKit UI (plus 960,000 adversarial sort/filter equivalence checks across 3 locales).

### 20,000-File Operations: Full 6-Pass Verification, Still 1.30× Faster Than Unverified `FileManager`

![20,000-file operations vs macOS FileManager](docs/images/perf/fig3_20k_vs_finder.png)

| 20,000-File Operation (4 KiB/file, 78.1 MiB) | Mac Explorer (`C7`) | v1.15.0 Baseline (`B0`) | macOS `FileManager` (Unverified) | Speedup vs `B0` |
| --- | ---: | ---: | ---: | ---: |
| **Copy + Paste 20,000 Loose Files** (`S3`) | **1.49 s** | 15.58 s | 1.48 s | **10.49×** (parity +4 ms, fully verified) |
| **Same-Vol Cut + Paste 20,000 Loose Files** (`S4b`) | **0.97 s** | 5.42 s | 1.19 s | **5.56×** (1.22× faster than `moveItem`) |
| **Trash 20,000 Loose Files (Isolated)** (`S5b`) | **0.92 s** | 6.16 s | 1.33 s | **6.73×** (1.45× faster than `moveItem`) |
| **APFS Copy 1 Folder of 20,000 Files** (`S1`) | **1.90 s** | 5.51 s | 1.46 s | **2.90×** (all 6 tamper checks cost +0.43 s) |
| **Verified Descriptor Copy (SMB/Direct)** (`S2`) | **2.96 s** | 21.41 s | 3.41 s (NoClone) | **7.24×** (1.15× faster than full write) |
| **Empty Trash: 1 Folder of 20,000 Files** (`S6a`) | **0.23 s** | 0.51 s | 0.52 s | **2.24×** (2.27× faster than `removeItem`) |
| **Empty Trash: 20,000 Top-Level Loose Files** (`S6b`) | **0.39 s** | 4.36 s | 0.62 s | **11.28×** (1.61× faster, incl. snapshot/inode check) |

### Browse, Sort, Icon, Search & UI: 7.44× Geomean Speedup, -61.2% Core Peak RSS

![23-workload browse, sort, icon, search, and UI speedups](docs/images/perf/fig1_core_speedups_23.png)

| Interactive Workload | Optimized (`C6`) | v1.15.0 (`HEAD`) | Speedup | Key Mechanism |
| --- | ---: | ---: | ---: | --- |
| Read 10,000-file folder (`W1`) | **11.3 ms** | 71.3 ms | **6.52×** | `getattrlistbulk(2)` 128 KiB bulk read |
| Read 30,000-file folder (`W1`) | **37.4 ms** | 213.3 ms | **5.81×** | Eliminates tens of thousands of `NSURL` / VFS calls |
| Recursive search across 20,000 files (`W5a`–`W5c`) | **4.9–7.4 ms** | 150.5–172.8 ms | **23.3–35.2×** | Two-stage 5-attr scan + 6 workers + linear wildcard |
| Group / Sort 10,000 files by kind (`W3a` / `W2b`) | **2.8 / 10.6 ms** | 448.1 / 394.4 ms | **162.5× / 37.2×** | Static kind table + index-permutation sort |
| 200 same-type icons / 90 mixed media (`W4a` / `W4b`) | **4.6 / 19.3 ms** | 61.7 / 100.2 ms | **14.2× / 5.17×** | In-process concurrent pipeline + `getxattr` binding check |
| Cold open 5,000-file folder / Mode+Group (`W7a` / `W7c`) | **46.8 / 68.0 ms** | 96.8 / 299.3 ms | **2.09× / 4.32×** | Active-view reload + O2 × O3 UTF-8 synergy |
| Core Peak RSS / 20k-bench Peak RSS | **59.1 / 501.9 MiB** | 152.0 / 685.9 MiB | **-61.2% / -26.8%** | Eliminated regex spikes, redundant `NSURL` & staging churn |

<details>
<summary><b>View all deep-dive charts, ablation breakdown, and reproduce on your own Mac</b></summary>

<br>

![Stage-by-stage X-ray breakdown for S1 and S3](docs/images/perf/fig4_stage_xray_s1_s3.png)

![14-config cumulative ablation and leave-one-out sensitivity](docs/images/perf/fig2_ablation_cum_and_loo.png)

![Cross-layer O2xO3 synergy and 30,000-file scaling curve](docs/images/perf/fig5_synergy_and_scaling.png)

![Peak RSS memory ablation across Core, UI, and 20k workloads](docs/images/perf/fig6_memory_ablation.png)

```sh
python3 -I native/scripts/perf-bench.py --fixtures /tmp/me-perf-fixtures --out native/output/perf-results --trials 9
python3 -I native/scripts/perf-bench-20k.py --fixtures /tmp/me-20k-fixtures --out native/output/perf-results-20k --trials 3 --rerun-all
```

Read the complete experimental paper with the full 14-config × 23-workload raw matrix (in Chinese): **[docs/PERFORMANCE_BENCHMARK.md](docs/PERFORMANCE_BENCHMARK.md)**.

</details>

<sub>Methodology note: Collected headless on Apple M6 (12-core) / 24 GiB RAM / internal APFS SSD / macOS 27.2.1 (warm VFS cache, medians over 3–9 trials; all 23 main workloads p < 0.001 via Mann-Whitney U). macOS baselines measure direct `FileManager` / `copyfile` calls without Finder GUI chrome (theoretical lower bound). Real external drives, physical NAS/SMB shares, and `~/.Trash` vary with media and network I/O. Verified across 17 core test suites, 52 parallel-batch stress assertions, 960,000 adversarial sort/filter checks, and 387 headless AppKit UI checks.</sub>

---

## What It Does

- **Browsing & 8 Views**: Drag-reorderable and tear-off tabs with independent history & optional session restore, resizable folder tree, editable breadcrumb path bar, 8 layouts, 6 configurable columns, folders-first sorting, collapsible grouping, per-folder memory (up to 5,000 folders), Space Quick Look, and mouse side-button / trackpad navigation.
- **File Operations & Batch Workflows**: Real Cut & Paste (`⌘X`/`⌘V`), document/Office templates, live-preview **Batch Rename** (prefix/suffix, replace, casing, bracket stripping, numbering, extension rules, collision-safe & undoable), Properties & Permissions inspector, multi-volume Trash with origin provenance, and 100-step inode-bound Undo/Redo.
- **Streaming Archives**: Bundled `libarchive` C helper — browse inside ZIP, 7z, RAR, and tar like ordinary folders, drag-extract items, create ZIPs, auto-decode legacy GB18030 Chinese ZIP filenames, and block path-traversal or symlink escapes.
- **Local, Cloud & NAS in One Place**: Mounted volumes with capacity & safe eject, Quick Access + Finder favorites import, iCloud Drive, built-in AirDrop discovery, Bonjour SMB & Windows UNC (`\\server\share`), plus same-server cross-share **SMB server-side copy** (`libsmb2`).
- **Developer & Power-User Controls**: Optional Git & SVN status badges, branch, diff, stage, commit, and backup-protected discard; open current folder in Terminal, Warp, iTerm2, Ghostty, or any custom `.app`; Light/Dark/System themes, ProMotion spring toggle, 10–24 pt typography, customizable toolbar & conflict-checked shortcuts, 3 languages, and opt-in experimental Desktop Mode.

<details>
<summary><b>Common keyboard shortcuts</b></summary>

| Action | Shortcut |
| --- | --- |
| Copy / Cut / Paste | <kbd>⌘C</kbd> / <kbd>⌘X</kbd> / <kbd>⌘V</kbd> |
| New tab / Switch tab | <kbd>⌘T</kbd> / <kbd>⌃Tab</kbd> |
| Go to folder | <kbd>⇧⌘G</kbd> |
| Search | <kbd>⌘F</kbd> |
| Rename | <kbd>Return</kbd> or <kbd>F2</kbd> |
| Quick Look | <kbd>Space</kbd> |
| Move to Trash | <kbd>⌘⌫</kbd> |
| Open settings | <kbd>⌘,</kbd> |

</details>

---

## Install

### One-Line Terminal Install (Recommended)

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

### Homebrew Cask

```sh
brew tap qixiaoyu27/tap
brew install --cask mac-explorer
```

### Manual DMG or Build This Branch from Source

- **Direct DMG**: Grab the latest `Mac-Explorer-Native-*-mac-arm64.dmg` (and `SHA256SUMS-native.txt`) from [GitHub Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases/latest) and drag to **Applications**.
- **Try the `性能优化` performance branch locally** (requires macOS 13+, Apple Silicon, Xcode Command Line Tools & Python 3):

```sh
git clone -b 性能优化 https://github.com/qixiaoyu27/Mac-Explorer.git
cd Mac-Explorer
python3 -I native/scripts/build.py
open 'native/output/Mac Explorer.app'
```

> [!IMPORTANT]
> **Official channels & code signing transparency**: Mac Explorer is distributed exclusively via [GitHub Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases) and the official Homebrew Tap (`qixiaoyu27/homebrew-tap`), with `SHA256SUMS-native.txt` published for every release. Public builds are currently **ad-hoc signed and unnotarized**. If macOS Gatekeeper warns on first launch, verify the checksum and allow it in System Settings → Privacy & Security, or build directly from source.

<details>
<summary>Upgrade from an earlier Electron version</summary>

Run the one-line installer above to migrate to the native Swift edition (the legacy in-app updater cannot perform this migration). Personal files are unaffected; preferences need to be reconfigured, and Finder favorites can be re-imported from Settings → General.

</details>

---

## FAQ

<details>
<summary><b>Does AGPL-3.0 affect personal or company everyday use?</b></summary>

No. AGPL-3.0 only applies obligations when you distribute a modified version or offer it over a network; everyday personal and workplace use is completely free with no extra requirements.

</details>

<details>
<summary><b>Does it replace Finder, modify system defaults, or send telemetry?</b></summary>

No. Mac Explorer leaves Finder untouched unless you explicitly opt into file-viewer integration or experimental Desktop Mode (both 1-click reversible). There is **zero telemetry, zero analytics, and zero accounts** — it only touches the network when you check for GitHub updates or connect to SMB shares yourself.

</details>

## What Mac Explorer Won't Do

- **No Electron, Chromium, or WebView** — pure native Swift + AppKit, keeping memory and battery for your real work.
- **No silent overwrites or unconfirmed permanent deletes** — speed never comes at the expense of file safety.
- **No hijacking macOS defaults** — nothing changes on your Mac unless you ask for it.
- **No telemetry, ads, accounts, or paywalled features** — every feature is free and open source for everyone.

---

## Feedback, Contributing & License

Found a rough edge or bug? Open an [issue](https://github.com/qixiaoyu27/Mac-Explorer/issues) with your app version, macOS version, and steps to reproduce (with personal info removed). Contributions are welcome — see [native/README.md](native/README.md), [docs/PERFORMANCE_BENCHMARK.md](docs/PERFORMANCE_BENCHMARK.md), and [AGENTS.md](AGENTS.md).

<details>
<summary>Versioning policy</summary>

<a id="versioning-policy"></a>

We follow SemVer: PATCH for compatible fixes, MINOR for compatible features, and MAJOR for incompatible changes. Version numbers change only for official GitHub releases, not for everyday development, testing, or local builds. Published versions, tags, and release assets are never overwritten.

</details>

### Star History

<a href="https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=qixiaoyu27/Mac-Explorer&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=qixiaoyu27/Mac-Explorer&type=Date" alt="Mac Explorer Star History">
  </picture>
</a>

---

[AGPL-3.0 license](LICENSE) · Interface icons include [Lucide artwork (ISC)](native/ICON-LICENSE.txt)
