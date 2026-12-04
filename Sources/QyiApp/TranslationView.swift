import SwiftUI
import QyiCore

extension Notification.Name {
    static let focusTranslationSource = Notification.Name("QyiFocusTranslationSource")
}

struct OutputMeasurement: Equatable {
    enum Sizing: Equatable { case compact, reserve, fit(CGFloat) }
    let requestID: UUID
    let sizing: Sizing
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
    let fitOutput: (OutputMeasurement?) -> Void
    @FocusState private var editingSource: Bool
    @Environment(\.colorScheme) private var scheme

    private var ink: Color {
        scheme == .dark ? Color(red: 0.48, green: 0.83, blue: 0.76) : Color(red: 0.10, green: 0.39, blue: 0.35)
    }

    private var sourceCaption: String {
        switch model.inputSource {
        case .selection: "来自选区"
        case .clipboard: "来自剪贴板"
        case nil: "回车翻译 · ⇧↩ 换行"
        }
    }

    var body: some View {
        GeometryReader { window in
            VStack(alignment: .leading, spacing: 0) {
                sourceHeader
                TextEditor(text: $model.source)
                    .scrollContentBackground(.hidden)
                    .focused($editingSource)
                    .accessibilityLabel("原文")
                    .font(.system(size: 16))
                    .padding(.top, 5)
                    .padding(.horizontal, -5)
                    .frame(height: 58)

                resultCard(windowHeight: window.size.height)
                    .padding(.top, 6)

                footer.padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.top, 9)
            .padding(.bottom, 10)
        }
        .frame(minWidth: 335, minHeight: 218)
        .onPreferenceChange(OutputMeasurementKey.self, perform: fitOutput)
        .onAppear { editingSource = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusTranslationSource)) { _ in editingSource = true }
    }

    private var sourceHeader: some View {
        HStack(spacing: 8) {
            Text(model.sourceLanguage).font(.headline)
            Text(sourceCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("sourceOrigin")
            Spacer()
            if model.manualDirection != nil {
                Button("恢复自动", action: model.resumeAutomaticDirection)
                    .font(.caption)
                    .buttonStyle(.link)
                    .help("根据当前原文重新判断翻译方向")
            }
            Button(action: model.swap) {
                Image(systemName: "arrow.up.arrow.down")
                    .frame(width: 24, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("交换原文和译文")
            .accessibilityLabel("交换语言")
        }
        .frame(height: 21)
    }

    private func resultCard(windowHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.targetLanguage).font(.headline).foregroundStyle(ink)
                Spacer()
                if model.canLookUp {
                    Button(lookupLabel, action: model.toggleLookup)
                        .font(.caption)
                        .buttonStyle(.link)
                        .tint(ink)
                        .disabled(model.lookupState == .loading)
                        .accessibilityIdentifier("lookupWord")
                }
                if case .result = model.phase {
                    Button(action: model.copyResult) {
                        Label(model.copied ? "已复制" : "复制", systemImage: model.copied ? "checkmark" : "doc.on.doc")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ink)
                    .help("复制译文（⇧⌘C）")
                    .accessibilityLabel(model.copied ? "已复制" : "复制译文")
                }
            }
            .frame(height: 18)

            GeometryReader { viewport in
                ScrollView {
                    output
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 5)
                        .padding(.bottom, 2)
                        .background {
                            GeometryReader { body in
                                Color.clear.preference(key: OutputMeasurementKey.self, value:
                                    measurement(height: windowHeight + body.size.height - viewport.size.height))
                            }
                        }
                }
            }
            .frame(minHeight: 32)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ink.opacity(scheme == .dark ? 0.09 : 0.055))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(ink.opacity(0.16), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private func measurement(height: CGFloat) -> OutputMeasurement? {
        let sizing: OutputMeasurement.Sizing
        switch model.phase {
        case .streaming: sizing = .reserve
        case .result, .incomplete: sizing = .fit(height)
        case .idle, .error: sizing = .compact
        case .readingSelection, .loading: return nil
        }
        return OutputMeasurement(requestID: model.requestID, sizing: sizing)
    }

    private var lookupLabel: String {
        switch model.lookupState {
        case .open: "收起"
        case .failed: "重试查词"
        default: "查词"
        }
    }

    @ViewBuilder private var output: some View {
        if let text = model.phase.text {
            VStack(alignment: .leading, spacing: 7) {
                Text(verbatim: text)
                    .font(.system(size: 17))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("translation")
                if case let .incomplete(_, message) = model.phase {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                switch model.lookupState {
                case .closed: EmptyView()
                case .loading: Text("正在查询释义…").font(.caption).foregroundStyle(.secondary)
                case let .failed(message): Text(message).font(.caption).foregroundStyle(.secondary)
                case .open:
                    if let entry = model.entry {
                        DictionaryView(entry: entry, showsExamples: model.showsExamples) { model.showsExamples.toggle() }
                    }
                }
            }
        } else if case .idle = model.phase {
            Text("译文").foregroundStyle(.secondary).accessibilityHidden(true)
        } else if case let .error(message) = model.phase {
            Text(message).foregroundStyle(.red).textSelection(.enabled)
        } else {
            HStack(spacing: 7) {
                ProgressView().controlSize(.small)
                Text(model.phase == .readingSelection ? "正在读取选区…" : "正在翻译…").foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(model.shortcut.map { "\($0.label)  " + (model.usesServiceShortcut ? "翻译选词" : "快捷翻译") } ?? "从菜单栏翻译")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !model.hasSelectionAccess, !model.usesServiceShortcut {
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
    }
}

private struct DictionaryView: View {
    let entry: DictionaryEntry
    let showsExamples: Bool
    let toggleExamples: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            if let pronunciation = entry.pronunciation {
                Text(verbatim: pronunciation)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("音标 " + pronunciation)
            }
            ForEach(entry.senses.indices, id: \.self) { index in
                let sense = entry.senses[index]
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let pos = sense.partOfSpeech { Text(verbatim: pos).foregroundStyle(.secondary) }
                    Text(verbatim: sense.definition)
                }
            }
            if entry.senses.contains(where: { $0.example != nil }) {
                Button(action: toggleExamples) {
                    Label("例句", systemImage: showsExamples ? "chevron.down" : "chevron.right")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("lookupExamples")
                .accessibilityLabel(showsExamples ? "收起例句" : "展开例句")
                if showsExamples {
                    ForEach(entry.senses.indices, id: \.self) { index in
                        if let pair = entry.senses[index].example {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: pair.sourceText)
                                Text(verbatim: pair.translatedText).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, 12)
                        }
                    }
                }
            }
        }
        .font(.system(size: 13))
        .textSelection(.enabled)
    }
}
