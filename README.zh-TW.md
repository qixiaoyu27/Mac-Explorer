<div align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt="Mac Explorer 圖示">
  <h1>Mac Explorer</h1>
  <p><a href="README.md">简体中文</a> &nbsp;·&nbsp; <strong>繁體中文</strong> &nbsp;·&nbsp; <a href="README.en.md">English</a></p>
  <h3>熟悉的操作，Mac 的體驗。</h3>
  <p>一款原生 macOS 檔案管理器，讓熟悉的 Windows 檔案管理習慣，在 Mac 上延續。<br>從工作文件到生活照片，為每天與檔案打交道的你而做。</p>
  <p>
    <a href="#下載與安裝"><strong>一鍵安裝</strong></a> &nbsp;·&nbsp;
    <a href="#功能亮點">功能一覽</a> &nbsp;·&nbsp;
    <a href="#效能實測">效能實測</a> &nbsp;·&nbsp;
    <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases">更新紀錄</a>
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

<img src="docs/images/showcase/zh-TW-hero-light.webp" width="100%" alt="旅行照片資料夾：三個分頁、樹狀目錄、照片縮圖和詳細資訊窗格">

## 下載與安裝

**安裝與更新只需同一行指令。** 在「終端機」執行即可安裝最新正式版。已安裝舊版？先結束 Mac Explorer，再執行一次。

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

Mac Explorer 未經 Apple 公證。輸入 `y` 確認後，[安裝指令稿](https://github.com/qixiaoyu27/Mac-Explorer/blob/main/native/scripts/install-native.sh)會驗證 SHA-256，僅移除本次安裝副本的下載隔離標記，然後開啟應用程式。

## 功能亮點

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-TW-finder.webp" width="100%" alt="從 Finder 匯入喜好項目和伺服器">
      <p><strong>從 Finder 匯入喜好項目和伺服器</strong><br>常用資料夾直接加入「快速存取」，收藏的 SMB 伺服器則出現在「網路」頁。保留原有的釘選項目，不會自動連線。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-TW-regex.webp" width="100%" alt="用正規表示式找檔案">
      <p><strong>用正規表示式找檔案</strong><br>切換到正規表示式模式，輸入 <code>\.(jpg|heic)$</code>，就能在子資料夾中找出這兩種照片。也支援純文字、萬用字元、日期與大小篩選。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-TW-keys.webp" width="100%" alt="自訂快速鍵">
      <p><strong>自訂快速鍵</strong><br>剪下貼上可以用 Ctrl，也可以用 ⌘。直接按下偏好的組合鍵，遇到衝突會收到提示，也能逐一還原預設值。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-TW-motion.webp" width="100%" alt="可獨立開關的原生動畫">
      <p><strong>可獨立開關的原生動畫</strong><br>切換分頁、開啟窗格時，原生彈簧動畫讓畫面平順過渡。偏好立即切換？在「外觀」關閉動畫，不影響其他應用程式。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-TW-terminal.webp" width="100%" alt="用慣用的終端機開啟目前資料夾">
      <p><strong>用慣用的終端機開啟目前資料夾</strong><br>選用 Terminal、Warp、iTerm2 或 Ghostty，把終端機按鈕加入工具列。也能指定其他支援開啟資料夾的終端機應用程式。</p>
    </td>
    <td width="50%" valign="top">
      <img src="docs/images/showcase/zh-TW-git.webp" width="100%" alt="Git 和 SVN 整合">
      <p><strong>Git 和 SVN 整合</strong><br>檔案和上層資料夾都有狀態標記。按右鍵即可查看差異、暫存或提交變更。使用時須安裝對應的 Git 或 SVN 命令列工具。</p>
    </td>
  </tr>
</table>

<sub>原生介面離屏截圖，使用範例檔案。桌布與旅遊照片由 AI 生成。</sub>

### 兩套快速鍵，不用切換

按 `Ctrl+L` 直接貼上 Windows 共用路徑 `\\server\share`。在分頁間剪下貼上檔案，按空白鍵快速查看。每個資料夾都會記住檢視方式、排序和欄寬。

在檔案清單中輸入 `D` 可選取第一個以 D 開頭的檔案或資料夾，繼續輸入可縮小比對範圍。按 `Tab` 循環選取符合的項目，停頓超過 1 秒後重新開始。

| 操作 | Windows 習慣 | Mac 習慣 |
| :--- | :--- | :--- |
| 剪下、貼上 | `Ctrl+X`、`Ctrl+V` | `⌘X`、`⌘V` |
| 編輯位址列 | `Alt+D` 或 `Ctrl+L` | `⇧⌘G` |
| 回到上層 | `Alt+↑` | `⌘↑` |
| 新增分頁 | `Ctrl+T` | `⌘T` |
| 重新命名 | `F2` | `Return` |

## 效能實測

### 與 Finder 比較 · 複製與同卷宗移動

複製一個含 **2 萬個檔案**的資料夾，Finder 耗時 **4.27 s**，Mac Explorer 耗時 **1.94 s**。改為選取其中的 200 個子資料夾再複製，兩者分別耗時 **6.77 s** 和 **1.97 s**。

下圖從發出指令計時到介面回傳結果。Finder 透過 AppleScript 呼叫，耗時包含跨程序通訊與回傳結果。Mac Explorer 直接呼叫傳輸核心。批次操作時，回傳檔案清單可能相當耗時。**這些數字無法直接換算成手動拖放或貼上的速度差。**

![Finder (AppleScript) / Mac Explorer (Core) · 複製整個資料夾 4.27 s / 1.94 s · 複製 200 個子資料夾 6.77 s / 1.97 s · 複製 1,000 個檔案 5,969.40 ms / 81.37 ms · 移動整個資料夾 61.12 ms / 0.48 ms · 移動 200 個子資料夾 903.30 ms / 70.95 ms · 移動 1,000 個檔案 3,812.28 ms / 40.03 ms](docs/images/perf/files-zh-TW.svg)

<sub>Apple M6 · 24 GiB 記憶體 · 內建 APFS SSD · 每個檔案 4 KiB。每項交替測試 4 輪，取中位數。每輪都核對檔名、內容及來源狀態。長條僅供同一列內比較。</sub>

[測試方式與各輪數據](docs/FINDER_COMPARISON.md) · [測試原始碼](native/scripts/FinderComparison.swift)

### Mac Explorer 版本比較 · 瀏覽與搜尋

讀取含 1 萬個項目的資料夾，耗時從 **71.28 毫秒縮短至 11.28 毫秒**。用萬用字元搜尋 2 萬個檔案，耗時從 **150.51 毫秒縮短至 5.24 毫秒**。與 v1.15.0 原始碼相比，23 項測試的加速比幾何平均值為 **7.44 倍**。

![與 v1.15.0 相比，讀取資料夾加速 6.32 倍，依類型排序加速 37.10 倍，萬用字元搜尋加速 28.72 倍，載入縮圖加速 5.19 倍，切換檢視並分組加速 4.40 倍。](docs/images/perf/browsing-zh-TW.svg)

### 記憶體用量峰值（與 v1.15.0 比較）

- 核心測試程序從 152.0 MiB 降至 59.1 MiB，**減少約 61%**。
- 介面測試程序從 355.9 MiB 降至 251.5 MiB，**減少約 29%**。

<sub>以上瀏覽與記憶體數據來自合併前的版本比較。瀏覽測試每項 5–9 次，耗時取中位數，讀取與搜尋前已預熱快取。</sub>

[完整效能報告](docs/PERFORMANCE_BENCHMARK.md) · [批次操作測試腳本](native/scripts/perf-bench-20k.py) · [瀏覽與搜尋測試腳本](native/scripts/perf-bench.py)

## 常見問題

**會取代 Finder 嗎？** 不會。兩者可以同時使用，只有在你確認後才會變更預設檔案檢視器。你也可以在設定中恢復使用 Finder。

**遇到同名檔案怎麼辦？** 複製、移動與解壓縮時不會逕自覆寫現有檔案。一般刪除的本機檔案會移到垃圾桶，可從那裡還原。

## 參與專案

[回報問題或提出建議](https://github.com/qixiaoyu27/Mac-Explorer/issues/new/choose) · [貢獻指南](CONTRIBUTING.md) · [本機建置與測試](native/README.md)

### 版本策略

遵循 SemVer：相容修正更新 PATCH，相容的新功能更新 MINOR，不相容的變更更新 MAJOR。僅在正式發行時遞增版本號，不覆寫已發布的版本、標籤或附件。

---

<a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="44" align="left" alt=""></a>
**[青玉 API](https://llm.ching-jade.com/home)** · 作者自己的 AI API 中繼站，非贊助。<br>
提供多種模型與線路，[查看價格](https://llm.ching-jade.com/home)。

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide 圖示授權（ISC）](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [更新記錄](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star 歷史](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
