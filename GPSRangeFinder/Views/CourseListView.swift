import SwiftUI

struct CourseListView: View {
    @Environment(AppState.self) private var app
    @Environment(\.openURL) private var openURL

    @State private var nearby: [CourseSummary] = []
    @State private var recent: [CourseSummary] = []
    @State private var bundled: [CourseSummary] = []
    @State private var searchText = ""
    @State private var searchResults: [CourseSummary]?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var selected: CourseSummary?
    @State private var showSettings = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                permissionSection
                if searchResults == nil { suggestedSection }
                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Button("Try Again") { Task { await loadNearby() } }
                    }
                }
                if let searchResults {
                    Section("Results") {
                        if searchResults.isEmpty && !isLoading {
                            Text("No courses found for “\(searchText)”.").foregroundStyle(.secondary)
                        }
                        ForEach(searchResults) { row($0) }
                    }
                } else {
                    if !bundled.isEmpty {
                        Section {
                            ForEach(bundled) { row($0, offline: true) }
                        } header: {
                            Text("Trial Courses")
                        } footer: {
                            Text("Built into the app — no download or signal needed.")
                        }
                    }
                    let recentOnly = recent.filter { r in !bundled.contains { $0.id == r.id } }
                    if !recentOnly.isEmpty {
                        Section {
                            ForEach(recentOnly.prefix(5)) { row($0, offline: true) }
                        } header: {
                            Text("Recent")
                        } footer: {
                            Text("Saved on this iPhone — works without signal.")
                        }
                    }
                    Section("Nearby") {
                        if isLoading && nearby.isEmpty {
                            ForEach(0..<4, id: \.self) { _ in
                                Text("Loading course name").redacted(reason: .placeholder)
                            }
                        } else if nearby.isEmpty && !isLoading && app.location.point != nil && errorMessage == nil {
                            Text("No golf courses found within 25 km.").foregroundStyle(.secondary)
                        }
                        ForEach(nearby) { row($0) }
                    }
                }
                Section {
                } footer: {
                    Text("Course maps © OpenStreetMap contributors (ODbL).")
                        .font(.footnote)
                }
            }
            .navigationTitle("Courses")
            .searchable(text: $searchText, prompt: "Search courses by name")
            .onChange(of: searchText) { _, text in scheduleSearch(text) }
            .refreshable { await loadNearby() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Settings")
                }
            }
            .overlay { if isLoading && !nearby.isEmpty { ProgressView().controlSize(.large) } }
            .sheet(item: $selected) { CoursePreviewSheet(summary: $0) }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .task {
            recent = await app.courses.recentCourses()
            bundled = await app.courses.bundledCourses()
            if nearby.isEmpty { nearby = await app.courses.cachedNearby() }
            app.location.requestOneShot()
        }
        .onChange(of: app.location.point == nil) { _, isNil in
            if !isNil && !isLoading { Task { await loadNearby() } }
        }
    }

    // MARK: Sections

    @ViewBuilder private var permissionSection: some View {
        if app.location.needsPermission {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Find courses near you", systemImage: "location.fill").font(.headline)
                    Text("Your location is used to find nearby courses and measure distances. It never leaves your iPhone except to look up course maps.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button { app.location.requestPermission() } label: {
                        Text("Allow Location").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 6)
            }
        } else if app.location.isDenied {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Location is off", systemImage: "location.slash.fill").font(.headline)
                    Text("A rangefinder needs your location to measure distances. Turn on Location in Settings.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Text("Open Settings").frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 6)
            }
        }
    }

    /// "You're at X" — one tap from launch to a round when the golfer is already at the course.
    @ViewBuilder private var suggestedSection: some View {
        if let here = suggestedCourse {
            Section {
                Button { selected = here } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "flag.fill")
                            .font(.title2)
                            .frame(width: 48, height: 48)
                            .background(Color.rfAccent.opacity(0.2), in: Circle())
                            .foregroundStyle(Color.rfAccent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("You're at").font(.subheadline).foregroundStyle(.secondary)
                            Text(here.name).font(.title3.bold()).foregroundStyle(.primary)
                        }
                        Spacer()
                        Text("Play").font(.headline)
                            .padding(.horizontal, 18).frame(minHeight: 44)
                            .background(Color.rfAccent, in: Capsule())
                            .foregroundStyle(.black)
                    }
                    .padding(.vertical, 4)
                }
                .accessibilityLabel("You're at \(here.name). Play this course.")
            }
        }
    }

    private var suggestedCourse: CourseSummary? {
        guard let p = app.location.point, let first = nearby.first else { return nil }
        if let b = first.bounds, b.padded(meters: 100).contains(p) { return first }
        return Geo.distance(p, first.center) < 1200 ? first : nil
    }

    private func row(_ c: CourseSummary, offline: Bool = false) -> some View {
        Button { selected = c } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    if let p = app.location.point {
                        Text(distanceText(Geo.distance(p, c.center)))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if offline {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(.secondary)
                        .accessibilityLabel("Available offline")
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private func distanceText(_ meters: Double) -> String {
        let measurement = Measurement(value: meters, unit: UnitLength.meters)
        let unit: UnitLength = app.unit == .yards ? .miles : .kilometers
        return measurement.converted(to: unit).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1)))) + " away"
    }

    // MARK: Loading

    private func loadNearby() async {
        guard let p = app.location.point else { app.location.requestOneShot(); return }
        isLoading = true
        defer { isLoading = false }
        do {
            nearby = try await app.courses.nearbyCourses(around: p)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        recent = await app.courses.recentCourses()
    }

    private func scheduleSearch(_ text: String) {
        searchTask?.cancel()
        let query = text.trimmingCharacters(in: .whitespaces)
        guard query.count >= 3 else { searchResults = nil; return }
        let origin = app.location.point ?? nearby.first?.center ?? recent.first?.center
        // Local matches are instant (and work offline); network results replace them when they arrive.
        let local = (bundled + recent + nearby).filter { $0.name.localizedCaseInsensitiveContains(query) }
        searchResults = Array(Dictionary(local.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values)
        guard let origin else { return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(500)) // debounce typing
            guard !Task.isCancelled else { return }
            isLoading = true
            defer { isLoading = false }
            if let found = try? await app.courses.nearbyCourses(around: origin, name: query), !Task.isCancelled {
                searchResults = found
            }
        }
    }
}

/// Confirms the course and starts the round: the second (and last) tap before distances.
struct CoursePreviewSheet: View {
    let summary: CourseSummary
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var course: Course?
    @State private var error: Error?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if loading {
                    Spacer()
                    ProgressView("Downloading course map…").controlSize(.large)
                    Spacer()
                } else if let course {
                    courseInfo(course)
                    Spacer()
                    Button {
                        app.startRound(course: course)
                        dismiss()
                    } label: {
                        Text("Start Round").font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 60)
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(.black)
                } else {
                    Spacer()
                    let notMapped = (error as? CourseService.ServiceError) == .notMapped
                    ContentUnavailableView {
                        Label(notMapped ? "Holes not mapped" : "Couldn't load course", systemImage: notMapped ? "map" : "wifi.exclamationmark")
                    } description: {
                        Text(error?.localizedDescription ?? "")
                    }
                    Spacer()
                    if notMapped {
                        Button {
                            Task { await app.startFreePlay(summary); dismiss() }
                        } label: {
                            Text("Play with Tap-to-Measure").font(.headline).frame(maxWidth: .infinity, minHeight: 60)
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(.black)
                    } else {
                        Button { Task { await load() } } label: {
                            Text("Try Again").font(.headline).frame(maxWidth: .infinity, minHeight: 60)
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(.black)
                    }
                }
            }
            .padding()
            .navigationTitle(summary.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
    }

    private func courseInfo(_ c: Course) -> some View {
        VStack(spacing: 16) {
            HStack(spacing: 0) {
                stat("\(c.holes.count)", "Holes")
                stat(c.totalPar > 0 ? "\(c.totalPar)" : "—", "Par")
                stat("\(c.mappedHoleCount)", "Holes mapped")
            }
            if let note = c.note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let start = HoleTracker.initialHole(player: app.location.point, course: c)
            Label("Starting on hole \(start)", systemImage: "figure.golf")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        loading = true
        error = nil
        do { course = try await app.courses.course(for: summary) } catch { self.error = error }
        loading = false
    }
}
