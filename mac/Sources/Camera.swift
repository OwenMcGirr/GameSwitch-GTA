import AVFoundation
import Vision

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "GameSwitch.vision", qos: .userInitiated)
    var result: (Sample?, Bool, Double, String) -> Void = { _,_,_,_ in }
    func start() {
        queue.async {
            do {
                guard let device = AVCaptureDevice.default(for: .video) else { throw Failure.unavailable }
                let input = try AVCaptureDeviceInput(device: device)
                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.queue)
                if self.session.canSetSessionPreset(.hd1280x720) { self.session.sessionPreset = .hd1280x720 }
                guard self.session.canAddInput(input) else { throw Failure.unavailable }
                self.session.addInput(input)
                guard self.session.canAddOutput(output) else { throw Failure.unavailable }
                self.session.addOutput(output)
                if let c = output.connection(with: .video), c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = false
                }
                self.session.startRunning()
                if !self.session.isRunning { throw Failure.unavailable }
            } catch { self.result(nil, false, now(), "Camera unavailable. Check access and retry.") }
        }
    }
    enum Failure: Error { case unavailable }
    func stop() { queue.async { self.session.stopRunning() } }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let t = now()
        guard let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        autoreleasepool {
            var facePresent = false
            let sample = analyze(pixel, facePresent: &facePresent)
            result(sample, facePresent, t, "")
        }
    }
    private func analyze(_ pixel: CVPixelBuffer, facePresent: inout Bool) -> Sample? {
        let request = VNDetectFaceLandmarksRequest()
        do { try VNImageRequestHandler(cvPixelBuffer: pixel, orientation: .up).perform([request]) }
        catch { return nil }
        guard let faces = request.results, faces.count == 1, let f = faces.first,
              f.confidence > 0.6 else { return nil }
        facePresent = true
        guard let lm = f.landmarks,
              let le = lm.leftEye, let re = lm.rightEye else { return nil }
        let w = CVPixelBufferGetWidth(pixel), h = CVPixelBufferGetHeight(pixel)
        let size = CGSize(width: w, height: h)
        func points(_ region: VNFaceLandmarkRegion2D) -> [CGPoint] {
            region.pointsInImage(imageSize: size).map { CGPoint(x: $0.x, y: Double(h) - $0.y) }
        }
        let l = points(le), r = points(re)
        guard l.count >= 4, r.count >= 4 else { return nil }
        func mean(_ p: [CGPoint]) -> CGPoint {
            CGPoint(x: p.map(\.x).reduce(0,+) / Double(p.count), y: p.map(\.y).reduce(0,+) / Double(p.count))
        }
        let eyes = [mean(l), mean(r)].sorted { $0.x < $1.x }
        guard let bridge = lm.noseCrest,
              let yaw = faceYaw(eyes[0], eyes[1], points(bridge)) else { return nil }
        return Sample(yaw: yaw)
    }
}
