<h1 align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt=""><br>
  Mac Explorer
</h1>

<p align="center">
  <strong>Windows File Explorer workflows in a native Mac app.</strong><br>
  Keep your familiar shortcuts and folder tree. Bring your Finder favorites and servers along.
</p>

<p align="center">
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/github/v/release/qixiaoyu27/Mac-Explorer?style=flat&amp;label=release&amp;labelColor=484848&amp;color=328263" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-4a6fae?style=flat&amp;labelColor=484848&amp;logo=apple&amp;logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/chip-Apple%20Silicon-557947?style=flat&amp;labelColor=484848" alt="Apple Silicon">
  <a href="native/README.md"><img src="https://img.shields.io/badge/code-Swift-b96340?style=flat&amp;labelColor=484848&amp;logo=swift&amp;logoColor=white" alt="Swift"></a>
  <a href="native/README.md"><img src="https://img.shields.io/badge/UI-AppKit-80609b?style=flat&amp;labelColor=484848" alt="AppKit"></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> &nbsp; / &nbsp; <a href="README.zh-TW.md">繁體中文</a> &nbsp; / &nbsp; <strong>English</strong>
</p>

<img src="docs/images/showcase/en-hero-light.webp" width="100%" alt="Travel folder with three tabs, a folder tree, photo thumbnails and the details pane">

<p align="center">
  <a href="#installation"><strong>Install &amp; update</strong></a> &nbsp; · &nbsp;
  <a href="#highlights">Highlights</a> &nbsp; · &nbsp;
  <a href="#benchmarks">Benchmarks</a>
</p>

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

| Action | Windows | Mac |
| :--- | :--- | :--- |
| Cut and paste | `Ctrl+X`, `Ctrl+V` | `⌘X`, `⌘V` |
| Edit the address | `Alt+D` or `Ctrl+L` | `⇧⌘G` |
| Go up one level | `Alt+↑` | `⌘↑` |
| New tab | `Ctrl+T` | `⌘T` |
| Rename | `F2` | `Return` |

## Benchmarks

<p align="center"><sub>Experimental branch · not the stable release</sub></p>

<table align="center">
  <tr>
    <td align="center" valign="top" width="25%"><strong>11.3&#8239;ms</strong><br><sub>Read 10k entries</sub></td>
    <td align="center" valign="top" width="25%"><strong>1.49&#8239;s</strong><br><sub>Copy 20k files</sub></td>
    <td align="center" valign="top" width="25%"><strong>0.97&#8239;s</strong><br><sub>Move 20k on one volume</sub></td>
    <td align="center" valign="top" width="25%"><strong>7.44×</strong><br><sub>Speedup across 23 tests</sub></td>
  </tr>
</table>

On the experimental branch, **copying 20,000 individually selected files went from 15.58 s to 1.49 s**. Copying an entire folder was a separate test: with 20,000 files spread across 200 subfolders, it went from 5.51 s to 1.90 s.

![Median times for 20,000 files: copy fell from 15.58 to 1.49 seconds, same-volume move from 5.42 to 0.97, move to an isolated Trash from 6.16 to 0.92, and empty Trash from 4.36 to 0.39.](docs/images/perf/file-operations.svg)

<sub>Apple M6 · 24 GiB · Internal APFS SSD · 4 KiB per file · Median of 2–3 runs per operation. B0 disables the branch's optimizations; C7 enables all seven. Tests used an isolated Trash, not the Finder interface or a physical NAS.</sub>

In a separate browsing test, reading a directory with 10,000 entries went from **71.3 ms to 11.3 ms**. Across 23 workloads, the geometric mean speedup was **7.44×** over the unmodified v1.15.0 source.

[Full report and charts (Chinese)](docs/PERFORMANCE_BENCHMARK.md) &nbsp; · &nbsp; [Browsing and search benchmarks](native/scripts/perf-bench.py) &nbsp; · &nbsp; [File operation benchmarks](native/scripts/perf-bench-20k.py)

## FAQ

**Does it replace Finder?** No. You can use both. Mac Explorer only changes the default file viewer with your consent, and you can switch back to Finder in Settings.

**What happens if a file already exists?** Copying, moving, and extracting files won't silently overwrite existing items. Regular local deletions go to the Trash, where you can restore them.

## Contributing

When [reporting a problem](https://github.com/qixiaoyu27/Mac-Explorer/issues), include your app and macOS versions and steps to reproduce it. Redact private paths. For code and test contributions, see the [development guide](native/README.md) and [contribution guidelines](AGENTS.md).

### Versioning

We follow SemVer: PATCH for compatible fixes, MINOR for compatible features, and MAJOR for breaking changes. We bump versions only for official releases and never overwrite published releases, tags, or assets.

---

<a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="44" align="left" alt=""></a>
**[Qingyu API](https://llm.ching-jade.com/home)** is the author's own AI API gateway, not a sponsor.<br>
[Browse models and pricing](https://llm.ching-jade.com/home).

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide icons (ISC)](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [Release notes](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star history](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
