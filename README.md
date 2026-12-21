<h1 align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt=""><br>
  Mac Explorer
</h1>

<p align="center">
  <strong>Windows 资源管理器的操作习惯，Mac 原生体验。</strong><br>
  沿用熟悉的目录树和快捷键，带上 Finder 收藏夹和服务器。
</p>

<p align="center">
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/github/v/release/qixiaoyu27/Mac-Explorer?style=flat&amp;label=release&amp;labelColor=484848&amp;color=328263" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-4a6fae?style=flat&amp;labelColor=484848&amp;logo=apple&amp;logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/chip-Apple%20Silicon-557947?style=flat&amp;labelColor=484848" alt="Apple Silicon">
  <a href="native/README.md"><img src="https://img.shields.io/badge/code-Swift-b96340?style=flat&amp;labelColor=484848&amp;logo=swift&amp;logoColor=white" alt="Swift"></a>
  <a href="native/README.md"><img src="https://img.shields.io/badge/UI-AppKit-80609b?style=flat&amp;labelColor=484848" alt="AppKit"></a>
</p>

<p align="center">
  <strong>简体中文</strong> &nbsp; / &nbsp; <a href="README.zh-TW.md">繁體中文</a> &nbsp; / &nbsp; <a href="README.en.md">English</a>
</p>

<img src="docs/images/showcase/zh-CN-hero-light.webp" width="100%" alt="旅行照片文件夹：三个标签页、目录树、照片缩略图和详细信息窗格">

<p align="center">
  <a href="#下载与安装"><strong>一键安装与更新</strong></a> &nbsp; · &nbsp;
  <a href="#功能亮点">功能亮点</a> &nbsp; · &nbsp;
  <a href="#性能实测">性能实测</a>
</p>

## 下载与安装

**安装和更新用同一条命令。** 在「终端」中运行即可安装最新正式版。更新前请先退出 Mac Explorer。

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

Mac Explorer 未经 Apple 公证。输入 `y` 确认后，[安装脚本](https://github.com/qixiaoyu27/Mac-Explorer/blob/main/native/scripts/install-native.sh)会校验 SHA-256，仅移除本次安装副本的下载隔离标记，然后打开应用。

## 功能亮点

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-finder.webp" width="100%" alt="从 Finder 导入收藏夹和服务器">
      <p><strong>从 Finder 导入收藏夹和服务器</strong><br>常用文件夹直接加入「快速访问」，收藏的 SMB 服务器出现在「网络」页。保留已有固定项，不会自动连接服务器。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-regex.webp" width="100%" alt="用正则表达式找文件">
      <p><strong>用正则表达式找文件</strong><br>切换到正则模式，输入 <code>\.(jpg|heic)$</code> 就能在子目录里找出这两种照片。也支持普通文本、通配符和日期、大小筛选。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-keys.webp" width="100%" alt="自定义快捷键">
      <p><strong>自定义快捷键</strong><br>剪切粘贴既能用 Ctrl，也能用 ⌘。想换一种按法？直接录入组合键，遇到冲突会提示，还能逐项恢复默认值。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-motion.webp" width="100%" alt="可独立开关的原生动画">
      <p><strong>可独立开关的原生动画</strong><br>切换标签页、打开窗格时，原生弹簧动画让界面平滑过渡。喜欢即时切换？在「外观」里关闭动画，不影响其他应用。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-terminal.webp" width="100%" alt="用自己的终端打开当前目录">
      <p><strong>用自己的终端打开当前目录</strong><br>选好 Terminal、Warp、iTerm2 或 Ghostty，把终端按钮放到工具栏。也可以指定其他支持打开文件夹的终端应用。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-CN-git.webp" width="100%" alt="Git 和 SVN 集成">
      <p><strong>Git 和 SVN 集成</strong><br>文件和父文件夹都有状态角标。右键就能查看差异、暂存或提交更改。使用时需要安装对应的 Git 或 SVN 命令行工具。</p>
    </td>
  </tr>
</table>

<sub>原生界面离屏截图，使用示例文件。壁纸与旅行样片由 AI 生成。</sub>

### 两套快捷键，不用切换

按 `Ctrl+L` 直接粘贴 Windows 共享路径 `\\server\share`。在不同标签页之间剪切粘贴文件，按空格快速查看。每个文件夹都能记住自己的视图、排序和列宽。

| 操作 | Windows 习惯 | Mac 习惯 |
| :--- | :--- | :--- |
| 剪切、粘贴 | `Ctrl+X`、`Ctrl+V` | `⌘X`、`⌘V` |
| 编辑地址栏 | `Alt+D` 或 `Ctrl+L` | `⇧⌘G` |
| 返回上级 | `Alt+↑` | `⌘↑` |
| 新建标签页 | `Ctrl+T` | `⌘T` |
| 重命名 | `F2` | `Return` |

## 性能实测

<p align="center"><sub>性能优化分支实测 · 非正式版</sub></p>

<table align="center">
  <tr>
    <td align="center" valign="top" width="25%"><strong>11.3&#8239;ms</strong><br><sub>读取一万项</sub></td>
    <td align="center" valign="top" width="25%"><strong>1.49&#8239;s</strong><br><sub>复制 2 万个文件</sub></td>
    <td align="center" valign="top" width="25%"><strong>0.97&#8239;s</strong><br><sub>同卷移动 2 万个文件</sub></td>
    <td align="center" valign="top" width="25%"><strong>7.44×</strong><br><sub>23 项测试综合加速</sub></td>
  </tr>
</table>

在「性能优化」分支上，**全选并复制 20,000 个文件，从 15.58 秒缩短到 1.49 秒**。复制整个文件夹是另一项测试：同样是 20,000 个文件，分布在 200 个子文件夹中，耗时从 5.51 秒降至 1.90 秒。

![两万个文件的操作耗时中位数：复制从 15.58 秒降至 1.49 秒，同卷移动从 5.42 秒降至 0.97 秒，移入隔离回收站从 6.16 秒降至 0.92 秒，清空从 4.36 秒降至 0.39 秒。](docs/images/perf/file-operations.svg)

<sub>Apple M6 · 24 GiB · 内置 APFS SSD · 每个文件 4 KiB · 每项 2–3 次取中位数。对比本分支关闭优化（B0）与开启全部优化（C7）的结果，使用隔离回收站，未测 Finder 窗口或真实 NAS。</sub>

日常浏览也做了单独测试。读取一个含 10,000 项的目录，耗时从 **71.3 ms 降至 11.3 ms**。相比未修改的 v1.15.0，23 项测试的加速比几何平均值为 **7.44 倍**。

[完整实验报告与图表](docs/PERFORMANCE_BENCHMARK.md) &nbsp; · &nbsp; [浏览与搜索基准](native/scripts/perf-bench.py) &nbsp; · &nbsp; [批量文件操作基准](native/scripts/perf-bench-20k.py)

## 常见问题

**会替换 Finder 吗？** 不会。两者可以同时使用，只有你确认后才会更改默认文件查看器。你也可以在设置中恢复 Finder。

**遇到同名文件怎么办？** 复制、移动和解压时不会静默覆盖已有文件。普通本地删除会把文件移到回收站，可从那里还原。

## 参与项目

[提交问题](https://github.com/qixiaoyu27/Mac-Explorer/issues)时，请附上应用版本、macOS 版本和复现步骤，并隐去私人路径。欢迎参与[开发与测试](native/README.md)，提交前请阅读[贡献约定](AGENTS.md)。

### 版本策略

遵循 SemVer：兼容修复更新 PATCH，兼容功能更新 MINOR，不兼容变更更新 MAJOR。仅在正式发布时递增版本号，不覆盖已发布版本、标签或附件。

---

<a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="44" align="left" alt=""></a>
**[青玉 API](https://llm.ching-jade.com/home)** · 作者自己的 AI API 中转站，非赞助。<br>
提供多种模型和线路，[查看价格](https://llm.ching-jade.com/home)。

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide 图标许可（ISC）](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [更新记录](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star 历史](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
