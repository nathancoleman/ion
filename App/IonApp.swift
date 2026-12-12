import AppIntents
import BackgroundTasks
import SwiftUI

@main
struct IonApp: App {
    @State private var store = CarStore()
    @Environment(\.scenePhase) private var scenePhase
    nonisolated static let refreshTask = "com.nathancoleman.ion.refresh"

    var body: some Scene {
        WindowGroup {
            Group {
                // `-previewLogin` (debug launch argument) shows sign-in without signing out.
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-previewHistory") {
                    NavigationStack { ChargingHistoryView() }
                } else if args.contains("-previewCharging") {
                    ChargingSheet().task { await store.onAppear() }
                } else if args.contains("-previewClimate") {
                    ClimateSheet()
                } else if store.isSignedIn && !args.contains("-previewLogin") {
                    DashboardView()
                } else {
                    LoginView()
                }
            }
            .environment(store)
            // Sketch and Illustrated are light themes; Ion follows the system setting.
            .ionAppearance()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { Self.scheduleRefresh() }
        }
        // Reads Hyundai's cached status (never wakes the car) so charging
        // sessions and widgets stay current while the app is closed.
        .backgroundTask(.appRefresh(Self.refreshTask)) {
            Self.scheduleRefresh()
            _ = try? await MainActor.run { CarService.shared }.refreshStatus(cached: true)
        }
    }
}

extension IonApp {
    nonisolated static func scheduleRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTask)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

struct IonShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LockCarIntent(), phrases: ["Lock my car with \(.applicationName)"],
                    shortTitle: "Lock Car", systemImageName: "lock.fill")
        AppShortcut(intent: UnlockCarIntent(), phrases: ["Unlock my car with \(.applicationName)"],
                    shortTitle: "Unlock Car", systemImageName: "lock.open.fill")
        AppShortcut(intent: StartClimateIntent(), phrases: ["Warm up my car with \(.applicationName)",
                                                            "Start climate with \(.applicationName)"],
                    shortTitle: "Start Climate", systemImageName: "fan.fill")
        AppShortcut(intent: StopClimateIntent(), phrases: ["Stop climate with \(.applicationName)"],
                    shortTitle: "Stop Climate", systemImageName: "fan.slash")
    }
}


/// App background: a clean studio spotlight where the car sits (Ion), plain
/// paper (Sketch) or an illustrated landscape (Illustrated).
struct PixelGridBackground: View {
    /// Vertical center of the clean, lit area (where the car is), as a fraction of the height.
    var focusY: Double = 0.42
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let illustrated = Theme.isIllustrated
        let sketch = Theme.isSketch && !illustrated
        let paper = Theme.background
        let spotlight = Theme.spotlight
        let background = Theme.background
        Canvas { context, size in
            // Soft spotlight behind the car
            let center = CGPoint(x: size.width * 0.5, y: size.height * focusY)
            if illustrated {
                drawScene(in: &context, size: size, paper: paper, dark: colorScheme == .dark)
                return
            }
            if sketch {
                // Plain warm paper.
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paper))
                return
            }
            context.fill(
                Path(CGRect(origin: .zero, size: size)),
                with: .radialGradient(
                    Gradient(colors: [spotlight, background]),
                    center: center, startRadius: 0, endRadius: max(size.width, size.height) * 0.55
                )
            )
        }
        .background(Theme.background)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Illustrated: a flat, inked landscape the car stands in front of (sky, sun or
    /// moon and stars, layered mountains, a plain ground), fading into the
    /// theme's paper below so cards stay readable.
    private func drawScene(in context: inout GraphicsContext, size: CGSize, paper: Color, dark: Bool) {
        let w = size.width, h = size.height
        let horizon = h * (focusY + 0.03)
        let ink = dark ? Color(red: 0.05, green: 0.07, blue: 0.14) : Color(red: 0.11, green: 0.13, blue: 0.19)
        let sky = dark ? [Color(red: 0.07, green: 0.12, blue: 0.32), Color(red: 0.16, green: 0.27, blue: 0.55)]
                       : [Color(red: 0.55, green: 0.74, blue: 0.93), Color(red: 0.84, green: 0.91, blue: 0.97)]
        let far = dark ? Color(red: 0.20, green: 0.25, blue: 0.40) : Color(red: 0.62, green: 0.69, blue: 0.80)
        let near = dark ? Color(red: 0.27, green: 0.30, blue: 0.38) : Color(red: 0.47, green: 0.52, blue: 0.60)
        let snow = dark ? Color(red: 0.78, green: 0.82, blue: 0.90) : .white
        let ground = dark ? Color(red: 0.42, green: 0.46, blue: 0.54) : Color(red: 0.86, green: 0.88, blue: 0.86)

        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(paper))
        let skyRect = CGRect(x: 0, y: 0, width: w, height: horizon)
        context.fill(Path(skyRect), with: .linearGradient(Gradient(colors: sky),
                     startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))

        if dark {
            // Stars on a fixed pattern so they don't jump between renders.
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func next() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Double(seed >> 33) / Double(1 << 31)
            }
            for _ in 0..<70 {
                let p = CGPoint(x: next() * w, y: next() * horizon * 0.8)
                let r = 0.6 + next() * 1.1
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.5 + next() * 0.5)))
            }
        }
        // Sun or moon: a flat disc low over the far ridge, clear of the title.
        let d = w * 0.22
        let disc = CGRect(x: w * 0.60, y: horizon - h * 0.13 - d / 2, width: d, height: d)
        context.fill(Path(ellipseIn: disc.insetBy(dx: -w * 0.03, dy: -w * 0.03)),
                     with: .color((dark ? Color.white : Color(red: 1, green: 0.95, blue: 0.75)).opacity(0.25)))
        context.fill(Path(ellipseIn: disc), with: .color(dark ? Color(red: 0.97, green: 0.97, blue: 0.93)
                                                               : Color(red: 1, green: 0.93, blue: 0.62)))

        // Mountains: a far, hazy ridge, then a nearer one with snow caps.
        func ridge(_ peaks: [(Double, Double)]) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: horizon))
            for (x, y) in peaks { path.addLine(to: CGPoint(x: w * x, y: horizon - h * y)) }
            path.addLine(to: CGPoint(x: w, y: horizon))
            path.closeSubpath()
            return path
        }
        let farPeaks: [(Double, Double)] = [(0, 0.08), (0.16, 0.15), (0.34, 0.09), (0.52, 0.18), (0.74, 0.10), (0.90, 0.16), (1, 0.10)]
        context.fill(ridge(farPeaks), with: .color(far))
        let nearPeaks: [(Double, Double)] = [(0, 0.05), (0.12, 0.11), (0.28, 0.04), (0.44, 0.13), (0.62, 0.05), (0.84, 0.11), (1, 0.05)]
        let nearRidge = ridge(nearPeaks)
        context.fill(nearRidge, with: .color(near))
        // Snow caps: the top of each near peak, clipped to the ridge.
        context.drawLayer { layer in
            layer.clip(to: nearRidge)
            for (x, y) in nearPeaks where y > 0.06 {
                let top = CGPoint(x: w * x, y: horizon - h * y)
                var cap = Path()
                cap.move(to: CGPoint(x: top.x - w * 0.12, y: top.y + h * 0.04))
                cap.addLine(to: top)
                cap.addLine(to: CGPoint(x: top.x + w * 0.12, y: top.y + h * 0.04))
                cap.addLine(to: CGPoint(x: top.x + w * 0.04, y: top.y + h * 0.025))
                cap.addLine(to: CGPoint(x: top.x - w * 0.02, y: top.y + h * 0.035))
                cap.closeSubpath()
                layer.fill(cap, with: .color(snow))
            }
        }
        context.stroke(nearRidge, with: .color(ink.opacity(0.6)), lineWidth: 1.5)

        // Ground: flat, with a couple of inked road lines, fading into paper.
        let groundRect = CGRect(x: 0, y: horizon, width: w, height: h - horizon)
        context.fill(Path(groundRect), with: .linearGradient(
            Gradient(stops: [.init(color: ground, location: 0), .init(color: ground, location: 0.35),
                             .init(color: paper, location: 1)]),
            startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: min(h, horizon + h * 0.35))))
        var horizonLine = Path()
        horizonLine.move(to: CGPoint(x: 0, y: horizon))
        horizonLine.addLine(to: CGPoint(x: w, y: horizon))
        context.stroke(horizonLine, with: .color(ink.opacity(0.7)), lineWidth: 1.5)
        for (start, end, depth) in [(0.0, 0.62, 0.10), (0.30, 0.95, 0.13)] {
            var road = Path()
            road.move(to: CGPoint(x: w * start, y: horizon + h * depth))
            road.addLine(to: CGPoint(x: w * end, y: horizon + h * 0.02))
            context.stroke(road, with: .color(ink.opacity(0.18)), lineWidth: 1.5)
        }
    }
}
