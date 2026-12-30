package com.margelo.nitro.photocrop

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID
import kotlin.math.max
import kotlin.math.roundToInt

internal class PhotoFailure(val code: String, val reason: String) : Exception("$code: $reason") {
  // Without the class name, which means nothing in JavaScript.
  override fun toString() = "$code: $reason"
}

/** A decoded photo, upright, with the size of the whole photo. */
internal class LoadedPhoto(val bitmap: Bitmap, val width: Int, val height: Int)

internal object PhotoFiles {
  /** A local file for a URI, a path or the name of a bundled image. Blocks while it downloads. */
  fun open(context: Context, source: String): File {
    val uri = Uri.parse(source)
    if (uri.scheme == "file") return File(uri.path.orEmpty())
    if (source.startsWith("/")) return File(source)
    if (uri.scheme == "https" || uri.scheme == "http") return download(context, source)
    if (uri.scheme == "content") {
      val type = context.contentResolver.getType(uri)?.substringAfter('/')?.takeIf { it.all(Char::isLetterOrDigit) }
      return copy(context, context.contentResolver.openInputStream(uri), type ?: "img")
    }
    if (uri.scheme == null) {
      for (kind in listOf("drawable", "raw")) {
        val id = context.resources.getIdentifier(source, kind, context.packageName)
        if (id != 0) return copy(context, context.resources.openRawResource(id), "img")
      }
    }
    throw PhotoFailure("INVALID_SOURCE", "`source` must be a file://, content:// or https:// URI.")
  }

  private fun download(context: Context, source: String): File {
    try {
      val connection = URL(source).openConnection() as HttpURLConnection
      connection.connectTimeout = 30_000
      connection.readTimeout = 30_000
      try {
        if (connection.responseCode == 200) return copy(context, connection.inputStream, "img")
      } finally {
        connection.disconnect()
      }
    } catch (error: IOException) {
      throw PhotoFailure("DOWNLOAD", error.message ?: "Cannot download the photo.")
    }
    throw PhotoFailure("DOWNLOAD", "Cannot download the photo.")
  }

  private fun copy(context: Context, input: InputStream?, ext: String): File {
    val file = temporary(context, ext)
    input?.use { from -> file.outputStream().use { from.copyTo(it) } }
      ?: throw PhotoFailure("UNREADABLE_PHOTO", "Cannot open the photo.")
    return file
  }

  fun temporary(context: Context, ext: String) = File(context.cacheDir, "photo-crop-${UUID.randomUUID()}.$ext")

  fun isJpeg(file: File) = bounds(file).outMimeType == "image/jpeg"

  fun bounds(file: File) = BitmapFactory.Options().apply {
    inJustDecodeBounds = true
    BitmapFactory.decodeFile(file.path, this)
  }

  /** Decodes a photo with its orientation applied, not larger than needed. */
  fun load(file: File, maxPixels: Int): LoadedPhoto {
    val unreadable = PhotoFailure("UNREADABLE_PHOTO", "Cannot read a photo from ${file.name}.")
    if (Build.VERSION.SDK_INT >= 28) {
      var width = 0
      var height = 0
      val bitmap = try {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
          width = info.size.width
          height = info.size.height
          val scale = maxPixels.toDouble() / max(width, height)
          if (scale < 1) decoder.setTargetSize(max(1, (width * scale).roundToInt()), max(1, (height * scale).roundToInt()))
          decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
      } catch (_: java.io.IOException) {
        throw unreadable
      }
      return LoadedPhoto(bitmap, width, height)
    }
    val header = bounds(file)
    if (header.outWidth < 1) throw unreadable
    var sample = 1
    while (max(header.outWidth, header.outHeight) / (sample * 2) >= maxPixels) sample *= 2
    val raw = BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample }) ?: throw unreadable
    val upright = upright(file, raw.width, raw.height)
    val size = RectF(0f, 0f, raw.width.toFloat(), raw.height.toFloat()).also { upright.mapRect(it) }
    val scale = minOf(1f, maxPixels / max(size.width(), size.height()))
    upright.postScale(scale, scale)
    val bitmap = Bitmap.createBitmap(
      max(1, (size.width() * scale).roundToInt()), max(1, (size.height() * scale).roundToInt()), Bitmap.Config.ARGB_8888)
    Canvas(bitmap).drawBitmap(raw, upright, Paint(Paint.FILTER_BITMAP_FLAG))
    val isSideways = (size.width() > size.height()) != (header.outWidth > header.outHeight)
    return LoadedPhoto(
      bitmap, if (isSideways) header.outHeight else header.outWidth, if (isSideways) header.outWidth else header.outHeight)
  }

  /** Turns pixels as stored in the file into the photo as displayed. */
  fun upright(file: File, width: Int, height: Int): Matrix {
    val orientation = try {
      ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)
    } catch (_: java.io.IOException) {
      1
    }
    val matrix = Matrix()
    // x and y of the displayed photo, made from x and y of the file.
    val (a, b, c, d) = when (orientation) {
      2 -> listOf(-1f, 0f, 0f, 1f)
      3 -> listOf(-1f, 0f, 0f, -1f)
      4 -> listOf(1f, 0f, 0f, -1f)
      5 -> listOf(0f, 1f, 1f, 0f)
      6 -> listOf(0f, -1f, 1f, 0f)
      7 -> listOf(0f, -1f, -1f, 0f)
      8 -> listOf(0f, 1f, -1f, 0f)
      else -> listOf(1f, 0f, 0f, 1f)
    }
    matrix.setValues(floatArrayOf(a, b, 0f, c, d, 0f, 0f, 0f, 1f))
    return matrix.movedToOrigin(width, height)
  }

  /** Writes only pixels and their color profile. Location and other metadata of the photo are left out. */
  fun write(context: Context, bitmap: Bitmap, format: PhotoFormat, quality: Double): File {
    val file = temporary(context, if (format == PhotoFormat.PNG) "png" else "jpg")
    val type = if (format == PhotoFormat.PNG) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
    val isWritten = try {
      file.outputStream().use { bitmap.compress(type, (quality.coerceIn(0.0, 1.0) * 100).roundToInt(), it) }
    } catch (_: java.io.IOException) {
      false
    }
    if (!isWritten) {
      file.delete()
      throw PhotoFailure("WRITE", "Cannot write the photo. Is there free space?")
    }
    return file
  }
}

/** Shifts a turned or mirrored picture back to the top left corner. */
internal fun Matrix.movedToOrigin(width: Int, height: Int): Matrix {
  val box = RectF(0f, 0f, width.toFloat(), height.toFloat())
  mapRect(box)
  postTranslate(-box.left, -box.top)
  return this
}
