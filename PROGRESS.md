# Looppix Meter 开发进度

更新于 2026-12-27 · 当前 0.9.5 测试版

## 现在做到哪里

| 功能 | Windows | Mac |
|---|---|---|
| Codex 额度、重置机会、Token 分布 | 已完成 | 已完成 |
| Antigravity 额度 | 已完成 | 已完成，未实测真实额度 |
| 网络纯净度 | 六站检测、新评分、新版界面和逐站进度已完成，未实测真实网络 | 仍用原有五档规则 |
| 应用内更新 | 已配置主备公钥，更新清单尚未发布 | 未实现 |

- **Windows**：.NET 10 + Avalonia 12。核心检查 665 项通过，离屏检查深浅色分跑各 6371 项通过（各 255 个窗口）。以上使用模拟数据。安装、升级、启动和额度读取在一台 Windows 11（x64）电脑上实测过。
- **Mac**：SwiftUI + AppKit，Apple 芯片、macOS 14 起。已在一台 Apple 芯片 Mac 上完成编译、打包和安装试用，核心检查 3630 条断言、界面检查 511 项和预览图尺寸检查通过，这些检查全部使用模拟数据。

## 还没验证

- Windows 更新清单尚未发布，未做真实联网更新测试，界面只用模拟状态检查过。没有实机点过托盘的“有新版本”菜单，没有用读屏软件听过圆点和更新组，没有在真实慢速网络下载过。未测试生产包在线升级、真实私钥签发、磁盘写满、断电、强制终止安装器、杀毒软件干预或升级中的系统重启。
- Windows 10、Windows ARM64、高 DPI、读屏软件和卸载的实机测试。
- Windows 六站检测和 proxycheck 仅用假服务器检查，尚未实测真实站点、代理、断网恢复和睡眠唤醒。新版界面和检测中的逐站进度只做过离屏渲染检查，没有在真实窗口、小屏幕、高 DPI 和读屏软件下试过。
- Mac 上的真实 Antigravity 额度。真实网络检测、钥匙串读写、断网恢复和睡眠唤醒还没有逐项实测记录。
- Mac 发布版构建有 27 处异步代码使用锁的警告，切换到 Swift 6 语言模式前需要处理。
- 两个系统的安装包都没有正式代码签名，Mac 版没有公证。

## Windows 开发

纯净度只在点“检测”后并发访问 `api.anthropic.com`、`claude.ai`、`platform.claude.com`、`anthropic.auth0.com`、`challenges.cloudflare.com`、`chatgpt.com`，再向 `proxycheck.io` 查询主出口。Windows 已停用 ipify.org，改为从 96 分起扣，支持 IPv4 和 IPv6。Mac 仍用 ipify.org 和旧评分。共用样例中的 `windowsScore` 记录 Windows 预期分数，`grade` 保留 Mac 预期等级。详见 [Windows 说明](Windows/README.md#网络纯净度)。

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
- 本地单架构和通用安装包均通过解包比对，每个架构核对 246 个文件、处理器类型、嵌入的应用清单与便携 ZIP。此前用两包生成过测试草稿，签名和自检使用内存临时密钥。正式公钥已通过格式、曲线及两把公钥互不相同的检查。
- 界面在 `Windows/LooppixMeter.Desktop/UpdateSection.cs`（设置页“软件更新”一组），托盘菜单和面板圆点只看 `ShouldNotify`。只有用户点“更新并重新打开”或安装失败后的“重试”才调用 `InstallAsync()`。设置窗口关闭时解除订阅，下载继续。主面板不写版本文字。点带圆点的“设置”会直接定位到更新组。
- 下载连续 30 秒没有收到数据才算超时，总上限 60 分钟。启动后清理上次留下的 `.exe` 和 `.part`，只删自己命名格式的文件。
- 用 `--preview --update available` 可预览新版本提示。预览和离屏检查显式使用空公钥，不发更新请求、不写正式设置。正式更新服务拒绝模拟状态。
- 应用内安装要求已有本版打包产生的 `meter-files.json` 和匹配的卸载登记。旧发行版和便携版先手动安装。静默安装时 NSIS 在临时目录解压，新进程在原安装卷复制并验证文件，收到旧版许可才等旧进程退出（最多 15 秒）。切换只移动程序拥有的文件，保留同目录其他资料。若新版未在 30 秒内启动确认或替换失败，按逆序还原并重启。此流程需要临时目录和安装卷都有额外空间。磁盘故障或外部进程持续锁死还原操作时会保留 `.meter-*` 备份，不保证断电恢复。双击手动安装沿用原向导和覆盖方式。
- 在 Windows x64 用 `python Windows/Scripts/test-update.py` 构建两个真实 NSIS 测试包，独立产品名、注册表、启动项、快捷方式、互斥量、设置与含空格中文目录。使用最小测试程序编译同一份安装逻辑，验证新文件同名冲突、复制到一半失败、旧进程不退出、切换中途被锁、首次启动失败和正常更新 6 种情形。没有在已安装的正式程序上执行。

发布前在仓库外保管两把 P-256 私钥。客户端已在 primary 和 backup 中内置对应的 Base64 DER SubjectPublicKeyInfo 公钥。清单是单个 UTF-8 JSON（最多 64 KiB），含 keyId、Base64 原始载荷和 Base64 签名（ECDSA SHA-256，P1363 固定 64 字节）。签名命令用已配置的公钥重新验签并检查版本，拒绝覆盖文件。下面的参数由维护者提供，说明文件为纯文本，私钥文件为 PEM。先核对草稿和安装包，签名后只发布安装包和最终信封，清单放在固定的 update-channel 发布附件下。

```powershell
python Windows/Scripts/package.py --single-arch
python Windows/Scripts/verify-packages.py --single-arch
dotnet run --project Windows/LooppixMeter.Sign -c Release -- draft $tag $notes $x64Setup $arm64Setup draft.json
dotnet run --project Windows/LooppixMeter.Sign -c Release -- sign draft.json primary $externalPrivateKey update-v1.json
```

## Mac 开发

准备 Swift 5.9 或更高版本、Apple Command Line Tools 或 Xcode、Python 3：

```sh
python3 Scripts/run-tests.py
python3 Scripts/run-app-tests.py
./Scripts/build.sh
open "dist/Looppix Meter.app" --args --preview green --show
```
