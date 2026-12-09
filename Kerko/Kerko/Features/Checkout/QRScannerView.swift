import SwiftUI

#if os(iOS)
import AVFoundation

/// Camera QR scanner. Returns the raw string of the first QR code seen. The caller MUST validate it
/// (see `PaymentLinkService.target(from:)`) before acting; scanning never triggers anything by itself.
struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let controller = ScannerController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        private let session = AVCaptureSession()
        private var preview: AVCaptureVideoPreviewLayer?
        private var delivered = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: configure()
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async { if granted { self.configure() } }
                }
            default: break
            }
        }

        private func configure() {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let layer = AVCaptureVideoPreviewLayer(session: session)
            layer.videoGravity = .resizeAspectFill
            layer.frame = view.bounds
            view.layer.addSublayer(layer)
            preview = layer
            DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning() }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            preview?.frame = view.bounds
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if session.isRunning { session.stopRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !delivered, let value = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            delivered = true
            onCode?(value)
        }
    }
}

/// Full-screen scanner with a frame overlay and a close button.
struct QRScanSheet: View {
    let onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var denied = AVCaptureDevice.authorizationStatus(for: .video) == .denied
    private let unavailable = AVCaptureDevice.default(for: .video) == nil

    var body: some View {
        ZStack {
            if denied || unavailable {
                KScreen {
                    EmptyStateView(symbol: "camera", title: denied ? "Camera access is off" : "No camera available",
                                   message: denied ? "Allow camera access in Settings to scan QR codes, or paste the link instead." : "Paste the link instead.")
                }
            } else {
                QRScannerView(onCode: onCode).ignoresSafeArea()
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(.white.opacity(0.9), lineWidth: 3).frame(width: 240, height: 240).accessibilityHidden(true)
                VStack { Spacer(); Text("Point the camera at a Kërko QR code").font(.kCallout).foregroundStyle(.white).padding(KSpacing.m)
                    .background(.black.opacity(0.55), in: Capsule()).padding(.bottom, 60) }
            }
            VStack { HStack { Spacer(); Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white, .black.opacity(0.5)) }.padding().accessibilityLabel("Close scanner") }; Spacer() }
        }
    }
}
#endif
