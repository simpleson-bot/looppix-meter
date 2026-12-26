# Looppix Meter · Windows 测试版

右下角托盘 Looppix 图标显示额度状态；点击展开 340 点宽面板。支持 Intel/AMD 64 位（x64）和 Windows ARM64，推荐 Windows 11；Windows 10 的材质和系统支持需单独验证。

## 安装与使用

1. 使用 **`Looppix-Meter-<版本号>-beta-windows-Setup.exe` 通用安装包**。安装程序自动识别 Intel／AMD（x64）或 ARM64，并只安装对应程序；无需选择架构，无需联网下载运行时。不支持 32 位 Windows。
2. 安装到当前用户目录，无需管理员权限。完成后从开始菜单启动。图标可能被 Windows 收进托盘的“显示隐藏图标”。
3. 提前安装并使用 ChatGPT 账号登录 Windows 版 Codex 或 Codex CLI。不需要 API Key，不要求粘贴密码或 Token。
4. 若提示未找到，在设置里选择原生 `codex.exe`。npm 的 `.cmd` 不是可执行文件；工具会尝试在安装目录里找到对应原生 CLI。
5. 网络恢复、唤醒后会重新读取额度。默认每五分钟刷新；面板打开超过一分钟会刷新，手动刷新至少间隔十五秒。

### Antigravity 额度

本机装有 Antigravity 命令行工具（`agy.exe` 1.5.22 及以上）时，面板顶栏下方出现“Codex／Antigravity”切换条，软件会记住上次的选择。Antigravity 页按“Gemini 模型”和“Claude 与 GPT 模型”两组列出 5 小时和每周额度。尚未用过的窗口没有重置时间，显示“尚未开始计时”。重置机会和 Token 分布只属于 Codex。未登录时先在终端运行 `agy login`。可在设置里关闭，或手动选择 `agy.exe`。关闭或未找到时，切换条隐藏。

托盘仍是一个图标，按两个工具中剩余最少的一项判色和显示数字，悬停可看两个工具各自的状态。

### 网络纯净度

点顶栏的盾牌“网络”进入。**只有点“检测”才联网**，两次检测至少间隔 15 秒。Windows 同时访问 `api.anthropic.com`、`claude.ai`、`platform.claude.com`、`anthropic.auth0.com`、`challenges.cloudflare.com`、`chatgpt.com` 的 `/cdn-cgi/trace`，每站最多等 5 秒。取出现次数最多的公网地址作为主出口，并列时按上面的顺序选。IPv4 和 IPv6 分开计数。只把主出口发给 `proxycheck.io` 查询，整轮最多 20 秒。Windows 已停用 ipify.org，Mac 仍用 ipify.org 和原来的五档评分。

从 96 分起，机房扣 14 分，VPN 或代理合计扣 18 分，Tor 扣 35 分，滥用记录扣 24 分，不支持的地区扣 50 分，WARP 开启扣 8 分。两个出口扣 22 分，三个及以上扣 30 分。最后限制在 10–99 分之间。分数越高越干净。

| A+ | A | B | C | D | F |
|---|---|---|---|---|---|
| 90–99 | 80–89 | 68–79 | 52–67 | 35–51 | 10–34 |

地区优先用 proxycheck 的国家代码，缺失时按站点顺序取首个有效地区。当前规则把 CN、HK、MO、RU、BY、KP、IR、SY、CU、VE、AF、CF、SD、SS 列为不支持。WARP 取首个有值的站点，除 `off` 外均算开启。地区和 WARP 未知时各自不扣分。

- 检测时先列出 6 个网站，都显示“等待中”，谁先回来就先显示它的延迟和地区。全部结束后显示“正在查询线路标记”。过程中不打分，也不判断出口是否一致。上次结果会暂时收起，检测被取消后再显示。
- 结果页依次是等级和分数、扣分原因、线路信息，以及 6 个网站各自的延迟和地区，全部直接显示。网站卡右上角写明几个出口一致、几个无响应。能打分但有网站没响应时，扣分原因前会写明“有 N 个网站没响应，结果可能不完整”，分数不变。内容超出屏幕时可以滚动，也可以用方向键、Page Up／Page Down、Home、End。
- 系统已断网时不评分。在线但六站都没有有效出口时显示“出口无响应，请检查网络或节点”，固定 20 分、F，不查询 proxycheck，也不显示线路信息卡。
- proxycheck 查询失败，或机房、VPN、代理、Tor、滥用记录中任一标记缺失时，保留本轮六站结果和原因，显示“无法判断”，不显示分数和等级条。需要密钥、密钥无效或次数用完时，页面上有“去设置填写密钥”按钮。
- 检测结果不保存。出口地址默认遮挡，点旁边的眼睛图标可临时查看。网络变化、睡眠唤醒或检测失败时，保留的旧数据标为“上次结果”并改用灰字，不再显示大号等级和等级条，也不会自动重查。

注意：只通过系统代理切换节点的 VPN 不会触发 Windows 的网络地址变化事件，切换代理后请手动点击重新检测。

结果仅供参考，不代表 AI 平台的判断；用分流规则时，测到的是访问检测网站的线路。国家名用 Windows 自带的中文名称，中国香港、中国澳门、中国台湾、中国大陆用短名，查不到时显示“没查到”。运营商按 proxycheck.io 返回的原文显示，可能是英文。

剩余大于 65% 绿色、35%～65% 黄色、低于 35% 红色，未知／离线／过期灰色。多个额度取剩余最少的一项。Plus／Pro 依据实际返回显示，不硬编码套餐。重置机会只显示次数与到期时间，不会消耗它。

## 界面与设置

设置分为常用、外观、Codex、Antigravity、网络纯净度、软件更新六组。选择程序、恢复自动查找和任务记录目录收在 Codex、Antigravity 各自的“高级”里，平时收起，找不到程序或所选目录没有记录时自动展开。“外观”集中提供四档字号、充足状态色、Token 分布色板、系统／浅色／深色、三种背景及透明度滑块。字号不改变主面板宽度，透明度只影响背景。背景磨砂采用操作系统材质，系统关闭透明或不支持材质时回退实色，无法与 macOS 像素完全相同。

托盘区域与 Mac 菜单栏不同：常显数值绘制在图标内（最多一位小数，省略 % 以适应固定图标槽），悬停可读完整百分比、状态及额度周期。登录时启动默认关闭。

主面板近七天 Token 分布可按项目或具体任务切换；前三项加“其他”覆盖所有用量，点击进入分析。分析可选今天／7天／30天／全部、项目筛选、按任务／按对话。任务名称是本地生成的短标题，悬停或点击查看脱敏指令节选与输入／输出／缓存明细。

统计的是本机已结束任务的输入＋输出 Token（包含缓存输入），**不是 ChatGPT 会员额度实际扣减占比**。进行中的任务待结束后结算。缺失记录标为不完整，不推测丢失用量。

Windows 与 WSL 的登录／历史目录可能不同，本版默认当前 Windows 用户的 CODEX_HOME 或 `.codex`，不会自动读取 WSL 或其他用户的登录凭据。可手选已授权访问的任务记录目录；记录解析兼容性取决于 Codex 本机日志实际格式。

## 退出、更新和卸载

设置最下面的“软件更新”可以查看当前版本、手动检查和关闭自动检查。有新版本时，面板底部“设置”旁边亮一个小圆点，托盘右键菜单多一项“有新版本”，点它们都会打开这一组。只有点“更新并重新打开”才会下载安装。目前更新清单还未发布，需要手动下载。便携版、未登记安装或安装盘不支持文件事务时，有新版本会显示“去网页下载”。

右键托盘图标，或在设置页最底部，点“退出”。手动安装更新前先退出旧版。应用内更新会自动退出和重新打开，替换文件前可以取消。通过 Windows“已安装的应用”卸载。卸载会移除启动项和程序，保留当前用户的设置、统计缓存；不会删除 Codex 或原始历史。便携 ZIP 解压到固定位置后运行 `LooppixMeter.exe`，不要只拖出单个 EXE。

## 验证与发布状态

这是未经 Windows 代码签名的测试版，并非 OpenAI、Google 官方产品。自包含运行时，不要求安装 Node.js 或 .NET。已在一台 Windows 11（x64）电脑上实测安装、升级、启动和额度读取；Windows 10、ARM64、高 DPI 和卸载尚待实机验证。进度见 [PROGRESS.md](../PROGRESS.md)。

## 开发与重新构建

需要 .NET 10 SDK、NSIS 3 和 Python 3（这些仅是构建／测试工具，不是安装用户的前提）。

- Windows：在项目根目录运行 `Windows/Scripts/build.ps1`，遵守本机 PowerShell 脚本策略。
- Mac：运行 `Windows/Scripts/build.sh`；可用 `LOOPPIX_DOTNET` 指定 dotnet 的完整路径。
- 核心检查：`dotnet run --project Windows/LooppixMeter.Checks -c Release`；子进程模拟检查需要 Python 3。
- 离屏界面检查：`dotnet run --project Windows/LooppixMeter.VisualChecks -c Release -- .build/visual-checks`。此检查不连接真实账号、不保存偏好，不代表 Windows 实机通过。
- 离屏检查可拆开并行：先编译，再分别加 `--theme light` 或 `--theme dark`，还可以加 `--size small`、`standard`、`large`、`extraLarge` 只跑一档字号。加 `--purity-shots <目录>` 只导出纯净度各状态的图。加 `--owner .build/owner-preview` 只导出 2 倍清晰度的评审图。
- 更新界面的模拟状态：`dotnet run --project Windows/LooppixMeter.Desktop -c Release -- --preview --update available`，不联网、不保存设置。可选状态见 `MeterApp.cs` 里的 `UpdateScenes`。离屏检查加 `--update-shots <目录>` 只导出这些状态的图。
- 纯净度的模拟结果：`dotnet run --project Windows/LooppixMeter.Desktop -c Release -- --preview --purity two-exits`，点“检测”后会逐个模拟网站返回，再显示结果，不联网。可选状态见 `MeterApp.cs` 里的 `PurityScenes`。
- 包检查：`python3 Windows/Scripts/verify-packages.py`（需要 7-Zip）。
