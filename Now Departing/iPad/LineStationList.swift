//
//  LineStationList.swift
//  Now Departing
//
//  A line's stations as a list (E3), the Stations half of a line's screen:
//  the closest station's next trains beside every stop drawn on the line
//  itself, with the lines you can change to.
//

import SwiftUI

struct LineStationList: View {
    let line: SubwayLine
    let runs: [[Station]]
    let here: Station?
    let hereCaption: String?
    let trips: [TrainTrip]
    let isLoaded: Bool
    let now: Date
    var columns: Int = 2

    var body: some View {
        let list = LineStationSection.whole(runs)
        if columns > 1 {
            // Times on the left; every stop down the right, one continuous line
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 0) {
                    closestCard
                }
                .frame(width: 400, alignment: .topLeading)

                ScrollView(.vertical, showsIndicators: false) {
                    // Room inside the scroll's edges for the pulse at your station
                    stops(list)
                        .padding(.leading, 18)
                        .padding(.top, 8)
                        .padding(.bottom, 40)
                }
                .overlay(alignment: .bottom) { ColumnBottomFade(height: 50) }
            }
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 28) {
                    closestCard
                    stops(list).padding(.leading, 18)
                }
                .padding(.bottom, 40)
            }
        }
    }

    @ViewBuilder
    private var closestCard: some View {
        if let here {
            StationDeparturesCard(
                line: line,
                station: here,
                caption: hereCaption,
                trips: trips,
                isLoaded: isLoaded,
                now: now
            )
        }
    }

    private func stops(_ list: LineStationSection) -> some View {
        // No spacing, so the line runs on from one row into the next
        VStack(alignment: .leading, spacing: 0) {
            Text("\(list.stations.count) STATIONS")
                .font(DashboardStyle.medium(13))
                .tracking(0.6)
                .foregroundStyle(DashboardStyle.secondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 4)
            ForEach(Array(list.stations.enumerated()), id: \.offset) { index, station in
                NavigationLink(value: DashboardRoute.station(station)) {
                    LineStopRow(
                        line: line,
                        station: station,
                        isHere: here.map(LineMapCanvas.key) == LineMapCanvas.key(station),
                        // One unbroken line from the first stop to the last
                        joinsAbove: index > 0,
                        joinsBelow: index < list.stations.count - 1
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A line's stations in order, each once.
struct LineStationSection {
    let stations: [Station]
    /// Whether each station is next to the one after it along the line; false
    /// where a branch ends and the list carries on with another
    let joined: [Bool]

    static func whole(_ runs: [[Station]]) -> LineStationSection {
        var adjacent = Set<String>()
        for run in runs {
            for (a, b) in zip(run, run.dropFirst()) {
                adjacent.insert(LineMapCanvas.key(a) + ">" + LineMapCanvas.key(b))
                adjacent.insert(LineMapCanvas.key(b) + ">" + LineMapCanvas.key(a))
            }
        }
        let stations = LineMapCanvas.unique(runs.flatMap { $0 })
        let joined = stations.indices.map { i in
            i + 1 < stations.count && adjacent.contains(LineMapCanvas.key(stations[i]) + ">" + LineMapCanvas.key(stations[i + 1]))
        }
        return LineStationSection(stations: stations, joined: joined)
    }
}

/// One stop on a continuous drawing of the line, with its transfers.
struct LineStopRow: View {
    let line: SubwayLine
    let station: Station
    var isHere: Bool = false
    var joinsAbove: Bool = true
    var joinsBelow: Bool = true

    @EnvironmentObject var stationDataManager: StationDataManager

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                VStack(spacing: 0) {
                    Rectangle().fill(joinsAbove ? line.bg_color : Color.clear).frame(width: 6)
                    Rectangle().fill(joinsBelow ? line.bg_color : Color.clear).frame(width: 6)
                }
                if isHere {
                    PulseRing(color: line.bg_color, size: 20)
                }
                // Hollow for stops the line only makes some of the time
                let partTime = station.serviceHours != nil && !isHere
                Circle()
                    .fill(partTime ? Color.black : Color.white)
                    .frame(width: isHere ? 20 : 12, height: isHere ? 20 : 12)
                    .overlay(Circle().strokeBorder(partTime ? Color.white : line.bg_color, lineWidth: isHere ? 5 : (partTime ? 1.5 : 3)))
            }
            .frame(width: 24)

            HStack(spacing: 10) {
                Text(station.display)
                    .font(isHere ? DashboardStyle.bold(17) : DashboardStyle.regular(15))
                    .foregroundStyle(isHere ? Color.white : Color(white: 0.9))
                    .lineLimit(1)
                // Transfers right after the name, so they read as part of the stop
                HStack(spacing: 3) {
                    ForEach(stationDataManager.transfers(at: station, from: line.id), id: \.self) { id in
                        DashboardLineBullet(line: SubwayLineFactory.line(for: id), size: 20)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension Array {
    /// The element at `index`, or nil past either end.
    func at(_ index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
