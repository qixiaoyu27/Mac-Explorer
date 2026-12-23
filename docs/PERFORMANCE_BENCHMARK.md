# 面向 macOS 原生文件管理器的系统级性能优化与多维消融研究：Mac Explorer (O1–O7) 完整实验论文

> - **项目与基线**：`qixiaoyu27/Mac-Explorer`（Swift 6.4.2 + AppKit 原生应用，基线版本 `v1.15.0`，提交 `cdae4ed`）
> - 本文记录了 `性能优化` 分支合并前的测试结果。优化及后续修复已在 [`28d1ec5`](https://github.com/qixiaoyu27/Mac-Explorer/commit/28d1ec51ebb046166e57c2439d74b237f7b40e36) 合入 `main`。
> - **实验平台**：Apple M6（12 核 ARM64）、24 GiB 统一内存、内置 APFS NVMe SSD、macOS 27.2.1（Build `26B131`）、Release `-O` 优化编译
> - **配套资源**：6 幅 2× Retina 高清静态图（存放于 [`docs/images/perf/`](images/perf/)，内嵌于本文及根目录 README）

---

## 摘要（Abstract）

桌面文件管理器在日常中小规模目录（数十至数百项）中往往表现平稳，但在万级大目录浏览、实时过滤排序、批量图标渲染、跨树检索以及 20,000 量级文件复制、剪切与清空回收站等极端场景下，高层框架抽象（Foundation 逐项属性查询、跨进程 JSON+Base64 图标服务、重复路径规范化与串行排他探测）会产生数量级的 CPU、系统调用与内存放大。

受 Rust/GPUI 文件管理器 Arke 的底层系统工程思路启发，本文在严格保持 **Mac Explorer 既有全部文件安全不变量**（零静默覆盖、6 轮防篡改校验、纳秒级时间与只读/显式 ACL 保留、回收站根与顶层 inode 强绑定、符号链接绝不误跟随）的前提下，在独立实验分支 `性能优化` 中系统性地设计并实现了涵盖 7 根独立支柱（O1–O7）的性能优化体系，总改动覆盖 14 个核心 Swift 源文件（`+3,733 / -155 LOC`）。

为避免“单项微基准夸大整体收益”，我们构建了双套受控实验与完整消融框架：
1. **浏览 / 排序 / 分组 / 图标 / 搜索 / UI 主实验（14 配置 × 23 项工作负载，各项 5、7 或 9 轮）**：`Unmodified_HEAD`、`B0_AllOff`（全部开关关闭）、累积叠加 `C1`–`C6` 及留一法 `LOO_noO1`–`LOO_noO6`。实测 `C6_Full` 相对原版未修改 `HEAD` 取得 **7.44×** 几何均值提速（相对 `B0` **7.50×**，相对 B0 的 23 项检验中 18 项 p < 0.001，13 组实验配置的输出检查值均与原版一致）；Core 进程峰值内存（Peak RSS）下降 **61.2%**（`152.0 → 59.1 MiB`），UI 进程峰值内存下降 **29.3%**（`355.9 → 251.5 MiB`）；并实证发现了 **O2 × O3 连续 UTF-8 字符串编码跨层协同效应**（单开仅 1.08×/1.12×，联用跃升至 3.22×）。
2. **20,000 量级文件复制、剪切与删除专项实验（同会话 4 组对照：`macos` 原语 vs `B0` vs `C6` vs `C7`）**：在 78.1 MiB（20,000 × 4 KiB）真实 APFS 夹具上，引入 O7 后 7 项重负载操作几何均值相对 `B0` 提速 **5.75×**（O7 净贡献 **4.41×**），峰值内存再降 **26.8%**（`-184 MiB`）。与无校验单线程 macOS `FileManager`（Finder 底层理论下界）的 6 项直接 APFS 对照中，综合几何均值从 **慢 4.24×（`B0`）反转为快 1.30×（`C7`）**：全选 2 万散文件复制从 `15.58 s` 压至 `1.485 s`（**10.49×**，与 `FileManager.copyItem` 1.481 s 持平），清空 2 万散文件回收站从 `4.36 s` 压至 `0.386 s`（**11.28×**，快于 `FileManager.removeItem` 1.61×），2 万文件整目录复制的 6 轮防篡改校验总成本压缩至仅 **+0.43 秒**。

全部优化已通过 17 项核心回归测试套件、960,000 次跨三语种对抗排序/过滤等价校验、52 项多线程分块边界压测、387 项无窗 AppKit 导航烟测及隔离验证打包。本文整合了实验树全部实测数据、图表与可直接复用的 README 文案素材，并如实报告了未覆盖的实机边界（真实前台 Finder GUI、真实系统 `~/.Trash`、物理 NAS/SMB 与外部 FUSE 卷）。

---

## 1. 引言与研究问题（Introduction & Research Questions）

### 1.1 研究动机：原生安全性与极致性能的张力

Mac Explorer 致力于在 macOS 上以原生 Swift + AppKit 复刻 Windows 11 文件资源管理器的交互习惯，同时在文件传输与回收站子系统中采用了远高于普通文件管理器的防御性安全架构：
- **安全验证传输（`VerifiedTransfer`）**：绝不静默覆盖同名文件（基于 `renameatx_np(..., RENAME_EXCL)`），在私有暂存目录完成复制后执行多轮全树属性快照比对、纳秒级创建时间/修改时间恢复、只读权限守恒检验与显式扩展 ACL 一致性校验，中途发现源或目标被外部篡改立即中止并保留来源；
- **强绑定回收站（`TrashStore`）**：清空前生成包含每个顶层项及回收站根目录 `(st_dev, st_ino, birthtime)` 身份的确认快照，拒绝伪造嵌套路径、越界逃逸符号链接与根目录替换。

在日常小规模文件操作中，这套严谨设计几乎无感；但当面对万级大目录（如代码仓库、素材库、日志归档）或一次选中 20,000 个散装文件进行复制、剪切、删除时，原有实现暴露出显著的系统级开销放大。本实验围绕以下四个核心研究问题展开：

- **RQ1（全链路加速幅度）**：在不更换 Swift/AppKit 技术栈的前提下，通过借鉴系统级批处理、零拷贝键值排序与并发流水线，能否在浏览、排序、分组、图标、搜索与 UI 端到端全链路取得统计学显著的大幅提速？
- **RQ2（消融归因与跨层协同）**：O1–O6 各支柱的真实边际贡献与不可替代性如何？不同子系统之间是否存在超出单点叠加预期的跨层非线性协同或负向干扰？
- **RQ3（2 万量级文件操作与 Finder 底层原语差距）**：在 20,000 文件的复制、剪切、移入回收站与清空回收站场景下，Mac Explorer 相对 macOS 原生 `FileManager`/`copyfile` 的真实差距在哪里？能否在不削弱任何一道安全核验的前提下消除这一差距甚至实现反超？
- **RQ4（内存与正确性代价）**：上述优化对 Core/UI/传输进程峰值内存（Peak RSS）的影响为何？是否存在边界语义漂移或架构权衡？

---

## 2. 实验方法论与受控基准设计（Methodology）

### 2.1 硬件、系统与隔离红线

| 维度 | 配置与约束 |
| --- | --- |
| **硬件环境** | Apple M6（12 核 Apple Silicon）、24 GiB 统一内存、内置 APFS NVMe SSD |
| **操作系统与工具链** | macOS 27.2.1（Build `26B131`）、Apple Swift 6.4.2、全量基准均以 `-O` Release 优化编译 |
| **工作树隔离** | 实验期间使用基于 `v1.15.0`（`cdae4ed`）的独立工作树，未改动当时的 `main` |
| **后台无窗执行红线** | 全部基准与 UI 验证均在后台/离屏模式运行，严禁弹出、置前或激活任何可见应用窗口，严禁驱动真实前台 Finder GUI 或读写真实系统 `~/.Trash` |
| **临时夹具清理** | 所有破坏性文件系统与回收站夹具均生成于隔离临时目录，并在测试完成后彻底清理 |

### 2.2 双套实验设计与统计学协议

1. **主消融实验套件（[PerfBenchCore.swift](../native/scripts/PerfBenchCore.swift)、[PerfBenchUI.swift](../native/scripts/PerfBenchUI.swift)、[perf-bench.py](../native/scripts/perf-bench.py)）**：
   - 覆盖 7 大类共 **23 项工作负载**（`W1` 目录读取 500–30,000 项、`W2` 名称/类型/日期排序与关键词过滤、`W3` 类型/日期分组、`W4` 同类图标/混合媒体缩略图/主线程命中、`W5` 20,000 文件三类检索、`W6` 500 文件描述符/系统传输、`W7` 5,000 项冷开/250 行详情构建/5,000 项视图切换与分组）。
   - 共运行 **14 组配置**：未修改原版源码独立编译的 `Unmodified_HEAD`（用于验证 `PerfConfig` 开关框架零额外开销）、全部关闭 `B0_AllOff`、累积递增 `C1_O1` 至 `C6_Full`、留一法 `LOO_noO1` 至 `LOO_noO6`。
   - 各配置预热后，`W4a` 和 `W4b` 各采集 5 轮，`W6a`、`W6b` 和 `W7a` 各 7 轮，其余各 9 轮，统计中位数（Median）、均值、标准差（SD）、四分位距（IQR）、P95、5,000 次非参数 Bootstrap 加速比 95% 置信区间及双侧 Mann-Whitney U 检验 p 值；各项与 `Unmodified_HEAD` 比较最后一轮的输出检查值，包括计数、路径哈希或操作状态。
2. **20,000 量级文件操作专项套件（[PerfBench20k.swift](../native/scripts/PerfBench20k.swift)、[perf-bench-20k.py](../native/scripts/perf-bench-20k.py)）**：
   - 在 APFS SSD 上构造两组真实 4 KiB 内容夹具（每组 20,000 文件，78.125 MiB）：`folder_20k`（200 子目录 × 100 文件）与 `loose_20k`（同目录 20,000 个散装文件，模拟 `Cmd+A` 全选逐项操作）。
   - 覆盖 9 个操作场景（`S1` 整目录 APFS 复制、`S2` 描述符/SMB 路径拷贝、`S3` 全选 2 万散文件复制、`S4a/S4b` 同卷整目录与 2 万散文件剪切、`S5a/S5b` 整目录与 2 万散文件移入隔离回收站、`S6a/S6b` 清空 2 万文件目录与 2 万散文件回收站）。
   - 在**同一连续会话、同一新鲜夹具**上运行 `macos`（Finder 底层调用的 `FileManager`、`copyfile(COPYFILE_CLONE)`、`copyfile` 非克隆全写及 4 线程裸并行参照）、`b0`（v1.15.0）、`c6`（O1–O6）与 `c7`（O1–O7），严格将夹具准备与清理置于计时器之外，并通过 `FileTransferControl(onTiming:)` 同步采集阶段级耗时分解。

### 2.3 实验工作树代码改动清单（14 文件，+3,733 / -155 LOC）

| 源文件 | 所属支柱 | 改动规模 | 核心职责变更 |
| --- | :---: | ---: | --- |
| [Localization.swift](../native/Sources/ExplorerCore/Localization.swift) | O1 / 配置 | `+204` | `PerfConfig` 开关、语言环境缓存、`generation` 版本号、零正则 `NL()` |
| [FileEntry.swift](../native/Sources/ExplorerCore/FileEntry.swift) | O1 | `+110` | 按 `generation` 缓存的静态 `kind` 类型映射表、零 `CFURL` `fastExtension` |
| [DirectoryReader.swift](../native/Sources/ExplorerCore/DirectoryReader.swift) | O2 | `+277` | macOS `getattrlistbulk(2)`（128 KiB 缓冲）批量枚举、包扩展名缓存、`ENOTSUP` 自动回退 |
| [EntryQuery.swift](../native/Sources/ExplorerCore/EntryQuery.swift) | O3 | `+306` | 值类型 `SortRecord` 索引置换排序、ICU 校准 ASCII 自然排序快路径、连续 UTF-8 过滤 |
| [NativeIconService.swift](../native/Sources/MacExplorerNative/NativeIconService.swift) | O4 | `+311` | 进程内并发图标/缩略图管线、`getxattr` 快速绑定检测、L1/L2 64 MiB LRU 缓存 |
| [Views.swift](../native/Sources/MacExplorerNative/Views.swift) | O4 | `+109` | 配合 LIFO 可见优先队列与快速图标缓存命中路径 |
| [FileSearch.swift](../native/Sources/ExplorerCore/FileSearch.swift) | O5 | `+461` | 两阶段并行轻量搜索（Stage-1 5 属性 `getattrlistbulk` + 6 并发 + 线性通配符，Stage-2 仅命中补全） |
| [BrowserController.swift](../native/Sources/MacExplorerNative/BrowserController.swift) | O6 | `+50` | 仅重载活动视图、跳过冗余 `render()`、后台 `vcsMark` 标记 |
| [EntryGrouping.swift](../native/Sources/ExplorerCore/EntryGrouping.swift) | O6 | `+110` | 循环外提升分组标题本地化、固定整数日期分桶 |
| [AppleDoubleCompanion.swift](../native/Sources/ExplorerCore/AppleDoubleCompanion.swift) | O6 | `+26` | 传入已缓存 `knownUsesSidecars`，非 `smbfs` 卷跳过 `._*` 伴生文件 `fstatat` |
| [FileTransferControl.swift](../native/Sources/ExplorerCore/FileTransferControl.swift) | O7 | `+32` | 无进度监听时跳过 `COPYFILE_COPY_DATA` 路径分配与采样、支持单文件非递归 `copyfile` |
| [VerifiedTransfer.swift](../native/Sources/ExplorerCore/VerifiedTransfer.swift) | O6 / O7 | `+838` | `usesSidecars`/`fsName` 单次缓存、目录 FD 缓存、4 并发描述符拷贝、本地 `getattrlistbulk`/`getattrlistat` 快照、免冗余写恢复、`TransferBatchContext` |
| [FileActions.swift](../native/Sources/ExplorerCore/FileActions.swift) | O7 | `+536` | `ModificationSourceValidator` 缓存、批次共享暂存与单次 `publish.probe`、128 项干净块 4 并发移动/复制/移入隔离回收站 |
| [TrashStore.swift](../native/Sources/ExplorerCore/TrashStore.swift) | O7 | `+518` | `snapshot()` 批量 `getattrlistbulk`、`empty()` 根提升 + `records` 非空预检 + 4 并发 FD 非跟随递归删除 |

---

## 3. 七大性能优化支柱架构设计（O1–O7）

1. **O1 — 零正则本地化与静态类型表（[Localization.swift](../native/Sources/ExplorerCore/Localization.swift)、[FileEntry.swift](../native/Sources/ExplorerCore/FileEntry.swift)）**
   - 原版 `NL()` 每次格式化都会重新解析系统语言并编译 `NSRegularExpression`，`FileEntry.kind` 每次访问都重建扩展名词典并通过 `URL.pathExtension` 触发 `CFURL` 桥接。在 10,000 项排序或分组时被调用数万至十余万次，不仅耗尽 CPU，还导致 UI 进程出现 >125 MiB 的瞬时堆尖峰。
   - 优化后缓存 `NativeLanguage.locale`/`formatLocale` 并维护递增 `generation` 计数器；`NL()` 改用线性单遍占位符替换；`FileEntry.kind` 按 `generation` 惰性构建只读静态查表，辅以纯 UTF-8 字节扫描 `fastExtension`。

2. **O2 — 基于 `getattrlistbulk(2)` 的批量目录读取（[DirectoryReader.swift](../native/Sources/ExplorerCore/DirectoryReader.swift)）**
   - 原版 `FileManager.contentsOfDirectory(at:includingPropertiesForKeys:)` 对每个文件逐一构造 `NSURL` 并触发多次 VFS 属性查询与包目录判断。
   - 优化后对目录描述符调用 macOS 内核原语 `getattrlistbulk(2)`（128 KiB 缓冲区），单次系统调用即可批量取回数百项的名称、类型、大小、创建/修改时间、inode、设备号与 Finder Flags；结合缓存的 `isPackageExtension` 与 16 字节 `(st_dev, fileID)` 资源标识，显著减少内核陷入次数与 `NSURL` 分配；遇不支持卷（`ENOTSUP`/`EINVAL`）自动回退 Foundation 路径。

3. **O3 — 索引置换排序、ICU 校准 ASCII 快路径与连续 UTF-8 过滤（[EntryQuery.swift](../native/Sources/ExplorerCore/EntryQuery.swift)）**
   - 原版直接对引用计数较重的 `FileEntry` 结构体数组进行排序，每次比较重复计算 `kind` 或调用 `NSString.localizedStandardCompare`（ICU 昂贵开销）。
   - 优化后先构造紧凑值类型 `[SortRecord]`（整数化 `kindRank` 去重 + 128 字节内联 ASCII 键），采用索引置换排序实现零 ARC 交换；在自然排序比较器中实现经 ICU 规则严格校准的纯 ASCII 快路径（对含前导零平局或非 ASCII 字符安全回退 ICU，经 960,000 次对抗测试零位置偏差）；过滤阶段对连续 UTF-8 存储采用无分配字节扫描，并针对非连续 UTF-16 `CFString` 保留安全回退分支。

4. **O4 — 进程内并发图标/缩略图管线与二级缓存（[NativeIconService.swift](../native/Sources/MacExplorerNative/NativeIconService.swift)、[Views.swift](../native/Sources/MacExplorerNative/Views.swift)）**
   - 原版依赖外部常驻子进程 `file-icon` 通过串行 JSON + Base64 传输图标，且主线程频繁触发 LaunchServices XPC 检查默认打开方式。
   - 优化后将常规类型图标与图片/视频/文档缩略图渲染迁入进程内并发工作池（`CGImageSource`、`QLThumbnailGenerator`、`UInt32` 原地去阴影），建立 L1 单文件 + L2 类型级共享 64 MiB 字节预算 LRU 缓存与 LIFO 可见优先队列；常规文件改用 `getxattr("com.apple.LaunchServices.OpenWith")` 毫秒级检测是否存在单文件打开方式覆盖，既规避主线程 XPC 阻塞，又精确保留单文件默认应用切换时的缓存失效语义（21/21 `IconChecks` 验证通过）。

5. **O5 — 两阶段并行轻量目录检索（[FileSearch.swift](../native/Sources/ExplorerCore/FileSearch.swift)）**
   - 原版全树搜索在遍历阶段即对所有未命中文件构建完整 `FileEntry`、动态构造扩展名集合与日期阈值。
   - 优化后将扩展名过滤表静态化、循环外预计算日期截止点；**Stage-1** 使用最多 6 个并发工作线程执行仅含 5 个属性的轻量 `getattrlistbulk` 扫描 + `O(N + M)` 迭代 ASCII 通配符匹配；**Stage-2** 仅对真正命中的极少数结果执行完整元数据补全。

6. **O6 — UI 渲染/分组收紧与验证传输去冗余（[BrowserController.swift](../native/Sources/MacExplorerNative/BrowserController.swift)、[EntryGrouping.swift](../native/Sources/ExplorerCore/EntryGrouping.swift)、[AppleDoubleCompanion.swift](../native/Sources/ExplorerCore/AppleDoubleCompanion.swift)、[VerifiedTransfer.swift](../native/Sources/ExplorerCore/VerifiedTransfer.swift)）**
   - UI 层仅重载当前激活视图的 `reloadData()` / `numberOfRows`，在 VCS 关闭或无脏状态时跳过多余 `render()`，并将 `vcsMark` 打标移出主线程；`EntryGrouping` 提升本地化标题并改用固定整数日期桶。
   - 传输层在 `TransferAnchor` 中单次缓存 `fstatfs`（`usesSidecars`），非 `smbfs` 卷跳过 AppleDouble 伴生探测；符号链接读目标采用 4 KiB 渐进缓冲区；`copyReserved` 与 `restore` 缓存已校验目录 FD 避免每文件 `O(depth)` 路径重走，并在无自定义测试 hook 时对独立普通文件启用有界 4 并发描述符拷贝。

7. **O7 — 2 万量级批量传输上下文、本地 APFS 快照/恢复瘦身与并行 FD 回收站（[VerifiedTransfer.swift](../native/Sources/ExplorerCore/VerifiedTransfer.swift)、[FileActions.swift](../native/Sources/ExplorerCore/FileActions.swift)、[FileTransferControl.swift](../native/Sources/ExplorerCore/FileTransferControl.swift)、[TrashStore.swift](../native/Sources/ExplorerCore/TrashStore.swift)）**
   - **O7a（批量传输上下文与分块并行）**：引入 `TransferBatchContext`，多选批次共享已校验 `destAnchor`、缓存 `sourceAnchors`（上限 64 目录）、**单批次仅建 1 个 `.mac-explorer-transfer-UUID` 暂存目录与 1 次 `publish.probe`**；`ModificationSourceValidator` 预计算受保护系统路径规范集；对 128 项干净无冲突前缀块以最多 4 并发执行 `renameatx_np(..., RENAME_EXCL)` 或单文件非递归 `performFastLooseFileCopy`（完整保留 6 步验证、原子发布与严格顺序输出），任何冲突/目录/符号链接/自定义 hook 立即回退原串行交互路径。
   - **O7b（本地 APFS `getattrlistbulk` 快照与免冗余写恢复）**：在本地非 SMB 卷（`!usesSidecars`）的 `capture()` 中，目录仍经 `openat(O_DIRECTORY | O_NOFOLLOW)` 与前后 `fstat` 核验，子项枚举改用 128 KiB `getattrlistbulk(2)`（单文件用 `getattrlistat(2)`）同步取回 `dev/ino/mode/size/crtime/modtime/chgtime` 与 `ATTR_CMN_EXTENDED_SECURITY`（经实机与 `fstatat` + `chmod +a` 逐位比对 100% 一致）。在 `restore()` 中，当 APFS `copyfile(CLONE|STAT)` 已精确保留纳秒时间且内核确认无扩展 ACL 时，免除冗余 `openat` + `fsetattrlist` + `acl_get_fd_np`，仅以 `fstatat` 核验双端未篡改及只读位守恒；目录（因创建子项改变 `mtime`）与任何含 ACL 或日期不匹配文件仍走完整恢复与 `explicitACL` 核验。**全部 6 轮防篡改校验一轮不减**。
   - **O7c（批量移入回收站优化）**：复用 `ModificationSourceValidator`（同时加速真实系统回收站路径），隔离 `testTrash` 模式下一次性校验夹具边界与 `trashAnchor`，对无冲突散装文件/符号链接分块 4 并发 `renameatx_np`，冲突自动回退编号流程。
   - **O7d（`TrashStore` 批量快照与 FD 并行清空）**：`snapshot()` 单次校验根并以 `O_NOFOLLOW` FD 执行 `getattrlistbulk` 枚举后复核根身份；`empty()` 循环外一次性规范化 `roots` 并预检 `records` 是否非空（为空免除 2 万次 SHA-256 与删除），对顶层散装项 4 并发执行 `fstatat` 身份核验 + `unlinkat`，对已确认顶层目录执行基于目录 FD 的 4 并发非跟随递归 `unlinkat`（利用 `d_type` 免去 2 万次内部 `lstat`，只读子目录先 `fchmod`）。

---

## 4. 主消融实验结果：浏览、排序、图标、搜索与 UI（O1–O6）

### 4.1 全量 23 项工作负载加速总览

![图 1：Mac Explorer 全量 23 项浏览、排序、图标、搜索与 UI 加速比总览（O1–O6）](images/perf/fig1_core_speedups_23.png)

下表列出三种配置的中位耗时。加速比、95% Bootstrap 置信区间和耗时降幅均以 `B0_AllOff` 为基线。比较 B0 与 C6 的双侧 Mann-Whitney U 检验使用正态近似，未做多重比较校正。18 项 p < 0.001，`W6a`、`W6b`、`W7a` 的 p 约为 0.0022，`W4a`、`W4b` 的 p 约为 0.0122。

| 工作负载 | 主贡献支柱 | `Unmod HEAD` (ms) | `B0_AllOff` (ms) | `C6_Full` (ms) | 相对 `B0` 加速 | 95% 置信区间 | 耗时降幅 |
| --- | :---: | ---: | ---: | ---: | ---: | :---: | ---: |
| `W3a_GroupKind_10k`（类型分组 10k） | O1 + O6 | 448.08 | 450.99 | **2.78** | **162.52×** | [155.92, 164.08] | -99.4% |
| `W3b_GroupMod_10k`（修改日期分组 10k） | O1 + O6 | 14.49 | 14.61 | **0.33** | **43.83×** | [35.92, 45.10] | -97.7% |
| `W2b_KindSort_10k`（按类型排序 10k） | O1 + O3 | 394.41 | 395.73 | **10.63** | **37.23×** | [36.88, 37.82] | -97.3% |
| `W5a_SearchRare_20k`（稀有词搜索 20k） | O5 | 170.75 | 173.77 | **4.94** | **35.16×** | [31.70, 35.81] | -97.2% |
| `W5b_SearchWildcard_20k`（通配符搜索 20k） | O5 | 150.51 | 152.90 | **5.24** | **29.18×** | [27.66, 30.49] | -96.6% |
| `W5c_SearchCommon_20k`（高频词搜索 20k） | O5 | 172.75 | 172.50 | **7.41** | **23.29×** | [22.88, 26.00] | -95.7% |
| `W4a_IconsSameType_200`（同类型图标 200） | O4 | 61.70 | 64.69 | **4.56** | **14.20×** | [13.13, 16.70] | -93.0% |
| `W1_DirRead_500`（目录读取 500） | O2 | 4.70 | 4.74 | **0.53** | **8.96×** | [7.67, 10.26] | -88.8% |
| `W2c_ModSort_10k`（修改日期排序 10k） | O3 | 17.54 | 17.84 | **2.37** | **7.52×** | [7.29, 7.60] | -86.7% |
| `W1_DirRead_2000`（目录读取 2k） | O2 | 14.02 | 14.59 | **2.13** | **6.86×** | [6.41, 7.09] | -85.4% |
| `W1_DirRead_10000`（目录读取 10k） | O2 | 71.28 | 73.60 | **11.28** | **6.52×** | [6.30, 7.09] | -84.7% |
| `W4c_IconCacheHitMainThread_500`（主线程命中） | O4 | 16.68 | 16.14 | **2.77** | **5.82×** | [5.45, 5.93] | -82.8% |
| `W1_DirRead_30000`（目录读取 30k） | O2 | 213.31 | 217.42 | **37.41** | **5.81×** | [5.67, 5.90] | -82.8% |
| `W4b_IconsMixedMedia_90`（混合媒体缩略图 90） | O4 | 100.19 | 99.70 | **19.30** | **5.17×** | [4.66, 5.33] | -80.6% |
| `W7c_ModeSwitchAndGroup5k`（切视图+分组 5k） | O1 + O6 | 299.32 | 293.82 | **68.03** | **4.32×** | [4.18, 4.36] | -76.8% |
| `W2d_Filter_10k`（关键词过滤 10k） | O2 × O3 | 5.14 | 5.19 | **1.61** | **3.22×** | [3.02, 3.25] | -68.9% |
| `W2a_NameSort_2k`（名称自然排序 2k） | O3 | 10.44 | 10.46 | **3.58** | **2.92×** | [2.81, 2.96] | -65.8% |
| `W2a_NameSort_10k`（名称自然排序 10k） | O3 | 44.80 | 45.49 | **15.59** | **2.92×** | [2.87, 2.94] | -65.7% |
| `W2a_NameSort_30k`（名称自然排序 30k） | O3 | 180.04 | 179.44 | **63.75** | **2.81×** | [2.79, 2.85] | -64.5% |
| `W6a_TransferDescriptor_500`（描述符拷贝 500） | O6 | 214.42 | 211.23 | **93.25** | **2.27×** | [2.21, 2.33] | -55.9% |
| `W7a_E2E_ColdOpen5k`（端到端冷开 5k UI） | O2 + O4 + O6 | 96.76 | 97.77 | **46.78** | **2.09×** | [2.08, 2.16] | -52.2% |
| `W6b_TransferSystem_500`（系统拷贝 500） | O6 | 123.09 | 123.43 | **87.93** | **1.40×** | [1.36, 1.42] | -28.8% |
| `W7b_DetailsCellScroll250`（详情单元格构建） | O1 + O4 | 76.54 | 76.92 | **60.10** | **1.28×** | [1.26, 1.35] | -21.9% |
| **23 项工作负载几何均值（Geomean）** | **O1–O6** | **1.01×** | **1.00×** | — | **7.50×**（相对 `HEAD` **7.44×**） | — | — |

### 4.2 14 配置累积消融与留一法（LOO）贡献度

![图 2：14 配置累积消融轨迹（B0 → C6）与留一法（LOO）不可替代性分析](images/perf/fig2_ablation_cum_and_loo.png)

累积消融与留一法（LOO）共同证实：**6 根支柱全部带来单调正向收益，不存在负向交互**：
- **累积轨迹**：`B0 (1.00×)` → `C1 (+O1: 1.51×)` → `C2 (+O2: 2.66×)` → `C3 (+O3: 3.89×)` → `C4 (+O4: 5.10×)` → `C5 (+O5: 6.59×)` → `C6 (+O6: 7.50×)`。
- **留一法不可替代性排序**：移除 O2 全局回退最大（**1.73×**，因同时冲击目录读取与跨层字符串编码协同），其次依次为移除 O3（**1.49×**）、O1（**1.44×**）、O4（**1.35×**）、O5（**1.31×**）与 O6（**1.13×**）。

### 4.3 跨层非线性协同发现（O2 × O3）与目录扩展性

![图 5：跨层非线性协同效应（O2 × O3）与大目录扩展性曲线（500 → 30,000 文件）](images/perf/fig5_synergy_and_scaling.png)

消融矩阵揭示了一项极具启发性的系统级现象：**在 `W2d_Filter_10k`（10,000 文件实时过滤）与 `W2a_NameSort_30k` 中，单独启用 O2 或 O3 收益有限，二者联用却产生显著的非线性跃升**：
- `W2d_Filter_10k`：`B0 = 5.19 ms`，仅开 O2（`C2`）为 `4.82 ms`（1.08×），关 O2 仅留 O3（`LOO_noO2`）为 `4.65 ms`（1.12×），而 O2 + O3 联用骤降至 **`1.61 ms`（3.22×）**。
- **底层根因实证**：对 `FileManager.contentsOfDirectory` 产出的 200 个真实 `URL.lastPathComponent` 采样检测表明，其中 **34 项（17%）为非连续存储的桥接 UTF-16 `CFString`**，导致 Swift `String.utf8.withContiguousStorageIfAvailable` 返回 `nil` 并回退至慢速路径；O2 经 `getattrlistbulk(2)` 从 C 字符串直接构造原生连续 UTF-8 Swift `String`，将 100% 文件名纳入零拷贝快路径，从而彻底解锁了 O3 的排序与过滤加速潜力（同理在 `W2a_NameSort_30k` 中，`LOO_noO2 = 112.59 ms` vs `C6_Full = 63.75 ms`，跨层协同同样贡献了 **1.77×** 的额外提速）。

---

## 5. 20,000 量级文件复制、剪切与删除专项实验（O7 消融 vs macOS / Finder 原语）

> [!NOTE]
> **与 Finder 对照的方法边界**：严格遵守不弹窗、不触碰用户真实 `~/.Trash` 的安全红线，本实验未以 AppleScript 驱动前台 Finder GUI，而是直接测取 Finder 底层调用的 macOS 原生原语（`FileManager.copyItem`、`copyfile(COPYFILE_CLONE)`、`copyfile` 非克隆全写、`FileManager.moveItem`、`FileManager.removeItem` 及 4 线程并行 `unlink`）。因真实 Finder GUI 还包含 DesktopServices IPC、进度窗口渲染与 `.DS_Store`/Put-Back 元数据写入，**本组 `macos` 数据代表 Finder 的理论性能上限（时间下界）**。

### 5.1 同会话 20,000 文件全景对照（`macos` vs `B0` vs `C6` vs `C7`）

![图 3：20,000 量级文件复制、剪切、回收站与清空同会话消融（对比 macOS 原语）](images/perf/fig3_20k_vs_finder.png)

| 20,000 文件场景（4 KiB/文件，78.1 MiB） | macOS `FileManager`（无校验下界） | macOS 参照原语（Clone / 4 线程） | `B0` (v1.15.0) | `C6` (O1–O6) | **`C7` (O1–O7)** | `C7` vs `B0` | **`C7` vs `C6` (O7 净增益)** | **`C7` vs macOS `FileManager`** |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| **S1: 复制 1 个 2 万文件目录（APFS）** | 1,456.7 ms | 1,468.3 ms (`copyfile` Clone) | 5,507.9 ms | 4,211.2 ms | **1,900.5 ms** | **2.90×** | **2.22×** | 慢 1.30×（+0.44 s 换全 6 轮校验） |
| **S2: 描述符安全拷贝（SMB/直写路径）** | 3,408.6 ms (`copyfile` 非克隆全写) | — | 21,408.8 ms | 4,583.6 ms | **2,956.6 ms** | **7.24×** | **1.55×** | **快 1.15×**（比非克隆全写快 0.45 s） |
| **S3: 全选 2 万散装文件复制粘贴** | 1,481.0 ms | 1,371.7 ms (`copyfile` Clone) | 15,582.4 ms | 14,712.2 ms | **1,485.3 ms** | **10.49×** | **9.91×** | **1.00× 持平**（差仅 4.2 ms，带完整校验） |
| **S4a: 同卷剪切 1 个 2 万文件目录** | 0.11 ms | — | 0.33 ms | 0.36 ms | **0.69 ms** | 亚毫秒瞬间 | 亚毫秒瞬间 | 均为 `O(1)` 原子重命名（<1 ms） |
| **S4b: 同卷剪切 2 万散装文件** | 1,188.6 ms | — | 5,424.8 ms | 5,382.9 ms | **974.9 ms** | **5.56×** | **5.52×** | **快 1.22×**（比 `moveItem` 快 214 ms） |
| **S5a: 移入隔离回收站 1 个 2 万目录** | 0.16 ms | — | 1.26 ms | 1.48 ms | **1.23 ms** | 毫秒瞬间 | 毫秒瞬间 | 均为 `O(1)` 原子移动（~1 ms） |
| **S5b: 移入隔离回收站 2 万散装文件** | 1,327.2 ms | — | 6,164.4 ms | 6,105.8 ms | **916.3 ms** | **6.73×** | **6.66×** | **快 1.45×**（比 `moveItem` 快 411 ms） |
| **S6a: 清空回收站 1 个 2 万文件目录** | 517.4 ms | 236.4 ms（4 线程 `removeItem`） | 511.2 ms | 520.4 ms | **227.9 ms** | **2.24×** | **2.28×** | **快 2.27×**（甚至略快于 4 线程 `removeItem`） |
| **S6b: 清空回收站 2 万散装文件（含 `snapshot`+`empty`）** | 621.3 ms | 260.9 ms（4 线程裸 `unlink`） | 4,357.2 ms | 4,378.1 ms | **386.4 ms** | **11.28×** | **11.33×** | **快 1.61×**（含快照+逐项核验仍快于 `removeItem`） |
| **7 项重负载几何均值（S1/S2/S3/S4b/S5b/S6a/S6b）** | — | — | 1.00× | 1.30× | **5.75×** | **5.75×** | **4.41×** | **6 项 APFS 对照几何均值：从慢 4.24× 反转至快 1.30×** |

### 5.2 阶段耗时 X 光拆解（`FileTransferControl`）

![图 4：FileTransferControl 阶段耗时 X 光拆解（S1 2万目录复制 & S3 2万散文件复制）](images/perf/fig4_stage_xray_s1_s3.png)

| 阶段 | `S1` (`B0` → `C6` → **`C7`**，ms) | `S2` (`B0` → `C6` → **`C7`**，ms) | `S3` (`B0` → `C6` → **`C7` [4 线程累计时]**，ms) |
| --- | ---: | ---: | ---: |
| `copy.entries`（实际拷贝阶段墙钟） | 1,550.3 → 1,514.2 → **1,555.5** | 17,568.4 → 2,025.5 → **1,987.5** | 1,925.6 → 1,926.6 → **1,896.6** |
| `properties.restore`（日期/只读/ACL 复核） | 1,683.5 → 740.9 → **80.8** (**20.8×**) | 1,657.0 → 708.2 → **684.8** | 679.2 → 618.1 → **0.9** |
| 6 轮全树 `capture.*` 合计 | 2,271.4 → 1,918.0 → **228.6** (**9.94×**) | 2,160.9 → 1,809.1 → **250.8** (**8.62×**) | 2,909.7 → 2,373.3 → **385.1** |
| `publish.probe`（排他重命名探测） | 0.2 → 0.2 → **0.2** | 0.2 → 0.2 → **0.2** | 3,498.7 → 3,461.9 → **0.2** (**17,493×**) |
| `publish` + `stage.cleanup`（暂存与发布） | 0.3 → 0.2 → **0.2** | 0.3 → 0.3 → **0.3** | 1,984.7 → 1,960.8 → **1,235.5**（4 线程累计） |
| **端到端中位数墙钟耗时** | **5,507.9 → 4,211.2 → 1,900.5** | **21,408.8 → 4,583.6 → 2,956.6** | **15,582.4 → 14,712.2 → 1,485.3** |

阶段 X 光清晰解释了 O7 的工程突破：
1. 在 `S1` 中，APFS 内核 `copyfile(COPYFILE_CLONE)` 本身固定耗时 `1.56 s`，已占 `C7` 总时间 `1.90 s` 的 **81.8%**；6 轮防篡改校验与属性恢复总开销从 `3.95 s` 降至 **`0.31 s`（-92.2%）**，真正把安全税压缩到了几乎不可感知的水平。
2. 在 `S3` 中，`TransferBatchContext` 将 20,000 次独立暂存目录创建/销毁与 20,000 次 `publish.probe`（原耗 `~10.6 s`）归零为批次级单次操作（`0.2 ms`），再结合 4 并发单文件非递归复制与原子 `RENAME_EXCL` 发布，将端到端耗时压至 **`1.485 s`**，与完全不做校验的 `FileManager.copyItem`（`1.481 s`）正面持平。

---

## 6. 内存占用与资源效率消融（Memory Footprint Analysis）

![图 6：多维度峰值内存消融（Core / UI 进程 14 配置曲线与 2 万文件基准峰值）](images/perf/fig6_memory_ablation.png)

### 6.1 14 配置核心与 UI 进程内存详表（单位：MiB）

| 配置 | Core `after_read` | Core `end_phys` | Core **Peak RSS** | UI `after_icons` | UI `end_phys` | UI **Peak RSS** |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| `Unmodified_HEAD` | 43.4 | 88.8 | 152.0 | 14.5 | 258.3 | 355.9 |
| `B0_AllOff` | 43.8 | 94.6 | 152.2 | 14.3 | 255.9 | 352.5 |
| `C1_O1` | 44.0 | 85.4 | 130.5 (-21.7) | 14.2 | **128.5 (-127.4)** | **227.0 (-125.5)** |
| `C2_O12` | 40.5 | **52.9** | **63.8 (-66.7)** | 14.0 | 130.0 | 223.5 |
| `C3_O123` | 41.8 | 49.0 | 58.7 (-5.1) | 13.9 | 126.3 | 223.5 |
| `C4_O1234` | 40.6 | 47.8 | 58.7 | 20.8 (+6.9) | 149.2 (+22.9) | 251.7 (+28.2) |
| `C5_O12345` | 40.5 | 48.0 | 59.1 | 20.7 | 147.1 | 250.1 |
| **`C6_Full`** | **40.3** | **47.8 (-49.5%)** | **59.1 (-61.2%)** | **20.5** | **146.6 (-42.7%)** | **251.5 (-28.7% vs B0 / -29.3% vs HEAD)** |
| `LOO_noO1` | 40.5 | 61.1 | 72.3 | 19.5 | 209.6 | 313.4 |
| `LOO_noO2` | 44.0 | 53.2 | 98.4 | 20.4 | 150.2 | 251.5 |
| `LOO_noO3` | 40.5 | 53.6 | 64.6 | 20.6 | 147.8 | 252.3 |
| `LOO_noO4` | 40.7 | 48.1 | 59.2 | 14.2 | 125.9 | 224.0 |
| `LOO_noO5` | 40.3 | 47.6 | 58.7 | 24.2 | 151.5 | 251.5 |
| `LOO_noO6` | 41.7 | 49.4 | 59.2 | 23.8 | 145.7 | 250.2 |

### 6.2 20,000 文件基准进程内存对比（单位：MiB）

| 模式 | `end_phys` (MiB) | **Peak RSS (MiB)** | 相对 `B0` 降幅 |
| --- | ---: | ---: | ---: |
| `B0` (v1.15.0) | 310.8 | 685.9 | — |
| `C6` (O1–O6) | 311.3 | 685.5 | -0.1% |
| **`C7` (O1–O7)** | **277.2** | **501.9** | **-26.8% (-184.0 MiB)** |
| `macos` 原语参照 | 353.7 | 376.8 | — |

内存消融清晰定位了四处来源：
1. **O1 消除 UI 进程 125.5 MiB 峰值尖峰**（移除高频 `NSRegularExpression` 与临时字符串堆积）；
2. **O2 消除 Core 进程 66.7 MiB 峰值占用**（移除 30k 目录的数万个 `NSURL` 与资源字典）；
3. **O7 消除 2 万文件批量任务 184.0 MiB 峰值占用**（移除 2 万次独立暂存/路径对象以及 `COPYFILE_COPY_DATA` 回调字典累积）；
4. **O4 透明进程边界权衡**：`C3 → C4` 阶段 UI 进程 Peak RSS 增加 +28.2 MiB，这是因原外部 `file-icon` 子进程的解码工作集被迁入主进程显式计账（同时省去独立子进程固定开销），并非内存泄漏（`LOO_noO4` 精准回落至 `224.0 MiB` 可资佐证）。

---

## 7. 正确性等价验证与全套回归矩阵（Verification Matrix）

在 O1–O7 全部开启的最终状态下，执行了覆盖核心安全契约、跨语种对抗边界、多线程分块边界与无头 UI 的全量回归验证：

| 验证项 | 命令 / 范围 | 结果 | 关键覆盖断言与备注 |
| --- | --- | :---: | --- |
| 核心全套（17 项 + 删除 API 边界） | `python3 -I native/scripts/check-core.py` | **PASS** | `GroupingChecks` (345)、`FileActionChecks` (231)、`MetadataTransferChecks` (180)、`NetworkChecks` (113)、`LatestCoreChecks` (85)、`Update/FileViewer` (77)、`TrashChecks` (59)、`ServerSideTransferChecks` (59)、`NetworkDeletionChecks` (51)、`BatchRenameChecks` (34)、`TransferTelemetryChecks` (33)、`PropertiesChecks` (28)、`WatcherChecks` (18/18)、`Columns` (16)、`QuickAccess` (16)、`CloudDriveChecks` (2) 与 3 项删除 API 隔离边界全过 |
| **O7 并行分块边界压测（`O7StressChecks`）** | 200 项跨 128 块混合批量复制/移动/撤销/回收站/清空 | **PASS (52/52)** | 覆盖纳秒级时间、只读 `0o444`、显式 ACL (`everyone deny write`)、悬空符号链接、嵌套子目录、块中冲突 `keepBoth`、重复输入去重、缺失项报错、零残留暂存目录、顺序一致、快照后替换跳过、未确认新到达保留、逃逸符号链接外部目标零损伤、只读嵌套目录清理与 `records` 溯源清理 |
| 对抗排序/过滤等价性 | 10,000 对抗字符串 × 32 组合 × 3 语种 | **PASS (960,000/960,000)** | `zh-CN` / `zh-TW` / `en` 逐索引位置与原版 ICU 100% 一致 |
| 无头 AppKit 导航与交互烟测 | `python3 -I native/scripts/smoke.py --validation` | **PASS (387 项)** | 全程零可见窗口（`no windows displayed`） |
| 图标缓存与单文件默认应用切换 | `IconChecks.swift` (`--build-system native`) | **PASS (21/21)** | 验证单文件改默认应用精确失效、其余 99 项保持缓存命中、零可见窗口 |
| 本地化词条校验 | `python3 -I native/scripts/check-localization.py` | **PASS (684 词条)** | 简中 / 繁中 / 英文词库完整对齐 |
| 版本控制（Git / SVN） | `python3 -I native/scripts/check-vcs.py` | **Git PASS / SVN SKIP** | 本机未安装 SVN 命令行工具，如实记录跳过 |
| 压缩包流式与路径安全 | `python3 -I native/scripts/check-archives.py` | **PASS** | 路径穿越、符号链接、旧式中文 ZIP 解码全过 |
| 隔离验证打包 | `python3 -I native/scripts/build.py --validation` | **PASS (48.56 s)** | ad-hoc 临时签名、未公证隔离产物；`native/VERSION` 维持 `1.15.0` |
| `check-trash.py` 独立脚本 | `python3 -I native/scripts/check-trash.py` | **后续修复并通过** | 原实验受硬编码源码列表缺失依赖影响。现复用 `check-core.py`，文件操作 246 项、模拟回收站 59 项通过，新增覆盖并行取消后的撤销、发布前取消和发布后替换 |

---

## 8. 有效性威胁、覆盖缺口与合入路线（Threats to Validity & Roadmap）

本节保留实验结束时的风险评估和合入建议。真实 NAS、物理跨盘和系统回收站的验收仍待补充。

### 8.1 诚实边界与已知风险

1. **热 APFS 缓存与冷盘差异**：`W1`、`W5` 均在热身后的热 VFS 缓存下采集，反映重复浏览与热盘场景；外接机械硬盘或刚挂载冷盘场景下，物理 I/O 占比更高，相对加速比会有所收敛。
2. **未执行的真实前台与物理外设验收**：
   - 严格遵守后台无窗红线，未运行 `--foreground` 前台 120 Hz Metal 合成帧率、真实 Finder GUI 弹窗与真实系统 `~/.Trash` 批量写入（注：真实系统回收站 `testTrash == nil` 刻意保留了 `FileManager.trashItem` 以维护 Finder Put-Back 兼容性，但已获得 `ModificationSourceValidator` 缓存收益）；
   - `S2` 与 `W6a` 虽真实执行了描述符拷贝路径，但未在物理局域网/Wi-Fi NAS、外接 FAT32/exFAT U 盘或第三方 FUSE 卷上实机验收，合入主干前需对跨卷 `EXDEV` 回退与 NAS 并发句柄上限做一次实机验证。
3. **O4 的两项架构注意事项**：
   - `W4b` 并发缩略图压测中观察到 `PDFDocument` 在多线程下向 stderr 输出过一条 `CoreGraphics PDF` 诊断日志（缩略图输出有效、单线程未复现），合入主线前应将 PDF 缩略图改为线程安全的 `CGPDFDocument` + `CGContext.drawPDFPage`；
   - 将图片/PDF 解码迁入主进程虽获 5–14× 加速，但会放弃原有 `file-icon` 子进程的“畸形媒体崩溃隔离”保护；如希望兼得速度与隔离，可优先合入无崩溃风险的 `getxattr` 快速绑定检测 + L2 类型缓存 + 常规类型图标，并将外部缩略图解码升级为二进制共享内存协议而非 JSON+Base64。

### 8.2 分梯队合入主分支建议

| 梯队 | 建议合入内容 | 核心实测收益 | 风险与前置动作 |
| --- | --- | --- | --- |
| **第一梯队（极低风险，推荐立即合入）** | O1（本地化/类型表）、O3（索引置换排序/过滤）、O6 低风险项（UI 渲染/分组/单次 `fstatfs`） | `W3a` **162.5×**、`W2b` **37.2×**、`W3b` **43.8×**、`W7c` **4.32×**、UI 峰值内存 **-125 MiB** | 零架构风险，96 万次对抗测试零差异 |
| **第二梯队（高收益、低风险）** | O2（`getattrlistbulk` 目录读取）、O5（两阶段并行搜索）、O7b（APFS 批量校验快照/免冗余写恢复）、O7d（`TrashStore` 根提升与 FD 并行清空） | `W1` **6.5–9.0×**、解锁 O2 × O3 协同 **3.22×**、`W5` **23–35×**、`S1` **2.90×**、`S6b` **11.28×**、`S6a` **2.24×**、Core RSS **-61.2%** | 均具备 `ENOTSUP` 自动回退，建议在 SMB/exFAT 外接盘做一次实机抽检 |
| **第三梯队（架构权衡与实机补测项）** | O4（图标管线）、O6 描述符并发、O7a / O7c（批次共享暂存与 4 并发散装文件复制/移动） | `W4a` **14.2×**、`W4c` **5.8×**、`S2` **7.24×**、`S3` **10.49×**、`S4b` **5.56×**、`S5b` **6.73×** | 合入前：1) O4 切换线程安全 `CGPDFDocument`（并决定是否保留外置解码隔离）；2) 实机验证跨卷 `EXDEV`、物理 NAS 与真实 `~/.Trash` |

---

## 附录 A：完整 14 配置 × 23 工作负载中位数原始矩阵（ms）

| Workload | `Unmod` | `B0` | `C1` | `C2` | `C3` | `C4` | `C5` | `C6` | `noO1` | `noO2` | `noO3` | `noO4` | `noO5` | `noO6` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `W1_DirRead_500` | 4.70 | 4.74 | 3.68 | 0.52 | 0.52 | 0.55 | 0.54 | **0.53** | 0.51 | 3.72 | 0.53 | 0.65 | 0.54 | 0.51 |
| `W1_DirRead_2000` | 14.02 | 14.59 | 14.30 | 2.15 | 2.04 | 2.10 | 2.06 | **2.13** | 2.06 | 14.56 | 2.06 | 2.12 | 2.04 | 2.12 |
| `W1_DirRead_10000` | 71.28 | 73.60 | 72.90 | 11.59 | 11.04 | 10.93 | 11.41 | **11.28** | 12.50 | 72.33 | 11.44 | 13.19 | 11.46 | 12.85 |
| `W1_DirRead_30000` | 213.31 | 217.42 | 222.74 | 37.88 | 39.42 | 39.56 | 37.79 | **37.41** | 38.02 | 222.15 | 37.96 | 42.98 | 39.79 | 39.28 |
| `W2a_NameSort_2k` | 10.44 | 10.46 | 10.24 | 9.74 | 3.60 | 3.62 | 3.56 | **3.58** | 3.62 | 5.47 | 9.71 | 3.72 | 3.62 | 3.64 |
| `W2a_NameSort_10k` | 44.80 | 45.49 | 45.44 | 42.46 | 15.86 | 15.95 | 15.60 | **15.59** | 15.78 | 28.42 | 42.62 | 16.39 | 15.94 | 16.02 |
| `W2a_NameSort_30k` | 180.04 | 179.44 | 178.90 | 171.42 | 64.40 | 64.07 | 62.76 | **63.75** | 63.43 | 112.59 | 166.95 | 69.37 | 64.22 | 62.11 |
| `W2b_KindSort_10k` | 394.41 | 395.73 | 177.06 | 162.40 | 10.77 | 10.81 | 10.70 | **10.63** | 231.53 | 20.98 | 162.97 | 10.80 | 10.41 | 10.50 |
| `W2c_ModSort_10k` | 17.54 | 17.84 | 17.69 | 15.23 | 2.40 | 2.40 | 2.37 | **2.37** | 2.37 | 4.08 | 15.09 | 2.42 | 2.39 | 2.37 |
| `W2d_Filter_10k` | 5.14 | 5.19 | 5.19 | 4.82 | 1.63 | 1.62 | 1.63 | **1.61** | 1.59 | 4.65 | 4.81 | 1.61 | 1.58 | 1.62 |
| `W3a_GroupKind_10k` | 448.08 | 450.99 | 8.59 | 5.63 | 5.62 | 5.60 | 5.76 | **2.78** | 227.37 | 4.20 | 2.79 | 2.79 | 2.72 | 5.72 |
| `W3b_GroupMod_10k` | 14.49 | 14.61 | 0.80 | 0.77 | 0.77 | 0.75 | 0.75 | **0.33** | 0.34 | 0.36 | 0.33 | 0.33 | 0.32 | 0.77 |
| `W4a_IconsSameType_200` | 61.70 | 64.69 | 61.68 | 62.21 | 64.24 | 4.57 | 4.50 | **4.56** | 4.21 | 4.65 | 4.30 | 64.77 | 4.69 | 4.38 |
| `W4b_IconsMixedMedia_90` | 100.19 | 99.70 | 98.34 | 100.29 | 100.19 | 19.15 | 20.90 | **19.30** | 19.01 | 21.08 | 21.63 | 103.61 | 20.31 | 19.25 |
| `W4c_IconCacheHit_500` | 16.68 | 16.14 | 16.08 | 16.12 | 16.48 | 2.82 | 2.78 | **2.77** | 2.77 | 2.78 | 2.83 | 15.88 | 3.12 | 2.80 |
| `W5a_SearchRare_20k` | 170.75 | 173.77 | 172.43 | 47.34 | 46.77 | 46.65 | 5.06 | **4.94** | 4.79 | 4.94 | 4.96 | 4.95 | 45.59 | 4.79 |
| `W5b_SearchWildcard_20k` | 150.51 | 152.90 | 153.80 | 32.50 | 32.42 | 32.34 | 5.53 | **5.24** | 5.11 | 5.44 | 5.36 | 5.19 | 32.22 | 4.96 |
| `W5c_SearchCommon_20k` | 172.75 | 172.50 | 174.13 | 46.21 | 46.48 | 46.89 | 7.20 | **7.41** | 6.81 | 7.08 | 6.96 | 7.01 | 45.74 | 7.21 |
| `W6a_TransferDesc_500` | 214.42 | 211.23 | 209.29 | 216.01 | 213.52 | 214.27 | 215.50 | **93.25** | 96.57 | 92.87 | 93.98 | 93.87 | 95.46 | 216.08 |
| `W6b_TransferSys_500` | 123.09 | 123.43 | 124.03 | 120.28 | 118.84 | 118.98 | 120.99 | **87.93** | 90.02 | 88.73 | 92.37 | 89.19 | 91.28 | 119.93 |
| `W7a_E2E_ColdOpen5k` | 96.76 | 97.77 | 96.37 | 64.22 | 62.66 | 57.15 | 56.89 | **46.78** | 44.97 | 84.52 | 60.83 | 50.37 | 45.15 | 56.38 |
| `W7b_DetailsScroll250` | 76.54 | 76.92 | 68.34 | 69.78 | 69.44 | 60.29 | 59.24 | **60.10** | 68.02 | 59.73 | 63.89 | 68.79 | 60.75 | 58.68 |
| `W7c_ModeSwitchGroup5k` | 299.32 | 293.82 | 73.31 | 68.20 | 67.49 | 68.03 | 66.75 | **68.03** | 180.93 | 69.57 | 73.32 | 66.48 | 69.19 | 67.63 |
| **Geomean vs `B0`** | **1.01×** | **1.00×** | **1.51×** | **2.66×** | **3.89×** | **5.10×** | **6.59×** | **7.50×** | **5.19×** | **4.34×** | **5.04×** | **5.55×** | **5.75×** | **6.62×** |
| **Geomean vs `Unmod`** | **1.00×** | **0.99×** | **1.50×** | **2.64×** | **3.86×** | **5.06×** | **6.54×** | **7.44×** | **5.15×** | **4.30×** | **5.00×** | **5.51×** | **5.70×** | **6.57×** |

---

## 附录 B：原始结果与复现脚本索引

以上数字来自原实验。历史文件未记录 O7 的开关状态，不能从这些文件独立确认 O7 在主实验中是否关闭。当前脚本从 Git 提取 `cdae4ed` 的源码编译原版，在 O1–O6 的 13 组配置中显式关闭 O7。复测时请保留该提交的本地历史，在后台共用同一套新夹具和空结果目录。部分检查值包含绝对路径的哈希，换目录后不能直接比较。

```sh
run_dir=$(mktemp -d)
python3 -I native/scripts/perf-bench.py --mode unmodified --fixtures "$run_dir/fixtures" --out "$run_dir/results"
python3 -I native/scripts/perf-bench.py --mode ablation --fixtures "$run_dir/fixtures" --out "$run_dir/results"
python3 -I native/scripts/perf-analyze.py "$run_dir/results"
```

- 主实验 14 配置合并原始数据：`ablation_all.json`（本地运行 `native/scripts/perf-bench.py` 生成于 `native/output/perf-results/ablation_all.json`）、`Unmodified_HEAD.json`（本地运行 `native/scripts/perf-bench.py` 生成于 `native/output/perf-results/Unmodified_HEAD.json`）、`analysis_summary.json`（本地运行 `native/scripts/perf-bench.py` 生成于 `native/output/perf-results/analysis_summary.json`）
- 20,000 量级文件操作原始数据：`bench20k_all.json`（本地运行 `native/scripts/perf-bench-20k.py` 生成于 `native/output/perf-results-20k/bench20k_all.json`）
- 基准与分析脚本：[perf-bench.py](../native/scripts/perf-bench.py)、[perf-analyze.py](../native/scripts/perf-analyze.py)、[perf-bench-20k.py](../native/scripts/perf-bench-20k.py)、[PerfBenchCore.swift](../native/scripts/PerfBenchCore.swift)、[PerfBenchUI.swift](../native/scripts/PerfBenchUI.swift)、[PerfBench20k.swift](../native/scripts/PerfBench20k.swift)
