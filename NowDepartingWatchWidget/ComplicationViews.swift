//
//  ComplicationViews.swift
//  NowDepartingWatchWidget
//
//  How the complication draws in each family. All four lead with the line's
//  bullet and the next train's time.
//

import SwiftUI
import WidgetKit

struct ComplicationEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryCorner:
                CornerComplicationView(entry: entry)
            case .accessoryRectangular:
                RectangularComplicationView(entry: entry)
            case .accessoryInline:
                InlineComplicationView(entry: entry)
            default:
                CircularComplicationView(entry: entry)
            }
        }
        .containerBackground(for: .widget) { Color.clear }
        // Straight to this train's times; with no train yet, just the app
        .widgetURL(entry.train?.widgetURL)
    }
}

// MARK: - Text

extension ComplicationEntry {
    var line: SubwayLine? { train.map { SubwayLineFactory.line(for: $0.lineId) } }

    /// "5 min", or "Now" inside the last minute, as the app counts
    func timeText(_ departure: Date, short: Bool = false) -> String {
        let seconds = departure.timeIntervalSince(date)
        if seconds < 60 { return "Now" }
        return short ? "\(Int(seconds) / 60)m" : "\(Int(seconds) / 60) min"
    }

    var nextText: String? { departures.first.map { timeText($0) } }

    /// The trains after the next: "12 min, 19 min"
    var laterText: String? {
        let later = departures.dropFirst().prefix(2)
        return later.isEmpty ? nil : later.map { timeText($0) }.joined(separator: ", ")
    }

    /// What stands in for the time when no train is coming
    var emptyText: String {
        switch status {
        case .offline: return "No connection"
        case .noTrains: return "No trains"
        // The times it had have all passed and newer ones haven't arrived yet
        case .ok: return "No recent times"
        }
    }

    var isNextExpress: Bool { departures.first.map(expressDepartures.contains) ?? false }
}

// MARK: - Line Bullet

/// A line's circle. Tinted faces draw a complication in a single color, where a
/// filled circle would swallow its letter, so there it's an outline in the tint,
/// as on the iPhone's tinted widgets.
struct ComplicationLineBullet: View {
    let line: SubwayLine
    let size: CGFloat

    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        if renderingMode == .fullColor {
            label
                .foregroundColor(line.fg_color)
                .background(Circle().fill(line.bg_color))
        } else {
            label
                .overlay(Circle().strokeBorder(lineWidth: max(1.5, size * 0.07)))
                .widgetAccentable()
        }
    }

    private var label: some View {
        Text(line.label)
            .font(.custom("HelveticaNeue-Bold", size: size * 0.67))
            .frame(width: size, height: size)
    }
}

/// Shown in place of a bullet before there's any train to show.
private struct NoTrainGlyph: View {
    var size: CGFloat

    var body: some View {
        Image(systemName: "tram.fill")
            .font(.system(size: size, weight: .semibold))
            .widgetAccentable()
    }
}

// MARK: - Circular

/// The bullet over the next train's time.
struct CircularComplicationView: View {
    let entry: ComplicationEntry

    var body: some View {
        if let line = entry.line {
            VStack(spacing: 1) {
                ComplicationLineBullet(line: line, size: 23)
                Text(entry.departures.first.map { entry.timeText($0, short: true) } ?? "—")
                    .font(.custom("HelveticaNeue-Bold", size: 14))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
            }
            // Faces with room around the dial (Infograph's bezel) name the station
            .widgetLabel(entry.train?.stationDisplay ?? "")
        } else {
            NoTrainGlyph(size: 20)
                .widgetLabel("Add a favorite")
        }
    }
}

// MARK: - Corner

/// The bullet in the corner, with the next trains along the curve.
struct CornerComplicationView: View {
    let entry: ComplicationEntry

    var body: some View {
        if let line = entry.line {
            ComplicationLineBullet(line: line, size: 30)
                .widgetLabel(label)
        } else {
            NoTrainGlyph(size: 20)
                .widgetLabel("Add a favorite")
        }
    }

    private var label: String {
        guard let next = entry.nextText else { return entry.emptyText }
        guard let following = entry.departures.dropFirst().first else { return next }
        return "\(next), \(entry.timeText(following))"
    }
}

// MARK: - Rectangular

/// The bullet beside the station, the next train, and the two after it.
struct RectangularComplicationView: View {
    let entry: ComplicationEntry

    var body: some View {
        if let train = entry.train, let line = entry.line {
            HStack(spacing: 8) {
                ComplicationLineBullet(line: line, size: 38)
                VStack(alignment: .leading, spacing: 0) {
                    Text(train.stationDisplay)
                        .font(.custom("HelveticaNeue-Medium", size: 13))
                        .foregroundStyle(.secondary)
                    if let next = entry.departures.first {
                        ExpressMark.label(entry.timeText(next), isExpress: entry.isNextExpress, color: line.bg_color, fontSize: 22, textOnly: true)
                            .font(.custom("HelveticaNeue-Bold", size: 22))
                            .monospacedDigit()
                            .widgetAccentable()
                        Text(entry.laterText ?? TerminalStationsHelper.getToTerminalStation(for: train.lineId, direction: train.direction))
                            .font(.custom("HelveticaNeue-Medium", size: 13))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    } else {
                        Text(entry.emptyText)
                            .font(.custom("HelveticaNeue-Bold", size: 17))
                        Text(TerminalStationsHelper.getToTerminalStation(for: train.lineId, direction: train.direction))
                            .font(.custom("HelveticaNeue-Medium", size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: 8) {
                NoTrainGlyph(size: 24)
                    .frame(width: 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Add a favorite")
                        .font(.custom("HelveticaNeue-Bold", size: 16))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text("Its next trains show here")
                        .font(.custom("HelveticaNeue-Medium", size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Inline

/// One line of text: the line, the next train, then the station if it fits.
struct InlineComplicationView: View {
    let entry: ComplicationEntry

    var body: some View {
        if let train = entry.train {
            let time = "\(Self.circled(train.lineId)) \(entry.nextText ?? entry.emptyText)"
            // Narrow slots drop the station rather than cut it off mid-word
            ViewThatFits {
                Text("\(time) · \(train.stationDisplay)")
                Text("\(time) · \(train.stationName)")
                Text(time)
            }
        } else {
            Text("Add a favorite")
        }
    }

    /// The line as a circled letter or digit, which reads as a bullet in plain text.
    /// (An inline image would need Text(Image), which widgets draw as a gap.)
    static func circled(_ lineId: String) -> String {
        guard lineId.count == 1, let scalar = lineId.unicodeScalars.first else { return lineId }
        switch scalar {
        case "1"..."9": return String(UnicodeScalar(0x2460 + scalar.value - 0x31)!)
        case "A"..."Z": return String(UnicodeScalar(0x24B6 + scalar.value - 0x41)!)
        default: return lineId
        }
    }
}

// MARK: - Previews

#Preview("Circular", as: .accessoryCircular) {
    NowDepartingComplication()
} timeline: {
    ComplicationEntry.sample()
    ComplicationEntry(date: Date(), train: ComplicationEntry.sample().train, departures: [], status: .noTrains)
    ComplicationEntry(date: Date(), train: nil, departures: [])
}

#Preview("Corner", as: .accessoryCorner) {
    NowDepartingComplication()
} timeline: {
    ComplicationEntry.sample()
    ComplicationEntry(date: Date(), train: ComplicationEntry.sample().train, departures: [], status: .offline)
    ComplicationEntry(date: Date(), train: nil, departures: [])
}

#Preview("Rectangular", as: .accessoryRectangular) {
    NowDepartingComplication()
} timeline: {
    ComplicationEntry.sample()
    ComplicationEntry(date: Date(), train: ComplicationEntry.sample().train, departures: [], status: .noTrains)
    ComplicationEntry(date: Date(), train: nil, departures: [])
}

#Preview("Inline", as: .accessoryInline) {
    NowDepartingComplication()
} timeline: {
    ComplicationEntry.sample()
    ComplicationEntry(date: Date(), train: nil, departures: [])
}
