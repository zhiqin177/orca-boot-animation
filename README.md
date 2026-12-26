# Orca 开屏动画

在 Mac 上打开 Orca，六位角色从线稿逐渐上色，齐声说出 **“Welcome to Orca.”**。原片的钢琴与笔触、闪光和粒子消散音效一起播放。动画全长 9.375 秒，约 6.79 秒时即可点击下方的 Orca 界面。

[![六位角色与 Welcome to Orca 字幕](docs/preview.jpg)](exports/Welcome-to-Orca/Orca-Intro.mp4)

[观看带字幕的 MP4](exports/Welcome-to-Orca/Orca-Intro.mp4) · [完整混音](exports/Welcome-to-Orca/Orca-Intro.mp3) · [六人齐声配音](exports/Welcome-to-Orca/Welcome-to-Orca.mp3)

## 安装

适用于 Apple 芯片的 Mac，需 macOS 13 或更新版本、Xcode 命令行工具和已安装的 Orca 桌面端。私有仓库需先用有权限的 GitHub 账号认证。

```sh
git clone https://github.com/zhiqin177/orca-boot-animation.git
cd orca-boot-animation
./install.sh
```

安装脚本会构建应用，替换 `~/Applications/OrcaBootAnimation.app`，并在当前用户的 `~/Library/LaunchAgents/` 下注册登录项。动画通过独立窗口跟随 Orca，保留 Orca 主程序原文件。

打开 Orca 后，在菜单栏点 **✨ → 播放一次开屏动画** 即可预览。菜单里也可以调节音量、选择是否保留循环背景或暂停播放。默认关闭自动检查更新，当前更新源仍指向上游项目。更新此版本时可在仓库中运行 `git pull --ff-only`，再执行 `./install.sh`。

## 构建与卸载

| 操作 | 命令 | 结果 |
| --- | --- | --- |
| 仅构建 | `./build.sh` | 在 `build/` 生成本地签名的应用，不更改现有安装 |
| 使用自选视频构建 | `./build.sh /path/to/intro.mov /path/to/loop.mp4` | 支持 MOV 或 MP4 开屏与 MP4 循环视频 |
| 完全卸载 | `./uninstall.sh` | 移除外置动画、登录项、偏好设置、配置和日志 |

若要保留设置，请在卸载前备份 `~/Library/Application Support/OrcaBootAnimation/config.json`。

## 项目文件

| 路径 | 用途 |
| --- | --- |
| [Sources/main.swift](Sources/main.swift) | 窗口跟随、透明视频播放、字幕、跳过按钮和菜单栏设置 |
| [assets/intro.mov](assets/intro.mov) | 默认开屏成片，2560 × 1440、24 fps，带 HEVC 透明通道和立体声混音 |
| [assets/loop.mp4](assets/loop.mp4) | 4K 循环背景素材 |
| [assets/intro.mp4](assets/intro.mp4) | 较早的 MP4 版开屏，默认构建使用 MOV |
| [exports/Welcome-to-Orca/](exports/Welcome-to-Orca/) | 1080p 带字幕预览、完整音轨和纯配音，音频提供 WAV 与 MP3 |
| [render_intro.swift](render_intro.swift) | 从黑底视频生成线稿、上色和粒子动画。重新渲染时请另存，脚本只带入输入视频的音轨 |

## 来源与署名

外置程序基于 [wynneceles 的 AI Boot Animations](https://github.com/wynneceles/ai-boot-animations/tree/c523e2c5fdbccdf31e8edd2701380021494a8d01/claude) 改编，保留原作者署名及 [GNU GPL v3 代码许可](LICENSE)。本项目针对 Orca 窗口进行了适配，并加入透明粒子消散与六人配音。配音和新增音效由 Sound 生成，钢琴来自本项目原片。代码许可不对图像、视频或音频素材另行授予使用权。
