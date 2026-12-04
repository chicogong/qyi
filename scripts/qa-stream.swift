import AppKit
import Combine
import Foundation
import QyiCore

// Compile alongside the app sources (excluding main.swift). The delegate, panel, view,
// model, and sizing code are the production implementation. Only the input transport varies.
@main
struct StreamWindowQA {
    static let clock = ContinuousClock()
    static let longText = String(repeating: "The public library opens on Saturday. ", count: 24)
    static let chunks = (0..<176).map { index in
        ["周六上午，", "图书馆", "开放了", "新的阅览室。", "读者可以", "在前台", "借阅图书，", "也能就地阅读。"][index % 8]
    }

    struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    @MainActor final class Times {
        var firstReceived: Double?
        var baseline = ProcessInfo.processInfo.systemUptime
        var now: Double { ProcessInfo.processInfo.systemUptime - baseline }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do { try await run() }
            catch {
                FileHandle.standardError.write(Data("QA failed: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
            app.terminate(nil)
        }
        app.run()
    }

    @MainActor static func run() async throws {
        guard CommandLine.arguments.count >= 4 else { throw Failure("usage: qa-stream mode light|dark output-folder [sample]") }
        let mode = CommandLine.arguments[1], theme = CommandLine.arguments[2]
        guard ["visual", "manual", "scroll", "edge", "live", "plain", "interactions"].contains(mode),
              ["light", "dark"].contains(theme) else { throw Failure("unknown test mode or appearance") }
        if ["live", "plain"].contains(mode), CommandLine.arguments.count < 5 { throw Failure("missing sample text file") }
        let folder = URL(fileURLWithPath: CommandLine.arguments[3], isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let times = Times()
        let live = mode == "live" || mode == "plain"
        let interactions = mode == "interactions"
        let client = HunyuanClient(deviceID: UserDefaults(suiteName: "io.github.chicogong.qyi")?.string(forKey: "anonymousDeviceID") ?? UUID().uuidString)
        let model = TranslationModel(translate: { text, direction, progress in
            if mode == "plain" { return try await client.translate(text, direction: direction) }
            if live || interactions {
                return try await client.translate(text, direction: direction) { update in
                    if case .append = update { await MainActor.run { if times.firstReceived == nil { times.firstReceived = times.now } } }
                    await progress(update)
                }
            }
            if text == "next" { return "本次选区" }
            await progress(.streamStarted)
            try await Task.sleep(for: .milliseconds(230))
            await MainActor.run { times.firstReceived = times.now }
            for (index, piece) in chunks.enumerated() {
                await progress(.append(piece))
                if index == 64 { try await Task.sleep(for: .seconds(1)) }
                try await Task.sleep(for: .milliseconds(11))
            }
            try await Task.sleep(for: .milliseconds(160))
            return chunks.joined()
        }, lookup: { try await client.lookup($0) })
        let delegate = AppDelegate(model: model)
        delegate.buildPanel()
        let panel = delegate.panel!
        panel.appearance = NSAppearance(named: theme == "dark" ? .darkAqua : .aqua)
        panel.setContentSize(NSSize(width: 480, height: 222))
        panel.center()
        delegate.showPanel()
        try await Task.sleep(for: .milliseconds(220))
        if interactions {
            try await checkControls(delegate: delegate, folder: folder)
            return
        }
        if mode == "edge", let screen = panel.screen {
            let usable = screen.visibleFrame
            panel.setFrame(NSRect(x: usable.maxX - 350, y: usable.minY + 4, width: 350, height: 250), display: true)
        }
        let windowID = panel.windowNumber
        var rows = ["time,phase,chars,x,top,width,height,visible,key,scroll"]
        var events: [String] = []
        var notifications = ["time,event,phase,chars,x,top,width,height,visible,key"]
        times.baseline = ProcessInfo.processInfo.systemUptime
        var subscriptions: Set<AnyCancellable> = []
        var latestPhase = "idle"
        var latestText = ""
        var publicationErrors = 0
        func record(_ event: String) {
            let f = panel.frame
            notifications.append(String(format: "%.5f,%@,%@,%d,%.1f,%.1f,%.1f,%.1f,%d,%d", times.now, event,
                                        latestPhase, latestText.count, f.minX, f.maxY, f.width, f.height,
                                        panel.isVisible ? 1 : 0, panel.isKeyWindow ? 1 : 0))
        }
        for (name, label) in [(NSWindow.didMoveNotification, "move"), (NSWindow.didResizeNotification, "resize"),
                              (NSWindow.didBecomeKeyNotification, "key"), (NSWindow.didResignKeyNotification, "resign")] {
            NotificationCenter.default.publisher(for: name, object: panel).sink { _ in record(label) }.store(in: &subscriptions)
        }
        panel.publisher(for: \.isVisible).sink { _ in record("visibility") }.store(in: &subscriptions)
        model.$phase.sink { phase in
            let text = phase.text ?? ""
            if !latestText.isEmpty && !text.hasPrefix(latestText) { publicationErrors += 1 }
            latestText = text
            switch phase {
            case .streaming: latestPhase = text.isEmpty ? "waiting" : "stream"
            case .result: latestPhase = "done"
            default: latestPhase = "pending"
            }
            record("phase")
        }.store(in: &subscriptions)
        var first: Double?, complete: Double?, submitted = false
        var expectedPrefix = "", prefixErrors = 0, frameNumber = 0
        let selection = NSPasteboard.withUniqueName()
        defer { selection.releaseGlobally() }
        var manualSize: CGSize?, manualScroll: CGFloat?
        let input = live ? try String(contentsOfFile: CommandLine.arguments[4], encoding: .utf8) : longText
        let start = clock.now
        var frameDeadline = start
        while times.now < 50 {
            let t = times.now
            if !submitted, t >= 0.12 {
                submitted = true
                events.append(String(format: "%.4f submit", t))
                selection.setString(input, forType: .string)
                var error: NSString?
                delegate.translateSelection(selection, userData: "automatic", error: &error)
                if let error { throw Failure(error as String) }
            }
            let state: String
            switch model.phase {
            case .idle: state = "idle"
            case .readingSelection: state = "reading"
            case .loading: state = "loading"
            case let .streaming(text): state = text.isEmpty ? "waiting" : "stream"
            case .result: state = "done"
            case .error(let msg), .incomplete(_, let msg): throw Failure(msg)
            }
            if let text = model.phase.text {
                if first == nil {
                    first = t
                    if live { try capture(panel, into: folder.appendingPathComponent("first.png")) }
                }
                if !text.hasPrefix(expectedPrefix) { prefixErrors += 1 }
                expectedPrefix = text
            } else if first != nil { prefixErrors += 1 }
            if state == "done", complete == nil {
                complete = t
                if live { try capture(panel, into: folder.appendingPathComponent("complete.png")) }
            }
            let scroll = resultScroll(panel.contentView)
            if ["manual", "scroll"].contains(mode), state == "stream", manualScroll == nil, let scroll,
               let document = scroll.documentView, document.bounds.height > scroll.contentView.bounds.height + 90 {
                let clip = scroll.contentView
                clip.scroll(to: CGPoint(x: clip.bounds.minX, y: clip.bounds.minY + 42))
                scroll.reflectScrolledClipView(clip)
                var rect = panel.frame
                if mode == "manual" {
                    rect.size.height += 12
                    rect.origin.y -= 12
                    panel.setFrame(rect, display: true)
                }
                manualSize = panel.frame.size
                manualScroll = scroll.documentVisibleRect.minY
                events.append(String(format: "%.4f manual scroll %.1f, resize %.1f",t,manualScroll!,rect.height))
            }
            let f = panel.frame
            rows.append(String(format:"%.4f,%@,%d,%.1f,%.1f,%.1f,%.1f,%d,%d,%.1f",t,state,
                               model.phase.text?.count ?? 0,f.minX,f.maxY,f.width,f.height,
                               panel.isVisible ? 1 : 0,panel.isKeyWindow ? 1 : 0,scroll?.documentVisibleRect.minY ?? 0))
            if mode == "visual" {
                try capture(panel, into: folder.appendingPathComponent(String(format: "%04d.png",frameNumber)))
            }
            frameNumber += 1
            if let complete, t > complete + 0.25 { break }
            frameDeadline += .milliseconds(25)
            if frameDeadline < clock.now { frameDeadline = clock.now }
            try await clock.sleep(until: frameDeadline)
        }
        guard let first, let complete, case let .result(value) = model.phase, !value.isEmpty else {
            throw Failure("missing complete visible result")
        }
        if !live, value != chunks.joined() { throw Failure("final text differs from fixture") }
        if let size = manualSize, let offset = manualScroll {
            guard panel.frame.size == size, abs((resultScroll(panel.contentView)?.documentVisibleRect.minY ?? -1000) - offset) <= 1 else {
                throw Failure("manual size or reading position changed")
            }
        } else if ["manual", "scroll"].contains(mode) { throw Failure("manual scroll fixture did not overflow") }
        guard prefixErrors == 0, panel.windowNumber == windowID else { throw Failure("visible text regressed or window replaced") }
        try (rows.joined(separator:"\n")+"\n").write(to: folder.appendingPathComponent("frames.csv"), atomically:true,encoding:.utf8)
        subscriptions.removeAll()
        guard publicationErrors == 0 else { throw Failure("a published state lost displayed text") }
        try (notifications.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("window-events.csv"),atomically:true,encoding:.utf8)
        let lag = times.firstReceived.map { String(format: "%.4f", first - $0) } ?? "n/a"
        let report = String(format:"first %.4f, complete %.4f", first, complete)
            + ", receive-to-sample \(lag), frames \(frameNumber), prefix errors \(prefixErrors + publicationErrors)"
        events.append(report)
        if !live {
            let finishedHeight = panel.frame.height
            guard let visible = panel.screen?.visibleFrame, visible.insetBy(dx: -1, dy: -1).contains(panel.frame) else {
                throw Failure("panel outside screen")
            }
            model.beginSelectionRead()
            try await Task.sleep(for: .milliseconds(100))
            model.translateIncoming(longText, from:.selection)
            try await Task.sleep(for:.milliseconds(450))
            guard panel.frame.height >= finishedHeight - 1 else { throw Failure("long-to-long collapsed") }
            model.translateIncoming("next",from:.selection)
            await model.request?.value
            try await Task.sleep(for:.milliseconds(200))
            guard panel.frame.height < finishedHeight else { throw Failure("short translation did not return to compact height") }
            guard model.phase == .result("本次选区") else { throw Failure("late text after replacement") }
            for (source, delay) in [(longText, 90), (longText, 460), ("next", 60)] {
                delegate.showPanel()
                model.translateIncoming(source,from:.selection)
                try await Task.sleep(for:.milliseconds(delay))
                guard let escape = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
                                                    windowNumber:windowID,context:nil,characters:"\u{1b}",
                                                    charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53) else { throw Failure("Escape creation failed") }
                panel.sendEvent(escape)
                try await Task.sleep(for:.milliseconds(180))
                let expected = source == "next" ? "本次选区" : nil
                guard !panel.isVisible, model.request == nil, model.phase.text == expected else { throw Failure("late text after Escape") }
            }
            events.append("Replaced in-flight request. Native panel Escape dismissed before first text, during reception, and after completion.")
        }
        try (events.joined(separator:"\n")+"\n").write(to:folder.appendingPathComponent("events.txt"),atomically:true,encoding:.utf8)
        print(mode,theme,report)
        panel.orderOut(nil)
    }

    @MainActor static func resultScroll(_ view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let scroll = view as? NSScrollView, !(scroll.documentView is NSTextView) { return scroll }
        for child in view.subviews {
            if let match = resultScroll(child) { return match }
        }
        return nil
    }

    @MainActor static func capture(_ panel: NSWindow, into url: URL) throws {
        guard let view = panel.contentView else { throw Failure("missing content view") }
        let rect = view.bounds
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(rect.width),pixelsHigh:Int(rect.height),
                                            bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                            colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0) else { throw Failure("bitmap allocation") }
        bitmap.size = rect.size
        view.cacheDisplay(in:rect,to:bitmap)
        guard let data = bitmap.representation(using:.png,properties:[:]) else { throw Failure("PNG encoding") }
        try data.write(to:url)
    }
}

extension StreamWindowQA {
    @MainActor static func checkControls(delegate: AppDelegate, folder: URL) async throws {
        let model = delegate.model, panel = delegate.panel!
        let board = NSPasteboard.general
        guard let backup = ClipboardSnapshot(from: board) else { throw Failure("could not preserve clipboard") }
        var ownedGeneration = board.changeCount
        defer {
            _ = backup.restore(to: board, replacing: ownedGeneration)
            panel.orderOut(nil)
        }
        func setClipboard(_ text: String?) throws {
            guard board.changeCount == ownedGeneration else { throw Failure("clipboard changed outside the test") }
            board.clearContents()
            if let text { board.setString(text, forType: .string) }
            ownedGeneration = board.changeCount
        }
        func key(_ code: UInt16, _ chars: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            guard let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:modifiers,timestamp:0,
                                               windowNumber:panel.windowNumber,context:nil,characters:chars,
                                               charactersIgnoringModifiers:chars,isARepeat:false,keyCode:code) else {
                throw Failure("key event")
            }
            return event
        }
        func control(_ match: (NSAccessibilityProtocol) -> Bool) -> NSAccessibilityProtocol? {
            guard let view = panel.contentView else { return nil }
            var pending: [Any] = [view]
            var seen = Set<ObjectIdentifier>()
            while let raw = pending.popLast() {
                guard let element = raw as? NSAccessibilityProtocol,
                      seen.insert(ObjectIdentifier(element)).inserted else { continue }
                if match(element) { return element }
                pending.append(contentsOf: element.accessibilityChildren() ?? [])
            }
            return nil
        }
        func click(x: CGFloat, fromTop y: CGFloat) throws {
            guard let view = panel.contentView else { throw Failure("missing native content view") }
            let point = view.convert(NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y), to: nil)
            for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with:kind,location:point,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                                     windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1) else {
                    throw Failure("mouse event")
                }
                NSApp.postEvent(event, atStart: false)
            }
        }
        let selection = NSPasteboard.withUniqueName()
        defer { selection.releaseGlobally() }
        let sentinel = "The red bicycle is next to the river."
        try setClipboard(sentinel)
        let words = ["bank", "charge"]
        for word in words {
            selection.clearContents()
            selection.setString(word, forType:.string)
            var message: NSString?
            delegate.translateSelection(selection,userData:"automatic",error:&message)
            await model.request?.value
            guard message == nil, model.inputSource == .selection, model.source == word, model.canLookUp,
                  case let .result(quick) = model.phase, board.string(forType:.string) == sentinel else {
                throw Failure("selection route failed for \(word)")
            }
            try await Task.sleep(for:.milliseconds(120))
            let compact = panel.frame.height
            if control({ $0.accessibilityIdentifier() == "lookupWord" })?.accessibilityPerformPress() != true {
                try click(x: panel.frame.width - 86, fromTop: 111)
            }
            try await Task.sleep(for:.milliseconds(110))
            guard model.lookupState == .loading, model.phase.text == quick else { throw Failure("lookup replaced quick text") }
            await model.lookupTask?.value
            try await Task.sleep(for:.milliseconds(160))
            guard model.lookupState == .open, let entry = model.entry, !entry.senses.isEmpty,
                  panel.frame.height > compact else { throw Failure("lookup did not expand a usable entry") }
            let beforeExamples = resultScroll(panel.contentView)?.documentView?.bounds.height ?? 0
            if control({ $0.accessibilityIdentifier() == "lookupExamples" })?.accessibilityPerformPress() != true {
                let h = panel.contentView!.bounds.height
                try click(x: 34, fromTop: h - 63)
            }
            try await Task.sleep(for:.milliseconds(260))
            let afterExamples = resultScroll(panel.contentView)?.documentView?.bounds.height ?? 0
            guard model.showsExamples, entry.senses.contains(where: { $0.example != nil }), afterExamples > beforeExamples + 10 else {
                throw Failure("example disclosure did not expand: " + String(describing: [beforeExamples,afterExamples,panel.contentView!.bounds.height]))
            }
            try capture(panel,into: folder.appendingPathComponent("\(word).png"))
            model.toggleLookup()
            try await Task.sleep(for:.milliseconds(130))
            guard abs(panel.frame.height - compact) <= 1 else { throw Failure("collapsed word height") }
            model.toggleLookup()
            guard model.lookupState == .open, model.lookupTask == nil else { throw Failure("reopen did not reuse entry") }
            print("lookup", word, quick, entry.senses.count, entry.pronunciation ?? "", "window and cache verified")
        }

        delegate.translateClipboard()
        await model.request?.value
        guard model.inputSource == .clipboard, model.source == sentinel, case let .result(translated) = model.phase,
              translated.contains("自行车") else { throw Failure("clipboard fallback") }
        try await Task.sleep(for:.milliseconds(100))
        guard board.changeCount == ownedGeneration else { throw Failure("clipboard changed outside the test") }
        let copiedByShortcut = panel.performKeyEquivalent(with: try key(8,"C",[.command,.shift]))
        guard copiedByShortcut else { throw Failure("copy shortcut not handled") }
        guard board.string(forType:.string) == translated else { throw Failure("copy returned wrong result") }
        ownedGeneration = board.changeCount
        try setClipboard(nil)
        delegate.translateClipboard()
        try await Task.sleep(for:.milliseconds(140))
        guard model.source.isEmpty, let editor = panel.firstResponder as? NSTextView, editor.isEditable else {
            throw Failure("manual input did not focus source editor")
        }
        editor.insertText("cat", replacementRange:NSRange(location:0,length:0))
        panel.sendEvent(try key(36,"\r",[.shift]))
        guard editor.string.contains("\n"), model.request == nil else { throw Failure("Shift Return did not insert newline") }
        try await Task.sleep(for: .milliseconds(150))
        guard model.source == editor.string else { throw Failure("previous edit still pending") }
        editor.setSelectedRange(NSRange(location:0,length:(editor.string as NSString).length))
        editor.setMarkedText("ni'hao", selectedRange:NSRange(location:6,length:0),replacementRange:editor.selectedRange())
        guard editor.hasMarkedText() else { throw Failure("native editor did not enter composition") }
        try await Task.sleep(for: .milliseconds(80))
        try capture(panel, into: folder.appendingPathComponent("composition.png"))
        guard editor.hasMarkedText(), panel.firstResponder === editor else {
            throw Failure("native composition changed before Return: " + String(editor.hasMarkedText()) + ", editor focused: " + String(panel.firstResponder === editor))
        }
        panel.sendEvent(try key(36,"\r"))
        guard model.request == nil else { throw Failure("translation started during composition") }
        editor.unmarkText()
        editor.insertText("你好",replacementRange:NSRange(location:0,length:(editor.string as NSString).length))
        try await Task.sleep(for:.milliseconds(75))
        panel.sendEvent(try key(36,"\r"))
        await model.request?.value
        guard model.source == "你好", case let .result(english) = model.phase, !english.isEmpty else {
            throw Failure("committed Return did not translate")
        }
        print("native Services, clipboard, manual focus, marked text, Shift Return and committed Return", english, "shortcut copy", copiedByShortcut)
    }
}
