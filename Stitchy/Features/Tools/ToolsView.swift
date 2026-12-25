// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

/// Tools tab: Calculator, Developer toolkit, Capture, Translate and Prompter.
struct ToolsView: View {
    @Environment(IslandModel.self) private var model
    enum Mode: Hashable { case calculator, developer, capture, translate, prompter }
    @State private var mode: Mode

    init(mode: Mode = .calculator) { _mode = State(initialValue: mode) }

    static var modes: [IconTabs<Mode>.Tab] {
        var list: [IconTabs<Mode>.Tab] = [
            .init(value: .calculator, title: "Calculator", symbol: "plus.forwardslash.minus"),
            .init(value: .developer, title: "Developer", symbol: "curlybraces"),
            .init(value: .capture, title: "Capture", symbol: "viewfinder"),
        ]
        if #available(macOS 15.0, *) { list.append(.init(value: .translate, title: "Translate", symbol: "character.bubble.fill")) }   // Translation framework
        list.append(.init(value: .prompter, title: "Prompter", symbol: "text.aligncenter"))
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            IconTabs(tabs: Self.modes, selection: $mode)
            Group {
                switch mode {
                case .calculator: CalculatorView()
                case .developer: DevToolsView()
                case .capture: CaptureView()
                case .translate:
                    if #available(macOS 15.0, *) { TranslateView() }
                case .prompter: TeleprompterView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .transition(.blurReplace)
        }
        .onChange(of: model.translateRequest, initial: true) { _, text in if text != nil { mode = .translate } }
    }
}

// MARK: - Calculator

private struct CalculatorView: View {
    @Environment(AppSettings.self) private var settings
    @State private var expression = ""
    @State private var scientific = false
    @State private var degrees = false
    @State private var history: [Entry] = []
    @State private var justEvaluated = false

    struct Entry: Codable, Hashable { var expression: String; var result: String }
    private static let historyKey = "calculatorHistory"

    private var preview: String? {
        guard !expression.isEmpty, let v = try? Calculator(degrees: degrees).evaluate(expression) else { return nil }
        return Calculator.format(v)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 6) {
                display
                keypad
            }
            // The scientific keys need the room, so the history steps aside for them.
            if !scientific {
                historyList.frame(width: 136).transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onAppear { history = settings.data([Entry].self, key: Self.historyKey) ?? [] }
    }

    // Apple Calculator colours: grey function keys, dark digits, orange operators.
    private static let orange = Color(red: 1, green: 0x9F / 255, blue: 0x0A / 255)
    private static let functionGrey = Color(white: 0.34)
    private static let digitGrey = Color(white: 0.17)

    private var display: some View {
        HStack(alignment: .center, spacing: 6) {
            DockButton(symbol: "function", help: scientific ? "Basic keypad" : "Scientific keypad", active: scientific) {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) { scientific.toggle() }
            }
            VStack(alignment: .trailing, spacing: -2) {
                TextField("", text: $expression)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.secondaryText)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(evaluate)
                    .accessibilityLabel("Expression")
                Text(preview ?? (expression.isEmpty ? "0" : " "))
                    .font(.system(size: 31, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(justEvaluated || expression.isEmpty ? .white : .white.opacity(0.7))
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .contentTransition(.numericText())
                    .textSelection(.enabled)
            }
        }
        .frame(height: 44)
        .animation(.snappy, value: preview)
    }

    private var keypad: some View {
        let basic: [[String]] = [["7", "8", "9", "÷", expression.isEmpty ? "AC" : "C"], ["4", "5", "6", "×", "⌫"], ["1", "2", "3", "−", "( )"], ["0", ".", "%", "+", "="]]
        let sci: [[String]] = [["sin", "cos", "tan", "π", "e"], ["asin", "acos", "atan", "ln", "log"], ["x²", "x³", "^", "√", "!"], ["1/x", "10ˣ", "abs", "Ans", degrees ? "DEG" : "RAD"]]
        return HStack(spacing: 8) {
            // The scientific keys slide out from behind the number pad, which stays where your hand is.
            if scientific { keys(sci).transition(.move(edge: .trailing).combined(with: .opacity)) }
            keys(basic).zIndex(1)
        }
    }

    private func keys(_ rows: [[String]]) -> some View {
        VStack(spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row, id: \.self) { key in keyButton(key) }
                }
            }
        }
    }

    private func keyButton(_ key: String) -> some View {
        let isOperator = ["÷", "×", "−", "+", "="].contains(key)
        let isDigit = key.count == 1 && (key.first!.isNumber || key == ".")
        // Like Calculator, the last operator typed stays highlighted (inverted) until the next key.
        let selected = isOperator && key != "=" && expression.last.map(String.init) == key
        let fill: Color = isOperator ? (selected ? .white : Self.orange) : isDigit ? Self.digitGrey : Self.functionGrey
        return Button { press(key) } label: {
            Text(key)
                .font(.system(size: key.count > 2 && key != "( )" ? 11 : isOperator ? 18 : 15, weight: .medium, design: .rounded))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(selected ? Self.orange : .white)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fill))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(key == "⌫" ? "Delete" : key == "( )" ? "Bracket" : key)
    }

    private func press(_ key: String) {
        // A digit after "=" starts a new sum; an operator carries on from the result.
        if justEvaluated, key.first!.isNumber, key.count == 1 { expression = "" }
        justEvaluated = false
        switch key {
        case "C", "AC": expression = ""
        case "⌫": if !expression.isEmpty { expression.removeLast() }
        case "=": evaluate()
        case "( )": expression += Calculator.bracket(after: expression)
        case "RAD", "DEG": degrees.toggle()
        case "Ans": expression += history.first?.result ?? ""
        case "sin", "cos", "tan", "asin", "acos", "atan", "ln", "log", "abs": expression += key + "("
        case "√": expression += "√("
        case "x²": expression += "^2"
        case "x³": expression += "^3"
        case "1/x": expression = expression.isEmpty ? "1÷" : "1÷(" + expression + ")"
        case "10ˣ": expression += "10^"
        default: expression += key
        }
    }

    private func evaluate() {
        guard let result = preview else { return }
        let entry = Entry(expression: expression, result: result)
        history.insert(entry, at: 0)
        history = Array(history.prefix(30))
        settings.setData(history, key: Self.historyKey)
        withAnimation(.snappy) { justEvaluated = true }
        expression = result
    }

    private var historyList: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("History").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color.secondaryText)
                Spacer()
                if !history.isEmpty {
                    Button {
                        withAnimation(.snappy) { history = [] }
                        settings.setData(history, key: Self.historyKey)
                    } label: { Image(systemName: "trash").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Color.secondaryText) }
                    .buttonStyle(.plainHit).help("Clear history").accessibilityLabel("Clear history")
                }
            }
            .frame(height: 20)
            if history.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "equal").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.tertiaryText)
                    Text("Answers land here").font(DS.caption).foregroundStyle(Color.tertiaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                IslandScroll(axis: .vertical) {
                    VStack(spacing: 3) {
                        ForEach(Array(history.enumerated()), id: \.offset) { _, entry in
                            Button { expression = entry.result; justEvaluated = true } label: {
                                VStack(alignment: .trailing, spacing: 0) {
                                    Text(entry.expression).font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(Color.secondaryText)
                                    Text(entry.result).font(.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit())
                                }
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.06)))
                                .modifier(HoverHighlight(cornerRadius: 11))
                            }
                            .buttonStyle(.plainHit)
                            .help("Use \(entry.result)")
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }
}

// MARK: - Developer toolkit

private struct DevToolsView: View {
    @State private var tool: DevTool = .jsonFormat
    @State private var input = ""
    @State private var output: DevTool.Output?
    @Namespace private var ns

    private var family: DevTool.Family { DevTool.families.first { $0.tools.contains(tool) } ?? DevTool.families[0] }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // Every tool one click away.
            Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                ForEach(0..<3, id: \.self) { row in
                    GridRow { ForEach(DevTool.families[row * 3..<row * 3 + 3]) { tile($0).cascade(row) } }
                }
            }
            .frame(width: 172)
            VStack(spacing: 6) {
                inputField
                result
            }
        }
        .onAppear { run() }
    }

    private func tile(_ f: DevTool.Family) -> some View {
        let on = family == f
        return Button { choose(f.tools[0]) } label: {
            VStack(spacing: 5) {
                Image(systemName: f.symbol).font(.system(size: 14, weight: .semibold)).frame(height: 16)
                Text(f.title).font(.system(size: 10.5, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white.opacity(on ? 1 : 0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
                shape.fill(.white.opacity(0.07))
                if on { shape.fill(.white.opacity(0.18)).matchedGeometryEffect(id: "tool", in: ns) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choose(_ t: DevTool) {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { tool = t }
        run()
    }

    private var inputField: some View {
        ZStack(alignment: .topLeading) {
            if input.isEmpty {
                Text(tool.placeholder).font(.system(size: 11.5)).foregroundStyle(Color.tertiaryText)
                    .padding(.leading, 5).padding(.trailing, 30).allowsHitTesting(false)
            }
            TextEditor(text: $input)
                .font(.system(size: 11.5, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(.trailing, 28)
                .onChange(of: input) { _, _ in if tool != .uuid { run() } }
        }
        .padding(8)
        .frame(height: 58)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(alignment: .topTrailing) {
            DockButton(symbol: input.isEmpty ? "doc.on.clipboard" : "xmark", help: input.isEmpty ? "Paste. The right tool is picked for you." : "Clear") {
                if input.isEmpty { paste() } else { input = ""; run() }
            }
            .padding(5)
        }
    }

    /// Pasting picks the tool that fits, unless the current one already does.
    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        input = String(text.prefix(200_000))
        if let fit = DevTool.detect(input), !family.tools.contains(fit) || family.tools.count > 1 { choose(fit) } else { run() }
    }

    private var result: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                if family.tools.count > 1 {
                    ForEach(family.tools) { t in
                        Chip(title: t.direction, active: t == tool) { choose(t) }
                    }
                } else {
                    Text(tool.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color.secondaryText)
                }
                Spacer(minLength: 0)
                if tool == .uuid || tool == .timestamp { DockButton(symbol: "arrow.clockwise", help: tool == .uuid ? "New UUID" : "Now") { if tool == .timestamp { input = "" }; run() } }
                if copyable { CopyButton(compact: true, action: copy).transition(.scale(scale: 0.6).combined(with: .opacity)) }
            }
            .frame(height: 28)
            outputView.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(8)
        .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        .animation(.spring(response: 0.3, dampingFraction: 0.84), value: copyable)
    }

    private var copyable: Bool { if case .text? = output { true } else { false } }

    @ViewBuilder private var outputView: some View {
        switch output {
        case .error(let message)?:
            Label(message, systemImage: "exclamationmark.circle.fill").font(.system(size: 11, weight: .medium)).foregroundStyle(.red)
        case .text(let text)? where tool == .qr:
            if let image = DevTool.qrImage(text, size: 160) {
                Image(nsImage: image).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit)
                    .padding(4).background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .frame(maxWidth: .infinity)
                    .onDrag { NSItemProvider(object: image) }.help("Drag it out, or copy it")
            }
        case .text(let text)?:
            HStack(alignment: .top, spacing: 8) {
                if tool == .color, let swatch {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(swatch).strokeBorder(.white.opacity(0.2), lineWidth: 0.75)
                        .frame(width: 46, height: 46)
                }
                IslandScroll(axis: .vertical) {
                    Text(text).font(.system(size: tool == .uuid ? 10 : 11, weight: tool == .uuid ? .semibold : .regular, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case nil:
            Text("Paste or type above").font(.system(size: 11)).foregroundStyle(Color.tertiaryText)
        }
    }

    private var swatch: Color? {
        guard case .text(let text)? = output, let hex = text.split(separator: "\n").first?.suffix(6), let v = UInt32(hex, radix: 16) else { return nil }
        return Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }

    private func run() {
        if tool != .uuid, tool != .timestamp, input.isEmpty { output = nil; return }
        output = tool.run(input)
    }

    private func copy() {
        guard case .text(let text)? = output else { return }
        NSPasteboard.general.clearContents()
        if tool == .qr {
            if let image = DevTool.qrImage(text, size: 600) { NSPasteboard.general.writeObjects([image]) }
        } else {
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}

// MARK: - Capture

private struct CaptureView: View {
    @Environment(AppServices.self) private var services
    @Environment(Dictation.self) private var dictation
    @Environment(CaptureService.self) private var capture
    @Environment(IslandModel.self) private var model
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                CaptureTile(title: "Grab Text", symbol: "text.viewfinder", tint: .accent, wide: true) {
                    model.collapse()
                    Task { await capture.captureTextFromScreen() }
                }
                .help("Select part of the screen; its text is copied.").cascade(0)
                CaptureTile(title: "Annotate", symbol: "pencil.tip.crop.circle", tint: .yellow) {
                    model.collapse()
                    Task { if let url = await capture.captureRegion() { services.annotator.open(url, deleteSourceOnClose: true) } }
                }
                .help("Capture part of the screen and draw on it").cascade(1)
                CaptureTile(title: "Cut Out", symbol: "scissors", tint: .teal) {
                    choose(["public.image"]) { url in Task { await capture.removeBackground(url) } }
                }
                .help("Cut the subject out of a picture").cascade(2)
                CaptureTile(title: "Read File", symbol: "doc.text.magnifyingglass", tint: .indigo) {
                    choose(["public.image", "com.adobe.pdf"]) { url in Task { await capture.copyText(from: url) } }
                }
                .help("Copy the text in an image or PDF").cascade(3)
                CaptureTile(title: "Mirror", symbol: "web.camera", tint: .green) {
                    model.collapse()
                    services.cameraMirror.toggle()
                }
                .help("See yourself in the camera").cascade(4)
            }
            .frame(height: 78)
            result.cascade(5)
        }
    }

    private var isEmpty: Bool { !dictation.isRecording && capture.lastText == nil }

    /// What was read last, live dictation, and where to drop a picture.
    private var result: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { withAnimation(.snappy) { dictation.toggle() } } label: {
                Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill").font(.system(size: 16, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(dictation.isRecording ? Color.red : .white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .help(dictation.isRecording ? "Stop" : "Dictate").accessibilityLabel(dictation.isRecording ? "Stop dictating" : "Dictate")
            VStack(alignment: .leading, spacing: 3) {
                Text(heading).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(targeted ? .white : Color.secondaryText).contentTransition(.opacity)
                IslandScroll(axis: .vertical) {
                    Text(message)
                        .font(.system(size: isEmpty ? 11 : 12.5, weight: .medium)).foregroundStyle(isEmpty ? Color.tertiaryText : .white)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let text = capture.lastText, !dictation.isRecording {
                VStack(spacing: 5) {
                    CopyButton(compact: true) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                    }
                    if #available(macOS 15.0, *) {
                        DockButton(symbol: "character.bubble", help: "Translate it") { model.translateRequest = text }
                    }
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous)
            .fill(targeted ? .white.opacity(0.16) : .white.opacity(0.06))
            .strokeBorder(targeted ? Color.accent : .clear, lineWidth: 2))
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: targeted)
        .modifier(CaptureDrop(targeted: $targeted))
    }

    private var heading: String {
        if targeted { return "Let go to read its text" }
        if dictation.isRecording { return dictation.isOnDevice ? "Listening on this Mac" : "Listening" }
        return capture.isWorking ? "Reading…" : capture.lastText == nil ? "Dictate, or drop a picture" : "Copied"
    }

    private var message: String {
        if dictation.isRecording { return dictation.transcript.isEmpty ? "Speak now…" : dictation.transcript }
        return capture.lastText ?? dictation.lastError ?? capture.lastError ?? "The text from an image, a PDF or your voice shows here and is copied for you."
    }

    /// Open panel for one file. The island panel can't host a sheet, so Stitchy activates first.
    private func choose(_ types: [String], then: @escaping (URL) -> Void) {
        model.collapse()
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types.compactMap { UTType($0) }
        panel.allowsMultipleSelection = false
        panel.begin { response in
            if response == .OK, let url = panel.url { then(url) }
        }
    }
}

/// A big button: its icon above its name, on a surface lit in its color.
private struct CaptureTile: View {
    let title: String
    let symbol: String
    let tint: Color
    var wide = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: DS.wellRadius, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: symbol).font(.system(size: wide ? 22 : 17, weight: .semibold)).foregroundStyle(wide ? .white : tint)
                    .scaleEffect(hovering ? 1.12 : 1, anchor: .bottomLeading)
                Spacer(minLength: 0)
                Text(title).font(.system(size: wide ? 13.5 : 10.5, weight: .semibold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(.white)
            .padding(wide ? 12 : 10)
            .frame(maxWidth: wide ? .infinity : nil, maxHeight: .infinity, alignment: .leading)
            .frame(width: wide ? nil : 72, alignment: .leading)
            .background {
                if wide {
                    shape.fill(.white.opacity(hovering ? 0.2 : 0.15))
                } else {
                    shape.fill(.white.opacity(0.07))
                    shape.fill(RadialGradient(colors: [tint.opacity(hovering ? 0.4 : 0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 80))
                }
            }
            .overlay(shape.strokeBorder(.white.opacity(hovering ? 0.24 : 0.09), lineWidth: 0.75))
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .animation(.spring(duration: 0.28, bounce: 0.4), value: hovering)
    }
}

private struct CaptureDrop: ViewModifier {
    @Binding var targeted: Bool
    @Environment(CaptureService.self) private var capture

    func body(content: Content) -> some View {
        if SnapshotRenderer.isRendering {
            content
        } else {
            content.dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                Task { await capture.copyText(from: url) }
                return true
            } isTargeted: { targeted = $0 }
        }
    }
}
