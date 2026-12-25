// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

/// The sky behind the weather widgets: a gradient for the condition and time of day.
struct WeatherSky: View {
    enum Condition { case clear, partly, cloudy, fog, rain, snow, storm }

    let code: Int?
    let isDay: Bool

    /// WMO weather codes, as Open-Meteo reports them.
    static func condition(_ code: Int?) -> Condition {
        switch code ?? 0 {
        case 0: .clear
        case 1, 2: .partly
        case 3: .cloudy
        case 45, 48: .fog
        case 71...77, 85, 86: .snow
        case 95...99: .storm
        case 51...67, 80...82: .rain
        default: .partly
        }
    }

    static func colors(_ c: Condition, day: Bool) -> [Color] {
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        switch (c, day) {
        case (.clear, true): return [rgb(0.16, 0.44, 0.88), rgb(0.42, 0.68, 0.97)]
        case (.partly, true): return [rgb(0.24, 0.48, 0.82), rgb(0.52, 0.70, 0.90)]
        case (.cloudy, true): return [rgb(0.40, 0.48, 0.58), rgb(0.60, 0.66, 0.73)]
        case (.fog, true): return [rgb(0.52, 0.56, 0.60), rgb(0.68, 0.70, 0.72)]
        case (.rain, true): return [rgb(0.27, 0.33, 0.43), rgb(0.43, 0.49, 0.57)]
        case (.snow, true): return [rgb(0.50, 0.58, 0.68), rgb(0.74, 0.79, 0.85)]
        case (.storm, true): return [rgb(0.17, 0.18, 0.26), rgb(0.31, 0.31, 0.40)]
        case (.clear, false), (.partly, false): return [rgb(0.02, 0.04, 0.13), rgb(0.10, 0.15, 0.32)]
        case (.cloudy, false), (.fog, false): return [rgb(0.09, 0.11, 0.16), rgb(0.20, 0.23, 0.29)]
        case (.rain, false), (.storm, false): return [rgb(0.06, 0.08, 0.13), rgb(0.15, 0.18, 0.24)]
        case (.snow, false): return [rgb(0.12, 0.15, 0.22), rgb(0.26, 0.30, 0.38)]
        }
    }

    var body: some View {
        LinearGradient(colors: Self.colors(Self.condition(code), day: isDay), startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
