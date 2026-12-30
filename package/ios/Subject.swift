import CoreImage
import UIKit
import Vision

/// Something in the photo that can be lifted off its background.
struct Subject {
  /// The subject alone, on a transparent background.
  let cutout: UIImage
  /// Where the cutout sits in the photo.
  let frame: CGRect

  func contains(_ point: CGPoint) -> Bool {
    guard frame.contains(point), let image = cutout.cgImage else { return false }
    var pixel: [UInt8] = [0, 0, 0, 0]
    guard let context = CGContext(
      data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return false }
    let x = point.x - frame.minX, y = point.y - frame.minY
    context.draw(image, in: CGRect(x: -x, y: y - frame.height, width: frame.width, height: frame.height))
    return pixel[3] > 40
  }

  func turnedLeft(inWidth width: CGFloat) -> Subject {
    Subject(cutout: cutout.turnedLeft(), frame: frame.turnedLeft(inWidth: width))
  }
}

enum SubjectFinder {
  /// Finds subjects, largest first. Slow: call it off the main thread.
  static func find(in photo: CGImage) throws -> [Subject] {
    try masks(for: photo)
      .compactMap { subject(in: photo, mask: $0) }
      .sorted { $0.frame.width * $0.frame.height > $1.frame.width * $1.frame.height }
  }

  private static func masks(for photo: CGImage) throws -> [CGImage] {
    #if targetEnvironment(simulator)
      // Vision cannot run this model in the simulator.
      throw PhotoFailure(code: "SIMULATOR", message: "Lifting subjects needs a real iPhone.")
    #else
      guard #available(iOS 17.0, *) else {
        throw PhotoFailure(code: "UNSUPPORTED_IOS", message: "Lifting subjects needs iOS 17 or later.")
      }
      let handler = VNImageRequestHandler(cgImage: photo)
      let request = VNGenerateForegroundInstanceMaskRequest()
      try handler.perform([request])
      guard let result = request.results?.first else { return [] }
      let context = CIContext()
      return try result.allInstances.compactMap { instance in
        let buffer = try result.generateScaledMaskForImage(forInstances: [instance], from: handler)
        let mask = CIImage(cvPixelBuffer: buffer)
        return context.createCGImage(mask, from: mask.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
      }
    #endif
  }

  private static func subject(in photo: CGImage, mask: CGImage) -> Subject? {
    let width = photo.width, height = photo.height
    let full = CGRect(x: 0, y: 0, width: width, height: height)
    var pixels = [UInt8](repeating: 0, count: width * height)
    let gray = pixels.withUnsafeMutableBytes { bytes -> CGImage? in
      guard let context = CGContext(
        data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return nil }
      context.draw(mask, in: full)
      return context.makeImage()
    }
    guard let gray else { return nil }

    var minX = width, minY = height, maxX = -1, maxY = -1
    for y in 0..<height {
      for x in 0..<width where pixels[y * width + x] > 20 {
        minX = min(minX, x); maxX = max(maxX, x)
        minY = min(minY, y); maxY = max(maxY, y)
      }
    }
    guard maxX - minX > 20, maxY - minY > 20 else { return nil }
    let frame = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)

    guard let piece = photo.cropping(to: frame), let shape = gray.cropping(to: frame) else { return nil }
    let bounds = CGRect(origin: .zero, size: frame.size)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let cutout = UIGraphicsImageRenderer(size: frame.size, format: format).image { renderer in
      let context = renderer.cgContext
      context.translateBy(x: 0, y: frame.height)
      context.scaleBy(x: 1, y: -1)
      context.clip(to: bounds, mask: shape)
      context.draw(piece, in: bounds)
    }
    return Subject(cutout: cutout, frame: frame)
  }
}
