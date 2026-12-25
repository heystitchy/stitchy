// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct CalendarView: View {
    @Environment(CalendarService.self) private var calendar
    @Environment(AppSettings.self) private var settings

    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @Namespace private var dayPill
    /// Which way the last day change went, so the agenda slides with it.
    @State private var dayStep: CGFloat = 1

    var body: some View {
        if calendar.access != .granted || !settings.calendarEnabled {
            connect
        } else {
            HStack(alignment: .top, spacing: 16) {
                hero.frame(width: 112).cascade(0)
                VStack(alignment: .leading, spacing: 10) {
                    weekStrip.cascade(1)
                    dayAgenda
                        .cascade(2)
                        .id(selectedDay)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 26 * dayStep)), removal: .opacity))
                }
            }
            .animation(.spring(duration: 0.35, bounce: 0.2), value: selectedDay)
            .task { await Task.afterIslandOpens(); calendar.refresh() }
        }
    }

    /// The selected day, large, with how busy it is or a countdown to the next event.
    private var hero: some View {
        let cal = Calendar.current
        let count = calendar.events(on: selectedDay).count
        return VStack(alignment: .leading, spacing: 0) {
            Text(selectedDay.formatted(.dateTime.weekday(.wide)).uppercased())
                .font(.system(size: 10, weight: .bold)).tracking(0.6)
                .foregroundStyle(cal.isDateInToday(selectedDay) ? .red : Color.secondaryText)
            Text(selectedDay.formatted(.dateTime.day()))
                .font(.system(size: 52, weight: .bold, design: .rounded))
                .contentTransition(.numericText())
            Text(selectedDay.formatted(.dateTime.month(.wide)))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.secondaryText)
            Spacer(minLength: 8)
            if cal.isDateInToday(selectedDay), let next = calendar.nextTimed, cal.isDateInToday(next.start) || next.start < Date() {
                countdown(next)
            } else {
                Text(count == 0 ? "Free all day" : "\(count) event\(count == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Color.tertiaryText)
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    /// The next seven days as round day numbers; dots show how busy each day is.
    private var weekStrip: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let selected = cal.isDate(day, inSameDayAs: selectedDay)
                let isToday = cal.isDateInToday(day)
                let dayEvents = calendar.events(on: day)
                Button { dayStep = day < selectedDay ? -1 : 1; selectedDay = day } label: {
                    VStack(spacing: 3) {
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(isToday ? .red : Color.tertiaryText)
                        ZStack {
                            if selected {
                                Circle().fill(isToday ? Color.red : .white)
                                    .matchedGeometryEffect(id: "day", in: dayPill)
                            }
                            Text(day.formatted(.dateTime.day()))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(selected ? (isToday ? .white : .black) : isToday ? .red : .white.opacity(0.8))
                        }
                        .frame(width: 28, height: 28)
                        HStack(spacing: 2) {
                            ForEach(dayEvents.prefix(3)) { e in Circle().fill(e.color).frame(width: 4, height: 4) }
                        }
                        .frame(height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plainHit)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityValue("\(dayEvents.count) events")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// The selected day's events as tinted cards beside their times.
    @ViewBuilder private var dayAgenda: some View {
        let dayEvents = calendar.events(on: selectedDay)
        if dayEvents.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "sun.max.fill").font(.system(size: 16)).foregroundStyle(.yellow)
                    .symbolEffect(.bounce, value: selectedDay)
                Text(Calendar.current.isDateInToday(selectedDay) ? "Nothing else today." : "Nothing planned.")
                    .font(DS.body.weight(.medium)).foregroundStyle(Color.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            IslandScroll(axis: .vertical) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(dayEvents) { event in
                        EventRow(event: event)
                            .transition(.opacity.combined(with: .offset(x: 8)))
                    }
                }
            }
        }
    }

    private func countdown(_ event: CalendarService.Event) -> some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 30)) { context in
            VStack(alignment: .leading, spacing: 1) {
                Text(event.start <= context.date ? "Now" : "Next in")
                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(event.color)
                Text(event.start <= context.date
                     ? "until \(event.end.formatted(date: .omitted, time: .shortened))"
                     : Self.until(event.start, from: context.date))
                    .font(DS.numerals(15, weight: .semibold))
                    .contentTransition(.numericText())
            }
        }
    }

    static func until(_ date: Date, from now: Date) -> String {
        let m = max(0, Int(date.timeIntervalSince(now) / 60))
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m) min"
    }

    private var connect: some View {
        Group {
            if calendar.access == .denied {
                EmptyState(symbol: "calendar", tint: .red, title: "Calendar access is off",
                           message: "Allow Stitchy in Privacy & Security › Calendars to see today's schedule.",
                           actionTitle: "Open Privacy Settings") { SystemSettingsLink.open(SystemSettingsLink.calendars) }
            } else {
                EmptyState(symbol: "calendar", tint: .red, title: "Today's schedule",
                           message: "Upcoming events and a reminder before meetings. Events are read on this Mac only.",
                           actionTitle: "Connect Calendar") { Task { await calendar.requestAccess() } }
            }
        }
    }
}

private struct EventRow: View {
    let event: CalendarService.Event

    var body: some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 60)) { context in
            let now = !event.isAllDay && event.start <= context.date && event.end > context.date
            let past = event.end <= context.date
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(event.isAllDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                    if !event.isAllDay {
                        Text(event.end.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 10).monospacedDigit()).foregroundStyle(Color.tertiaryText)
                    }
                }
                .frame(width: 58, alignment: .trailing)
                HStack(spacing: 8) {
                    Capsule().fill(event.color).frame(width: 3)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(event.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        if let location = event.location, !location.isEmpty {
                            Label(location, systemImage: "mappin").font(.system(size: 10)).foregroundStyle(Color.secondaryText).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    if now {
                        Text("NOW").font(.system(size: 8.5, weight: .heavy)).tracking(0.5)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(event.color))
                    }
                }
                .padding(.vertical, 6).padding(.leading, 6).padding(.trailing, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(event.color.opacity(now ? 0.28 : 0.15)))
            }
            .opacity(past ? 0.45 : 1)
        }
    }
}
