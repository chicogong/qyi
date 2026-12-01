<p align="center"><img src="Resources/AppIcon.png" width="96" height="96" alt="轻译折纸对话气泡图标"></p>
<h1 align="center">轻译 · qyi</h1>
<p align="center">复制中文或英文，按 <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>E</kbd>，即可中英互译。</p>
<p align="center"><a href="https://github.com/chicogong/qyi/releases/latest">下载 Mac 客户端</a></p>

<p align="center"><img src="docs/translation.png" width="520" alt="轻译实机截图，英文会议通知和对应的简体中文译文显示在同一个浮窗中"></p>

轻译是一个免费、开源的 Mac 菜单栏翻译工具。它在本机判断翻译方向，再调用腾讯混元在线翻译。英文译为简体中文，简体和繁体中文都译为英文。

- **体积约 1.8 MB。** Apple 芯片版使用系统自带的 AppKit 和 SwiftUI，安装包里无需捆绑浏览器引擎。
- **打开就能用。** 客户端免费，无广告、无订阅。当前服务支持匿名翻译，使用时无需注册账号或填写 API Key。
- **可以全程用键盘。** 在原应用复制、唤起翻译、复制译文，按 Esc 就能回到刚才的窗口。

## 安装

在 macOS 13 或更新版本的 Apple 芯片 Mac 上，下载 Release 中的 `qyi-macOS-arm64.zip`，解压后将「轻译」移入「应用程序」并打开。看到菜单栏的翻译图标后即可使用全局快捷键。[下载最新版本](https://github.com/chicogong/qyi/releases/latest)

发布包使用本地签名，未经过 Apple 公证。也可以按下方步骤在自己的 Mac 上构建。

## 日常操作

| 操作 | 用法 |
| --- | --- |
| 翻译剪贴板 | 复制中文或英文后按 **⌘⇧E**。在菜单栏的「翻译快捷键」中也可选 ⌃⌥T |
| 翻译选中文字 | 在支持 macOS 服务的应用中，选中文字后点右键，选择「服务 → 用轻译翻译」。原有的「轻译为中文」仍固定译成简体中文 |
| 手动输入 | 菜单栏 →「打开轻译」。输入时会显示识别到的方向。按 **回车**翻译，**Shift + 回车**换行，也可用 ⌘↩ 提交 |
| 中文输入法 | 组字时按回车交给输入法处理。文字上屏后，再按回车翻译 |
| 手动改向 | 中英混排时可点 ⇅ 指定当前草稿的方向。点「恢复自动」、清空原文或重新翻译剪贴板，都可恢复自动判断 |
| 复制译文 | 点「复制」，或在翻译窗口按 **⌘⇧C** |
| 返回原应用 | 按 **Esc** 收起浮窗，轻译继续待命 |
| 登录时启动 | 在菜单栏勾选「登录时启动」。下次登录 Mac 时轻译在后台待命，按快捷键才打开浮窗。此选项默认关闭，如系统要求批准，可从同一菜单进入系统设置 |

## 隐私和在线服务

翻译时，客户端会把提交的原文通过 HTTPS 直接发送给腾讯混元，每次最多 5000 个字符。仅在主动调用「翻译剪贴板」时读取剪贴板。使用系统选词服务时，应用接收的是选中的文字。

匿名设备编号、快捷键偏好和窗口位置保存在本机，登录启动状态由 macOS 的登录项管理。登录令牌和当前译文仅保存在内存中。客户端不写翻译历史，也不包含使用统计。

## 从源码构建

构建需要 Swift 6 或更新版本的 Xcode Command Line Tools。以下命令按当前 Mac 的架构生成应用。

```sh
git clone https://github.com/chicogong/qyi.git
cd qyi
./scripts/build.sh
mkdir -p ~/Applications
ditto .build/轻译.app ~/Applications/轻译.app
open ~/Applications/轻译.app
```

## 测试

```sh
# 离线验证中英方向识别、请求格式、会话复用、重试和错误处理
./scripts/swiftpm test --disable-xctest

# 同时发送两句固定样例，验证真实接口的英译中和中译英
QYI_LIVE_TEST=1 ./scripts/swiftpm test --disable-xctest
```

## 开源许可与免责声明

轻译是社区独立开发的客户端，与腾讯没有隶属或合作关系。源码按 MIT 许可证开放，可按许可证条款使用、修改和分发。[MIT 许可证](LICENSE)

翻译能力由腾讯混元提供。第三方服务的可用性、限额和收费规则由服务方决定，客户端的开源许可仅适用于本项目。提交文字前，请确认你有权将其发送给该服务。机器翻译可能有误，重要内容请自行核对。软件按现状提供，具体担保和责任条款见许可证。

接口格式参考了 [Mr-xn 的混元翻译 Bob 插件](https://github.com/Mr-xn/bobplugin-hy-translate)。
