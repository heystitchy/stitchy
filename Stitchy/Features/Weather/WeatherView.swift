// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct WeatherView: View {
    @Environment(WeatherService.self) private var weather
    @Environment(AppSettings.self) private var settings
    @State private var choosing = false

    var body: some View {
        Group {
            if !settings.weatherEnabled || weather.place == nil || choosing {
                LocationPicker(done: { choosing = false })
            } else if let c = weather.current {
                forecast(c)
            } else if case .failed(let m) = weather.status {
                VStack(spacing: 8) {
                    Text(m).font(.system(size: 12)).foregroundStyle(Color.secondaryText)
                    PillButton(title: "Try Again") { Task { await weather.refresh() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                LoadingRing(color: .secondaryLabelColor, animating: true).frame(width: 16, height: 16).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func forecast(_ c: WeatherService.Current) -> some View {
        WeatherPanel(current: c, choose: { choosing = true })
    }
}

/// Weather in Stitchy's style: a sky-tinted card with the conditions now, a
/// temperature curve for the next hours and a week of range bars. Fits without scrolling.
private struct WeatherPanel: View {
    let current: WeatherService.Current
    let choose: () -> Void
    @Environment(WeatherService.self) private var weather
    @Environment(AppSettings.self) private var settings
    /// The hour under the pointer: the card shows that hour until you move away.
    @State private var peek: Int?

    var body: some View {
        let hours = Array(weather.hours.prefix(7))
        HStack(alignment: .top, spacing: 14) {
            hero(peek.flatMap { hours.indices.contains($0) && $0 > 0 ? hours[$0] : nil }).frame(width: 156).cascade(0)
            VStack(alignment: .leading, spacing: 10) {
                HourlyCurve(hours: hours, peek: $peek).cascade(1)
                WeekBars(days: Array(weather.days.prefix(7))).cascade(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .foregroundStyle(.white)
    }

    private func hero(_ hour: WeatherService.Hour?) -> some View {
        let code = hour?.code ?? current.code
        let d = WeatherService.describe(code, isDay: current.isDay)
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: choose) {
                HStack(spacing: 3) {
                    Image(systemName: "location.fill").font(.system(size: 8))
                    Text(weather.place?.name.components(separatedBy: ",").first ?? "").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)).opacity(0.6)
                }
            }
            .buttonStyle(.plainHit)
            .help("Change location")
            HStack(alignment: .top, spacing: 2) {
                Text("\(Int((hour?.temperature ?? current.temperature).rounded()))°").font(.system(size: 50, weight: .thin, design: .rounded))
                    .contentTransition(.numericText(value: hour?.temperature ?? current.temperature))
                Spacer(minLength: 0)
                Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.system(size: 24)).padding(.top, 10)
                    .contentTransition(.symbolEffect(.replace))
            }
            Text(d.text).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            if let hour {
                Text(hour.time.formatted(date: .omitted, time: .shortened) + (hour.rain.map { "  ·  \($0)% rain" } ?? ""))
                    .font(.system(size: 11, weight: .medium)).opacity(0.7).lineLimit(1)
            } else if let today = weather.days.first {
                Text("H \(Int(today.high.rounded()))°  L \(Int(today.low.rounded()))°")
                    .font(.system(size: 11, weight: .medium)).opacity(0.7)
            }
            Spacer(minLength: 6)
            HStack(spacing: 10) {
                stat("thermometer.medium", "\(Int(current.feelsLike.rounded()))°", "Feels like")
                stat("humidity.fill", "\(current.humidity)%", "Humidity")
                stat("wind", "\(Int(current.wind.rounded()))", settings.weatherFahrenheit ? "Wind, mph" : "Wind, km/h")
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
        .background {
            ZStack {
                Rectangle().fill(Self.sky(code, isDay: current.isDay))
                SkyView(scene: SkyView.scene(code, isDay: current.isDay))
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: hour?.time)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }

    private func stat(_ symbol: String, _ value: String, _ help: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 9)).opacity(0.7)
            Text(value).font(.system(size: 10.5, weight: .semibold).monospacedDigit())
        }
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(help) \(value)")
    }

    /// A sky for the conditions: blue for a clear day, indigo at night, slate for cloud and rain.
    static func sky(_ code: Int, isDay: Bool) -> LinearGradient {
        let (top, bottom): (Color, Color) = switch code {
        case 0, 1 where isDay: (Color(red: 0.2, green: 0.47, blue: 0.9), Color(red: 0.09, green: 0.27, blue: 0.62))
        case 0, 1: (Color(red: 0.13, green: 0.14, blue: 0.36), Color(red: 0.05, green: 0.06, blue: 0.18))
        case 2, 3, 45, 48: isDay ? (Color(red: 0.36, green: 0.43, blue: 0.53), Color(red: 0.19, green: 0.24, blue: 0.32))
                                 : (Color(red: 0.2, green: 0.23, blue: 0.3), Color(red: 0.09, green: 0.1, blue: 0.15))
        case 71...77, 85, 86: (Color(red: 0.47, green: 0.55, blue: 0.66), Color(red: 0.25, green: 0.31, blue: 0.4))
        default: (Color(red: 0.2, green: 0.27, blue: 0.38), Color(red: 0.08, green: 0.12, blue: 0.2))
        }
        return LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)
    }
}

/// The next hours as columns over a smooth temperature line.
private struct HourlyCurve: View {
    let hours: [WeatherService.Hour]
    @Binding var peek: Int?

    var body: some View {
        let temps = hours.map(\.temperature)
        let lo = temps.min() ?? 0, hi = temps.max() ?? 1
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(Array(hours.enumerated()), id: \.offset) { i, h in
                    VStack(spacing: 2) {
                        Text(i == 0 ? "Now" : h.time.formatted(.dateTime.hour()))
                            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(i == 0 ? .white : Color.secondaryText)
                        Image(systemName: WeatherService.describe(h.code).symbol).symbolRenderingMode(.multicolor)
                            .font(.system(size: 13)).frame(height: 16)
                        Text(h.rain.map { $0 >= 30 ? "\($0)%" : " " } ?? " ")
                            .font(.system(size: 8.5, weight: .bold)).foregroundStyle(.cyan).frame(height: 9)
                    }
                    .frame(maxWidth: .infinity)
                    .opacity(peek == nil || peek == i ? 1 : 0.5)
                }
            }
            GeometryReader { geo in
                let step = geo.size.width / CGFloat(max(hours.count, 1))
                let points = temps.enumerated().map { i, t in
                    CGPoint(x: step * (CGFloat(i) + 0.5),
                            y: 12 + (geo.size.height - 16) * CGFloat(hi == lo ? 0.5 : 1 - (t - lo) / (hi - lo)))
                }
                ZStack(alignment: .topLeading) {
                    Self.curve(points).stroke(LinearGradient(colors: [.cyan, .white], startPoint: .leading, endPoint: .trailing),
                                              style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                        Circle().fill(.white).frame(width: peek == i ? 8 : 4, height: peek == i ? 8 : 4).position(p)
                        Text("\(Int(temps[i].rounded()))°").font(DS.numerals(10.5, weight: .semibold))
                            .position(x: p.x, y: p.y - 9)
                    }
                }
            }
            .frame(height: 38)
        }
        .background {
            GeometryReader { geo in
                let step = geo.size.width / CGFloat(max(hours.count, 1))
                if let peek {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.09))
                        .frame(width: step, height: geo.size.height + 6).offset(x: step * CGFloat(peek), y: -3)
                        .transition(.opacity)
                }
            }
        }
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
                    let next: Int? = if case .active(let p) = phase { min(max(Int(p.x / geo.size.width * CGFloat(hours.count)), 0), hours.count - 1) } else { nil }
                    if next != peek { withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) { peek = next } }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next hours: " + hours.map { "\(Int($0.temperature.rounded()))°" }.joined(separator: ", "))
    }

    static func curve(_ p: [CGPoint]) -> Path {
        Path { path in
            guard let first = p.first else { return }
            path.move(to: first)
            for i in 1..<max(p.count, 1) {
                let a = p[i - 1], b = p[i], mid = (a.x + b.x) / 2
                path.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
        }
    }
}

/// A week of days, each with a vertical bar spanning its low to high within the week's range.
private struct WeekBars: View {
    let days: [WeatherService.Day]

    var body: some View {
        let lo = days.map(\.low).min() ?? 0, hi = days.map(\.high).max() ?? 1
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, day in
                VStack(spacing: 3) {
                    Text(i == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.abbreviated)))
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(i == 0 ? .white : Color.secondaryText)
                    Image(systemName: WeatherService.describe(day.code).symbol).symbolRenderingMode(.multicolor)
                        .font(.system(size: 12)).frame(height: 15)
                    Text("\(Int(day.high.rounded()))°").font(DS.numerals(10.5, weight: .semibold))
                    GeometryReader { geo in
                        let span = max(hi - lo, 1)
                        let top = geo.size.height * CGFloat((hi - day.high) / span)
                        let height = max(geo.size.height * CGFloat((day.high - day.low) / span), 5)
                        ZStack(alignment: .top) {
                            Capsule().fill(.white.opacity(0.08))
                            Capsule().fill(LinearGradient(colors: [.yellow, .cyan], startPoint: .top, endPoint: .bottom))
                                .frame(height: height).offset(y: top)
                        }
                    }
                    .frame(width: 5, height: 26)
                    Text("\(Int(day.low.rounded()))°").font(DS.numerals(10.5, weight: .medium)).foregroundStyle(Color.tertiaryText)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(i == 0 ? "Today" : day.date.formatted(.dateTime.weekday(.wide))): high \(Int(day.high.rounded()))°, low \(Int(day.low.rounded()))°")
            }
        }
    }
}

/// Explicit location choice: one-shot current location, or a city.
private struct LocationPicker: View {
    let done: () -> Void
    @Environment(WeatherService.self) private var weather
    @Environment(AppSettings.self) private var settings
    @State private var query = ""

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                SearchField(text: $query, prompt: "Search for a city", focusToken: 0) { Task { await weather.search(query) } }
                    .onChange(of: query) { _, q in Task { try? await Task.sleep(for: .milliseconds(300)); if q == query { await weather.search(q) } } }
                PillButton(title: weather.status == .locating ? "Locating…" : "Use My Location", symbol: "location.fill") {
                    settings.weatherEnabled = true
                    weather.useCurrentLocation()
                }
            }
            if weather.searchResults.isEmpty {
                VStack(spacing: 4) {
                    EmptyState(symbol: "cloud.sun.fill", tint: .yellow, title: "Weather",
                               message: "Search for a city, or use your location once (sent only as rounded coordinates). Data from Open-Meteo.")
                    if case .failed(let m) = weather.status { Text(m).font(DS.caption).foregroundStyle(.orange) }
                }
            } else {
                IslandScroll(axis: .vertical) {
                    VStack(spacing: 2) {
                        ForEach(weather.searchResults, id: \.name) { p in
                            Button {
                                settings.weatherEnabled = true
                                weather.setPlace(p)
                                done()
                            } label: {
                                Text(p.name).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8).padding(.vertical, 5).modifier(HoverHighlight(cornerRadius: 8))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plainHit)
                        }
                    }
                }
            }
        }
        .onChange(of: weather.place) { _, p in if p != nil { done() } }
    }
}
