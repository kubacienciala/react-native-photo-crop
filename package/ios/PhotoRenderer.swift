import UIKit

enum PhotoRenderer {
  /// Draws the edit at full resolution, in the colors of the photo.
  static func render(_ photo: CGImage, quarterTurns: Int, edit: PhotoEditorView.Edit, maxSize: Double?) throws -> CGImage {
    let isSideways = quarterTurns % 2 == 1
    let full = isSideways ? CGSize(width: photo.height, height: photo.width) : CGSize(width: photo.width, height: photo.height)
    var size = CGSize(width: edit.region.size.width * full.width, height: edit.region.size.height * full.width)
    var center = CGPoint(x: edit.region.center.x * full.width, y: edit.region.center.y * full.width)
    let output: CGSize, scale: CGFloat
    let whole = CGSize(width: max(1, min(size.width.rounded(), full.width)), height: max(1, min(size.height.rounded(), full.height)))
    if let maxSize, maxSize >= 1, max(whole.width, whole.height) > maxSize {
      scale = maxSize / max(size.width, size.height)
      output = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
    } else {
      scale = 1
      output = whole
      if edit.angle == 0 {
        // Whole pixels stay as sharp as they were.
        size = whole
        center.x = min(max((center.x - size.width / 2).rounded(), 0), full.width - size.width) + size.width / 2
        center.y = min(max((center.y - size.height / 2).rounded(), 0), full.height - size.height) + size.height / 2
      }
    }

    guard let context = context(output, space: photo.colorSpace) else {
      throw PhotoFailure(code: "MEMORY", message: "The photo is too large to edit.")
    }
    // UIKit drawing has y pointing down.
    context.translateBy(x: 0, y: output.height)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .high
    context.translateBy(x: output.width / 2, y: output.height / 2)
    context.scaleBy(x: scale, y: scale)
    context.rotate(by: edit.angle)
    context.translateBy(x: -center.x, y: -center.y)

    let orientation: [UIImage.Orientation] = [.up, .left, .down, .right]
    UIGraphicsPushContext(context)
    defer { UIGraphicsPopContext() }
    UIImage(cgImage: photo, scale: 1, orientation: orientation[quarterTurns]).draw(in: CGRect(origin: .zero, size: full))
    for sticker in edit.stickers {
      context.saveGState()
      context.translateBy(x: sticker.center.x * full.width, y: sticker.center.y * full.width)
      context.concatenate(sticker.transform)
      let width = sticker.size.width * full.width, height = sticker.size.height * full.width
      sticker.image.draw(in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
      context.restoreGState()
    }
    guard let image = context.makeImage() else {
      throw PhotoFailure(code: "MEMORY", message: "The photo is too large to edit.")
    }
    return image
  }

  private static func context(_ size: CGSize, space: CGColorSpace?) -> CGContext? {
    let make = { (space: CGColorSpace) in
      CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    }
    if let space, space.model == .rgb, space.supportsOutput, let context = make(space) { return context }
    return CGColorSpace(name: CGColorSpace.sRGB).flatMap(make)
  }
}
