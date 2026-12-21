<p align="center">
  <a href="README.md">简体中文</a> · <b>繁體中文</b> · <a href="README.en.md">English</a>
</p>

<p align="center">
  <img src="design/icon-selected-mirrored.png" width="92" alt="Mac Explorer 圖示">
</p>

<h1 align="center">Mac Explorer</h1>

<p align="center">
  <b>專為 macOS 打造的原生極速檔案管理器——比 Finder 更順手，批次操作快過系統原語，絕不默默丟檔案。</b><br>
  純原生 Swift + AppKit，零 Electron / WebView 臃腫。<br>
  把 Windows 11 的順手操作、核心級的回應速度與 6 輪防竄改檔案安全帶到 Apple Silicon。
</p>

<p align="center">
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/github/v/release/qixiaoyu27/Mac-Explorer?style=flat-square&label=release&labelColor=2b3137&color=0078d4" alt="最新版本"></a>
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/stargazers"><img src="https://img.shields.io/github/stars/qixiaoyu27/Mac-Explorer?style=flat-square&label=stars&labelColor=2b3137&color=0078d4" alt="GitHub Stars"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B%20Apple%20Silicon-3d444d?style=flat-square&labelColor=2b3137" alt="macOS 13+ Apple Silicon">
  <a href="native/README.md"><img src="https://img.shields.io/badge/Swift%20%2B%20AppKit-0%20Electron-3d444d?style=flat-square&labelColor=2b3137" alt="Swift + AppKit"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-AGPL--3.0-3d444d?style=flat-square&labelColor=2b3137" alt="AGPL-3.0"></a>
</p>

<p align="center">
  <a href="#安裝與下載"><img src="https://img.shields.io/badge/Download_for_macOS-0078D4?style=for-the-badge&logo=apple&logoColor=white" alt="下載 macOS 版"></a>
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/badge/GitHub_Releases-2b3137?style=for-the-badge&logo=github&logoColor=white" alt="GitHub Releases"></a>
  <a href="#有多快實測數據"><img src="https://img.shields.io/badge/Benchmarks-2b3137?style=for-the-badge&logo=speedtest&logoColor=white" alt="效能實測"></a>
  <br>
  <sub><a href="#安裝與下載">一鍵安裝與 Homebrew</a> · <a href="docs/PERFORMANCE_BENCHMARK.md">閱讀完整實驗論文</a> · <a href="#常見問題faq">常見問題</a></sub>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/explorer-dark-0.1.25.png">
  <img src="docs/images/explorer-light-0.1.53.png" width="100%" alt="Mac Explorer 介面預覽：多分頁、可編輯麵包屑路徑列、左側目錄樹、縮圖預覽與狀態列">
</picture>

<p align="center"><sub>自動適配系統淺色 / 深色外觀（圖示為早期版本，目前版本新增 6 頁設定、ProMotion 彈簧動效、批次重新命名、SMB 伺服器端直拷與更多欄位自訂，以實際應用程式為準）。</sub></p>

<table align="center">
  <tr>
    <td align="center" width="25%"><h3>11 ms</h3>讀取 10,000 個檔案<br><sub>30,000 檔案僅 37 ms · 較基線快 6.5×</sub></td>
    <td align="center" width="25%"><h3>1.49 s</h3>複製 20,000 個散裝檔案<br><sub>與無校驗 FileManager 持平 · 含 6 輪防竄改校驗</sub></td>
    <td align="center" width="25%"><h3>0.23 s</h3>清空 20,000 檔案目錄<br><sub>比 macOS FileManager 快 2.27× · 2 萬散檔案 0.39 s</sub></td>
    <td align="center" width="25%"><h3>0</h3>遙測、帳號、廣告<br><sub>零 Electron · 純原生 Swift · AGPL-3.0 開源</sub></td>
  </tr>
</table>

<br>

<table>
  <tr>
    <td width="33%" valign="top">
      <b>快到不讓磁碟拖住手</b><br>
      基於 macOS 核心 <code>getattrlistbulk(2)</code> 批次讀取、兩階段 6 並行輕量搜尋、4 並發批次傳輸與行程內圖示管線。30,000 檔案目錄 37 ms 讀完，20,000 檔案跨樹搜尋僅 4.9 ms，搭配 ProMotion 彈簧動效始終跟手。
    </td>
    <td width="33%" valign="top">
      <b>敢對資料立軍令狀</b><br>
      絕不默默覆寫同名檔案（<code>RENAME_EXCL</code>）；跨目錄傳輸執行私有暫存、6 輪防竄改快照、奈秒日期與顯式 ACL 複核、原子發布；100 步 inode 強綁定復原/重做與防逃逸多卷垃圾桶，安全稅壓至僅 +0.43 s。
    </td>
    <td width="33%" valign="top">
      <b>真正順手的 Mac 原生體驗</b><br>
      純 Swift + AppKit，沒有 Electron、Node.js 或 WebView，Core 峰值記憶體僅 59 MiB。真剪下貼上、網址列直輸路徑與 UNC SMB、壓縮檔像資料夾一樣瀏覽、內建 Git/SVN，且隨時與 Finder 和平共存。
    </td>
  </tr>
</table>

<p align="center">如果 Mac Explorer 幫你省下了每天整理檔案的時間，點一顆 ⭐ <b>Star</b> 可以讓更多從 Windows 切到 Mac 的使用者看到它。</p>

<table>
  <tr>
    <td align="center" width="112"><a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="72" alt="青玉 API"></a></td>
    <td>
      <strong>青玉 API</strong><br>
      這是我們自己的 AI API 轉接站，主打便宜又能用得多，歡迎跟其他家比價。不管是寫程式、跑腳本，還是處理日常工作，想用就用，不用心疼。<br>
      <a href="https://llm.ching-jade.com/home"><strong>用不用都可以先點進來看看價格～</strong></a>
    </td>
  </tr>
</table>

---

## 為什麼選擇 Mac Explorer（對比系統 Finder）

| 日常高頻痛點 | macOS Finder | Mac Explorer |
| --- | --- | --- |
| **剪下並移動檔案** | 無真剪下，需記 `⌘C` + `⌥⌘V` | 原生真剪下 `⌘X` → 貼上 `⌘V`，失敗保留原剪貼簿可重試 |
| **路徑直達與 NAS 位址** | 需額外按 `⇧⌘G` 彈窗輸入 | 頂部可編輯麵包屑路徑列 + 自動建議 + 原生支援 `\\server\share` UNC 路徑 |
| **目錄樹 + 多分頁 + 檢視記憶** | 檢視與樹割裂，切換容易丟位置 | 獨立分頁歷史 + 拖曳出獨立視窗 + 可調寬目錄樹 + 8 種檢視（按資料夾記憶多達 5,000 處） |
| **壓縮檔查看與解壓縮** | 連點直接全量解壓，舊中文 ZIP 易亂碼 | 內建 `libarchive` 串流引擎：像資料夾一樣先瀏覽再拖出解壓，自動解碼舊式 GB18030 中文檔名 |
| **批次重新命名** | 基礎替換，缺少即時預覽與彈性規則 | 即時逐項預覽：前後綴、尋找取代、大小寫、去括號、序列編號、改副檔名、防碰撞且整批可復原 |
| **大批次複製 / 剪下 / 清空** | 單執行緒無逐項防竄改校驗 | **20,000 散檔案複製 1.49 s、剪下 0.97 s、清空 0.39 s**（綜合快於單執行緒 `FileManager` 1.30×） |
| **檔案傳輸防竄改與 NAS 直拷** | 無傳輸中來源/目標變更校驗 | 6 輪防竄改校驗 + 奈秒日期/唯讀/顯式 ACL 保留 + 同伺服器跨共享 **SMB 伺服器端直拷**（`libsmb2`） |
| **開發者工作流** | 無原生 Git/SVN 狀態與終端機入口 | 內建 Git/SVN 角標、分支、差異、暫存/提交/帶備份捨棄 + 一鍵於 Terminal/Warp/iTerm2/Ghostty 開啟 |
| **系統侵入性** | — | **預設零修改系統項**，不強制取代 Finder；可選桌面模式與預設檔案檢視器，隨時一鍵還原 |

---

## 有多快（實測數據）

### 20,000 量級檔案操作：帶 6 輪防竄改校驗，綜合仍快於無校驗 `FileManager` 1.30×

![20,000 檔案操作對比 macOS FileManager](docs/images/perf/fig3_20k_vs_finder.png)

| 20,000 檔案場景（4 KiB/檔案，78.1 MiB） | Mac Explorer 最佳化版 (`C7`) | v1.15.0 基線 (`B0`) | macOS `FileManager`（無校驗下界） | 相對基線提速 |
| --- | ---: | ---: | ---: | ---: |
| **全選複製貼上 20,000 散裝檔案** (`S3`) | **1.49 s** | 15.58 s | 1.48 s | **10.49×**（與原語持平，含完整校驗） |
| **同卷剪下移動 20,000 散裝檔案** (`S4b`) | **0.97 s** | 5.42 s | 1.19 s | **5.56×**（比 `moveItem` 快 1.22×） |
| **移入隔離垃圾桶 20,000 散裝檔案** (`S5b`) | **0.92 s** | 6.16 s | 1.33 s | **6.73×**（比 `moveItem` 快 1.45×） |
| **複製 1 個 20,000 檔案目錄（APFS）** (`S1`) | **1.90 s** | 5.51 s | 1.46 s | **2.90×**（6 輪安全校驗淨開銷僅 +0.43 s） |
| **描述元安全拷貝（SMB/直寫路徑）** (`S2`) | **2.96 s** | 21.41 s | 3.41 s（非克隆全寫） | **7.24×**（快於單執行緒全寫 1.15×） |
| **清空垃圾桶：1 個 20,000 檔案目錄** (`S6a`) | **0.23 s** | 0.51 s | 0.52 s | **2.24×**（比 `removeItem` 快 2.27×） |
| **清空垃圾桶：20,000 頂層散檔案** (`S6b`) | **0.39 s** | 4.36 s | 0.62 s | **11.28×**（含快照與 inode 核驗仍快 1.61×） |

### 萬級目錄瀏覽、搜尋、排序與 UI：23 項負載幾何均值提速 7.44×，記憶體直降 61.2%

![全量 23 項瀏覽、排序、圖示、搜尋與 UI 加速比總覽](docs/images/perf/fig1_core_speedups_23.png)

<details>
<summary><b>展開全部深度圖表、完整消融數據與本機重現指令</b></summary>

<br>

![傳輸階段耗時 X 光拆解](docs/images/perf/fig4_stage_xray_s1_s3.png)

![14 組態累積消融與 LOO 分析](docs/images/perf/fig2_ablation_cum_and_loo.png)

![跨層協同與擴展性曲線](docs/images/perf/fig5_synergy_and_scaling.png)

![多維度峰值記憶體消融](docs/images/perf/fig6_memory_ablation.png)

```sh
python3 -I native/scripts/perf-bench.py --fixtures /tmp/me-perf-fixtures --out native/output/perf-results --trials 9
python3 -I native/scripts/perf-bench-20k.py --fixtures /tmp/me-20k-fixtures --out native/output/perf-results-20k --trials 3 --rerun-all
```

完整實驗論文、14 組態 × 23 負載原始矩陣與回歸清單請見：**[docs/PERFORMANCE_BENCHMARK.md](docs/PERFORMANCE_BENCHMARK.md)**。

</details>

<sub>測試口徑：Apple M6（12 核）/ 24 GiB RAM / 內建 APFS SSD / macOS 27.2.1 背景離屏受控基準（熱 VFS 快取、每項 3–9 輪中位數，全部 23 項主基準 Mann-Whitney U 檢定 p < 0.001）；macOS 原語對照為無 GUI 視窗的 `FileManager` / `copyfile`（代表理論下界）；真實外接碟、實體 NAS 與系統 `~/.Trash` 表現隨媒體與網路而異。</sub>

---

## 核心功能一覽

- **高效瀏覽與 8 種檢視**：可拖曳重排或拉出獨立視窗的多分頁、可調寬目錄樹、可編輯麵包屑路徑列、8 種檢視與 6 欄自訂、資料夾優先排序、按類型/日期摺疊分組、每資料夾獨立記憶（最多 5,000 處）、空白鍵 Quick Look 預覽、滑鼠側鍵與觸控板手勢。
- **嚴謹的檔案操作與批次整理**：真剪下貼上（`⌘X`/`⌘V`）、新增文件/Office 範本、即時預覽的**批次重新命名**、獨立屬性與權限視窗、多卷彙總垃圾桶（帶來源追蹤與原地還原）、100 步 inode 強綁定復原/重做。
- **內建串流壓縮檔引擎**：`libarchive` C helper——像資料夾一樣瀏覽 ZIP / 7z / RAR / tar 並拖出解壓、建立 ZIP、自動無亂碼解碼舊式 GB18030 中文 ZIP，拒絕路徑穿越與符號連結越界。
- **本機、雲端與 NAS 一站直達**：此電腦磁碟容量與安全退出、快速存取與一鍵匯入 Finder 喜好項目、iCloud Drive、側欄內建 AirDrop 裝置探索、Bonjour SMB 與 UNC 路徑（`\\server\share`），同伺服器跨共享支援 **SMB 伺服器端直拷**（`libsmb2`）。
- **開發者與進階工具**：Git / SVN 狀態角標、分支、差異、暫存/提交/帶備份捨棄；可指定 Terminal、Warp、iTerm2、Ghostty 或任意 `.app` 開啟目前目錄；淺色/深色/跟隨系統、ProMotion 動效開關、10–24 pt 字級、自訂工具列與快速鍵。

<details>
<summary><b>查看常用快速鍵</b></summary>

| 操作 | 快速鍵 |
| --- | --- |
| 複製 / 剪下 / 貼上 | <kbd>⌘C</kbd> / <kbd>⌘X</kbd> / <kbd>⌘V</kbd> |
| 新增分頁 / 切換分頁 | <kbd>⌘T</kbd> / <kbd>⌃Tab</kbd> |
| 前往資料夾 | <kbd>⇧⌘G</kbd> |
| 搜尋 | <kbd>⌘F</kbd> |
| 重新命名 | <kbd>Return</kbd> 或 <kbd>F2</kbd> |
| 快速查看（Quick Look） | <kbd>Space</kbd> |
| 移至垃圾桶 | <kbd>⌘⌫</kbd> |
| 開啟設定 | <kbd>⌘,</kbd> |

</details>

---

## 安裝與下載

### 方式一：終端機一鍵安裝（推薦）

```sh
mac_explorer_installer=$(curl -fsSL https://raw.githubusercontent.com/qixiaoyu27/Mac-Explorer/refs/heads/main/native/scripts/install-native.sh) && /bin/bash -c "$mac_explorer_installer" -- --install-and-open
```

### 方式二：Homebrew Cask

```sh
brew tap qixiaoyu27/tap
brew install --cask mac-explorer
```

### 方式三：手動下載 DMG 或從本分支原始碼建置

- 前往 [GitHub Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases/latest) 下載最新 DMG（附 `SHA256SUMS-native.txt`），拖入 `Applications`。
- 搶先體驗目前「性能优化」分支（本機原始碼建置）：

```sh
git clone -b 性能优化 https://github.com/qixiaoyu27/Mac-Explorer.git
cd Mac-Explorer
python3 -I native/scripts/build.py
open 'native/output/Mac Explorer.app'
```

> [!IMPORTANT]
> **官方管道與簽章透明說明**：Mac Explorer 僅透過本倉庫 [GitHub Releases](https://github.com/qixiaoyu27/Mac-Explorer/releases) 與官方 Homebrew Tap（`qixiaoyu27/homebrew-tap`）發布。公開安裝包目前採用 **ad-hoc 臨時簽章、未經 Apple 公證**，首次開啟若被系統阻擋，請核對來源與 SHA-256 後在「系統設定 → 隱私權與安全性」允許開啟，或自行從原始碼建置。

<details>
<summary>從早期 Electron 版升級</summary>

執行上方一鍵安裝指令即可遷移至原生 Swift 版。個人檔案不受影響；外觀、快速鍵與視窗工作階段需重新設定，喜好項目可透過「設定 → 一般 → 從 Finder 匯入喜好項目」重新匯入。

</details>

---

## 常見問題（FAQ）

<details>
<summary><b>AGPL-3.0 授權會影響個人或公司日常使用嗎？</b></summary>

不會。AGPL-3.0 僅在對外散佈修改後的程式（或作為網路服務提供給他人）時才需要開源修改內容；個人與公司內部日常使用完全免費且無額外義務。

</details>

<details>
<summary><b>會取代或破壞系統 Finder 嗎？會收集遙測嗎？</b></summary>

不會。Mac Explorer 預設不修改任何系統設定，隨時與 Finder 共存；且**零遙測、零帳號、零廣告**，僅在開啟更新檢查或主動連線 SMB 共享時存取網路。

</details>

## 我們堅持不做的事

- **不打包 Electron / Chromium / WebView**——堅持純原生 Swift + AppKit。
- **絕不默默覆寫或繞過確認永久刪除檔案**——速度與資料安全並重。
- **不劫持系統預設項**——未經你明確啟用，絕不改動 Finder 與系統關聯。
- **不加遙測、廣告、登入牆或付費解鎖**——所有功能對所有人免費開源。

---

## 意見回饋與開源授權

歡迎在 [Issues](https://github.com/qixiaoyu27/Mac-Explorer/issues) 回報問題或提出建議，也歡迎參考 [開發文件](native/README.md)、[效能基準實驗論文](docs/PERFORMANCE_BENCHMARK.md) 與 [貢獻約定](AGENTS.md) 參與貢獻。

<details>
<summary>版本策略</summary>

<a id="版本策略"></a>

採用 SemVer：相容修復更新 PATCH，相容功能更新 MINOR，不相容變更更新 MAJOR。版本號僅在正式發布到 GitHub 時更新，日常開發、測試和本機建置不遞增；已發布版本、tag 和附件不覆寫。

</details>

### Star History

<a href="https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=qixiaoyu27/Mac-Explorer&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=qixiaoyu27/Mac-Explorer&type=Date" alt="Mac Explorer Star History">
  </picture>
</a>

---

[AGPL-3.0 開源授權](LICENSE) · 介面圖示包含 [Lucide artwork（ISC）](native/ICON-LICENSE.txt)
