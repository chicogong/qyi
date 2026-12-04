# 开发轻译

使用 Swift 6 和 Xcode Command Line Tools，最低部署版本为 macOS 13。工程由 Swift Package Manager 构建，仅依赖 Swift 和 macOS 系统框架。

## 构建与运行

在仓库根目录执行以下命令，按当前 Mac 的架构生成 `.build/轻译.app`。使用项目的 SwiftPM 脚本可以兼容升级后仍留有旧模块接口的 Command Line Tools。

```sh
./scripts/build.sh
open .build/轻译.app
```

桌面回归使用安装到 `~/Applications/轻译.app` 的版本。安装脚本先校验应用签名，再退出该路径正在运行的旧版本、替换并打开新版。

```sh
swift scripts/install-local.swift
```

本机有 Apple Development 证书时，首次可用下面的命令选择签名身份。脚本只为本机安装副本签名，并记住该选择。以后直接运行安装脚本即可沿用同一身份。首次读取选区仍需用户在系统设置中授权。要恢复使用构建包自带的签名，将环境变量设为 `-` 再安装一次。

```sh
QYI_LOCAL_SIGN_IDENTITY='Apple Development: 你的证书名称' swift scripts/install-local.swift
```

公开安装包取自 `.build/轻译.app`。该目录由构建脚本使用 ad hoc 签名，本机安装脚本对它只读。打包时按可执行文件的实际架构命名。当前公开下载文件是 `qyi-macOS-arm64.zip`。

```sh
qyi_app=.build/轻译.app
qyi_arch=$(lipo -archs "$qyi_app/Contents/MacOS/Qyi")
qyi_zip=".build/qyi-macOS-$qyi_arch.zip"
codesign --verify --strict "$qyi_app"
ditto -c -k --keepParent --norsrc --noextattr "$qyi_app" "$qyi_zip"
shasum -a 256 "$qyi_zip"
```

## 代码从哪里读

| 位置 | 职责 |
| --- | --- |
| `Sources/QyiApp/AppDelegate.swift`、`AppDelegate+Menus.swift` | 应用生命周期、原应用焦点、快捷键与系统服务入口。菜单和登录启动动作集中在扩展里 |
| `Sources/QyiApp/SelectedTextReader.swift` | 从快捷键触发时的前台进程读取选区。优先获取选中文字或选区范围，必要时使用原应用的「复制」 |
| `Sources/QyiCore/ShortcutInput.swift`、`TranslationClipboard.swift` | 决定原文来源。取得非空选区后直接返回，只有需要回退时才调用剪贴板读取函数。安全输入或被打断的复制会打开输入框 |
| `Sources/QyiApp/TranslationModel.swift`、`TranslationView.swift`、`TranslationPanel.swift` | 管理草稿、在途请求、原文来源和浮窗。用译文的实际排版高度调整窗口 |
| `Sources/QyiCore/HunyuanClient.swift`、`Direction.swift` | 方向识别、匿名会话、请求回退和 16 条共享内存缓存。完整译文与词条各自命中 |
| `Sources/QyiCore/DictionaryEntry.swift`、`TranslationEventStream.swift` | 解析词条内层 JSON 和 SSE 事件。正文首段直接显示，服务拒绝和流中断分别交给浮窗处理 |
| `Resources/Info.plist`、`scripts/build.sh` | 版本、系统服务声明、图标和应用打包 |

## 测试

```sh
./scripts/swiftpm test --disable-xctest
QYI_LIVE_TEST=1 ./scripts/swiftpm test --disable-xctest
```

第一条运行离线测试，覆盖选区优先级、剪贴板格式、方向识别、窗口尺寸、认证重试和缓存。浮窗模型测试会让第一段的请求晚于第二段返回，检查最后显示的原文和译文。第二条命令额外用两句固定样例访问混元，验证中英双向翻译。

桌面回归应对实际安装的轻译按全局快捷键。选区和剪贴板使用不同的测试句，才能识别取错来源的情况。

| 准备 | 预期 |
| --- | --- |
| 在 TextEdit 或浏览器中选中 `The blue cup is on the table.`，剪贴板预先放 `The red bicycle is next to the river.`，并启用辅助功能 | 显示「来自选区」，译文提到蓝色杯子，原剪贴板仍是红色自行车 |
| 在备忘录或 Codex 中选词并按 ⌘⇧E，保持鼠标不动，直接按 Esc。在译文返回前和返回后各试一次 | 浮窗收起，键盘回到原文档。在备忘录里，原来的选区仍在，按方向键可以继续移动光标 |
| 保持浮窗打开，在同一文档依次选中 `cup`、`umbrella` 和 `bicycle`，每次按 ⌘⇧E。再试一次，在上一段返回前就换词 | 每次原文和中文译文都对应本次选区。台前调度开启时应能在原窗口继续选词 |
| 网页容器报告空选区，但「编辑 → 复制」仍可复制真实选中的文字 | 使用复制得到的选区，随后恢复原剪贴板及其格式。文本编辑器中只有插入光标时应走剪贴板回退 |
| 取消选区，保留剪贴板测试句 | 显示「来自剪贴板」，译文提到红色自行车 |
| 取消选区，剪贴板为空、只有空白或图片 | 原文框获得焦点，可直接输入并回车翻译 |
| 用拼音输入，先确认候选字，再按回车 | 组字期间提示与拼音分开，确认上屏后才能提交翻译 |
| 依次翻译短句、长文、短句 | 长译文区展开，达到屏幕上限后可滚动，换回短句后窗口收起 |

历史版本的界面图随对应 GitHub Release 保存。补图时使用该版留存的实机截图，或从该版发布包运行应用补拍，并用公开下载地址核对图片和安装包。[v1.4.2 验收记录](v1.4.2-review.md)

## 原生浮窗回放

使用系统自带的 Swift 编译器，将候选版的 AppKit、SwiftUI 源文件与验收入口编译在同一可执行文件中。回放输入使用 176 个正文片段，包含停顿和延迟结束。以下命令在仓库根目录使用 zsh 执行，适用于当前 Xcode 构建系统的 SwiftPM 产物布局。

```zsh
./scripts/build.sh
qyi_products=$(./scripts/swiftpm build -c release --show-bin-path)
qyi_qa=.build/window-qa
mkdir -p "$qyi_qa"
qyi_sources=(Sources/QyiApp/*.swift)
swiftc -parse-as-library -swift-version 6 -O -I "$qyi_products" "$qyi_products/QyiCore.o" \
  ${qyi_sources:#*/main.swift} scripts/qa-stream.swift -o "$qyi_qa/replay"
for qyi_theme in light dark; do
  "$qyi_qa/replay" visual "$qyi_theme" "$qyi_qa/$qyi_theme"
done
for qyi_mode in manual scroll edge interactions; do
  "$qyi_qa/replay" "$qyi_mode" light "$qyi_qa/$qyi_mode"
done
python3 scripts/check-stream-frames.py "$qyi_qa" "$qyi_qa/results"
```

`manual` 会在出字途中滚动并调整窗框，`scroll` 单独检查阅读位置，`edge` 使用靠近屏幕边缘的窄窗口。`interactions` 使用真实接口及受控单词检查原生按钮、例句、文本服务、剪贴板、复制和输入法组字。它会暂用系统剪贴板，结束时按剪贴板变更次数有条件地还原原内容。

逐帧分析使用 Pillow 和 ffmpeg。它在固定位置检查已显示字形和卡片背景，并结合实际窗框事件生成视频及 JSON 报告。额外的 `live` 和 `plain` 模式接受一个含固定英文原文的 UTF-8 文件作为第四个参数，可比较流式和完整响应的首显与结束时间。

在已解锁的 Mac 上验收键盘焦点时，使用以下命令分析刚采集的两组回放。任一外观在出字至完成期间丢失键盘焦点都会导致检查失败。

```sh
python3 scripts/check-stream-frames.py --require-key-window "$qyi_qa" "$qyi_qa/results"
```

跨应用复验使用实际候选包。从备忘录或 Codex 用 ⌘⇧E 送出选区，核对剪贴板保留，按 Esc 后在原文移动光标。录制真实接口时可用 ScreenCaptureKit 只采集轻译窗口，在浅色和深色系统外观各跑一次。全局按键至首段的耗时包含取词和浮窗显示。固定回放另记接口首段到窗口首显的时间。[候选桌面实测及录像](translation-experience-plan.md#已解锁桌面复验)

测 Codex 已发送的回复时，可在同一段正文中连续选三个词，每次先用 Codex 的「编辑 → 复制」确认选区，再放回用于对照的剪贴板内容。测方向键时先在原回复做一次对照，静态正文和可编辑输入框可能有不同的选区行为。自动操作系统剪贴板的脚本应跟踪自己发起的每次复制，包括方向键后的对照操作，以便在退出时恢复保存的内容，并保留用户在测试期间新复制的项目。

复验首次授权时，可给同一候选代码使用临时应用标识。先记录进程号和启动时间，授权前后保持同一段原文选中并按快捷键，分别核对来源。测试结束后撤销该副本的权限、重新启动它验证回退，再恢复日用版的快捷键。[首次授权和只读回复实测](translation-experience-plan.md#首次授权和只读回复)
