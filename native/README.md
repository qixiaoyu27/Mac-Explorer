# Mac Explorer

Swift + AppKit 的独立实现，最低 macOS 13，不依赖 Electron、Node.js 或 WebView。原生控件复现 Windows 11 文件资源管理器的工作流，并复用现有 Swift 文件图标服务、文档模板和图标资源。

原生版由 `main` 分支维护，Electron 版保留在 `electron` 分支。原型最初基于 `4473c44`。本轮对齐基线是主工作区 `db820e2` 及其当前 1.1.0 开发改动，不是本工作树内保留的旧 Electron 源码。原生版本号见 `VERSION`；它有独立 Bundle ID 和偏好设置。1.1.0 起提供原生发布包，安装说明见[根目录 README](../README.md#下载与安装)。应用不替换 Finder，也不会自动启用系统默认项。

## 构建和打开

在本工作树根目录执行，需要 macOS、Xcode Command Line Tools 和 Python 3：

```sh
python3 -I native/scripts/build.py
open 'native/output/Mac Explorer.app'
```

指定文件夹：

```sh
open -n 'native/output/Mac Explorer.app' --args --path "$HOME/Documents"
```

已有原型正在运行时使用独立测试构建：

```sh
python3 -I native/scripts/build.py --validation
open 'native/output/validation/Mac Explorer.app'
```

普通构建 Bundle ID 为 `local.macexplorer.native-prototype`；测试构建为 `local.macexplorer.native-validation`。构建只写入忽略提交的 `native/output/` 与 `native/.build/`，不安装应用。产物是本地 ad-hoc 签名，没有 Developer ID 签名或 Apple 公证。

## 功能实现

以下是已接入源码的能力清单。实际检查结果以本轮终端输出及新生成的检查报告为准，不把旧截图或旧报告当作本轮验收。

- Explorer 标签栏、命令栏、面包屑、地址编辑和建议、导航树、排序/查看/更多菜单、状态栏；浅色、深色、跟随系统。
- 八种布局、图标大小、紧凑视图、复选框、扩展名和隐藏项目；详细信息及预览窗格；键盘选择、框选、拖放、长名称展开与 Quick Look。
- 每文件夹分别保存布局和排序覆盖；打开时更新最近使用时间，最多保留 5,000 个位置；全局默认设置和重置；跨窗口设置同步。
- 独立标签导航历史；普通文件夹返回/前进/上一级恢复位置及选中项，包含水平列表；中键关闭、悬停拖动切换标签、拖出独立窗口；当前窗口菜单；窗口与会话保存、Dock 新建窗口/标签、无窗口重新唤起和外部打开。
- 设置 → 常规 → 启动位置支持默认打开“此电脑”或“个人文件夹”，用于普通启动、新窗口、新标签及无窗口唤起；显式路径优先，未设置时沿用个人文件夹。“退出后恢复窗口和标签页”默认关闭，Command+Q 和普通退出后重新启动只打开所选启动页，开启后恢复上次会话；“退出并保留窗口”和更新重启仍保留会话。
- 快速访问固定、取消固定、拖动排序、跨窗口同步；只读导入 Finder 收藏夹，按来源顺序合并且不删除已有固定项；相邻入口导入收藏的 SMB 服务器到网络页，去重并去除 URL 凭据，不自动连接，可右键移除；iCloud Drive 位于此电脑分组。
- 文件夹 vnode 监听、保留选择与滚动、编辑/模态期间延后刷新；递归名称搜索有数量上限且不穿过符号链接或应用包。
- 新建文件夹、文本和 Office 模板；复制、剪切、粘贴、副本、拖入拖出、重命名、本地系统回收站及撤销/重做；打开方式提供默认应用、共同可用应用、其他应用和纯文本编辑。
- 独立可拖动属性窗口：常规、详细信息和权限页；常规支持单项名称编辑及撤销/重做，查看大小、实际占用、数量、日期、路径、链接目标及 POSIX 所有者/权限；只读、隐藏、权限和扩展属性暂为只读；后台统计可取消；帮助仅在问号悬停或焦点时显示。
- 多卷回收站汇总、来源记录、原地还原/选择还原目录、清空前确认；iCloud 权限失败时选择授权目录、取消和错误显示。
- 压缩包内部浏览、子目录导航、选择、临时打开、安全解压到指定位置和 ZIP 压缩；使用随应用构建的 libarchive C helper。
- 在「设置 → 常规 → 压缩文件」中可以将 Mac Explorer 设为默认 ZIP 解压工具，也可以改用系统归档实用工具。系统交给 Mac Explorer 打开的受支持压缩包会解压到同目录下的同名文件夹，并选中解压结果。同名文件夹已存在时保留原内容和压缩包。
- Git/SVN 状态角标和父目录汇总、分支、差异、暂存/添加、提交、更新、丢弃；执行前预览、陈旧计划拒绝及丢弃备份；关闭集成会停止检测进程。
- 简中、繁中、英文和跟随系统；设置 → 常规 → 终端可自动选择、使用已安装的预设应用（Terminal、Warp、iTerm2、Ghostty），或选择其他支持打开文件夹的 `.app`；工具栏定制、操作快捷键录入/冲突校验及恢复默认；操作快捷键允许规定的裸按键，系统全局唤醒键仍要求修饰键或功能键。
- 此电脑实际挂载卷和容量、卷推出；区分本地/网络/未知类型，容量未知或不可用时明确显示并隐藏不可信的占用条；AirDrop 页面内附近设备发现、文件选择/拖入；SMB 地址连接和 Bonjour 发现；鼠标侧键及触控板导航。设备发现使用系统私有接口，不可用时保留系统发送入口。
- 可选系统文件查看器接入及恢复、全局唤醒、原生专用自动更新与安装入口。启动时询问是否接入，可选择不再询问；系统默认项仅在用户确认或明确启用后修改，原生更新拒绝 Electron 产物。

详细信息视图增加创建日期列，支持表头、排序菜单及默认设置中的升降序排序，按文件夹保存并支持重启恢复。右键表头或“查看 → 列”可选择六个现有列，名称始终保留；拖动表头调整顺序或宽度，按文件夹保存并同步到其他窗口、重启后恢复。窄窗口保留所选列，宽度不足时可横向滚动；“恢复默认列”回到自动布局，“应用到所有文件夹”可设置全局默认。

“排序 → 文件夹优先”默认开启，关闭后文件夹和文件按同一条件混排。“添加日期”使用系统的加入目录时间，可从列菜单开启并用于排序；系统未提供该信息时显示“—”，不以创建或修改日期代替。设置按文件夹保存，可应用到所有文件夹。

“查看 → 分组依据”可选修改日期、创建日期或类型，默认不分组；支持折叠，按文件夹记忆。多选后右键“批量重命名”可预览每个项目的新名称，应用前后缀、文字替换、大小写、括号删除、编号和文件扩展名规则；同名时可保留两者，整批支持撤销和重做，不覆盖现有文件。

设置可选择 10–24 pt 界面字号、紧凑间距、自选启动文件夹，以及默认关闭的启动重连 SMB。自选目录用于新窗口和标签页，显式打开路径及窗口恢复仍优先；服务器记录仅保存成功连接的无凭据 SMB 地址。

## 文件安全边界

实际文件操作会执行；本地删除进入系统回收站。网络项目和包含网络项目的混合选择暂停删除，不显示永久删除确认，也不退回系统回收接口。实际父目录的文件系统分类用于执行判断，未知分类拒绝操作。清空回收站仍是单独确认的永久操作。

- 新建、复制和移动使用排他写入，同目录复制编号，同目录移动为空操作，目录不能转入自己或后代。复制普通文件遇到本地同名普通文件时，可选择“替换”，原目标先移入回收站；成功的替换可撤销。
- 系统根、系统目录和当前用户主目录作为修改源时拒绝重命名、移动或删除；普通复制保留。用户创建的符号链接只操作链接本身。
- 撤销和重做记录保存操作完成后目标的设备、inode 和出生时间；路径被外部替换后拒绝操作。撤销新建/复制仍进入回收站，恢复原位置拒绝碰撞；部分失败保留未完成记录供重试。重做恢复撤销后保留的实际对象，不从可能变化的原始来源重新复制；成功的新操作清空重做分支，历史仅在当前窗口会话保存，最多 100 组新操作。拒绝的网络删除不改变文件历史和剪贴板。
- 回收站来源记录同时绑定条目、回收站根和原父目录身份；父目录被链接替换时拒绝自动还原，可另选目录。清空只操作确认时顶层条目及根身份仍匹配的项目，不清理随后新增的顶层项目；链接只删除自身。
- 解压拒绝路径穿越、链接越界、覆盖和源归档覆盖；Git/SVN 操作限制在所选仓库并拒绝陈旧预览，丢弃前创建备份。
- 复制和跨卷移动使用系统复制，恢复并读回创建/修改日期；属性无法保留时提供重试、继续、跳过和取消。SMB 目标及不支持排他提交的卷均排他创建最终名称并经描述符复制；SMB 先刷入数据再写属性，避免暂存改名导致文件标识变化。传输中的目标副本可见；只有目标及来源复核通过后才清理来源，不覆盖已有目标，不增加应用层全文件哈希。取消或失败无法清理的本次副本会报告实际路径。
- 跨卷复制/移动不是原子事务；网络断线、外部并发改写和操作间竞争无法只靠临时目录检查完成全部实机验收。

复制/跨共享移动的窗口显示当前文件字节数和已确认字节速率，并单独显示属性处理、验证和提交阶段。同服务器跨共享主数据可使用独立 SMB 客户端的服务端复制；详见[实现与验收记录](../docs/SERVER_SIDE_TRANSFER.md)。每次操作完成时后台写入不含路径或凭据的阶段耗时报告，最多保留 20 份；验证版位于 `native/output/validation/transfer-logs/`，日常版位于 `~/Library/Caches/<Bundle ID>/transfer-logs/`。

## 检查入口

无需 XCTest 的核心检查，所有破坏性夹具限定在新建临时目录：

```sh
python3 -I native/scripts/check-core.py
python3 -I native/scripts/check-deletion-ui.py
python3 -I native/scripts/check-transfer-ui.py
python3 -I native/scripts/check-navigation-ui.py
python3 -I native/scripts/check-icons.py
python3 -I native/scripts/check-trash.py
python3 -I native/scripts/check-vcs.py
python3 -I native/scripts/check-archives.py
python3 -I native/scripts/check-localization.py
python3 -I native/scripts/check-native-install.py
python3 -I scripts/check-homebrew-install.py
```

`check-core.py` 覆盖分组、批量重命名及撤销、列设置容错、网络删除身份保护、目录、过滤/排序、文件操作、属性、监听、快速访问、最新核心能力、网络解析、回收站、更新与系统文件查看器，也可传入检查名运行单项。`check-trash.py` 专测撤销身份和模拟多卷回收站，不调用用户真实 Trash。Git/SVN 检查创建本地临时仓库和仓库服务端；原生安装检查用签名夹具和临时安装目录。`check-homebrew-install.py` 使用隔离命令夹具检查 Homebrew 安装、接管、更新、语言和失败处理；这些检查均不覆盖日常应用。

`check-navigation-ui.py` 在不显示窗口的情况下检查导航、分组选择和拖放、批量重命名撤销/重做、字号与启动设置、SMB 重连开关和取消；截图为隔离夹具。

隔离 AppKit 检查：

```sh
python3 -I native/scripts/smoke.py --validation
```

默认在后台运行独立 AppKit 测试入口，覆盖导航、分组、批量重命名、偏好设置等用例，并检查没有可见窗口。报告位于 `native/output/navigation-ui-checks/report.json`。核心检查和构建命令也在后台运行。

需要验证 LaunchServices 启动、活动窗口、拖放或窗口生命周期时，显式运行：

```sh
python3 -I native/scripts/smoke.py --validation --foreground
```

前台验证版使用独立 Bundle ID，文件操作使用临时目录、模拟回收站和命名剪贴板，报告位于 `native/output/validation/smoke/`。`--direct-launch` 直接运行应用可执行文件作诊断，也会显示窗口。对普通构建运行前台检查前，先关闭对应的原型实例。

标准 XCTest 用例位于 `Tests/ExplorerCoreTests/`，需要包含 XCTest 的完整工具链；只有实际执行 `swift test --package-path native` 成功后才能报告通过。

## 原生产物

正常构建后可生成独立原生 DMG/ZIP：

```sh
python3 -I native/scripts/package-release.py
```

产物使用 `Mac-Explorer-Native-{version}-mac-arm64` 名称和 `SHA256SUMS-native.txt`，不会冒充或覆盖 Electron 发布附件。`scripts/install-native.sh` 与 `update-native.sh` 是原生安装/更新入口，校验版本、校验和、Bundle ID、可执行文件和签名。本机安装与应用内更新使用同一原生安装入口。

## 视觉对照

```sh
node native/scripts/reference.mjs
python3 -I native/scripts/compare.py --validation
```

Electron 对照入口需要已安装依赖并构建；`EXPLORER_REFERENCE_ROOT` 可指向实际主工作区，避免把本工作树的旧 Electron 当作新功能基线。对照输出位于 `native/output/reference/`，文件与截图均为夹具。AppKit 与 Chromium 的文字、菜单、阴影、滚动条和焦点绘制不同；功能对齐不表示逐像素一致。

## 尚需真实环境验收

当前不再把压缩包、Git/SVN、多语言、选择框选、回收站或系统集成列为“未实现”。源码接入与全部使用环境验收仍须分开：

- 真实 iCloud 授权弹窗、取消、账号/同步状态及权限恢复；真实 Finder 收藏夹变化和跨应用剪切板操作。
- AirDrop 实际接收方、SMB 登录/断线、Bonjour 的真实局域网发现；外接卷推出及物理跨卷失败恢复。
- macOS 13 最低版本与不同硬件、系统隐私授权和默认处理器的完整实机路径。
- 公开原生更新服务、真实下载后退出安装和回滚，以及 Developer ID/公证分发；临时签名夹具不能代替公开更新验收。
- 当前目录监听不是递归内容同步；应用外原地改写和特殊网络卷事件仍可能需要刷新。

## 源码位置

`Sources/ExplorerCore/` 管理目录、搜索、文件操作、回收站、属性、监听、归档、Git/SVN、更新验证和本地化。`Sources/MacExplorerNative/` 管理 AppKit 主界面、窗口、设置、对话框、系统集成和界面检查。`Helpers/ArchiveReader.c` 为归档 helper；`scripts/` 提供构建、隔离检查、对照和原生打包工具。SVG 图标许可见 `ICON-LICENSE.txt`。

## 同服务器跨共享传输

设置中的“网络传输”可启用服务端复制。适用的 SMB 跨共享操作使用独立登录，支持可选钥匙串保存、分块进度、取消及安全回退；主数据复制完成后继续原有日期和权限验证，再处理移动的来源。不同端点、账号、别名、子目录挂载或无法绑定文件身份时使用普通传输。默认要求签名和 SMB3 加密，可在登录框调整加密要求。

依赖从 `Vendor/libsmb2/` 固定源码构建，许可及来源随应用提供。独立回环协议检查为 `scripts/check-smb-server-copy.py`，测试依赖见 `scripts/smb-test-requirements.txt`。已完成的隔离检查及真实 NAS 验收边界见 [服务端传输记录](../docs/SERVER_SIDE_TRANSFER.md)。

网络删除暂停策略、核心夹具的资源限制和剩余竞态见 [安全边界](../docs/NETWORK_DELETION_SAFETY.md)。

本轮 Windows 工作流补齐范围及属性写入后续计划见 [文件工作流整理](../docs/FILE_WORKFLOW_PARITY.md)。

## 桌面模式（实验）

“设置 → 常规 → 桌面（实验）”可显式启用 Mac Explorer 桌面，默认关闭。桌面文件夹在普通 Mac Explorer 窗口打开；设置、桌面右键和 Dock 菜单提供“恢复 Finder 桌面”。关闭或退出后移除覆盖窗口，不修改 Finder 偏好或图标位置；正常退出保留用户的启用选择，手动恢复则清除它。文件操作期间禁止关闭桌面。

当前图标自动排列在主显示器，其他显示器只显示壁纸；动态壁纸使用静态图像。尚不包含自由拖动摆放、小组件和挂载卷图标。物理多显示器、Spaces、桌面权限弹窗仍需真实环境验收。

`python3 -I native/scripts/check-desktop.py` 使用临时文件、独立偏好和不显示的桌面窗口检查启停、打开、恢复与显示器布局；输出截图仅为隔离夹具。
