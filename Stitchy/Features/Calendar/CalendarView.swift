// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct CalendarView: View {
    @Environment(CalendarService.self) private var calendar
    @Environment(AppSettings.self) private var settings

    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @Namespace private var dayPill

    var body: some View {
        if calendar.access != .granted || !settings.calendarEnabled {
            connect
        } else {
            VStack(alignment: .leading, spacing: 8) {
                weekStrip
                dayAgenda
                    .id(selectedDay)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
            }
            .animation(.spring(duration: 0.35, bounce: 0.2), value: selectedDay)
            .task { await Task.afterIslandOpens(); calendar.refresh() }
        }
    }

    /// The next seven days; dots show how busy each day is.
    private var weekStrip: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
        return HStack(spacing: 4) {
            ForEach(days, id: \.self) { day in
                let selected = cal.isDate(day, inSameDayAs: selectedDay)
                let dayEvents = calendar.events(on: day)
                Button { selectedDay = day } label: {
                    VStack(spacing: 2) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                            .font(.system(size: 8.5, weight: .bold)).tracking(0.4)
                            .foregroundStyle(cal.isDateInToday(day) ? .red : selected ? .white : Color.tertiaryText)
                        Text(day.formatted(.dateTime.day()))
                            .font(.system(size: 15, weight: selected ? .bold : .semibold, design: .rounded))
                            .foregroundStyle(selected ? .white : .white.opacity(0.75))
                            .contentTransition(.numericText())
                        HStack(spacing: 2) {
                            ForEach(dayEvents.prefix(3)) { e in Circle().fill(e.color).frame(width: 4, height: 4) }
                        }
                        .frame(height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(cal.isDateInToday(day) ? Color.red.opacity(0.28) : .white.opacity(0.12))
                                .matchedGeometryEffect(id: "day", in: dayPill)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plainHit)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityValue("\(dayEvents.count) events")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    /// The selected day's events, with a countdown to the next one today.
    @ViewBuilder private var dayAgenda: some View {
        let dayEvents = calendar.events(on: selectedDay)
        if dayEvents.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.checkmark").font(.system(size: 18)).foregroundStyle(.red)
                    .symbolEffect(.bounce, value: selectedDay)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Nothing planned").font(DS.body.weight(.semibold))
                    Text(Calendar.current.isDateInToday(selectedDay) ? "The rest of today is free." : "Free all day.")
                        .font(DS.caption).foregroundStyle(Color.secondaryText)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: DS.Space.m) {
                if Calendar.current.isDateInToday(selectedDay), let next = calendar.nextTimed, Calendar.current.isDateInToday(next.start) || next.start < Date() {
                    countdown(next).frame(width: 140, alignment: .leading).well(padding: 10)
                }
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
    }

    private func countdown(_ event: CalendarService.Event) -> some View {
        TimelineView(.periodic(from: .timelineAnchor, by: 30)) { context in
            VStack(alignment: .leading, spacing: 3) {
                Text(event.start <= context.date ? "NOW" : "NEXT")
                    .font(DS.label).tracking(0.8).foregroundStyle(event.color)
                Text(event.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                Text(event.start <= context.date
                     ? "Ends \(event.end.formatted(date: .omitted, time: .shortened))"
                     : "in " + Self.until(event.start, from: context.date))
                    .font(DS.numerals(20))
                    .contentTransition(.numericText())
                if let location = event.location, !location.isEmpty {
                    Label(location, systemImage: "mappin").font(.system(size: 10)).foregroundStyle(Color.secondaryText).lineLimit(1)
                }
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
        HStack(spacing: 8) {
            Capsule().fill(event.color).frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(DS.body.weight(.semibold)).lineLimit(1)
                Text(event.isAllDay ? "All day" : "\(event.start.formatted(date: .omitted, time: .shortened)) – \(event.end.formatted(date: .omitted, time: .shortened))")
                    .font(DS.caption).foregroundStyle(Color.secondaryText)
            }
            Spacer(minLength: 0)
        }
    }
}
