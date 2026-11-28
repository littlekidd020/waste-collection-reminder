import Foundation
import CoreGraphics
import CoreVideo

// Pixels, masks and outline tracing, ported from the round-seven prototype's `tools/bake.swift`.

/// RGBA8 pixels, rows top-down, premultiplied.
struct Bitmap {
    var w: Int, h: Int
    var px: [UInt8]

    init(w: Int, h: Int) { self.w = w; self.h = h; px = [UInt8](repeating: 0, count: w * h * 4) }

    init?(_ image: CGImage, w: Int? = nil, h: Int? = nil) {
        let width = w ?? image.width, height = h ?? image.height
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        self.w = width; self.h = height
        px = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        if !drawn { return nil }
    }

    func cgImage() -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var copy = px
        return copy.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
    }
}

/// A soft mask, 0...1, rows top-down.
struct Mask {
    var w: Int, h: Int
    var v: [Float]

    init(w: Int, h: Int, fill: Float = 0) { self.w = w; self.h = h; v = [Float](repeating: fill, count: w * h) }

    /// A one-component Float32 buffer, as `generateScaledMaskForImage` returns.
    init?(float buffer: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        w = CVPixelBufferGetWidth(buffer); h = CVPixelBufferGetHeight(buffer)
        v = [Float](repeating: 0, count: w * h)
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let width = w
        v.withUnsafeMutableBytes { dst in
            for y in 0..<h {
                memcpy(dst.baseAddress!.advanced(by: y * width * 4), base.advanced(by: y * rowBytes), width * 4)
            }
        }
    }

    @inline(__always) subscript(x: Int, y: Int) -> Float {
        get { (x < 0 || y < 0 || x >= w || y >= h) ? 0 : v[y * w + x] }
        set { v[y * w + x] = newValue }
    }

    var box: (x0: Int, y0: Int, x1: Int, y1: Int, area: Int)? {
        var x0 = w, y0 = h, x1 = -1, y1 = -1, area = 0
        let width = w, height = h
        v.withUnsafeBufferPointer { p in
            for y in 0..<height {
                var rowHit = false
                let row = y * width
                for x in 0..<width where p[row + x] > 0.5 {
                    area += 1; rowHit = true
                    if x < x0 { x0 = x }
                    if x > x1 { x1 = x }
                }
                if rowHit { if y < y0 { y0 = y }; y1 = y }
            }
        }
        return area == 0 ? nil : (x0, y0, x1, y1, area)
    }

    /// The pixels inside a box, inclusive.
    func cropped(x0: Int, y0: Int, x1: Int, y1: Int) -> Mask {
        var out = Mask(w: x1 - x0 + 1, h: y1 - y0 + 1)
        v.withUnsafeBufferPointer { src in
            out.v.withUnsafeMutableBufferPointer { dst in
                for y in 0..<out.h { for x in 0..<out.w { dst[y * out.w + x] = src[(y + y0) * w + x + x0] } }
            }
        }
        return out
    }

    /// Averages blocks of pixels so that the longer side is at most `side`.
    func downsampled(longestSide side: Int) -> (mask: Mask, scale: Double) {
        let factor = max(1, Int((Double(max(w, h)) / Double(side)).rounded(.up)))
        guard factor > 1 else { return (self, 1) }
        let nw = max(1, w / factor), nh = max(1, h / factor)
        var out = Mask(w: nw, h: nh)
        let n = Float(factor * factor)
        for y in 0..<nh { for x in 0..<nw {
            var sum: Float = 0
            for dy in 0..<factor { for dx in 0..<factor { sum += self[x * factor + dx, y * factor + dy] } }
            out.v[y * nw + x] = sum / n
        } }
        return (out, Double(factor))
    }

    /// Separable box blur, repeated: close to a Gaussian. Smooths the mask's staircase before contouring.
    func blurred(radius r: Int, passes: Int = 2) -> Mask {
        guard r > 0 else { return self }
        var a = self
        var tmp = [Float](repeating: 0, count: w * h)
        for _ in 0..<passes {
            for y in 0..<h {
                var sum: Float = 0
                for x in -r...r { sum += a[x, y] }
                for x in 0..<w {
                    tmp[y * w + x] = sum / Float(2 * r + 1)
                    sum += a[x + r + 1, y] - a[x - r, y]
                }
            }
            for x in 0..<w {
                var sum: Float = 0
                for y in -r...r { sum += (y < 0 || y >= h) ? 0 : tmp[y * w + x] }
                for y in 0..<h {
                    a.v[y * w + x] = sum / Float(2 * r + 1)
                    let add = (y + r + 1 < h) ? tmp[(y + r + 1) * w + x] : 0
                    let sub = (y - r >= 0) ? tmp[(y - r) * w + x] : 0
                    sum += add - sub
                }
            }
        }
        return a
    }
}

func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(1, max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
}

/// Closed iso-contours of a mask by marching squares, longest first. Points are in mask pixels.
func contours(_ m: Mask, iso: Float = 0.5) -> [[CGPoint]] {
    let W = m.w + 1, H = m.h + 1
    struct Edge: Hashable { var x: Int32, y: Int32, d: Int8 }
    var point: [Edge: CGPoint] = [:]
    var link: [Edge: [Edge]] = [:]
    func lerp(_ a: Float, _ b: Float) -> CGFloat { CGFloat((iso - a) / (b - a)) }
    for cy in -1..<H - 1 {
        for cx in -1..<W - 1 {
            let tl = m[cx, cy], tr = m[cx + 1, cy], bl = m[cx, cy + 1], br = m[cx + 1, cy + 1]
            let code = (tl > iso ? 8 : 0) | (tr > iso ? 4 : 0) | (br > iso ? 2 : 0) | (bl > iso ? 1 : 0)
            if code == 0 || code == 15 { continue }
            let top = Edge(x: Int32(cx), y: Int32(cy), d: 0), bottom = Edge(x: Int32(cx), y: Int32(cy + 1), d: 0)
            let left = Edge(x: Int32(cx), y: Int32(cy), d: 1), right = Edge(x: Int32(cx + 1), y: Int32(cy), d: 1)
            func p(_ e: Edge) -> CGPoint {
                if e == top { return CGPoint(x: CGFloat(cx) + lerp(tl, tr), y: CGFloat(cy)) }
                if e == bottom { return CGPoint(x: CGFloat(cx) + lerp(bl, br), y: CGFloat(cy + 1)) }
                if e == left { return CGPoint(x: CGFloat(cx), y: CGFloat(cy) + lerp(tl, bl)) }
                return CGPoint(x: CGFloat(cx + 1), y: CGFloat(cy) + lerp(tr, br))
            }
            var segments: [(Edge, Edge)] = []
            switch code {
            case 1, 14: segments = [(left, bottom)]
            case 2, 13: segments = [(bottom, right)]
            case 3, 12: segments = [(left, right)]
            case 4, 11: segments = [(top, right)]
            case 6, 9: segments = [(top, bottom)]
            case 7, 8: segments = [(left, top)]
            case 5: segments = [(left, top), (bottom, right)]
            case 10: segments = [(left, bottom), (top, right)]
            default: break
            }
            for (a, b) in segments {
                point[a] = p(a); point[b] = p(b)
                link[a, default: []].append(b); link[b, default: []].append(a)
            }
        }
    }
    var seen = Set<Edge>()
    var loops: [[CGPoint]] = []
    for start in link.keys where !seen.contains(start) {
        var loop: [CGPoint] = []
        var previous: Edge? = nil
        var current = start
        while true {
            seen.insert(current)
            guard let q = point[current] else { break }
            loop.append(CGPoint(x: q.x + 0.5, y: q.y + 0.5))
            guard let next = link[current]?.first(where: { $0 != previous && !seen.contains($0) }) else { break }
            previous = current; current = next
        }
        if loop.count > 8 { loops.append(loop) }
    }
    return loops.sorted { loopLength($0) > loopLength($1) }
}

func loopLength(_ loop: [CGPoint]) -> CGFloat {
    guard let first = loop.first else { return 0 }
    return zip(loop, loop.dropFirst() + [first]).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) }
}

/// Moving average around a closed loop, then Ramer-Douglas-Peucker.
func tidy(_ loop: [CGPoint], window: Int, epsilon: CGFloat) -> [CGPoint] {
    let n = loop.count
    guard n > 4 else { return loop }
    var smooth = [CGPoint](repeating: .zero, count: n)
    for i in 0..<n {
        var sx: CGFloat = 0, sy: CGFloat = 0
        for k in -window...window { let q = loop[((i + k) % n + n) % n]; sx += q.x; sy += q.y }
        smooth[i] = CGPoint(x: sx / CGFloat(2 * window + 1), y: sy / CGFloat(2 * window + 1))
    }
    func rdp(_ pts: ArraySlice<CGPoint>) -> [CGPoint] {
        guard pts.count > 2, let a = pts.first, let b = pts.last else { return Array(pts) }
        var worst: CGFloat = 0, at = pts.startIndex
        let dx = b.x - a.x, dy = b.y - a.y, len = max(hypot(dx, dy), 1e-6)
        for i in pts.indices.dropFirst().dropLast() {
            let d = abs(dy * (pts[i].x - a.x) - dx * (pts[i].y - a.y)) / len
            if d > worst { worst = d; at = i }
        }
        if worst <= epsilon { return [a, b] }
        return rdp(pts[pts.startIndex...at]).dropLast() + rdp(pts[at...])
    }
    // Split the closed loop in two halves so RDP has stable ends.
    let half = n / 2
    let first = rdp(smooth[0...half]), second = rdp(smooth[half...] + [smooth[0]])
    return Array(first.dropLast() + second.dropLast())
}
