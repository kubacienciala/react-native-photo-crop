import UIKit

/// The photo with a movable crop, and stickers lifted from it.
///
/// The crop is a fixed window over the photo. Panning and zooming move the photo under it, and dragging
/// a handle changes the window, which then grows back to fill the space.
///
/// To straighten, the scroll view turns under the upright window. Its bounds are the box around the
/// window seen from the photo, so its own limits keep empty corners out of the crop at any angle.
final class PhotoEditorView: UIView, UIScrollViewDelegate {
  var onSubjects: ((Int) -> Void)?
  var onStickerLift: ((UIImage) -> Void)?
  var onFailure: ((PhotoFailure) -> Void)?

  private let scrollView = UIScrollView()
  private let content = UIView()
  private let imageView = UIImageView()
  private let overlay = CropOverlay()
  private let dial = AngleDial()

  var straightenLabel: String? {
    get { dial.accessibilityLabel }
    set { dial.accessibilityLabel = newValue }
  }

  private var original: UIImage?
  private(set) var quarterTurns = 0
  private var aspect: CGFloat = 0
  private var angle: CGFloat = 0
  /// The region before straightening began, so that turning the dial back also undoes the zoom.
  private var straightenStart: CropRegion?
  private var isCropping = true
  private var subjects: [Subject]?
  private var searchID = 0

  private var dragStart: (crop: CGRect, edges: CropEdges)?
  private var settle: DispatchWorkItem?
  private var laidOutSize = CGSize.zero
  private weak var lifted: StickerView?
  private var lastTouch = CGPoint.zero

  private var photoSize: CGSize { imageView.image?.size ?? .zero }
  private var cropArea: CGRect {
    let area = bounds.insetBy(dx: 22, dy: 22)
    return isCropping ? area.inset(by: UIEdgeInsets(top: 0, left: 0, bottom: AngleDial.height - 8, right: 0)) : area
  }
  private var stickers: [StickerView] { content.subviews.compactMap { $0 as? StickerView } }

  override init(frame: CGRect) {
    super.init(frame: frame)
    clipsToBounds = true
    backgroundColor = .black
    scrollView.delegate = self
    scrollView.clipsToBounds = false
    scrollView.contentInsetAdjustmentBehavior = .never
    scrollView.showsVerticalScrollIndicator = false
    scrollView.showsHorizontalScrollIndicator = false
    scrollView.alwaysBounceVertical = true
    scrollView.alwaysBounceHorizontal = true
    scrollView.decelerationRate = .fast
    content.addSubview(imageView)
    scrollView.addSubview(content)
    addSubview(scrollView)
    addSubview(overlay)
    addSubview(dial)
    dial.onBegin = { [weak self] in self?.beginStraightening() }
    dial.onChange = { [weak self] in self?.straighten(degrees: $0) }
    dial.onEnd = { [weak self] in self?.endMoving() }
    overlay.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(onHandle)))
    let press = UILongPressGestureRecognizer(target: self, action: #selector(onPress))
    press.minimumPressDuration = 0.22
    imageView.isUserInteractionEnabled = true
    imageView.addGestureRecognizer(press)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  // MARK: - Input

  func show(_ image: UIImage) {
    original = image
    quarterTurns = 0
    subjects = nil
    searchID += 1
    setPhoto(image)
    setAngle(0, animated: false)
    showRegion(wholeRegion(), animated: false)
    if !isCropping { findSubjects() }
  }

  func setCropping(_ cropping: Bool) {
    guard cropping != isCropping else { return }
    let region = visibleRegion()
    isCropping = cropping
    scrollView.isScrollEnabled = cropping
    scrollView.pinchGestureRecognizer?.isEnabled = cropping
    stickers.forEach { $0.isUserInteractionEnabled = !cropping }
    UIView.animate(withDuration: 0.3) {
      self.overlay.isEditable = cropping
      self.overlay.setActive(false)
      self.dial.alpha = cropping ? 1 : 0
    }
    if original != nil { showRegion(region, animated: true) }
    if !cropping { findSubjects() }
  }

  func setAspect(_ value: CGFloat) {
    guard value != aspect else { return }
    aspect = value
    guard value > 0, original != nil else { return }
    showRegion(wholeRegion(around: visibleRegion().center), animated: true)
  }

  func setCircle(_ circle: Bool) {
    guard circle != overlay.isCircle else { return }
    UIView.animate(withDuration: 0.35, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
      self.overlay.isCircle = circle
    }
  }

  func reset() {
    guard let original else { return }
    stickers.forEach { $0.removeFromSuperview() }
    if quarterTurns != 0 {
      quarterTurns = 0
      subjects = nil
      searchID += 1
      setPhoto(original)
    }
    setAngle(0, animated: true)
    showRegion(wholeRegion(), animated: true)
    if !isCropping { findSubjects() }
  }

  func rotateLeft() {
    guard let image = imageView.image else { return }
    commitCrop(animated: false)
    let region = visibleRegion(), oldCrop = overlay.crop, width = photoSize.width
    guard let snapshot = resizableSnapshotView(from: oldCrop, afterScreenUpdates: false, withCapInsets: .zero) else { return }
    quarterTurns = (quarterTurns + 1) % 4
    if aspect > 0 { aspect = 1 / aspect }
    subjects = subjects?.map { $0.turnedLeft(inWidth: width) }
    let pieces = stickers
    setPhoto(image.turnedLeft(), keepingStickers: true)
    for sticker in pieces {
      sticker.center = CGPoint(x: sticker.center.y, y: width - sticker.center.x)
      sticker.transform = sticker.transform.concatenating(CGAffineTransform(rotationAngle: -.pi / 2))
    }
    showRegion(region.turnedLeft(inWidth: width), animated: false)

    let newCrop = overlay.crop
    snapshot.frame = oldCrop
    addSubview(snapshot)
    scrollView.alpha = 0
    overlay.alpha = 0
    UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0) {
      let scale = newCrop.width / oldCrop.height
      snapshot.center = newCrop.center
      snapshot.transform = CGAffineTransform(rotationAngle: -.pi / 2).scaledBy(x: scale, y: scale)
    } completion: { _ in
      self.scrollView.alpha = 1
      snapshot.removeFromSuperview()
      UIView.animate(withDuration: 0.18) { self.overlay.alpha = 1 }
    }
  }

  /// Lifts the largest subject in the crop.
  func liftLargest() {
    guard !isCropping, let subjects else { return }
    let region = visibleRegion().box(angle: angle)
    guard let subject = subjects.first(where: { $0.frame.intersects(region) }) else {
      onFailure?(PhotoFailure(code: "NO_SUBJECT", message: "Nothing in this photo stands out from the background."))
      return
    }
    lift(subject)
  }

  struct Edit {
    /// In photo widths, so that it can be drawn at any resolution.
    var region: CropRegion
    var angle: CGFloat
    var stickers: [(image: UIImage, center: CGPoint, size: CGSize, transform: CGAffineTransform)]
  }

  func currentEdit() -> Edit? {
    guard original != nil else { return nil }
    commitCrop(animated: false)
    let width = photoSize.width, region = visibleRegion()
    return Edit(
      region: CropRegion(
        center: CGPoint(x: region.center.x / width, y: region.center.y / width),
        size: CGSize(width: region.size.width / width, height: region.size.height / width)),
      angle: angle,
      stickers: stickers.map { sticker in
        (sticker.image, CGPoint(x: sticker.center.x / width, y: sticker.center.y / width),
         CGSize(width: sticker.bounds.width / width, height: sticker.bounds.height / width), sticker.transform)
      })
  }

  // MARK: - Layout

  override func layoutSubviews() {
    super.layoutSubviews()
    guard bounds.size != laidOutSize, bounds.width > 60, bounds.height > 60 else { return }
    let region = laidOutSize == .zero ? wholeRegion() : visibleRegion()
    laidOutSize = bounds.size
    overlay.frame = bounds
    dial.frame = CGRect(x: 0, y: bounds.height - AngleDial.height, width: bounds.width, height: AngleDial.height)
    showRegion(region, animated: false)
  }

  private func setPhoto(_ image: UIImage, keepingStickers: Bool = false) {
    if !keepingStickers { stickers.forEach { $0.removeFromSuperview() } }
    settle?.cancel()
    scrollView.minimumZoomScale = 1
    scrollView.maximumZoomScale = 1
    scrollView.zoomScale = 1
    imageView.image = image
    content.frame = CGRect(origin: .zero, size: image.size)
    imageView.frame = content.bounds
    scrollView.contentSize = image.size
  }

  /// Touches beside the photo or outside the turned scroll view still move the photo.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard bounds.contains(point), isUserInteractionEnabled, !isHidden else { return nil }
    if isCropping {
      if let hit = dial.hitTest(convert(point, to: dial), with: event) { return hit }
      if let hit = overlay.hitTest(convert(point, to: overlay), with: event) { return hit }
    }
    return content.hitTest(convert(point, to: content), with: event) ?? scrollView
  }

  /// The largest region with the current aspect ratio.
  private func wholeRegion(around center: CGPoint? = nil) -> CropRegion {
    CropRegion.largest(in: photoSize, ratio: aspect, angle: angle, around: center)
  }

  /// The part of the photo inside the crop.
  private func visibleRegion() -> CropRegion {
    region(in: overlay.crop).fitted(in: photoSize, angle: angle)
  }

  private func region(in crop: CGRect) -> CropRegion {
    let zoom = max(scrollView.zoomScale, 0.0001)
    return CropRegion(
      center: content.convert(crop.center, from: self), size: CGSize(width: crop.width / zoom, height: crop.height / zoom))
  }

  /// Puts a part of the photo in a window of the same shape.
  private func place(_ region: CropRegion, in crop: CGRect) {
    let zoom = crop.width / region.size.width, box = crop.size.turnedBox(angle)
    let smallest = max(box.width / photoSize.width, box.height / photoSize.height)
    scrollView.minimumZoomScale = min(smallest, zoom)
    scrollView.maximumZoomScale = max(smallest * 10, zoom)
    scrollView.transform = CGAffineTransform(rotationAngle: angle)
    scrollView.center = crop.center
    scrollView.zoomScale = zoom
    let offset = CGPoint(x: region.center.x * zoom - box.width / 2, y: region.center.y * zoom - box.height / 2)
    scrollView.bounds = CGRect(origin: offset, size: box)
    scrollView.contentOffset = offset
    overlay.crop = crop
  }

  /// Makes a part of the photo fill the space.
  private func showRegion(_ region: CropRegion, animated: Bool) {
    guard laidOutSize != .zero, region.size.width > 1, region.size.height > 1 else { return }
    settle?.cancel()
    settle = nil
    straightenStart = nil
    let area = cropArea
    let zoom = min(area.width / region.size.width, area.height / region.size.height)
    let size = CGSize(width: region.size.width * zoom, height: region.size.height * zoom)
    let crop = CGRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
    let apply = {
      self.place(region, in: crop)
      self.overlay.setActive(false)
    }
    guard animated else { return apply() }
    UIView.animate(
      withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0,
      options: [.allowUserInteraction, .beginFromCurrentState], animations: apply)
  }

  // MARK: - Straighten

  private func setAngle(_ radians: CGFloat, animated: Bool) {
    angle = radians
    dial.set(radians * 180 / .pi, animated: animated)
  }

  private func beginStraightening() {
    guard original != nil else { return }
    // A crop still waiting to settle would move under the finger.
    if settle != nil { commitCrop(animated: false) }
    if straightenStart == nil { straightenStart = visibleRegion() }
    beginMoving()
  }

  private func straighten(degrees: CGFloat) {
    guard original != nil, let straightenStart else { return }
    angle = degrees * .pi / 180
    place(straightenStart.fitted(in: photoSize, angle: angle), in: overlay.crop)
  }

  // MARK: - Crop

  @objc private func onHandle(_ gesture: UIPanGestureRecognizer) {
    switch gesture.state {
    case .began:
      settle?.cancel()
      let move = gesture.translation(in: self), point = gesture.location(in: self)
      dragStart = (overlay.crop, overlay.edges(at: CGPoint(x: point.x - move.x, y: point.y - move.y)))
      UIView.animate(withDuration: 0.15) { self.overlay.setActive(true) }
    case .changed:
      guard let dragStart else { return }
      drag(dragStart.crop, dragStart.edges, by: gesture.translation(in: self))
    case .ended, .cancelled, .failed:
      dragStart = nil
      // The photo can be moved in the new window before it settles.
      place(visibleRegion(), in: overlay.crop)
      settleSoon()
    default: break
    }
  }

  private func drag(_ start: CGRect, _ edges: CropEdges, by move: CGPoint) {
    let photo = CGRect(origin: .zero, size: photoSize).insetBy(dx: -0.5, dy: -0.5)
    let isInside = { (crop: CGRect) in photo.contains(self.region(in: crop).box(angle: self.angle)) }
    let target = CropResize.resized(start, edges, by: move, inside: cropArea.union(start), ratio: aspect)
    guard aspect == 0 else {
      overlay.crop = CropResize.furthest(from: start, to: target, isAllowed: isInside)
      return
    }
    // One side at a time, so that a corner slides along the edge of the photo.
    let sideways = CGRect(x: target.minX, y: start.minY, width: target.width, height: start.height)
    let wide = CropResize.furthest(from: start, to: sideways, isAllowed: isInside)
    let end = CGRect(x: wide.minX, y: target.minY, width: wide.width, height: target.height)
    overlay.crop = CropResize.furthest(from: wide, to: end, isAllowed: isInside)
  }

  private func settleSoon() {
    settle?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.settle = nil
      self?.commitCrop(animated: true)
    }
    settle = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
  }

  private func commitCrop(animated: Bool) {
    guard original != nil, laidOutSize != .zero else { return }
    showRegion(visibleRegion(), animated: animated)
  }

  func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }

  func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { straightenStart = nil; beginMoving() }
  func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { straightenStart = nil; beginMoving() }
  func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { endMoving() } }
  func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { endMoving() }
  func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { endMoving() }

  private func beginMoving() {
    settle?.cancel()
    settle = nil
    UIView.animate(withDuration: 0.15) { self.overlay.setActive(true) }
  }

  private func endMoving() {
    if !overlay.crop.isEmpty, !fills(overlay.crop) { settleSoon() }
    UIView.animate(withDuration: 0.3, delay: 0.2, options: .allowUserInteraction) { self.overlay.setActive(false) }
  }

  private func fills(_ crop: CGRect) -> Bool {
    abs(crop.width - cropArea.width) < 1 || abs(crop.height - cropArea.height) < 1
  }

  // MARK: - Stickers

  private func findSubjects() {
    guard let photo = original?.cgImage else { return }
    if let subjects {
      onSubjects?(subjects.count)
      return
    }
    searchID += 1
    let id = searchID
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result { try SubjectFinder.find(in: photo) }
      DispatchQueue.main.async {
        guard id == self.searchID else { return }
        switch result {
        case .success(var found):
          // The photo may have been turned before the search.
          var size = CGSize(width: photo.width, height: photo.height)
          for _ in 0..<self.quarterTurns {
            found = found.map { $0.turnedLeft(inWidth: size.width) }
            size = CGSize(width: size.height, height: size.width)
          }
          self.subjects = found
          self.onSubjects?(found.count)
        case .failure(let error):
          self.onFailure?(error as? PhotoFailure ?? PhotoFailure(code: "SUBJECT_SEARCH", message: error.localizedDescription))
        }
      }
    }
  }

  @objc private func onPress(_ gesture: UILongPressGestureRecognizer) {
    let point = gesture.location(in: content)
    switch gesture.state {
    case .began:
      guard !isCropping, let subject = subjects?.first(where: { $0.contains(point) }) else { return }
      lastTouch = point
      lift(subject)
    case .changed:
      // The same finger that lifted the sticker drags it.
      if let lifted {
        lifted.center = CGPoint(x: lifted.center.x + point.x - lastTouch.x, y: lifted.center.y + point.y - lastTouch.y)
      }
      lastTouch = point
    default: lifted = nil
    }
  }

  private func lift(_ subject: Subject) {
    let zoom = scrollView.zoomScale, outline = (5 / zoom).rounded(), id = searchID
    let haptic = UIImpactFeedbackGenerator(style: .medium)
    haptic.prepare()
    DispatchQueue.global(qos: .userInteractive).async {
      let image = StickerView.outlinedImage(subject.cutout, width: outline)
      DispatchQueue.main.async {
        guard id == self.searchID, !self.isCropping else { return }
        let sticker = StickerView(subject: subject, image: image, outline: outline)
        self.content.addSubview(sticker)
        self.lifted = sticker
        haptic.impactOccurred()
        sticker.animateLift(zoom: zoom)
        UIView.animate(withDuration: 0.2, animations: { self.imageView.alpha = 0.55 }) { _ in
          UIView.animate(withDuration: 0.5, delay: 0.25, options: .allowUserInteraction) { self.imageView.alpha = 1 }
        }
        self.onStickerLift?(image)
      }
    }
  }
}

private extension CGRect {
  var center: CGPoint { CGPoint(x: midX, y: midY) }
}
