import AVFoundation
import SwiftUI

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class View: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> View {
        let view = View()
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = session
        layer.videoGravity = .resizeAspect  // must match ImageFit
        // Covers a preview attached after the camera was added (the recording screen).
        layer.connection.map(CameraController.setLandscape)
        return view
    }

    func updateUIView(_ view: View, context: Context) {}
}

/// Aspect-fit mapping between image pixels and view points.
struct ImageFit {
    let scale: Double
    let origin: CGPoint

    init(image: CGSize, view: CGSize) {
        scale = min(view.width / image.width, view.height / image.height)
        origin = CGPoint(x: (view.width - image.width * scale) / 2,
                         y: (view.height - image.height * scale) / 2)
    }

    func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale)
    }

    func toImage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
    }
}
