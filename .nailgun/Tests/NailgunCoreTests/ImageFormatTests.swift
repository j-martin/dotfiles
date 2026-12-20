import Foundation
import NailgunCore
import Testing

struct ImageFormatTests {
  @Test func readsTheFormatFromTheFirstBytes() {
    #expect(ImageFormat.fileExtension(of: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])) == "png")
    #expect(ImageFormat.fileExtension(of: Data([0xFF, 0xD8, 0xFF, 0xE0])) == "jpg")
    #expect(ImageFormat.fileExtension(of: Data("GIF89a".utf8)) == "gif")
    #expect(ImageFormat.fileExtension(of: Data([0, 0, 0, 0x18] + Array("ftypheic".utf8))) == "heic")
    #expect(ImageFormat.fileExtension(of: Data([0, 0, 0, 0x18] + Array("ftypisom".utf8))) == nil)
    #expect(ImageFormat.fileExtension(of: Data("hello".utf8)) == nil)
  }
}
