import Foundation

/// The format of an image file, read from its first bytes, e.g. a reminder's image the Shortcuts app exports without
/// an extension.
public enum ImageFormat {
  /// Returns the file extension of the image `data` holds (`png`, `jpg`, `gif`, `heic`, `tiff`), nil when unknown.
  public static func fileExtension(of data: Data) -> String? {
    let bytes = [UInt8](data.prefix(12))
    if bytes.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
      return "png"
    }
    if bytes.starts(with: [0xFF, 0xD8, 0xFF]) {
      return "jpg"
    }
    if bytes.starts(with: Array("GIF8".utf8)) {
      return "gif"
    }
    if bytes.starts(with: [0x49, 0x49, 0x2A, 0x00]) || bytes.starts(with: [0x4D, 0x4D, 0x00, 0x2A]) {
      return "tiff"
    }
    if bytes.count >= 12, Array(bytes[4..<8]) == Array("ftyp".utf8) {
      let brand = String(decoding: bytes[8..<12], as: UTF8.self)
      return ["heic", "heix", "mif1", "msf1"].contains(brand) ? "heic" : nil
    }
    return nil
  }
}
