import UIKit
import CoreGraphics

extension RGBImage {
    /// Downscales and converts to packed RGB for the vision projector (keeps memory and latency low).
    init?(image: UIImage, maxDimension: CGFloat = 896) {
        guard let cg = image.normalizedCGImage() else { return nil }
        self.init(cgImage: cg, maxDimension: maxDimension)
    }

    init?(cgImage: CGImage, maxDimension: CGFloat = 896) {
        let w = CGFloat(cgImage.width), h = CGFloat(cgImage.height)
        guard w > 0, h > 0 else { return nil }
        let scale = min(1, maxDimension / max(w, h))
        let width = max(28, Int((w * scale).rounded()))
        let height = max(28, Int((h * scale).rounded()))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let ok: Bool = rgba.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(data: ptr.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        var rgb = [UInt8](repeating: 0, count: width * height * 3)
        var j = 0
        for i in stride(from: 0, to: rgba.count, by: 4) {
            rgb[j] = rgba[i]; rgb[j + 1] = rgba[i + 1]; rgb[j + 2] = rgba[i + 2]
            j += 3
        }
        self.init(width: width, height: height, pixels: rgb)
    }
}

extension UIImage {
    /// Applies EXIF orientation so pixels are upright.
    func normalizedCGImage() -> CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    func downscaled(maxDimension: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxDimension else { return self }
        let s = maxDimension / m
        let target = CGSize(width: size.width * s, height: size.height * s)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}
