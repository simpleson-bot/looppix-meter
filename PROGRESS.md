# Looppix Meter 开发进度

更新于 2026-12-27 · 当前 0.9.5 测试版

## 现在做到哪里

| 功能 | Windows | Mac |
|---|---|---|
| Codex 额度、重置机会、Token 分布 | 已完成 | 已完成 |
| Antigravity 额度 | 已完成 | 已完成，未实测真实额度 |
| 网络纯净度 | 已完成 | 已完成 |

- **Windows**：.NET 10 + Avalonia 12。核心检查 464 项通过，离屏界面检查深浅色各 1313 项通过，全部使用模拟数据。安装、升级、启动和额度读取在一台 Windows 11（x64）电脑上实测过。
- **Mac**：SwiftUI + AppKit，Apple 芯片、macOS 14 起。已在一台 Apple 芯片 Mac 上完成编译、打包和安装试用，核心检查 3630 条断言、界面检查 511 项和预览图尺寸检查通过，这些检查全部使用模拟数据。

## 还没验证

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

## Mac 开发

准备 Swift 5.9 或更高版本、Apple Command Line Tools 或 Xcode、Python 3：

```sh
python3 Scripts/run-tests.py
python3 Scripts/run-app-tests.py
./Scripts/build.sh
open "dist/Looppix Meter.app" --args --preview green --show
```
