import SwiftUI

/// The in-round screen: satellite hole map with distances and every control in the thumb zone.
struct RoundView: View {
    @Environment(AppState.self) private var app
    @State private var showScorecard = false
    @State private var showHazards = false
    @State private var showSettings = false
    @State private var confirmEnd = false
    @State private var recenterTrigger = 0
    @State private var refreshError: String?

    var body: some View {
        ZStack {
            HoleMapView(recenterTrigger: recenterTrigger)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                HoleHeader(onMenu: menu)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                Spacer(minLength: 0)
                HStack {
                    Spacer()
                    Button { recenterTrigger += 1 } label: {
                        Image(systemName: "scope")
                            .font(.title3.weight(.semibold))
                            .frame(width: 52, height: 52)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Re-center hole")
                    .padding(.trailing, 12)
                    .padding(.bottom, 8)
                }
                BottomPanel(showScorecard: $showScorecard, showHazards: $showHazards)
            }
        }
        .sheet(isPresented: $showScorecard) { ScorecardView() }
        .sheet(isPresented: $showHazards) { HazardsSheet() }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .confirmationDialog("End this round?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End Round", role: .destructive) { app.endRound() }
        } message: {
            if let r = app.round, let c = app.course {
                Text("Score: \(r.totalStrokes) (\(Round.formatToPar(r.toPar(course: c)))). Your scorecard will be cleared.")
            }
        }
        .alert("Couldn't refresh course", isPresented: .constant(refreshError != nil)) {
            Button("OK") { refreshError = nil }
        } message: { Text(refreshError ?? "") }
        .sensoryFeedback(.selection, trigger: app.holeChangeCount)
    }

    @ViewBuilder private func menu() -> some View {
        if let course = app.course {
            Picker("Go to hole", selection: Binding(
                get: { app.round?.currentHole ?? 1 },
                set: { app.goToHole($0) }
            )) {
                ForEach(course.holes) { h in
                    Text("Hole \(h.number)" + (h.par.map { " · Par \($0)" } ?? "")).tag(h.number)
                }
            }
            .pickerStyle(.menu)
        }
        Button { Task {
            do { try await app.refreshCourseData() } catch { refreshError = error.localizedDescription }
        } } label: { Label("Refresh Course Map", systemImage: "arrow.clockwise") }
        if app.currentHole?.green != nil {
            Button { app.clearGreen() } label: { Label("Change This Hole's Green", systemImage: "flag.slash") }
        }
        Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
        Divider()
        Button(role: .destructive) { confirmEnd = true } label: { Label("End Round", systemImage: "flag.checkered") }
    }
}

// MARK: - Header

private struct HoleHeader<MenuContent: View>: View {
    @Environment(AppState.self) private var app
    @ViewBuilder var onMenu: () -> MenuContent

    var body: some View {
        HStack(spacing: 10) {
            if let hole = app.currentHole {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(hole.number)")
                        .font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                    VStack(alignment: .leading, spacing: 0) {
                        Text("HOLE").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        Text(subtitle(hole)).font(.subheadline.weight(.semibold))
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityTitle(hole))
            }
            Spacer()
            GPSBadge()
            Menu(content: onMenu) {
                Image(systemName: "ellipsis")
                    .font(.title3.weight(.bold))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Round menu")
        }
        .padding(.leading, 14)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func subtitle(_ h: Hole) -> String {
        var parts: [String] = []
        if let par = h.par { parts.append("Par \(par)") }
        if let len = h.lengthMeters { parts.append("\(app.unit.format(len)) \(app.unit.shortLabel)") }
        if let hcp = h.handicap { parts.append("HCP \(hcp)") }
        return parts.isEmpty ? (app.course?.name ?? "") : parts.joined(separator: " · ")
    }

    private func accessibilityTitle(_ h: Hole) -> String {
        var s = "Hole \(h.number)"
        if let par = h.par { s += ", par \(par)" }
        if let len = h.lengthMeters { s += ", \(app.unit.format(len)) \(app.unit.spokenLabel)" }
        return s
    }
}

/// Shows GPS accuracy so a poor fix is never trusted silently. Color is backed by text.
struct GPSBadge: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let q = app.location.quality
        let acc = app.location.location?.horizontalAccuracy
        HStack(spacing: 4) {
            Image(systemName: q == .none ? "location.slash" : "location.fill")
            Text(label(q, acc)).monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(color(q).opacity(0.25), in: Capsule())
        .foregroundStyle(color(q))
        .accessibilityLabel(q == .none ? "No GPS signal" : "GPS accuracy plus or minus \(app.unit.format(acc)) \(app.unit.spokenLabel)")
    }

    private func label(_ q: LocationService.Quality, _ acc: Double?) -> String {
        q == .none ? "No GPS" : "±\(app.unit.format(acc))"
    }

    private func color(_ q: LocationService.Quality) -> Color {
        switch q {
        case .good: .rfAccent
        case .fair: .yellow
        case .poor: .orange
        case .none: .red
        }
    }
}
