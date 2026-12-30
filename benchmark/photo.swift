// A photo-like test picture: random detail at every scale, as in nature, plus sharp edges. Same on every run.
import CoreGraphics
import Foundation
import ImageIO
let a = CommandLine.arguments, w = Int(a[1])!, h = Int(a[2])!
var s: UInt64 = 7
func r() -> UInt8 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return UInt8(truncatingIfNeeded: s >> 24) }
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.interpolationQuality = .high
var n = 4
while n <= w {
  let m = max(1, n * h / w); var d = [UInt8](repeating: 255, count: n * m * 4)
  for i in 0..<(n * m) { let g = Int(r()); for k in 0..<3 { d[i * 4 + k] = n <= 32 ? r() : UInt8(max(0, min(255, g + Int(r()) / 4 - 32))) } }
  let im = d.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: n, height: m, bitsPerComponent: 8, bytesPerRow: n * 4, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()! }
  c.setAlpha(n == 4 ? 1 : n > 1000 ? 0.05 : n > 200 ? 0.12 : 0.25); c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h)); n *= 2
}
c.setAlpha(1)
for i in 0..<120 {
  c.setStrokeColor(red: CGFloat(r()) / 255, green: CGFloat(r()) / 255, blue: CGFloat(r()) / 255, alpha: 1); c.setLineWidth(CGFloat(1 + i % 7) * CGFloat(w) / 4032)
  let p = { CGPoint(x: Double(r()) / 255 * Double(w), y: Double(r()) / 255 * Double(h)) }
  c.move(to: p()); c.addLine(to: p()); c.strokePath()
}
let o = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3]) as CFURL, "public.jpeg" as CFString, 1, nil)!
CGImageDestinationAddImage(o, c.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary); print(CGImageDestinationFinalize(o))
