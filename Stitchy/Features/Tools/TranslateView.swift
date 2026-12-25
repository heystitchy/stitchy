// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import Translation

/// On-device translation with Apple's Translation framework (macOS 15+).
/// Languages download through macOS the first time; text never leaves the Mac.
@available(macOS 15.0, *)
struct TranslateView: View {
    @Environment(IslandModel.self) private var model
    @State private var input = ""
    @State private var output = ""
    @State private var error: String?
    @State private var target = Locale.Language(identifier: "en")
    @State private var configuration: TranslationSession.Configuration?
    @State private var working = false
    /// The language macOS recognised, and the text that was sent last.
    @State private var source: Locale.Language?
    @State private var translated = ""
    @State private var turned = false

    static let languages: [(String, String)] = [
        ("en", "English"), ("es", "Spanish"), ("fr", "French"), ("de", "German"), ("it", "Italian"), ("pt-BR", "Portuguese"),
        ("nl", "Dutch"), ("tr", "Turkish"), ("ru", "Russian"), ("uk", "Ukrainian"), ("pl", "Polish"), ("ar", "Arabic"),
        ("hi", "Hindi"), ("id", "Indonesian"), ("th", "Thai"), ("vi", "Vietnamese"), ("ja", "Japanese"), ("ko", "Korean"),
        ("zh-Hans", "Chinese (Simplified)"), ("zh-Hant", "Chinese (Traditional)"),
    ]

    var body: some View {
        HStack(spacing: 8) {
            pane(tint: .white.opacity(0.07)) {
                Text(source.map { Self.name(of: $0) } ?? "Detect language").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(source == nil ? Color.secondaryText : .white).lineLimit(1).contentTransition(.opacity)
                Spacer(minLength: 0)
                DockButton(symbol: input.isEmpty ? "doc.on.clipboard" : "xmark", help: input.isEmpty ? "Paste and translate" : "Clear") {
                    if input.isEmpty {
                        if let s = NSPasteboard.general.string(forType: .string) { input = s; translate() }
                    } else { input = ""; output = ""; source = nil; error = nil }
                }
            } content: {
                ZStack(alignment: .topLeading) {
                    if input.isEmpty {
                        Text("Type or paste text").font(font).foregroundStyle(Color.tertiaryText).padding(.leading, 5).allowsHitTesting(false)
                    }
                    TextEditor(text: $input).font(font).scrollContentBackground(.hidden)
                }
            }
            .overlay(alignment: .trailing) {
                // Sits on the seam between the two languages.
                Button(action: swap) {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 11, weight: .bold))
                        .rotationEffect(.degrees(turned ? 180 : 0))
                        .frame(width: 32, height: 32).background(Circle().fill(Color(white: 0.2)).strokeBorder(.black, lineWidth: 3))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle()).disabled(source == nil || output.isEmpty)
                .help("Swap languages").accessibilityLabel("Swap languages")
                .offset(x: 20)
            }
            .zIndex(1)
            pane(tint: .white.opacity(0.12)) {
                Spacer().frame(width: 8)
                languageMenu
                Spacer(minLength: 0)
                if working { LoadingRing(color: .white, animating: true).frame(width: 13, height: 13) }
                if !output.isEmpty {
                    CopyButton(compact: true) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(output, forType: .string)
                    }
                }
            } content: {
                IslandScroll(axis: .vertical) {
                    Text(error ?? (output.isEmpty ? "Runs on this Mac. macOS may download a language the first time." : output))
                        .font(output.isEmpty || error != nil ? .system(size: 11.5, weight: .medium) : font)
                        .foregroundStyle(error != nil ? .red : output.isEmpty ? Color.secondaryText : .white)
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 8)
                        .contentTransition(.opacity)
                }
            }
        }
        // Translates by itself once typing pauses.
        .task(id: input) {
            guard !input.isEmpty, input != translated else { return }
            try? await Task.sleep(for: .seconds(0.7))
            if !Task.isCancelled { translate() }
        }
        .onChange(of: model.translateRequest, initial: true) { _, text in
            guard let text else { return }
            input = text
            model.translateRequest = nil
            translate()
        }
        .translationTask(configuration) { session in
            let text = input
            // The framework hands the session to this closure only; it isn't shared elsewhere.
            nonisolated(unsafe) let session = session
            do {
                let response = try await session.translate(text)
                withAnimation(.easeOut(duration: 0.2)) { output = response.targetText }
                source = response.sourceLanguage
                error = nil
            } catch {
                self.error = "Couldn't translate: \(error.localizedDescription)"
            }
            working = false
        }
    }

    /// Short text is set large.
    private var font: Font { .system(size: max(input.count, output.count) < 60 ? 17 : 13, weight: .medium) }

    private func pane(tint: Color, @ViewBuilder header: () -> some View, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) { header() }.frame(height: 28)
            content().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var languageMenu: some View {
        Menu {
            ForEach(Self.languages, id: \.0) { code, name in
                Button(name) { target = Locale.Language(identifier: code); translate() }
            }
        } label: {
            HStack(spacing: 4) {
                Text(Self.name(of: target)).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(height: 28).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(PressableStyle()).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Translate to \(Self.name(of: target))")
    }

    private func swap() {
        guard let from = source, !output.isEmpty else { return }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.7)) { turned.toggle() }
        let text = output
        source = target
        target = from
        output = ""
        input = text
        translate()
    }

    private func translate() {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        working = true
        translated = input
        if configuration?.target == target {
            configuration?.invalidate()   // same languages: run again with the new text
        } else {
            configuration = TranslationSession.Configuration(source: nil, target: target)
        }
    }

    static func name(of language: Locale.Language) -> String {
        languages.first { Locale.Language(identifier: $0.0).minimalIdentifier == language.minimalIdentifier }?.1
            ?? Locale.current.localizedString(forIdentifier: language.minimalIdentifier) ?? language.minimalIdentifier
    }
}
