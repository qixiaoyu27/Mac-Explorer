<h1 align="center">
  <img src="design/icon-selected-mirrored.png" width="88" alt=""><br>
  Mac Explorer
</h1>

<p align="center">
  <strong>Windows 檔案總管的操作習慣，Mac 原生體驗。</strong><br>
  沿用熟悉的樹狀目錄和快速鍵，帶上 Finder 喜好項目和伺服器。
</p>

<p align="center">
  <a href="https://github.com/qixiaoyu27/Mac-Explorer/releases/latest"><img src="https://img.shields.io/github/v/release/qixiaoyu27/Mac-Explorer?style=flat&amp;label=release&amp;labelColor=484848&amp;color=328263" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-4a6fae?style=flat&amp;labelColor=484848&amp;logo=apple&amp;logoColor=white" alt="macOS 13+">
  <img src="https://img.shields.io/badge/chip-Apple%20Silicon-557947?style=flat&amp;labelColor=484848" alt="Apple Silicon">
  <a href="native/README.md"><img src="https://img.shields.io/badge/code-Swift-b96340?style=flat&amp;labelColor=484848&amp;logo=swift&amp;logoColor=white" alt="Swift"></a>
  <a href="native/README.md"><img src="https://img.shields.io/badge/UI-AppKit-80609b?style=flat&amp;labelColor=484848" alt="AppKit"></a>
</p>

<p align="center">
  <a href="README.md">简体中文</a> &nbsp; / &nbsp; <strong>繁體中文</strong> &nbsp; / &nbsp; <a href="README.en.md">English</a>
</p>

<img src="docs/images/showcase/zh-TW-hero-light.webp" width="100%" alt="旅行照片資料夾：三個分頁、樹狀目錄、照片縮圖和詳細資訊窗格">

<p align="center">
  <a href="#下載與安裝"><strong>一鍵安裝與更新</strong></a> &nbsp; · &nbsp;
  <a href="#功能亮點">功能亮點</a> &nbsp; · &nbsp;
  <a href="#效能實測">效能實測</a>
</p>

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

| 操作 | Windows 習慣 | Mac 習慣 |
| :--- | :--- | :--- |
| 剪下、貼上 | `Ctrl+X`、`Ctrl+V` | `⌘X`、`⌘V` |
| 編輯位址列 | `Alt+D` 或 `Ctrl+L` | `⇧⌘G` |
| 回到上層 | `Alt+↑` | `⌘↑` |
| 新增分頁 | `Ctrl+T` | `⌘T` |
| 重新命名 | `F2` | `Return` |

## 效能實測

<p align="center"><sub>效能最佳化分支實測 · 非正式版</sub></p>

<table align="center">
  <tr>
    <td align="center" valign="top" width="25%"><strong>11.3&#8239;ms</strong><br><sub>讀取一萬項</sub></td>
    <td align="center" valign="top" width="25%"><strong>1.49&#8239;s</strong><br><sub>複製 2 萬個檔案</sub></td>
    <td align="center" valign="top" width="25%"><strong>0.97&#8239;s</strong><br><sub>同卷宗移動 2 萬個檔案</sub></td>
    <td align="center" valign="top" width="25%"><strong>7.44×</strong><br><sub>23 項測試綜合加速</sub></td>
  </tr>
</table>

在「性能优化」分支上，**全選並複製 20,000 個檔案，從 15.58 秒縮短至 1.49 秒**。複製整個資料夾是另一項測試：同樣是 20,000 個檔案，分布在 200 個子資料夾中，耗時從 5.51 秒降至 1.90 秒。

![兩萬個檔案的操作時間中位數：複製從 15.58 秒降至 1.49 秒，同卷宗移動從 5.42 秒降至 0.97 秒，移到隔離垃圾桶從 6.16 秒降至 0.92 秒，清空從 4.36 秒降至 0.39 秒。](docs/images/perf/file-operations.svg)

<sub>Apple M6 · 24 GiB · 內建 APFS SSD · 每個檔案 4 KiB · 每項測試取 2–3 次的中位數。比較本分支關閉最佳化（B0）與開啟全部最佳化（C7）的結果，使用隔離垃圾桶，未測試 Finder 視窗或實體 NAS。</sub>

日常瀏覽也做了獨立測試。讀取含 10,000 個項目的目錄，耗時從 **71.3 ms 降至 11.3 ms**。相較於未修改的 v1.15.0，23 項測試的加速比幾何平均值為 **7.44 倍**。

[完整實驗報告與圖表](docs/PERFORMANCE_BENCHMARK.md) &nbsp; · &nbsp; [瀏覽與搜尋基準](native/scripts/perf-bench.py) &nbsp; · &nbsp; [批次檔案操作基準](native/scripts/perf-bench-20k.py)

## 常見問題

**會取代 Finder 嗎？** 不會。兩者可以同時使用，只有在你確認後才會變更預設檔案檢視器。你也可以在設定中恢復使用 Finder。

**遇到同名檔案怎麼辦？** 複製、移動與解壓縮時不會逕自覆寫現有檔案。一般刪除的本機檔案會移到垃圾桶，可從那裡還原。

## 參與專案

[回報問題](https://github.com/qixiaoyu27/Mac-Explorer/issues)時，請附上應用程式版本、macOS 版本與重現步驟，並隱去私人路徑。歡迎參與[開發與測試](native/README.md)，提交前請閱讀[貢獻指南](AGENTS.md)。

### 版本策略

遵循 SemVer：相容修正更新 PATCH，相容的新功能更新 MINOR，不相容的變更更新 MAJOR。僅在正式發行時遞增版本號，不覆寫已發布的版本、標籤或附件。

---

<a href="https://llm.ching-jade.com/home"><img src="docs/images/qingyu-api-logo.png" width="44" align="left" alt=""></a>
**[青玉 API](https://llm.ching-jade.com/home)** · 作者自己的 AI API 中繼站，非贊助。<br>
提供多種模型與線路，[查看價格](https://llm.ching-jade.com/home)。

[AGPL-3.0](LICENSE) &nbsp; · &nbsp; [Lucide 圖示授權（ISC）](native/ICON-LICENSE.txt) &nbsp; · &nbsp; [更新記錄](https://github.com/qixiaoyu27/Mac-Explorer/releases) &nbsp; · &nbsp; [Star 歷史](https://www.star-history.com/#qixiaoyu27/Mac-Explorer&Date)
