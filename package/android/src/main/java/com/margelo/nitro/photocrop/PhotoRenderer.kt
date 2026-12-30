package com.margelo.nitro.photocrop

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import java.io.File
import java.io.IOException
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round

internal object PhotoRenderer {
  /** Draws the edit at full resolution, in the colors of the photo. */
  fun render(file: File, edit: Edit, maxSize: Double?): Bitmap = try {
    // Only JPEG, because Android turns some other formats by itself.
    if (PhotoFiles.isJpeg(file)) renderJpeg(file, edit, maxSize) else renderWhole(file, edit, maxSize)
  } catch (_: OutOfMemoryError) {
    throw PhotoFailure("MEMORY", "The photo is too large to edit.")
  }

  private fun renderWhole(file: File, edit: Edit, maxSize: Double?): Bitmap {
    val photo = PhotoFiles.load(file, Int.MAX_VALUE).bitmap
    return draw(Plan(photo.width, photo.height, Matrix(), edit, maxSize), photo, Rect(0, 0, photo.width, photo.height))
  }

  /** Reads only the part inside the crop, so a small crop of a huge photo needs little memory. */
  private fun renderJpeg(file: File, edit: Edit, maxSize: Double?): Bitmap {
    val header = PhotoFiles.bounds(file)
    val whole = Rect(0, 0, header.outWidth, header.outHeight)
    val plan = Plan(whole.width(), whole.height(), PhotoFiles.upright(file, whole.width(), whole.height()), edit, maxSize)
    val options = BitmapFactory.Options().apply { inSampleSize = plan.sample }
    val needed = plan.needed()
    val part = try {
      @Suppress("DEPRECATION")
      val decoder = BitmapRegionDecoder.newInstance(file.path, false)
      try { decoder?.decodeRegion(needed, options) } finally { decoder?.recycle() }
    } catch (_: IOException) {
      null
    } catch (_: IllegalArgumentException) {
      null
    }
    if (part != null) return draw(plan, part, needed)
    val all = BitmapFactory.decodeFile(file.path, options)
      ?: throw PhotoFailure("UNREADABLE_PHOTO", "Cannot decode ${file.name}.")
    return draw(plan, all, whole)
  }

  /** Where every pixel of the file goes. */
  private class Plan(val width: Int, val height: Int, upright: Matrix, edit: Edit, maxSize: Double?) {
    val outWidth: Int
    val outHeight: Int
    val sample: Int
    /** Without straightening and shrinking, pixels are copied and stay as sharp as they were. */
    val isExact: Boolean
    val toOutput = Matrix(upright)

    init {
      repeat(edit.quarterTurns) {
        val now = RectF(0f, 0f, width.toFloat(), height.toFloat()).also { toOutput.mapRect(it) }
        toOutput.postConcat(Matrix().apply { setValues(floatArrayOf(0f, 1f, 0f, -1f, 0f, now.width(), 0f, 0f, 1f)) })
      }
      val shown = RectF(0f, 0f, width.toFloat(), height.toFloat()).also { toOutput.mapRect(it) }
      val full = Size(shown.width().toDouble(), shown.height().toDouble())
      val size = edit.region.size * full.width
      var center = edit.region.center * full.width
      val whole = Size(round(size.width).coerceIn(1.0, full.width), round(size.height).coerceIn(1.0, full.height))
      val scale: Double
      if (maxSize != null && maxSize >= 1 && max(whole.width, whole.height) > maxSize) {
        scale = maxSize / max(size.width, size.height)
        outWidth = max(1, round(size.width * scale).toInt())
        outHeight = max(1, round(size.height * scale).toInt())
        isExact = false
      } else {
        scale = 1.0
        outWidth = whole.width.toInt()
        outHeight = whole.height.toInt()
        isExact = edit.angle == 0.0
        if (isExact) {
          center = Point(
            round(center.x - whole.width / 2).coerceIn(0.0, full.width - whole.width) + whole.width / 2,
            round(center.y - whole.height / 2).coerceIn(0.0, full.height - whole.height) + whole.height / 2,
          )
        }
      }
      var step = 1
      while (scale * step * 2 <= 1) step *= 2
      sample = step
      toOutput.postTranslate(-center.x.toFloat(), -center.y.toFloat())
      toOutput.postRotate(Math.toDegrees(edit.angle).toFloat())
      toOutput.postScale(scale.toFloat(), scale.toFloat())
      toOutput.postTranslate(outWidth / 2f, outHeight / 2f)
    }

    /** The part of the file that ends up in the output, with a few pixels around for smooth edges. */
    fun needed(): Rect {
      val box = RectF(0f, 0f, outWidth.toFloat(), outHeight.toFloat())
      Matrix().also { toOutput.invert(it) }.mapRect(box)
      val extra = if (isExact) 0 else 2 * sample
      // Rounding first, so that a tiny error does not add a row of pixels.
      fun down(value: Float) = floor(value + 0.01).toInt()
      fun up(value: Float) = ceil(value - 0.01).toInt()
      return Rect(
        max(0, down(box.left) - extra), max(0, down(box.top) - extra),
        min(width, up(box.right) + extra), min(height, up(box.bottom) + extra))
    }
  }

  private fun draw(plan: Plan, part: Bitmap, place: Rect): Bitmap {
    val output = blank(plan.outWidth, plan.outHeight, part)
    val matrix = Matrix()
    matrix.setScale(place.width() / part.width.toFloat(), place.height() / part.height.toFloat())
    matrix.postTranslate(place.left.toFloat(), place.top.toFloat())
    matrix.postConcat(plan.toOutput)
    Canvas(output).drawBitmap(part, matrix, if (plan.isExact) Paint() else Paint(Paint.FILTER_BITMAP_FLAG))
    part.recycle()
    return output
  }

  private fun blank(width: Int, height: Int, like: Bitmap): Bitmap {
    val space = if (Build.VERSION.SDK_INT >= 26) like.colorSpace else null
    val bitmap = if (Build.VERSION.SDK_INT >= 26 && space != null) {
      try {
        Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888, false, space)
      } catch (_: IllegalArgumentException) {
        // A color profile that Android cannot draw in.
        Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
      }
    } else {
      Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    }
    bitmap.eraseColor(Color.BLACK)
    bitmap.setHasAlpha(false)
    return bitmap
  }
}
