# Looppix Meter 开发进度

更新于 2026-12-30 · Windows 和 Mac 0.10.0（构建号 24）开发中，Mac 三语版待编译验证

## 现在做到哪里

| 功能 | Windows | Mac |
|---|---|---|
| Codex 额度、重置机会、Token 分布 | 已完成 | 已完成 |
| Antigravity 额度 | 已完成 | 已完成，未实测真实额度 |
| Claude 额度 | 0.9.9 已完成 | 0.9.9 已完成，已用模拟数据检查 |
| Claude 本机 Token 分布 | 0.9.9 已完成 | 0.9.9 已完成，已用模拟数据检查 |
| 预计用完时间、额度提醒 | 0.9.9 已完成，提醒默认开启 | 0.9.9 已完成，已用模拟数据检查 |
| 分享周报 | 0.9.9 已完成：Claude、Codex 或合并统计，预览窗、复制和保存 | 0.9.9 已完成，已用模拟数据检查。和 Windows 共用样例 `weekly-report-cases.json` |
| 网络纯净度 | 六站检测、新版界面、逐站进度和出口城市已完成，未实测真实网络。0.9.9 起打分用新规则 | 六站检测、评分、逐站进度和城市显示已用模拟数据检查，未实测真实网络。0.9.9 已通过与 Windows 共用的新评分样例 |
| 线路对比 | 0.9.9 已完成：网络页底部可展开的对比、改名、删除 | 0.9.9 已完成，已用模拟数据检查 |
| 应用内更新 | 已配置主备公钥，更新清单签名后发布在 `update-channel` | 只提醒，不下载安装。0.9.8 已由项目主人真实安装，联网检查更新正常 |
| 多语言（简／繁／英） | 0.10.0 已完成：面板、设置、托盘、通知、周报、安装程序、隐私与首页 | 0.10.0 代码已写好，待在 Mac 上编译和验证 |

- **Windows**：.NET 10 + Avalonia 12。核心检查 2315 项通过（含 Mac 签名工具和清单隔离检查），离屏检查深浅色分跑各 12522 项通过（各 631 个窗口）。以上使用模拟数据。此前 0.9.7 的安装、升级、启动和额度读取在一台 Windows 11（x64）电脑上实测过。
- **Mac**：SwiftUI + AppKit，Apple 芯片、macOS 14 起。0.9.8（构建号 19）在 Apple 芯片 Mac 上通过核心检查（48 个场景、1375 条断言）、591 项应用模型检查、发布版构建、包内城市译名和布局检查。生成 228 张预览图，含 30 张更新提醒图。
  - 0.9.8 已由项目主人在 Mac 上真实安装，并确认联网检查更新正常。
  - 0.9.9（构建号 23）在 Apple 芯片 Mac 上通过发布版编译、核心检查（68 个场景、3044 条断言）、762 项应用模型检查和 22 项打包脚本模拟检查。使用命令行工具，未运行需要完整 Xcode 的 `swift test`。深浅色各 192 张模拟预览图，包含三工具面板、线路对比和周报。已由项目主人在 Mac 上安装试用，反馈没有问题，但没有逐项记录。核心检查有一次在 Antigravity 模拟测试报 `unavailable`，之后重跑没有再出现，原因未确定，疑似测试时限太紧。
  - 0.9.7（构建号 18）在 Apple 芯片 Mac 上通过核心检查（41 个场景、1073 条断言）、557 项应用模型检查、发布版构建和包内城市译名检查。模拟数据生成 198 张预览图，深浅色四档字号的布局检查通过。实机预览中设置窗口与面板右上角对齐，点返回箭头或按 Esc 均可回到面板。关闭窗口动画并在关闭设置前显示面板后，复测未再采样到两个窗口同时消失的空档。

## 还没验证

- Windows 0.10.0 的多语言安装与卸载向导已通过 NSIS 编译、解包清单和三语 `LangString` 齐全检查，未在真实 Windows 简／繁／英系统语言环境下实机运行安装与卸载。
- Windows 0.9.9 的线路对比没有用真实节点测过，改名时没有用真实的中文输入法试过。
- Windows 0.9.9 的周报没有往微信、QQ、浏览器等软件里实际粘贴过，也没有点过系统的保存窗口。
- Windows 0.9.9 的 Claude 页、用完时间和两组新设置只用虚构数据做过离屏渲染检查。没有在真实窗口里用真实 Claude 额度和真实 Claude Code 记录走完整流程，没有实际点过选择程序和文件夹的系统对话框，没有用读屏软件听过。未登录的真实输出还没有样本。
- Windows 已安装的 0.9.6 从线上清单真实查到了 0.9.7。在线下载、安装并重新打开的完整过程还没有逐项实测记录。没有实机点过托盘的“有新版本”菜单，没有用读屏软件听过圆点和更新组，没有在真实慢速网络下载过。未测试磁盘写满、断电、系统提交文件事务瞬间中止、杀毒软件干预或升级中的系统重启。
- Windows 10、Windows ARM64、高 DPI、读屏软件和卸载的实机测试。
- Windows 0.9.9 的新打分规则只用虚构样例和保存下来的 proxycheck.io 返回离线核对过，没有在真实节点上重新检测。
- Windows 六站检测和 proxycheck 只在一台电脑的一条线路上实测成功过一次，尚未实测各类 VPN 节点、断网恢复和睡眠唤醒。新版界面和检测中的逐站进度只做过离屏渲染检查，没有在真实窗口、小屏幕、高 DPI 和读屏软件下试过。出口城市只用模拟数据检查过，没有核对真实线路的城市准不准。从面板进设置和返回的位置、焦点和切换过程，已在一台 125% 缩放的单屏 Windows 11 上用预览模式实测。150% 缩放、小屏和副屏只核对过位置计算。
- Mac 网络页已在同一套界面代码的 420 点高测试窗口中验证滚轮上下滚动及标题固定。未在真实小屏、副屏上验证，未完整测试键盘导航和读屏。
- Mac 上的真实 Antigravity 额度。真实网络检测、钥匙串读写、断网恢复和睡眠唤醒还没有逐项实测记录。
- Mac 0.9.9 已安装试用，还没有逐项实测记录的有：三个标签的点击切换，真实 Claude 额度和记录，系统通知的权限询问和点击，周报的复制和保存，新设置窗口的外观、返回和旁白，睡眠唤醒，周报关闭后重开，设置里的文件夹失效提示，安装和升级，以及从菜单退出、重复退出和退出后有没有遗留进程。
- Mac 0.9.8 还未逐项验证真实系统代理和重定向、读屏播报及完整键盘焦点顺序。
- Mac 0.9.8 发布版仍有两处异步代码使用锁的警告（Antigravity.swift），切换到 Swift 6 语言模式前需要处理。
- 两个系统的安装包都没有正式代码签名，Mac 版没有公证。

## Windows 开发

### 0.10.0 多语言（构建号 24）

- 新增简体中文、香港繁体中文、英文三套界面与随包文档，词库位于 `Assets/i18n/{zh-Hans,zh-Hant,en}.json`（供 Windows 与后续 Mac 共用），香港繁体地名与国家覆写表位于 `Assets/place-names-zh-Hant.json`（保留 `Assets/place-names.json` 原样不变）。
- 默认跟随系统显示语言（`zh-Hant` / `zh-TW` / `zh-HK` / `zh-MO` → 繁体，其余中文 → 简体，其余全部 → 英文），也可在设置「外观」首行随时切换，立即生效、不重启，不丢失纯净度结果、自定义对比名与当前工具，也不触发网络或额度读取。繁体界面与周报图片优先使用微软正黑体（`Microsoft JhengHei UI`）。
- 去掉了拿中文字符串当逻辑判断的代码；旧索引里的 `"Orca 任务"`、`"补充："`、`"[已隐藏]"` 保留原存储格式，仅在显示时按当前语言翻译。更新说明支持用独立行 `--- 繁體中文 ---` / `--- English ---` 分段并自动回退简体。
- `Windows/Scripts/installer.nsi` 支持按 `GetUserDefaultUILanguage` 自动切换简／繁（香港用词）／英，不弹语言选择框，升级和卸载清理三语卸载快捷方式，随包保留原简体 `使用说明.md` / `隐私说明.md` 并附带 `README.zh-Hant.md` / `README.en.md` / `Privacy.zh-Hant.md` / `Privacy.en.md`、`LICENSE` 与 `TRADEMARKS.md`。
- 0.10.0 起代码改用 MIT 许可证开源（`LICENSE`），名称与 Logo 不在 MIT 授权内（`TRADEMARKS.md`）。
- 核心检查新增 `I18nChecks.cs`（词库一致性、繁体用词黑名单、地名对齐、语言映射、旧设置兼容、固定文化数字日期边界、更新说明分段、三语逻辑一致性、Win32 托盘与通知字符上限及源码中文字面量扫描）；`VisualChecks` 新增 `--lang zh-Hans|zh-Hant|en` 与实时切换语言交互检查。项目主人已在实机试用第 2 步构建，反馈正常。

### 0.9.9 额度底层（构建号 23）

- Claude 本机用量按日期和项目统计，口径见[用量分析](Docs/用量分析.md)。`MeterController.ClaudeUsage` 提供后台状态和汇总结果，`ClaudeUsageGap` 给出没有数字时的原因，面板和用量分析共用。界面上的“含缓存”两个工具都按缓存读取 ÷ 总量算，取 `ClaudeTokens.CachedShare`，不是 `CacheReadShare`。虚构数据覆盖目录联接、文件增删、占用与替换、跨文件去重、缓存损坏、切换目录和休眠取消。另用独立临时程序只读验证过本机全量与增量扫描。当前 Windows 权限无法创建符号链接，未实测这类链接。
- Claude 只取 `/usage` 的当前会话和分组周额度。未登录暂按英文明确错误开头判断，其余格式异常显示“暂时读不到”。报告了对话轮次或费用时暂停自动读取，输出里前面有提示行或别的 JSON 对象也能认出来，嵌套字段不算。假程序和共享样例覆盖解析、费用保护、超时和进程树退出。真机用 `ClaudeClient` 读到了 5 小时和每周两项额度。
- 面板标签、托盘文字和设置分组按 Claude、Antigravity、Codex 排列。没点过标签时默认 Codex 页，找不到 Codex 才换成第一个能用的，规则在 `Core/FirstTool.cs`，选择和“没找到”的判断在 `Desktop/ToolChoice.cs`。`ToolChosen` 记录用户是否点过标签，自动选择不保存。旧设置里存的 `codex` 分不清是默认还是点过，按没点过处理。剩余相同时，托盘图标依次取 Codex、Claude、Antigravity，与显示顺序无关。标签数量随可用工具变化，各页同高。只有在 Claude 页手动刷新并读到额度才会解除 Claude 暂停，打开面板、自动选页和未登录时的重读都不会。预估和通知共用 `QuotaNotice.RunsOut`：不足 60 分钟写分钟，之后取整到半小时。两组新设置在 `Windows/LooppixMeter.Desktop/QuotaSettings.cs`。关闭第一项提醒会同时关闭恢复提醒。
- 用 `--preview --claude <状态>` 和 `--estimate <分钟>` 预览，状态名见 `MeterApp.cs` 的 `ClaudeScenes`。`--claude-shots <目录>` 导出深浅色检查图。`--usage <场景>` 换 Claude 记录的虚构场景，见 `ClaudeUseScenes`。`--usage-shots <目录>` 导出 Token 分布、用量分析和周报的图。`--scene-shots <目录> --only 场景[:字号[:高度]],…` 导出任意检查场景，适合看矮屏和出错状态。都不启动命令行程序，不发通知。
- 周报图片由 `Windows/LooppixMeter.Desktop/WeeklyCard.cs` 画成 1080 × 1350 的位图，预览窗显示的和导出的是同一张。统计在 `Core/WeeklyReport.cs`，直接读 Claude 的按日用量和 Codex 的已结束任务，两份记录合并后再算总量、每天用量和占比。Claude 没有任务，`TaskCount` 为空，图上不写这一项。“比上周”要求选中的每个工具都有更早的记录。Claude 只有日期，记录必须早于前一周的第一天才算完整。导出时只保留 PNG 必需的数据块。
- 剪贴板由 `ImageClipboard.cs` 直接写入 PNG 和 CF_DIB。没用 Avalonia 自带的写法，因为它的 [CF_DIB 是自上而下存放的](https://github.com/AvaloniaUI/Avalonia/blob/12.1.4/src/Windows/Avalonia.Win32/OleDataObjectHelper.cs)，有些软件读不了。`--test-clipboard` 在单独的窗口站里写入并读回，不碰用户的剪贴板。
- 线路对比在 `PurityCompare.cs`，排在免责说明之前，默认收起。展开状态只在内存里（`MeterController.CompareOpen`），不写入设置。改名时面板暂不重建，免得丢掉正在输入的字和没选完的拼音；检测进度照常在原处更新，改完再补上刷新。
- ↻ 和“我已登录，重新读取”共用 15 秒冷却，倒计时只改这两个按钮，不重建面板。这两个按钮和 Ctrl+R 只读面板上实际画出来的工具，点击时页面已换就不读取，只刷新面板。预览用 `MeterController.DemoWait` 模拟秒数。
- 用量分析换时间范围时保留项目。记录目录变了，或项目在全部记录里都不存在时，回到“全部项目”。只要有文件暂时读不到，就不判断项目已不存在。所选时间里没有用量的项目排在“全部项目”正下方。整页只取一次 `ClaudeUsage`，再传给 `ClaudeUsageGap`。
- Orca 派出的任务，标题取 `=== TASK ===` 之后的正文，规则在 `Core/OrcaTask.cs`。改了记录的解析方式，要把 `UsageIndex` 里的 `Version` 加一，旧索引才会重读。真实记录只核对过数量，没有把正文写进测试。
- 面板和用量分析每次刷新都会重建控件，键盘焦点按控件的 AutomationId 找回，新按钮要给固定的编号。时间范围列表打开时，用量分析先不刷新，关上再补。
- 设置窗口没有系统标题栏，和面板共用 `Ui.Frame` 的边框圆角，任务栏按钮保留。
- 三个工具共用内存采样和提醒。重置时间前后抖动 2 分钟内且新时间还没到时沿用原周期，以本周期第一次的时间为准，较低点回升至少 10 个百分点视为明显恢复。低额度和恢复提醒默认开启，保留已保存的关闭选择，启动后首次读数只作基线。5 小时窗口在近半小时有至少 3 次读数、跨度至少 15 分钟、净消耗至少 3 个百分点时才预估。
- 使用 [Shell_NotifyIconW](https://learn.microsoft.com/en-us/windows/win32/api/shellapi/nf-shellapi-shell_notifyiconw) 的 NIM_MODIFY 和 [NIIF_NOSOUND](https://learn.microsoft.com/en-us/windows/win32/api/shellapi/ns-shellapi-notifyicondataw)，复用现有托盘图标。相比需要处理 [AUMID 和开始菜单快捷方式的传统桌面 Toast](https://learn.microsoft.com/en-us/windows/win32/shell/enable-desktop-toast-with-appusermodelid)，安装版和便携版都无需新增身份注册、快捷方式、依赖或更换目标框架。通过 [SetWindowSubclass](https://learn.microsoft.com/en-us/windows/win32/api/commctrl/nf-commctrl-setwindowsubclass) 接收点击。依赖 [Avalonia 12.1.4 的内部托盘实现](https://github.com/AvaloniaUI/Avalonia/blob/12.1.4/src/Windows/Avalonia.Win32/TrayIconImpl.cs)，升级时须重新验证。获取失败时跳过通知。
- 独立预览测试进程发出 3 条标有“测试”的通知，系统均返回成功并收到 NIN_BALLOONSHOW。没有确认屏幕显示、听感或真实点击，未改系统设置。通过 `LooppixMeter.VisualChecks --simulate-balloon-click` 注入点击消息后确实打开预览面板，此检查不发送通知。安装版与便携版的实机验收待做。

### 网络纯净度与开发检查

纯净度只在点“检测”后并发访问 `api.anthropic.com`、`claude.ai`、`platform.claude.com`、`anthropic.auth0.com`、`challenges.cloudflare.com`、`chatgpt.com`，再向 `proxycheck.io` 查询主出口。两端都已停用 ipify.org，改为从 96 分起扣，支持 IPv4 和 IPv6。0.9.7 起在“出口地区”显示城市。城市和州省的中文名在 `Assets/place-names.json`，按国家代码和英文名查找、忽略大小写，两端共用一份：Windows 嵌入程序，Mac 由 `Scripts/build.sh` 放进应用包。Mac 找不到文件时显示英文原名。详见 [Windows 说明](Windows/README.md#网络纯净度)。

0.9.9 改用新的打分规则，两个系统相同。**0.9.8 及更早版本是旧规则，分数不能直接比**。分数是参考值，不代表 AI 平台的判断。

- 机房扣 24，VPN 或代理扣 32，新增最近攻击记录扣 8，其余扣分不变。Tor 最高 20，没法确认是家庭宽带最高 88，有网站没响应最高 89。
- 机房除了看 proxycheck 的标记和类型，还用自带名单 `Windows/Assets/hosting-asns.bin` 补认，例如 proxycheck 没认出的 Hetzner 新加坡（AS215859）。proxycheck 说是家庭或手机网络且没标机房时不用名单。名单有 12538 个编号，约 12 KB，取自 ipverse/as-metadata 的提交 `506aa4a`（2026-12-27，CC0 1.0）。带 SHA-256 校验，读不到就当作没有。用 `Windows/Scripts/update-hosting-asns.py` 更新。
- `Tests/MeterCoreTests/Fixtures/review-rules.json` 是跨周期提醒、重置时间小幅后移（`drift`）、周报可比性和项目名隐私的共用样例，两边检查都读取，Mac 端已通过。
- 0.9.9 两边统一用词：家庭宽带、机房线路、其他线路、已结束、还在进行、额度充足时的颜色。
- 打分样例在 `Tests/MeterCoreTests/Fixtures/purity-score-cases.json`，两边检查都读它。`purity-cases.json` 里的 `windowsScore` 是 0.9.8 及以前旧规则的分数。

准备 .NET 10 SDK 和 Python 3。在仓库根目录运行，最后一条启动模拟界面，不连接账号：

```powershell
dotnet run --project Windows/LooppixMeter.Checks -c Release
dotnet run --project Windows/LooppixMeter.VisualChecks -c Release -- .build/visual-checks
dotnet run --project Windows/LooppixMeter.Desktop -c Release -- --preview
```

打包另需 NSIS 3 和 7-Zip：

```powershell
.\Windows\Scripts\build.ps1
python Windows/Scripts/verify-packages.py
```

### Windows 更新底层

- 版本与构建号只改 `Windows/Directory.Build.props`。发布时逐次增加构建号。只接受验签通过且构建号严格更高的 beta 版本。已配置两把不同的 P-256 正式公钥，默认自动检查。清单尚未发布时，模拟 HTTP 404 已验证自动检查不显示圆点或错误，手动检查提示“暂时找不到更新信息，请稍后再试。”配置位置在 `Windows/LooppixMeter.Core/UpdateManifest.cs`，包括有序地址列表、域名限制和公钥。2026-12-27 对本仓库现有预发布安装包发起匿名 HEAD，实测从 `github.com` 经 302 到 `release-assets.githubusercontent.com`。自动化检查使用内存中的假 HTTP 服务和临时密钥，不需要 GitHub。
- 本次复查本地单架构安装包，此前也检查过通用安装包。解包比对均通过，每个架构核对 246 个文件、处理器类型、嵌入的应用清单与便携 ZIP。此前用两包生成过测试草稿，签名和自检使用内存临时密钥。正式公钥已通过格式、曲线及两把公钥互不相同的检查。
- 界面在 `Windows/LooppixMeter.Desktop/UpdateSection.cs`（设置页“软件更新”一组），托盘菜单和面板圆点只看 `ShouldNotify`。只有用户点“更新并重新打开”或安装失败后的“重试”才调用 `InstallAsync()`。设置窗口关闭时解除订阅，下载继续。主面板不写版本文字。点带圆点的“设置”会直接定位到更新组。
- 下载连续 30 秒没有收到数据才算超时，总上限 60 分钟。启动后清理上次留下的 `.exe` 和 `.part`，只删自己命名格式的文件。
- 用 `--preview --update available` 可预览新版本提示。预览和离屏检查显式使用空公钥，不发更新请求、不写正式设置。正式更新服务拒绝模拟状态。
- 有新版时和开始下载前分别检查卸载登记、安装目录的 `meter-files.json` 和安装卷的文件事务支持。便携版、未登记安装或不支持时，说明原因，只提供“去网页下载”。可用 `--preview --update portable` 预览。
- 单架构 NSIS 包在临时目录解压，文件之间检查取消。新进程在原安装卷复制、刷盘，复制期间检查取消和父进程存活。取消、退出、断网和休眠共用取消路径，安装程序退出后才允许重试。旧版只发出取消或放行中的一个信号。放行后停止接受取消，等待旧进程退出最多 15 秒。
- 应用内更新在同一笔 [Windows 文件事务](https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-movefiletransactedw)内切换文件并复核哈希，最后处理 Core、主程序和文件清单。文件名比较忽略大小写。旧版独有的文件只在内容与旧清单一致时移到备份，修改过的保留。提交前中断由系统取消整笔操作，无需登记登录恢复项或之后再执行下载包。若新版未在 30 秒内确认启动，另开一笔事务还原旧文件并重启。下次启动成功后清理安装目录中 `.meter-<32 位十六进制>` 内本程序命名的备份和暂存文件，跳过链接与未知文件。
- [微软已不建议新项目依赖 TxF](https://learn.microsoft.com/windows/win32/fileio/deprecation-of-txf)，未来可能不再支持。这里使用它是为了避免半新半旧的文件和登录时运行可替换的安装包。事务失败时不改用逐文件覆盖。需要临时目录和安装卷均有额外空间，磁盘损坏或持续锁定可能阻止回退。卸载登记的版本号单独写入，中断时可能滞后。手动安装仍沿用原向导和覆盖方式。
- Windows x64 上运行 `python Windows/Scripts/test-update.py`，五组并行场景使用独立的真实 NSIS 测试包、最小程序、注册表、模拟启动项、快捷方式、互斥量、设置与含空格中文目录。验证取消后立即重试、解压及许可前后取消、父进程被杀、超时、复制失败、暂存文件篡改、文件占用、启动失败回退、删后加回、大小写变更、保留用户修改、跳过目录链接和清理临时目录。仅在测试副本注入强制退出，分别在部分文件已移入、主程序或清单刚移走时终止替换，原版文件一致且能启动。反向回退中终止时保留完整新版。未在已安装的正式程序上执行，未实测断电或重启。

发布前在仓库外保管两把 P-256 私钥。客户端已在 primary 和 backup 中内置对应的 Base64 DER SubjectPublicKeyInfo 公钥。清单是单个 UTF-8 JSON（最多 64 KiB），含 keyId、Base64 原始载荷和 Base64 签名（ECDSA SHA-256，P1363 固定 64 字节）。签名命令用已配置的公钥重新验签并检查版本，拒绝覆盖文件。下面的参数由维护者提供，说明文件为纯文本，私钥文件为 PEM。先核对草稿和安装包，签名后只发布安装包和最终信封，清单放在固定的 update-channel 发布附件下。

```powershell
python Windows/Scripts/package.py --single-arch
python Windows/Scripts/verify-packages.py --single-arch
dotnet run --project Windows/LooppixMeter.Sign -c Release -- draft $tag $notes $x64Setup $arm64Setup draft.json
dotnet run --project Windows/LooppixMeter.Sign -c Release -- sign draft.json primary $externalPrivateKey update-v1.json
```

## Mac 开发

### 0.10.0 三语界面（构建号 24）

- 在“设置 → 外观”首行选择跟随系统、简体中文、繁體中文（香港用语）或 English。面板、窗口、菜单、通知、周报和旁白使用共享词库。检测结果、线路自定义名和旧用量索引保留，更新说明只在显示时按语言分段。
- Windows 上核对了每种语言的 987 个键、887 处 Swift 调用及占位符。模拟打包检查 29 项通过，Windows 核心检查 2474 项通过，符号链接因权限跳过。此版本仍待 Mac 编译、运行核心和应用检查、导出预览与实机验收。下文 0.9.9 的实测结果只适用于当时的版本。
- 先运行 `python3 Tests/check-mac-i18n.py`，再按下方步骤测试和构建。构建后用 `python3 Scripts/check-language-previews.py` 导出三语预览并逐种跑原有布局检查。也可加 `--lang en` 只看英文。预览用虚构数据，正式设置不变。系统选择框的系统按钮跟随系统语言。

### 0.9.9 界面（构建号 23）

- 正式启动用 `MeterModel(live: true)`。不写 `live` 时，模型不会启动真实的 Claude Code、不读记录、不发通知，预览和检查都靠这一点。
- 标签、自动选择和“没找到”的判断在 `ToolChoice.swift`。↻、⌘R 和“我已登录，重新读取”都调用 `refreshTool(_:)`，并带上按钮画出来时的工具。页面已换就不读取，只重画面板。
- 通知只经过 `QuotaNotices.swift` 的 `QuotaNotifier`，周报的复制和保存只经过 `WeeklyWindow.swift` 的 `WeeklyOutlet`。检查里换成假的。
- 周报图片由 `WeeklyCard.swift` 用 `ImageRenderer` 画成 1080 × 1350，导出时只保留 PNG 必需的数据块。
- 退出时先返回 `.terminateLater`，在后台等 Codex、Antigravity、Claude、暂停状态写盘和记录索引收尾，最多 4 秒。正常完成和超时都走 `ExitWait.Reply`，只回复一次。主线程被卡死、程序主动脱离进程组时，仍可能超时或有残留。
- 三个工具都由 `QuotaProcess.spawnGroup` 放进独立进程组启动，只由读取它的线程结束和回收。Claude 的暂停状态先在内存生效，再由后台写盘，失败后定时重试。
- 启动选项由 `LaunchMode.swift` 判断：预览、读取真实数据的 `--check` 和 `--check-usage`、正式启动。预览和读取真实数据混用、单独的 `--scene` 都会拒绝。
- 网络变化只经过 `NetworkSource.swift`。只有正式启动才监听系统网络，检查里换成假的。预览的用量分析不带正式索引位置。
- 周报窗口关闭、关闭 Claude 或换文件夹时，由 `WeeklyShareModel` 清掉记录和图片。
- 判断两个项目文件夹是否相同，只用 `ClaudeUsageSummary.sameProject`。
- 名称、运营商和地区里的 IP 地址由 `PurityText` 在截短前去掉。Mac 会去掉所有有效地址，Windows 只去掉本次查到的出口，所以 `1.2.3.4` 这样的四段版本号在 Mac 上也会被去掉。
- `/Volumes/…/Users/某人` 显示为“用户目录”只在 Mac 有，检查写在 `ReviewTests.swift`，没有放进两端共用样例。
- 设置页打开时在后台检查一次 Claude 文件夹。用户选择程序或文件夹时的那一次检查仍在主线程。
- 预览画面在 `DemoSamples.swift`（`PanelScene`、`CompareScene`、`WeeklyScene`）和 `PreviewScenes.swift`（`SettingsScene`、`AnalysisScene`）。对应的检查在 `Tests/PanelChecks.swift`，由 `run-app-tests.py` 和 `AppChecks.swift` 一起编译。这些文件会合并成一个，顶层名字不能重复。
- 机房名单和它的 CC0 说明由 `build.sh` 从 `Windows/Assets` 复制进应用包，`--check-resources` 核对数量 12538。`build.sh` 在签名前执行 `strip -S`，程序里若还有本机用户文件夹路径，或检查本身读不了文件，就停止。
- `build.sh` 在新的暂存目录组装 App，完成后才换掉 `dist` 里的旧版，并把所用提交写进 `dist/build-commit.txt`。`package.sh` 要求没有未提交改动，且 App 由当前提交构建，核对版本、构建号、架构和签名后，用 `git archive` 生成源码包。共用判断在 `release-guards.sh`，最后由 `finish-package.py` 核对资源和源码包，并写出三个文件的摘要。

### 新版本提醒

Mac 只读取独立的 `update-mac-v1.json`，与 Windows 共用两把公钥。验签通过且构建号更高时提供本仓库发布页，供用户点击后用浏览器打开。没有下载安装包、安装或替换文件的逻辑。发布标签限一段英文字母、数字、点、下划线、连字符或波浪号，排除单点及连续两个点。签名前需再次指定预期版本和构建号。示例中的版本是测试值。

```powershell
dotnet run --project Windows/LooppixMeter.Sign -c Release -- draft-mac mac-v1.2.3 $notes 1.2.3 42 draft-mac.json
dotnet run --project Windows/LooppixMeter.Sign -c Release -- sign-mac draft-mac.json primary $externalPrivateKey 1.2.3 42 update-mac-v1.json
```

Windows 上用仓库外的一次性测试密钥及临时公钥配置跑过两条命令。固定样例在 `Tests/MeterCoreTests/Fixtures/update-mac-cases.json`，只含测试公钥和四份信封。Swift 新增的 7 个场景已在 Mac 上通过，包括固定样例验签、重定向规则、模拟请求取消和提醒状态变化。

实机预览中，圆点出现和消失时面板均为 340 × 572 点。关闭后再次点击“有新版本 1.2.3…”仍定位到“软件更新”。“去下载”用 Safari 打开仓库发布列表。“以后再说”收起说明并保留圆点，“跳过这个版本”清除圆点和菜单项。长说明能单独滚动到第 24 条。以上是 0.9.8 的结果。0.9.9 起箭头和 Esc 都回到面板。

界面在 `Sources/LooppixMeter/UpdateSection.swift`，`MeterModel` 长期持有服务，并把启动、网络变化、睡眠、唤醒和退出转给它，沿用原有的网络监听。圆点和菜单项只看 `updateNotice`。圆点叠在“设置”菜单上，不放进菜单的 label，因为 borderlessButton 样式会丢掉里面的自定义视图。“去下载”只打开服务给出的发布页。预览没有这个地址，改为打开仓库的发布列表。

`--preview green --update available` 加 `--show` 看面板圆点，加 `--show-settings` 看更新组，其他状态见 [README](README.md#开发)。`--render-previews` 会另外生成深浅色的 `update-*` 图，更新组按完整高度绘制。`check-preview-layout.py` 会比较带圆点和不带圆点的面板尺寸。发布新版时同时改 `Scripts/build.sh`、`Scripts/package.sh`、`MeterVersion.name` 的备用值、`CodexRPC` 和 `PurityClient.userAgent` 里的版本号。

### 构建与检查

准备 Swift 5.9 或更高版本、Apple Command Line Tools 或 Xcode、Python 3：

```sh
python3 Scripts/run-tests.py
python3 Scripts/run-app-tests.py
python3 Tests/check-release-scripts.py
./Scripts/build.sh
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --render-previews "$PWD/.build/previews"
python3 Scripts/check-preview-layout.py .build/previews
open "dist/Looppix Meter.app" --args --preview green --show
```
