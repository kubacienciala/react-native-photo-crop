import NitroModules
import PhotosUI
import UniformTypeIdentifiers

final class HybridPhotoPicker: HybridPhotoPickerSpec {
  private var session: PickerSession?

  func pick() throws -> Promise<PhotoFile?> {
    let promise = Promise<PhotoFile?>()
    DispatchQueue.main.async { [self] in
      guard session == nil else {
        return promise.reject(withError: PhotoFailure(code: "BUSY", message: "The photo picker is already open."))
      }
      let session = PickerSession { [weak self] result in
        self?.session = nil
        switch result {
        case .success(let photo): promise.resolve(withResult: photo)
        case .failure(let error): promise.reject(withError: error)
        }
      }
      self.session = session
      session.start()
    }
    return promise
  }
}

private final class PickerSession: NSObject, PHPickerViewControllerDelegate {
  private let done: (Result<PhotoFile?, Error>) -> Void

  init(done: @escaping (Result<PhotoFile?, Error>) -> Void) {
    self.done = done
  }

  func start() {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    guard var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController else {
      return done(.failure(PhotoFailure(code: "NO_SCREEN", message: "There is no screen to show the picker on.")))
    }
    while let next = top.presentedViewController { top = next }
    var configuration = PHPickerConfiguration()
    configuration.filter = .images
    configuration.preferredAssetRepresentationMode = .current
    let picker = PHPickerViewController(configuration: configuration)
    picker.delegate = self
    picker.isModalInPresentation = true
    top.present(picker, animated: true)
  }

  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    guard let item = results.first?.itemProvider else { return done(.success(nil)) }
    item.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
      let result = Result<PhotoFile?, Error> {
        guard let url, let size = PhotoFiles.size(of: url) else {
          throw error ?? PhotoFailure(code: "UNREADABLE_PHOTO", message: "Cannot read the picked photo.")
        }
        // The system deletes its file when this closure returns.
        let copy = PhotoFiles.temporaryURL(url.pathExtension)
        try FileManager.default.copyItem(at: url, to: copy)
        return PhotoFile(uri: copy.absoluteString, width: size.width, height: size.height)
      }
      DispatchQueue.main.async { self.done(result) }
    }
  }
}
