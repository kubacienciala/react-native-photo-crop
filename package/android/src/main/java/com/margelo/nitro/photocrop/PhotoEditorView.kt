package com.margelo.nitro.photocrop

import android.animation.Animator
import android.animation.AnimatorListenerAdapter
import android.animation.TimeInterpolator
import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.ViewConfiguration
import android.view.ViewGroup
import android.widget.OverScroller
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/** What the user made. Lengths are in photo widths, so that it can be drawn at any resolution. */
internal data class Edit(val region: CropRegion, val angle: Double, val quarterTurns: Int)

/**
 * The photo with a movable crop.
 *
 * The crop is a fixed window over the photo. Panning and zooming move the photo under it, and dragging a
 * handle changes the window, which then grows back to fill the space. To straighten, the photo turns
 * under the upright window, and the box around the window seen from the photo keeps empty corners out.
 */
internal class PhotoEditorView(context: Context) : ViewGroup(context) {
  private val density = resources.displayMetrics.density
  private val dial = AngleDial(context)

  private var original: Bitmap? = null
  private var photo: Bitmap? = null
  private var quarterTurns = 0
  private var aspect = 0.0
  private var angle = 0.0
  private var isCropping = true

  /** The window, in view pixels. */
  private var crop = Box(0.0, 0.0, 0.0, 0.0)
  /** The point of the photo in the middle of the window. */
  private var center = Point(0.0, 0.0)
  /** View pixels per photo pixel. */
  private var zoom = 1.0

  /** The region before straightening began, so that turning the dial back also undoes the zoom. */
  private var straightenStart: CropRegion? = null

  private val photoSize get() = photo?.let { Size(it.width.toDouble(), it.height.toDouble()) } ?: Size(0.0, 0.0)
  private val cropArea: Box
    get() {
      val margin = 22.0 * density
      return Box(margin, margin, width - margin, height - margin - if (isCropping) (AngleDial.HEIGHT - 8) * density else 0f)
    }

  init {
    setWillNotDraw(false)
    setBackgroundColor(Color.BLACK)
    addView(dial)
    dial.onBegin = ::beginStraightening
    dial.onChange = ::straighten
    dial.onEnd = ::endMoving
  }

  // Input

  fun show(bitmap: Bitmap) {
    stopMoving()
    original = bitmap
    photo = bitmap
    quarterTurns = 0
    setAngle(0.0)
    showRegion(wholeRegion(), animated = false)
  }

  fun setCropping(cropping: Boolean) {
    if (cropping == isCropping) return
    stopMoving()
    val region = visibleRegion()
    isCropping = cropping
    dial.isEnabled = cropping
    dial.animate().alpha(if (cropping) 1f else 0f).setDuration(300).start()
    editing.to(if (cropping) 1f else 0f, 300)
    active.to(0f, 300)
    showRegion(region, animated = true)
  }

  fun setAspect(value: Double) {
    if (value == aspect) return
    aspect = value
    if (value <= 0 || photo == null) return
    stopMoving()
    showRegion(wholeRegion(visibleRegion().center), animated = true)
  }

  fun setStraightenLabel(label: String) {
    dial.contentDescription = label
  }

  fun setCircle(isCircle: Boolean) = circle.to(if (isCircle) 1f else 0f, 350)

  fun reset() {
    if (original == null) return
    stopMoving()
    if (quarterTurns != 0) {
      quarterTurns = 0
      photo = original
      setAngle(0.0)
      showRegion(wholeRegion(), animated = false)
      return
    }
    val from = angle
    setAngle(0.0)
    showRegion(wholeRegion(), animated = true, fromAngle = from)
  }

  fun rotateLeft() {
    val before = photo ?: return
    stopMoving()
    showRegion(visibleRegion(), animated = false)
    val region = visibleRegion()
    val oldCrop = crop
    quarterTurns = (quarterTurns + 1) % 4
    if (aspect > 0) aspect = 1 / aspect
    photo = if (quarterTurns == 0) original else
      Bitmap.createBitmap(before, 0, 0, before.width, before.height, Matrix().apply { setRotate(-90f) }, false)
    showRegion(region.turnedLeft(before.width.toDouble()), animated = false)
    spinFrom = oldCrop
    spin.jump(0f)
    frame.jump(0f)
    spin.to(1f, 420) {
      spinFrom = null
      frame.to(1f, 180)
    }
  }

  fun currentEdit(): Edit? {
    val width = photo?.width?.toDouble() ?: return null
    stopMoving()
    showRegion(visibleRegion(), animated = false)
    val region = visibleRegion()
    return Edit(CropRegion(region.center / width, region.size / width), angle, quarterTurns)
  }

  // Layout

  override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
    setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec), MeasureSpec.getSize(heightMeasureSpec))
  }

  override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
    val dialHeight = (AngleDial.HEIGHT * density).toInt()
    dial.measure(
      MeasureSpec.makeMeasureSpec(r - l, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(dialHeight, MeasureSpec.EXACTLY))
    dial.layout(0, b - t - dialHeight, r - l, b - t)
  }

  override fun onSizeChanged(w: Int, h: Int, oldW: Int, oldH: Int) {
    super.onSizeChanged(w, h, oldW, oldH)
    if (photo == null) return
    stopMoving()
    showRegion(if (crop.width < 1) wholeRegion() else visibleRegion(), animated = false)
  }

  override fun onDetachedFromWindow() {
    super.onDetachedFromWindow()
    stopMoving()
  }

  /** The largest region with the current aspect ratio. */
  private fun wholeRegion(around: Point? = null) = CropRegion.largest(photoSize, aspect, angle, around)

  /** The part of the photo inside the crop. */
  private fun visibleRegion() = regionIn(crop).fitted(photoSize, angle)

  private fun regionIn(window: Box) =
    CropRegion(center + (window.center - crop.center).turned(-angle) / zoom, window.size / zoom)

  /** Puts a part of the photo in a window of the same shape. */
  private fun place(region: CropRegion, window: Box) {
    crop = window
    center = region.center
    zoom = window.width / region.size.width
    invalidate()
  }

  /** Makes a part of the photo fill the space. */
  private fun showRegion(region: CropRegion, animated: Boolean, fromAngle: Double = angle) {
    val area = cropArea
    if (photo == null || area.width < 20 || area.height < 20 || region.size.width < 1 || region.size.height < 1) return
    removeCallbacks(settle)
    straightenStart = null
    val fill = min(area.width / region.size.width, area.height / region.size.height)
    val window = Box.around(area.center, region.size * fill)
    updateGestureExclusion(window)
    if (!animated || crop.width < 1) {
      place(region, window)
      active.jump(0f)
      return
    }
    active.to(0f, 300)
    animateTo(region, window, fromAngle)
  }

  /** Android's back gesture starts at the sides, where the handles and the dial are. */
  private fun updateGestureExclusion(window: Box) {
    if (Build.VERSION.SDK_INT < 29) return
    val reach = (REACH * density).toInt()
    val middle = window.center.y.toInt()
    systemGestureExclusionRects = if (!isCropping) emptyList() else
      listOf(window.top.toInt(), middle, window.bottom.toInt()).map { Rect(0, it - reach, width, it + reach) } + Rect(0, dial.top + reach, width, height)
  }

  // Animation

  private inner class Fade(var value: Float) {
    private var animator: ValueAnimator? = null

    fun jump(to: Float) {
      animator?.cancel()
      value = to
      invalidate()
    }

    fun to(target: Float, duration: Long, delay: Long = 0, then: () -> Unit = {}) {
      animator?.cancel()
      animator = ValueAnimator.ofFloat(value, target).apply {
        this.duration = duration
        startDelay = delay
        addUpdateListener {
          value = it.animatedValue as Float
          invalidate()
        }
        addListener(object : AnimatorListenerAdapter() {
          private var cancelled = false
          override fun onAnimationCancel(animation: Animator) { cancelled = true }
          override fun onAnimationEnd(animation: Animator) { if (!cancelled) then() }
        })
        start()
      }
    }

    fun finish() = animator?.end()
  }

  /** While the crop changes, the surroundings show through and the grid appears. */
  private val active = Fade(0f)
  private val editing = Fade(1f)
  private val circle = Fade(0f)
  /** Border and handles, hidden during a quarter turn. */
  private val frame = Fade(1f)
  private val spin = Fade(1f)
  private var spinFrom: Box? = null

  private val spring = TimeInterpolator { t -> if (t >= 1f) 1f else 1 - (1 + 9 * t) * exp(-9 * t) }
  private var motion: ValueAnimator? = null

  private fun animateTo(region: CropRegion, window: Box, fromAngle: Double) {
    motion?.cancel()
    val startCrop = crop
    val startCenter = center
    val startZoom = zoom
    val endZoom = window.width / region.size.width
    val endAngle = angle
    val photo = photoSize
    // Coming back from beyond the edge, the empty part has to stay visible until it is gone.
    val startsInside = Box(0.0, 0.0, photo.width, photo.height)
      .contains(CropRegion(center, crop.size / zoom).box(fromAngle), slack = 1.0)
    motion = ValueAnimator.ofFloat(0f, 1f).apply {
      duration = 450
      interpolator = spring
      addUpdateListener {
        val t = (it.animatedValue as Float).toDouble()
        if (t >= 1) {
          angle = endAngle
          place(region, window)
          return@addUpdateListener
        }
        angle = fromAngle + (endAngle - fromAngle) * t
        val box = startCrop.towards(window, t)
        val between = CropRegion(
          startCenter + (region.center - startCenter) * t, box.size / (startZoom * (endZoom / startZoom).pow(t)))
        place(if (startsInside) between.fitted(photo, angle) else between, box)
      }
      start()
    }
  }

  /** Ends everything that moves by itself, so that the state can be read or changed. */
  private fun stopMoving() {
    motion?.end()
    motion = null
    spin.finish()
    scroller.forceFinished(true)
    isFlinging = false
    removeCallbacks(settle)
  }

  // Straighten

  private fun setAngle(radians: Double) {
    angle = radians
    dial.set(Math.toDegrees(radians))
  }

  private fun beginStraightening() {
    if (photo == null) return
    val start = straightenStart
    stopMoving()
    // A crop still waiting to settle would move under the finger.
    if (start == null) {
      if (!isSettled(crop)) showRegion(visibleRegion(), animated = false)
      straightenStart = visibleRegion()
    }
    active.to(1f, 150)
  }

  private fun straighten(degrees: Double) {
    val start = straightenStart ?: return
    angle = Math.toRadians(degrees)
    place(start.fitted(photoSize, angle), crop)
  }

  // Touch

  private val scroller = OverScroller(context).apply { setFriction(ViewConfiguration.getScrollFriction() * 2.5f) }
  private var isFlinging = false
  private var velocity: VelocityTracker? = null

  private class Drag(val crop: Box, val edges: CropEdges, val start: Point)
  private var drag: Drag? = null

  /** Center and zoom without the resistance beyond their limits. */
  private var freeCenter = Point(0.0, 0.0)
  private var freeZoom = 1.0
  private var focus = Point(0.0, 0.0)
  private var span = 0.0

  private val smallestZoom: Double
    get() {
      val box = crop.size.turnedBox(angle)
      return max(box.width / photoSize.width, box.height / photoSize.height)
    }

  override fun onInterceptTouchEvent(event: MotionEvent) = false

  @SuppressLint("ClickableViewAccessibility")
  override fun onTouchEvent(event: MotionEvent): Boolean {
    if (photo == null || !isCropping) return false
    when (event.actionMasked) {
      MotionEvent.ACTION_DOWN -> {
        parent?.requestDisallowInterceptTouchEvent(true)
        stopMoving()
        val point = Point(event.x.toDouble(), event.y.toDouble())
        val edges = edgesAt(point)
        if (!edges.isEmpty) drag = Drag(crop, edges, point) else beginMoving(event)
        active.to(1f, 150)
      }
      MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_POINTER_UP -> {
        val current = drag
        if (current == null) {
          trackFingers(event)
        } else if (event.actionMasked == MotionEvent.ACTION_POINTER_DOWN && isNear(crop, current.crop)) {
          // The first finger of a pinch landed on a handle.
          center = regionIn(current.crop).center
          crop = current.crop
          drag = null
          beginMoving(event)
        }
      }
      MotionEvent.ACTION_MOVE -> {
        velocity?.addMovement(event)
        val current = drag
        if (current != null) {
          resize(current, Point(event.getX(0).toDouble(), event.getY(0).toDouble()) - current.start)
        } else {
          move(event)
        }
      }
      MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
        if (drag != null) {
          drag = null
          // The photo can be moved in the new window before it settles.
          place(visibleRegion(), crop)
          endMoving()
        } else {
          velocity?.addMovement(event)
          release(event.actionMasked == MotionEvent.ACTION_UP)
        }
        velocity?.recycle()
        velocity = null
      }
    }
    return true
  }

  private fun edgesAt(point: Point): CropEdges {
    val reach = REACH * density.toDouble()
    val near = Box(crop.left - reach, crop.top - reach, crop.right + reach, crop.bottom + reach)
    if (point.x < near.left || point.x > near.right || point.y < near.top || point.y > near.bottom) {
      return CropEdges(left = false, top = false, right = false, bottom = false)
    }
    val left = abs(point.x - crop.left) < reach
    val top = abs(point.y - crop.top) < reach
    return CropEdges(left, top, !left && abs(point.x - crop.right) < reach, !top && abs(point.y - crop.bottom) < reach)
  }

  private fun resize(drag: Drag, move: Point) {
    val whole = Box(0.0, 0.0, photoSize.width, photoSize.height)
    val isInside = { window: Box -> whole.contains(regionIn(window).box(angle), slack = 0.5) }
    val target = CropResize.resized(drag.crop, drag.edges, move, cropArea.union(drag.crop), aspect, 64.0 * density)
    val window = if (aspect > 0) {
      CropResize.furthest(drag.crop, target, isInside)
    } else {
      // One side at a time, so that a corner slides along the edge of the photo.
      val sideways = Box(target.left, drag.crop.top, target.right, drag.crop.bottom)
      val wide = CropResize.furthest(drag.crop, sideways, isInside)
      CropResize.furthest(wide, Box(wide.left, target.top, wide.right, target.bottom), isInside)
    }
    // The photo stays where it is.
    center = regionIn(window).center
    crop = window
    invalidate()
  }

  private fun isNear(one: Box, other: Box) =
    maxOf(abs(one.left - other.left), abs(one.top - other.top)) < 12 * density &&
      maxOf(abs(one.right - other.right), abs(one.bottom - other.bottom)) < 12 * density

  private fun beginMoving(event: MotionEvent) {
    straightenStart = null
    velocity = VelocityTracker.obtain().apply { addMovement(event) }
    freeZoom = zoom
    freeCenter = center
    trackFingers(event)
  }

  /** The middle of the fingers and their mean distance from it. */
  private fun trackFingers(event: MotionEvent) {
    val lifted = if (event.actionMasked == MotionEvent.ACTION_POINTER_UP) event.actionIndex else -1
    val fingers = (0 until event.pointerCount).filter { it != lifted }
    focus = Point(fingers.sumOf { event.getX(it).toDouble() }, fingers.sumOf { event.getY(it).toDouble() }) / fingers.size.toDouble()
    span = fingers.sumOf { hypot(event.getX(it) - focus.x, event.getY(it) - focus.y) } / fingers.size
  }

  private fun move(event: MotionEvent) {
    val oldFocus = focus
    val oldSpan = span
    trackFingers(event)
    val under = freeCenter + (oldFocus - crop.center).turned(-angle) / zoom
    if (oldSpan > 1 && span > 1) freeZoom *= span / oldSpan
    val smallest = smallestZoom
    val largest = max(smallest * 10, 1.0)
    zoom = when {
      freeZoom < smallest -> smallest * (freeZoom / smallest).pow(0.4)
      freeZoom > largest -> largest * (freeZoom / largest).pow(0.25)
      else -> freeZoom
    }
    freeCenter = under - (focus - crop.center).turned(-angle) / zoom
    val box = crop.size.turnedBox(angle)
    center = Point(
      resisted(freeCenter.x, photoSize.width, box.width), resisted(freeCenter.y, photoSize.height, box.height))
    invalidate()
  }

  private fun resisted(value: Double, photo: Double, window: Double): Double {
    val half = min(window / zoom, photo) / 2
    return when {
      value < half -> half - Rubber.stretch((half - value) * zoom, window) / zoom
      value > photo - half -> photo - half + Rubber.stretch((value - photo + half) * zoom, window) / zoom
      else -> value
    }
  }

  private fun release(canFling: Boolean) {
    val smallest = smallestZoom
    val allowed = zoom.coerceIn(smallest, max(smallest * 10, 1.0))
    val target = CropRegion(center, crop.size / allowed).fitted(photoSize, angle)
    val isOutside = hypot(target.center.x - center.x, target.center.y - center.y) * zoom > 1
    if (allowed != zoom || isOutside) {
      animateTo(target, crop, angle)
      return endMoving()
    }
    val speed = velocity?.run { computeCurrentVelocity(1000); Point(xVelocity.toDouble(), yVelocity.toDouble()) } ?: Point(0.0, 0.0)
    if (!canFling || hypot(speed.x, speed.y) < ViewConfiguration.get(context).scaledMinimumFlingVelocity) return endMoving()

    // Along the sides of the photo, where its limits are.
    val along = speed.turned(-angle)
    val half = crop.size.turnedBox(angle) / 2.0
    val far = photoSize * zoom
    fun range(half: Double, far: Double) = ceil(half).toInt().let { it to max(it, floor(far - half).toInt()) }
    val (left, right) = range(half.width, far.width)
    val (top, bottom) = range(half.height, far.height)
    val over = (30 * density).toInt()
    scroller.fling(
      (center.x * zoom).toInt(), (center.y * zoom).toInt(), -along.x.toInt(), -along.y.toInt(),
      left, right, top, bottom, if (right > left) over else 0, if (bottom > top) over else 0)
    isFlinging = true
    postInvalidateOnAnimation()
  }

  override fun computeScroll() {
    if (!isFlinging) return
    if (scroller.computeScrollOffset()) {
      center = Point(scroller.currX / zoom, scroller.currY / zoom)
      postInvalidateOnAnimation()
    } else {
      isFlinging = false
      place(visibleRegion(), crop)
      endMoving()
    }
  }

  private val settle = Runnable { showRegion(visibleRegion(), animated = true) }

  private fun endMoving() {
    removeCallbacks(settle)
    if (!isSettled(crop)) postDelayed(settle, 450)
    active.to(0f, 300, delay = 200)
  }

  /** Whether the window is as large as it can be, in the middle. */
  private fun isSettled(window: Box): Boolean {
    val area = cropArea
    val isLarge = abs(window.width - area.width) < 2 || abs(window.height - area.height) < 2
    return isLarge && abs(window.center.x - area.center.x) < 2 && abs(window.center.y - area.center.y) < 2
  }

  // Drawing

  private val photoPaint = Paint(Paint.FILTER_BITMAP_FLAG)
  private val shadePaint = Paint(Paint.ANTI_ALIAS_FLAG)
  private val linePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE; style = Paint.Style.STROKE }
  private val cornerPaint = Paint().apply { color = Color.WHITE }
  private val hole = Path()
  private val window = RectF()

  override fun onDraw(canvas: Canvas) {
    val photo = photo ?: return
    if (crop.width < 1) return
    window.set(crop.left.toFloat(), crop.top.toFloat(), crop.right.toFloat(), crop.bottom.toFloat())
    val radius = min(window.width(), window.height()) / 2 * circle.value
    val from = spinFrom
    canvas.save()
    // React Native does not clip views to their bounds.
    canvas.clipRect(0, 0, width, height)
    if (from != null) {
      // The turned photo starts where it was before the turn.
      val t = spring.getInterpolation(spin.value)
      val start = from.center
      val end = crop.center
      val scale = (from.height / crop.width).toFloat()
      canvas.translate((start.x + (end.x - start.x) * t).toFloat(), (start.y + (end.y - start.y) * t).toFloat())
      canvas.rotate(90 * (1 - t))
      canvas.scale(scale + (1 - scale) * t, scale + (1 - scale) * t)
      canvas.translate(-end.x.toFloat(), -end.y.toFloat())
      hole.rewind()
      hole.addRoundRect(window, radius, radius, Path.Direction.CW)
      canvas.clipPath(hole)
    }
    canvas.translate(window.centerX(), window.centerY())
    canvas.rotate(Math.toDegrees(angle).toFloat())
    canvas.scale(zoom.toFloat(), zoom.toFloat())
    canvas.translate(-center.x.toFloat(), -center.y.toFloat())
    canvas.drawBitmap(photo, 0f, 0f, photoPaint)
    canvas.restore()
    if (from == null) drawFrame(canvas, radius)
  }

  private fun drawFrame(canvas: Canvas, radius: Float) {
    val visible = editing.value * frame.value
    hole.rewind()
    hole.fillType = Path.FillType.EVEN_ODD
    hole.addRect(0f, 0f, width.toFloat(), height.toFloat(), Path.Direction.CW)
    hole.addRoundRect(window, radius, radius, Path.Direction.CW)
    shadePaint.color = Color.BLACK
    shadePaint.alpha = (255 * (1 - visible * (0.18f + 0.32f * active.value))).toInt()
    canvas.drawPath(hole, shadePaint)
    hole.fillType = Path.FillType.WINDING
    if (visible <= 0) return

    linePaint.strokeWidth = max(1f, density / 2)
    linePaint.alpha = (128 * active.value * visible).toInt()
    if (linePaint.alpha > 0) {
      // In a circle, the lines stop at its edge.
      val short = radius * (1 - sqrt(8f) / 3)
      for (part in 1..2) {
        val x = window.left + window.width() * part / 3
        val y = window.top + window.height() * part / 3
        canvas.drawLine(x, window.top + short, x, window.bottom - short, linePaint)
        canvas.drawLine(window.left + short, y, window.right - short, y, linePaint)
      }
    }
    linePaint.strokeWidth = density
    linePaint.alpha = (230 * visible).toInt()
    canvas.drawRoundRect(window, radius, radius, linePaint)

    cornerPaint.alpha = (255 * visible).toInt()
    val thick = 3 * density
    val long = 22 * density
    for (right in listOf(false, true)) for (bottom in listOf(false, true)) {
      val x = if (right) window.right + thick else window.left - thick
      val y = if (bottom) window.bottom + thick else window.top - thick
      val inX = if (right) -1 else 1
      val inY = if (bottom) -1 else 1
      fun bar(width: Float, height: Float) = canvas.drawRect(
        min(x, x + inX * width), min(y, y + inY * height), max(x, x + inX * width), max(y, y + inY * height), cornerPaint)
      bar(long, thick)
      bar(thick, long)
    }
  }

  private companion object {
    /** How close to the border a touch has to be, in dp. */
    const val REACH = 26
  }
}
