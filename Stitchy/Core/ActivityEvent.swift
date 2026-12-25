// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

/// Something that happened in Stitchy. Events are recorded in the Activity
/// feed and, when `showsAlert` is set, briefly shown as a live alert in the
/// compact island (like a Dynamic Island alert).
struct ActivityEvent: Identifiable {
    let id = UUID()
    let date = Date()
    var symbol: String
    var tint: Color
    var title: String
    var detail: String?
    /// Short value shown on the trailing side of a live alert ("54%").
    var trailing: String?
    /// Symbol drawn on the trailing side instead of a value (a download's check).
    var trailingSymbol: String?
    var artwork: NSImage?
    /// An agent whose mascot stands in for the artwork, and what it does.
    var mascot: AgentActivityMonitor.Agent?
    var mascotState = MascotState.done
    /// Tab opened when the user clicks the live alert.
    var tab: IslandTab?
    var recordsInFeed = true
    var showsAlert = true
    var alertDuration: TimeInterval = 2.8
    /// Shown as a slim pill (icon and one value) instead of the tall card, like the iPhone's quick status alerts.
    var pill = false
    /// Drawn as a battery: beside the title in a pill, in a pulsing capsule on a card.
    var battery: Int?
    /// Accepts (true) or declines a call from the card.
    var answer: ((Bool) -> Void)?
    /// Replaces opening `tab` when the alert is clicked.
    var onClick: (() -> Void)?

    /// "54%" as 0...1.
    var percent: Double? {
        guard let t = trailing, t.hasSuffix("%"), let v = Double(t.dropLast()) else { return nil }
        return min(max(v / 100, 0), 1)
    }

    @MainActor var pillView: IslandPill? {
        guard pill else { return nil }
        if let battery { return IslandPill(symbol: symbol, label: title, tint: tint, trailing: .battery(battery)) }
        let end: IslandPill.Trailing = if let trailingSymbol { .symbol(trailingSymbol) } else if let percent { .ring(percent) } else { .word(trailing ?? detail ?? title) }
        return IslandPill(symbol: symbol, tint: tint, trailing: end)
    }
}

/// Drops an event identical (title + detail) to one posted in the last few
/// seconds, so a feature that fires twice doesn't show two alerts.
struct DuplicateFilter {
    var window: TimeInterval = 4
    private var recent: [String: Date] = [:]

    mutating func allows(_ event: ActivityEvent, now: Date = Date()) -> Bool {
        let key = event.title + "\u{1F}" + (event.detail ?? "")
        recent = recent.filter { now.timeIntervalSince($0.value) < window }
        if recent[key] != nil { return false }
        recent[key] = now
        return true
    }
}
