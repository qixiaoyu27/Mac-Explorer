# 参与 Mac Explorer

[English](#english) · [已有 Issue](https://github.com/qixiaoyu27/Mac-Explorer/issues) · [提交问题或建议](https://github.com/qixiaoyu27/Mac-Explorer/issues/new/choose)

欢迎用中文或英文反馈问题、改进翻译、补充测试或提交代码。

## 反馈问题与建议

先搜索已有 Issue。同一问题请在原帖补充环境和复现信息。

- **错误报告**请提供应用版本、macOS 版本、芯片、复现步骤、预期和实际结果。涉及文件操作时注明磁盘类型或网络共享协议。怀疑数据丢失时，请停止在原文件上复现。
- **功能建议**请举例说明要完成什么、卡在哪一步，以及希望怎样操作。涉及大范围交互调整或默认行为变化时，建议先开 Issue 讨论。
- **隐私**请隐去截图、日志和示例中的用户名、私人路径、服务器地址和凭据。

## 准备改动

1. 从最新的 `main` 创建分支。没有写入权限时先 Fork。建议用 `fix/rename-conflict`、`feat/search-history` 这样的分支名。
2. 一个 PR 聚焦一件事。沿用附近代码的风格，保留原生构建依赖的共享资源。普通贡献无需修改版本号。
3. 新增界面文案时，使用 `NL(...)` 并同步 [英文](native/Resources/locales/en.json) 和 [繁体中文](native/Resources/locales/zh-TW.json)。修改 README 时同步三个语言版本。
4. 提交前检查 `git diff --cached`。请勿提交凭据、个人配置、`native/output/`、`native/.build/` 或发布产物。

## 构建与验证

原生应用使用 Swift 和 AppKit。在安装了 Xcode Command Line Tools 和 Python 3 的 Mac 上，从仓库根目录执行相关检查。详见[原生开发说明](native/README.md)。

```sh
python3 -I native/scripts/check-localization.py
python3 -I native/scripts/build.py
python3 -I native/scripts/smoke.py --validation
python3 -I native/scripts/check-core.py
```

[Native CI](.github/workflows/ci.yml) 在推送到 `main`、`性能优化` 或向这两个分支提交 PR 时执行上述检查。无窗口导航检查无法覆盖所有视觉交互。仅修改文档时，本地可只检查链接、渲染和 `git diff --check`。

文件操作测试只使用临时目录和样例数据。按改动覆盖重名、符号链接、取消、部分失败与撤销，验证原文件内容得到保留。不得静默覆盖文件、永久删除用户数据或擅自更改 Finder 和系统默认设置。

## 提交 Pull Request

- 提交信息和 PR 标题建议使用 `类型(范围): 简短说明`，范围可省略。例如 `fix(rename): 修复重名时覆盖目标文件的问题`。常用类型有 `feat`、`fix`、`perf`、`refactor`、`docs`、`test`、`ci`、`chore`。
- 默认向 `main` 提交。尚在开发时可先开 Draft。按 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md) 写明动机、行为变化、风险、实际验证结果和未覆盖的场景。有相关 Issue 时附上链接。
- 界面改动请附脱敏的前后对比图。性能优化请注明基线提交、设备、数据规模与相同条件下的前后耗时。
- 准备好后请求维护者评审，处理 CI 失败和反馈。建议使用 Squash and merge，合并前确认 PR 标题能概括最终改动。

## English

[Search existing issues](https://github.com/qixiaoyu27/Mac-Explorer/issues) or [report a bug or request a feature](https://github.com/qixiaoyu27/Mac-Explorer/issues/new/choose). Chinese and English are welcome.

For bugs, include the app version, macOS version, chip, storage type, reproduction steps, and expected and actual behavior. Redact private paths, server addresses and credentials. If data loss is possible, stop testing on the originals. For features, describe the workflow and the desired outcome. Discuss major changes to defaults or interactions before implementation.

1. Fork if needed and branch from the latest `main`. Keep one change per PR. Use a short branch name such as `fix/rename-conflict`. Leave version bumps to maintainers and exclude generated files.
2. Follow nearby Swift and AppKit conventions. Keep shared build resources intact. Use `NL(...)` for UI strings and update English and Traditional Chinese translations. Keep all three READMEs in sync.
3. On macOS with Xcode Command Line Tools and Python 3, run the relevant commands in [the build section](#构建与验证) from the repository root. [Native CI](.github/workflows/ci.yml) runs translation, build, headless navigation and core checks on pushes and PRs targeting `main` or `性能优化`. For docs, check links, rendering and `git diff --check`.
4. Test file operations only with temporary fixtures. Cover conflicts, symlinks, cancellation, partial failure, undo and preservation of original contents as applicable. Never silently overwrite files, permanently delete user data or change Finder or system defaults without consent.
5. Use descriptive commit and PR titles such as `fix(rename): preserve files on name conflicts`. Target `main` by default. Open a draft for early feedback. Follow the [PR template](.github/PULL_REQUEST_TEMPLATE.md), link related issues and report actual results and gaps. Include redacted comparisons for UI changes or baseline commit, hardware, workload and timings for performance changes.
6. Request maintainer review when ready. Address failing checks and feedback before merging. Squash and merge is preferred.
