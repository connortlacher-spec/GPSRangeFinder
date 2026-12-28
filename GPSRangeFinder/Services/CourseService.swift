import Foundation

/// Downloads courses from OpenStreetMap (Overpass API) and keeps an offline copy on disk.
///
/// Course data © OpenStreetMap contributors, available under the Open Database License (ODbL).
actor CourseService {
    enum ServiceError: LocalizedError {
        case offline, serverBusy, notMapped

        var errorDescription: String? {
            switch self {
            case .offline: "No internet connection. Courses you've played before are still available offline."
            case .serverBusy: "The course map server is busy. Try again in a moment."
            case .notMapped: "This course doesn't have its holes mapped yet. You can still play it with tap-to-measure."
            }
        }
    }

    /// Public Overpass instances, tried in order until one answers.
    private let endpoints = [
        URL(string: "https://overpass-api.de/api/interpreter")!,
        URL(string: "https://overpass.kumi.systems/api/interpreter")!,
        URL(string: "https://maps.mail.ru/osm/tools/overpass/api/interpreter")!,
    ]

    private let session: URLSession
    private let cacheDir: URL

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.httpAdditionalHeaders = ["User-Agent": "GPSRangeFinder-iOS/1.0"]
        session = URLSession(configuration: config)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        cacheDir = base.appendingPathComponent("Courses", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    // MARK: Network

    func nearbyCourses(around p: GeoPoint, name: String? = nil) async throws -> [CourseSummary] {
        let radius = (name?.isEmpty ?? true) ? 25_000 : 150_000
        let data = try await run(OSM.nearbyCoursesQuery(around: p, radiusMeters: radius, name: name))
        let list = try OSM.parseCourseList(data, sortedFrom: p)
        if name?.isEmpty ?? true { try? save(list, as: "nearby.json") }
        return list
    }

    /// Cached copy first (instant, offline-safe); downloads only if there isn't one or `refresh` is set.
    func course(for summary: CourseSummary, refresh: Bool = false) async throws -> Course {
        if !refresh, let cached = cachedCourse(id: summary.id) { return cached }
        // Bundled courses come from the app, not the network (their holes are curated).
        if let pack = bundledPack(id: summary.id) {
            var course = pack.makeCourse()
            if let old = cachedCourse(id: summary.id) { course.adoptHoleSetup(from: old) }
            try? saveCourse(course)
            return course
        }
        let data = try await run(OSM.courseFeaturesQuery(for: summary))
        var course: Course
        do {
            course = try OSM.parseCourse(data, summary: summary)
        } catch OSM.ParseError.noHoles {
            throw ServiceError.notMapped
        }
        // Keep greens the golfer set by hand on holes that still have no mapped green.
        if let old = cachedCourse(id: summary.id) {
            for i in course.holes.indices where course.holes[i].green == nil {
                course.holes[i].green = old.hole(course.holes[i].number)?.green
            }
        }
        try? saveCourse(course)
        return course
    }

    private func run(_ query: String) async throws -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let encoded = query.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        let bodyData = Data("data=\(encoded)".utf8)

        var sawNetworkError = false
        for url in endpoints {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = bodyData
            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                      data.first == UInt8(ascii: "{") else { continue } // 429/504/HTML error page → next mirror
                return data
            } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .dataNotAllowed].contains(error.code) {
                sawNetworkError = true
                break
            } catch {
                continue
            }
        }
        throw sawNetworkError ? ServiceError.offline : ServiceError.serverBusy
    }

    // MARK: Bundled course packs

    private lazy var packs: [CoursePack] = {
        Bundle.main.paths(forResourcesOfType: "json", inDirectory: nil)
            .map { URL(fileURLWithPath: $0) }
            .filter { $0.lastPathComponent.hasPrefix("coursepack-") }
            .compactMap { try? JSONDecoder().decode(CoursePack.self, from: Data(contentsOf: $0)) }
            .sorted { $0.name < $1.name }
    }()

    /// Courses that ship with the app (trial courses). Always available offline.
    func bundledCourses() -> [CourseSummary] { packs.map(\.summary) }

    func bundledPack(id: String) -> CoursePack? { packs.first { $0.id == id } }

    // MARK: Offline cache

    func cachedNearby() -> [CourseSummary] {
        (try? load([CourseSummary].self, from: "nearby.json")) ?? []
    }

    func cachedCourse(id: String) -> Course? {
        try? load(Course.self, from: fileName(for: id))
    }

    /// Courses previously downloaded, most recently used first.
    func recentCourses() -> [CourseSummary] {
        let files = (try? FileManager.default.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.lastPathComponent.hasPrefix("course-") }
            .compactMap { url -> (CourseSummary, Date)? in
                guard let c = try? JSONDecoder().decode(Course.self, from: Data(contentsOf: url)) else { return nil }
                let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return (CourseSummary(id: c.id, name: c.name, center: c.center), date)
            }
            .sorted { $0.1 > $1.1 }
            .map(\.0)
    }

    func saveCourse(_ course: Course) throws {
        try save(course, as: fileName(for: course.id))
    }

    private func fileName(for id: String) -> String {
        "course-" + id.replacingOccurrences(of: "/", with: "-") + ".json"
    }

    private func save<T: Encodable>(_ value: T, as name: String) throws {
        try JSONEncoder().encode(value).write(to: cacheDir.appendingPathComponent(name), options: .atomic)
    }

    private func load<T: Decodable>(_ type: T.Type, from name: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(contentsOf: cacheDir.appendingPathComponent(name)))
    }
}
