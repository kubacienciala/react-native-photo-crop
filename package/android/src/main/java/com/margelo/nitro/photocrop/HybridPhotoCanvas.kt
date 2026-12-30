package com.margelo.nitro.photocrop

import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.annotation.Keep
import com.facebook.proguard.annotations.DoNotStrip
import com.facebook.react.uimanager.ThemedReactContext
import com.margelo.nitro.core.Promise
import java.io.File
import java.util.concurrent.Executors

@Keep
@DoNotStrip
class HybridPhotoCanvas(private val context: ThemedReactContext) : HybridPhotoCanvasSpec() {
  private val editor = PhotoEditorView(context)
  override val view: View get() = editor

  override var source = ""
    set(value) {
      if (value == field) return
      field = value
      load()
    }
  override var mode = PhotoMode.CROP
    set(value) {
      modeChanged = modeChanged || value != field
      field = value
    }
  override var cropRatio = 0.0
    set(value) {
      ratioChanged = ratioChanged || value != field
      field = value
    }
  override var cropShape = CropShape.RECTANGLE
    set(value) {
      ratioChanged = ratioChanged || value != field
      field = value
    }
  override var straightenLabel = ""
    set(value) {
      field = value
      editor.setStraightenLabel(value)
    }
  override var onReady: ((PhotoFile) -> Unit)? = null
  override var onSubjects: ((Double) -> Unit)? = null
  override var onStickerLift: ((PhotoFile) -> Unit)? = null
  override var onError: ((PhotoError) -> Unit)? = null

  private var file: File? = null
  private var loadId = 0
  private var ratioChanged = false
  private var modeChanged = false

  override fun afterUpdate() {
    // Only on a change, because rotating turns the ratio inside the editor.
    if (ratioChanged) {
      editor.setCircle(cropShape == CropShape.CIRCLE)
      editor.setAspect(if (cropShape == CropShape.CIRCLE) 1.0 else cropRatio)
    }
    if (modeChanged) {
      editor.setCropping(mode == PhotoMode.CROP)
      if (mode == PhotoMode.STICKER) noStickers()
    }
    ratioChanged = false
    modeChanged = false
  }

  override fun rotate() { main.post { editor.rotateLeft() } }
  override fun reset() { main.post { editor.reset() } }
  override fun liftSubject() { main.post { noStickers() } }

  override fun save(options: SaveOptions?): Promise<PhotoFile> {
    val promise = Promise<PhotoFile>()
    main.post {
      val photo = file
      val edit = editor.currentEdit()
      if (photo == null || edit == null) {
        promise.reject(PhotoFailure("NO_PHOTO", "There is no photo to save yet."))
        return@post
      }
      worker.execute {
        try {
          val format = options?.format ?: PhotoFormat.JPEG
          if (format == PhotoFormat.HEIC) throw PhotoFailure("UNSUPPORTED_FORMAT", "Android cannot write HEIC. Use jpeg or png.")
          val image = PhotoRenderer.render(photo, edit, options?.maxSize)
          val saved = PhotoFiles.write(context, image, format, options?.quality ?: 0.92)
          val result = PhotoFile(Uri.fromFile(saved).toString(), image.width.toDouble(), image.height.toDouble())
          image.recycle()
          promise.resolve(result)
        } catch (error: Throwable) {
          promise.reject(error)
        }
      }
    }
    return promise
  }

  override fun onDropView() {
    // A photo still loading has nowhere to go.
    loadId += 1
  }

  private fun noStickers() {
    onError?.invoke(PhotoError("UNSUPPORTED", "Stickers are available only on iOS."))
  }

  private fun load() {
    loadId += 1
    val id = loadId
    val source = source
    loader.execute {
      val result = runCatching { PhotoFiles.open(context, source).let { it to PhotoFiles.load(it, 2400) } }
      main.post {
        if (id != loadId) return@post
        result.onSuccess { (opened, photo) ->
          file = opened
          editor.show(photo.bitmap)
          onReady?.invoke(PhotoFile(source, photo.width.toDouble(), photo.height.toDouble()))
        }.onFailure {
          onError?.invoke(PhotoError((it as? PhotoFailure)?.code ?: "LOAD", (it as? PhotoFailure)?.reason ?: it.toString()))
        }
      }
    }
  }

  private companion object {
    val main = Handler(Looper.getMainLooper())
    /** One at a time, because full photos take a lot of memory. */
    val worker = Executors.newSingleThreadExecutor()
    /** Apart from saving, so that a slow download blocks nothing. */
    val loader = Executors.newCachedThreadPool()
  }
}
