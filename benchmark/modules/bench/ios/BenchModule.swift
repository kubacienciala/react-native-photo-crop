import ExpoModulesCore
import UIKit

private var isSampling = false
private var peak: UInt64 = 0

private func footprint() -> UInt64 {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
  let result = withUnsafeMutablePointer(to: &info) {
    $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
    }
  }
  return result == KERN_SUCCESS ? info.phys_footprint : 0
}

private func top() -> UIViewController? {
  var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
  while let next = top?.presentedViewController { top = next }
  return top
}

private func doneButton(_ view: UIView) -> UIButton? {
  if let button = view as? UIButton, button.title(for: .normal) == "BENCHDONE", !button.isHidden { return button }
  for child in view.subviews { if let found = doneButton(child) { return found } }
  return nil
}

public final class BenchModule: Module {
  public func definition() -> ModuleDefinition {
    Name("Bench")
    Function("dir") { NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0] }
    Function("write") { (line: String) in
      let url = URL(fileURLWithPath: NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]).appendingPathComponent("results.txt")
      let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
      try (old + line + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
    Function("memory") { Double(footprint()) / 1_048_576 }
    Function("start") {
      peak = footprint()
      isSampling = true
      Thread.detachNewThread {
        while isSampling { peak = max(peak, footprint()); usleep(2000) }
      }
    }
    Function("stop") { () -> Double in
      isSampling = false
      return Double(peak) / 1_048_576
    }
    // Resolves to the time of the tap once the cropper is open, or 0.
    AsyncFunction("isOpen") { () -> Bool in
      guard let view = top()?.view, let button = doneButton(view) else { return false }
      return button.window != nil && button.isEnabled
    }.runOnQueue(.main)
    AsyncFunction("tapDone") { () -> Double in
      guard let view = top()?.view, let button = doneButton(view) else { return 0 }
      let now = Date().timeIntervalSince1970 * 1000
      DispatchQueue.main.async { button.sendActions(for: .touchUpInside) }
      return now
    }.runOnQueue(.main)
    Function("now") { Date().timeIntervalSince1970 * 1000 }
    Function("keep") { (path: String, name: String) -> [Double] in
      let from = URL(fileURLWithPath: path.replacingOccurrences(of: "file://", with: ""))
      let info = try FileManager.default.attributesOfItem(atPath: from.path)
      let to = URL(fileURLWithPath: NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true)[0]).appendingPathComponent(name)
      try? FileManager.default.removeItem(at: to)
      try FileManager.default.copyItem(at: from, to: to)
      return [(info[.modificationDate] as! Date).timeIntervalSince1970 * 1000, (info[.size] as! NSNumber).doubleValue]
    }
  }
}
