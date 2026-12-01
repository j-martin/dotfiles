import CoreGraphics
import Testing

@testable import NailgunCore

@Suite struct PreviewPlacementTests {
  private let screen = CGRect(x: 0, y: 0, width: 1800, height: 1100)
  private let picker = CGRect(x: 540, y: 300, width: 720, height: 500)
  private let maxImageSize = CGSize(width: 480, height: 480)

  private func frame(_ imageSize: CGSize, picker: CGRect? = nil) -> CGRect? {
    return PreviewPlacement.frame(
      picker: picker ?? self.picker, imageSize: imageSize, screen: screen, maxImageSize: maxImageSize, padding: 10,
      gap: 8)
  }

  @Test func showsASmallImageAtItsSizeRightOfThePickerCenteredOnIt() {
    #expect(frame(CGSize(width: 100, height: 50)) == CGRect(x: 1268, y: 515, width: 120, height: 70))
  }

  @Test func scalesALargeImageDownToFit() {
    #expect(frame(CGSize(width: 960, height: 480))?.size == CGSize(width: 500, height: 260))
    #expect(frame(CGSize(width: 480, height: 960))?.size == CGSize(width: 260, height: 500))
  }

  @Test func scalesTheImageDownToTheRightEdgeOfTheScreen() {
    let picker = CGRect(x: 1300, y: 300, width: 300, height: 500)
    #expect(frame(CGSize(width: 400, height: 200), picker: picker) == CGRect(x: 1608, y: 497, width: 192, height: 106))
  }

  @Test func staysOnTheScreenVertically() {
    #expect(frame(CGSize(width: 100, height: 400), picker: CGRect(x: 540, y: 0, width: 720, height: 100))?.minY == 0)
    #expect(
      frame(CGSize(width: 100, height: 400), picker: CGRect(x: 540, y: 1000, width: 720, height: 100))?.maxY == 1100)
  }

  @Test func maxContentWidthIsTheRoomRightOfThePickerUpToTheMaximum() {
    #expect(
      PreviewPlacement.maxContentWidth(picker: picker, screen: screen, maxWidth: 480, padding: 10, gap: 8) == 480)
    #expect(
      PreviewPlacement.maxContentWidth(
        picker: CGRect(x: 1300, y: 300, width: 300, height: 500), screen: screen, maxWidth: 480, padding: 10, gap: 8)
        == 172)
  }

  @Test func skipsAnEmptyImageOrNoRoom() {
    #expect(frame(CGSize(width: 0, height: 10)) == nil)
    #expect(frame(CGSize(width: 10, height: 10), picker: CGRect(x: 1000, y: 300, width: 790, height: 500)) == nil)
  }

  @Test func stacksTheDetailsUnderThePreview() {
    let picker = CGRect(x: 0, y: 400, width: 700, height: 400)
    let screen = CGRect(x: 0, y: 0, width: 2000, height: 1200)
    let preview = CGRect(x: 708, y: 500, width: 300, height: 200)
    let stacked = PreviewPlacement.stacked(
      preview: preview, details: [CGSize(width: 180, height: 40)], picker: picker, screen: screen, padding: 10, gap: 8
    )
    #expect(stacked.preview == preview)
    #expect(stacked.details == [CGRect(x: 708, y: 432, width: 200, height: 60)])
  }

  @Test func movesBothUpWhenTheDetailsWouldLeaveTheScreen() {
    let picker = CGRect(x: 0, y: 0, width: 700, height: 300)
    let screen = CGRect(x: 0, y: 0, width: 2000, height: 1200)
    let preview = CGRect(x: 708, y: 20, width: 300, height: 200)
    let stacked = PreviewPlacement.stacked(
      preview: preview, details: [CGSize(width: 180, height: 40)], picker: picker, screen: screen, padding: 10, gap: 8
    )
    #expect(stacked.details.first?.minY == 0)
    #expect(stacked.preview == CGRect(x: 708, y: 68, width: 300, height: 200))
  }

  @Test func centersTheDetailsWithoutPreview() {
    let picker = CGRect(x: 0, y: 400, width: 700, height: 400)
    let screen = CGRect(x: 0, y: 0, width: 2000, height: 1200)
    let stacked = PreviewPlacement.stacked(
      preview: nil, details: [CGSize(width: 180, height: 40)], picker: picker, screen: screen, padding: 10, gap: 8)
    #expect(stacked.preview == nil)
    #expect(stacked.details == [CGRect(x: 708, y: 570, width: 200, height: 60)])
  }

  @Test func stacksSeveralDetailsInOrder() {
    let picker = CGRect(x: 0, y: 400, width: 700, height: 400)
    let screen = CGRect(x: 0, y: 0, width: 2000, height: 1200)
    let preview = CGRect(x: 708, y: 500, width: 300, height: 200)
    let stacked = PreviewPlacement.stacked(
      preview: preview, details: [CGSize(width: 180, height: 40), CGSize(width: 100, height: 20)], picker: picker,
      screen: screen, padding: 10, gap: 8)
    #expect(
      stacked.details
        == [CGRect(x: 708, y: 432, width: 200, height: 60), CGRect(x: 708, y: 384, width: 120, height: 40)])
  }
}
