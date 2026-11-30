import AVFoundation
import SwiftUI
import Vision

typealias HandJoints = [VNHumanHandPoseObservation.JointName: CGPoint]

/// Front camera + Apple's hand tracking.
/// Publishes the joints of each hand it sees, normalised to the picture as shown
/// on screen (mirrored like a selfie, 0...1, top-left origin).
final class CameraModel: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Status: Equatable { case idle, running, denied, unavailable }

    @Published private(set) var hands: [HandJoints] = []
    @Published private(set) var imageSize = CGSize(width: 720, height: 1280)
    @Published private(set) var status: Status = .idle
    /// The angle iOS says gives an upright picture for how the phone is held right now.
    @Published private(set) var autoAngle: Double = 90
    /// Extra quarter turns from the rotate button, for when the automatic angle isn't right.
    @Published private(set) var offset: Int = UserDefaults.standard.integer(forKey: "cameraRotationOffset")

    /// What the preview and the hand tracking actually use.
    var angle: Double { (autoAngle + Double(offset)).truncatingRemainder(dividingBy: 360) }

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let videoQueue = DispatchQueue(label: "camera.video")
    private let handRequest: VNDetectHumanHandPoseRequest = {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        return request
    }()
    private var videoOutput: AVCaptureVideoDataOutput?
    private var captureDevice: AVCaptureDevice?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var angleObservation: NSKeyValueObservation?
    private var configured = false
    private var frameCount = 0

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted { self.startSession() } else { self.status = .denied }
                }
            }
        default:
            status = .denied
        }
    }

    /// Turns the picture a quarter turn on top of the automatic angle.
    func rotate() {
        offset = (offset + 90) % 360
        UserDefaults.standard.set(offset, forKey: "cameraRotationOffset")
        applyAngle()
    }

    /// The preview view hands over its layer so iOS can work out the upright angle.
    func attach(previewLayer layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
        bindCoordinator()
    }

    private func bindCoordinator() {
        guard coordinator == nil, let device = captureDevice, let layer = previewLayer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        self.coordinator = coordinator
        angleObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview,
                                              options: [.initial, .new]) { [weak self] coordinator, _ in
            let value = Double(coordinator.videoRotationAngleForHorizonLevelPreview)
            DispatchQueue.main.async {
                self?.autoAngle = value
                self?.applyAngle()
            }
        }
    }

    /// Sets the same angle on the preview and on the frames the hand tracker sees.
    private func applyAngle() {
        let value = CGFloat(angle)
        if let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(value) {
            connection.videoRotationAngle = value
        }
        sessionQueue.async { [weak self] in
            guard let connection = self?.videoOutput?.connection(with: .video),
                  connection.isVideoRotationAngleSupported(value) else { return }
            connection.videoRotationAngle = value
        }
    }

    func stop() {
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
        status = .idle
        hands = []
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.configured {
                self.configured = self.configure()
            }
            guard self.configured else {
                DispatchQueue.main.async { self.status = .unavailable }
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
            DispatchQueue.main.async {
                self.status = .running
                self.bindCoordinator()
                self.applyAngle()
            }
        }
    }

    /// Runs on the session queue.
    private func configure() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return false }
        session.addInput(input)
        captureDevice = device

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        videoOutput = output

        // Upright and mirrored, so the frames match what you see on screen.
        if let connection = output.connection(with: .video) {
            let value = CGFloat(90)
            if connection.isVideoRotationAngleSupported(value) {
                connection.videoRotationAngle = value
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
        }
        return true
    }

    // MARK: Frames (video queue)

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        frameCount += 1
        guard frameCount % 2 == 0,   // every other frame is plenty
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let size = CGSize(width: CVPixelBufferGetWidth(pixelBuffer),
                          height: CVPixelBufferGetHeight(pixelBuffer))

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        do {
            try handler.perform([handRequest])
        } catch {
            return
        }

        var found: [HandJoints] = []
        for observation in handRequest.results ?? [] {
            guard let points = try? observation.recognizedPoints(.all) else { continue }
            var joints: HandJoints = [:]
            for (name, point) in points where point.confidence > 0.3 {
                // Vision's origin is bottom-left; flip to top-left.
                joints[name] = CGPoint(x: point.location.x, y: 1 - point.location.y)
            }
            if !joints.isEmpty { found.append(joints) }
        }

        DispatchQueue.main.async { [weak self] in
            self?.hands = found
            self?.imageSize = size
        }
    }
}

/// Shows the live camera picture, letterboxed so nothing is cropped.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let status: CameraModel.Status
    let angle: Double
    let onLayer: (AVCaptureVideoPreviewLayer) -> Void

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer {
            // swiftlint:disable:next force_cast
            layer as! AVCaptureVideoPreviewLayer
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        onLayer(view.previewLayer)
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        // The connection only exists once the session is set up, so check on every update.
        if let connection = view.previewLayer.connection,
           connection.isVideoRotationAngleSupported(CGFloat(angle)),
           connection.videoRotationAngle != CGFloat(angle) {
            connection.videoRotationAngle = CGFloat(angle)
        }
    }
}
