import BetterBlueKit
import Foundation

/// Sample drives for demo mode, shaped like Bluelink's trip details.
enum DemoTrips {
    static func make(now: Date = .now) -> [EVTripSummary] {
        // (days ago, hour, miles, minutes, climate share, avg mph)
        let shapes: [(Int, Int, Double, Int, Double, Double)] = [
            (0, 8, 14.2, 26, 0.08, 33), (0, 17, 15.1, 34, 0.06, 27),
            (1, 9, 6.4, 15, 0.12, 26), (2, 7, 14.0, 25, 0.10, 34),
            (2, 18, 22.8, 41, 0.05, 33), (3, 11, 3.1, 9, 0.18, 21),
            (5, 10, 128.6, 118, 0.04, 65), (5, 16, 131.2, 125, 0.05, 63),
            (6, 13, 8.9, 21, 0.09, 25),
        ]
        var odometer = 12_480.0
        return shapes.map { daysAgo, hour, miles, minutes, climateShare, avg in
            let start = Calendar.current.date(
                bySettingHour: hour, minute: 12, second: 0,
                of: now.addingTimeInterval(Double(-daysAgo) * 86400)) ?? now
            let wh = Int(miles * (avg > 50 ? 310 : 255))
            let climate = Int(Double(wh) * climateShare)
            let accessories = Int(Double(wh) * 0.03)
            let battery = avg > 50 ? Int(Double(wh) * 0.02) : 0
            defer { odometer -= miles }
            return EVTripSummary(
                distance: Distance(length: miles, units: .miles),
                odometer: Distance(length: odometer, units: .miles),
                accessoriesEnergy: accessories,
                totalEnergyUsed: wh,
                regenEnergy: Int(Double(wh) * (avg > 50 ? 0.06 : 0.18)),
                climateEnergy: climate,
                drivetrainEnergy: wh - climate - accessories - battery,
                batteryCareEnergy: battery,
                startDate: start,
                duration: .seconds(minutes * 60),
                avgSpeed: avg,
                maxSpeed: avg > 50 ? 78 : avg + 18
            )
        }
    }
}
