// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// One page of the Settings window.
enum SettingsPane: String, CaseIterable, Identifiable {
    case general, island, activities
    case features, music, focus, weather, communication, clipboard, launcher, extensions, store
    case privacy

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .island: "Island"
        case .activities: "Live Activities"
        case .features: "Features"
        case .music: "Music"
        case .focus: "Focus & Timers"
        case .weather: "Weather"
        case .communication: "Calls & Messages"
        case .clipboard: "Clipboard & Shelf"
        case .launcher: "Launcher"
        case .extensions: "Extensions"
        case .store: "Store"
        case .privacy: "Privacy & Security"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .island: "capsule.fill"
        case .activities: "square.stack.3d.up.fill"
        case .features: "square.grid.2x2.fill"
        case .music: "music.note"
        case .focus: "timer"
        case .weather: "cloud.sun.fill"
        case .communication: "bubble.left.fill"
        case .clipboard: "doc.on.clipboard.fill"
        case .launcher: "magnifyingglass"
        case .extensions: "puzzlepiece.extension.fill"
        case .store: "bag.fill"
        case .privacy: "hand.raised.fill"
        }
    }

    var tint: Color {
        switch self {
        case .general: .gray
        case .island: .accentBlue
        case .activities: .mint
        case .features: .blue
        case .music: .red
        case .focus: .indigo
        case .weather: .cyan
        case .communication: .green
        case .clipboard: .teal
        case .launcher: .gray
        case .extensions: Color(red: 0x17 / 255, green: 0x2B / 255, blue: 0x45 / 255)
        case .store: .orange
        case .privacy: .blue
        }
    }

    var subtitle: String {
        switch self {
        case .general: "Startup, display and the launcher shortcut."
        case .island: "Size, position, glass and how the island opens."
        case .activities: "What the compact island shows while things happen."
        case .features: "Turn each part of Stitchy on or off."
        case .music: "Now Playing, lyrics and Spotify's Up Next queue."
        case .focus: "Focus status, Pomodoro lengths and meeting reminders."
        case .weather: "Forecasts and rain alerts from Open-Meteo."
        case .communication: "Mirror Messages, FaceTime and Phone banners."
        case .clipboard: "Clipboard history and the File Shelf."
        case .launcher: "Apps, folders and Shortcuts you can launch."
        case .extensions: "Island tabs you build from any JSON API."
        case .store: "Extensions shared by the Stitchy community."
        case .privacy: "Touch ID, permissions and what leaves your Mac."
        }
    }

    /// Extra words the sidebar search matches, so "lyrics" finds Music.
    var keywords: String {
        switch self {
        case .general: "login startup launch display screen monitor hotkey shortcut keyboard reset version"
        case .island: "notch width height size glass dynamic offset gap position lock screen full screen hover click haptic animation visualizer expand collapse style"
        case .activities: "compact bubbles timer stopwatch downloads airdrop camera microphone agents codex claude priority"
        case .features: "alerts feed calendar battery camera guard hud volume shelf shake downloads notes timers tools calculator breaks bluetooth drives window snapping dock previews xcode build agent ai usage"
        case .music: "spotify apple music lyrics lrclib track artwork controls automation queue up next client"
        case .focus: "do not disturb pomodoro break session calendar meeting reminder shortcuts"
        case .weather: "fahrenheit celsius rain temperature open-meteo forecast"
        case .communication: "messages facetime phone notifications banners previews accessibility"
        case .clipboard: "history paste copy concealed exclude apps shelf screenshots previews folder tracked"
        case .launcher: "apps folders shortcuts search items"
        case .extensions: "json api import export tab custom"
        case .store: "store catalog community download install update extensions discover"
        case .privacy: "touch id lock password authentication permissions accessibility screen recording camera microphone bluetooth network lyrics weather"
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || title.localizedCaseInsensitiveContains(q) || keywords.localizedCaseInsensitiveContains(q)
    }

    static let groups: [(String, [SettingsPane])] = [
        ("Stitchy", [.general, .island, .activities]),
        ("Features", [.features, .music, .focus, .weather, .communication, .clipboard, .launcher, .extensions, .store]),
        ("Security", [.privacy]),
    ]
}

/// Sidebar + detail. The detail swaps pages with a short spring; Reduce Motion cross-fades only.
struct SettingsRootView: View {
    @State private var selection: SettingsPane = .general
    @State private var query = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                let groups = SettingsPane.groups.map { ($0.0, $0.1.filter { $0.matches(query) }) }.filter { !$0.1.isEmpty }
                ForEach(groups, id: \.0) { group in
                    Section(group.0) {
                        ForEach(group.1) { pane in
                            Label { Text(pane.title) } icon: { PaneTile(pane: pane, size: 20) }
                                .tag(pane)
                        }
                    }
                }
            }
            .overlay {
                if !SettingsPane.allCases.contains(where: { $0.matches(query) }) {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search")
            .onChange(of: query) {
                // Jump to the first match so typing then pressing nothing still shows something useful.
                if let first = SettingsPane.allCases.first(where: { $0.matches(query) }), !selection.matches(query) {
                    selection = first
                }
            }
            .frame(minWidth: 230, idealWidth: 240)
            .navigationSplitViewColumnWidth(min: 230, ideal: 240, max: 280)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            ZStack {
                page(selection)
                    .id(selection)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 12)).combined(with: .scale(scale: 0.99, anchor: .top)),
                        removal: .opacity))
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.38, bounce: 0.18), value: selection)
            .navigationTitle(selection.title)
        }
        .frame(minWidth: 720, minHeight: 480)
    }

    @ViewBuilder private func page(_ pane: SettingsPane) -> some View {
        switch pane {
        case .general: GeneralSettingsView()
        case .island: IslandSettingsView()
        case .activities: ActivitiesSettingsView()
        case .features: FeaturesSettingsView()
        case .music: MusicSettingsView()
        case .focus: FocusTimersSettingsView()
        case .weather: SettingsPage(.weather) { WeatherSettings() }
        case .communication: SettingsPage(.communication) { CommunicationSettings() }
        case .clipboard: ClipboardSettingsView()
        case .launcher: LauncherSettingsView()
        case .extensions: ExtensionsSettingsView()
        case .store: StoreSettingsView()
        case .privacy: PrivacySettingsView()
        }
    }
}

/// A grouped form that opens with the pane's hero row, like System Settings.
struct SettingsPage<Content: View>: View {
    let pane: SettingsPane
    @ViewBuilder var content: Content

    init(_ pane: SettingsPane, @ViewBuilder content: () -> Content) {
        self.pane = pane
        self.content = content()
    }

    var body: some View {
        Form {
            Section { PaneHero(pane: pane) }
            content
        }
        .formStyle(.grouped)
    }
}

private struct PaneHero: View {
    let pane: SettingsPane
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 14) {
            PaneTile(pane: pane, size: 44)
                .symbolEffect(.bounce, options: .nonRepeating, value: appeared && !reduceMotion)
            VStack(alignment: .leading, spacing: 3) {
                Text(pane.title).font(.title2.weight(.semibold))
                Text(pane.subtitle).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .onAppear { appeared = true }
    }
}

/// Rounded, gradient-filled icon tile used in the sidebar and page headers.
struct PaneTile: View {
    let pane: SettingsPane
    var size: CGFloat

    var body: some View {
        IconTile(symbol: pane.symbol, tint: pane.tint, size: size)
    }
}

struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat
    var active = true

    var body: some View {
        SymbolIcon(name: symbol, size: size * 0.5)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background((active ? tint : Color.gray.opacity(0.55)).gradient,
                        in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: size * 0.04, y: size * 0.02)
    }
}

/// A feature switch: the tile fills with colour and bounces when the feature turns on.
struct FeatureRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let detail: String
    @Binding var isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Toggle(isOn: $isOn.animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.2))) {
            HStack(spacing: 10) {
                IconTile(symbol: symbol, tint: tint, size: 26, active: isOn)
                    .scaleEffect(isOn || reduceMotion ? 1 : 0.92)
                    .symbolEffect(.bounce, options: .nonRepeating, value: isOn && !reduceMotion)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Coloured status capsule for permission rows.
struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color == .secondary ? Color.gray : color).frame(width: 6, height: 6)
            Text(text).font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(.quaternary.opacity(0.6), in: Capsule())
        .contentTransition(.opacity)
    }
}

extension View {
    /// Animates rows that appear or disappear with a setting, unless Reduce Motion is on.
    func settingsReveal<V: Equatable>(_ value: V, reduceMotion: Bool) -> some View {
        animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.1), value: value)
    }
}
