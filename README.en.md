<div align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt="Mac Explorer icon">
  <h1>Mac Explorer</h1>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <a href="README.zh-TW.md">繁體中文</a> &nbsp;·&nbsp; <strong>English</strong></p>
  <h3>Familiar workflows. A Mac experience.</h3>
  <p>A native macOS file manager that brings familiar Windows file management habits to your Mac.<br>From work documents to personal photos, built for the files you work with every day.</p>
  <p>
    <a href="#installation"><strong>Quick install</strong></a> &nbsp;·&nbsp;
    <a href="#highlights">Features</a> &nbsp;·&nbsp;
    <a href="#benchmarks">Benchmarks</a> &nbsp;·&nbsp;
    <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases">Release notes</a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/platform-macOS%2013%2B-007ec6" alt="macOS 13+">
    <img src="https://img.shields.io/badge/chip-Apple%20Silicon-0e7490" alt="Apple Silicon">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0-4c8a10" alt="AGPL-3.0 license"></a>
    <a href="native/README.md"><img src="https://img.shields.io/badge/language-Swift-8641a5?logo=swift&amp;logoColor=white" alt="Swift"></a>
    <a href="native/README.md"><img src="https://img.shields.io/badge/interface-AppKit-d05b23" alt="AppKit"></a>
  </p>
</div>

<br>

<img src="docs/images/showcase/en-hero-light.webp" width="100%" alt="Travel folder with three tabs, a folder tree, photo thumbnails and the details pane">

## Installation

**One command installs or updates Mac Explorer.** Run it in Terminal for the latest stable release. To update, quit Mac Explorer first and run the same command again.

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

Mac Explorer is not notarized by Apple. After you confirm with `y`, the [installer](https://github.com/qixiaoyu27/Mac-Explorer/blob/main/native/scripts/install-native.sh) verifies the SHA-256 checksum, removes the quarantine flag from this copy only, and opens the app.

## Highlights

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/en-finder.webp" width="100%" alt="Import Finder favorites and servers">
      <p><strong>Import Finder favorites and servers</strong><br>Bring folders into Quick Access and saved SMB servers into Network. Existing pins stay put, and servers only connect when you choose.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/en-regex.webp" width="100%" alt="Search by regular expression">
      <p><strong>Search by regular expression</strong><br>In regex mode, <code>\.(jpg|heic)$</code> finds both photo formats across subfolders. You can also use plain text, wildcards, date and size filters.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/en-keys.webp" width="100%" alt="Customize your shortcuts">
      <p><strong>Customize your shortcuts</strong><br>Cut and paste with Ctrl or ⌘. Record your own shortcuts, catch conflicts before saving and reset individual actions to their defaults.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/en-motion.webp" width="100%" alt="Native motion, with an off switch">
      <p><strong>Native motion, with an off switch</strong><br>Spring animations smooth out tab changes and pane transitions. Prefer an instant switch? Turn off animations in Appearance without affecting other apps.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/en-terminal.webp" width="100%" alt="Open the current folder in your terminal">
      <p><strong>Open the current folder in your terminal</strong><br>Add a terminal button to the toolbar. Choose Terminal, Warp, iTerm2, Ghostty or another terminal app that opens folders.</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/en-git.webp" width="100%" alt="Git and SVN integration">
      <p><strong>Git and SVN integration</strong><br>See status badges on files and parent folders. Right-click to inspect diffs, stage files or commit changes. Requires the corresponding Git or SVN command-line tools.</p>
    </td>
  </tr>
</table>

<sub>Offscreen native captures with sample files. Wallpaper and travel photos generated with AI.</sub>

### Windows and Mac shortcuts

Press `Ctrl+L` to paste a Windows share path like `\\server\share`. Cut and paste across tabs and press Space for Quick Look. Each folder remembers its layout, sort order and column widths.

In the file list, type `D` to select the first file or folder starting with D. Keep typing to narrow the match, or press `Tab` to cycle through matches. Pause for more than a second to start over.

| Action | Windows | Mac |
| :--- | :--- | :--- |
| Cut and paste | `Ctrl+X`, `Ctrl+V` | `⌘X`, `⌘V` |
| Edit the address | `Alt+D` or `Ctrl+L` | `⇧⌘G` |
| Go up one level | `Alt+↑` | `⌘↑` |
| New tab | `Ctrl+T` | `⌘T` |
| Rename | `F2` | `Return` |

## Benchmarks

### Finder and Mac Explorer · Copies and same-volume moves

Copying one folder containing **20,000 files** took **4.27 s** in Finder and **1.94 s** in Mac Explorer. Copying its 200 subfolders as a batch took **6.77 s** and **1.97 s**, respectively.

We timed each call until it returned. Finder ran via AppleScript, including interprocess communication and the reply. Mac Explorer ran through its transfer core directly. Returning a large list of files to the script can take substantial time. **These timings do not measure the speed of drag-and-drop or paste in the two apps.**

![Finder (AppleScript) / Mac Explorer (Core) · Copy one folder 4.27 s / 1.94 s · Copy 200 subfolders 6.77 s / 1.97 s · Copy 1,000 files 5,969.40 ms / 81.37 ms · Move one folder 61.12 ms / 0.48 ms · Move 200 subfolders 903.30 ms / 70.95 ms · Move 1,000 files 3,812.28 ms / 40.03 ms](docs/images/perf/file-operations.svg)

<sub>Apple M6 · 24 GiB RAM · Internal APFS SSD · 4 KiB per file. Medians of four rounds with alternating order. We verified names, contents and source state after every run. Bar lengths are comparable within each row.</sub>

[Methods and per-run results (Chinese)](docs/FINDER_COMPARISON.md) · [Benchmark source](native/scripts/FinderComparison.swift)

### Mac Explorer version comparison · Browsing and search

Reading a directory with 10,000 entries went from **71.28 ms to 11.28 ms**. A wildcard search across 20,000 files went from **150.51 ms to 5.24 ms**. Across 23 tests, the geometric mean speedup was **7.44×** over the v1.15.0 source.

![Speedups over v1.15.0. Read a directory 6.32×, sort by type 37.10×, wildcard search 28.72×, load thumbnails 5.19× and switch views and group files 4.40×.](docs/images/perf/browsing-en.svg)

### Peak memory use compared with v1.15.0

- The core benchmark process used **61% less** memory at peak, dropping from 152.0 to 59.1 MiB.
- The UI benchmark process used **29% less**, dropping from 355.9 to 251.5 MiB.

<sub>Browsing and memory figures come from the pre-merge comparison against v1.15.0. Times are medians of 5–9 runs with warm caches for directory reads and searches.</sub>

[Full report in Chinese](docs/PERFORMANCE_BENCHMARK.md) · [Batch operation benchmarks](native/scripts/perf-bench-20k.py) · [Browsing and search benchmarks](native/scripts/perf-bench.py)

## FAQ

**Does it replace Finder?** No. You can use both. Mac Explorer only changes the default file viewer with your consent, and you can switch back to Finder in Settings.

**What happens if a file already exists?** Copying, moving, and extracting files won't silently overwrite existing items. Regular local deletions go to the Trash, where you can restore them.

## Contributing

[Report a bug or request a feature](https://github.com/qixiaoyu27/Mac-Explorer/issues/new/choose) · [Contributing guide](CONTRIBUTING.md#english) · [Build and test locally](native/README.md)

### Versioning

We follow SemVer: PATCH for compatible fixes, MINOR for compatible features, and MAJOR for breaking changes. We bump versions only for official releases and never overwrite published releases, tags, or assets.

---

<a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="44" align="left" alt=""></a>
**[Qingyu API](https://llm.ching-jade.com/home)** is the author's own AI API gateway, not a sponsor.<br>
[Browse models and pricing](https://llm.ching-jade.com/home).

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide icons (ISC)](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [Release notes](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star history](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
