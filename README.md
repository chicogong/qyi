# 轻译 · qyi

一个常驻 Mac 菜单栏的翻译小工具。复制英文，按 **Control + Option + T**（⌃⌥T），就能看到简体中文译文。

## 日常使用

| 想做什么 | 操作 |
| --- | --- |
| 快速英译中 | 在任意应用复制英文，然后按 ⌃⌥T |
| 翻译选中的英文 | 在支持 macOS 服务的应用中，选中文字，打开右键菜单里的「服务 → 轻译为中文」 |
| 手动输入 | 菜单栏点轻译图标 →「打开轻译」，输入文字，按 ⌘↩ 或点「翻译」 |
| 中译英 | 点击原文右侧的 ⇅ 切换方向 |
| 带走译文 | 点译文右侧的「复制」 |
| 返回原应用 | 按 Esc，轻译继续在菜单栏待命 |

客户端通过 HTTPS 把提交的原文发给腾讯混元。每次最多 5000 个字符。使用「翻译剪贴板为中文」或其快捷键时才读取剪贴板。启动时生成的匿名设备编号保存在本机，登录令牌和当前窗口的文字只放在内存中。

## 从源码运行

运行目标为 macOS 13 或更新版本。构建需要 Swift 6 或更新版本的 Xcode Command Line Tools。

```sh
./scripts/build.sh
mkdir -p ~/Applications
ditto .build/轻译.app ~/Applications/轻译.app
open ~/Applications/轻译.app
```

## 测试

```sh
# 本地测试
./scripts/swiftpm test --disable-xctest

# 同时向混元发送两句固定样例，验证英译中和中译英
QYI_LIVE_TEST=1 ./scripts/swiftpm test --disable-xctest
```

轻译直接调用混元的匿名登录和翻译接口，使用时无需填写 API Key。接口格式参考了 [Mr-xn 的混元翻译 Bob 插件](https://github.com/Mr-xn/bobplugin-hy-translate)。
