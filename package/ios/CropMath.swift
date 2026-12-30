import CoreGraphics

/// The part of the photo inside the crop, in photo pixels. When the photo is straightened by an angle,
/// this is a rectangle turned by the opposite angle around its center.
struct CropRegion: Equatable {
  var center: CGPoint
  var size: CGSize

  /// The upright box around the turned region. The region is inside the photo exactly when this box is.
  func box(angle: CGFloat) -> CGRect {
    let box = size.turnedBox(angle)
    return CGRect(x: center.x - box.width / 2, y: center.y - box.height / 2, width: box.width, height: box.height)
  }

  /// The nearest region of the same shape that shows only the photo. Shrinks only when it has to.
  func fitted(in photo: CGSize, angle: CGFloat) -> CropRegion {
    let box = size.turnedBox(angle)
    let scale = min(1, photo.width / box.width, photo.height / box.height)
    let half = CGSize(width: box.width * scale / 2, height: box.height * scale / 2)
    return CropRegion(
      center: CGPoint(
        x: min(max(center.x, half.width), photo.width - half.width),
        y: min(max(center.y, half.height), photo.height - half.height)),
      size: CGSize(width: size.width * scale, height: size.height * scale))
  }

  /// The largest region with the given width divided by height. 0 uses the shape of the photo.
  static func largest(in photo: CGSize, ratio: CGFloat, angle: CGFloat, around center: CGPoint? = nil) -> CropRegion {
    let ratio = ratio > 0 ? ratio : photo.width / photo.height
    let width = min(photo.width, photo.height * ratio)
    return CropRegion(
      center: center ?? CGPoint(x: photo.width / 2, y: photo.height / 2),
      size: CGSize(width: width, height: width / ratio)
    ).fitted(in: photo, angle: angle)
  }

  /// This region after a photo of the given width is turned 90° counterclockwise.
  func turnedLeft(inWidth width: CGFloat) -> CropRegion {
    CropRegion(center: CGPoint(x: center.y, y: width - center.x), size: CGSize(width: size.height, height: size.width))
  }
}

extension CGSize {
  /// Size of the upright box around this size turned by an angle.
  func turnedBox(_ angle: CGFloat) -> CGSize {
    let c = abs(cos(angle)), s = abs(sin(angle))
    return CGSize(width: width * c + height * s, height: width * s + height * c)
  }
}

struct CropEdges: OptionSet {
  let rawValue: Int
  static let left = CropEdges(rawValue: 1)
  static let right = CropEdges(rawValue: 2)
  static let top = CropEdges(rawValue: 4)
  static let bottom = CropEdges(rawValue: 8)
  static let sides: CropEdges = [.left, .right]
  static let ends: CropEdges = [.top, .bottom]
}

enum CropResize {
  static let smallest: CGFloat = 64

  /// The crop after dragging its edges, kept inside `limit`. A ratio above 0 is preserved.
  static func resized(_ start: CGRect, _ edges: CropEdges, by move: CGPoint, inside limit: CGRect, ratio: CGFloat) -> CGRect {
    var minX = start.minX, maxX = start.maxX, minY = start.minY, maxY = start.maxY
    if edges.contains(.left) { minX = max(limit.minX, min(minX + move.x, maxX - smallest)) }
    if edges.contains(.right) { maxX = min(limit.maxX, max(maxX + move.x, minX + smallest)) }
    if edges.contains(.top) { minY = max(limit.minY, min(minY + move.y, maxY - smallest)) }
    if edges.contains(.bottom) { maxY = min(limit.maxY, max(maxY + move.y, minY + smallest)) }
    let free = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    guard ratio > 0 else { return free }

    // Keep the ratio, growing from the opposite side or corner.
    let sideways = !edges.isDisjoint(with: .sides), upright = !edges.isDisjoint(with: .ends)
    var width = sideways && upright ? max(free.width, free.height * ratio) : sideways ? free.width : free.height * ratio
    let anchorX = edges.contains(.left) ? start.maxX : edges.contains(.right) ? start.minX : start.midX
    let anchorY = edges.contains(.top) ? start.maxY : edges.contains(.bottom) ? start.minY : start.midY
    let roomX = edges.contains(.left) ? anchorX - limit.minX : edges.contains(.right) ? limit.maxX - anchorX
      : 2 * min(anchorX - limit.minX, limit.maxX - anchorX)
    let roomY = edges.contains(.top) ? anchorY - limit.minY : edges.contains(.bottom) ? limit.maxY - anchorY
      : 2 * min(anchorY - limit.minY, limit.maxY - anchorY)
    width = min(max(width, smallest * max(1, ratio)), roomX, roomY * ratio)
    let height = width / ratio
    return CGRect(
      x: edges.contains(.left) ? anchorX - width : edges.contains(.right) ? anchorX : anchorX - width / 2,
      y: edges.contains(.top) ? anchorY - height : edges.contains(.bottom) ? anchorY : anchorY - height / 2,
      width: width, height: height)
  }

  /// Moves from an allowed crop towards another one, as far as `isAllowed` lets it.
  static func furthest(from start: CGRect, to end: CGRect, isAllowed: (CGRect) -> Bool) -> CGRect {
    if isAllowed(end) { return end }
    var low: CGFloat = 0, high: CGFloat = 1
    func at(_ t: CGFloat) -> CGRect {
      CGRect(
        x: start.minX + (end.minX - start.minX) * t, y: start.minY + (end.minY - start.minY) * t,
        width: start.width + (end.width - start.width) * t, height: start.height + (end.height - start.height) * t)
    }
    for _ in 0..<14 {
      let middle = (low + high) / 2
      if isAllowed(at(middle)) { low = middle } else { high = middle }
    }
    return at(low)
  }
}
