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

@Suite struct AlertLayoutBottomTests {
  private let frame = CGRect(x: 0, y: 0, width: 1800, height: 1100)

  @Test func stacksTheAlertsUpFromAboveTheDock() {
    let origins = AlertLayout.bottomOrigins(
      sizes: [CGSize(width: 200, height: 40), CGSize(width: 100, height: 30)], frame: frame, visibleBottom: 70,
      gap: 8)
    #expect(origins == [CGPoint(x: 800, y: 78), CGPoint(x: 850, y: 126)])
  }

  @Test func goesToTheBottomWhenTheCaretIsInTheTopHalf() {
    #expect(AlertLayout.edge(awayFromCaretY: 900, frame: frame) == .bottom)
  }

  @Test func staysAtTheTopWhenTheCaretIsInTheBottomHalf() {
    #expect(AlertLayout.edge(awayFromCaretY: 200, frame: frame) == .top)
  }

  @Test func goesToTheBottomWhenTheCaretIsUnknown() {
    #expect(AlertLayout.edge(awayFromCaretY: nil, frame: frame) == .bottom)
  }
}
