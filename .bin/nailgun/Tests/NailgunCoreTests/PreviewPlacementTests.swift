import CoreGraphics
import Testing

@testable import NailgunCore

@Suite struct PreviewPlacementTests {
  private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1100)
  private let picker = CGRect(x: 540, y: 300, width: 720, height: 500)
  private let maxImageSize = CGSize(width: 400, height: 480)

  private func frame(_ imageSize: CGSize, picker: CGRect? = nil) -> CGRect? {
    return PreviewPlacement.frame(
      picker: picker ?? self.picker, imageSize: imageSize, screen: screen, maxImageSize: maxImageSize, padding: 10,
      gap: 8)
  }

  @Test func showsASmallImageAtItsSizeRightOfThePickerTopAligned() {
    #expect(frame(CGSize(width: 100, height: 50)) == CGRect(x: 1268, y: 730, width: 120, height: 70))
  }

  @Test func scalesALargeImageDownToFit() {
    #expect(frame(CGSize(width: 1600, height: 800))?.size == CGSize(width: 420, height: 220))
    #expect(frame(CGSize(width: 480, height: 960))?.size == CGSize(width: 260, height: 500))
  }

  @Test func goesLeftOfThePickerWhenTheRightLacksRoom() {
    let picker = CGRect(x: 1300, y: 300, width: 400, height: 500)
    #expect(frame(CGSize(width: 100, height: 50), picker: picker)?.minX == 1172)
  }

  @Test func staysAboveTheBottomOfTheScreen() {
    let picker = CGRect(x: 540, y: 0, width: 720, height: 100)
    #expect(frame(CGSize(width: 100, height: 400), picker: picker)?.minY == 0)
  }

  @Test func skipsAnEmptyImage() {
    #expect(frame(CGSize(width: 0, height: 10)) == nil)
  }
}
