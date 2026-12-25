// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

// Extra styles of the core widgets: a big date, music on a record or as full album art,
// an illustrated sky and a world clock.

// MARK: - Date

/// Just the date: weekday and month small, the day huge.
struct DayWidget: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            GeometryReader { geo in
            let big = min(geo.size.height * 0.7, geo.size.width * 0.5, 200)
            VStack(alignment: .leading, spacing: -big * 0.09) {
                HStack(spacing: 4) {
                    Text(context.date, format: .dateTime.weekday(.abbreviated)).foregroundStyle(Color.secondaryText)
                    Text(context.date, format: .dateTime.month(.abbreviated)).foregroundStyle(.white)
                }
                .font(.system(size: max(15, big * 0.22), weight: .bold))
                Spacer(minLength: 0)
                Text(context.date, format: .dateTime.day())
                    .font(.system(size: big, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(context.date.formatted(date: .complete, time: .omitted))
        }
    }
}

// MARK: - Shared music bits

/// Track title and artist.
struct TrackTitle: View {
    @Environment(NowPlayingService.self) private var nowPlaying
    var alignment: HorizontalAlignment = .leading
    var size: CGFloat = 16

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            Text(nowPlaying.track?.title ?? "Not Playing").font(.system(size: size, weight: .bold))
            Text(nowPlaying.track?.artist ?? "Music or Spotify").font(.system(size: size * 0.82, weight: .medium)).foregroundStyle(.white.opacity(0.65))
        }
        .lineLimit(1)
    }
}

/// The Music page's thick scrubber, when the song has a length.
struct TrackProgress: View {
    @Environment(NowPlayingService.self) private var nowPlaying
    var times: Scrubber.Times = .below

    var body: some View {
        if let track = nowPlaying.track, (track.duration ?? 0) > 0 { Scrubber(track: track, times: times) }
    }
}

/// The Music page's big buttons: previous, play/pause, next.
struct TrackControls: View {
    @Environment(NowPlayingService.self) private var nowPlaying
    var scale: CGFloat = 0.8
    var sides = false

    var body: some View {
        let off = nowPlaying.track == nil || !nowPlaying.controlsEnabled
        Transport(scale: scale, sides: sides).disabled(off).opacity(off ? 0.4 : 1)
    }
}

/// The album art, blurred big behind the card and darkened so text reads; a wash of its colour when there is none.
struct ArtworkWash: View {
    @Environment(NowPlayingService.self) private var nowPlaying

    var body: some View {
        ZStack {
            Color(white: 0.11)
            if let art = nowPlaying.artwork {
                Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    .scaleEffect(1.5).blur(radius: 26).saturation(1.35)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity).clipped()
                LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [nowPlaying.accent.opacity(0.45), nowPlaying.accent.opacity(0.12)], startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: nowPlaying.artwork)
        // Decoration only. The blurred art is scaled past the card and .clipped() trims what you
        // see but not what you can click: without this it swallowed clicks on the tab bar above.
        .allowsHitTesting(false)
    }
}

// MARK: - Vinyl

/// The song on a record: grooves, the cover as its label.
struct VinylWidget: View {
    let size: WidgetSize
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(IslandModel.self) private var model

    var body: some View {
        Group {
            switch size {
            case .small:
                VStack(spacing: 4) {
                    record
                    TrackTitle(alignment: .center)
                }
            case .medium, .wide:
                HStack(spacing: 14) {
                    record
                    VStack(alignment: .leading, spacing: 2) {
                        TrackTitle()
                        Spacer(minLength: 0)
                        TrackProgress(times: .hidden)
                        TrackControls()
                    }
                }
            case .large, .extraLarge:
                VStack(spacing: 6) {
                    HStack(spacing: 16) {
                        record
                        TrackTitle(size: 21).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    TrackProgress(times: .beside)
                    TrackControls(scale: 1.1)
                }
            default:
                VStack(spacing: 8) {
                    record.padding(.horizontal, 4)
                    TrackTitle(alignment: .center)
                    Spacer(minLength: 0)
                    TrackProgress()
                    TrackControls()
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ArtworkWash())
    }

    private var record: some View {
        Button { model.select(.music) } label: {
            Canvas { ctx, s in
                let r = min(s.width, s.height) / 2, c = CGPoint(x: s.width / 2, y: s.height / 2)
                func disc(_ k: Double) -> Path { Path(ellipseIn: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k)) }
                ctx.fill(disc(1), with: .radialGradient(Gradient(colors: [Color(white: 0.16), Color(white: 0.04)]), center: c, startRadius: 0, endRadius: r))
                for k in stride(from: 0.5, through: 0.95, by: 0.075) {
                    ctx.stroke(disc(k), with: .color(.white.opacity(0.06)), lineWidth: 0.7)
                }
                // A soft sheen across the grooves.
                ctx.fill(disc(1), with: .conicGradient(Gradient(colors: [.clear, .white.opacity(0.09), .clear, .white.opacity(0.06), .clear]),
                                                       center: c, angle: .degrees(-30)))
            }
            .overlay {
                GeometryReader { g in
                    let label = min(g.size.width, g.size.height) * 0.42
                    ZStack {
                        if let art = nowPlaying.artwork {
                            Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            Color.indigo
                        }
                    }
                    .frame(width: label, height: label).clipShape(Circle())
                    .overlay(Circle().fill(Color(white: 0.85)).frame(width: label * 0.12))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: .black.opacity(0.45), radius: 6, y: 3)
        }
        .buttonStyle(.plainHit)
    }
}

// MARK: - Album art

/// The cover fills the card; title and controls sit on a dark fade at the bottom.
struct PosterWidget: View {
    let size: WidgetSize
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(IslandModel.self) private var model

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Button { model.select(.music) } label: {
                Group {
                    if let art = nowPlaying.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ArtworkWash().overlay(Image(systemName: "music.note").font(.system(size: 30)).foregroundStyle(.white.opacity(0.4)))
                    }
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .clipped()
            }
            .buttonStyle(.plainHit)
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: size.rows == 1 ? .top : .center, endPoint: .bottom).allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 6) {
                TrackTitle()
                if size != .small {
                    TrackProgress(times: size.columns > 1 ? .beside : .below)
                    TrackControls(scale: size == .tall ? 0.85 : size.rows == 1 ? 0.75 : 1.1)
                }
            }
            .padding(12)
        }
    }
}

// MARK: - Sky

/// The sky right now: a gradient for the time of day and the weather, a sun or moon low in the corner.
struct SkyWidget: View {
    let size: WidgetSize
    @Environment(WeatherService.self) private var weather
    @Environment(IslandModel.self) private var model

    private func period(_ date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: "Morning"
        case 12..<17: "Afternoon"
        case 17..<21: "Evening"
        default: "Night"
        }
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let c = weather.current
            let isDay = c?.isDay ?? true
            let cloudy = (c?.code ?? 0) >= 3
            Button { model.select(.weather) } label: {
                ZStack(alignment: .topLeading) {
                    WeatherSky(code: c?.code, isDay: isDay)
                    GeometryReader { g in
                        let d = min(g.size.width, g.size.height) * (size == .tall ? 0.62 : 0.9)
                        Circle()
                            .fill(isDay ? RadialGradient(colors: [.white, .yellow, .yellow.opacity(0.6)], center: .center, startRadius: 0, endRadius: d / 2)
                                        : RadialGradient(colors: [.white, Color(white: 0.8)], center: .center, startRadius: 0, endRadius: d / 2))
                            .frame(width: d, height: d)
                            .shadow(color: (isDay ? Color.yellow : .white).opacity(0.6), radius: 18)
                            .opacity(cloudy ? 0.55 : 1)
                            .position(x: g.size.width * 0.82, y: g.size.height * (size == .tall ? 0.97 : 0.95))
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(period(context.date)).font(.system(size: 17, weight: .bold))
                                Text(c.map { WeatherService.describe($0.code, isDay: $0.isDay).text } ?? "Loading…")
                                    .font(.system(size: 13.5, weight: .semibold)).opacity(0.85).lineLimit(1)
                            }
                            Spacer(minLength: 4)
                            Text(c.map { "\(Int($0.temperature.rounded()))°" } ?? "—").font(.system(size: size.rows > 1 ? 40 : 32, weight: .semibold))
                        }
                        if size == .tall {
                            VStack(spacing: 6) {
                                ForEach(weather.hours.prefix(4)) { h in
                                    HStack {
                                        Text(h.time, format: .dateTime.hour()).opacity(0.85)
                                        Spacer()
                                        Text("\(Int(h.temperature.rounded()))°")
                                    }
                                    .font(.system(size: 15, weight: .semibold))
                                }
                            }
                            .padding(.top, 10)
                        }
                        Spacer(minLength: 0)
                        if size == .medium, let place = weather.place?.name {
                            Label(place, systemImage: "location.fill").font(.system(size: 13, weight: .semibold)).opacity(0.85)
                        }
                    }
                    .padding(12)
                }
                .foregroundStyle(.white)
            }
            .buttonStyle(.plainHit)
        }
    }
}

// MARK: - World clock

/// Small clock faces for four cities, with how far ahead or behind each is.
struct WorldClockWidget: View {
    let size: WidgetSize
    private static let cities: [(String, String)] = [
        ("Cupertino", "America/Los_Angeles"), ("New York", "America/New_York"), ("London", "Europe/London"),
        ("Tokyo", "Asia/Tokyo"), ("Sydney", "Australia/Sydney"),
    ]

    var body: some View {
        TimelineView(.everyMinute) { context in
            let here = TimeZone.current.secondsFromGMT(for: context.date)
            let shown = Self.cities.filter { TimeZone(identifier: $0.1)?.secondsFromGMT(for: context.date) != here }
                .prefix(size == .wide ? 5 : 4)
            if size == .tall {
                Grid(horizontalSpacing: 10, verticalSpacing: 6) {
                    GridRow { ForEach(shown.prefix(2), id: \.1) { city($0.0, $0.1, context.date, here) } }
                    GridRow { ForEach(shown.dropFirst(2), id: \.1) { city($0.0, $0.1, context.date, here) } }
                }
            } else {
                HStack(spacing: 6) { ForEach(Array(shown), id: \.1) { city($0.0, $0.1, context.date, here) } }
            }
        }
    }

    private func city(_ name: String, _ id: String, _ date: Date, _ here: Int) -> some View {
        let zone = TimeZone(identifier: id) ?? .current
        let offset = (zone.secondsFromGMT(for: date) - here) / 3600
        return VStack(spacing: 2) {
            AnalogClock(date: shift(date, by: zone), seconds: false, numerals: false)
                .aspectRatio(1, contentMode: .fit)
            Text(name).font(.system(size: 12, weight: .semibold)).minimumScaleFactor(0.8).lineLimit(1)
            Text(offset == 0 ? "Same time" : "\(offset > 0 ? "+" : "")\(offset) hrs")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))")
    }

    /// A date whose local hour and minute match `zone`'s, so the shared clock face draws that city's time.
    private func shift(_ date: Date, by zone: TimeZone) -> Date {
        date.addingTimeInterval(TimeInterval(zone.secondsFromGMT(for: date) - TimeZone.current.secondsFromGMT(for: date)))
    }
}
