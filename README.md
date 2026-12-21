<div align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt="Mac Explorer 图标">
  <h1>Mac Explorer</h1>
  <p><strong>简体中文</strong> &nbsp;·&nbsp; <a href="README.zh-TW.md">繁體中文</a> &nbsp;·&nbsp; <a href="README.en.md">English</a></p>
  <h3>熟悉的操作，Mac 的体验。</h3>
  <p>一款原生 macOS 文件管理器，让熟悉的 Windows 文件管理习惯，在 Mac 上继续。<br>从工作文档到生活照片，为每天与文件打交道的你而做。</p>
  <p>
    <a href="#下载与安装"><strong>一键安装</strong></a> &nbsp;·&nbsp;
    <a href="#日常所需触手可及">功能一览</a> &nbsp;·&nbsp;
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

![Mac Explorer 界面预览](docs/images/explorer-light-0.1.53.png)

<p align="center"><sub>图示为早期版本，当前版本界面以实际应用为准。</sub></p>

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

**一条命令，安装和更新通用。** [查看安装脚本](native/scripts/install-native.sh) · [查看最新版本](https://github.com/qixiaoyu27/Mac-Explorer/releases/latest)

## 日常所需，触手可及

### 把常用的文件夹带过来

Finder 侧边栏里攒了好几年的收藏夹，可以一次导入「快速访问」。原来固定的文件夹还在，顺序也不变。收藏过的 SMB 服务器可以单独导入「网络」，等你需要时再连接。

同事发来 `\\server\share` 这样的 Windows 共享路径？按 `Ctrl+L`，把路径粘到地址栏，回车就能访问。

### 从几千张照片里，挑出想留下的那几张

把相机里的原片、挑好的照片和准备分享的文件夹各开一个标签页。用大图标挑照片，按空格看大图，再到详细信息窗格核对拍摄日期和文件大小。

![用三个标签页整理旅行照片，右侧显示所选照片的详细信息](docs/images/showcase/zh-CN-hero-light.webp)

照片散在好几个子文件夹里，也可以从上一级目录一起搜。比如只想看 JPG 和 HEIC，切换到正则表达式模式，输入 `\.(jpg|heic)$`。记得大致时间的话，还能按日期缩小范围。

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/showcase/zh-CN-finder.webp" width="100%" alt="从 Finder 导入收藏夹和服务器"><br><strong>快速访问与网络</strong><br>本地文件夹和服务器各有入口。</td>
    <td width="50%" valign="top"><img src="docs/images/showcase/zh-CN-regex.webp" width="100%" alt="正则表达式搜索示例"><br><strong>文件搜索</strong><br>支持普通文本、通配符和正则表达式。</td>
  </tr>
</table>

### 按惯用的键，做熟悉的事

在一个标签页里按 `Ctrl+X`，切到另一个标签页按 `Ctrl+V`，文件就移过去了。习惯用 Mac 键盘时，同样的操作也可以用 `⌘X` 和 `⌘V`。

| 操作 | Windows 习惯 | Mac 习惯 |
| :--- | :--- | :--- |
| 编辑地址栏 | `Alt+D` 或 `Ctrl+L` | `⇧⌘G` |
| 返回上级文件夹 | `Alt+↑` | `⌘↑` |
| 新建标签页 | `Ctrl+T` | `⌘T` |
| 重命名 | `F2` | `Return` |

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/showcase/zh-CN-keys.webp" width="100%" alt="录入自定义快捷键"><br><strong>快捷键可以自己定</strong><br>选中一个操作，按下想用的组合键。遇到冲突会有提示，也可以单独恢复某一项的默认值。</td>
    <td width="50%" valign="top"><img src="docs/images/showcase/zh-CN-motion.webp" width="100%" alt="外观设置中的动画开关"><br><strong>原生动画，随时开关</strong><br>切换标签页、展开窗格时，界面会随动作平滑过渡。喜欢立即切换，可以在「外观」里关掉动画。</td>
  </tr>
</table>

### 在项目目录里，看看这次改了什么

打开 Git 或 SVN 工作目录，沿着文件夹上的状态角标，就能找到改过的文件。右键查看差异，确认改动后直接提交。要跑一遍测试，点工具栏里的终端按钮，就能从当前目录开始。

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/showcase/zh-CN-git.webp" width="100%" alt="文件列表中的版本控制状态和操作菜单"><br><strong>内置 Git 和 SVN 集成</strong><br>使用前请安装对应的命令行工具。平时不处理代码，也可以关闭状态检测。</td>
    <td width="50%" valign="top"><img src="docs/images/showcase/zh-CN-terminal.webp" width="100%" alt="在设置中选择终端应用"><br><strong>用你熟悉的终端</strong><br>可以选系统终端、iTerm2、Warp、Ghostty，也可以指定其他支持打开文件夹的终端应用。</td>
  </tr>
</table>

<sub>以上功能截图使用示例文件，在原生界面离屏截取。壁纸和旅行样片由 AI 生成。</sub>

## 性能实测

在「性能优化」分支上，**全选并复制两万个小文件的耗时从 15.58 秒缩短到 1.49 秒**。如果把这些文件分到 200 个子文件夹里，再复制整个目录，耗时为 1.90 秒。

| 操作 | 关闭优化 | 开启优化 |
| :--- | ---: | ---: |
| 全选并复制 2 万个文件 | 15.58 秒 | **1.49 秒** |
| 复制整个文件夹（200 个子文件夹，共 2 万个文件） | 5.51 秒 | **1.90 秒** |
| 在同一磁盘卷内移动 2 万个文件 | 5.42 秒 | **0.97 秒** |

<sub>实验分支数据，安装命令下载的是正式版。测试使用 Apple M6、24 GiB 内存和内置 APFS 固态硬盘，每个文件 4 KiB。各项取 2 至 3 次测试的中位数，未测试真实 NAS。</sub>

[查看完整测试报告](docs/PERFORMANCE_BENCHMARK.md) · [浏览与搜索测试](native/scripts/perf-bench.py) · [批量文件操作测试](native/scripts/perf-bench-20k.py)

## 熟悉，也尊重你的选择

### 和 Finder 一起，各得其所

你可以继续使用 Finder，也可以在需要目录树、多标签或熟悉的剪切粘贴流程时打开 Mac Explorer。它们可以共存，不必一次改变所有习惯。文件夹访问权限仍由 macOS 管理，系统集成功能由你主动开启。

### 认真对待每一次整理

文件里装着工作成果，也可能是只拍过一次的照片。普通删除会进入系统回收站；复制、移动与解压遇到重名文件时，不会静默覆盖。处理文件时，让结果清楚、让必要的确认被看见，是我们看重的基本体验。

### 免费开源，一起慢慢打磨

你可以自由使用，也可以查看源代码、提出改进或参与开发。一处不顺手的交互、一条不够清楚的提示，都值得被认真讨论。我们希望在这些具体的小事里，让 Mac Explorer 越来越好用。

## 反馈与参与

遇到问题时，最有帮助的是一组能重现它的步骤。请附上 Mac Explorer 和 macOS 版本，并说明文件在本机、外接硬盘还是网络共享上。截图和日志里记得隐去私人路径和服务器地址。

如果你有功能建议，欢迎举个日常使用的例子，告诉我们哪一步最想改。也欢迎一起改进代码、翻译和文档。

[报告问题或提出建议](https://github.com/qixiaoyu27/Mac-Explorer/issues/new/choose) · [贡献指南](CONTRIBUTING.md) · [本地构建与测试](native/README.md)

### 版本策略

遵循 SemVer：兼容修复更新 PATCH，兼容功能更新 MINOR，不兼容变更更新 MAJOR。仅在正式发布时递增版本号，不覆盖已发布版本、标签或附件。

---

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide 图标许可（ISC）](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [更新记录](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star 历史](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
