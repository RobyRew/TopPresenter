//
//  LiveGraph.swift
//  TopPresenter
//
//  One number over time: how fast a line is, how many watch. One line in ink,
//  since there is only one in each; the pointer reads a moment out of it.
//

import Charts
import SwiftUI

struct LiveGraph: View {
    let samples: [Audience.Sample]
    /// Where it should be.
    var goal: Double?
    /// Beside a number, without axes and without being read.
    var isSmall = false
    let words: (Double) -> String
    @State private var time: Date?

    /// As many as there are points to draw, each the mean of those it stands
    /// for.
    static func thinned(_ samples: [Audience.Sample], to most: Int) -> [Audience.Sample] {
        guard samples.count > most else { return samples }
        let size = Int((Double(samples.count) / Double(most)).rounded(.up))
        return stride(from: 0, to: samples.count, by: size).map { from in
            let part = samples[from..<min(from + size, samples.count)]
            return Audience.Sample(time: part[part.startIndex + part.count / 2].time, value: part.reduce(0) { $0 + $1.value } / Double(part.count))
        }
    }

    var body: some View {
        let shown = Self.thinned(samples, to: isSmall ? 60 : 180), top = max(shown.map(\.value).max() ?? 0, goal ?? 0, 1) * 1.15
        let read = time.flatMap { time in shown.min { abs($0.time.timeIntervalSince(time)) < abs($1.time.timeIntervalSince(time)) } }
        // In the first minutes three times the same minute stood under it.
        let isShort = shown.last.map { $0.time.timeIntervalSince(shown[0].time) < 240 } ?? true
        Chart {
            ForEach(shown, id: \.time) { sample in
                AreaMark(x: .value("", sample.time), y: .value("", sample.value)).foregroundStyle(Palette.ink.opacity(0.08))
                LineMark(x: .value("", sample.time), y: .value("", sample.value)).foregroundStyle(Palette.ink.opacity(0.75)).lineStyle(StrokeStyle(lineWidth: isSmall ? 1.5 : 2, lineCap: .round, lineJoin: .round))
            }
            .interpolationMethod(.monotone)
            if let goal, !isSmall {
                RuleMark(y: .value("", goal)).foregroundStyle(Palette.secondary.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) { Text(String(localized: "needed", comment: "On a line in a graph of the speed of a stream")).font(.system(size: 10)).foregroundStyle(Palette.secondary) }
            }
            if let read, !isSmall {
                RuleMark(x: .value("", read.time)).foregroundStyle(Palette.secondary.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        HStack(spacing: 6) {
                            Text(words(read.value)).fontWeight(.semibold)
                            Text(read.time, format: .dateTime.hour().minute().second()).foregroundStyle(Palette.secondary)
                        }
                        .font(.system(size: 11)).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Palette.panel, in: .rect(cornerRadius: Corner.small, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Palette.hairline) }
                    }
                PointMark(x: .value("", read.time), y: .value("", read.value)).foregroundStyle(Palette.ink).symbolSize(46)
            }
        }
        .chartYScale(domain: 0...top)
        .chartXAxis(isSmall ? .hidden : .visible)
        .chartYAxis(isSmall ? .hidden : .visible)
        .chartXAxis { if !isSmall { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: isShort ? .dateTime.hour().minute().second() : .dateTime.hour().minute()).font(.system(size: 10)).foregroundStyle(Palette.secondary) } } }
        .chartYAxis {
            if !isSmall {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(Palette.hairline)
                    if let number = value.as(Double.self) { AxisValueLabel { Text(words(number)).font(.system(size: 10)).monospacedDigit().foregroundStyle(Palette.secondary) } }
                }
            }
        }
        .chartXSelection(value: $time)
        .allowsHitTesting(!isSmall)
        .transaction { $0.animation = nil }
        .accessibilityElement()
        .accessibilityValue(samples.last.map { words($0.value) } ?? "")
    }
}
