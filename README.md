# VoiceBridge

**在本地 Mac 上说话，把豆包识别出的文字输入 ToDesk 远端窗口。**

VoiceBridge is a macOS menu bar app that sends local Doubao dictation to a selected ToDesk session. It uses clipboard sync and a single paste. No microphone forwarding or remote helper is required.

[下载安装包](https://github.com/st2260136-gif/VoiceBridge/releases/download/v1.3.1/VoiceBridge-1.3.1.zip) · [安装和排查](INSTALL.md) · [交给 AI 助理安装](AI-Prompt.txt) · [MIT](LICENSE)

## 使用

在发起远控的 Mac 上运行 VoiceBridge。连接后，从菜单栏波形图标打开「设置远控窗口…」，选择目标电脑的完整窗口标题。点进远端空白文稿，等菜单状态变成「远控窗口已就绪」。

| 你想做什么 | 操作 |
| --- | --- |
| 按住说话 | 按住左 Option，看到浮窗再说，松开结束 |
| 免按住说话 | 轻按右 Option 开始，再按一次结束 |
| 取消 | 自动粘贴前按 Esc，或切离原窗口 |
| 临时停用 | 菜单栏 → 暂停 |

豆包在本地完成输入。文字稳定后，VoiceBridge 切回原窗口，等剪贴板同步，再发送一次 ⌘V。工具不会按回车。看到文字出现在远端后再说下一句。

## 安装前确认

- 主控端为 macOS 14 或以上的 Mac。安装包包含 Apple 芯片和 Intel 两个架构。Windows 和鸿蒙主控端暂不支持。
- 安装并启用豆包输入法，设置好上表中的快捷键。ToDesk 位于 `/Applications/ToDesk.app`，共享剪贴板可用。
- 预编译包使用临时签名，未经过 Apple 公证。请先确认来源，也可以自行编译。安装脚本只在解压后的**发布包**中使用，源码压缩包不含 App。
- 在系统设置中为 VoiceBridge 授予辅助功能和输入监控权限。首次运行会尝试注册登录启动，可在菜单里关闭。远端无需安装 VoiceBridge。

## 隐私与限制

VoiceBridge 不直接使用麦克风，不自行联网，不保存听写文本。语音由豆包处理，文字通过系统剪贴板和 ToDesk 传输。自动粘贴会替换剪贴板内容。同步阶段取消后，文字可能仍留在剪贴板或剪贴板历史中。

工具校验前台 ToDesk 窗口，无法判断远端光标所在的控件或确认远端是否粘贴成功。请避开密码框、终端、自动提交页面和多个同名会话。网络慢时可在菜单里将同步等待从 1.2 秒调至 2 或 3 秒。请勿连续补发粘贴。

1.3 曾在普通窗口模式完成左右 Option 语音实测。1.3.1 新增目标窗口设置，仍需在你的设备上验证。全屏模式及不同版本的 ToDesk 可能表现不同。

## 从源码构建

在 Mac 上安装 Xcode 命令行工具，从仓库根目录运行下面的命令。各脚本独立运行，生成物保存在临时目录，不会覆盖已安装应用。

```sh
# 核心逻辑测试
/bin/zsh test.sh

# 运行测试并编译通用应用，末行输出应用路径
/bin/zsh Source/build.sh

# 需要生成安装 ZIP 时，运行这一条即可
/bin/zsh package.sh
```

如自行构建，请把生成的 VoiceBridge.app 放到个人应用程序目录后再打开，避免同时运行多份。更新签名后可能需要重新授权。

## 反馈

欢迎提交 Issue 或 Pull Request。请注明 macOS、芯片、ToDesk 和豆包输入法版本，以及窗口模式、按键方式和复现步骤。请勿附上会话 ID、远端设备名、私人语音或实际工作内容。

独立社区项目，与 ToDesk、豆包及其运营方无隶属关系。项目仅分发 VoiceBridge。© 2026 Betty Wu · [MIT License](LICENSE)
