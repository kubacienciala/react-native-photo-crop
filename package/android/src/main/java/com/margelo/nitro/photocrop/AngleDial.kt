package com.margelo.nitro.photocrop

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.View
import android.view.ViewConfiguration
import android.view.accessibility.AccessibilityNodeInfo
import android.widget.OverScroller
import kotlin.math.abs
import kotlin.math.roundToInt

/** A ruler for straightening the photo by up to 45° each way, with a tick felt at every degree. */
internal class AngleDial(context: Context) : View(context) {
  var onBegin: () -> Unit = {}
  /** Degrees, positive is clockwise. */
  var onChange: (Double) -> Unit = {}
  var onEnd: () -> Unit = {}

  var degrees = 0.0
    private set

  private val density = resources.displayMetrics.density
  private val spacing = 9.0 * density
  private val lines = Paint().apply { color = Color.WHITE }
  private val needle = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = ACCENT }
  private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
    textAlign = Paint.Align.CENTER
    textSize = 13 * resources.displayMetrics.scaledDensity
    typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
    fontFeatureSettings = "tnum"
  }
  private val scroller = OverScroller(context).apply { setFriction(ViewConfiguration.getScrollFriction() * 3) }
  private var velocity: VelocityTracker? = null
  /** Where the ruler would be without the snap at zero, in degrees. */
  private var raw = 0.0
  private var lastX = 0f
  private var isFlinging = false

  init {
    importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
    isFocusable = true
  }

  /** Moves the dial without reporting a change. */
  fun set(value: Double) {
    scroller.forceFinished(true)
    isFlinging = false
    raw = value
    degrees = value
    invalidate()
  }

  override fun onDraw(canvas: Canvas) {
    val middle = width / 2f
    for (degree in -LIMIT..LIMIT) {
      val x = (middle + (degree - degrees) * spacing).toFloat()
      if (x < 0 || x > width) continue
      val edge = minOf(1f, minOf(x, width - x) / (width * 0.3f))
      val isLong = degree % 5 == 0
      lines.alpha = (255 * edge * if (isLong) 0.9f else 0.45f).toInt()
      val top = (if (isLong) 32 else 36) * density
      canvas.drawRect(x - density / 2, top, x + density / 2, top + (if (isLong) 16 else 8) * density, lines)
      if (degree == 0) canvas.drawCircle(x, 26 * density, 2 * density, lines)
    }
    canvas.drawRoundRect(middle - density, 28 * density, middle + density, 52 * density, density, density, needle)
    val whole = degrees.roundToInt()
    text.color = if (whole == 0) 0x99FFFFFF.toInt() else ACCENT
    canvas.drawText("$whole°", middle, 17 * density, text)
  }

  @SuppressLint("ClickableViewAccessibility")
  override fun onTouchEvent(event: MotionEvent): Boolean {
    if (!isEnabled) return false
    when (event.actionMasked) {
      MotionEvent.ACTION_DOWN -> {
        parent.requestDisallowInterceptTouchEvent(true)
        scroller.forceFinished(true)
        isFlinging = false
        raw = degrees
        lastX = event.x
        velocity = VelocityTracker.obtain().apply { addMovement(event) }
        onBegin()
      }
      MotionEvent.ACTION_MOVE -> {
        velocity?.addMovement(event)
        move(raw - (event.x - lastX) / spacing)
        lastX = event.x
      }
      MotionEvent.ACTION_UP -> {
        val speed = velocity?.run { addMovement(event); computeCurrentVelocity(1000); xVelocity } ?: 0f
        release(if (abs(speed) < ViewConfiguration.get(context).scaledMinimumFlingVelocity) 0f else speed)
      }
      MotionEvent.ACTION_CANCEL -> release(0f)
    }
    return true
  }

  private fun release(speed: Float) {
    velocity?.recycle()
    velocity = null
    val limit = (LIMIT * spacing).toInt()
    val from = (raw * spacing).toInt()
    scroller.fling(from, 0, -speed.toInt(), 0, -limit, limit, 0, 0)
    // Zero is easy to hit.
    if (abs(scroller.finalX / spacing) < 1.2) {
      scroller.forceFinished(true)
      scroller.startScroll(from, 0, -from, 0, 200)
    }
    isFlinging = true
    postInvalidateOnAnimation()
  }

  override fun computeScroll() {
    if (!isFlinging) return
    if (scroller.computeScrollOffset()) {
      // Whole pixels are too coarse to end on, so nothing changes until the ruler really moves.
      if (abs(scroller.currX - raw * spacing) >= 1) move(scroller.currX / spacing)
      postInvalidateOnAnimation()
    } else {
      isFlinging = false
      onEnd()
    }
  }

  private fun move(to: Double) {
    raw = to.coerceIn(-LIMIT.toDouble(), LIMIT.toDouble())
    val value = if (abs(raw) < 0.35) 0.0 else raw
    if (value == degrees) return
    if (value.roundToInt() != degrees.roundToInt()) {
      performHapticFeedback(
        if (Build.VERSION.SDK_INT >= 34) HapticFeedbackConstants.SEGMENT_FREQUENT_TICK else HapticFeedbackConstants.CLOCK_TICK)
    }
    degrees = value
    invalidate()
    onChange(value)
  }

  // Accessibility: a slider that moves by one degree.

  override fun onInitializeAccessibilityNodeInfo(info: AccessibilityNodeInfo) {
    super.onInitializeAccessibilityNodeInfo(info)
    info.className = "android.widget.SeekBar"
    info.viewIdResourceName = "angle-dial"
    info.rangeInfo = AccessibilityNodeInfo.RangeInfo.obtain(
      AccessibilityNodeInfo.RangeInfo.RANGE_TYPE_INT, -LIMIT.toFloat(), LIMIT.toFloat(), degrees.toFloat())
    if (Build.VERSION.SDK_INT >= 30) info.stateDescription = "${degrees.roundToInt()}°"
    if (degrees < LIMIT) info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_FORWARD)
    if (degrees > -LIMIT) info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SCROLL_BACKWARD)
  }

  override fun performAccessibilityAction(action: Int, arguments: Bundle?): Boolean {
    val change = when (action) {
      AccessibilityNodeInfo.ACTION_SCROLL_FORWARD -> 1
      AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD -> -1
      else -> return super.performAccessibilityAction(action, arguments)
    }
    onBegin()
    set((degrees.roundToInt() + change).coerceIn(-LIMIT, LIMIT).toDouble())
    onChange(degrees)
    onEnd()
    return true
  }

  companion object {
    const val HEIGHT = 62
    const val LIMIT = 45
    private val ACCENT = 0xFFFFD60A.toInt()
  }
}
