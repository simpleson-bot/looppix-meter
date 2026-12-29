简体中文 | [繁體中文](README.zh-Hant.md) | [English](README.en.md)

# Looppix Meter

**AI 额度还剩多少，看一眼就知道。**

Looppix Meter 是一款桌面小工具，常驻 Windows 右下角托盘或 Mac 菜单栏。不用打开网页，就能看到 Claude、Antigravity 和 Codex 的剩余额度，还能随手检查当前网络的纯净度。Windows 0.10.0 起支持简体中文、繁體中文和 English，Mac 版多语言随下一版提供。

> 可下载：Windows 和 Mac 0.9.9 测试版 · Looppix Studio 出品 · 非 OpenAI、Anthropic、Google 官方产品

<img src="Design/readme/demo.gif" width="900" alt="演示：点托盘图标打开面板，切换 Claude、Antigravity 和 Codex 查看剩余额度，检测网络纯净度，生成一周用量图片">

| Claude 额度 | Antigravity 额度 | Codex 额度 | 网络纯净度 |
|:---:|:---:|:---:|:---:|
| <img src="Design/readme/claude.png" width="200" alt="Claude 额度页：剩余 38%，提示约 40 分钟后用完，下面是 Token 分布"> | <img src="Design/readme/antigravity.png" width="200" alt="Antigravity 额度页：最低剩余 46%，按模型分组列出 5 小时和每周额度"> | <img src="Design/readme/codex.png" width="200" alt="Codex 额度页：剩余 72%，列出 5 小时和每周额度、重置机会和 Token 分布"> | <img src="Design/readme/purity.png" width="200" alt="网络纯净度页：A+，96 分，没有发现问题，家庭宽带，出口在日本东京，6 个 AI 网站出口一致"> |

<sub>动图和截图来自 Windows 版，全部是模拟数据。0.9.9 起两边的内容和打分规则相同。</sub>

## 能做什么

- **看剩余额度**：绿、黄、红三色提醒，列出 5 小时、每周等额度和重置时间。
- **看 Token 用在哪里**：按项目或任务统计本机 Codex 的 Token 分布。0.9.9 起也能按项目和日期看本机 Claude Code 的 Token。
- **分享周报**（0.9.9 起）：把近 7 天的 Claude、Codex 用量合成一张图，也可以只看其中一个，复制或保存后自己发。项目名默认隐藏。
- **查网络纯净度**：比较六个站点的出口，从 96 分起扣，分为 A+、A、B、C、D、F 六档，出口地区显示国家和城市，城市只供参考。分数越高越干净，是参考值，不代表 AI 平台的判断。0.9.9 起用新的打分规则（机房和 VPN 扣得更多，没法确认是家庭宽带时最高 88 分），两个系统相同，和更早版本的分数不能直接比。0.9.9 还能把最近 5 条线路放在一起对比。
- **新版本提醒**：自动检查新版本，有新版本时在“设置”旁显示小圆点。Windows 点了才下载安装，Mac 点了用浏览器打开下载页。
- **按自己的习惯显示**：深浅色、四档字号、配色和背景透明度都能调。Windows 0.10.0 起还可在设置里切换简体中文、繁體中文与 English，无需重启；Mac 版随下一版提供。

## 支持情况

| 功能 | Windows | Mac |
|---|:---:|:---:|
| Codex 额度与 Token 分布 | ✓ | ✓ |
| Antigravity 额度 | ✓ | ✓ 未实测真实额度 |
| Claude 额度 | ✓ | ✓ |
| Claude 本机 Token 分布 | ✓ | ✓ |
| 预计用完时间、额度提醒 | ✓ 提醒默认开启 | ✓ 提醒默认开启 |
| 分享周报 | ✓ | ✓ |
| 网络纯净度 | ✓ | ✓ 未实测真实网络 |
| 线路对比 | ✓ | ✓ |
| 软件内更新 | ✓ | 只提醒，不下载安装。0.9.8 已真实安装，联网检查更新正常 |
| 多语言界面（简／繁／英） | ✓ 0.10.0 起 | 随下一版提供 |
| 可下载的安装包 | ✓ 测试版 | 测试版，从 0.9.8 起提供 |

Windows 版推荐 Windows 11。Windows 10 和 ARM64 还没有实机测试。Mac 版的 Antigravity 额度只用模拟数据检查过，还没有在装了 Antigravity 的 Mac 上试过。

## 下载

到 [Releases](https://github.com/simpleson-bot/looppix-meter/releases) 下载。

- **Windows**：下载以 `Setup.exe` 结尾的文件，双击安装，不需要管理员权限。安装包还没有代码签名，Windows 可能弹出安全提示，处理方法见 [参与说明](CONTRIBUTING.md)。
- **Mac**（Apple 芯片，macOS 14 及以上）：下载以 `arm64.dmg` 结尾的文件，安装和第一次打开的方法见 [Mac 版说明](#mac-版说明)。

使用前，请先在自己的电脑上登录 Codex 或 Antigravity。0.9.9 起也支持 Claude Code。

## 隐私

- 不读取密码和登录凭据，不上传对话。额度通过本机已登录的 Codex 和 Antigravity 命令行程序读取。
- 0.9.9 起会运行本机 Claude Code 的 `/usage` 命令读取 Claude 额度，不读登录信息。实际计费由 Claude Code 决定，无法保证每次查询都不消耗额度。报告对话轮次或费用时会暂停自动读取。
- Token 统计只在本机处理。
- 0.9.9 的周报图片在本机生成，软件不会上传，发给谁由你决定。
- 启动后和每天各检查一次新版本，会访问 GitHub，可以关闭。GitHub 能看到你的 IP 地址，请求不带账号或设备标识。
- 网络纯净度只在你点“检测”时联网，结果不保存，线路对比也只留到退出软件。软件同时访问 `api.anthropic.com`、`claude.ai`、`platform.claude.com`、`anthropic.auth0.com`、`challenges.cloudflare.com`、`chatgpt.com`，把最常出现的公网 IPv4 或 IPv6 发给 `proxycheck.io`。六站都没有有效出口时跳过查询。两端都已停用 ipify.org。0.9.9 还用自带的机房网络编号名单在本机核对，不联网，也不多发信息。名单来自 [ipverse/as-metadata](https://github.com/ipverse/as-metadata)（CC0 1.0）。

完整说明：[Windows](Windows/Docs/隐私说明.md) · [Mac](Docs/隐私说明.md)

## 权利说明

© 2026 Looppix Studio，保留所有权利。代码公开供查看和参与改进，**目前没有采用开源许可证**。你可以下载安装包使用；未经书面同意，不得把代码、Logo 或界面用于其他产品、重新发布或出售。GitHub 服务条款允许的查看和 Fork 不受影响。第三方组件按各自的许可证使用，见 [Windows/Assets/Notices](Windows/Assets/Notices)。

## 更多文档

- [参与说明](CONTRIBUTING.md)：安装、反馈问题、提交 PR
- [用量分析口径](Docs/用量分析.md)
- [Windows 使用与构建说明](Windows/README.md)
- [开发进度](PROGRESS.md)和[协作规则](AGENTS.md)
- Mac 版使用与开发说明见下文

---

# Mac 版说明

> 可下载的是 0.9.9 测试版，适用于 Apple 芯片。

## 立即使用

1. 到 [Releases](https://github.com/simpleson-bot/looppix-meter/releases) 下载以 `arm64.dmg` 结尾的文件，打开后把 Looppix Meter 拖进“应用程序”。更新时先退出正在运行的 Looppix Meter，再拖进去替换。也可以按下面的“开发”一节自行构建。
1. 第一次打开会被 Mac 拦住，因为测试版还没有经过 Apple 公证。先双击一次，关掉提示，再到“系统设置 → 隐私与安全性”，在页面下方找到 Looppix Meter，点“仍要打开”。以后更新可能要再做一次。
1. 在顶部菜单栏找到 Looppix 图形，点击查看额度。
1. 如果显示未登录，请先在 Codex 使用 ChatGPT 账号登录，再点击刷新。

当前支持 Apple 芯片、macOS 14 及以上。需要已经安装并登录的 Codex。软件自动复用本机登录，不需要 API Key。0.9.3 会优先识别正在运行及系统登记的 Codex，并兼容 Codex/ChatGPT 的新旧内置命令布局、用户应用目录和常见 CLI 安装目录。如果仍提示未找到，可在设置里 Codex 一组的“高级”中直接选中 Codex.app（0.9.8 在“设置”菜单里），无需进入应用内部查找命令。

剩余大于 65% 为绿色，35%～65% 为黄色，低于 35% 为红色。多个额度取最少的一项；无法获取、断网、过期时显示灰色。百分比是 OpenAI 额度窗口的剩余比例，不是余额或剩余请求数。

启动时读取，每五分钟刷新；展开面板时数据超过一分钟会刷新，手动刷新最短间隔十五秒。设置支持登录时启动、菜单栏百分比、字体大小（小／标准／大／更大）和外观。字体大小会记住；调节字体时，面板宽高、行高、区块间隔与字距设置保持不变。主百分比在既有大字基础上温和放大，其他文字按所选档位放大。默认不登录时启动。

面板底部显示加大加粗的重置次数，单位“次”保持较小，便于快速辨认。面板仅显示“重置机会 · N 次”，悬停或点击可查看已知到期时间，写明只能查看，不提供消耗重置机会的操作。次数和到期信息未返回时显示“暂未提供”，不会按 0 次处理。Plus／Pro 按实际返回的额度周期显示，无需手动切换套餐。

这是测试版，只有本地临时签名，**尚未完成 Developer ID 签名与 Apple 公证**。只从本仓库的 Releases 下载，并且只对 Looppix Meter 点“仍要打开”，不要关闭整台 Mac 的 Gatekeeper。

“设置 → 外观设置”集中提供文字大小、额度充足时的颜色、Token 分布配色、背景与透明度和深浅模式，第一层保留菜单栏百分比和登录时启动。0.9.9 起设置窗口里也有这些选项，Codex 路径移到了那里。

设置还可选择“额度充足时的颜色”：Looppix 绿、海蓝、青色、紫色或系统调色器自选。状态色只按深浅模式调整可读性，切换背景或拖动透明度不会改变它；菜单栏同步采用所选颜色。背景支持纯色、半透明、透明磨砂，默认透明磨砂。纯色完全不透，半透明只透出轮廓、不叠加模糊，磨砂使用系统原生模糊，0.9.3 减轻了灰白遮罩、高光和材质浓度；macOS 开启“减少透明度”时自动使用纯色。

“设置 → 外观设置 → 背景与透明度…”是统一入口：在同一个调节区选择纯色、半透明或透明磨砂，再调节 0～100% 透明度。纯色时滑块禁用；半透明和磨砂共用同一滑块，向右更通透，默认 80%。100% 仍保留轻磨砂，不等于完全取消模糊。调节区直接放在主窗口内，支持鼠标拖动、方向键、加减按钮、恢复默认、Esc 和点击空白处关闭。背景和透明度保存在本机，重启后保留，主面板大小不变。

## 0.9.9 新增内容

已在 Apple 芯片 Mac 上用模拟数据检查，并在一台 Mac 上安装试用。功能和文字与 Windows 0.9.9 一致，规则写在 [Windows 说明](Windows/README.md)里，这里只写 Mac 不同的地方。

- **三个工具**：标签、菜单栏文字和设置都按 Claude、Antigravity、Codex 排列，没找到的不占标签。找不到 Codex 时先显示第一个能用的，这种自动选择不保存。
- **Claude**：找不到时，在设置里 Claude 一组的“高级”中选择 `claude` 程序，或 Claude Code 配置文件夹（`.claude`）。请选命令行程序，不要选 Claude 桌面版。
- **额度提醒**：用 Mac 的系统通知，不出声，默认开启。第一次真要提醒时，系统才会问你是否允许。拒绝后，设置里会说明并提供“打开系统通知设置”。点通知会打开面板里对应的工具。
- **分享周报**：从面板底部“设置”菜单或用量分析窗口打开。复制后可直接粘贴，保存为 PNG。
- **设置窗口**：左上角箭头和 Esc 都回到面板，点到别处不会消失。
- **退出**：先让自己启动的程序结束，最多等约 4 秒，到时间就直接退出。
- **分享周报关闭后**：读到的记录和图片马上清空，重新打开时先隐藏项目名。关闭 Claude 或换配置文件夹也会清空。
- **路径显示**：设置、悬停提示和旁白里，用户文件夹写成 `~`。

## Antigravity 额度与网络纯净度

- **Antigravity 额度**：需要已登录的 `agy` 命令行程序，1.5.22 或更高版本。找到后，面板顶部会出现切换栏。可以在设置里关闭读取，或手动选择 `agy` 的位置。
- **网络纯净度**：点面板右上角的“网络”，再点“检测”。只有这时才联网：访问 6 个 AI 相关网站，再把出口地址发给 proxycheck.io 查询，检测中逐个显示进度。离开页面或收起面板时检测继续，睡眠、断网、换网、改密钥或退出会停止。出口地址默认只显示前两段，点眼睛图标才显示完整地址。proxycheck.io 密钥可以不填，填写后存放在这台 Mac 的钥匙串。
- **返回面板**：从面板打开这个设置窗口时，它会出现在面板的位置，点左上角的返回箭头或按 Esc 回到原来的页面，已有结果保留。窗口的关闭按钮只关闭。

## 新版本提醒

0.9.8 加入。0.9.8 已在一台 Mac 上真实安装，联网检查更新正常。

- 启动约 30 秒后检查一次，之后每天一次。有新版本时，面板底部的“设置”旁多一个小圆点，菜单里多一项“有新版本 X…”。不弹窗，不发系统通知，菜单栏图标不变。
- 在设置窗口的“软件更新”里可以关掉自动检查、手动检查、看更新说明。“以后再说”只是收起，圆点保留；“跳过这个版本”后不再提醒这一版。
- 软件不下载也不安装。点“去下载”才用浏览器打开这一版的发布页，装之前先退出 Looppix Meter。
- 自动检查失败时不提示，手动检查失败会说明原因。

## 项目与任务用量分析

主面板直接显示“Token 分布”卡片，默认按项目汇总，可切换到任务。分段条下方使用两列标签，默认采用四档深浅绿色，分段条与色标对应，百分比文字自动适配对比度。分布小卡片使用稳定底色，外层仍保留所选背景材质；分布横条与额度横条统一为 3 点粗细，面板比 0.9.1 再缩短 5 点。总览条按实际占比划分宽度，下方列出名称与百分比；超过四项时保留前三项并把其余合为“其他”，覆盖全部已知用量。默认范围是近 7 天，含今天。点击项目直接查看项目内任务，点击任务展开对应指令，点击标题或“其他”进入全部排名。任务结束后自动结算，本地记录每 5 秒检查一次。详情仍支持今天、近 7 天、近 30 天和全部。

占比基于本机保留任务的输入＋输出 Token，含缓存，不等于会员额度扣减。每次任务显示本次指令的简短动作标题（如“调整磨砂透明度”“修复 Codex 识别”），用横向百分比条排名，对话名放在小字中。悬停看指令，点击展开最多 1200 字的本地指令节选和输入／输出明细，Esc 收起；缺失指令保留编号与时间。常见密钥格式在缓存前隐藏，指令节选只在本机保存，不增加 AI 调用。统计只在本机处理，首次后台建索引，后续只读新增部分。完整口径、隐私和限制见 `Docs/用量分析.md`。

配色入口：“设置 → 外观设置 → Token 分布配色”。可选“层次绿”（默认）、“彩色对比”、已保存的“自定义”；也可逐项修改四个排名位置的颜色，或恢复默认绿色。改动只在本机保存，重启后仍生效，不影响额度状态色。自定义色块保持所选颜色，过浅／过深时只调整百分比文字的深浅以便阅读。颜色对应当前排序的第 1～4 项，第四项可能为“其他”。

## 开发

仅依赖 Swift、macOS 系统框架、Codex。没有 npm、Node.js、Python 运行时或远端自建服务依赖。

```sh
./Scripts/build.sh
python3 Scripts/run-tests.py
python3 Scripts/run-app-tests.py
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --check-usage
```

构建使用 Swift Package Manager。完整 Xcode 环境可运行 `swift test`；只有 Command Line Tools 的环境用 `run-tests.py` 执行同一套核心断言，避免 XCTest 缺失。

`--check` 只输出状态、额度周期、重置时间、重置次数和剩余比例，不输出账号标识。

这两条命令读取真实数据：`--check` 会启动本机 Codex 查询额度，`--check-usage` 会读取本机 Codex 记录并更新正式索引。下面的预览只用虚构数据，不读记录，也不读正式索引。两类选项不能一起用，`--scene` 也只能和预览一起用，否则程序说明原因后退出。

```sh
"dist/Looppix Meter.app/Contents/MacOS/LooppixMeter" --render-previews "$PWD/.build/previews"
swift Scripts/ContactSheet.swift "$PWD/.build/previews"
python3 Scripts/check-preview-layout.py .build/previews
```

预览图包含三个工具的各种状态、纯净度页和线路对比、用量分析、周报窗口和周报图片、设置各组，以及软件更新的各种状态，深浅色都有，关键几张另有最大字号。渲染模式不会连接账号，也不会更改正式偏好设置。预览里的 proxycheck.io 密钥框不能填写，不会用到钥匙串。`build.sh` 最后会运行 `--check-resources`，确认应用包里的城市译名和机房名单能读到，名单数量要对，否则报错停止。打包前会去掉调试信息，程序里若还有这台电脑的用户文件夹路径也会停止。译名只有 `Assets/place-names.json` 一份，两端共用。

预览新版本提醒，不联网，不写设置，“去下载”会打开仓库的发布列表：

```sh
open "dist/Looppix Meter.app" --args --preview green --update available --show
open "dist/Looppix Meter.app" --args --preview green --update available --show-settings
```

预览 0.9.9 的画面，全部是虚构数据，不启动命令行程序、不读记录、不发通知、不碰剪贴板：

```sh
open "dist/Looppix Meter.app" --args --preview green --scene claude --show
open "dist/Looppix Meter.app" --args --preview green --scene claude --show-weekly
```

`--scene` 的名字见 `Sources/LooppixMeter/DemoSamples.swift` 的 `PanelScene` 和 `CompareScene`（前面加 `compare-`）。`--show-weekly`、`--show-analysis`、`--show-settings` 打开对应窗口。

`--update` 可填 `available`、`long`（长说明）、`later`（以后再说）、`current`、`failed`、`checking`、`cancelled`、`disabled`。换一种状态前先退出正在运行的预览。

`--preview red --show` 可启动明确标注为“设计预览”的状态，不代表真实账号额度。

打包安装文件：

```sh
./Scripts/build.sh
./Scripts/package.sh
```

先提交全部改动，再构建，最后打包。有未提交的改动，或 App 不是用当前提交构建的，`package.sh` 会说明原因并停止。它会核对版本、构建号、arm64 架构和签名。源码包只含当前提交里的文件，`SHA256SUMS.txt` 只列本次的三个文件。`python3 Tests/check-release-scripts.py` 用假的 Apple 工具检查这两个脚本的流程，不生成真实安装包。

## 项目结构

`MeterCore` 包含平台无关的额度解析、状态规则和刷新策略；`CodexRPC` 负责独立的本地 JSON-RPC 进程；`LooppixMeter` 负责 macOS 菜单栏、SwiftUI 面板、网络与睡眠事件。Windows 版复用协议、品牌 SVG 和额度测试样例；SwiftUI/AppKit 不直接运行于 Windows。

非 OpenAI、Anthropic、Google 官方产品。原始 Looppix Logo 及其副本保留，未修改原稿。代码为本项目独立实现，参考链接见文档，没有复制第三方项目源代码。

背景对照检查可运行 `--surface-demo`（加 `--light` 查看浅色）。它以模拟额度在同一原生窗口内展示三种材质，不连接账号，不写偏好；对照用窗口内混合，实际菜单栏面板使用窗口后方混合。
