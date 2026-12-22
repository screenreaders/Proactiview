import AVFoundation
import CoreImage
import Foundation
import ImageIO

final class LiveCameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum CameraPosition: Sendable {
        case front
        case back
    }

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "pl.proactivelive.camera.session")
    private let outputQueue = DispatchQueue(label: "pl.proactivelive.camera.frames")
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let lock = NSLock()
    private var currentDevice: AVCaptureDevice?
    private var frameHandler: (@Sendable (Data) -> Void)?
    private var lastFrameUptime: TimeInterval?
    private var position: CameraPosition = .back
    private var frameQuality = CameraFrameQuality.default
    private var isDeliveringFrames = false
    private var latestPhotoFrame: (data: Data, date: Date)?

    override init() {
        #if os(iOS)
        session.automaticallyConfiguresApplicationAudioSession = false
        #endif
        super.init()
    }

    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video)
        default:
            return false
        }
    }

    var hasFrontCamera: Bool { device(for: .front) != nil }
    var hasBackCamera: Bool { device(for: .back) != nil }

    var hasTorch: Bool {
        lock.withCameraLock { currentDevice?.hasTorch == true } || device(for: .back)?.hasTorch == true
    }

    func start(
        position: CameraPosition,
        quality: CameraFrameQuality = .default,
        frameHandler: @escaping @Sendable (Data) -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: LiveCameraError.cameraUnavailable)
                    return
                }
                do {
                    try self.configure(position: position, quality: quality)
                    self.lock.withCameraLock {
                        self.frameHandler = frameHandler
                        self.isDeliveringFrames = true
                    }
                    if !self.session.isRunning { self.session.startRunning() }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func switchCamera(to position: CameraPosition) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: LiveCameraError.cameraUnavailable)
                    return
                }
                do {
                    let quality = self.lock.withCameraLock { self.frameQuality }
                    try self.configure(position: position, quality: quality)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func setTorch(enabled: Bool) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: LiveCameraError.cameraUnavailable)
                    return
                }
                do {
                    guard let device = self.lock.withCameraLock({ self.currentDevice }), device.hasTorch else {
                        throw LiveCameraError.torchUnavailable
                    }
                    try device.lockForConfiguration()
                    defer { device.unlockForConfiguration() }
                    if enabled {
                        try device.setTorchModeOn(level: min(AVCaptureDevice.maxAvailableTorchLevel, 1))
                    } else {
                        device.torchMode = .off
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        stopFrameDelivery()
        sessionQueue.async { [weak self] in
            self?.stopSession()
        }
    }

    func stopAndWait() async {
        stopFrameDelivery()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [weak self] in
                self?.stopSession()
                continuation.resume()
            }
        }
    }

    private func stopFrameDelivery() {
        lock.withCameraLock {
            isDeliveringFrames = false
            frameHandler = nil
            latestPhotoFrame = nil
        }
    }

    private func stopSession() {
        if let device = lock.withCameraLock({ currentDevice }), device.hasTorch,
           device.torchMode != .off, (try? device.lockForConfiguration()) != nil {
            device.torchMode = .off
            device.unlockForConfiguration()
        }
        if session.isRunning { session.stopRunning() }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        let shouldEncode = lock.withCameraLock {
            guard GeminiLiveFrameRatePolicy.canPublish(lastFrameUptime: lastFrameUptime, now: uptime) else {
                return false
            }
            lastFrameUptime = uptime
            return true
        }
        guard shouldEncode else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let quality = lock.withCameraLock { frameQuality }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = image.extent
        guard let scaleFactor = quality.phoneFrameScale(
            sourceWidth: Double(extent.width),
            sourceHeight: Double(extent.height)
        ) else { return }
        let scale = CGFloat(scaleFactor)
        let scaledImage = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let outputRect = CGRect(
            origin: .zero,
            size: CGSize(width: extent.width * scale, height: extent.height * scale)
        )
        let resizedImage = scaledImage.cropped(to: outputRect)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let jpeg = context.jpegRepresentation(
            of: resizedImage,
            colorSpace: colorSpace,
            options: [
                CIImageRepresentationOption(
                    rawValue: kCGImageDestinationLossyCompressionQuality as String
                ): 0.62
            ]
        ) else { return }
        let handler = lock.withCameraLock { isDeliveringFrames ? frameHandler : nil }
        lock.withCameraLock { latestPhotoFrame = (jpeg, now) }
        handler?(jpeg)
    }

    func photoFrame(maximumAge: TimeInterval = 3) -> Data? {
        lock.withCameraLock {
            guard let frame = latestPhotoFrame,
                  Date().timeIntervalSince(frame.date) <= maximumAge else { return nil }
            return frame.data
        }
    }

    private func configure(position: CameraPosition, quality: CameraFrameQuality) throws {
        let avPosition: AVCaptureDevice.Position = position == .front ? .front : .back
        guard let device = device(for: avPosition) else { throw LiveCameraError.cameraUnavailable }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: outputQueue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw LiveCameraError.cannotConfigure
        }
        session.addInput(input)
        session.addOutput(output)
        let requestedPreset: AVCaptureSession.Preset
        switch quality.phoneCapturePreset {
        case .vga640x480: requestedPreset = .vga640x480
        case .hd1280x720: requestedPreset = .hd1280x720
        case .hd1920x1080: requestedPreset = .hd1920x1080
        }
        if session.canSetSessionPreset(requestedPreset) {
            session.sessionPreset = requestedPreset
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        } else if session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
        } else {
            session.sessionPreset = .low
        }
        self.position = position
        lock.withCameraLock {
            frameQuality = quality
            lastFrameUptime = -Double.infinity
            currentDevice = device
        }
    }

    private func device(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        #if os(iOS)
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
        #else
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external],
            mediaType: .video,
            position: position
        )
        return discovery.devices.first ?? AVCaptureDevice.default(for: .video)
        #endif
    }
}

enum LiveCameraError: LocalizedError {
    case cameraUnavailable
    case cannotConfigure
    case torchUnavailable

    var errorDescription: String? {
        switch self {
        case .cameraUnavailable: "Kamera jest niedostępna."
        case .cannotConfigure: "Nie udało się skonfigurować kamery."
        case .torchUnavailable: "Latarka nie jest dostępna dla wybranego aparatu."
        }
    }
}

private extension NSLock {
    func withCameraLock<T>(_ operation: () -> T) -> T {
        lock()
        defer { unlock() }
        return operation()
    }
}
