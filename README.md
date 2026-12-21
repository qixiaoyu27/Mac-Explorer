<p align="center">
  <b>简体中文</b> · <a href="README.zh-TW.md">繁體中文</a> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="design/icon-selected-mirrored.png" width="92" alt="Mac Explorer 图标">
</p>

<h1 align="center">Mac Explorer</h1>

<p align="center">
  <b>专为 macOS 打造的原生极速文件管理器——比 Finder 更顺手，批量操作快过系统原语，绝不静默丢文件。</b><br>
  纯原生 Swift + AppKit，零 Electron / WebView 臃肿。<br>
  把 Windows 11 的顺手操作、内核级的响应速度与 6 轮防篡改文件安全带到 Apple Silicon。
</p>

<p align="center">
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/github/v/release/qixiaoyu27/Mac-Explorer?style=flat-square&label=release&labelColor=2b3137&color=0078d4" alt="最新版本"></a>
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/stargazers"><img src="https://img.shields.io/github/stars/qixiaoyu27/Mac-Explorer?style=flat-square&label=stars&labelColor=2b3137&color=0078d4" alt="GitHub Stars"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon-3d444d?style=flat-square&labelColor=2b3137" alt="macOS 13+ Apple Silicon">
  <a href="native/README.md"><img src="https://img.shields.io/badge/Swift%20%2B%20AppKit-0%20Electron-3d444d?style=flat-square&labelColor=2b3137" alt="Swift + AppKit"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0-3d444d?style=flat-square&labelColor=2b3137" alt="AGPL-3.0"></a>
</p>

<p align="center">
  <a href="#安装与下载"><img src="https://img.shields.io/badge/Download_for_macOS-0078D4?style=for-the-badge&logo=apple&logoColor=white" alt="下载 macOS 版"></a>
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/badge/GitHub_Releases-2b3137?style=for-the-badge&logo=github&logoColor=white" alt="GitHub Releases"></a>
  <a href="#有多快实测数据"><img src="https://img.shields.io/badge/Benchmarks-2b3137?style=for-the-badge&logo=speedtest&logoColor=white" alt="性能实测"></a>
  <br>
  <sub><a href="#安装与下载">一键安装与 Homebrew</a> · <a href="docs/PERFORMANCE_BENCHMARK.md">阅读完整实验论文</a> · <a href="#常见问题faq">常见问题</a></sub>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/explorer-dark-0.1.25.png">
  <img src="docs/images/explorer-light-0.1.53.png" width="100%" alt="Mac Explorer 界面预览：多标签页、可编辑面包屑路径栏、左侧目录树、缩略图预览与状态栏">
</picture>

<p align="center"><sub>自动适配系统浅色 / 深色外观（图示为早期版本，当前版本新增 6 页设置、ProMotion 弹簧动效、批量重命名、SMB 服务端直拷与更多列自定义，以实际应用为准）。</sub></p>

<table align="center">
  <tr>
    <td align="center" width="25%"><h3>11 ms</h3>读取 10,000 个文件<br><sub>30,000 文件仅 37 ms · 较基线快 6.5×</sub></td>
    <td align="center" width="25%"><h3>1.49 s</h3>复制 20,000 个散装文件<br><sub>与无校验 FileManager 持平 · 含 6 轮防篡改校验</sub></td>
    <td align="center" width="25%"><h3>0.23 s</h3>清空 20,000 文件目录<br><sub>比 macOS FileManager 快 2.27× · 2 万散文件 0.39 s</sub></td>
    <td align="center" width="25%"><h3>0</h3>遥测、账号、广告<br><sub>零 Electron · 纯原生 Swift · AGPL-3.0 开源</sub></td>
  </tr>
</table>

<br>

<table>
  <tr>
    <td width="33%" valign="top">
      <b>快到不让磁盘拖住手</b><br>
      基于 macOS 内核 <code>getattrlistbulk(2)</code> 批量读取、两阶段 6 并发轻量搜索、4 并发批量传输与进程内图标管线。30,000 文件目录 37 ms 读完，20,000 文件跨树搜索仅 4.9 ms，配合 ProMotion 弹簧动效始终跟手。
    </td>
    <td width="33%" valign="top">
      <b>敢对数据立军令状</b><br>
      绝不静默覆盖同名文件（<code>RENAME_EXCL</code>）；跨目录传输执行私有暂存、6 轮防篡改快照、纳秒日期与显式 ACL 复核、原子发布；100 步 inode 强绑定撤销/重做与防逃逸多卷回收站，安全税压至仅 +0.43 s。
    </td>
    <td width="33%" valign="top">
      <b>真正顺手的 Mac 原生体验</b><br>
      纯 Swift + AppKit，没有 Electron、Node.js 或 WebView，Core 峰值内存仅 59 MiB。真剪切粘贴、地址栏直输路径与 UNC SMB、压缩包像文件夹一样浏览、内置 Git/SVN，且随时与 Finder 和平共存。
    </td>
  </tr>
</table>

<p align="center">如果 Mac Explorer 帮你省下了每天整理文件的时间，点一颗 ⭐ <b>Star</b> 可以让更多从 Windows 切到 Mac 的用户看到它。</p>

<table>
  <tr>
    <td align="center" width="112"><a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="72" alt="青玉 API"></a></td>
    <td>
      <strong>青玉 API</strong><br>
      这是我自己的 AI API 中转站，不是接的赞助。市面主流大模型全覆盖，精品线路服务器。主打一个稳定便宜量大，欢迎和同行比价。不管是写代码、跑脚本，还是处理日常工作，想用就用不用心疼。<br>
      <a href="https://llm.ching-jade.com/home"><strong>不管用不用，先点进来看看价格吧～</strong></a>
    </td>
  </tr>
</table>

---

## 为什么选择 Mac Explorer（对比系统 Finder）

从 Windows 切到 macOS，或者每天需要高频处理上万文件与 NAS 共享，Finder 有太多让人停下来想一秒的摩擦。Mac Explorer 直接逐项补齐：

| 日常高频痛点 | macOS Finder | Mac Explorer |
| --- | --- | --- |
| **剪切并移动文件** | 无真剪切，需记 `⌘C` + `⌥⌘V` | 原生真剪切 `⌘X` → 粘贴 `⌘V`，失败保留原剪贴板可重试 |
| **路径直达与 NAS 地址** | 需额外按 `⇧⌘G` 弹窗输入 | 顶部可编辑面包屑地址栏 + 自动建议 + 原生支持 `\\server\share` UNC 路径 |
| **目录树 + 多标签 + 视图记忆** | 视图与树割裂，切换容易丢位置 | 独立标签历史 + 拖拽出独立窗口 + 可调宽目录树 + 8 种视图（按文件夹记忆多达 5,000 处） |
| **压缩包查看与解压** | 双击直接全量解压，旧中文 ZIP 易乱码 | 内置 `libarchive` 流式引擎：像文件夹一样先浏览再拖出解压，自动解码旧式 GB18030 中文文件名 |
| **批量重命名** | 基础替换，缺少实时预览与灵活规则 | 实时逐项预览：前后缀、查找替换、大小写、去括号、序列编号、改扩展名、防碰撞且整批可撤销 |
| **大批量复制 / 剪切 / 清空** | 单线程无逐项防篡改校验 | **20,000 散文件复制 1.49 s、剪切 0.97 s、清空 0.39 s**（综合快于单线程 `FileManager` 1.30×） |
| **文件传输防篡改与 NAS 直拷** | 无传输中源/目标变更校验 | 6 轮防篡改校验 + 纳秒日期/只读/显式 ACL 保留 + 同服务器跨共享 **SMB 服务端直拷**（`libsmb2`） |
| **开发者工作流** | 无原生 Git/SVN 状态与终端入口 | 内置 Git/SVN 角标、分支、差异、暂存/提交/带备份丢弃 + 一键在 Terminal/Warp/iTerm2/Ghostty 打开 |
| **系统侵入性** | — | **默认零修改系统项**，不强制替换 Finder；可选桌面模式与默认文件查看器，随时一键还原 |

---

## 有多快（实测数据）

我们不只测单个排序微基准，而是构建了**两套完整受控实验**：
1. **20,000 文件真实内容复制 / 剪切 / 回收站 / 清空**（78.1 MiB，每文件 4 KiB），与 Finder 底层调用的无校验单线程 macOS `FileManager` 原语（理论时间下界）同会话直接对比；
2. **23 项浏览、排序、分组、图标、搜索与端到端 UI 负载**的 14 配置全消融实验（O1–O6 累积叠加 + 留一法 LOO + 960,000 次跨三语种对抗等价校验）。

### 20,000 量级文件操作：带 6 轮防篡改校验，综合仍快于无校验 `FileManager` 1.30×

![20,000 文件操作对比 macOS FileManager](docs/images/perf/fig3_20k_vs_finder.png)

| 20,000 文件场景（4 KiB/文件，78.1 MiB） | Mac Explorer 优化版 (`C7`) | v1.15.0 基线 (`B0`) | macOS `FileManager`（无校验下界） | 相对基线提速 |
| --- | ---: | ---: | ---: | ---: |
| **全选复制粘贴 20,000 散装文件** (`S3`) | **1.49 s** | 15.58 s | 1.48 s | **10.49×**（与原语持平，含完整校验） |
| **同卷剪切移动 20,000 散装文件** (`S4b`) | **0.97 s** | 5.42 s | 1.19 s | **5.56×**（比 `moveItem` 快 1.22×） |
| **移入隔离回收站 20,000 散装文件** (`S5b`) | **0.92 s** | 6.16 s | 1.33 s | **6.73×**（比 `moveItem` 快 1.45×） |
| **复制 1 个 20,000 文件目录（APFS）** (`S1`) | **1.90 s** | 5.51 s | 1.46 s | **2.90×**（6 轮安全校验净开销仅 +0.43 s） |
| **描述符安全拷贝（SMB/直写路径）** (`S2`) | **2.96 s** | 21.41 s | 3.41 s（非克隆全写） | **7.24×**（快于单线程全写 1.15×） |
| **清空回收站：1 个 20,000 文件目录** (`S6a`) | **0.23 s** | 0.51 s | 0.52 s | **2.24×**（比 `removeItem` 快 2.27×） |
| **清空回收站：20,000 顶层散文件** (`S6b`) | **0.39 s** | 4.36 s | 0.62 s | **11.28×**（含快照与 inode 核验仍快 1.61×） |

### 万级目录浏览、检索、排序与 UI：23 项负载几何均值提速 7.44×，内存直降 61.2%

![全量 23 项浏览、排序、图标、搜索与 UI 加速比总览](docs/images/perf/fig1_core_speedups_23.png)

| 高频交互负载 | 优化后 (`C6`) | v1.15.0 原版 (`HEAD`) | 加速比 | 核心优化机制 |
| --- | ---: | ---: | ---: | --- |
| 读取 10,000 文件目录 (`W1`) | **11.3 ms** | 71.3 ms | **6.52×** | `getattrlistbulk(2)` 128 KiB 批量枚举 |
| 读取 30,000 文件目录 (`W1`) | **37.4 ms** | 213.3 ms | **5.81×** | 消除数万次 `NSURL` 与逐项属性查询 |
| 20,000 文件递归检索 (`W5a`–`W5c`) | **4.9–7.4 ms** | 150.5–172.8 ms | **23.3–35.2×** | 两阶段 5 属性轻量扫描 + 6 并发 + 线性通配 |
| 10,000 文件类型分组 / 排序 (`W3a` / `W2b`) | **2.8 / 10.6 ms** | 448.1 / 394.4 ms | **162.5× / 37.2×** | 零正则静态类型表 + 索引置换排序（96 万次对抗零偏差） |
| 200 同类图标 / 90 混合媒体缩略图 (`W4a` / `W4b`) | **4.6 / 19.3 ms** | 61.7 / 100.2 ms | **14.2× / 5.17×** | 进程内并发管线 + `getxattr` 快速绑定检测 + L1/L2 缓存 |
| 5,000 文件端到端冷开 / 视图切换分组 (`W7a` / `W7c`) | **46.8 / 68.0 ms** | 96.8 / 299.3 ms | **2.09× / 4.32×** | 仅重载活动视图 + O2 × O3 连续 UTF-8 跨层协同 |
| Core 进程峰值内存 / 2 万文件峰值内存 | **59.1 / 501.9 MiB** | 152.0 / 685.9 MiB | **-61.2% / -26.8%** | 消除瞬时正则堆尖峰、冗余 `NSURL` 与独立暂存目录 |

<details>
<summary><b>展开全部深度图表、完整消融数据与本地复现命令</b></summary>

<br>

**传输阶段耗时 X 光拆解（S1 六轮安全税压降 92.2%，S3 探测开销 3,499 ms → 0.2 ms）**

![传输阶段耗时 X 光拆解](docs/images/perf/fig4_stage_xray_s1_s3.png)

**14 配置累积消融轨迹（1.00× → 7.50×）与留一法（LOO）贡献度排名**

![14 配置累积消融与 LOO 分析](docs/images/perf/fig2_ablation_cum_and_loo.png)

**O2 × O3 跨层非线性协同（消除 17% 非连续 UTF-16 `CFString`）与 30,000 文件扩展曲线**

![跨层协同与扩展性曲线](docs/images/perf/fig5_synergy_and_scaling.png)

**多维度峰值内存消融（Core / UI / 2 万文件基准）**

![多维度峰值内存消融](docs/images/perf/fig6_memory_ablation.png)

**在你的 Mac 上亲自复现全部基准**：

```sh
# 23 项浏览/排序/图标/搜索/UI 14 配置全消融
python3 -I native/scripts/perf-bench.py --fixtures /tmp/me-perf-fixtures --out native/output/perf-results --trials 9

# 20,000 文件复制/剪切/回收站/清空对比 macOS 原语
python3 -I native/scripts/perf-bench-20k.py --fixtures /tmp/me-20k-fixtures --out native/output/perf-results-20k --trials 3 --rerun-all
```

完整统计方法、14 配置 × 23 负载全量原始矩阵、回归验证清单与覆盖边界，请参阅学术实验论文：**[docs/PERFORMANCE_BENCHMARK.md](docs/PERFORMANCE_BENCHMARK.md)**。

</details>

<sub>测试口径：Apple M6（12 核）/ 24 GiB RAM / 内置 APFS SSD / macOS 27.2.1 后台离屏受控基准（热 VFS 缓存、每项 3–9 轮中位数，全部 23 项主基准 Mann-Whitney U 检验 p < 0.001）；macOS 原语对照为无 GUI 弹窗的 `FileManager` / `copyfile`（代表理论下界）；真实外接盘、物理 NAS 与系统 `~/.Trash` 表现随介质与网络而异。已通过 17 项核心回归套件、52 项多线程分块边界压测、960,000 次三语对抗等价测试与 387 项无窗 AppKit 检查。</sub>

---

## 核心功能一览

- **高效浏览与 8 种视图**：可拖拽重排或拖出独立窗口的多标签页（各带独立历史与会话恢复）、可调宽目录树、可编辑面包屑路径栏、8 种视图布局、自定义 6 列与列宽拖拽、文件夹优先排序、按类型/日期折叠分组、每文件夹独立记忆（最多 5,000 个位置）、空格 Quick Look 预览、鼠标侧键与触控板手势。
- **严谨的文件操作与批量整理**：真剪切粘贴（`⌘X`/`⌘V`）、新建文档/Office 模板、可视化实时预览的**批量重命名**（前后缀/替换/大小写/去括号/编号/扩展名）、独立属性与权限编辑窗、多卷汇总回收站（带来源追踪与原地还原）、100 步 inode 强绑定撤销/重做。
- **内置流式压缩包引擎**：随应用编译的 `libarchive` C helper——直接点进 ZIP / 7z / RAR / tar 浏览子目录并拖出解压，一键创建 ZIP，自动无乱码解码旧式 GB18030 中文 ZIP，拒绝路径穿越与符号链接越界。
- **本机、云盘与 NAS 一站直达**：此电脑挂载卷容量与安全推出、快速访问固定与一键导入 Finder 收藏夹、iCloud Drive、侧栏内置 AirDrop 附近设备发现、Bonjour SMB 发现与 Windows UNC 路径（`\\server\share`），同服务器跨共享支持 **SMB 服务端直拷**（`libsmb2`）。
- **开发者与极客工具**：Git / SVN 文件状态角标、父目录汇总、分支切换、差异查看、暂存/提交/带备份丢弃（不用时一键关闭零开销）；可指定在 Terminal、Warp、iTerm2、Ghostty 或任意自定义 `.app` 打开当前目录。
- **完全按你的习惯定制**：浅色 / 深色 / 跟随系统、ProMotion 弹簧动效开关、10–24 pt 界面字号、紧凑模式、自定义工具栏、自定义快捷键与冲突校验、简体中文 / 繁体中文 / 英文、可选实验性桌面模式与系统文件查看器接入。

<details>
<summary><b>查看常用快捷键</b></summary>

| 操作 | 快捷键 |
| --- | --- |
| 复制 / 剪切 / 粘贴 | <kbd>⌘C</kbd> / <kbd>⌘X</kbd> / <kbd>⌘V</kbd> |
| 新建标签页 / 切换标签 | <kbd>⌘T</kbd> / <kbd>⌃Tab</kbd> |
| 编辑地址栏 / 前往文件夹 | <kbd>⇧⌘G</kbd> |
| 当前目录搜索 | <kbd>⌘F</kbd> |
| 重命名 | <kbd>Return</kbd> 或 <kbd>F2</kbd> |
| 快速预览（Quick Look） | <kbd>Space</kbd> |
| 移到回收站 | <kbd>⌘⌫</kbd> |
| 打开设置 | <kbd>⌘,</kbd> |

所有快捷键均可在「设置 → 快捷键」中自由修改并自动检测冲突。

</details>

---

## 安装与下载

### 方式一：终端一键安装（推荐）

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

安装器会向你说明未公证状态，输入 `y` 回车后自动校验 SHA-256、仅移除本次安装应用的下载隔离标记并启动。个人文件与偏好设置全程保留。

### 方式二：Homebrew Cask

```sh
brew tap qixiaoyu27/tap
brew install --cask mac-explorer
```

### 方式三：手动下载 DMG 或从本分支源码构建

- **直接下载**：前往 [GitHub Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases/latest) 下载 `Mac-Explorer-Native-*-mac-arm64.dmg`（附 `SHA256SUMS-native.txt`），拖入 `Applications`。
- **抢先体验当前「性能优化」分支（本地源码构建）**：需要 macOS 13+、Apple Silicon、Xcode Command Line Tools 与 Python 3：

```sh
git clone -b 性能优化 https://github.com/qixiaoyu27/Mac-Explorer.git
cd Mac-Explorer
python3 -I native/scripts/build.py
open 'native/output/Mac Explorer.app'
```

> [!IMPORTANT]
> **关于官方渠道与签名透明说明**：Mac Explorer 仅通过本仓库 [GitHub Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases) 与官方 Homebrew Tap（`qixiaoyu27/homebrew-tap`）发布，每次发布均附带 `SHA256SUMS-native.txt`。公开安装包目前采用 **ad-hoc 临时签名、未经 Apple Developer ID 公证**，首次打开若被 macOS 拦截，请核对来源与校验和后在「系统设置 → 隐私与安全性」中允许打开，或直接按上方命令自行从源码编译。

<details>
<summary>从早期 Electron 版升级</summary>

直接运行上方一键安装命令即可迁移至原生 Swift 版本（旧版应用内更新器无法完成跨引擎升级）。个人文件不受影响；外观、快捷键与会话偏好需重新配置，收藏夹可在「设置 → 常规 → 从 Finder 导入收藏夹」一键导入。

</details>

---

## 常见问题（FAQ）

<details>
<summary><b>AGPL-3.0 协议会影响我个人或在公司日常使用吗？</b></summary>

不会。AGPL-3.0 仅在你对外分发修改后的程序（或将其作为网络服务提供给他人）时要求开源修改部分；个人和公司内部日常使用零限制、零付费。

</details>

<details>
<summary><b>会替换或破坏系统 Finder 吗？能随时卸载还原吗？</b></summary>

不会。Mac Explorer 默认不改动任何系统偏好，与 Finder 和平共存；「设为默认文件查看器」与「实验性桌面模式」均默认关闭，开启后也随时可在设置中一键完整恢复。

</details>

<details>
<summary><b>为什么覆盖更新后，从废纸篓拖文件有时提示没有权限？</b></summary>

因为公开包使用 ad-hoc 临时签名，更新覆盖 `.app` 后 macOS 的隐私授权签名哈希会变化。只需在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」中重新勾选当前 `Mac Explorer.app` 即可恢复。

</details>

<details>
<summary><b>会收集遥测数据或偷偷联网吗？</b></summary>

**零遥测、零统计、零账号。** 应用仅在你主动开启检查更新时访问 GitHub Releases，或在你主动打开 SMB 网络共享时连接你指定的服务器。

</details>

## 我们坚持不做的事

- **不打包 Electron / Chromium / WebView**——坚持原生 Swift + AppKit，把内存和电量留给你的主力工作。
- **绝不静默覆盖或绕过确认永久删用户文件**——性能再快也绝不以牺牲数据安全为代价。
- **不劫持系统默认项**——不经你明确同意，绝不篡改 Finder 或系统文件关联。
- **不加遥测、广告、登录墙或付费解锁功能**——全部特性对所有用户免费开放。

---

## 反馈、参与与开源许可

遇到任何不顺手的交互或问题，欢迎提交 [Issue](https://github.com/qixiaoyu27/Mac-Explorer/issues)（请附上应用与 macOS 版本及复现步骤，注意隐去个人路径与隐私信息）。也欢迎代码、测试与文档贡献，详见 [开发文档](native/README.md)、[性能基准实验论文](docs/PERFORMANCE_BENCHMARK.md) 与 [贡献约定](AGENTS.md)。

<details>
<summary>版本策略</summary>

<a id="版本策略"></a>

采用 SemVer：兼容修复更新 PATCH，兼容功能更新 MINOR，不兼容变更更新 MAJOR。版本号仅在正式发布到 GitHub 时更新，日常开发、测试和本地构建不递增；已发布版本、tag 和附件不覆盖。

</details>

### Star History

<a href="https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=qixiaoyu27/Mac-Explorer&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=qixiaoyu27/Mac-Explorer&type=Date" alt="Mac Explorer Star History">
  </picture>
</a>

---

[AGPL-3.0 开源许可](LICENSE) · 界面图标包含 [Lucide artwork（ISC）](native/ICON-LICENSE.txt)
