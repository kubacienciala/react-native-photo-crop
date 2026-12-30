import UIKit

/// A ruler for straightening the photo by up to 45° each way, with a tick felt at every degree.
final class AngleDial: UIView, UIScrollViewDelegate {
  static let height: CGFloat = 62
  static let limit: CGFloat = 45

  var onBegin: (() -> Void)?
  /// Degrees, positive is clockwise.
  var onChange: ((CGFloat) -> Void)?
  var onEnd: (() -> Void)?

  private(set) var degrees: CGFloat = 0

  private let spacing: CGFloat = 9
  private let scrollView = UIScrollView()
  private let ruler = UIView()
  private let needle = UIView()
  private let label = UILabel()
  private let fade = CAGradientLayer()
  private let haptic = UISelectionFeedbackGenerator()

  override init(frame: CGRect) {
    super.init(frame: frame)
    scrollView.delegate = self
    scrollView.showsHorizontalScrollIndicator = false
    scrollView.contentInsetAdjustmentBehavior = .never
    scrollView.decelerationRate = .fast
    addSubview(scrollView)
    scrollView.addSubview(ruler)
    let limit = Int(Self.limit)
    for degree in -limit...limit {
      let isLong = degree % 5 == 0
      let tick = UIView(frame: CGRect(x: CGFloat(degree + limit) * spacing - 0.5, y: isLong ? 8 : 12, width: 1, height: isLong ? 16 : 8))
      tick.backgroundColor = UIColor.white.withAlphaComponent(isLong ? 0.9 : 0.45)
      ruler.addSubview(tick)
    }
    let zero = UIView(frame: CGRect(x: Self.limit * spacing - 2, y: 0, width: 4, height: 4))
    zero.backgroundColor = .white
    zero.layer.cornerRadius = 2
    ruler.addSubview(zero)

    needle.backgroundColor = .systemYellow
    needle.layer.cornerRadius = 1
    needle.isUserInteractionEnabled = false
    label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
    label.textAlignment = .center
    addSubview(needle)
    addSubview(label)

    fade.startPoint = CGPoint(x: 0, y: 0.5)
    fade.endPoint = CGPoint(x: 1, y: 0.5)
    fade.colors = [0, 1, 1, 0].map { UIColor.black.withAlphaComponent($0).cgColor }
    fade.locations = [0, 0.3, 0.7, 1]
    layer.mask = fade

    isAccessibilityElement = true
    accessibilityTraits = .adjustable
    accessibilityIdentifier = "angle-dial"
    showValue()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  /// Moves the dial without reporting a change.
  func set(_ value: CGFloat, animated: Bool) {
    degrees = value
    showValue()
    scrollView.setContentOffset(CGPoint(x: (value + Self.limit) * spacing - scrollView.contentInset.left, y: 0), animated: animated)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard fade.frame != bounds else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    fade.frame = bounds
    CATransaction.commit()
    let length = Self.limit * 2 * spacing
    scrollView.frame = bounds
    ruler.frame = CGRect(x: 0, y: 24, width: length, height: 32)
    scrollView.contentSize = CGSize(width: length, height: bounds.height)
    scrollView.contentInset = UIEdgeInsets(top: 0, left: bounds.midX, bottom: 0, right: bounds.midX)
    needle.frame = CGRect(x: bounds.midX - 1, y: 28, width: 2, height: 24)
    label.frame = CGRect(x: bounds.midX - 40, y: 4, width: 80, height: 18)
    set(degrees, animated: false)
  }

  private func showValue() {
    let whole = Int(degrees.rounded())
    label.text = "\(whole)°"
    label.textColor = whole == 0 ? UIColor.white.withAlphaComponent(0.6) : .systemYellow
    accessibilityValue = "\(whole)°"
  }

  // MARK: - Touch

  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
    haptic.prepare()
    onBegin?()
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    guard scrollView.isTracking || scrollView.isDecelerating else { return }
    var value = (scrollView.contentOffset.x + scrollView.contentInset.left) / spacing - Self.limit
    value = min(max(value, -Self.limit), Self.limit)
    // Zero is easy to hit.
    if abs(value) < 0.35 { value = 0 }
    guard value != degrees else { return }
    if Int(value.rounded()) != Int(degrees.rounded()) { haptic.selectionChanged() }
    degrees = value
    showValue()
    onChange?(value)
  }

  func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
    let value = (target.pointee.x + scrollView.contentInset.left) / spacing - Self.limit
    if abs(value) < 1.2 { target.pointee.x = Self.limit * spacing - scrollView.contentInset.left }
  }

  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { onEnd?() } }
  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { onEnd?() }

  // MARK: - VoiceOver

  override func accessibilityIncrement() { step(1) }
  override func accessibilityDecrement() { step(-1) }

  private func step(_ change: CGFloat) {
    onBegin?()
    set(min(max(degrees.rounded() + change, -Self.limit), Self.limit), animated: true)
    onChange?(degrees)
    onEnd?()
  }
}
