# 参与 Looppix Meter

## 只想使用

1. 到 [Releases](https://github.com/simpleson-bot/looppix-meter/releases) 下载最新的 `Looppix-Meter-…-windows-Setup.exe`。
2. 如果正在运行旧版，先右键托盘图标，点“退出”，再双击安装。不需要管理员权限，原有设置会保留。
3. 安装包还没有代码签名，Windows 可能弹出蓝色安全提示。确认是从本仓库下载的，再点“更多信息”→“仍要运行”。公司电脑直接拦截时，请找 IT 处理，不要关闭安全软件。
4. 在自己的电脑上登录 Codex 或 Antigravity，软件只显示你自己的额度。

目前只在一台 Windows 11（x64）电脑上装过。Windows 10、ARM64 和卸载还没有实机测试。Mac 版从 0.9.8 起有测试安装包，装法见 [Mac 版说明](README.md#mac-版说明)。使用说明见 [Windows/README.md](Windows/README.md)。

## 反馈问题

新建一条 [Issue](https://github.com/simpleson-bot/looppix-meter/issues)，写明：做了什么、看到什么、本来应该怎样，以及系统版本。**Issue 是公开的**，截图前先遮住账号、出口地址和任务内容，不要贴密码或密钥。

## 想改代码

所有改动都通过 PR 提交，由项目维护者决定是否合并。

1. 比较大的改动，先开一条 Issue 说清楚想做什么，免得白做。
2. 在 GitHub 上点 **Fork**，把仓库复制到自己的账号，再下载并新建分支：

   ```sh
   git clone https://github.com/你的用户名/looppix-meter.git
   cd looppix-meter
   git switch -c 改动简称
   ```

3. 先读 [AGENTS.md](AGENTS.md)（产品和隐私规则）和 [PROGRESS.md](PROGRESS.md)（当前进度、开发环境）。用 AI 助手写代码时，也让它先读这两份。
4. 改完运行对应的检查。Windows 需要 .NET 10 SDK 和 Python 3：

   ```sh
   dotnet run --project Windows/LooppixMeter.Checks -c Release
   dotnet run --project Windows/LooppixMeter.VisualChecks -c Release -- .build/visual-checks
   ```

   Mac 需要 Swift：

   ```sh
   python3 Scripts/run-tests.py
   python3 Scripts/run-app-tests.py
   python3 Tests/check-release-scripts.py
   ```

5. 上传分支，再到 GitHub 页面点 **Compare & pull request**：

   ```sh
   git push -u origin 改动简称
   ```

6. 按模板写清楚改了什么、怎样检查、哪些没验证。界面改动附上模拟数据的截图。有修改意见时，在同一个分支继续提交，PR 会自动更新。

提交记录会公开你的 Git 邮箱。不想公开的话，先在 GitHub 的邮箱设置里启用 noreply 邮箱。

不要提交密码、密钥、真实账号截图、会话记录、安装包和构建目录。测试只用虚构数据。

## 许可证与贡献授权

本项目源代码采用 [MIT 许可证](LICENSE) 开源；Looppix、Looppix Meter 的名称、Logo 与图标不在 MIT 授权范围内，详见 [TRADEMARKS.md](TRADEMARKS.md)。

提交 PR 即表示你有权提供这些内容，并同意你提交的代码与文档按 [MIT 许可证](LICENSE) 授权。
