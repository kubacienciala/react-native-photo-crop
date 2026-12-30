// quality <photo> <result>: PSNR against the same crop cut straight from the photo.
import CoreGraphics
import Foundation
import ImageIO
let a = CommandLine.arguments
func load(_ p: String) -> (px: [UInt8], w: Int, h: Int) {
  let i = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil)!, 0, nil)!
  var d = [UInt8](repeating: 0, count: i.width * i.height * 4)
  d.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
  return (d, i.width, i.height)
}
let p = load(a[1]), side = min(p.w, p.h)
for f in a[2...] {
  let r = load(f); var best = (-1.0, 0, 0)
  let s = Double(side) / Double(r.w)
  func psnr(_ dx: Int, _ dy: Int, _ step: Int) -> Double {
    var e = 0.0, n = 0.0
    for y in stride(from: 32 / Int(s) + 1, to: r.h - 32 / Int(s) - 1, by: step) { for x in stride(from: 32 / Int(s) + 1, to: r.w - 32 / Int(s) - 1, by: step) {
      let x0 = Int(Double(x) * s), x1 = max(x0 + 1, Int(Double(x + 1) * s)), y0 = Int(Double(y) * s), y1 = max(y0 + 1, Int(Double(y + 1) * s))
      var m = (0.0, 0.0, 0.0)
      for v in y0..<y1 { for u in x0..<x1 { let i = ((v + dy) * p.w + u + dx + (p.w - side) / 2) * 4; m.0 += Double(p.px[i]); m.1 += Double(p.px[i + 1]); m.2 += Double(p.px[i + 2]) } }
      let c = Double((x1 - x0) * (y1 - y0)), j = (y * r.w + x) * 4
      for q in [m.0 / c - Double(r.px[j]), m.1 / c - Double(r.px[j + 1]), m.2 / c - Double(r.px[j + 2])] { e += q * q; n += 1 }
    } }
    return 10 * log10(255 * 255 * n / e)
  }
  for dx in -30...30 { for dy in -30...30 { let v = psnr(dx, dy, s > 1 ? 16 : 61); if v > best.0 { best = (v, dx, dy) } } }
  best.0 = psnr(best.1, best.2, s > 1 ? 1 : 3)
  print((f as NSString).lastPathComponent, r.w, r.h, String(format: "PSNR %.2f dB", best.0), "shift", best.1, best.2)
}
