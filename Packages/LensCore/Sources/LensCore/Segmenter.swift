import Foundation
import CoreGraphics
import Vision

/// Lifts the foreground instance nearest a point with `VNGenerateForegroundInstanceMaskRequest`, and returns
/// its cut-out, box and outline. The cut-out and outline steps are the round-seven bake tool's, run live.
/// In the Simulator the engine hands out `UnavailableSegmenter` instead, and any Vision failure returns nil.
final class VisionSegmenter: LensSegmenting, @unchecked Sendable {
    /// Frames larger than this on their longer side are scaled down first; the cut-out is a small picture anyway.
    static let workingSide = 1280
    /// The outline is traced on a mask no larger than this, then mapped to unit space.
    static let outlineSide = 384

    func cutout(in image: CGImage, around unitPoint: CGPoint) async -> LensCutout? {
        #if targetEnvironment(simulator)
        return nil
        #else
        return Self.lift(image, around: unitPoint)
        #endif
    }

    static func lift(_ source: CGImage, around unitPoint: CGPoint) -> LensCutout? {
        // 1. A working copy of a sensible size.
        let scale = min(1, Double(workingSide) / Double(max(source.width, source.height)))
        let width = max(1, Int((Double(source.width) * scale).rounded())), height = max(1, Int((Double(source.height) * scale).rounded()))
        guard let bitmap = Bitmap(source, w: width, h: height), let image = bitmap.cgImage() else { return nil }

        // 2. The instances, and the one nearest the point.
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let observation = request.results?.first else { return nil }
        let instances = observation.allInstances
        guard !instances.isEmpty, let chosen = nearestInstance(observation.instanceMask, instances: instances, to: unitPoint) else { return nil }

        // 3. The chosen instance's soft mask at the working size.
        guard let buffer = try? observation.generateScaledMaskForImage(forInstances: IndexSet(integer: chosen), from: handler),
              let mask = Mask(float: buffer), mask.w == width, mask.h == height else { return nil }

        // 4. Work only on the region around the thing: the raw mask's box plus a margin wide enough for the blur.
        guard let raw = mask.box else { return nil }
        let rx0 = max(0, raw.x0 - 16), ry0 = max(0, raw.y0 - 16), rx1 = min(width - 1, raw.x1 + 16), ry1 = min(height - 1, raw.y1 + 16)
        let region = mask.cropped(x0: rx0, y0: ry0, x1: rx1, y1: ry1)

        // 5. The cut-out: a softened mask as alpha, cropped to the thing plus a 6 px margin.
        let soft = region.blurred(radius: 2, passes: 2)
        guard let b = soft.box else { return nil }
        let x0 = max(0, b.x0 - 6), y0 = max(0, b.y0 - 6), x1 = min(region.w - 1, b.x1 + 6), y1 = min(region.h - 1, b.y1 + 6)
        var cut = Bitmap(w: x1 - x0 + 1, h: y1 - y0 + 1)
        soft.v.withUnsafeBufferPointer { alpha in
            bitmap.px.withUnsafeBufferPointer { src in
                cut.px.withUnsafeMutableBufferPointer { dst in
                    for y in y0...y1 { for x in x0...x1 {
                        let a = smoothstep(0.42, 0.72, alpha[y * region.w + x])
                        let o = ((y - y0) * cut.w + (x - x0)) * 4, s = ((y + ry0) * width + x + rx0) * 4
                        // The working bitmap is opaque and premultiplied, so scaling by alpha keeps it premultiplied.
                        dst[o] = UInt8(Float(src[s]) * a); dst[o + 1] = UInt8(Float(src[s + 1]) * a)
                        dst[o + 2] = UInt8(Float(src[s + 2]) * a); dst[o + 3] = UInt8(255 * a)
                    } }
                }
            }
        }
        guard let cutImage = cut.cgImage() else { return nil }
        let box = CGRect(x: Double(x0 + rx0) / Double(width), y: Double(y0 + ry0) / Double(height),
                         width: Double(cut.w) / Double(width), height: Double(cut.h) / Double(height))

        // 6. The outline: marching squares on a smaller, blurred copy of the region, then smoothing and
        //    simplification. The bake tool used radius 4, window 6 and epsilon 0.8 on a 1280 px crop of the thing;
        //    these scale the same steps to the size the region is traced at.
        let (small, factor) = region.downsampled(longestSide: outlineSide)
        let ratio = Double(max(small.w, small.h)) / 1280
        let loops = contours(small.blurred(radius: max(1, Int((4 * ratio).rounded())), passes: 2), iso: 0.5)
        guard let longest = loops.first.map(loopLength) else { return LensCutout(image: cutImage, box: box, outline: []) }
        let outline = loops.filter { loopLength($0) >= longest * 0.25 }.prefix(4).map { loop in
            tidy(loop, window: max(2, Int((6 * ratio).rounded())), epsilon: max(0.4, 0.8 * CGFloat(ratio))).map { point in
                CGPoint(x: min(1, max(0, (Double(point.x) * factor + Double(rx0)) / Double(width))),
                        y: min(1, max(0, (Double(point.y) * factor + Double(ry0)) / Double(height))))
            }
        }
        return LensCutout(image: cutImage, box: box, outline: Array(outline))
    }

    /// The instance under the point, or else the one with a pixel nearest to it. Instance labels are read from
    /// the observation's low-resolution label map.
    static func nearestInstance(_ labels: CVPixelBuffer, instances: IndexSet, to unitPoint: CGPoint) -> Int? {
        CVPixelBufferLockBaseAddress(labels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(labels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(labels) else { return instances.first }
        let w = CVPixelBufferGetWidth(labels), h = CVPixelBufferGetHeight(labels), rowBytes = CVPixelBufferGetBytesPerRow(labels)
        let px = Double(min(1, max(0, unitPoint.x))) * Double(w), py = Double(min(1, max(0, unitPoint.y))) * Double(h)
        var best: (label: Int, distance: Double)?
        for y in 0..<h {
            let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: UInt8.self)
            for x in 0..<w {
                let label = Int(row[x])
                guard label != 0, instances.contains(label) else { continue }
                let d = hypot(Double(x) + 0.5 - px, Double(y) + 0.5 - py)
                if best == nil || d < best!.distance { best = (label, d) }
            }
        }
        return best?.label ?? instances.first
    }
}
