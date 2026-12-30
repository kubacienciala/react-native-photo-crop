package com.margelo.nitro.photocrop

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

// The same rules as CropMath.swift, without Android classes.

internal data class Point(val x: Double, val y: Double) {
  operator fun plus(other: Point) = Point(x + other.x, y + other.y)
  operator fun minus(other: Point) = Point(x - other.x, y - other.y)
  operator fun times(scale: Double) = Point(x * scale, y * scale)
  operator fun div(scale: Double) = Point(x / scale, y / scale)

  /** Clockwise on screen, where y points down. */
  fun turned(angle: Double) = Point(x * cos(angle) - y * sin(angle), x * sin(angle) + y * cos(angle))
}

internal data class Size(val width: Double, val height: Double) {
  operator fun times(scale: Double) = Size(width * scale, height * scale)
  operator fun div(scale: Double) = Size(width / scale, height / scale)

  /** Size of the upright box around this size turned by an angle. */
  fun turnedBox(angle: Double): Size {
    val c = abs(cos(angle))
    val s = abs(sin(angle))
    return Size(width * c + height * s, width * s + height * c)
  }
}

internal data class Box(val left: Double, val top: Double, val right: Double, val bottom: Double) {
  val width get() = right - left
  val height get() = bottom - top
  val size get() = Size(width, height)
  val center get() = Point((left + right) / 2, (top + bottom) / 2)

  fun union(other: Box) = Box(min(left, other.left), min(top, other.top), max(right, other.right), max(bottom, other.bottom))
  fun contains(other: Box, slack: Double = 0.0) =
    other.left >= left - slack && other.top >= top - slack && other.right <= right + slack && other.bottom <= bottom + slack

  /** Part of the way to another box. */
  fun towards(end: Box, t: Double) = Box(
    left + (end.left - left) * t, top + (end.top - top) * t,
    right + (end.right - right) * t, bottom + (end.bottom - bottom) * t,
  )

  companion object {
    fun around(center: Point, size: Size) = Box(
      center.x - size.width / 2, center.y - size.height / 2, center.x + size.width / 2, center.y + size.height / 2,
    )
  }
}

/**
 * The part of the photo inside the crop, in photo pixels. When the photo is straightened by an angle,
 * this is a rectangle turned by the opposite angle around its center.
 */
internal data class CropRegion(val center: Point, val size: Size) {
  /** The upright box around the turned region. The region is inside the photo exactly when this box is. */
  fun box(angle: Double) = Box.around(center, size.turnedBox(angle))

  /** The nearest region of the same shape that shows only the photo. Shrinks only when it has to. */
  fun fitted(photo: Size, angle: Double): CropRegion {
    val box = size.turnedBox(angle)
    val scale = minOf(1.0, photo.width / box.width, photo.height / box.height)
    val half = box * (scale / 2)
    return CropRegion(
      Point(
        min(max(center.x, half.width), photo.width - half.width),
        min(max(center.y, half.height), photo.height - half.height),
      ),
      size * scale,
    )
  }

  /** This region after a photo of the given width is turned 90° counterclockwise. */
  fun turnedLeft(photoWidth: Double) = CropRegion(Point(center.y, photoWidth - center.x), Size(size.height, size.width))

  companion object {
    /** The largest region with the given width divided by height. 0 uses the shape of the photo. */
    fun largest(photo: Size, ratio: Double, angle: Double, center: Point? = null): CropRegion {
      val shape = if (ratio > 0) ratio else photo.width / photo.height
      val width = min(photo.width, photo.height * shape)
      return CropRegion(center ?: Point(photo.width / 2, photo.height / 2), Size(width, width / shape)).fitted(photo, angle)
    }
  }
}

internal data class CropEdges(val left: Boolean, val top: Boolean, val right: Boolean, val bottom: Boolean) {
  val sideways get() = left || right
  val upright get() = top || bottom
  val isEmpty get() = !sideways && !upright
}

internal object CropResize {
  /** The crop after dragging its edges, kept inside `limit`. A ratio above 0 is preserved. */
  fun resized(start: Box, edges: CropEdges, move: Point, limit: Box, ratio: Double, smallest: Double): Box {
    val free = Box(
      if (edges.left) max(limit.left, min(start.left + move.x, start.right - smallest)) else start.left,
      if (edges.top) max(limit.top, min(start.top + move.y, start.bottom - smallest)) else start.top,
      if (edges.right) min(limit.right, max(start.right + move.x, start.left + smallest)) else start.right,
      if (edges.bottom) min(limit.bottom, max(start.bottom + move.y, start.top + smallest)) else start.bottom,
    )
    if (ratio <= 0) return free

    // Keep the ratio, growing from the opposite side or corner.
    val wanted = when {
      edges.sideways && edges.upright -> max(free.width, free.height * ratio)
      edges.sideways -> free.width
      else -> free.height * ratio
    }
    val anchorX = if (edges.left) start.right else if (edges.right) start.left else start.center.x
    val anchorY = if (edges.top) start.bottom else if (edges.bottom) start.top else start.center.y
    val roomX = if (edges.left) anchorX - limit.left else if (edges.right) limit.right - anchorX
      else 2 * min(anchorX - limit.left, limit.right - anchorX)
    val roomY = if (edges.top) anchorY - limit.top else if (edges.bottom) limit.bottom - anchorY
      else 2 * min(anchorY - limit.top, limit.bottom - anchorY)
    val width = minOf(max(wanted, smallest * max(1.0, ratio)), roomX, roomY * ratio)
    val height = width / ratio
    val left = if (edges.left) anchorX - width else if (edges.right) anchorX else anchorX - width / 2
    val top = if (edges.top) anchorY - height else if (edges.bottom) anchorY else anchorY - height / 2
    return Box(left, top, left + width, top + height)
  }

  /** Moves from an allowed crop towards another one, as far as `isAllowed` lets it. */
  fun furthest(start: Box, end: Box, isAllowed: (Box) -> Boolean): Box {
    if (isAllowed(end)) return end
    var low = 0.0
    var high = 1.0
    repeat(14) {
      val middle = (low + high) / 2
      if (isAllowed(start.towards(end, middle))) low = middle else high = middle
    }
    return start.towards(end, low)
  }
}

/** Movement past a limit that gets harder the further it goes, and its inverse. */
internal object Rubber {
  fun stretch(over: Double, length: Double) = (1 - 1 / (over * 0.55 / length + 1)) * length
  fun relax(shown: Double, length: Double) = length / 0.55 * (1 / (1 - min(shown / length, 0.95)) - 1)
}
