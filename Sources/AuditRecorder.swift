// AuditRecorder.swift
// Optional audit recording while the input is locked: video and a still photo on each
// unlock attempt, saved on this Mac only. Off unless the user turns it on.
//
// Rules this file keeps:
//  - It never asks macOS for permission while locked (the prompt could not be clicked). Permission
//    is requested when the user switches the feature on; a lock only records if it was granted.
//  - The lock never depends on the camera. Every failure here is logged and skipped.
//  - Video is written in fragments, so a forced restart still leaves a playable file.
//  - The macOS camera indicator is on for as long as the camera runs. That cannot be hidden.

import AppKit
import AVFoundation
import CoreImage
import os.log

private let log = Logger(subsystem: "local.guardian.app", category: "Audit")

// MARK: – Permissions

enum CaptureAccess {
    static var camera: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .video) }
    static var cameraGranted: Bool { camera == .authorized }

    /// Asks macOS for camera access if it is still undecided, then calls `done` on the main queue.
    /// Only call this while unlocked.
    static func requestCamera(done: @escaping () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        guard camera == .notDetermined else { return done() }
        AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async(execute: done) }
    }

    static func openCameraPane() { open("Privacy_Camera") }

    private static func open(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}

// MARK: – Devices

struct CameraChoice: Identifiable, Hashable {
    let id: String
    let name: String
}

enum Cameras {
    private static let types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera, .deskViewCamera]

    static var all: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: .unspecified).devices
    }

    static var choices: [CameraChoice] { all.map { CameraChoice(id: $0.uniqueID, name: $0.localizedName) } }

    /// The chosen camera, or the best built-in one.
    static func device(id: String?) -> AVCaptureDevice? {
        if let id, let chosen = AVCaptureDevice(uniqueID: id) { return chosen }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .unspecified)
            ?? AVCaptureDevice.default(for: .video)
            ?? all.first
    }

    static func formats(of device: AVCaptureDevice) -> [(format: AVCaptureDevice.Format, plan: CameraFormat)] {
        device.formats.map { format in
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let fps = format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30
            return (format, CameraFormat(width: Int(dims.width), height: Int(dims.height), fps: fps))
        }
    }

    /// What a recording on this camera at this quality would use. Used by the options sheet.
    static func plannedFormat(cameraID: String?, quality: VideoQuality) -> CameraFormat? {
        guard let device = device(id: cameraID) else { return nil }
        return AuditPlan.pick(from: formats(of: device).map(\.plan), quality: quality)
    }

    /// The size of the photos a recording on this camera would take. Highest uses the largest size the
    /// camera format supports; Standard uses the smallest size that is at least as big as the video.
    static func photoSize(cameraID: String?, videoQuality: VideoQuality, photoQuality: SnapshotQuality) -> (width: Int, height: Int)? {
        guard let device = device(id: cameraID),
              let planned = AuditPlan.pick(from: formats(of: device).map(\.plan), quality: videoQuality),
              let match = formats(of: device).first(where: { $0.plan == planned }) else { return nil }
        let sizes = match.format.supportedMaxPhotoDimensions
        let area = { (d: CMVideoDimensions) in Int(d.width) * Int(d.height) }
        let chosen: CMVideoDimensions?
        switch photoQuality {
        case .highest: chosen = sizes.max { area($0) < area($1) }
        case .standard: chosen = sizes.filter { area($0) >= planned.pixels }.min { area($0) < area($1) } ?? sizes.max { area($0) < area($1) }
        }
        return chosen.map { (Int($0.width), Int($0.height)) }
    }

}

// MARK: – Settings snapshot

/// The settings as they were when the lock started, so changing them mid-lock does nothing odd.
struct AuditConfig {
    var enabled: Bool
    var video: Bool
    var videoQuality: VideoQuality
    var snapshots: Bool
    var snapshotQuality: SnapshotQuality
    var cameraID: String?
    var folder: URL
    var keep: KeepFor

    static func current() -> AuditConfig {
        AuditConfig(enabled: AppSettings.auditEnabled, video: AppSettings.auditVideo,
                    videoQuality: AppSettings.auditVideoQuality,
                    snapshots: AppSettings.auditSnapshots, snapshotQuality: AppSettings.auditSnapshotQuality,
                    cameraID: AppSettings.auditCameraID, folder: AppSettings.auditFolder, keep: AppSettings.auditKeep)
    }
}

// MARK: – Writing one video file

/// One .mov file, written frame by frame so the bit rate and codec are ours to choose.
/// Fragmented, so a forced restart still leaves a playable file. Used only on the sample queue.
private final class SegmentWriter {
    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private var started = false
    private var startTime = CMTime.invalid
    private(set) var failed = false

    init(url: URL, videoFormat: CMFormatDescription, bitRate: Int, fps: Double, quality: Double) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.movieFragmentInterval = CMTime(seconds: 4, preferredTimescale: 600)

        let dims = CMVideoFormatDescriptionGetDimensions(videoFormat)
        let properties: [String: Any] = [
            AVVideoAverageBitRateKey: bitRate,
            AVVideoExpectedSourceFrameRateKey: fps,
            AVVideoMaxKeyFrameIntervalKey: Int(max(fps, 1) * 2),
            AVVideoQualityKey: quality
        ]
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(dims.width),
            AVVideoHeightKey: Int(dims.height),
            AVVideoCompressionPropertiesKey: properties
        ], sourceFormatHint: videoFormat)
        video.expectsMediaDataInRealTime = true
        guard writer.canAdd(video) else { throw NSError(domain: "Guardian", code: 1, userInfo: [NSLocalizedDescriptionKey: "video input refused"]) }
        writer.add(video)
    }

    func appendVideo(_ buffer: CMSampleBuffer) {
        guard !failed else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(buffer)
        shielded("append video") {
            if !started {
                guard writer.startWriting() else { failed = true; return }
                writer.startSession(atSourceTime: time)
                startTime = time
                started = true
            }
            if writer.status == .failed { failed = true; return }
            if video.isReadyForMoreMediaData { video.append(buffer) }
        }
    }

    func finish(_ done: @escaping () -> Void) {
        guard started, !failed else { shielded("cancel") { writer.cancelWriting() }; return done() }
        shielded("finish") {
            video.markAsFinished()
            writer.finishWriting(completionHandler: done)
        }
        if failed { done() }
    }

    func cancel() { shielded("cancel") { writer.cancelWriting() } }

    /// An exception from AVFoundation marks the file failed instead of ending the app.
    private func shielded(_ what: String, _ body: () -> Void) {
        if let problem = GuardianCatch(body) {
            log.error("AVFoundation refused to \(what, privacy: .public): \(problem, privacy: .public)")
            failed = true
        }
    }

    var errorText: String { writer.error?.localizedDescription ?? "unknown error" }
}

// MARK: – Recorder

final class AuditRecorder: NSObject {

    static let shared = AuditRecorder()

    /// Start, stop, snapshots. Touched only here.
    private let queue = DispatchQueue(label: "local.guardian.audit")
    /// Camera frames arrive here, and the video file is written here.
    private let sampleQueue = DispatchQueue(label: "local.guardian.audit.samples")

    // Control-queue state.
    private var config = AuditConfig.current()
    private var session: AVCaptureSession?
    private var photoOutput: AVCapturePhotoOutput?
    private var folder: URL?
    private var attempts = 0
    private var lastShot = Date.distantPast
    private var chosenFormat: CameraFormat?
    private var device: AVCaptureDevice?

    // Sample-queue state.
    private struct Plan {
        var folder: URL
        var bitRate: Int
        var fps: Double
        var quality: Double
    }
    private var plan: Plan?
    private var current: SegmentWriter?
    private var segment = 0
    private var restarts = 0

    // Photos in flight. Written to straight from the camera's callback, so no queue hop (that could deadlock a stop).
    private let photoLock = NSLock()
    private var openPhotos: [Int64: URL] = [:]
    private let photosDone = DispatchGroup()

    private static let minFreeBytes: Int64 = 2_000_000_000     // below this, skip video
    private static let minSnapshotGap: TimeInterval = 2.5       // key mashing makes one photo, not fifty
    private static let maxSnapshotsPerLock = 100

    /// Where the current or last lock's files went (read on the main thread by the menu).
    private(set) var lastFolder: URL?

    // MARK: Lifecycle

    /// Call when the lock engages.
    func begin(using override: AuditConfig? = nil) {
        let cfg = override ?? AuditConfig.current()
        guard cfg.enabled else { return }
        queue.async { self.start(cfg) }
    }

    /// Call when the lock lifts. With `wait`, returns once the file is closed (for quitting).
    func end(wait: Bool = false) {
        guard wait else { return queue.async { self.stop() } }
        var finished = false
        queue.async { self.stop(); finished = true }
        let deadline = Date().addingTimeInterval(12)
        while !finished && Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
    }

    /// One still photo for an unlock attempt.
    func snapshot() {
        queue.async { self.takeSnapshot() }
    }

    /// After waking from sleep the session may have stopped; put it back.
    func resumeAfterWake() {
        queue.async {
            guard let session = self.session, !session.isRunning else { return }
            log.info("Restarting the capture session after wake")
            session.startRunning()
        }
    }

    // MARK: Start

    private func start(_ cfg: AuditConfig) {
        guard session == nil else { return }
        config = cfg
        guard cfg.video || cfg.snapshots else { return }
        guard CaptureAccess.cameraGranted else {
            log.notice("Camera access is not granted, so nothing is recorded. Allow it in the Guardian window.")
            return
        }
        guard let device = Cameras.device(id: cfg.cameraID) else {
            log.notice("No camera found, so nothing is recorded.")
            return
        }

        let sessionFolder = cfg.folder.appendingPathComponent(AuditPlan.folderName(for: Date()), isDirectory: true)
        do { try FileManager.default.createDirectory(at: sessionFolder, withIntermediateDirectories: true) } catch {
            log.error("Could not create \(sessionFolder.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return
        }
        pruneOldRecordings(in: cfg.folder, keep: cfg.keep)

        var recordVideo = cfg.video
        if recordVideo, Self.freeBytes(at: cfg.folder) < Self.minFreeBytes {
            log.notice("Less than 2 GB free, so video is skipped.")
            recordVideo = false
        }
        guard recordVideo || cfg.snapshots else { return }

        let session = AVCaptureSession()
        session.beginConfiguration()
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            session.commitConfiguration()
            log.error("Could not open \(device.localizedName, privacy: .public)")
            return
        }
        session.addInput(input)
        // Keep the format we choose instead of the session's own preset. macOS has no Swift constant for this.
        let inputPriority = AVCaptureSession.Preset(rawValue: "AVCaptureSessionPresetInputPriority")
        if session.canSetSessionPreset(inputPriority) { session.sessionPreset = inputPriority }

        // Pick and set the camera format. With no video, the stills decide how big the frame is.
        let qualityForFormat: VideoQuality = recordVideo ? cfg.videoQuality : (cfg.snapshotQuality == .highest ? .highest : .standard)
        let candidates = Cameras.formats(of: device)
        var chosen: CameraFormat?
        if let best = AuditPlan.pick(from: candidates.map(\.plan), quality: qualityForFormat),
           let match = candidates.first(where: { $0.plan == best }) {
            do {
                try device.lockForConfiguration()
                let problem = GuardianCatch {
                    device.activeFormat = match.format
                    if let range = match.format.videoSupportedFrameRateRanges.max(by: { $0.maxFrameRate < $1.maxFrameRate }) {
                        // Use the format's own duration values; hand-made ones can fall outside the range.
                        let duration = range.maxFrameRate <= AuditPlan.maxFPS ? range.minFrameDuration : CMTime(value: 1, timescale: 60)
                        device.activeVideoMinFrameDuration = duration
                        device.activeVideoMaxFrameDuration = duration
                    }
                }
                device.unlockForConfiguration()
                if let problem { log.error("Camera refused the format: \(problem, privacy: .public)") } else { chosen = best }
            } catch {
                log.error("Could not set the camera format: \(error.localizedDescription, privacy: .public)")
            }
        }
        chosenFormat = chosen

        var videoOutput: AVCaptureVideoDataOutput?
        if recordVideo {
            let output = AVCaptureVideoDataOutput()
            output.alwaysDiscardsLateVideoFrames = false
            // 4:2:0 is what the HEVC encoder wants, so no extra conversion.
            let wanted = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            if output.availableVideoPixelFormatTypes.contains(wanted) {
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: wanted]
            }
            if session.canAddOutput(output) { session.addOutput(output); videoOutput = output }
        }
        if cfg.snapshots {
            let output = AVCapturePhotoOutput()
            if session.canAddOutput(output) {
                session.addOutput(output)
                if let largest = Self.largest(device.activeFormat.supportedMaxPhotoDimensions) {
                    _ = GuardianCatch { output.maxPhotoDimensions = largest }
                }
                _ = GuardianCatch { output.maxPhotoQualityPrioritization = .quality }
                photoOutput = output
            }
        }
        mirror(videoOutput, photoOutput)
        session.commitConfiguration()

        let fps = chosen?.fps ?? 30
        let bitRate = chosen.map { AuditPlan.videoBitRate($0, quality: cfg.videoQuality) } ?? 8_000_000
        sampleQueue.sync {
            self.plan = videoOutput == nil ? nil : Plan(folder: sessionFolder, bitRate: bitRate, fps: fps, quality: cfg.videoQuality.encoderQuality)
            self.current = nil
            self.segment = 0
            self.restarts = 0
        }
        videoOutput?.setSampleBufferDelegate(self, queue: sampleQueue)

        self.session = session
        self.device = device
        self.folder = sessionFolder
        self.attempts = 0
        DispatchQueue.main.async { self.lastFolder = sessionFolder }

        session.startRunning()
        guard session.isRunning else {
            log.error("The capture session did not start.")
            teardown()
            return
        }
        let active = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        if let wantedFormat = chosen, let match = candidates.first(where: { $0.plan == wantedFormat }) { reassertFormat(match.format, on: device, in: session) }
        if ProcessInfo.processInfo.environment["GUARDIAN_AUDIT_PROBE"] != nil { probeEffects(device: device) }
        syncPhotoSize()
        pinFrameRate(of: device, to: chosen?.fps ?? 30)
        let minD = device.activeVideoMinFrameDuration, maxD = device.activeVideoMaxFrameDuration
        log.info("frame duration min \(minD.value)/\(minD.timescale) max \(maxD.value)/\(maxD.timescale) preset=\(session.sessionPreset.rawValue, privacy: .public)")
        log.info("Audit running: \(device.localizedName, privacy: .public) wanted \(chosen?.label ?? "default", privacy: .public), camera is on \(active.width)x\(active.height) video=\(videoOutput != nil) stills=\(self.photoOutput != nil)")
    }

    // MARK: Snapshot

    private static func area(_ d: CMVideoDimensions) -> Int { Int(d.width) * Int(d.height) }

    private static func dimensions(of device: AVCaptureDevice) -> String {
        let d = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        return "\(d.width)x\(d.height)"
    }

    /// Starting the session resets the camera to a variable rate (15 to 30 fps). In a dim room the camera then
    /// falls to about 18 fps. Pin both ends to the wanted rate so the video stays smooth.
    private func pinFrameRate(of device: AVCaptureDevice, to fps: Double) {
        let wanted = CMTime(value: 1, timescale: CMTimeScale(max(1, fps.rounded())))
        let ranges = device.activeFormat.videoSupportedFrameRateRanges
        guard ranges.contains(where: { $0.minFrameRate <= fps + 0.01 && fps - 0.01 <= $0.maxFrameRate }) else { return }
        guard (try? device.lockForConfiguration()) != nil else { return }
        if let problem = GuardianCatch({
            device.activeVideoMinFrameDuration = wanted
            device.activeVideoMaxFrameDuration = wanted
        }) { log.error("Could not pin the frame rate: \(problem, privacy: .public)") }
        device.unlockForConfiguration()
    }

    /// The session can swap the format we chose for its preset's. Put ours back and say what happened.
    private func reassertFormat(_ format: AVCaptureDevice.Format, on device: AVCaptureDevice, in session: AVCaptureSession) {
        let wanted = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        let current = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        guard wanted.width != current.width || wanted.height != current.height else { return }
        var note = "locked"
        // Not inside beginConfiguration/commitConfiguration: committing re-applies the session preset and undoes this.
        if (try? device.lockForConfiguration()) != nil {
            if let problem = GuardianCatch({ device.activeFormat = format }) { note = problem }
            device.unlockForConfiguration()
        } else { note = "could not lock the camera" }
        let now = Self.dimensions(of: device)
        log.info("Re-applied the format \(wanted.width)x\(wanted.height): camera is now on \(now, privacy: .public) (\(note, privacy: .public))")
    }

    /// Test aid (GUARDIAN_AUDIT_PROBE): reports the camera effects and frame-rate switches that can limit formats.
    private func probeEffects(device: AVCaptureDevice) {
        let f = device.activeFormat
        log.info("""
        probe effects: centerStage on=\(AVCaptureDevice.isCenterStageEnabled) active=\(device.isCenterStageActive) \
        portrait on=\(AVCaptureDevice.isPortraitEffectEnabled) studioLight on=\(AVCaptureDevice.isStudioLightEnabled) \
        reactions on=\(AVCaptureDevice.reactionEffectsEnabled) autoFPS supported=\(f.isAutoVideoFrameRateSupported) \
        enabled=\(device.isAutoVideoFrameRateEnabled)
        """)
        for format in device.formats {
            let d = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let fps = format.videoSupportedFrameRateRanges.map { "\(Int($0.maxFrameRate))" }.joined(separator: "/")
            log.info("probe format \(d.width)x\(d.height) fps \(fps, privacy: .public) centerStage=\(format.isCenterStageSupported) portrait=\(format.isPortraitEffectSupported) studio=\(format.isStudioLightSupported) autoFPS=\(format.isAutoVideoFrameRateSupported)")
        }
    }

    /// Test aid (GUARDIAN_AUDIT_PROBE): reports which resolution each session preset gives on this camera.
    private func probePresets(device: AVCaptureDevice, session: AVCaptureSession) {
        let names = ["AVCaptureSessionPresetPhoto", "AVCaptureSessionPresetHigh", "AVCaptureSessionPreset1920x1080",
                     "AVCaptureSessionPreset1280x720", "AVCaptureSessionPreset640x480", "AVCaptureSessionPresetInputPriority",
                     "AVCaptureSessionPresetMedium", "AVCaptureSessionPresetLow"]
        for name in names {
            let preset = AVCaptureSession.Preset(rawValue: name)
            guard session.canSetSessionPreset(preset) else { log.info("probe \(name, privacy: .public): not supported"); continue }
            session.beginConfiguration()
            _ = GuardianCatch { session.sessionPreset = preset }
            session.commitConfiguration()
            log.info("probe \(name, privacy: .public): camera on \(Self.dimensions(of: device), privacy: .public)")
        }
    }

    /// Records the picture the way a mirror shows it: what is on your right stays on the right.
    /// The raw camera image is the view of someone facing you, which swaps left and right.
    private func mirror(_ outputs: AVCaptureOutput?...) {
        for output in outputs {
            guard let output, let connection = output.connection(with: .video) else { continue }
            let kind = output is AVCaptureVideoDataOutput ? "video" : "photo"
            guard connection.isVideoMirroringSupported else {
                log.error("Mirroring is not supported on the \(kind, privacy: .public) connection.")
                continue
            }
            let before = connection.isVideoMirrored
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
            log.info("Mirror \(kind, privacy: .public): was \(before), now \(connection.isVideoMirrored)")
        }
    }

    /// Lets the photo output allow the largest size the camera's current format supports.
    /// Done through a session reconfiguration, which is when AVFoundation accepts the change.
    private func syncPhotoSize() {
        guard let session, let output = photoOutput, let device,
              let largest = Self.largest(device.activeFormat.supportedMaxPhotoDimensions),
              Self.area(output.maxPhotoDimensions) != Self.area(largest) else { return }
        session.beginConfiguration()
        let problem = GuardianCatch { output.maxPhotoDimensions = largest }
        session.commitConfiguration()
        if let problem { log.error("Could not set the photo size: \(problem, privacy: .public)") }
        else { log.info("Photo size allowed: \(largest.width)x\(largest.height)") }
    }

    private static func largest(_ sizes: [CMVideoDimensions]) -> CMVideoDimensions? {
        sizes.max { area($0) < area($1) }
    }

    private func takeSnapshot() {
        guard let session, session.isRunning, let output = photoOutput, let device, let folder else { return }
        let now = Date()
        guard now.timeIntervalSince(lastShot) >= Self.minSnapshotGap, attempts < Self.maxSnapshotsPerLock else { return }

        // The size must be exactly one of the sizes the active format supports, or AVFoundation raises an exception.
        let supported = device.activeFormat.supportedMaxPhotoDimensions
        guard let biggest = Self.largest(supported) else { log.error("The camera reports no photo sizes."); return }
        var wanted = biggest
        if config.snapshotQuality == .standard, let format = chosenFormat {
            wanted = supported.filter { Self.area($0) >= format.pixels }.min { Self.area($0) < Self.area($1) } ?? biggest
        }
        if Self.area(output.maxPhotoDimensions) < Self.area(wanted) { syncPhotoSize() }
        guard Self.area(output.maxPhotoDimensions) >= Self.area(wanted) else {
            log.error("Photo skipped: the output allows \(output.maxPhotoDimensions.width)x\(output.maxPhotoDimensions.height), the format needs \(wanted.width)x\(wanted.height)")
            return
        }

        // Highest: lossless PNG from the raw pixels, no compression at all. Standard: JPEG (or HEIC when offered).
        let bgra = kCVPixelFormatType_32BGRA
        let lossless = config.snapshotQuality == .highest && output.availablePhotoPixelFormatTypes.contains(bgra)
        let useHEIC = !lossless && output.availablePhotoCodecTypes.contains(.hevc)
        let settings: AVCapturePhotoSettings
        if lossless {
            settings = AVCapturePhotoSettings(format: [kCVPixelBufferPixelFormatTypeKey as String: bgra])
        } else {
            settings = AVCapturePhotoSettings(format: [
                AVVideoCodecKey: useHEIC ? AVVideoCodecType.hevc : AVVideoCodecType.jpeg,
                AVVideoCompressionPropertiesKey: [AVVideoQualityKey: config.snapshotQuality == .highest ? 1.0 : 0.85]
            ])
        }
        settings.maxPhotoDimensions = wanted
        settings.photoQualityPrioritization = config.snapshotQuality == .highest ? .quality : .balanced

        lastShot = now
        attempts += 1
        let url = folder.appendingPathComponent(AuditPlan.photoFileName(attempt: attempts, ext: lossless ? "png" : (useHEIC ? "heic" : "jpg")))
        photoLock.lock(); openPhotos[settings.uniqueID] = url; photoLock.unlock()
        photosDone.enter()
        if let problem = GuardianCatch({ output.capturePhoto(with: settings, delegate: self) }) {
            log.error("Photo refused: \(problem, privacy: .public)")
            photoLock.lock(); openPhotos.removeValue(forKey: settings.uniqueID); photoLock.unlock()
            photosDone.leave()
        }
    }

    // MARK: Stop

    private func stop() {
        guard let session else { return }
        let closed = DispatchSemaphore(value: 0)
        sampleQueue.sync {
            self.plan = nil                       // no new files after this
            if let writer = self.current { self.current = nil; writer.finish { closed.signal() } } else { closed.signal() }
        }
        if closed.wait(timeout: .now() + 8) == .timedOut { log.error("The video file did not close in time.") }
        if photosDone.wait(timeout: .now() + 5) == .timedOut { log.error("A photo did not finish in time.") }
        session.stopRunning()
        log.info("Audit stopped")
        teardown()
    }

    private func teardown() {
        session = nil
        photoOutput = nil
        device = nil
        photoLock.lock(); openPhotos.removeAll(); photoLock.unlock()
    }

    // MARK: Housekeeping

    private func pruneOldRecordings(in root: URL, keep: KeepFor) {
        guard keep != .forever,
              let names = try? FileManager.default.contentsOfDirectory(atPath: root.path) else { return }
        for name in AuditPlan.expired(folders: names, keepDays: keep.rawValue, now: Date()) {
            let url = root.appendingPathComponent(name, isDirectory: true)
            do { try FileManager.default.removeItem(at: url); log.info("Removed old recording \(name, privacy: .public)") }
            catch { log.error("Could not remove \(name, privacy: .public): \(error.localizedDescription, privacy: .public)") }
        }
    }

    private static func freeBytes(at url: URL) -> Int64 {
        var probe = url
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 { probe.deleteLastPathComponent() }
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? Int64.max
    }

    // MARK: Frames (sample queue)

    fileprivate func handle(video buffer: CMSampleBuffer) {
        guard let plan else { return }
        if let writer = current, writer.failed {
            log.error("Video file failed (\(writer.errorText, privacy: .public)); starting a new one")
            writer.cancel()
            current = nil
        }
        if current == nil {
            guard restarts <= 5, let format = CMSampleBufferGetFormatDescription(buffer) else { return }
            segment += 1
            restarts += segment > 1 ? 1 : 0
            let url = plan.folder.appendingPathComponent(AuditPlan.videoFileName(segment: segment))
            do {
                current = try SegmentWriter(url: url, videoFormat: format, bitRate: plan.bitRate, fps: plan.fps, quality: plan.quality)
                let dims = CMVideoFormatDescriptionGetDimensions(format)
                log.info("Recording to \(url.lastPathComponent, privacy: .public) at \(dims.width)x\(dims.height)")
            } catch {
                log.error("Could not start a video file: \(error.localizedDescription, privacy: .public)")
                self.plan = nil
                return
            }
        }
        current?.appendVideo(buffer)
    }

}

// MARK: – Delegates

extension AuditRecorder: AVCaptureVideoDataOutputSampleBufferDelegate {

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output is AVCaptureVideoDataOutput { handle(video: sampleBuffer) }
    }
}

extension AuditRecorder: AVCapturePhotoCaptureDelegate {

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        defer { photosDone.leave() }
        photoLock.lock(); let url = openPhotos.removeValue(forKey: photo.resolvedSettings.uniqueID); photoLock.unlock()
        guard let url else { return }
        let data: Data?
        if let buffer = photo.pixelBuffer {
            // Raw pixels: write them as lossless PNG in the colour space the camera reports.
            let image = CIImage(cvPixelBuffer: buffer)
            data = CIContext().pngRepresentation(of: image, format: .BGRA8,
                                                 colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!)
        } else {
            data = photo.fileDataRepresentation()
        }
        guard error == nil, let data else {
            log.error("A photo failed: \(error?.localizedDescription ?? "no data", privacy: .public)")
            return
        }
        do { try data.write(to: url, options: .atomic); log.info("Saved \(url.lastPathComponent, privacy: .public): \(data.count) bytes") }
        catch { log.error("Could not save a photo: \(error.localizedDescription, privacy: .public)") }
    }
}
