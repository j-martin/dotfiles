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

  private let stackScreen = CGRect(x: 0, y: 0, width: 2000, height: 1200)
  private let stackPicker = CGRect(x: 0, y: 400, width: 700, height: 400)
  private let preview = CGRect(x: 708, y: 500, width: 300, height: 200)

  private func stacked(_ preview: CGRect?, _ details: [CGSize], picker: CGRect? = nil) -> (
    header: CGRect?, preview: CGRect?, details: [CGRect]
  ) {
    return PreviewPlacement.stacked(
      preview: preview, details: details, picker: picker ?? stackPicker, screen: stackScreen, padding: 10, gap: 8)
  }

  @Test func alignsThePreviewWithTheTopOfThePicker() {
    #expect(stacked(preview, []).preview == CGRect(x: 708, y: 600, width: 300, height: 200))
  }

  @Test func stacksTheDetailsUnderThePreview() {
    let placed = stacked(preview, [CGSize(width: 180, height: 40), CGSize(width: 100, height: 20)])
    #expect(placed.preview == CGRect(x: 708, y: 600, width: 300, height: 200))
    #expect(
      placed.details
        == [CGRect(x: 708, y: 532, width: 200, height: 60), CGRect(x: 708, y: 484, width: 120, height: 40)])
  }

  @Test func movesTheBlockUpWhenItWouldLeaveTheScreen() {
    let placed = stacked(preview, [CGSize(width: 180, height: 40)], picker: CGRect(x: 0, y: 0, width: 700, height: 100))
    #expect(placed.preview == CGRect(x: 708, y: 68, width: 300, height: 200))
    #expect(placed.details == [CGRect(x: 708, y: 0, width: 200, height: 60)])
  }

  @Test func alignsTheDetailsWithThePickerWithoutPreview() {
    #expect(stacked(nil, [CGSize(width: 180, height: 40)]).details == [CGRect(x: 708, y: 740, width: 200, height: 60)])
  }

  @Test func stacksTheHeaderAboveThePreview() {
    let placed = PreviewPlacement.stacked(
      header: CGSize(width: 180, height: 40), preview: preview, details: [CGSize(width: 100, height: 20)],
      picker: stackPicker, screen: stackScreen, padding: 10, gap: 8)
    #expect(placed.header == CGRect(x: 708, y: 740, width: 200, height: 60))
    #expect(placed.preview == CGRect(x: 708, y: 532, width: 300, height: 200))
    #expect(placed.details == [CGRect(x: 708, y: 484, width: 120, height: 40)])
  }

  @Test func hidesAnOverlayRepeatingAnAboveOne() {
    #expect(PreviewPlacement.shown(["a\nb", "a\nb\n", nil, "c", "c"]) == [true, false, true, true, false])
  }
}
