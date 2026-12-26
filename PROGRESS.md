# Looppix Meter 开发进度

更新于 2026-12-27 · 当前 0.9.5 测试版

## 现在做到哪里

| 功能 | Windows | Mac |
|---|---|---|
| Codex 额度、重置机会、Token 分布 | 已完成 | 已完成 |
| Antigravity 额度 | 已完成 | 已完成，未实测真实额度 |
| 网络纯净度 | 已完成 | 已完成 |
| 应用内更新 | 底层已实现，未启用，待接界面 | 未实现 |

- **Windows**：.NET 10 + Avalonia 12。核心检查 515 项通过，离屏检查深浅色分跑各 1313 项通过，合跑通过 2480 项（298 个窗口），使用模拟数据。安装、升级、启动和额度读取在一台 Windows 11（x64）电脑上实测过。
- **Mac**：SwiftUI + AppKit，Apple 芯片、macOS 14 起。已在一台 Apple 芯片 Mac 上完成编译、打包和安装试用，核心检查 3630 条断言、界面检查 511 项和预览图尺寸检查通过，这些检查全部使用模拟数据。

## 还没验证

- 更新暂未配置公钥、接入界面或发布清单。未测试生产包在线升级、真实私钥签发、磁盘写满、断电、强制终止安装器、杀毒软件干预或升级中的系统重启。
- Windows 10、Windows ARM64、高 DPI、读屏软件和卸载的实机测试。
- Windows 上的断网恢复、睡眠唤醒实机测试。
- Mac 上的真实 Antigravity 额度。真实网络检测、钥匙串读写、断网恢复和睡眠唤醒还没有逐项实测记录。
- Mac 发布版构建有 27 处异步代码使用锁的警告，切换到 Swift 6 语言模式前需要处理。
- 两个系统的安装包都没有正式代码签名，Mac 版没有公证。

## Windows 开发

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

- 版本与构建号只改 `Windows/Directory.Build.props`。发布时逐次增加构建号。只接受验签通过且构建号严格更高的 beta 版本。当前主备公钥均空，更新请求关闭。配置位置在 `Windows/LooppixMeter.Core/UpdateManifest.cs`，包括有序地址列表、域名限制和公钥。2026-12-27 对本仓库现有预发布安装包发起匿名 HEAD，实测从 `github.com` 经 302 到 `release-assets.githubusercontent.com`。自动化检查使用内存中的假 HTTP 服务和临时密钥，不需要 GitHub。
- 本地单架构和通用安装包均通过解包比对，每个架构核对 246 个文件、处理器类型、嵌入的应用清单与便携 ZIP。用两包生成过测试草稿，公钥为空时签名命令拒绝输出。签名和自检通过内存密钥测试。
- 界面通过 `MeterController.Updates` 订阅 `Changed`，从 `ShouldNotify` 读取提示状态，用 `PreviousInstallFailed` 识别上次回退。只有用户确认才调用 `InstallAsync()`。设置和托盘入口待接，预览模式不联网。
- 应用内安装要求已有本版打包产生的 `meter-files.json` 和匹配的卸载登记。旧发行版和便携版先手动安装。静默安装时 NSIS 在临时目录解压，新进程在原安装卷复制并验证文件，收到旧版许可才等旧进程退出（最多 15 秒）。切换只移动程序拥有的文件，保留同目录其他资料。若新版未在 30 秒内启动确认或替换失败，按逆序还原并重启。此流程需要临时目录和安装卷都有额外空间。磁盘故障或外部进程持续锁死还原操作时会保留 `.meter-*` 备份，不保证断电恢复。双击手动安装沿用原向导和覆盖方式。
- 在 Windows x64 用 `python Windows/Scripts/test-update.py` 构建两个真实 NSIS 测试包，独立产品名、注册表、启动项、快捷方式、互斥量、设置与含空格中文目录。使用最小测试程序编译同一份安装逻辑，验证新文件同名冲突、复制到一半失败、旧进程不退出、切换中途被锁、首次启动失败和正常更新 6 种情形。没有在已安装的正式程序上执行。

发布前在仓库外保管两把 P-256 私钥。先把对应公钥按 Base64 DER SubjectPublicKeyInfo 填入 primary 和 backup，再构建客户端。清单是单个 UTF-8 JSON（最多 64 KiB），含 keyId、Base64 原始载荷和 Base64 签名（ECDSA SHA-256，P1363 固定 64 字节）。签名命令用已配置的公钥重新验签并检查版本，拒绝覆盖文件。下面的参数由维护者提供，说明文件为纯文本，私钥文件为 PEM。先核对草稿和安装包，签名后只发布安装包和最终信封，清单放在固定的 update-channel 发布附件下。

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
