[简体中文](README.md) | 繁體中文 | [English](README.en.md)

# Looppix Meter

**AI 額度還剩多少，看一眼就知道。**

Looppix Meter 是一款桌面小工具，常駐 Windows 右下角系統匣或 Mac 選單列。不用開啟網頁，就能查看 Claude、Antigravity 和 Codex 的剩餘額度，還能隨手檢查目前網絡的純淨度。Windows 0.10.0 起支援简体中文、繁體中文和 English，Mac 版即將推出。

> 可下載：Windows 0.10.0、Mac 0.9.9 測試版 · Looppix Studio 出品 · 非 OpenAI、Anthropic、Google 官方產品

<img src="Design/readme/zh-Hant/demo.gif" width="900" alt="示範：點擊系統匣圖示開啟面板，切換 Claude、Antigravity 和 Codex 查看剩餘額度，檢測網絡純淨度，產生一週用量圖片">

| Claude 額度 | Antigravity 額度 | Codex 額度 | 網絡純淨度 |
|:---:|:---:|:---:|:---:|
| <img src="Design/readme/zh-Hant/claude.png" width="200" alt="Claude 額度頁：剩餘 38%，提示約 40 分鐘後用完，下方為 Token 分佈"> | <img src="Design/readme/zh-Hant/antigravity.png" width="200" alt="Antigravity 額度頁：最低剩餘 46%，按模型分組列出 5 小時與每週額度"> | <img src="Design/readme/zh-Hant/codex.png" width="200" alt="Codex 額度頁：剩餘 72%，列出 5 小時與每週額度、重設機會和 Token 分佈"> | <img src="Design/readme/zh-Hant/purity.png" width="200" alt="網絡純淨度頁：A+，96 分，沒有發現問題，家庭寬頻，出口在日本東京，6 個 AI 網站出口一致"> |

<sub>動圖和截圖來自 Windows 版，全部為模擬資料。0.9.9 起兩邊的內容與評分規則相同。</sub>

## 功能簡介

- **查看剩餘額度**：綠、黃、紅三色提醒，列出 5 小時、每週等額度與重設時間。
- **查看 Token 用在哪裡**：按項目或任務統計本機 Codex 的 Token 分佈。0.9.9 起亦可按項目和日期查看本機 Claude Code 的 Token。
- **分享週報**（0.9.9 起）：把近 7 天的 Claude、Codex 用量合成一張圖片，也可以只看其中一個，複製或儲存後自行分享。項目名稱預設隱藏。
- **檢查網絡純淨度**：比較六個網站看到的出口，從 96 分起扣，分為 A+、A、B、C、D、F 六檔，出口地區顯示國家與城市，城市只供參考。分數越高越乾淨，屬於參考值，不代表 AI 平台的判斷。0.9.9 起採用新的評分規則（機房和 VPN 扣得更多，無法確認是家庭寬頻時最高 88 分），兩個系統相同，與較早版本的分數不能直接比較。0.9.9 還可把最近 5 條線路放在一起對比。
- **新版本提醒**：自動檢查新版本，有新版本時在「設定」旁顯示小圓點。Windows 點擊後才下載安裝，Mac 點擊後用瀏覽器開啟下載頁。
- **按個人習慣顯示**：深淺模式、四檔文字大小、配色與背景透明度都可調整。Windows 0.10.0 起還可在設定中切換简体中文、繁體中文與 English，無需重啟。

## 支援情況

| 功能 | Windows | Mac |
|---|:---:|:---:|
| Codex 額度與 Token 分佈 | ✓ | ✓ |
| Antigravity 額度 | ✓ | ✓ 未實測真實額度 |
| Claude 額度 | ✓ | ✓ |
| Claude 本機 Token 分佈 | ✓ | ✓ |
| 預計用完時間、額度提醒 | ✓ 提醒預設開啟 | ✓ 提醒預設開啟 |
| 分享週報 | ✓ | ✓ |
| 網絡純淨度 | ✓ | ✓ 未實測真實網絡 |
| 線路對比 | ✓ | ✓ |
| 軟件內更新 | ✓ | 只提醒，不下載安裝。0.9.8 已真實安裝，聯網檢查更新正常 |
| 多語言介面（簡／繁／英） | ✓ 0.10.0 起 | 即將提供 |
| 可下載的安裝程式 | ✓ 測試版 | 測試版，自 0.9.8 起提供 |

Windows 版建議使用 Windows 11。Windows 10 與 ARM64 尚未實機測試。Mac 版的 Antigravity 額度只用模擬資料檢查過，尚未在安裝了 Antigravity 的 Mac 上實測。

## 下載

前往 [Releases](https://github.com/simpleson-bot/looppix-meter/releases) 下載。

- **Windows**：下載以 `Setup.exe` 結尾的檔案，雙擊安裝，不需要系統管理員權限。安裝程式尚未進行程式碼簽名，Windows 可能彈出安全提示，處理方法見 [參與說明](CONTRIBUTING.md)。
- **Mac**（Apple 晶片，macOS 14 及以上）：下載以 `arm64.dmg` 結尾的檔案，安裝與首次開啟方法見 [Mac 版說明](#mac-版說明)。

使用前，請先在自己的電腦上登入 Codex 或 Antigravity。0.9.9 起亦支援 Claude Code。

## 私隱

- 不讀取密碼和登入憑證，不上載對話。額度透過本機已登入的 Codex 和 Antigravity 命令列程式讀取。
- 0.9.9 起會執行本機 Claude Code 的 `/usage` 指令讀取 Claude 額度，不讀登入資料。實際計費由 Claude Code 決定，無法保證每次查詢都不消耗額度。報告對話輪次或費用時會暫停自動讀取。
- Token 統計只在本機處理。
- 0.9.9 的週報圖片在本機產生，軟件不會上載，發給誰由你決定。
- 啟動後與每天各檢查一次新版本，會存取 GitHub，可以關閉。GitHub 能看到你的 IP 地址，請求不帶帳戶或裝置標識。
- 網絡純淨度只在你按「檢測」時聯網，結果不儲存，線路對比也只留到退出軟件。軟件同時存取 `api.anthropic.com`、`claude.ai`、`platform.claude.com`、`anthropic.auth0.com`、`challenges.cloudflare.com`、`chatgpt.com`，把最常出現的公網 IPv4 或 IPv6 傳給 `proxycheck.io`。六站都沒有有效出口時跳過查詢。兩端均已停用 ipify.org。0.9.9 還使用內建的機房網絡編號名單在本機核對，不聯網，也不多傳資料。名單取自 [ipverse/as-metadata](https://github.com/ipverse/as-metadata)（CC0 1.0）。

完整說明：[Windows](Windows/Docs/Privacy.zh-Hant.md) · [Mac](Docs/Privacy.zh-Hant.md)

## 許可證

程式碼採用 [MIT 許可證](LICENSE) 開源（© 2026 Looppix Studio）。Looppix、Looppix Meter 的名稱、Logo 與圖示不在 MIT 授權範圍內，詳見 [TRADEMARKS.md](TRADEMARKS.md)。第三方組件按各自的許可證使用，見 [Windows/Assets/Notices](Windows/Assets/Notices)。

## 更多文件

- [參與說明](CONTRIBUTING.md)：安裝、回報問題、提交 PR
- [用量分析口徑](Docs/用量分析.md)
- [Windows 使用與構建說明](Windows/README.zh-Hant.md)
- [開發進度](PROGRESS.md)與[協作規則](AGENTS.md)
- Mac 版使用與開發說明見下文

---

# Mac 版說明

> 可下載的是 0.9.9 測試版，適用於 Apple 晶片。

## 立即使用

1. 前往 [Releases](https://github.com/simpleson-bot/looppix-meter/releases) 下載以 `arm64.dmg` 結尾的檔案，開啟後將 Looppix Meter 拖進「應用程式」。更新時先退出正在執行的 Looppix Meter，再拖進去替換。亦可按下方「開發」一節自行構建。
1. 首次開啟會被 Mac 攔截，因為測試版尚未經過 Apple 公證。先雙擊一次，關閉提示，再到「系統設定 → 私隱與安全性」，在頁面下方找到 Looppix Meter，點選「仍要開啟」。日後更新可能需再做一次。
1. 在頂部選單列找到 Looppix 圖形，點擊查看額度。
1. 如顯示未登入，請先在 Codex 使用 ChatGPT 帳戶登入，再點擊重新整理。

目前支援 Apple 晶片、macOS 14 及以上。需要已安裝並登入的 Codex。軟件自動沿用本機登入，不需要 API Key。0.9.3 會優先識別正在執行及系統登記的 Codex，並兼容 Codex/ChatGPT 的新舊內置指令佈局、用戶應用程式資料夾與常見 CLI 安裝目錄。如仍提示找不到，可在設定中 Codex 一組的「進階」裡直接選取 Codex.app（0.9.8 在「設定」選單中），無需進入應用程式內部尋找指令。

剩餘大於 65% 為綠色，35%～65% 為黃色，低於 35% 為紅色。多個額度取最少的一項；無法讀取、離線或過期時顯示灰色。百分比是 OpenAI 額度週期的剩餘比例，不是餘額或剩餘請求數。

啟動時讀取，每五分鐘重新整理；展開面板時資料超過一分鐘會重新整理，手動重新整理最短間隔十五秒。設定支援登入時啟動、選單列百分比、文字大小（小／標準／大／更大）和外觀。文字大小會記住；調整字型時，面板寬高、行高、區塊間距與字距保持不變。主百分比在原有大字基礎上溫和放大，其餘文字按所選檔位放大。預設關閉登入時啟動。

面板底部顯示加大加粗的重設次數，單位「次」保持較小，方便快速辨認。面板只顯示「重設機會 · N 次」，懸停或點擊可查看已知到期時間，寫明只能查看，不提供消耗重設機會的操作。次數與到期資料未傳回時顯示「暫未提供」，不會當成 0 次處理。Plus／Pro 按實際傳回的額度週期顯示，無需手動切換方案。

這是測試版，只有本機臨時簽名，**尚未完成 Developer ID 簽名與 Apple 公證**。請只從本倉庫的 Releases 下載，並且只對 Looppix Meter 點選「仍要開啟」，切勿關閉整部 Mac 的 Gatekeeper。

「設定 → 外觀設定」集中提供文字大小、額度充足時的顏色、Token 分佈配色、背景與透明度和深淺模式，第一層保留選單列百分比和登入時啟動。0.9.9 起設定視窗內亦有這些選項，Codex 路徑移到了該處。

設定還可選擇「額度充足時的顏色」：Looppix 綠、海藍、青色、紫色或透過系統調色器自選。狀態色只按深淺模式調整可讀性，切換背景或拖動透明度不會改變它；選單列同步採用所選顏色。背景支援純色、半透明、透明磨砂，預設透明磨砂。純色完全不透，半透明只透出輪廓、不疊加模糊，磨砂採用系統原生模糊，0.9.3 減輕了灰白遮罩、高光與材質濃度；macOS 開啟「減少透明度」時自動改用純色。

「設定 → 外觀設定 → 背景與透明度…」是統一入口：在同一調節區選擇純色、半透明或透明磨砂，再調整 0～100% 透明度。純色時滑塊停用；半透明與磨砂共用同一滑塊，向右更通透，預設 80%。100% 仍保留輕微磨砂，不等於完全取消模糊。調節區直接放在主視窗內，支援滑鼠拖動、方向鍵、加減按鈕、恢復預設、Esc 及點擊空白處關閉。背景與透明度儲存在本機，重啟後保留，主面板尺寸不變。

## 0.9.9 新增內容

已在 Apple 晶片 Mac 上以模擬資料檢查，並在一台 Mac 上安裝試用。功能與文字與 Windows 0.9.9 一致，規則詳見 [Windows 說明](Windows/README.zh-Hant.md)，此處只列出 Mac 不同之處。

- **三個工具**：分頁、選單列文字與設定均按 Claude、Antigravity、Codex 排列，找不到的不佔分頁。找不到 Codex 時先顯示第一個可用的工具，此自動選擇不會儲存。
- **Claude**：找不到時，在設定中 Claude 一組的「進階」裡選擇 `claude` 程式，或 Claude Code 配置資料夾（`.claude`）。請選命令列程式，不要選 Claude 桌面版。
- **額度提醒**：使用 Mac 系統通知，無聲，預設開啟。首次真正需要提醒時，系統才會詢問是否允許。拒絕後，設定內會說明並提供「開啟系統通知設定」。點擊通知會開啟面板對應的工具。
- **分享週報**：從面板底部「設定」選單或用量分析視窗開啟。複製後可直接貼上，並可儲存為 PNG。
- **設定視窗**：左上角箭咀與 Esc 皆返回面板，點擊其他位置不會消失。
- **退出**：先讓自己啟動的程式結束，最多等約 4 秒，到時間便直接退出。
- **關閉分享週報後**：讀取到的記錄和圖片立即清空，重新開啟時先隱藏項目名稱。關閉 Claude 或更換配置資料夾亦會清空。
- **路徑顯示**：設定、懸停提示和旁白中，用戶資料夾寫成 `~`。

## Antigravity 額度與網絡純淨度

- **Antigravity 額度**：需要已登入的 `agy` 命令列程式，1.5.22 或以上版本。找到後，面板頂部會出現切換列。可在設定內關閉讀取，或手動選擇 `agy` 的位置。
- **網絡純淨度**：點擊面板右上角的「網絡」，再按「檢測」。只有此時才聯網：存取 6 個 AI 相關網站，再把出口地址傳給 proxycheck.io 查詢，檢測中逐一顯示進度。離開頁面或收起面板時檢測繼續，休眠、斷線、換網、更改密鑰或退出會停止。出口地址預設只顯示前兩段，按眼睛圖示才顯示完整地址。proxycheck.io 密鑰可不填，填寫後存放在這部 Mac 的鑰匙圈。
- **返回面板**：從面板開啟設定視窗時，它會出現在面板原本的位置，按左上角返回箭咀或按 Esc 回到原來的頁面，已有結果保留。視窗的關閉按鈕只關閉視窗。

## 新版本提醒

0.9.8 加入。0.9.8 已在一台 Mac 上真實安裝，聯網檢查更新正常。

- 啟動約 30 秒後檢查一次，之後每天一次。有新版本時，面板底部的「設定」旁多一個小圓點，選單內多一項「有新版本 X…」。不彈窗，不發系統通知，選單列圖示不變。
- 在設定視窗的「軟件更新」中可關閉自動檢查、手動檢查、查看更新說明。「稍後再說」只是收起，圓點保留；「跳過這個版本」後不再提醒此版本。
- 軟件不下載也不安裝。按「去下載」才用瀏覽器開啟此版本的發佈頁，安裝前請先退出 Looppix Meter。
- 自動檢查失敗時不提示，手動檢查失敗會說明原因。

## 項目與任務用量分析

主面板直接顯示「Token 分佈」卡片，預設按項目匯總，可切換至任務。分段條下方使用兩列標籤，預設採用四檔深淺綠色，分段條與色標對應，百分比文字自動適配對比度。分佈小卡片使用穩定底色，外層仍保留所選背景材質；分佈橫條與額度橫條統一為 3 點粗細，面板比 0.9.1 再縮短 5 點。總覽條按實際佔比劃分寬度，下方列出名稱與百分比；超過四項時保留前三項並把其餘合為「其他」，涵蓋全部已知用量。預設範圍為近 7 天（含今天）。點擊項目直接查看項目內任務，點擊任務展開對應指令，點擊標題或「其他」進入全部排名。任務結束後自動結算，本機記錄每 5 秒檢查一次。詳情仍支援今天、近 7 天、近 30 天和全部。

佔比基於本機保留任務的輸入＋輸出 Token（含快取），不等於會員額度扣減。每次任務顯示本次指令的簡短動作標題，以橫向百分比條排名，對話名稱放在小字中。懸停看指令，點擊展開最多 1200 字的本機指令節選和輸入／輸出明細，Esc 收起；缺失指令保留編號與時間。常見密鑰格式在快取前隱藏，指令節選只在本機儲存，不增加 AI 呼叫。統計只在本機處理，首次在背景建立索引，後續只讀新增部分。完整口徑、私隱與限制見 `Docs/用量分析.md`。

配色入口：「設定 → 外觀設定 → Token 分佈配色」。可選「層次綠」（預設）、「彩色對比」、已儲存的「自訂」；亦可逐項修改四個排名位置的顏色，或恢復預設綠色。改動只在本機儲存，重啟後仍生效，不影響額度狀態色。自訂色塊保持所選顏色，過淺／過深時只調整百分比文字深淺以便閱讀。顏色對應目前排序的第 1～4 項，第四項可能為「其他」。

## 開發

只依賴 Swift、macOS 系統框架與 Codex。沒有 npm、Node.js、Python 執行環境或遠端自建服務依賴。

```sh
./Scripts/build.sh
python3 Scripts/run-tests.py
python3 Scripts/run-app-tests.py
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check-usage
```

構建使用 Swift Package Manager。完整 Xcode 環境可執行 `swift test`；只有 Command Line Tools 的環境用 `run-tests.py` 執行同一套核心斷言，避免 XCTest 缺失。

`--check` 只輸出狀態、額度週期、重設時間、重設次數與剩餘比例，不輸出帳戶標識。

這兩條指令會讀取真實資料：`--check` 會啟動本機 Codex 查詢額度，`--check-usage` 會讀取本機 Codex 記錄並更新正式索引。下方的預覽只用虛構資料，不讀記錄，也不讀正式索引。兩類選項不能一起用，`--scene` 也只能與預覽一起用，否則程式說明原因後退出。

```sh
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --render-previews "$PWD/.build/previews"
swift Scripts/ContactSheet.swift "$PWD/.build/previews"
python3 Scripts/check-preview-layout.py .build/previews
```

預覽圖涵蓋三個工具的各種狀態、純淨度頁與線路對比、用量分析、週報視窗與週報圖片、設定各組，以及軟件更新各種狀態，深淺色皆有，關鍵數張另有最大字號。渲染模式不會連接帳戶，也不會更改正式偏好設定。預覽裡的 proxycheck.io 密鑰框不能填寫，不會用到鑰匙圈。`build.sh` 最後會執行 `--check-resources`，確認應用程式包內的城市譯名與機房名單可正常讀取、數量正確，否則報錯停止。打包前會移除除錯資訊，程式中若仍殘留本機用戶資料夾路徑亦會停止。譯名只有 `Assets/place-names.json` 一份，兩端共用。

預覽新版本提醒（不聯網、不寫設定，「去下載」會開啟倉庫發佈列表）：

```sh
open "dist/Looppix Meter.app" --args --preview green --update available --show
open "dist/Looppix Meter.app" --args --preview green --update available --show-settings
```

預覽 0.9.9 畫面（全部為虛構資料，不啟動命令列程式、不讀記錄、不發通知、不碰剪貼簿）：

```sh
open "dist/Looppix Meter.app" --args --preview green --scene claude --show
open "dist/Looppix Meter.app" --args --preview green --scene claude --show-weekly
```

`--scene` 名稱見 `Sources/LooppixMeter/DemoSamples.swift` 的 `PanelScene` 與 `CompareScene`（前面加 `compare-`）。`--show-weekly`、`--show-analysis`、`--show-settings` 開啟對應視窗。

`--update` 可填 `available`、`long`（長說明）、`later`（稍後再說）、`current`、`failed`、`checking`、`cancelled`、`disabled`。切換狀態前先退出正在執行的預覽。

`--preview red --show` 可啟動明確標示為「設計預覽」的狀態，不代表真實帳戶額度。

打包安裝檔案：

```sh
./Scripts/build.sh
./Scripts/package.sh
```

先提交全部改動，再構建，最後打包。若有未提交改動，或 App 並非以目前提交構建，`package.sh` 會說明原因並停止。它會核對版本、構建號、arm64 架構與簽名。原始碼包只含目前提交內的檔案，`SHA256SUMS.txt` 只列本次的三個檔案。`python3 Tests/check-release-scripts.py` 使用模擬 Apple 工具檢查這兩個腳本的流程，不產生真實安裝程式。

## 項目結構

`MeterCore` 包含平台無關的額度解析、狀態規則與重新整理策略；`CodexRPC` 負責獨立的本機 JSON-RPC 進程；`LooppixMeter` 負責 macOS 選單列、SwiftUI 面板、網絡與休眠事件。Windows 版共用協議、品牌 SVG 與額度測試樣例；SwiftUI/AppKit 不直接在 Windows 執行。

非 OpenAI、Anthropic、Google 官方產品。原始 Looppix Logo 及其副本完整保留，未修改原稿。程式碼為本項目獨立實作，參考連結見文件，未複製第三方項目原始碼。

背景對照檢查可執行 `--surface-demo`（加 `--light` 查看淺色）。它以模擬額度在同一原生視窗內展示三種材質，不連接帳戶、不寫偏好；對照使用視窗內混合，實際選單列面板使用視窗後方混合。
