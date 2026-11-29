import BetterBlueKit
import SwiftUI

/// Recent drives from Bluelink's trip details: distance, efficiency, and where
/// the energy went (driving, climate, accessories, battery care).
struct TripsView: View {
    /// `-previewTrips` shows sample drives without signing in.
    var demo = false
    @State private var trips: [EVTripSummary] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isLoading && trips.isEmpty {
                    ProgressView("Loading trips…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if let errorMessage, trips.isEmpty {
                    Text(errorMessage).font(.subheadline).foregroundStyle(.orange)
                } else if trips.isEmpty {
                    Text("No recent trips. Hyundai lists drives here a little while after they end.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    TripSummaryCard(trips: trips)
                    tripList
                }
            }
            .padding(20)
        }
        .ionScreen(focusY: 0.2)
        .navigationTitle("Trips")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            trips = demo ? DemoTrips.make() : try await CarService.shared.trips()
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't load trips: \((error as? APIError)?.message ?? error.localizedDescription)"
        }
    }

    private var days: [(day: Date, trips: [EVTripSummary])] {
        let grouped = Dictionary(grouping: trips) { Calendar.current.startOfDay(for: $0.startDate) }
        return grouped.keys.sorted(by: >).map { ($0, grouped[$0]!.sorted { $0.startDate > $1.startDate }) }
    }

    private var tripList: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(days, id: \.day) { day in
                GroupedSection(title: dayTitle(day.day)) {
                    ForEach(day.trips) { TripRow(trip: $0) }
                }
            }
        }
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

// MARK: - Energy breakdown

/// Where a trip's energy went, in Wh.
private struct EnergyBreakdown {
    var driving = 0, climate = 0, accessories = 0, batteryCare = 0

    init(_ trips: [EVTripSummary]) {
        for trip in trips {
            driving += trip.drivetrainEnergy
            climate += trip.climateEnergy
            accessories += trip.accessoriesEnergy
            batteryCare += trip.batteryCareEnergy
        }
    }

    var total: Int { driving + climate + accessories + batteryCare }

    static let drivingColor = Color(red: 0x8A / 255, green: 0x7C / 255, blue: 0xFF / 255)
    static let climateColor = Color.orange
    static let accessoriesColor = Color(red: 0x22 / 255, green: 0xA2 / 255, blue: 0x74 / 255)
    static let batteryColor = Color.cyan

    var parts: [(name: String, wh: Int, color: Color)] {
        [("Driving", driving, Self.drivingColor), ("Climate", climate, Self.climateColor),
         ("Accessories", accessories, Self.accessoriesColor), ("Battery care", batteryCare, Self.batteryColor)]
    }
}

private struct BreakdownBar: View {
    let breakdown: EnergyBreakdown
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(breakdown.parts.filter { $0.wh > 0 }, id: \.name) { part in
                    RoundedRectangle(cornerRadius: height / 2)
                        .fill(part.color)
                        .frame(width: max(height, proxy.size.width * Double(part.wh) / Double(max(breakdown.total, 1)) - 2))
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Summary

private struct TripSummaryCard: View {
    let trips: [EVTripSummary]

    private var units: Distance.Units { trips.first?.distance.units ?? .miles }
    private var distance: Double { trips.reduce(0) { $0 + $1.distance.units.convert($1.distance.length, to: units) } }
    private var kWh: Double { Double(trips.reduce(0) { $0 + $1.totalEnergyUsed }) / 1000 }
    private var regenKWh: Double { Double(trips.reduce(0) { $0 + $1.regenEnergy }) / 1000 }
    private var breakdown: EnergyBreakdown { EnergyBreakdown(trips) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Efficiency, last \(trips.count) trips").font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(kWh > 0 ? (distance / kWh).formatted(.number.precision(.fractionLength(1))) : "--")
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                    Text("\(units.abbreviation)/kWh").font(.headline).foregroundStyle(.secondary)
                }
                Text("\(Int(distance.rounded()).formatted()) \(units.abbreviation) · \(kWh.formatted(.number.precision(.fractionLength(1)))) kWh used · \(regenKWh.formatted(.number.precision(.fractionLength(1)))) kWh regenerated")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if breakdown.total > 0 {
                BreakdownBar(breakdown: breakdown)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: 8) {
                    ForEach(breakdown.parts, id: \.name) { part in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(part.color).frame(width: 10, height: 10)
                            Text(part.name).font(.caption.weight(.semibold))
                            Spacer(minLength: 4)
                            Text("\(Int((Double(part.wh) / Double(breakdown.total) * 100).rounded()))%")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .surface()
    }
}

// MARK: - Row

private struct TripRow: View {
    let trip: EVTripSummary

    private var units: Distance.Units { trip.distance.units }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(trip.distance.length.formatted(.number.precision(.fractionLength(1)))) \(units.abbreviation)")
                        .font(.body.weight(.semibold)).monospacedDigit()
                    Text("\(trip.startDate.formatted(date: .omitted, time: .shortened)) · \(trip.formattedDuration) · avg \(Int(trip.avgSpeed)) mph")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(trip.totalEnergyUsed > 0
                         ? trip.efficiency(in: units).formatted(.number.precision(.fractionLength(1))) : "--")
                        .font(.body.weight(.semibold)).monospacedDigit()
                    Text("\(units.abbreviation)/kWh").font(.caption).foregroundStyle(.secondary)
                }
            }
            BreakdownBar(breakdown: EnergyBreakdown([trip]), height: 5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
