# Codex Touch Bar

在屏幕底部 Dock 两侧或实体 Touch Bar 上显示 Codex 会话的 macOS 工具，可查看 Codex 剩余额度、会话状态、运行时长、模型、推理强度和上下文占用。

[English](README.md) · [安装](docs/INSTALLATION.md) · [使用说明](docs/USAGE.md) · [版本下载](https://github.com/suci-cpu/codex-touch-bar/releases)

[![实体 Touch Bar 上的 Codex 额度、六张会话卡，以及亮度和音量按钮](docs/assets/codex-touch-bar.png)](docs/assets/codex-touch-bar.png)

*MacBook Pro 实体 Touch Bar 截图，使用示例额度和会话。点图可查看原尺寸。*

## 功能

- 左侧显示账号提供的额度窗口和重置时间。
- 实体 Touch Bar 中间最多显示六张完整会话卡。横滑查看更多，点按打开对应会话。
- 本机和远程会话按实际活动时间倒序排列。任务结束或失败后，卡片仍显示最后有记录的详情。
- 桌面 IPC 取不到实时状态时，使用已有的 Codex 托管 SSH 连接读取会话元数据。远端仅返回状态、时间、模型和 token 数，需要非交互式 SSH 和 Python 3。
- 屏幕版在左下角显示用量，Dock 两侧共享同一会话列表，按可用宽度排列紧凑卡片，显示状态、标题、耗时、模型和上下文百分比。
- 实体 Touch Bar 右侧提供亮度、音量按钮。点按展开带中文标签的无滑块调节条。

## 安装或构建

需要 macOS 15 或更新版本。屏幕版适用于底部 Dock，实体显示选项适用于带 Touch Bar 的 MacBook Pro。额度和本机会话依赖 Codex Desktop 及其 CLI。首发在 Intel MacBook Pro 上验证，仓库也提供 Apple Silicon 构建配置。

推荐使用 [Homebrew 安装和更新](docs/UPDATES.md)，支持 Intel 和 Apple 芯片。也可从 [Releases](https://github.com/suci-cpu/codex-touch-bar/releases) 下载对应架构的安装包及校验值，或用 Xcode 和 Swift 6 从源码构建：

```bash
bash scripts/build-app.sh
open 'dist/Codex Touch Bar.app'
```

校验和、首次打开与登录启动见[安装说明](docs/INSTALLATION.md)。

## 许可与署名

[MIT](LICENSE)。这是由 [suci-cpu](https://github.com/suci-cpu) 维护的独立社区项目。源码来源和第三方组件的完整署名见 [NOTICE.md](NOTICE.md)。
