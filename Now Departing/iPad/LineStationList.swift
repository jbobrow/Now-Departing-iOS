//
//  LineStationList.swift
//  Now Departing
//
//  A line's stations as a list (E3), the Stations half of a line's screen:
//  the closest station's next trains, then every stop by borough on the line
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
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                if let here {
                    StationDeparturesCard(
                        line: line,
                        station: here,
                        caption: hereCaption,
                        trips: trips,
                        isLoaded: isLoaded,
                        now: now
                    )
                    .frame(maxWidth: 640, alignment: .leading)
                }

                let sections = LineStationSection.sections(for: runs)
                HStack(alignment: .top, spacing: 36) {
                    ForEach(0..<columns, id: \.self) { column in
                        VStack(alignment: .leading, spacing: 24) {
                            ForEach(LineStationSection.split(sections, into: columns).at(column) ?? []) { section in
                                sectionView(section)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
            .padding(.bottom, 40)
        }
    }

    private func sectionView(_ section: LineStationSection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(section.name.uppercased()) · \(section.stations.count) STATIONS")
                .font(DashboardStyle.medium(13))
                .tracking(0.6)
                .foregroundStyle(DashboardStyle.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(section.stations.enumerated()), id: \.offset) { index, station in
                NavigationLink(value: DashboardRoute.station(station)) {
                    LineStopRow(
                        line: line,
                        station: station,
                        isHere: here.map(LineMapCanvas.key) == LineMapCanvas.key(station),
                        joinsAbove: index > 0 && section.joined.at(index - 1) == true,
                        joinsBelow: section.joined.at(index) == true
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A run of a line's stations in one borough.
struct LineStationSection: Identifiable {
    let id: Int
    let name: String
    let stations: [Station]
    /// Whether each station is next to the one after it along the line; false
    /// where a branch ends and the list carries on with another
    let joined: [Bool]

    /// The line's stations in order, each once, cut where the borough changes.
    static func sections(for runs: [[Station]]) -> [LineStationSection] {
        var adjacent = Set<String>()
        for run in runs {
            for (a, b) in zip(run, run.dropFirst()) {
                adjacent.insert(LineMapCanvas.key(a) + ">" + LineMapCanvas.key(b))
                adjacent.insert(LineMapCanvas.key(b) + ">" + LineMapCanvas.key(a))
            }
        }
        let stations = LineMapCanvas.unique(runs.flatMap { $0 })
        var sections: [LineStationSection] = []
        var current: [Station] = []
        var currentName = ""
        func close() {
            guard !current.isEmpty else { return }
            let joined = current.indices.map { i in
                i + 1 < current.count && adjacent.contains(LineMapCanvas.key(current[i]) + ">" + LineMapCanvas.key(current[i + 1]))
            }
            sections.append(LineStationSection(id: sections.count, name: currentName, stations: current, joined: joined))
            current = []
        }
        for station in stations {
            let name = LineMaps.borough(of: station) ?? "Stations"
            if name != currentName { close(); currentName = name }
            current.append(station)
        }
        close()
        return sections
    }

    /// Sections spread over `count` columns in order, about even by stations.
    static func split(_ sections: [LineStationSection], into count: Int) -> [[LineStationSection]] {
        guard count > 1 else { return [sections] }
        let total = sections.reduce(0) { $0 + $1.stations.count + 2 }
        var columns: [[LineStationSection]] = [[]]
        var filled = 0
        for section in sections {
            let size = section.stations.count + 2
            if columns.count < count, filled > 0, filled + size / 2 > total * columns.count / count {
                columns.append([])
            }
            columns[columns.count - 1].append(section)
            filled += size
        }
        while columns.count < count { columns.append([]) }
        return columns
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
