import SwiftUI

extension Notification.Name {
    static let focusTranslationSource = Notification.Name("QyiFocusTranslationSource")
}

struct OutputMeasurement: Equatable {
    let text: String
    let idealHeight: CGFloat
}

private struct OutputMeasurementKey: PreferenceKey {
    static let defaultValue: OutputMeasurement? = nil
    static func reduce(value: inout OutputMeasurement?, nextValue: () -> OutputMeasurement?) {
        if let next = nextValue() { value = next }
    }
}

struct TranslationView: View {
    @ObservedObject var model: TranslationModel
    let requestAccess: () -> Void
    let useClipboard: () -> Void
    let fitOutput: (OutputMeasurement?) -> Void
    @FocusState private var editingSource: Bool
    @Environment(\.colorScheme) private var scheme

    private var ink: Color {
        scheme == .dark ? Color(red: 0.48, green: 0.83, blue: 0.76) : Color(red: 0.10, green: 0.39, blue: 0.35)
    }

    var body: some View {
        GeometryReader { window in
            content(windowHeight: window.size.height)
        }
        .frame(minWidth: 335, minHeight: 260)
        .onPreferenceChange(OutputMeasurementKey.self, perform: fitOutput)
        .onAppear { editingSource = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusTranslationSource)) { _ in editingSource = true }
    }

    private func content(windowHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.sourceLanguage).font(.headline)
                Text("回车翻译 · ⇧↩ 换行")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.manualDirection != nil {
                    Button("恢复自动", action: model.resumeAutomaticDirection)
                        .font(.caption)
                        .buttonStyle(.link)
                        .help("根据当前原文重新判断翻译方向")
                }
                Button(action: model.swap) {
                    Image(systemName: "arrow.up.arrow.down").frame(width: 24, height: 20)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("交换原文和译文")
                .accessibilityLabel("交换语言")
            }

            TextEditor(text: $model.source)
                .scrollContentBackground(.hidden)
                .focused($editingSource)
                .accessibilityLabel("原文")
                .font(.system(size: 16))
                .padding(.top, 8)
                .padding(.horizontal, -5)
                .frame(minHeight: 65, maxHeight: 100)

            Divider().padding(.vertical, 12)

            HStack {
                Text(model.targetLanguage).font(.headline).foregroundStyle(ink)
                Spacer()
                if case .result = model.phase {
                    Button(action: model.copyResult) {
                        Label(model.copied ? "已复制" : "复制", systemImage: model.copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ink)
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .help("复制译文（⇧⌘C）")
                    .accessibilityLabel(model.copied ? "已复制" : "复制译文")
                }
            }
            .frame(height: 20)

            GeometryReader { viewport in
                ScrollView {
                    output
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 7)
                        .background {
                            if case let .result(text) = model.phase {
                                GeometryReader { body in
                                    Color.clear.preference(key: OutputMeasurementKey.self, value: OutputMeasurement(
                                        text: text, idealHeight: windowHeight + body.size.height - viewport.size.height
                                    ))
                                }
                            }
                        }
                }
            }
            .frame(minHeight: 64, maxHeight: .infinity)

            HStack {
                Text(model.shortcut.map { "\($0.label)  快捷翻译" } ?? "从菜单栏翻译")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !model.hasSelectionAccess, model.phase != .selectionSetup {
                    Button("启用选词", action: requestAccess)
                        .buttonStyle(.link)
                        .font(.caption)
                        .help("允许轻译读取前台应用的选中文字")
                }
                Spacer()
                Button("翻译", action: model.translate)
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .tint(ink)
                    .disabled(!model.canTranslate)
                    .help("回车翻译，Shift + 回车换行")
            }
            .padding(.top, 10)
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .padding(.bottom, 16)
    }

    @ViewBuilder private var output: some View {
        switch model.phase {
        case .idle:
            Text("译文").foregroundStyle(.tertiary).accessibilityHidden(true)
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("正在翻译…").foregroundStyle(.secondary)
            }
        case .selectionSetup:
            VStack(alignment: .leading, spacing: 8) {
                Text("允许轻译使用「辅助功能」，即可翻译其他应用中选中的文字。")
                    .font(.callout)
                HStack {
                    Button("允许选词翻译…", action: requestAccess)
                    Button("继续用剪贴板", action: useClipboard)
                }
            }
        case let .result(text):
            Text(verbatim: text)
                .font(.system(size: 17))
                .lineSpacing(3)
                .textSelection(.enabled)
                .accessibilityIdentifier("translation")
        case let .error(message):
            Text(message).foregroundStyle(.red).textSelection(.enabled)
        }
    }
}
