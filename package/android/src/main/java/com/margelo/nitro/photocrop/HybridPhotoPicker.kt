package com.margelo.nitro.photocrop

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.annotation.Keep
import com.facebook.proguard.annotations.DoNotStrip
import com.facebook.react.bridge.ActivityEventListener
import com.margelo.nitro.NitroModules
import com.margelo.nitro.core.Promise
import kotlin.concurrent.thread

@Keep
@DoNotStrip
class HybridPhotoPicker : HybridPhotoPickerSpec() {
  @Volatile private var isOpen = false

  override fun pick(): Promise<PhotoFile?> {
    val promise = Promise<PhotoFile?>()
    val context = NitroModules.applicationContext
    val activity = context?.currentActivity
    if (context == null || activity == null) {
      promise.reject(PhotoFailure("NO_SCREEN", "There is no screen to show the picker on."))
      return promise
    }
    if (isOpen) {
      promise.reject(PhotoFailure("BUSY", "The photo picker is already open."))
      return promise
    }
    isOpen = true
    val contract = PickVisualMedia()
    val listener = object : ActivityEventListener {
      override fun onNewIntent(intent: Intent) {}

      override fun onActivityResult(activity: Activity, requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST) return
        context.removeActivityEventListener(this)
        isOpen = false
        val picked: Uri? = contract.parseResult(resultCode, data)
        if (picked == null) {
          promise.resolve(null)
          return
        }
        // Access to the picked photo can end with the screen, so it is copied.
        thread {
          try {
            val file = PhotoFiles.open(context, picked.toString())
            val photo = PhotoFiles.load(file, 64)
            promise.resolve(PhotoFile(Uri.fromFile(file).toString(), photo.width.toDouble(), photo.height.toDouble()))
          } catch (error: Throwable) {
            promise.reject(error)
          }
        }
      }
    }
    context.addActivityEventListener(listener)
    activity.runOnUiThread {
      try {
        val request = PickVisualMediaRequest(PickVisualMedia.ImageOnly)
        @Suppress("DEPRECATION")
        activity.startActivityForResult(contract.createIntent(activity, request), REQUEST)
      } catch (error: Throwable) {
        context.removeActivityEventListener(listener)
        isOpen = false
        promise.reject(error)
      }
    }
    return promise
  }

  private companion object {
    const val REQUEST = 7201
  }
}
