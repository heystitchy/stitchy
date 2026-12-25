// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import IOKit
import SwiftUI

/// CPU and memory load from public Mach host statistics. Sampled only while
/// the view showing it is on screen; nothing runs in the background.
enum SystemStats {
    struct CPUTicks: Equatable { var busy: UInt64; var total: UInt64 }

    static func cpuTicks() -> CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks   // user, system, idle, nice
        let user = UInt64(t.0), system = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        return CPUTicks(busy: user + system + nice, total: user + system + idle + nice)
    }

    /// 0...1 load between two samples.
    static func cpuLoad(from a: CPUTicks, to b: CPUTicks) -> Double {
        guard b.total > a.total, b.busy >= a.busy else { return 0 }
        return min(Double(b.busy - a.busy) / Double(b.total - a.total), 1)
    }

    /// Used memory (active + wired + compressed) as 0...1 of physical RAM, like Activity Monitor's "Memory Used".
    static func memoryUsed() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = UInt64(getpagesize())
        let used = (UInt64(info.active_count) + UInt64(info.wire_count) + UInt64(info.compressor_page_count)) * page
        return min(Double(used) / Double(ProcessInfo.processInfo.physicalMemory), 1)
    }
}

extension SystemStats {
    /// GPU busy 0...1 from the IOAccelerator "PerformanceStatistics" registry
    /// entry (public IOKit registry read; nil when the driver doesn't report it).
    static func gpuUtilization() -> Double? {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var best: Double?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any],
                  let percent = (stats["Device Utilization %"] ?? stats["GPU Activity(%)"]) as? NSNumber else { continue }
            best = max(best ?? 0, min(percent.doubleValue / 100, 1))
        }
        return best
    }
}

/// Compact meters with a rolling 1-minute history.
struct SystemStatsView: View {
    @State private var cpu: [Double] = []
    @State private var memory: [Double] = []
    @State private var gpu: [Double] = []
    /// Decided once, so the GPU meter never pops in and shifts the row.
    @State private var hasGPU = SystemStats.gpuUtilization() != nil
    private static let samples = 30   // 30 × 2 s

    var body: some View {
        GeometryReader { geo in
            // Side by side; on a tall card, one under the other.
            let row = geo.size.width >= geo.size.height
            let n: CGFloat = hasGPU ? 3 : 2
            let ring = row ? min((geo.size.width - 8 * (n - 1)) / n, (geo.size.height - 6) / 1.2, geo.size.height - 22) : (geo.size.height - 10 * (n - 1)) / n
            (row ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 10))) {
                meter("CPU", cpu, .green, ring, row)
                meter("Memory", memory, .cyan, ring, row)
                if hasGPU { meter("GPU", gpu, .indigo, ring, row) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            var last = SystemStats.cpuTicks()
            if let m = SystemStats.memoryUsed() { push(&memory, m) }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                let now = SystemStats.cpuTicks()
                if let last, let now { push(&cpu, SystemStats.cpuLoad(from: last, to: now)) }
                last = now
                if let m = SystemStats.memoryUsed() { push(&memory, m) }
                if hasGPU, let g = SystemStats.gpuUtilization() { push(&gpu, g) }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// No animation: a Shape path with a changing point count can't interpolate and would flicker.
    private func push(_ list: inout [Double], _ value: Double) {
        list.append(value)
        if list.count > Self.samples { list.removeFirst(list.count - Self.samples) }
    }

    /// A gauge ring with the reading inside and the name under it.
    private func meter(_ title: String, _ values: [Double], _ tint: Color, _ side: CGFloat, _ row: Bool) -> some View {
        let line = side * 0.13
        return (row ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))) {
            ZStack {
                ProgressRing(fraction: values.last ?? 0, color: tint, lineWidth: line).padding(line / 2)
                    .animation(.smooth(duration: 0.6), value: values.last)
                Text(values.last.map { "\(Int(($0 * 100).rounded()))" } ?? "–")
                    .font(.system(size: side * 0.34, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
            }
            .frame(width: side, height: side)
            Text(title)
                .font(.system(size: row ? max(12, side * 0.14) : 17, weight: .semibold))
                .foregroundStyle(Color.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: row ? .center : .leading)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)   // equal columns: changing digits never move the row
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(Int(((values.last ?? 0) * 100).rounded())) percent")
    }
}

/// Right-aligned history line (newest on the right).
struct Sparkline: Shape {
    var values: [Double]
    var count: Int
    var closed = false

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard values.count > 1 else { return p }
        let step = rect.width / CGFloat(max(count - 1, 1))
        let start = rect.maxX - step * CGFloat(values.count - 1)
        let points = values.enumerated().map { CGPoint(x: start + step * CGFloat($0), y: rect.maxY - rect.height * CGFloat($1)) }
        p.move(to: points[0])
        points.dropFirst().forEach { p.addLine(to: $0) }
        if closed {
            p.addLine(to: CGPoint(x: points.last!.x, y: rect.maxY))
            p.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            p.closeSubpath()
        }
        return p
    }
}
