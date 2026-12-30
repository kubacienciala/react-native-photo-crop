import ImageIO
import UIKit
import UniformTypeIdentifiers

struct PhotoFailure: LocalizedError, CustomStringConvertible {
  let code: String
  let message: String
  /// What JavaScript gets. `PhotoError.ts` splits it again.
  var description: String { "\(code): \(message)" }
  var errorDescription: String? { description }
}

enum PhotoFiles {
  /// A local file for a `file://` or `http(s)://` URI, or a path. Blocks while it downloads.
  static func open(_ source: String) throws -> URL {
    if source.hasPrefix("/") { return URL(fileURLWithPath: source) }
    guard let url = URL(string: source) else { throw invalidSource }
    if url.isFileURL { return url }
    guard url.scheme == "https" || url.scheme == "http" else { throw invalidSource }

    var result: Result<URL, Error> = .failure(PhotoFailure(code: "DOWNLOAD", message: "Cannot download the photo."))
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.downloadTask(with: url) { file, response, error in
      defer { done.signal() }
      if let error {
        result = .failure(PhotoFailure(code: "DOWNLOAD", message: error.localizedDescription))
      } else if let file, (response as? HTTPURLResponse)?.statusCode == 200 {
        // The system deletes its file when this closure returns.
        let copy = temporaryURL("img")
        result = Result { try FileManager.default.moveItem(at: file, to: copy) }.map { copy }
      }
    }.resume()
    done.wait()
    return try result.get()
  }

  private static let invalidSource = PhotoFailure(
    code: "INVALID_SOURCE", message: "`source` must be a file:// or https:// URI.")

  /// Decodes a photo with its orientation applied. Smaller sizes never decode the whole photo into memory.
  static func load(_ url: URL, maxPixels: Int? = nil) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let size = pixelSize(source) else {
      throw PhotoFailure(code: "UNREADABLE_PHOTO", message: "Cannot read a photo from \(url.lastPathComponent).")
    }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels ?? Int(max(size.width, size.height)),
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      throw PhotoFailure(code: "UNREADABLE_PHOTO", message: "Cannot decode \(url.lastPathComponent).")
    }
    return image
  }

  /// Writes only pixels and their color profile. Location and other metadata of the photo are left out.
  static func write(_ image: CGImage, as format: PhotoFormat, quality: Double) throws -> URL {
    let type: UTType, ext: String
    switch format {
    case .jpeg: (type, ext) = (.jpeg, "jpg")
    case .heic: (type, ext) = (.heic, "heic")
    case .png: (type, ext) = (.png, "png")
    }
    let url = temporaryURL(ext)
    let options = [kCGImageDestinationLossyCompressionQuality: min(max(quality, 0), 1)] as CFDictionary
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
      throw PhotoFailure(code: "WRITE", message: "Cannot write a \(ext) file.")
    }
    CGImageDestinationAddImage(destination, image, options)
    guard CGImageDestinationFinalize(destination) else {
      throw PhotoFailure(code: "WRITE", message: "Cannot write the photo. Is there free space?")
    }
    return url
  }

  /// Size as displayed, read from the header only.
  static func size(of url: URL) -> CGSize? {
    CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(pixelSize)
  }

  static func temporaryURL(_ ext: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("photo-crop-\(UUID().uuidString).\(ext)")
  }

  private static func pixelSize(_ source: CGImageSource) -> CGSize? {
    guard let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = info[kCGImagePropertyPixelWidth] as? CGFloat,
      let height = info[kCGImagePropertyPixelHeight] as? CGFloat
    else { return nil }
    let sideways = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
    return sideways ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
  }
}

extension UIImage {
  /// A copy turned 90° counterclockwise, with 1 point per pixel.
  func turnedLeft() -> UIImage {
    guard let cgImage else { return self }
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let turned = UIImage(cgImage: cgImage, scale: 1, orientation: .left)
    return UIGraphicsImageRenderer(size: turned.size, format: format).image { _ in turned.draw(at: .zero) }
  }
}

extension CGRect {
  /// This rect after its container of the given width is turned 90° counterclockwise.
  func turnedLeft(inWidth width: CGFloat) -> CGRect {
    CGRect(x: minY, y: width - maxX, width: height, height: self.width)
  }
}
