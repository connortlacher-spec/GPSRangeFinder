import SwiftUI

struct ScorecardView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let hole = app.currentHole {
                    Section("Hole \(hole.number)" + (hole.par.map { " · Par \($0)" } ?? "")) {
                        BigStepper(title: "Strokes", value: current(\.strokes, hole: hole.number), defaultValue: hole.par ?? 4) {
                            app.round?.setStrokes($0, hole: hole.number)
                        }
                        BigStepper(title: "Putts", value: current(\.putts, hole: hole.number), defaultValue: 2) {
                            app.round?.setPutts($0, hole: hole.number)
                        }
                    }
                }
                if let course = app.course, let round = app.round {
                    Section {
                        ForEach(course.holes) { h in
                            Button { app.goToHole(h.number); dismiss() } label: { row(h, round.scores[h.number]) }
                                .listRowBackground(h.number == round.currentHole ? Color.rfAccent.opacity(0.15) : nil)
                                .accessibilityHint("Go to hole \(h.number)")
                        }
                    } header: {
                        HStack {
                            Text("Hole").frame(width: 44, alignment: .leading)
                            Text("Par").frame(width: 36)
                            Spacer()
                            Text("Putts").frame(width: 48)
                            Text("Score").frame(width: 52)
                        }
                    } footer: {
                        HStack {
                            Text("Total").font(.headline)
                            Spacer()
                            Text("\(round.totalStrokes)  (\(Round.formatToPar(round.toPar(course: course))))")
                                .font(.headline.monospacedDigit())
                        }
                        .foregroundStyle(.primary)
                        .padding(.top, 8)
                    }
                }
            }
            .navigationTitle("Scorecard")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ h: Hole, _ s: HoleScore?) -> some View {
        let isCurrent = h.number == app.round?.currentHole
        return HStack {
            Text("\(h.number)").font(.body.weight(isCurrent ? .heavy : .regular)).frame(width: 44, alignment: .leading)
            Text(h.par.map(String.init) ?? "–").frame(width: 36).foregroundStyle(.secondary)
            Spacer()
            Text(s?.putts.map(String.init) ?? "–").frame(width: 48).foregroundStyle(.secondary)
            Text(s?.strokes.map(String.init) ?? "–")
                .font(.body.weight(.bold))
                .frame(width: 52)
                .foregroundStyle(scoreColor(s?.strokes, par: h.par))
        }
        .monospacedDigit()
        .foregroundStyle(.primary)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hole \(h.number)\(h.par.map { ", par \($0)" } ?? ""), \(s?.strokes.map { "\($0) strokes" } ?? "no score")\(s?.putts.map { ", \($0) putts" } ?? "")")
    }

    private func scoreColor(_ strokes: Int?, par: Int?) -> Color {
        guard let strokes, let par else { return .primary }
        if strokes < par { return .rfAccent }
        if strokes > par { return .orange }
        return .primary
    }

    private func current(_ key: KeyPath<HoleScore, Int?>, hole: Int) -> Int? {
        app.round?.scores[hole]?[keyPath: key]
    }
}

/// Glove-friendly stepper with 56pt buttons. From empty, "+" enters the default (par / 2 putts)
/// and "−" one under it, so the most common scores take a single tap.
private struct BigStepper: View {
    let title: String
    let value: Int?
    let defaultValue: Int
    let set: (Int?) -> Void

    init(title: String, value: Int?, defaultValue: Int, set: @escaping (Int?) -> Void) {
        self.title = title; self.value = value; self.defaultValue = defaultValue; self.set = set
    }

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            button("minus") { set(value.map { $0 - 1 } ?? max(0, defaultValue - 1)) }
                .accessibilityLabel("Decrease \(title.lowercased())")
            Text(value.map(String.init) ?? "–")
                .font(.title.bold().monospacedDigit())
                .frame(width: 56)
            button("plus") { set(value.map { $0 + 1 } ?? defaultValue) }
                .accessibilityLabel("Increase \(title.lowercased())")
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(value.map(String.init) ?? "not set")
        .sensoryFeedback(.selection, trigger: value)
    }

    private func button(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title3.weight(.bold)).frame(width: 56, height: 56)
                .background(Color.white.opacity(0.1), in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct HazardsSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                let items = app.hazardDistances
                if items.isEmpty {
                    ContentUnavailableView("No hazards ahead", systemImage: "checkmark.circle",
                                           description: Text("Nothing mapped near your line to the \(app.target == nil ? "green" : "target")."))
                } else {
                    Section {
                        ForEach(items) { hz in
                            HStack(spacing: 12) {
                                Image(systemName: hz.hazard.kind == .water ? "drop.fill" : "circle.dotted")
                                    .foregroundStyle(hz.hazard.kind == .water ? Color.rfWater : Color.rfBunker)
                                    .frame(width: 28)
                                VStack(alignment: .leading) {
                                    Text(hz.hazard.kind == .water ? "Water" : "Bunker").font(.headline)
                                    Text(sideText(hz.side)).font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                value("Reach", hz.reach)
                                value("Carry", hz.carry)
                            }
                            .frame(minHeight: 52)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(hz.hazard.kind == .water ? "Water" : "Bunker"), \(sideText(hz.side)). Reach \(app.unit.format(hz.reach)), carry \(app.unit.format(hz.carry)) \(app.unit.spokenLabel).")
                        }
                    } footer: {
                        Text("Along your line to the \(app.target == nil ? "green" : "target"). Distances in \(app.unit.spokenLabel).")
                    }
                }
            }
            .navigationTitle("Hazards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func value(_ label: String, _ meters: Double) -> some View {
        VStack(spacing: 0) {
            Text(app.unit.format(meters)).font(.title2.bold().monospacedDigit())
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
        .frame(width: 64)
    }

    private func sideText(_ s: HazardDistance.Side) -> String {
        switch s {
        case .left: "Left"
        case .right: "Right"
        case .center: "In play"
        }
    }
}

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                Section("Distances") {
                    Picker("Units", selection: $app.unit) {
                        Text("Yards").tag(DistanceUnit.yards)
                        Text("Meters").tag(DistanceUnit.meters)
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Toggle("Auto-advance holes", isOn: $app.autoAdvance)
                    Toggle("Keep screen awake during round", isOn: $app.keepScreenAwake)
                } footer: {
                    Text("Auto-advance switches to the next hole when you stand on its tee. Changing holes by hand pauses it for two minutes.")
                }
                Section("About") {
                    LabeledContent("Course data", value: "OpenStreetMap")
                    Text("Course maps © OpenStreetMap contributors, available under the Open Database License. Missing a green? Tap it on the map and choose “Set as Green” — it's saved on this iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Link("Improve this course on OpenStreetMap", destination: URL(string: "https://www.openstreetmap.org/")!)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
