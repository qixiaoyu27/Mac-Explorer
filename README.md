<div align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt="Mac Explorer 图标">
  <h1>Mac Explorer</h1>
  <p><strong>简体中文</strong> &nbsp;·&nbsp; <a href="README.zh-TW.md">繁體中文</a> &nbsp;·&nbsp; <a href="README.en.md">English</a></p>
  <h3>熟悉的操作，Mac 的体验。</h3>
  <p>一款原生 macOS 文件管理器，让熟悉的 Windows 文件管理习惯，在 Mac 上继续。<br>从工作文档到生活照片，为每天与文件打交道的你而做。</p>
  <p>
    <a href="#下载与安装"><strong>一键安装</strong></a> &nbsp;·&nbsp;
    <a href="#日常所需触手可及">功能一览</a> &nbsp;·&nbsp;
    <a href="#性能实测">性能实测</a> &nbsp;·&nbsp;
    <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases">更新记录</a>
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

<img src="docs/images/showcase/zh-CN-hero-light.webp" width="100%" alt="Mac Explorer 浅色界面，三个标签页、目录树、旅行照片和详细信息窗格">

换到 Mac，有很多值得喜欢的新体验，也有一些早已顺手的习惯：沿着目录树找文件，复制一段路径直达目的地，在几个文件夹之间剪切、粘贴。Mac Explorer 希望把这些习惯接续下来，让你把注意力留给手头的事情。

无论是整理一周的下载、挑选旅行照片，还是在多个项目之间切换，你都可以用熟悉的方式开始，再慢慢把视图、工具栏和快捷键调整成自己的样子。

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

## 下载与安装

打开「终端」，执行：

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

终端会提示 Mac Explorer 未经 Apple 公证。输入 `y` 并按回车，安装器会校验下载包，只移除本次安装的 Mac Explorer 的下载隔离标记，然后自动打开应用。已装同版本但打不开时，也可以运行这条命令重新安装。更新前请先退出应用，个人文件和偏好设置会保留。

<sub>支持 macOS 13 及以上 · Apple Silicon（M 系列）。</sub>

## 日常所需，触手可及

按 `Ctrl+L` 粘贴路径，按空格预览文件，用 `Ctrl+X` 和 `Ctrl+V` 在标签页之间移动文件。地址栏也认得 Windows 共享路径，收到 `\\server\share` 这样的地址，直接粘贴就能访问。

在文件列表中输入 `D` 可选中第一个以 D 开头的文件或文件夹，继续输入可缩小匹配范围。按 `Tab` 循环选择匹配项，停顿超过 1 秒后重新开始。

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-finder.webp" width="100%" alt="从 Finder 导入收藏夹和服务器">
      <p><strong>从 Finder 导入收藏夹和服务器</strong><br>常用文件夹并入「快速访问」，原有顺序不变。收藏的 SMB 服务器可单独导入「网络」，需要时再连接。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-regex.webp" width="100%" alt="正则表达式搜索示例">
      <p><strong>用正则表达式找文件</strong><br>照片散在不同子文件夹里？从上一级目录搜索 <code>\.(jpg|heic)$</code>，就能找出这两种格式的照片。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-keys.webp" width="100%" alt="录入自定义快捷键">
      <p><strong>自定义快捷键</strong><br>剪切和粘贴既能用 Ctrl，也能用 ⌘。还可以为常用操作录入新的组合键，遇到冲突会有提示。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-motion.webp" width="100%" alt="外观设置中的动画开关">
      <p><strong>原生动画，随时开关</strong><br>切换标签页、展开窗格时，界面平滑过渡。偏爱即时切换，可以在「外观」里单独关闭动画。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-git.webp" width="100%" alt="文件列表中的版本控制状态和操作菜单">
      <p><strong>在文件列表里用 Git 和 SVN</strong><br>沿着状态角标找到改过的文件，右键查看差异或提交更改。需安装对应的命令行工具。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-terminal.webp" width="100%" alt="在设置中选择终端应用">
      <p><strong>在当前目录打开终端</strong><br>从工具栏一键打开系统终端、iTerm2、Warp 或 Ghostty，也可以指定其他支持打开文件夹的终端。</p>
    </td>
  </tr>
</table>

<sub>截图使用示例文件，壁纸和旅行照片由 AI 生成。</sub>

## 性能实测

### 与 Finder 对比 · 复制和同卷移动

复制一个包含 **2 万个文件**的文件夹，Finder 命令在 **4.27 秒**后返回，Mac Explorer 传输核心用时 **1.94 秒**。改为批量复制其中的 200 个子文件夹，两边分别用时 **6.77 秒**和 **1.97 秒**。

我们通过 AppleScript 调用 Finder，直接调用 Mac Explorer 的传输核心。计时包含 Finder 向脚本返回文件列表的时间，批量操作时这部分开销可能很大。**图中数字不能直接换算成手动拖放或粘贴的速度差。**

![Finder (AppleScript) / Mac Explorer (Core) · 复制整个文件夹 4.27 s / 1.94 s · 复制 200 个子文件夹 6.77 s / 1.97 s · 复制 1,000 个文件 5,969.40 ms / 81.37 ms · 移动整个文件夹 61.12 ms / 0.48 ms · 移动 200 个子文件夹 903.30 ms / 70.95 ms · 移动 1,000 个文件 3,812.28 ms / 40.03 ms](docs/images/perf/files-zh-CN.svg)

<sub>Apple M6 · 24 GiB 内存 · 内置 APFS 固态硬盘 · 每个文件 4 KiB。每项交替测试 4 轮，取中位数。每轮都核对文件名、内容和源文件状态。条形长度仅在同一行内比较。</sub>

[测试方法和逐轮数据](docs/FINDER_COMPARISON.md) · [测试源码](native/scripts/FinderComparison.swift)

### Mac Explorer 版本对比 · 浏览与搜索

读取 1 万个目录项，耗时从 **71.28 毫秒降至 11.28 毫秒**。用通配符搜索 2 万个文件，耗时从 **150.51 毫秒降至 5.24 毫秒**。与 v1.15.0 源码相比，23 项测试的加速比几何平均值为 **7.44 倍**。

![与 v1.15.0 相比，目录读取加速 6.32 倍，按类型排序加速 37.10 倍，通配符搜索加速 28.72 倍，缩略图加载加速 5.19 倍，切换视图并分组加速 4.40 倍。](docs/images/perf/browsing-zh-CN.svg)

### 峰值内存占用（与 v1.15.0 对比）

- 核心测试进程从 152.0 MiB 降至 59.1 MiB，**减少约 61%**。
- 界面测试进程从 355.9 MiB 降至 251.5 MiB，**减少约 29%**。

<sub>以上浏览及内存数据来自合并前的版本对比。浏览测试每项 5–9 次，耗时取中位数，目录读取和搜索已预热。</sub>

[完整性能报告](docs/PERFORMANCE_BENCHMARK.md) · [批量操作测试脚本](native/scripts/perf-bench-20k.py) · [浏览与搜索测试脚本](native/scripts/perf-bench.py)

## 熟悉，也尊重你的选择

### 和 Finder 一起，各得其所

你可以继续使用 Finder，也可以在需要目录树、多标签或熟悉的剪切粘贴流程时打开 Mac Explorer。它们可以共存，不必一次改变所有习惯。文件夹访问权限仍由 macOS 管理，系统集成功能由你主动开启。

### 认真对待每一次整理

文件里装着工作成果，也可能是只拍过一次的照片。普通删除会进入系统回收站；复制、移动与解压遇到重名文件时，不会静默覆盖。处理文件时，让结果清楚、让必要的确认被看见，是我们看重的基本体验。

### 免费开源，一起慢慢打磨

你可以自由使用，也可以查看源代码、提出改进或参与开发。一处不顺手的交互、一条不够清楚的提示，都值得被认真讨论。我们希望在这些具体的小事里，让 Mac Explorer 越来越好用。

## 反馈与参与

[报告问题或提出建议](https://github.com/qixiaoyu27/Mac-Explorer/issues/new/choose) · [贡献指南](CONTRIBUTING.md) · [本地构建与测试](native/README.md)

### 版本策略

遵循 SemVer：兼容修复更新 PATCH，兼容功能更新 MINOR，不兼容变更更新 MAJOR。仅在正式发布时递增版本号，不覆盖已发布版本、标签或附件。

---

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide 图标许可（ISC）](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [更新记录](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star 历史](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
