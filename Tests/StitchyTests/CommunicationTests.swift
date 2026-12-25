// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Testing
@testable import Stitchy

struct MessagesDatabaseTests {
    /// typedstream bytes as chat.db stores them: class name, a few header bytes, '+', length, UTF-8.
    private func blob(_ text: String) -> Data {
        let utf8 = Array(text.utf8)
        var bytes: [UInt8] = [0x04, 0x0B] + Array("streamtyped".utf8) + [0x81, 0xE8, 0x03, 0x84, 0x01, 0x40, 0x84, 0x84, 0x84]
        bytes += Array("NSString".utf8) + [0x01, 0x94, 0x84, 0x01, 0x2B]
        if utf8.count < 0x80 { bytes.append(UInt8(utf8.count)) } else { bytes += [0x81, UInt8(utf8.count & 0xFF), UInt8(utf8.count >> 8)] }
        return Data(bytes + utf8 + [0x86, 0x84])
    }

    @Test func decodesShortAndLongBodies() {
        #expect(MessagesDatabaseWatcher.decodeAttributedBody(blob("On my way 🚗")) == "On my way 🚗")
        let long = String(repeating: "abc ", count: 100)
        #expect(MessagesDatabaseWatcher.decodeAttributedBody(blob(long)) == long)
        #expect(MessagesDatabaseWatcher.decodeAttributedBody(Data([1, 2, 3])) == nil)
    }

    @Test func escapesAppleScript() {
        #expect(MessagesChatReplier.escape(#"say "hi" \o/"#) == #"say \"hi\" \\o/"#)
    }
}

struct MeetingLabelTests {
    @Test func readsMuteState() {
        #expect(MeetingLabels.micMuted(fromControl: "Mute Audio") == false)
        #expect(MeetingLabels.micMuted(fromControl: "Unmute Audio") == true)
        #expect(MeetingLabels.micMuted(fromControl: "Turn on microphone (⌘ + d)") == true)
        #expect(MeetingLabels.micMuted(fromControl: "Mute (⌘+Shift+M)") == false)
        #expect(MeetingLabels.micMuted(fromControl: "Mute All") == nil)
    }

    @Test func readsVideoAndLeave() {
        #expect(MeetingLabels.videoOn(fromControl: "Stop Video") == true)
        #expect(MeetingLabels.videoOn(fromControl: "Turn on camera (⌘ + e)") == false)
        #expect(MeetingLabels.leaveRank("Leave call") == 0)
        #expect(MeetingLabels.leaveRank("End Meeting for All")! > MeetingLabels.leaveRank("Leave Meeting")!)
        #expect(MeetingLabels.leaveRank("Share Screen") == nil)
    }
}

struct StocksTests {
    @Test func parsesSymbols() {
        #expect(StocksService.symbols(from: "aapl, nvda  ^gspc,AAPL\nbtc-usd") == ["AAPL", "NVDA", "^GSPC", "BTC-USD"])
    }

    @Test func parsesChart() throws {
        let json = #"{"chart":{"result":[{"meta":{"currency":"USD","regularMarketPrice":110,"chartPreviousClose":100,"shortName":"Apple Inc."},"indicators":{"quote":[{"close":[100,null,105,110]}]}}],"error":null}}"#
        let q = try #require(StocksService.parse(Data(json.utf8), symbol: "AAPL"))
        #expect(q.name == "Apple Inc.")
        #expect(q.closes == [100, 105, 110])
        #expect(abs(q.changePercent - 10) < 0.0001)
        #expect(StocksService.parse(Data(#"{"chart":{"result":null}}"#.utf8), symbol: "X") == nil)
    }
}

struct BrightnessKeyTests {
    @Test func decodesBrightnessKeys() {
        // data1 = key << 16 | state << 8; state 0xA = down, 0xB = up.
        #expect(BrightnessMonitor.brightnessKey(subtype: 8, data1: 2 << 16 | 0xA << 8) == 2)
        #expect(BrightnessMonitor.brightnessKey(subtype: 8, data1: 3 << 16 | 0xA << 8) == 3)
        #expect(BrightnessMonitor.brightnessKey(subtype: 8, data1: 3 << 16 | 0xB << 8) == nil)   // key up
        #expect(BrightnessMonitor.brightnessKey(subtype: 8, data1: 0 << 16 | 0xA << 8) == nil)   // volume up
        #expect(BrightnessMonitor.brightnessKey(subtype: 7, data1: 2 << 16 | 0xA << 8) == nil)
    }
}

struct WidgetOptionTests {
    @Test func countsDaysLeft() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 86_400 * 12 + 3600 * 23)   // 23:00 UTC
        let target = now.addingTimeInterval(3600 * 2)                  // early tomorrow
        #expect(CountdownWidget.daysLeft(to: target, from: now, calendar: cal) == 1)
        #expect(CountdownWidget.daysLeft(to: now.addingTimeInterval(-86_400 * 3), from: now, calendar: cal) == -3)
    }

    @Test func cardStylesHaveColoursOnlyForTints() {
        #expect(WidgetCardStyle.glass.color == nil)
        #expect(WidgetCardStyle.blue.color != nil)
        #expect(WidgetCardStyle(rawValue: "bogus") == nil)
    }
}
