import AVFoundation
import CoreImage
import Foundation

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    typealias Handler = (Reading, Double) -> Void
    private let queue = DispatchQueue(label:"my.kerlip.frames",qos:.userInitiated)
    private var session: AVCaptureSession?
    private var tracker: Tracker?
    private var onReading: Handler?
    private var onFailure: ((String)->Void)?
    private var failures = 0
    private var runtimeObserver: NSObjectProtocol?

    func start(onReading: @escaping Handler, onFailure: @escaping (String)->Void) {
        queue.async { [self] in
            end()
            self.onReading = onReading
            self.onFailure = onFailure
            do {
                guard let url = Bundle.main.url(forResource:"Mesh",withExtension:"mlmodelc") else { throw CaptureError.model }
                tracker = try Tracker(modelURL:url)
                let devices = AVCaptureDevice.DiscoverySession(deviceTypes:[.builtInWideAngleCamera],
                                                               mediaType:.video, position:.unspecified).devices
                guard let device = devices.first else { throw CaptureError.camera }
                let input = try AVCaptureDeviceInput(device:device)
                let output = AVCaptureVideoDataOutput()
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String:Int(kCVPixelFormatType_32BGRA)]
                output.alwaysDiscardsLateVideoFrames = true
                let capture = AVCaptureSession()
                guard capture.canAddInput(input) else { throw CaptureError.session }
                capture.addInput(input)
                if capture.canSetSessionPreset(.hd1920x1080) { capture.sessionPreset = .hd1920x1080 }
                else if capture.canSetSessionPreset(.hd1280x720) { capture.sessionPreset = .hd1280x720 }
                guard capture.canAddOutput(output) else { throw CaptureError.session }
                capture.addOutput(output)
                output.setSampleBufferDelegate(self,queue:queue)
                if let c = output.connection(with:.video), c.isVideoMirroringSupported {
                    c.automaticallyAdjustsVideoMirroring = false
                    c.isVideoMirrored = false
                }
                session = capture
                runtimeObserver = NotificationCenter.default.addObserver(
                    forName: AVCaptureSession.runtimeErrorNotification, object:capture, queue:nil
                ) { [weak self, weak capture] _ in
                    guard let self, let capture else { return }
                    self.queue.async {
                        if self.session === capture { self.fail(CaptureError.session.localizedDescription) }
                    }
                }
                capture.startRunning()
                if !capture.isRunning { throw CaptureError.session }
            } catch { fail(error.localizedDescription) }
        }
    }
    func stop() { queue.async { [self] in end() } }
    private func end() {
        if let runtimeObserver { NotificationCenter.default.removeObserver(runtimeObserver) }
        runtimeObserver = nil
        if let session {
            for case let out as AVCaptureVideoDataOutput in session.outputs { out.setSampleBufferDelegate(nil,queue:nil) }
            session.stopRunning()
        }
        session = nil
        tracker = nil
        failures = 0
        onFailure = nil
        onReading = nil
    }
    private func fail(_ message: String) {
        let handler = onFailure
        end()
        DispatchQueue.main.async { handler?(message) }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let tracker, let onReading, let pixel = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let stamp = ProcessInfo.processInfo.systemUptime
        do {
            let reading = try autoreleasepool { try tracker.process(CIImage(cvPixelBuffer:pixel),now:stamp) }
            failures = 0
            DispatchQueue.main.async { onReading(reading, stamp) }
        } catch {
            failures += 1
            if failures >= 8 { fail(CaptureError.frame.localizedDescription) }
            else { DispatchQueue.main.async { onReading(.missing, stamp) } }
        }
    }
}
