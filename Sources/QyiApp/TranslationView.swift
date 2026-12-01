import SwiftUI

extension Notification.Name {
    static let focusTranslationSource = Notification.Name("QyiFocusTranslationSource")
}

struct TranslationView: View {
    @ObservedObject var model: TranslationModel
    @FocusState private var editingSource: Bool
    @Environment(\.colorScheme) private var scheme

    private var ink: Color {
        scheme == .dark ? Color(red: 0.48, green: 0.83, blue: 0.76) : Color(red: 0.10, green: 0.39, blue: 0.35)
    }

    var body: some View {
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
                .frame(minHeight: 65, maxHeight: .infinity)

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

            ScrollView {
                output
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 7)
            }
            .frame(minHeight: 64, maxHeight: .infinity)

            HStack {
                Text(model.shortcut.map { "\($0.label)  翻译剪贴板" } ?? "从菜单栏翻译剪贴板")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        .frame(minWidth: 335, minHeight: 260)
        .onAppear { editingSource = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusTranslationSource)) { _ in editingSource = true }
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
