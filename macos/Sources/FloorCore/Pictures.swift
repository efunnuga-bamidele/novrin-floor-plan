import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pictures of old plans: read with limits, and drawn anew, so that nothing else from the file gets into the plan.
public enum Pictures {
    static func size(_ d: Data) -> (wide: Int, high: Int, isJPEG: Bool)? {
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(s) > 0, let p = CGImageSourceCopyPropertiesAtIndex(s, 0, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        return (w, h, CGImageSourceGetType(s) as String? == UTType.jpeg.identifier)
    }
    public static func open(_ u: Underlay) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(u.image as CFData, nil), let size = size(u.image), size.wide <= Limits.pixels, size.high <= Limits.pixels else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, nil)
    }
    static let largestFile = 200 << 20, largestSide = 60_000

    /// A picture, or the first page of a PDF, as an underlay that is `wide` millimetres wide.
    public static func underlay(_ url: URL, wide: Double) throws(Trouble) -> Underlay {
        let bad = Trouble(.damaged, "“\(url.lastPathComponent)” is not a picture or PDF that can be read.")
        let data: Data
        do {
            if let n = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, n > largestFile { throw Trouble(.damaged, "“\(url.lastPathComponent)” is too big.") }
            data = try Data(contentsOf: url)
        } catch let t as Trouble { throw t } catch { throw Trouble(.disk, "“\(url.lastPathComponent)” could not be read: \(error.localizedDescription)") }
        let image: CGImage
        if data.prefix(1024).range(of: Data("%PDF".utf8)) != nil {
            guard let p = CGDataProvider(data: data as CFData).flatMap({ CGPDFDocument($0) })?.page(at: 1) else { throw bad }
            let box = p.getBoxRect(.cropBox), turned = p.rotationAngle % 180 != 0, size = turned ? CGSize(width: box.height, height: box.width) : box.size
            guard size.width.isFinite, size.height.isFinite, size.width > 1, size.height > 1 else { throw bad }
            let k = 3500 / max(size.width, size.height), w = Int((size.width * k).rounded(.up)), h = Int((size.height * k).rounded(.up))
            guard let c = canvas(w, h) else { throw bad }
            c.scaleBy(x: k, y: k)
            // The transform of the page only makes it smaller, never larger, so it gets its own size
            c.concatenate(p.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
            c.drawPDFPage(p)
            guard let i = c.makeImage() else { throw bad }
            image = i
        } else {
            guard let size = size(data), size.wide <= largestSide, size.high <= largestSide, let s = CGImageSourceCreateWithData(data as CFData, nil),
                  // Turned as the camera says, and never larger than it was
                  let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Limits.pixels] as CFDictionary) else { throw bad }
            image = i
        }
        guard let c = canvas(image.width, image.height) else { throw bad }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let plain = c.makeImage() else { throw bad }
        for quality in [0.8, 0.5, 0.3] {
            let out = NSMutableData()
            guard let d = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { throw bad }
            CGImageDestinationAddImage(d, plain, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(d) else { throw bad }
            if out.count <= 12 << 20 { return Underlay(image: out as Data, wide: plain.width, high: plain.height, scale: min(Limits.scale.upperBound, max(Limits.scale.lowerBound, wide / Double(plain.width)))) }
        }
        throw Trouble(.damaged, "“\(url.lastPathComponent)” is too big.")
    }
    /// White paper.
    private static func canvas(_ w: Int, _ h: Int) -> CGContext? {
        guard w > 0, h > 0, w <= Limits.pixels, h <= Limits.pixels, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        return c
    }
}
