@preconcurrency import AVFoundation
import CoreImage
import os
import SwiftUI
import UIKit

/// Where the Sort tab's pictures come from: the back camera, or (debug builds only) a bundled still.
/// Frames are upright, at most about three a second, and dropped while the last one is being read.
@MainActor
protocol SortFrameSource: AnyObject {
    /// Starts delivering frames. Ending the iteration (or cancelling its task) stops the source.
    func frames() -> AsyncStream<CGImage>
    /// Delivers the next frame at once instead of waiting out the interval ("look now").
    func lookNow()
    /// Stops passing frames on (and converting them) while a reading is held; false to hunt again.
    func setPaused(_ paused: Bool)
    /// A still to draw instead of a live preview; nil for the camera, which has its own preview layer.
    var still: CGImage? { get }
    var hasTorch: Bool { get }
    var torchOn: Bool { get }
    func setTorch(_ on: Bool)
    /// Interruption (true when it starts, false when it ends) and failure, on the main actor.
    var onInterruption: ((Bool) -> Void)? { get set }
    var onFailure: (() -> Void)? { get set }
}

/// Throttles frames: lets one through when the interval has passed and the reader asked for more.
final class FrameGate: @unchecked Sendable {
    private let lock = NSLock()
    private var last: CFTimeInterval = 0
    private var now = false
    private var paused = false
    let interval: CFTimeInterval

    init(interval: CFTimeInterval = 1.0 / 3.0) { self.interval = interval }

    /// True when a frame at `time` should be delivered.
    func admit(at time: CFTimeInterval) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !paused, now || time - last >= interval else { return false }
        last = time
        now = false
        return true
    }

    func open() {
        lock.lock(); now = true; lock.unlock()
    }

    /// While paused nothing is admitted, so the camera queue converts no frames.
    func setPaused(_ value: Bool) {
        lock.lock(); paused = value; lock.unlock()
    }
}

/// The angle frames are turned by. Frames must match the preview, never gravity: the interface is
/// portrait only and the phone is often tipped flat over a bench or turned on its side, where the
/// capture angle would differ from the picture on screen and the crop under the ring would be wrong.
enum FrameRotation {
    /// The data output's angle: the preview's, snapped to a quarter turn in 0..<360.
    nonisolated static func dataOutputAngle(preview: CGFloat) -> CGFloat {
        let quarter = (preview / 90).rounded() * 90
        let wrapped = quarter.truncatingRemainder(dividingBy: 360)
        return wrapped < 0 ? wrapped + 360 : wrapped
    }
}

/// The back wide camera, with a video data output read by the recogniser and a preview layer for the
/// picture. UNTESTED ON A DEVICE: the Simulator has no camera, so none of this has run.
@MainActor
final class CameraFeed: NSObject, SortFrameSource {
    /// True when this device has a back wide camera.
    static var isAvailable: Bool { device() != nil }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "nz.binday.camera")
    private let output = AVCaptureVideoDataOutput()
    private let delegate: FrameDelegate
    private var device: AVCaptureDevice?
    private var configured = false
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []
    private var generation = 0
    /// The preview layer, once the preview view exists; rotation is applied to it as well.
    weak var previewLayer: AVCaptureVideoPreviewLayer? {
        didSet { applyRotation() }
    }

    var onInterruption: ((Bool) -> Void)?
    var onFailure: (() -> Void)?
    private(set) var torchOn = false
    var still: CGImage? { nil }
    var hasTorch: Bool { device?.hasTorch ?? false }

    override init() {
        delegate = FrameDelegate()
        super.init()
        device = Self.device()
    }

    private static func device() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    func frames() -> AsyncStream<CGImage> {
        let (stream, continuation) = AsyncStream.makeStream(of: CGImage.self, bufferingPolicy: .bufferingNewest(1))
        generation += 1
        let current = generation
        delegate.setContinuation(continuation)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                // a newer stream may have started since; only the latest one stops the camera
                guard let self, self.generation == current else { return }
                self.stop()
            }
        }
        start()
        return stream
    }

    func lookNow() { delegate.gate.open() }

    func setPaused(_ paused: Bool) { delegate.gate.setPaused(paused) }

    func setTorch(_ on: Bool) {
        guard let device, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            if on, device.isTorchModeSupported(.on) { try device.setTorchModeOn(level: 0.6) } else { device.torchMode = .off }
            device.unlockForConfiguration()
            torchOn = on
        } catch {
            torchOn = false
        }
    }

    private func start() {
        guard let device else { onFailure?(); return }
        if !configured {
            guard configure(device) else { onFailure?(); return }
        }
        observe()
        let session = session
        queue.async { if !session.isRunning { session.startRunning() } }
    }

    private func stop() {
        delegate.setContinuation(nil)?.finish()
        if torchOn { setTorch(false) }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        let session = session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    private func configure(_ device: AVCaptureDevice) -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        // a retry after a failed configuration starts from an empty session
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        session.sessionPreset = session.canSetSessionPreset(.hd1920x1080) ? .hd1920x1080 : .high
        guard let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return false }
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        configured = true

        // Frames arrive in the preview's orientation (see `FrameRotation`): both connections take the
        // coordinator's preview angle, which follows the interface (it changes on iPad), not gravity.
        makeCoordinator(device)
        applyRotation()
        return true
    }

    private func makeCoordinator(_ device: AVCaptureDevice) {
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotation = coordinator
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.applyRotation() }
        }
    }

    private func applyRotation() {
        guard let device, configured else { return }
        if previewLayer != nil, rotation?.previewLayer !== previewLayer {
            // the coordinator was made before the preview existed; make it again with the layer
            makeCoordinator(device)
        }
        guard let rotation else { return }
        let preview = rotation.videoRotationAngleForHorizonLevelPreview
        let frames = FrameRotation.dataOutputAngle(preview: preview)
        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(frames) {
            connection.videoRotationAngle = frames
        }
        if let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(preview) {
            connection.videoRotationAngle = preview
        }
    }

    private func observe() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onInterruption?(true) }
            },
            center.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onInterruption?(false) }
            },
            center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onFailure?() }
            }
        ]
    }
}

/// Receives sample buffers on the camera queue and passes some of them on, in the preview's orientation.
private final class FrameDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let gate = FrameGate()
    private let context = CIContext(options: [.cacheIntermediates: false])
    /// Set and cleared on the main actor, read on the camera queue, so it sits behind a lock.
    private let continuation = OSAllocatedUnfairLock<AsyncStream<CGImage>.Continuation?>(initialState: nil)

    /// Replaces the continuation and hands back the one it replaced.
    @discardableResult
    func setContinuation(_ new: AsyncStream<CGImage>.Continuation?) -> AsyncStream<CGImage>.Continuation? {
        continuation.withLock { old in
            defer { old = new }
            return old
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let continuation = continuation.withLock({ $0 }), gate.admit(at: CACurrentMediaTime()),
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let frame = context.createCGImage(image, from: image.extent) else { return }
        continuation.yield(frame)
    }
}

/// The camera's live picture, filling its frame the way `SortGeometry.Fill` assumes (aspect fill).
struct CameraPreview: UIViewRepresentable {
    let feed: CameraFeed

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = feed.session
        view.previewLayer.videoGravity = .resizeAspectFill
        feed.previewLayer = view.previewLayer
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
