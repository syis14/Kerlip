import Foundation
import Vision
import CoreML
import CoreImage

enum CaptureError: LocalizedError {
    case model, camera, session, frame
    var errorDescription: String? {
        switch self {
        case .model: return "Model mata tidak dapat dimuatkan. Buka semula Kerlip."
        case .camera: return "Kamera terbina dalam tidak dijumpai. Buka penutup MacBook."
        case .session: return "Kamera tidak tersedia. Tutup aplikasi lain yang menggunakan kamera dan cuba lagi."
        case .frame: return "Imej kamera tidak dapat diproses. Mulakan semula kamera."
        }
    }
}

/// Access only from the serial video queue. All images stay in memory.
final class Tracker {
    private let model: MLModel
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    private let tile: CVPixelBuffer
    private let rgb = CGColorSpaceCreateDeviceRGB()
    private var roi: CGRect?
    private var framesSinceCheck = 0
    private var lastDetection = 0.0
    private var lastAbsence: Reading = .missing

    init(modelURL: URL) throws {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        model = try MLModel(contentsOf: modelURL, configuration: configuration)
        var pixel: CVPixelBuffer?
        let properties = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String:Any]] as CFDictionary
        let code = CVPixelBufferCreate(nil,256,256,kCVPixelFormatType_32BGRA,properties,&pixel)
        guard code == kCVReturnSuccess, let pixel else { throw CaptureError.model }
        tile = pixel
    }

    private func reject(_ r: Reading) -> Reading {
        roi = nil
        lastAbsence = r
        return r
    }

    func process(_ image: CIImage, now: Double) throws -> Reading {
        let w = image.extent.width, h = image.extent.height
        guard w > 0, h > 0 else { return reject(.missing) }
        // Vision periodically checks the full frame so a second face suspends input.
        if roi == nil || framesSinceCheck >= 4 || now - lastDetection >= 0.22 {
            if roi == nil && now - lastDetection < 0.10 { return lastAbsence }
            let request = VNDetectFaceRectanglesRequest()
            try VNImageRequestHandler(ciImage: image, orientation: .up).perform([request])
            lastDetection = now
            framesSinceCheck = 0
            let faces = (request.results ?? []).filter { $0.confidence >= 0.55 && $0.boundingBox.width > 0.045 }
            guard faces.count <= 1 else { return reject(.multiple) }
            guard let face = faces.first else { return reject(.missing) }
            let box = face.boundingBox
            let a = box.width*w, b = box.height*h
            guard a >= 100 else { return reject(.tooFar) }
            let cx = box.midX*w, cy = (1-box.midY)*h - 0.045*b
            let side = max(a,b)*1.61
            if let roi {
                let drift = hypot(roi.midX-cx,roi.midY-cy)
                if drift > 0.27 * roi.width || abs(log(side/roi.width)) > 0.48 {
                    return reject(.missing)
                }
            } else {
                roi = CGRect(x: cx-side/2, y: cy-side/2, width: side, height: side)
            }
        }
        framesSinceCheck += 1
        guard let region = roi else { return .missing }
        // Internal geometry uses top-left coordinates. Core Image has a bottom-left origin.
        let scale = 256.0 / region.width
        let transform = CGAffineTransform(a:scale,b:0,c:0,d:scale,tx:-region.minX*scale,ty:-(h-region.maxY)*scale)
        let view = image.clampedToExtent().transformed(by: transform)
        context.render(view, to: tile, bounds:CGRect(x:0,y:0,width:256,height:256), colorSpace:rgb)
        let input = try MLDictionaryFeatureProvider(dictionary: ["image":MLFeatureValue(pixelBuffer:tile)])
        let result = try model.prediction(from:input)
        guard let flag = result.featureValue(for:"face")?.multiArrayValue,
              let data = result.featureValue(for:"points")?.multiArrayValue, data.count == 1434,
              data.dataType == .float32 else { throw CaptureError.model }
        guard flag[0].doubleValue > 0.82 else { return reject(.missing) }
        // Mesh Z is relative to the face. Restore it at the same scale as X and Y.
        var depths = [Double](repeating:0,count:478)
        let mesh: [Point] = data.withUnsafeBufferPointer(ofType: Float.self) { buffer in
            let stride = data.strides[0].intValue
            return (0..<478).map { i -> Point in
                let k = (i * 3) * stride
                depths[i] = Double(buffer[k+2*stride])/scale
                let x = Double(buffer[k])/scale + region.minX
                let y = Double(buffer[k+stride])/scale + region.minY
                return Point(x,y)
            }
        }
        guard let eyes = Eyes.fromMesh(mesh,frame:Point(w,h),depths:depths) else { return reject(.turned) }
        guard eyes.span*w > 68, eyes.span > 0.065 else { return reject(.tooFar) }
        guard abs(eyes.roll) < 0.38, abs(eyes.pose.x) < 0.285,
              (0.08...0.92).contains(eyes.center.x), (0.07...0.90).contains(eyes.center.y) else { return reject(.turned) }
        // Smooth the next crop in image coordinates to avoid sampling jitter.
        var lo = Point.infinityPoint, hi = Point.negativeInfinityPoint
        for p in mesh.prefix(468) {
            lo.x = min(lo.x,p.x); lo.y = min(lo.y,p.y)
            hi.x = max(hi.x,p.x); hi.y = max(hi.y,p.y)
        }
        let half = (hi + lo) / 2
        let size = 1.50 * max(hi.x-lo.x, hi.y-lo.y)
        guard size.isFinite, size > 95, size < max(w,h)*1.5 else { return reject(.missing) }
        let length = region.width * 0.74 + size * 0.26
        let x = region.midX * 0.62 + half.x * 0.38 - length/2
        let y = region.midY * 0.62 + half.y * 0.38 - length/2
        roi = CGRect(x:x,y:y,width:length,height:length)
        return .eyes(eyes)
    }
}

private extension Point {
    static let infinityPoint = Point(.infinity,.infinity)
    static let negativeInfinityPoint = Point(-.infinity,-.infinity)
}
