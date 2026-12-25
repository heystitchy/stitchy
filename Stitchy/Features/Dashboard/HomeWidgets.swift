// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

// Apple-style Home widgets: Calendar, Month, Weather, Music and Clock, each in small / medium / large.

// MARK: - Calendar

/// Weekday in blue over a big date, then what's next, like Apple's Calendar widget.
struct CalendarWidget: View {
    let size: WidgetSize
    @Environment(CalendarService.self) private var calendar
    @Environment(IslandModel.self) private var model

    var body: some View {
        TimelineView(.everyMinute) { context in
            let upcoming = calendar.events.filter { $0.end > context.date }
            Button { model.select(.calendar) } label: {
                switch size {
                case .small, .mini, .medium, .tall:
                    VStack(alignment: .leading, spacing: 5) {
                        DateBlock(date: context.date)
                        events(upcoming, limit: size == .small ? 1 : size == .medium ? 2 : 3)
                    }
                case .wide:
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 5) {
                            DateBlock(date: context.date)
                            events(upcoming, limit: 2)
                        }
                        MonthGrid(date: context.date, showsTitle: false).frame(width: 200)
                    }
                case .large, .extraLarge:
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            DateBlock(date: context.date)
                            MonthGrid(date: context.date, showsTitle: false)
                        }
                        .frame(width: size == .large ? 178 : 250)
                        events(upcoming, limit: size == .large ? 3 : 4)
                    }
                }
            }
            .buttonStyle(.plainHit)
        }
    }

    @ViewBuilder private func events(_ upcoming: [CalendarService.Event], limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if calendar.access != .granted {
                Text("Connect your calendar in Settings.").font(DS.caption).foregroundStyle(Color.secondaryText)
            } else if upcoming.isEmpty {
                Text("No more events today").font(DS.caption).foregroundStyle(Color.secondaryText)
            }
            ForEach(upcoming.prefix(limit)) { EventRow(event: $0, stacked: size != .medium && size != .wide) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// One quiet line: "THU 17 W51", the weekday and week in the accent, the day in white.
private struct DateBlock: View {
    let date: Date

    var body: some View {
        HStack(spacing: 5) {
            Text(date, format: .dateTime.weekday(.abbreviated)).textCase(.uppercase).foregroundStyle(Color.accent)
            Text(date, format: .dateTime.day()).foregroundStyle(.white)
            Text("W\(Calendar.current.component(.weekOfYear, from: date))").foregroundStyle(Color.accent.opacity(0.7))
        }
        .font(.system(size: 17, weight: .bold))
        .lineLimit(1)
    }
}

/// One event on a quiet row that grows to fill the card: the calendar's colour as a ring, the title, the time
/// beside it or (where the card is narrow) under it.
private struct EventRow: View {
    let event: CalendarService.Event
    var stacked = false

    var body: some View {
        let time = Text(event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
            .font(.system(size: 13, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
        HStack(spacing: 9) {
            Circle().strokeBorder(event.color, lineWidth: 3).frame(width: 15, height: 15)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title).font(.system(size: 15, weight: .semibold))
                if stacked { time }
            }
            Spacer(minLength: 4)
            if !stacked { time }
        }
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(maxHeight: 60)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.white.opacity(0.08)))
    }
}

// MARK: - Month

/// A month calendar; medium adds what's next beside it.
struct MonthWidget: View {
    let size: WidgetSize
    @Environment(CalendarService.self) private var calendar

    var body: some View {
        TimelineView(.everyMinute) { context in
            let next = Array(calendar.events.filter { $0.end > context.date }.prefix(size.columns == 1 ? 1 : size.rows == 1 ? 2 : 3))
            if size == .small {
                MonthGrid(date: context.date, showsTitle: false)
            } else if size == .tall {
                VStack(spacing: 8) {
                    MonthGrid(date: context.date)
                    if let event = next.first { EventRow(event: event, stacked: true).frame(height: 46) }
                }
            } else {
                HStack(spacing: 16) {
                    MonthGrid(date: context.date, showsTitle: size.rows > 1).frame(width: size.rows > 1 ? 210 : 180)
                    VStack(alignment: .leading, spacing: 5) {
                        if next.isEmpty { Text("Nothing scheduled").font(.system(size: 14, weight: .medium)).foregroundStyle(Color.secondaryText) }
                        ForEach(next) { EventRow(event: $0, stacked: size.rows > 1) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }
}

/// Month name, weekday initials and the days, today on a blue circle.
private struct MonthGrid: View {
    let date: Date
    var showsTitle = true

    var body: some View {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: date)) ?? date
        let days = cal.range(of: .day, in: .month, for: date)?.count ?? 30
        let lead = (cal.component(.weekday, from: start) - cal.firstWeekday + 7) % 7
        let today = cal.component(.day, from: date)
        let symbols = cal.veryShortStandaloneWeekdaySymbols
        let weekdays = Array(symbols[(cal.firstWeekday - 1)...] + symbols[..<(cal.firstWeekday - 1)])
        let cells: [Int?] = Array(repeating: nil, count: lead) + Array(1...days)
        let weeks = (cells.count + 6) / 7
        // Every row shares the height it is given, and the type follows, so the month always fills its space.
        GeometryReader { geo in
            let row = geo.size.height / CGFloat(weeks + (showsTitle ? 2 : 1))
            let font = min(row * 0.74, geo.size.width / 7 * 0.5, 17)
            VStack(spacing: 0) {
                if showsTitle {
                    Text(date, format: .dateTime.month(.wide)).font(.system(size: font * 1.15, weight: .bold)).foregroundStyle(Color.accent)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6).frame(height: row)
                }
                HStack(spacing: 0) {
                    ForEach(Array(weekdays.enumerated()), id: \.offset) { _, d in
                        Text(d).font(.system(size: font * 0.85, weight: .semibold)).foregroundStyle(.white.opacity(0.45)).frame(maxWidth: .infinity)
                    }
                }
                .frame(height: row)
                ForEach(0..<weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            let index = week * 7 + i
                            let day = index < cells.count ? cells[index] : nil
                            Text(day.map(String.init) ?? "").font(.system(size: font, weight: .semibold).monospacedDigit())
                                .foregroundStyle(day == today ? .black : (day ?? 0) < today ? .white.opacity(0.4) : .white)
                                .frame(maxWidth: .infinity)
                                .background { if day == today { Circle().fill(Color.accent).frame(width: font * 1.55, height: font * 1.55) } }
                        }
                    }
                    .frame(height: row)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
    }
}

// MARK: - Weather

/// Sky-coloured card: place, temperature, conditions; medium adds hours, large adds days.
struct WeatherWidget: View {
    let size: WidgetSize
    @Environment(WeatherService.self) private var weather
    @Environment(AppSettings.self) private var settings
    @Environment(IslandModel.self) private var model

    var body: some View {
        let day = weather.current?.isDay ?? true
        Button { model.select(.weather) } label: {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .buttonStyle(.plainHit)
    }

    @ViewBuilder private var content: some View {
        if let c = weather.current {
            let d = WeatherService.describe(c.code, isDay: c.isDay)
            let today = weather.days.first
            let place = Text(weather.place?.name ?? "Weather").font(.system(size: 15, weight: .semibold)).lineLimit(1)
            let degrees = Text("\(Int(c.temperature.rounded()))°")
            let sky = Image(systemName: d.symbol).symbolRenderingMode(.multicolor)
            Group {
                if size.rows == 1 {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) { place; if size == .small { Spacer(minLength: 0); sky.font(.system(size: 24)).frame(height: 18) } }
                            Spacer(minLength: 0)
                            degrees.font(.system(size: 44, weight: .medium)).frame(height: 44)
                            Spacer(minLength: 0)
                            Text(d.text).font(.system(size: 13.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).opacity(0.75)
                        }
                        .frame(maxWidth: size == .small ? .infinity : 100, alignment: .leading)
                        if size != .small { hours(size == .wide ? 8 : 5) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) { place; degrees.font(.system(size: 50, weight: .medium)).frame(height: 46) }
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: 2) {
                                sky.font(.system(size: 28)).frame(height: 30)
                                if size != .tall { Text(d.text).font(.system(size: 14, weight: .semibold)) }
                                if let today { highLow(today) }
                            }
                        }
                        Spacer(minLength: 6)
                        if size == .tall {
                            VStack(spacing: 0) {
                                ForEach(weather.hours.prefix(5)) { h in
                                    HStack {
                                        Text(h.time, format: .dateTime.hour()).opacity(0.7).frame(width: 58, alignment: .leading)
                                        Image(systemName: WeatherService.describe(h.code).symbol).symbolRenderingMode(.multicolor).frame(maxWidth: .infinity)
                                        Text("\(Int(h.temperature.rounded()))°").frame(width: 40, alignment: .trailing)
                                    }
                                    .font(.system(size: 15, weight: .semibold)).frame(maxHeight: .infinity)
                                }
                            }
                        } else {
                            hours(size == .large ? 6 : 8).frame(height: 62)
                            Spacer(minLength: 6)
                            days
                        }
                    }
                }
            }
            .foregroundStyle(.white)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Label("Weather", systemImage: "cloud.sun.fill").font(.system(size: 12, weight: .semibold))
                Text(settings.weatherEnabled ? "Loading…" : "Pick a place in Settings").font(DS.caption).opacity(0.8)
            }
            .foregroundStyle(.white)
        }
    }

    private func highLow(_ day: WeatherService.Day) -> some View {
        Text("H:\(Int(day.high.rounded()))°  L:\(Int(day.low.rounded()))°").font(.system(size: 13, weight: .semibold)).lineLimit(1)
    }

    private func hours(_ count: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(weather.hours.prefix(count)) { h in
                VStack(spacing: 0) {
                    Text(h.time, format: .dateTime.hour()).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize().opacity(0.7)
                    Spacer(minLength: 0)
                    Image(systemName: WeatherService.describe(h.code).symbol).symbolRenderingMode(.multicolor).font(.system(size: 21))
                        .frame(height: 24)
                    Spacer(minLength: 0)
                    Text("\(Int(h.temperature.rounded()))°").font(.system(size: 16, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var days: some View {
        let lows = weather.days.prefix(3).map(\.low), highs = weather.days.prefix(3).map(\.high)
        let lo = lows.min() ?? 0, hi = max(highs.max() ?? 1, lo + 1)
        return VStack(spacing: 4) {
            ForEach(weather.days.prefix(3)) { day in
                HStack(spacing: 8) {
                    Text(day.date, format: .dateTime.weekday(.abbreviated)).frame(width: 34, alignment: .leading)
                    Image(systemName: WeatherService.describe(day.code).symbol).symbolRenderingMode(.multicolor).frame(width: 18)
                    Text("\(Int(day.low.rounded()))°").opacity(0.7).frame(width: 28, alignment: .trailing)
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.2)).overlay(alignment: .leading) {
                            Capsule().fill(LinearGradient(colors: [.cyan, .yellow], startPoint: .leading, endPoint: .trailing))
                                .frame(width: g.size.width * (day.high - day.low) / (hi - lo))
                                .offset(x: g.size.width * (day.low - lo) / (hi - lo))
                        }
                    }
                    .frame(height: 9)
                    Text("\(Int(day.high.rounded()))°").frame(width: 28, alignment: .leading)
                }
                .font(.system(size: 14, weight: .semibold))
            }
        }
    }
}

// MARK: - Music

/// Album art on a wash of its colour, track and controls.
struct MusicWidget: View {
    let size: WidgetSize
    @Environment(NowPlayingService.self) private var nowPlaying
    @Environment(IslandModel.self) private var model

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The Music page's own parts (thick bar, big buttons), sized so they fill the card at every size.
    @ViewBuilder private var content: some View {
        GeometryReader { geo in
            let h = geo.size.height
            switch size {
            case .small, .mini:
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        artwork(h - 42)
                        Transport(scale: 0.8, sides: false, playOnly: true).disabled(off).opacity(off ? 0.4 : 1)
                    }
                    Spacer(minLength: 0)
                    TrackTitle()
                }
            case .medium:
                HStack(spacing: 14) {
                    artwork(h)
                    VStack(alignment: .leading, spacing: 0) {
                        TrackTitle()
                        Spacer(minLength: 0)
                        TrackProgress(times: .hidden)
                        Spacer(minLength: 0)
                        TrackControls()
                    }
                }
            case .wide:
                HStack(spacing: 16) {
                    artwork(h)
                    VStack(alignment: .leading, spacing: 0) {
                        TrackTitle(size: 20)
                        Spacer(minLength: 0)
                        TrackProgress(times: .beside)
                    }
                    .padding(.vertical, 6)
                    TrackControls(scale: 1).frame(width: 190)
                }
            case .tall:
                VStack(spacing: 0) {
                    artwork(h - 122)
                    Spacer(minLength: 0)
                    TrackTitle(alignment: .center)
                    Spacer(minLength: 0)
                    TrackProgress()
                    Spacer(minLength: 0)
                    TrackControls(scale: 0.85)
                }
                .frame(maxWidth: .infinity)
            case .large:
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        artwork(h - 104)
                        VStack(alignment: .leading, spacing: 8) {
                            TrackTitle(size: 21)
                            LyricLine(fontSize: 15).foregroundStyle(.white.opacity(0.85))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                    TrackProgress(times: .beside)
                    Spacer(minLength: 0)
                    TrackControls(scale: 1.2, sides: true)
                }
            case .extraLarge:
                HStack(spacing: 20) {
                    artwork(h)
                    VStack(alignment: .leading, spacing: 0) {
                        TrackTitle(size: 25)
                        Spacer(minLength: 0)
                        LyricLine(fontSize: 18)
                        Spacer(minLength: 0)
                        TrackProgress(times: .beside).padding(.bottom, 8)
                        TrackControls(scale: 1.2, sides: true)
                    }
                }
            }
        }
    }

    private var off: Bool { nowPlaying.track == nil || !nowPlaying.controlsEnabled }

    private func artwork(_ side: CGFloat) -> some View {
        Button { model.select(.music) } label: {
            ArtworkView(image: nowPlaying.artwork, size: side, radius: side * 0.18, placeholderIcon: nowPlaying.player?.icon)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
        }
        .buttonStyle(.plainHit)
    }
}

// MARK: - Clock

/// A clock face; medium adds the digital time and date beside it.
struct ClockWidget: View {
    let size: WidgetSize

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 1)) { context in
            HStack(spacing: 14) {
                AnalogClock(date: context.date).aspectRatio(1, contentMode: .fit)
                if size != .small {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.date, format: .dateTime.hour().minute()).font(DS.numerals(28)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(context.date, format: .dateTime.weekday(.wide).month().day()).font(DS.caption).foregroundStyle(Color.secondaryText)
                        Text(TimeZone.current.localizedName(for: .shortGeneric, locale: .current) ?? "")
                            .font(DS.caption).foregroundStyle(Color.tertiaryText).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(context.date.formatted(date: .omitted, time: .shortened))
        }
    }
}

/// A dark clock face: minute ticks, numerals, tapered hands with a soft shadow and a blue second hand.
struct AnalogClock: View {
    let date: Date
    var seconds = true
    var numerals = true

    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let face = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            func point(_ turn: Double, _ d: Double) -> CGPoint {
                CGPoint(x: c.x + sin(turn * 2 * .pi) * d, y: c.y - cos(turn * 2 * .pi) * d)
            }
            ctx.fill(Path(ellipseIn: face), with: .radialGradient(Gradient(colors: [Color(white: 0.17), Color(white: 0.05)]),
                                                                   center: c, startRadius: 0, endRadius: r))
            ctx.stroke(Path(ellipseIn: face.insetBy(dx: 0.5, dy: 0.5)), with: .color(.white.opacity(0.14)), lineWidth: 1)
            for i in 0..<60 {
                let hour = i % 5 == 0
                var p = Path()
                p.move(to: point(Double(i) / 60, r * 0.93))
                p.addLine(to: point(Double(i) / 60, r * (hour ? 0.84 : 0.88)))
                ctx.stroke(p, with: .color(.white.opacity(hour ? 0.9 : 0.3)), style: StrokeStyle(lineWidth: hour ? r * 0.025 : r * 0.012, lineCap: .round))
            }
            for h in 1...12 where numerals {
                ctx.draw(Text("\(h)").font(.system(size: r * 0.19, weight: .semibold, design: .rounded)).foregroundColor(.white),
                         at: point(Double(h) / 12, r * 0.68))
            }
            let t = Calendar.current.dateComponents([.hour, .minute, .second], from: date)
            let second = Double(t.second ?? 0), minute = Double(t.minute ?? 0) + second / 60
            let hour = Double((t.hour ?? 0) % 12) + minute / 60
            // A thin neck, then a broad blade, like Apple's hands.
            func hand(_ turn: Double, _ length: Double, _ width: Double, shadow: Bool) {
                var neck = Path(), blade = Path()
                neck.move(to: c); neck.addLine(to: point(turn, r * 0.14))
                blade.move(to: point(turn, r * 0.14)); blade.addLine(to: point(turn, r * length))
                var g = ctx
                if shadow { g.translateBy(x: 0, y: r * 0.03) }
                let color: Color = shadow ? .black.opacity(0.45) : .white
                g.stroke(neck, with: .color(color), style: StrokeStyle(lineWidth: r * 0.035, lineCap: .round))
                g.stroke(blade, with: .color(color), style: StrokeStyle(lineWidth: r * width, lineCap: .round))
            }
            for shadow in [true, false] {
                hand(hour / 12, 0.5, 0.085, shadow: shadow)
                hand(minute / 60, 0.8, 0.065, shadow: shadow)
            }
            guard seconds else {
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.05, y: c.y - r * 0.05, width: r * 0.1, height: r * 0.1)), with: .color(.white))
                return
            }
            var sec = Path()
            sec.move(to: point(second / 60 + 0.5, r * 0.16))
            sec.addLine(to: point(second / 60, r * 0.88))
            ctx.stroke(sec, with: .color(.clockOrange), style: StrokeStyle(lineWidth: max(1, r * 0.02), lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.06, y: c.y - r * 0.06, width: r * 0.12, height: r * 0.12)), with: .color(.clockOrange))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 0.025, y: c.y - r * 0.025, width: r * 0.05, height: r * 0.05)), with: .color(.black))
        }
    }
}
