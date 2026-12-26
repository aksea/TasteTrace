import Foundation

struct Photo: Sendable {
    let jpeg: Data
    let takenAt: Date
}

struct Meal: Identifiable, Hashable, Sendable {
    enum Origin: String { case example, demo, imported }
    let id: UUID
    let date: Date
    let origin: Origin
    let url: URL
}

extension Array where Element == Meal {
    func on(_ day: Date, calendar: Calendar = .current) -> [Meal] {
        filter { calendar.isDate($0.date, inSameDayAs: day) }.sorted { $0.date < $1.date }
    }
}

protocol Journal: Sendable {
    func load() throws -> [Meal]
    func save(_ photo: Photo, origin: Meal.Origin) throws -> Meal
    func delete(_ meal: Meal) throws
}

/// The file itself is the entry. A single atomic write commits the time and the image.
struct LocalJournal: Journal {
    let folder: URL
    private var files: FileManager { .default }

    static var app: Self {
        Self(folder: URL.applicationSupportDirectory.appending(path: "TasteTrace/Meals", directoryHint: .isDirectory))
    }

    func prepare(examples: () throws -> [Photo]) throws {
        guard !files.fileExists(atPath: folder.path) else { return }
        let temporary = LocalJournal(folder: folder.deletingLastPathComponent().appending(path: UUID().uuidString))
        try files.createDirectory(at: temporary.folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: temporary.folder) }
        for photo in try examples() {
            _ = try temporary.save(photo, origin: .example)
        }
        try files.moveItem(at: temporary.folder, to: folder)
    }

    func load() throws -> [Meal] {
        try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).compactMap { url in
            let fields = url.deletingPathExtension().lastPathComponent.components(separatedBy: "_")
            guard url.pathExtension == "jpg", fields.count == 3,
                  let ms = Int64(fields[0]), let origin = Meal.Origin(rawValue: fields[1]),
                  let id = UUID(uuidString: fields[2]) else { return nil }
            return Meal(id: id, date: Date(timeIntervalSince1970: Double(ms) / 1000), origin: origin, url: folder.appending(path: url.lastPathComponent))
        }
    }

    func save(_ photo: Photo, origin: Meal.Origin) throws -> Meal {
        let id = UUID()
        let ms = Int64((photo.takenAt.timeIntervalSince1970 * 1000).rounded())
        let url = folder.appending(path: "\(ms)_\(origin.rawValue)_\(id.uuidString).jpg")
        try photo.jpeg.write(to: url, options: .atomic)
        return Meal(id: id, date: Date(timeIntervalSince1970: Double(ms) / 1000), origin: origin, url: url)
    }

    func delete(_ meal: Meal) throws {
        guard meal.url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path else {
            throw CocoaError(.fileWriteNoPermission)
        }
        for url in [afterURL(meal), foodURL(meal)] where files.fileExists(atPath: url.path) {
            try files.removeItem(at: url)
        }
        try files.removeItem(at: meal.url)
    }
}
