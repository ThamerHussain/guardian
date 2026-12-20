// AuditPlan.swift
// The choices behind the audit recording, and the pure logic that turns them into decisions:
// which camera format to use, how files are named, which old recordings to delete.
// Foundation only, so it can be unit-tested without a camera.

import Foundation

// MARK: – Choices

enum VideoQuality: String, CaseIterable {
    case highest, high, standard, low

    var title: String {
        switch self {
        case .highest:  return "Highest available"
        case .high:     return "High (1080p class)"
        case .standard: return "Standard (720p class)"
        case .low:      return "Low (480p class)"
        }
    }

    /// Largest frame (in pixels) this level may use. nil = whatever the camera can do.
    var pixelCap: Int? {
        switch self {
        case .highest:  return nil
        case .high:     return 1920 * 1080
        case .standard: return 1280 * 720
        case .low:      return 640 * 480
        }
    }

    /// Encoder quality, 0 to 1. The encoder uses fewer bits when the picture is still.
    var encoderQuality: Double {
        switch self {
        case .highest:  return 0.92
        case .high:     return 0.88
        case .standard: return 0.85
        case .low:      return 0.75
        }
    }

    /// Typical bits per pixel per frame the encoder uses at each quality (measured on a webcam picture, so a
    /// busy scene or a dim, noisy one can use more). Used for the size estimates and as a hint to the encoder.
    var bitsPerPixel: Double {
        switch self {
        case .highest:  return 0.14
        case .high:     return 0.05
        case .standard: return 0.03
        case .low:      return 0.02
        }
    }
}

enum SnapshotQuality: String, CaseIterable {
    case highest, standard

    var title: String {
        switch self {
        case .highest:  return "Highest (lossless, largest size)"
        case .standard: return "Standard (JPEG, video size)"
        }
    }
}

enum KeepFor: Int, CaseIterable {
    case forever = 0, week = 7, month = 30, quarter = 90

    var title: String {
        switch self {
        case .forever: return "Forever"
        case .week:    return "7 days"
        case .month:   return "30 days"
        case .quarter: return "90 days"
        }
    }
}

// MARK: – Camera formats

struct CameraFormat: Equatable {
    let width: Int
    let height: Int
    let fps: Double

    init(width: Int, height: Int, fps: Double) {
        self.width = width
        self.height = height
        self.fps = min(fps, AuditPlan.maxFPS)
    }

    var pixels: Int { width * height }
    var label: String { "\(width)×\(height) @ \(Int(fps.rounded())) fps" }
}

enum AuditPlan {

    /// Frame rates above this only make files bigger.
    static let maxFPS = 60.0

    // MARK: Choosing a format

    /// The best format for a quality level. Landscape formats win over square or portrait ones,
    /// because those are crops meant for other uses. Among equals the faster frame rate wins.
    static func pick(from formats: [CameraFormat], quality: VideoQuality) -> CameraFormat? {
        let landscape = formats.filter { $0.height > 0 && Double($0.width) / Double($0.height) >= 1.2 }
        let pool = landscape.isEmpty ? formats : landscape
        func ranks(_ a: CameraFormat, below b: CameraFormat) -> Bool { (a.pixels, a.fps) < (b.pixels, b.fps) }

        guard !pool.isEmpty else { return nil }
        guard let cap = quality.pixelCap else { return pool.max(by: ranks) }
        let fitting = pool.filter { $0.pixels <= cap }
        return fitting.max(by: ranks) ?? pool.min(by: ranks)
    }

    // MARK: Size estimates

    /// Roughly how many megabytes a minute of video takes at the target bit rate.
    static func videoMBPerMinute(_ format: CameraFormat, quality: VideoQuality) -> Double {
        Double(format.pixels) * format.fps * quality.bitsPerPixel / 8 * 60 / 1_000_000
    }

    static func videoBitRate(_ format: CameraFormat, quality: VideoQuality) -> Int {
        Int(Double(format.pixels) * format.fps * quality.bitsPerPixel)
    }

    /// Lossless PNG is about 0.8 bytes a pixel on a camera picture, JPEG at 85% about 0.06.
    static func photoMB(pixels: Int, quality: SnapshotQuality = .highest) -> Double {
        let bytesPerPixel = quality == .highest ? 0.8 : 0.06
        return max(0.05, Double(pixels) * bytesPerPixel / 1_000_000)
    }

    // MARK: Naming and retention

    static let folderPrefix = "Guardian "

    private static var stamp: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd HH-mm-ss"
        return f
    }

    /// One folder per lock: "Guardian 2026-12-20 15-30-12".
    static func folderName(for date: Date) -> String { folderPrefix + stamp.string(from: date) }

    static func date(fromFolderName name: String) -> Date? {
        guard name.hasPrefix(folderPrefix) else { return nil }
        return stamp.date(from: String(name.dropFirst(folderPrefix.count)))
    }

    static func videoFileName(segment: Int) -> String { segment <= 1 ? "video.mov" : "video-\(segment).mov" }

    static func photoFileName(attempt: Int, ext: String) -> String {
        "attempt-" + String(format: "%02d", attempt) + "." + ext
    }

    /// Folders older than `keepDays`. Only folders whose name is exactly one of ours are ever listed,
    /// so nothing else in the recordings folder can be deleted.
    static func expired(folders: [String], keepDays: Int, now: Date) -> [String] {
        guard keepDays > 0 else { return [] }
        let limit = now.addingTimeInterval(-Double(keepDays) * 86_400)
        return folders.filter { name in
            guard let date = date(fromFolderName: name) else { return false }
            return date < limit
        }
    }

    static var defaultFolder: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies")
        return movies.appendingPathComponent("Guardian", isDirectory: true)
    }
}
