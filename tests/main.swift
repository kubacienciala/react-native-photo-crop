// Checks the crop geometry with random photos, angles and drags. Run with `npm test`.
import CoreGraphics

struct Random: RandomNumberGenerator {
  var state: UInt64 = 42
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

var random = Random()
var checks = 0, failures = 0

func check(_ isRight: Bool, _ name: String) {
  checks += 1
  if !isRight {
    failures += 1
    if failures <= 10 { print("FAILED:", name) }
  }
}
func any(_ range: ClosedRange<CGFloat>) -> CGFloat { .random(in: range, using: &random) }
func isInside(_ box: CGRect, _ photo: CGSize) -> Bool {
  box.minX > -0.001 && box.minY > -0.001 && box.maxX < photo.width + 0.001 && box.maxY < photo.height + 0.001
}

let allEdges: [CropEdges] = [.left, .right, .top, .bottom, [.left, .top], [.right, .top], [.left, .bottom], [.right, .bottom]]

for _ in 0..<200_000 {
  let photo = CGSize(width: any(50...6000), height: any(50...6000)), angle = any(-0.785...0.785)
  let ratio = Bool.random(using: &random) ? 0 : any(0.3...3)
  let center = CGPoint(x: any(0...photo.width), y: any(0...photo.height))

  let whole = CropRegion.largest(in: photo, ratio: ratio, angle: angle, around: center)
  check(isInside(whole.box(angle: angle), photo), "the largest region has no empty corners")
  check(abs(whole.size.width / whole.size.height - (ratio > 0 ? ratio : photo.width / photo.height)) < 0.001, "the largest region keeps the ratio")

  let size = CGSize(width: any(10...8000), height: any(10...8000))
  let fitted = CropRegion(center: center, size: size).fitted(in: photo, angle: angle)
  check(isInside(fitted.box(angle: angle), photo), "a fitted region has no empty corners")
  check(abs(fitted.size.width / size.width - fitted.size.height / size.height) < 0.001, "fitting keeps the shape")
  let again = fitted.fitted(in: photo, angle: angle)
  check(abs(again.center.x - fitted.center.x) < 0.001 && abs(again.size.width - fitted.size.width) < 0.001, "fitting twice changes nothing")

  let turned = fitted.turnedLeft(inWidth: photo.width).turnedLeft(inWidth: photo.height)
    .turnedLeft(inWidth: photo.width).turnedLeft(inWidth: photo.height)
  check(abs(turned.center.x - fitted.center.x) < 0.001 && abs(turned.center.y - fitted.center.y) < 0.001, "four turns change nothing")

  let limit = CGRect(x: 22, y: 22, width: any(250...900), height: any(250...900))
  let shape = ratio > 0 ? ratio : 1
  let width = min(limit.width, limit.height * shape) * any(0.8...1), height = width / shape
  let start = CGRect(x: limit.midX - width / 2, y: limit.midY - height / 2, width: width, height: height)
  let edges = allEdges.randomElement(using: &random)!
  let move = CGPoint(x: any(-1000...1000), y: any(-1000...1000))
  let end = CropResize.resized(start, edges, by: move, inside: limit, ratio: ratio)
  check(limit.insetBy(dx: -0.001, dy: -0.001).contains(end), "a dragged crop stays on screen")
  check(end.width > 60 && end.height > 60, "a dragged crop stays large enough to grab")
  if ratio > 0 { check(abs(end.width / end.height - ratio) < 0.001, "dragging keeps the ratio") }
  if edges == .left { check(abs(end.maxX - start.maxX) < 0.001, "the opposite side stays") }
}

print("\(checks) checks, \(failures) failed")
if failures > 0 { fatalError() }
