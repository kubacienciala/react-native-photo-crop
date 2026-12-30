import UIKit

/// The dimmed surroundings, border, corner handles and grid. Takes touches only near the border.
final class CropOverlay: UIView {
  /// Only the inner edge of this very thick border shows, so the hole can move, grow and turn into a
  /// circle in one animation.
  private let shade = UIView()
  private let shadeWidth: CGFloat = 3000
  private let border = UIView()
  private let corners = (0..<8).map { _ in UIView() }
  private let grid = (0..<4).map { _ in UIView() }
  var isEditable = true

  /// Set inside an animation block to animate.
  var crop: CGRect = .zero { didSet { arrange() } }
  var isCircle = false { didSet { arrange() } }

  override init(frame: CGRect) {
    super.init(frame: frame)
    shade.layer.borderColor = UIColor.black.cgColor
    shade.layer.borderWidth = shadeWidth
    border.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
    border.layer.borderWidth = 1
    corners.forEach { $0.backgroundColor = .white }
    grid.forEach { $0.backgroundColor = UIColor.white.withAlphaComponent(0.5); $0.alpha = 0 }
    ([shade] + grid + [border] + corners).forEach {
      $0.isUserInteractionEnabled = false
      addSubview($0)
    }
    setActive(false)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  /// While the crop changes, the surroundings show through and the grid appears.
  func setActive(_ active: Bool) {
    shade.alpha = !isEditable ? 1 : active ? 0.5 : 0.82
    grid.forEach { $0.alpha = active && isEditable ? 1 : 0 }
    ([border] + corners).forEach { $0.alpha = isEditable ? 1 : 0 }
  }

  func edges(at point: CGPoint) -> CropEdges {
    let reach: CGFloat = 26
    guard isEditable, crop.insetBy(dx: -reach, dy: -reach).contains(point) else { return [] }
    var edges: CropEdges = []
    if abs(point.x - crop.minX) < reach { edges.insert(.left) } else if abs(point.x - crop.maxX) < reach { edges.insert(.right) }
    if abs(point.y - crop.minY) < reach { edges.insert(.top) } else if abs(point.y - crop.maxY) < reach { edges.insert(.bottom) }
    return edges
  }

  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    !edges(at: point).isEmpty
  }

  private func arrange() {
    let c = crop, radius = isCircle ? min(c.width, c.height) / 2 : 0
    shade.frame = c.insetBy(dx: -shadeWidth, dy: -shadeWidth)
    shade.layer.cornerRadius = shadeWidth + radius
    border.frame = c
    border.layer.cornerRadius = radius
    for i in 0..<2 {
      let part = CGFloat(i + 1) / 3
      // In a circle, the lines stop at its edge.
      let short = isCircle ? radius * (1 - sqrt(8) / 3) : 0
      grid[i].frame = CGRect(x: c.minX + c.width * part, y: c.minY + short, width: 0.5, height: max(0, c.height - short * 2))
      grid[i + 2].frame = CGRect(x: c.minX + short, y: c.minY + c.height * part, width: max(0, c.width - short * 2), height: 0.5)
    }
    let thick: CGFloat = 3, long: CGFloat = 22
    for (i, corner) in [
      CGPoint(x: c.minX, y: c.minY), CGPoint(x: c.maxX, y: c.minY),
      CGPoint(x: c.minX, y: c.maxY), CGPoint(x: c.maxX, y: c.maxY),
    ].enumerated() {
      let isRight = i % 2 == 1, isBottom = i > 1
      let x = isRight ? corner.x : corner.x - thick, y = isBottom ? corner.y : corner.y - thick
      corners[i * 2].frame = CGRect(x: isRight ? corner.x - long + thick : x, y: y, width: long, height: thick)
      corners[i * 2 + 1].frame = CGRect(x: x, y: isBottom ? corner.y - long + thick : y, width: thick, height: long)
    }
  }
}
