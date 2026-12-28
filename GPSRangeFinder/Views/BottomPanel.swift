import SwiftUI

/// Distances + controls. Everything a golfer touches mid-round lives here, in the thumb zone.
struct BottomPanel: View {
    @Environment(AppState.self) private var app
    @Binding var showScorecard: Bool
    @Binding var showHazards: Bool
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        VStack(spacing: 10) {
            DistanceCard()
                .offset(x: dragOffset)
                .gesture(swipeBetweenHoles)
                .accessibilityAction(named: "Next hole") { app.nextHole() }
                .accessibilityAction(named: "Previous hole") { app.previousHole() }
            ControlBar(showScorecard: $showScorecard, showHazards: $showHazards)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }

    private var swipeBetweenHoles: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                dragOffset = v.translation.width * 0.4
            }
            .onEnded { v in
                if v.translation.width < -70 { app.nextHole() }
                else if v.translation.width > 70 { app.previousHole() }
                withAnimation(.snappy) { dragOffset = 0 }
            }
    }
}

// MARK: - Distance card

struct DistanceCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            greenColumn
                .frame(maxWidth: .infinity)
            Divider().frame(height: 110).overlay(Color.white.opacity(0.15))
            sideColumn
                .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.08)))
    }

    /// Back / CENTER / Front stacked like the green itself (back is farther = higher on screen).
    private var greenColumn: some View {
        let d = app.greenDistances
        let unit = app.unit
        return VStack(spacing: 0) {
            smallRow("BACK", unit.format(d?.back))
            Text(unit.format(d?.center))
                .font(.system(size: 84, weight: .heavy, design: .rounded).monospacedDigit())
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .foregroundStyle(.white.opacity(isWeakGPS ? 0.55 : 1))
                .contentTransition(.numericText())
                .animation(.snappy, value: d?.center.rounded())
            smallRow("FRONT", unit.format(d?.front))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText(d))
        .accessibilityAddTraits(.updatesFrequently)
    }

    /// Accuracy worse than ~30 m makes distances unreliable for club selection.
    private var isWeakGPS: Bool {
        guard let acc = app.location.location?.horizontalAccuracy else { return false }
        return acc > 30
    }

    private func smallRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.6))
            Text(value).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(.white.opacity(0.92))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    @ViewBuilder private var sideColumn: some View {
        if app.location.point == nil {
            status(icon: "location.magnifyingglass", title: "Finding GPS…",
                   detail: app.location.isDenied ? "Turn on Location in Settings" : "Move into open sky")
        } else if let t = app.target {
            // Before the "no green" prompt: the target panel holds the "Set as Green" button.
            TargetInfo(target: t)
        } else if isWeakGPS, let acc = app.location.location?.horizontalAccuracy {
            status(icon: "exclamationmark.triangle.fill", title: "Weak GPS",
                   detail: "±\(app.unit.format(acc)) \(app.unit.shortLabel) — distances may be off")
        } else if app.currentGreen == nil {
            status(icon: "hand.tap", title: "Tap your green",
                   detail: (app.course?.spareGreens?.isEmpty ?? true)
                       ? "Tap its middle on the map, then “Set as Green”"
                       : "Tap one of the outlined greens, then “Set as Green”")
        } else if let shot = app.round?.openShot, let p = app.location.point {
            metric(title: "SHOT", value: app.unit.format(Geo.distance(shot.start, p)), caption: "walking from mark", color: .rfTarget)
        } else if let last = app.round?.lastCompletedShot {
            metric(title: "LAST SHOT", value: app.unit.format(last.distance), caption: app.unit.spokenLabel, color: .rfAccent)
        } else if let hz = app.hazardDistances.first {
            metric(title: "\(hz.hazard.kind == .water ? "WATER" : "BUNKER") \(hz.side.rawValue)",
                   value: app.unit.format(hz.reach), caption: "carry \(app.unit.format(hz.carry))",
                   color: hz.hazard.kind == .water ? .rfWater : .rfBunker)
        } else if let d = app.greenDistances, d.center > 1500 {
            status(icon: "car.fill", title: "Far from hole", detail: "Distances update as you arrive")
        } else {
            status(icon: "hand.tap", title: "Tap the map", detail: "to measure to any spot")
        }
    }

    private func metric(title: String, value: String, caption: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(value).font(.system(size: 48, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text(caption).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title.lowercased()), \(value) \(app.unit.spokenLabel), \(caption)")
    }

    private func status(icon: String, title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(.white.opacity(0.8))
            Text(title).font(.headline).foregroundStyle(.white)
            Text(detail).font(.caption).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 6)
        .accessibilityElement(children: .combine)
    }

    private func accessibilityText(_ d: GreenDistances?) -> String {
        guard let d else { return "Distance unavailable" }
        let u = app.unit
        if isWeakGPS { return "Weak GPS. Center about \(u.format(d.center)) \(u.spokenLabel)." }
        return "Center \(u.format(d.center)) \(u.spokenLabel). Front \(u.format(d.front)), back \(u.format(d.back))."
    }
}

/// You → target and target → green, with actions for the target.
private struct TargetInfo: View {
    @Environment(AppState.self) private var app
    let target: GeoPoint

    var body: some View {
        let unit = app.unit
        let toTarget = app.location.point.map { Geo.distance($0, target) }
        let toGreen = app.currentGreen.map { Geo.distance(target, $0.center) }
        VStack(spacing: 4) {
            Text("TARGET").font(.caption.weight(.bold)).foregroundStyle(Color.rfTarget)
            Text(unit.format(toTarget))
                .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text(toGreen == nil ? "from you" : "then \(unit.format(toGreen)) to green")
                .font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                .lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                if app.currentHole?.green == nil || app.currentHole?.green?.outline.isEmpty == true {
                    Button("Set as Green") { app.setGreen(at: target) }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                        .foregroundStyle(.black)
                        .accessibilityHint(app.targetIsOnMappedGreen
                            ? "Uses this mapped green for the hole, with front and back distances"
                            : "Saves this spot as the middle of the green for this hole")
                }
                Button { app.target = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .accessibilityLabel("Clear target")
            }
            .padding(.top, 2)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Target \(unit.format(toTarget)) \(unit.spokenLabel), then \(unit.format(toGreen)) to the green")
    }
}

// MARK: - Control bar

private struct ControlBar: View {
    @Environment(AppState.self) private var app
    @Binding var showScorecard: Bool
    @Binding var showHazards: Bool
    @State private var markCount = 0

    var body: some View {
        HStack(spacing: 8) {
            barButton("chevron.left", "Prev", enabled: canGoBack) { app.previousHole() }
                .accessibilityLabel("Previous hole")

            Button {
                app.markShot()
                markCount += 1
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: app.round?.openShot == nil ? "mappin.and.ellipse" : "flag.fill")
                        .font(.title2.weight(.semibold))
                    Text(app.round?.openShot == nil ? "Mark Shot" : "Ball Here").font(.caption.weight(.bold))
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .background(Color.rfAccent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(.black)
            }
            .disabled(app.location.point == nil)
            .opacity(app.location.point == nil ? 0.5 : 1)
            .contextMenu {
                if app.round?.openShot != nil {
                    Button(role: .destructive) { app.cancelShot() } label: { Label("Cancel Shot", systemImage: "xmark") }
                }
            }
            .accessibilityHint(app.round?.openShot == nil
                ? "Saves where your ball is, then shows how far you walk to the next shot"
                : "Measures the shot to where you're standing and starts the next one")
            .sensoryFeedback(.impact(weight: .heavy), trigger: markCount)

            barButton("exclamationmark.triangle", "Hazards", enabled: !(app.currentHole?.hazards.isEmpty ?? true)) { showHazards = true }
            barButton("list.number", scoreLabel, enabled: true) { showScorecard = true }
                .accessibilityLabel("Scorecard, \(scoreLabel)")

            barButton("chevron.right", "Next", enabled: canGoForward) { app.nextHole() }
                .accessibilityLabel("Next hole")
        }
    }

    private var canGoBack: Bool { (app.holeIndex ?? 0) > 0 }
    private var canGoForward: Bool {
        guard let i = app.holeIndex, let c = app.course else { return false }
        return i + 1 < c.holes.count
    }

    private var scoreLabel: String {
        guard let r = app.round, let c = app.course, r.totalStrokes > 0 else { return "Score" }
        return Round.formatToPar(r.toPar(course: c)) == "—" ? "\(r.totalStrokes)" : Round.formatToPar(r.toPar(course: c))
    }

    private func barButton(_ icon: String, _ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.title3.weight(.semibold))
                Text(title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 58, height: 64)
            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(.white)
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}
