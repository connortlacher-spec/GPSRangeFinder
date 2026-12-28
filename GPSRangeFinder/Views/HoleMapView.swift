import SwiftUI
import MapKit

/// Satellite view of the current hole, rotated so it plays up the screen. Tap anywhere to measure.
struct HoleMapView: View {
    @Environment(AppState.self) private var app
    var recenterTrigger: Int

    @State private var position: MapCameraPosition = .automatic
    @State private var targetTapCount = 0

    var body: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: [.pan, .zoom, .rotate]) {
                UserAnnotation()

                // Hole not set up yet: outline the mapped greens so the golfer can tap theirs.
                if app.currentHole?.green == nil, let spare = app.course?.spareGreens {
                    ForEach(Array(spare.enumerated()), id: \.offset) { _, g in
                        MapPolygon(coordinates: g.outline.map(\.cl))
                            .foregroundStyle(Color.white.opacity(0.12))
                            .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    }
                }

                if let hole = app.currentHole {
                    ForEach(hole.hazards) { hz in
                        MapPolygon(coordinates: hz.outline.map(\.cl))
                            .foregroundStyle((hz.kind == .water ? Color.rfWater : Color.rfBunker).opacity(0.18))
                            .stroke(hz.kind == .water ? Color.rfWater : Color.rfBunker, lineWidth: 1)
                    }
                    if let outline = hole.green?.outline, outline.count >= 3 {
                        MapPolygon(coordinates: outline.map(\.cl))
                            .foregroundStyle(Color.rfAccent.opacity(0.18))
                            .stroke(.white.opacity(0.85), lineWidth: 1.5)
                    }
                }

                if let green = app.currentGreen?.center {
                    Annotation("Green", coordinate: green.cl, anchor: .bottomLeading) {
                        Image(systemName: "flag.fill")
                            .font(.title2)
                            .foregroundStyle(.white, .red)
                            .shadow(radius: 2)
                            .accessibilityHidden(true)
                    }
                    .annotationTitles(.hidden)

                    lines(green: green)
                }

                if let t = app.target {
                    Annotation("Target", coordinate: t.cl) {
                        ZStack {
                            Circle().strokeBorder(Color.rfTarget, lineWidth: 3).frame(width: 34, height: 34)
                            Circle().fill(Color.rfTarget).frame(width: 6, height: 6)
                        }
                        .shadow(radius: 2)
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.imagery(elevation: .flat))
            .mapControls { MapCompass().mapControlVisibility(.hidden) }
            .onTapGesture { screenPoint in
                guard let c = proxy.convert(screenPoint, from: .local) else { return }
                app.target = GeoPoint(c)
                targetTapCount += 1
            }
            .sensoryFeedback(.selection, trigger: targetTapCount)
        }
        .onAppear { frameHole(animated: false) }
        .onChange(of: app.holeChangeCount) { frameHole(animated: true) }
        .onChange(of: recenterTrigger) { frameHole(animated: true) }
        .onChange(of: app.location.point == nil) { _, isNil in if !isNil { frameHole(animated: true) } }
        .accessibilityLabel("Hole map. Double tap to place a target.")
    }

    /// Player (or tee) → [target →] green, with the distance printed at each line's midpoint.
    @MapContentBuilder
    private func lines(green: GeoPoint) -> some MapContent {
        if let from = lineStart(green: green) {
            if let t = app.target {
                MapPolyline(coordinates: [from.cl, t.cl])
                    .stroke(Color.rfTarget, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                MapPolyline(coordinates: [t.cl, green.cl])
                    .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6]))
                distanceLabel(from, t)
                distanceLabel(t, green)
            } else {
                MapPolyline(coordinates: [from.cl, green.cl])
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 6]))
            }
        }
    }

    private func distanceLabel(_ a: GeoPoint, _ b: GeoPoint) -> some MapContent {
        let d = Geo.distance(a, b)
        let mid = Geo.destination(from: a, bearing: Geo.bearing(a, b), meters: d / 2)
        return Annotation("", coordinate: mid.cl) {
            Text(app.unit.format(d))
                .font(.subheadline.weight(.heavy).monospacedDigit())
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.black.opacity(0.75), in: Capsule())
                .foregroundStyle(.white)
                .accessibilityHidden(true)
        }
        .annotationTitles(.hidden)
    }

    /// Measure from the player when they're on this hole, otherwise from the tee.
    private func lineStart(green: GeoPoint) -> GeoPoint? {
        let tee = app.currentHole?.tee
        guard let p = app.location.point else { return tee }
        let holeLength = app.currentHole?.lengthMeters ?? 550
        if Geo.distance(p, green) <= holeLength + 100 || tee == nil { return p }
        return tee
    }

    /// Frames the hole: start point near the bottom of the visible area, green near the top,
    /// rotated so the line of play points up the screen.
    private func frameHole(animated: Bool) {
        let camera: MapCamera
        if let green = app.currentGreen?.center {
            if let from = lineStart(green: green), Geo.distance(from, green) > 15 {
                let d = Geo.distance(from, green)
                let heading = Geo.bearing(from, green)
                // Visible band (between header and bottom panel) is ~10–70% of screen height.
                // Put the start at ~64% and the green at ~16%: s(f) = 0.64 − 0.48·f, so the
                // screen center (s = 0.5) sits 29% of the way along the line, and the line spans
                // 48% of the screen height → visible height ≈ 2.1·d.
                let center = Geo.destination(from: from, bearing: heading, meters: d * 0.29)
                camera = MapCamera(centerCoordinate: center.cl, distance: max(220, d * 2.3), heading: heading, pitch: 0)
            } else {
                let heading = app.currentHole?.playingBearing ?? 0
                camera = MapCamera(centerCoordinate: green.cl, distance: 220, heading: heading, pitch: 0)
            }
        } else if let p = app.location.point ?? app.course?.center {
            camera = MapCamera(centerCoordinate: p.cl, distance: 700, heading: 0, pitch: 0)
        } else {
            return
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.6)) { position = .camera(camera) }
        } else {
            position = .camera(camera)
        }
    }
}

extension GeoPoint {
    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }
}
