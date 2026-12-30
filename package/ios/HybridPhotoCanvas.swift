import NitroModules
import UIKit

final class HybridPhotoCanvas: HybridPhotoCanvasSpec {
  private let editor = PhotoEditorView()
  var view: UIView { editor }

  var source = "" { didSet { if source != oldValue { sourceChanged = true } } }
  var mode: PhotoMode = .crop
  var cropRatio: Double = 0 { didSet { if cropRatio != oldValue { ratioChanged = true } } }
  var cropShape: CropShape = .rectangle { didSet { if cropShape != oldValue { ratioChanged = true } } }
  var straightenLabel = "" { didSet { editor.straightenLabel = straightenLabel } }
  var onReady: ((PhotoFile) -> Void)?
  var onSubjects: ((Double) -> Void)?
  var onStickerLift: ((PhotoFile) -> Void)?
  var onError: ((PhotoError) -> Void)?

  /// The photo on screen, as a local file.
  private var url: URL?
  private var sourceChanged = false
  private var loadID = 0
  private var ratioChanged = false

  override init() {
    super.init()
    editor.onSubjects = { [weak self] in self?.onSubjects?(Double($0)) }
    editor.onFailure = { [weak self] in self?.onError?(PhotoError(code: $0.code, message: $0.message)) }
    editor.onStickerLift = { [weak self] image in self?.writeSticker(image) }
  }

  func afterUpdate() {
    // Only on a change, because rotating turns the ratio inside the editor.
    if ratioChanged {
      editor.setCircle(cropShape == .circle)
      editor.setAspect(cropShape == .circle ? 1 : cropRatio)
    }
    ratioChanged = false
    editor.setCropping(mode == .crop)
    // Last, so that errors reach callbacks set in the same update.
    if sourceChanged { load() }
    sourceChanged = false
  }

  func rotate() { DispatchQueue.main.async { self.editor.rotateLeft() } }
  func reset() { DispatchQueue.main.async { self.editor.reset() } }
  func liftSubject() { DispatchQueue.main.async { self.editor.liftLargest() } }

  func save(options: SaveOptions?) -> Promise<PhotoFile> {
    let promise = Promise<PhotoFile>()
    DispatchQueue.main.async {
      guard let url = self.url, let edit = self.editor.currentEdit() else {
        return promise.reject(withError: PhotoFailure(code: "NO_PHOTO", message: "There is no photo to save yet."))
      }
      let turns = self.editor.quarterTurns
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let image = try PhotoRenderer.render(PhotoFiles.load(url), quarterTurns: turns, edit: edit, maxSize: options?.maxSize)
          let file = try PhotoFiles.write(image, as: options?.format ?? .jpeg, quality: options?.quality ?? 0.92)
          promise.resolve(withResult: PhotoFile(uri: file.absoluteString, width: Double(image.width), height: Double(image.height)))
        } catch { promise.reject(withError: error) }
      }
    }
    return promise
  }

  private func load() {
    loadID += 1
    let id = loadID
    let source = source
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result {
        let url = try PhotoFiles.open(source)
        return (url, try PhotoFiles.load(url, maxPixels: 2400))
      }
      DispatchQueue.main.async {
        guard id == self.loadID else { return }
        switch result {
        case .success(let (url, image)):
          self.url = url
          self.editor.show(UIImage(cgImage: image, scale: 1, orientation: .up))
          let size = PhotoFiles.size(of: url) ?? CGSize(width: image.width, height: image.height)
          self.onReady?(PhotoFile(uri: source, width: size.width, height: size.height))
        case .failure(let error):
          let failure = error as? PhotoFailure
          self.onError?(PhotoError(code: failure?.code ?? "LOAD", message: failure?.message ?? error.localizedDescription))
        }
      }
    }
  }

  private func writeSticker(_ image: UIImage) {
    DispatchQueue.global(qos: .utility).async {
      let file = PhotoFiles.temporaryURL("png")
      guard let data = image.pngData(), (try? data.write(to: file)) != nil else { return }
      DispatchQueue.main.async {
        self.onStickerLift?(PhotoFile(uri: file.absoluteString, width: image.size.width, height: image.size.height))
      }
    }
  }
}
