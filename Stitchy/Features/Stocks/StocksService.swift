// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import Observation
import SwiftUI

/// Stock, index and crypto quotes from Yahoo Finance's public chart endpoint (no key).
/// Only the ticker symbols are sent. Refreshed when the widget shows, at most every 2 minutes.
@MainActor @Observable
final class StocksService {
    struct Quote: Identifiable, Equatable, Sendable {
        var id: String { symbol }
        let symbol: String
        let name: String
        let price: Double
        let previousClose: Double
        let currency: String
        /// Today's prices, oldest first (for the sparkline).
        let closes: [Double]

        var change: Double { price - previousClose }
        var changePercent: Double { previousClose == 0 ? 0 : change / previousClose * 100 }
    }

    static let symbolsKey = "stockSymbols"
    static let defaultSymbols = "AAPL, NVDA, ^GSPC, BTC-USD"

    private(set) var quotes: [Quote] = []
    private(set) var lastError: String?
    private(set) var updated: Date?
    @ObservationIgnored private var loading = false

    /// Parsed, upper-cased tickers from a comma/space separated list. Pure; tested.
    nonisolated static func symbols(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func refreshIfStale(_ text: String) {
        guard !loading, updated.map({ Date().timeIntervalSince($0) > 120 }) ?? true || quotes.map(\.symbol) != Self.symbols(from: text) else { return }
        refresh(Self.symbols(from: text))
    }

    func refresh(_ symbols: [String]) {
        guard !symbols.isEmpty else { quotes = []; return }
        loading = true
        Task {
            let results = await withTaskGroup(of: (Int, Quote?).self) { group in
                for (i, s) in symbols.enumerated() { group.addTask { (i, await Self.fetch(s)) } }
                var out: [(Int, Quote?)] = []
                for await r in group { out.append(r) }
                return out.sorted { $0.0 < $1.0 }.compactMap(\.1)
            }
            loading = false
            updated = Date()
            if results.isEmpty { lastError = "Couldn't reach Yahoo Finance" } else { lastError = nil; quotes = results }
        }
    }

    nonisolated private static func fetch(_ symbol: String) async -> Quote? {
        guard let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(encoded)?range=1d&interval=15m") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        // Yahoo rejects requests without a browser-like agent.
        request.setValue("Mozilla/5.0 (Macintosh)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, symbol: symbol)
    }

    /// Yahoo chart JSON → Quote. Pure; tested.
    nonisolated static func parse(_ data: Data, symbol: String) -> Quote? {
        struct Root: Decodable { let chart: Chart }
        struct Chart: Decodable { let result: [Result]? }
        struct Result: Decodable { let meta: Meta; let indicators: Indicators? }
        struct Meta: Decodable {
            let regularMarketPrice: Double?
            let chartPreviousClose: Double?
            let previousClose: Double?
            let currency: String?
            let shortName: String?
        }
        struct Indicators: Decodable { let quote: [Series]? }
        struct Series: Decodable { let close: [Double?]? }
        guard let result = (try? JSONDecoder().decode(Root.self, from: data))?.chart.result?.first,
              let price = result.meta.regularMarketPrice else { return nil }
        let closes = result.indicators?.quote?.first?.close?.compactMap { $0 } ?? []
        return Quote(symbol: symbol, name: result.meta.shortName ?? symbol, price: price,
                     previousClose: result.meta.chartPreviousClose ?? result.meta.previousClose ?? price,
                     currency: result.meta.currency ?? "USD", closes: closes)
    }
}

// MARK: - Widget

struct StocksWidget: View {
    let size: WidgetSize
    @Environment(StocksService.self) private var stocks
    @AppStorage(StocksService.symbolsKey) private var symbolText = StocksService.defaultSymbols
    @State private var editing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("STOCKS").font(DS.label).tracking(0.8).foregroundStyle(Color.tertiaryText)
                Spacer()
                Button { editing.toggle() } label: {
                    Image(systemName: editing ? "checkmark" : "pencil").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.secondaryText)
                }
                .buttonStyle(.plainHit).help(editing ? "Done" : "Edit symbols")
            }
            if editing {
                TextField("AAPL, NVDA, BTC-USD", text: $symbolText)
                    .textFieldStyle(.plain).font(.system(size: 12, weight: .medium))
                    .padding(6).background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.08)))
                    .onSubmit { editing = false; stocks.refresh(StocksService.symbols(from: symbolText)) }
                Text("Yahoo Finance symbols, separated by commas.").font(DS.caption).foregroundStyle(Color.tertiaryText)
            } else if stocks.quotes.isEmpty {
                Text(stocks.lastError ?? "Loading…").font(DS.caption).foregroundStyle(Color.secondaryText)
            } else if size == .small, let q = stocks.quotes.first {
                Text(q.symbol).font(.system(size: 13, weight: .semibold))
                Text(Self.price(q)).font(.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    ChangeLabel(quote: q)
                    PriceLine(values: q.closes, up: q.change >= 0).frame(height: 22)
                }
            } else {
                let rows = size.rows > 1 ? 7 : 3
                ForEach(stocks.quotes.prefix(rows)) { q in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(q.symbol).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            if size.rows > 1 { Text(q.name).font(DS.caption).foregroundStyle(Color.tertiaryText).lineLimit(1) }
                        }
                        .frame(width: 70, alignment: .leading)
                        PriceLine(values: q.closes, up: q.change >= 0).frame(height: 16)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Self.price(q)).font(.system(size: 12, weight: .semibold).monospacedDigit()).lineLimit(1)
                            ChangeLabel(quote: q)
                        }
                        .frame(minWidth: 64, alignment: .trailing)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { stocks.refreshIfStale(symbolText) }
    }

    static func price(_ q: StocksService.Quote) -> String {
        q.price.formatted(.currency(code: q.currency).precision(.fractionLength(q.price < 10 ? 3 : 2)))
    }
}

private struct ChangeLabel: View {
    let quote: StocksService.Quote
    var body: some View {
        Text(String(format: "%@%.2f%%", quote.change >= 0 ? "+" : "", quote.changePercent))
            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
            .foregroundStyle(quote.change >= 0 ? Color.green : Color.red)
    }
}

/// Today's line, scaled to its own range (drawn by the shared Sparkline shape).
private struct PriceLine: View {
    let values: [Double]
    let up: Bool
    var body: some View {
        let lo = values.min() ?? 0, span = max((values.max() ?? 0) - lo, 0.0001)
        Sparkline(values: values.map { ($0 - lo) / span }, count: values.count)
            .stroke(up ? Color.green : Color.red, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            .accessibilityHidden(true)
    }
}
