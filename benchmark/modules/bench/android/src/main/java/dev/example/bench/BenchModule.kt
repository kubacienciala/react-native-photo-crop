package dev.example.bench

import android.app.Activity
import android.app.Application
import android.os.Bundle
import expo.modules.kotlin.functions.Queues
import expo.modules.kotlin.modules.Module
import expo.modules.kotlin.modules.ModuleDefinition
import java.io.File
import kotlin.concurrent.thread

class BenchModule : Module() {
  @Volatile private var sampling = false
  @Volatile private var peak = 0L
  @Volatile private var shown: Activity? = null

  private fun rss(): Long = File("/proc/self/statm").readText().split(" ")[1].toLong() * 
    android.system.Os.sysconf(android.system.OsConstants._SC_PAGESIZE)
  private val dir get() = appContext.reactContext!!.getExternalFilesDir(null)!!

  override fun definition() = ModuleDefinition {
    Name("Bench")
    OnCreate {
      (appContext.reactContext!!.applicationContext as Application).registerActivityLifecycleCallbacks(
        object : Application.ActivityLifecycleCallbacks {
          override fun onActivityResumed(a: Activity) { shown = a }
          override fun onActivityPaused(a: Activity) { if (shown == a) shown = null }
          override fun onActivityCreated(a: Activity, b: Bundle?) {}
          override fun onActivityStarted(a: Activity) {}
          override fun onActivityStopped(a: Activity) {}
          override fun onActivitySaveInstanceState(a: Activity, b: Bundle) {}
          override fun onActivityDestroyed(a: Activity) {}
        })
    }
    Function("dir") { dir.path }
    Function("write") { line: String -> File(dir, "results.txt").appendText(line + "\n") }
    Function("memory") { rss() / 1048576.0 }
    Function("start") {
      System.gc()
      peak = rss()
      sampling = true
      thread { while (sampling) { peak = maxOf(peak, rss()); Thread.sleep(2) } }
      Unit
    }
    Function("stop") { sampling = false; peak / 1048576.0 }
    AsyncFunction("isOpen") {
      // The blocking view is clickable while uCrop still loads the photo.
      val a = shown
      if (a?.javaClass?.simpleName != "UCropActivity") false else {
        val f = Class.forName("com.yalantis.ucrop.UCropActivity").getDeclaredField("mBlockingView").apply { isAccessible = true }
        (f.get(a) as? android.view.View)?.isClickable == false
      }
    }.runOnQueue(Queues.MAIN)
    AsyncFunction("tapDone") {
      val a = shown ?: return@AsyncFunction 0.0
      val now = System.currentTimeMillis().toDouble()
      Class.forName("com.yalantis.ucrop.UCropActivity").getDeclaredMethod("cropAndSaveImage").apply { isAccessible = true }.invoke(a)
      now
    }.runOnQueue(Queues.MAIN)
    AsyncFunction("sleep") { ms: Int -> Thread.sleep(ms.toLong()) }
    Function("now") { System.currentTimeMillis().toDouble() }
    Function("keep") { path: String, name: String ->
      val from = File(path.removePrefix("file://"))
      from.copyTo(File(dir, name), overwrite = true)
      listOf(from.lastModified().toDouble(), from.length().toDouble())
    }
  }
}
