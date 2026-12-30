import UIKit

/// A lifted subject with a white outline. Drag, pinch and rotate it.
final class StickerView: UIView, UIGestureRecognizerDelegate {
  let image: UIImage
  private let plain = UIImageView()
  private let outlined = UIImageView()

  /// `outline` is in photo pixels, like the frame of the subject.
  init(subject: Subject, image: UIImage, outline: CGFloat) {
    self.image = image
    super.init(frame: subject.frame.insetBy(dx: -outline, dy: -outline))
    outlined.image = image
    outlined.frame = bounds
    outlined.alpha = 0
    plain.image = subject.cutout
    plain.frame = bounds.insetBy(dx: outline, dy: outline)
    addSubview(outlined)
    addSubview(plain)
    layer.shadowColor = UIColor.black.cgColor
    layer.shadowOpacity = 0

    let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan))
    let pinch = UIPinchGestureRecognizer(target: self, action: #selector(onPinch))
    let rotation = UIRotationGestureRecognizer(target: self, action: #selector(onRotate))
    for gesture in [pan, pinch, rotation] {
      gesture.delegate = self
      addGestureRecognizer(gesture)
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  /// White silhouette drawn around the cutout. Slow for large subjects: call it off the main thread.
  static func outlinedImage(_ cutout: UIImage, width: CGFloat) -> UIImage {
    let size = CGSize(width: cutout.size.width + width * 2, height: cutout.size.height + width * 2)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let white = UIGraphicsImageRenderer(size: cutout.size, format: format).image { renderer in
      cutout.draw(at: .zero)
      UIColor.white.setFill()
      renderer.fill(CGRect(origin: .zero, size: cutout.size), blendMode: .sourceIn)
    }
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      for step in 0..<36 {
        let angle = CGFloat(step) / 36 * 2 * .pi
        white.draw(at: CGPoint(x: width + cos(angle) * width * 0.92, y: width + sin(angle) * width * 0.92))
      }
      cutout.draw(at: CGPoint(x: width, y: width))
    }
  }

  /// Light runs along the outline, then the subject comes off the photo.
  func animateLift(zoom: CGFloat) {
    let shine = CAGradientLayer()
    shine.frame = bounds
    shine.colors = [0, 0.95, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
    shine.startPoint = CGPoint(x: 0, y: 0)
    shine.endPoint = CGPoint(x: 1, y: 1)
    shine.locations = [1, 1.2, 1.4]
    let shape = CALayer()
    shape.contents = image.cgImage
    shape.frame = bounds
    shine.mask = shape
    layer.addSublayer(shine)
    let sweep = CABasicAnimation(keyPath: "locations")
    sweep.fromValue = [-0.4, -0.2, 0]
    sweep.toValue = [1, 1.2, 1.4]
    sweep.duration = 0.65
    sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    CATransaction.begin()
    CATransaction.setCompletionBlock { shine.removeFromSuperlayer() }
    shine.add(sweep, forKey: "sweep")
    CATransaction.commit()

    layer.shadowRadius = 14 / zoom
    layer.shadowOffset = CGSize(width: 0, height: 10 / zoom)
    UIView.animate(withDuration: 0.25, delay: 0.12) { self.outlined.alpha = 1 }

    // A short tilt towards the viewer makes it look peeled off.
    var tilt = CATransform3DIdentity
    tilt.m34 = -1 / (900 / zoom)
    tilt = CATransform3DRotate(tilt, 0.38, 1, -0.6, 0)
    tilt = CATransform3DScale(tilt, 1.1, 1.1, 1)
    UIView.animate(withDuration: 0.24, delay: 0.1, options: [.curveEaseOut, .allowUserInteraction]) {
      self.layer.shadowOpacity = 0.4
      self.outlined.layer.transform = tilt
      self.plain.layer.transform = tilt
    } completion: { _ in
      UIView.animate(
        withDuration: 0.65, delay: 0, usingSpringWithDamping: 0.52, initialSpringVelocity: 0,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        self.outlined.layer.transform = CATransform3DIdentity
        self.plain.layer.transform = CATransform3DIdentity
      }
    }
  }

  @objc private func onPan(_ gesture: UIPanGestureRecognizer) {
    guard let superview else { return }
    if gesture.state == .began { superview.bringSubviewToFront(self) }
    let move = gesture.translation(in: superview)
    center = CGPoint(x: center.x + move.x, y: center.y + move.y)
    gesture.setTranslation(.zero, in: superview)
  }

  @objc private func onPinch(_ gesture: UIPinchGestureRecognizer) {
    transform = transform.scaledBy(x: gesture.scale, y: gesture.scale)
    gesture.scale = 1
  }

  @objc private func onRotate(_ gesture: UIRotationGestureRecognizer) {
    transform = transform.rotated(by: gesture.rotation)
    gesture.rotation = 0
  }

  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
  ) -> Bool {
    other.view === self
  }
}
