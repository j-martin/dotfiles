import CoreGraphics
import Testing

@testable import NailgunCore

@Suite struct AlertLayoutTests {
  private let frame = CGRect(x: 0, y: 0, width: 1800, height: 1100)

  @Test func stacksTheAlertsDownFromUnderTheMenuBar() {
    let origins = AlertLayout.origins(
      sizes: [CGSize(width: 200, height: 40), CGSize(width: 100, height: 30)], frame: frame, visibleTop: 1063,
      safeTop: 37, gap: 8)
    #expect(origins == [CGPoint(x: 800, y: 1015), CGPoint(x: 850, y: 977)])
  }

  @Test func clearsTheNotchWhenTheMenuBarHides() {
    let origins = AlertLayout.origins(
      sizes: [CGSize(width: 200, height: 40)], frame: frame, visibleTop: 1100, safeTop: 37, gap: 8)
    #expect(origins == [CGPoint(x: 800, y: 1015)])
  }
}
