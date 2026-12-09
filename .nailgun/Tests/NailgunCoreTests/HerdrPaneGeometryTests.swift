import CoreGraphics
import Foundation
import Testing

@testable import NailgunCore

private let metrics = HerdrCellMetrics(cellWidth: 10, cellHeight: 20, paddingX: 0, paddingY: 0, gap: 0)
private let window = CGRect(x: 0, y: 0, width: 1000, height: 800)
private let anchor = CGPoint(x: 1000, y: 800)

private func rects(_ panes: [HerdrPaneSize]) -> [String: CGRect]? {
  return HerdrPaneGeometry.rects(of: panes, metrics: metrics, window: window, anchor: anchor)
}

@Suite struct HerdrPaneGeometryTests {
  @Test func aLonePaneEndsAtTheAnchor() throws {
    let rect = try #require(rects([HerdrPaneSize(pane: "a", cols: 80, rows: 30)])?["a"])
    #expect(rect.maxX == 1000)
    #expect(rect.maxY == 800)
  }

  @Test func twoPanesOfTheSameSizeTooWideSideBySideAreStacked() throws {
    let found = try #require(
      rects([HerdrPaneSize(pane: "a", cols: 80, rows: 18), HerdrPaneSize(pane: "b", cols: 80, rows: 18)]))
    let a = try #require(found["a"])
    let b = try #require(found["b"])
    #expect(a.maxY <= b.minY)
  }

  @Test func panesSharingTheirRowsAreSideBySide() throws {
    let found = try #require(
      rects([HerdrPaneSize(pane: "a", cols: 40, rows: 30), HerdrPaneSize(pane: "b", cols: 50, rows: 30)]))
    let a = try #require(found["a"])
    let b = try #require(found["b"])
    #expect(a.maxX <= b.minX)
  }

  @Test func aStackBesideAPaneKeepsTheOrder() throws {
    let found = try #require(
      rects([
        HerdrPaneSize(pane: "left", cols: 40, rows: 30),
        HerdrPaneSize(pane: "top", cols: 50, rows: 15),
        HerdrPaneSize(pane: "bottom", cols: 50, rows: 14),
      ]))
    let left = try #require(found["left"])
    let top = try #require(found["top"])
    let bottom = try #require(found["bottom"])
    #expect(left.maxX <= top.minX)
    #expect(top.maxY <= bottom.minY)
  }

  @Test func panesThatDoNotLineUpHaveNoLayout() {
    #expect(rects([HerdrPaneSize(pane: "a", cols: 40, rows: 30), HerdrPaneSize(pane: "b", cols: 50, rows: 10)]) == nil)
  }

  @Test func findsThePaneUnderThePointer() throws {
    let found = try #require(
      rects([HerdrPaneSize(pane: "a", cols: 40, rows: 30), HerdrPaneSize(pane: "b", cols: 50, rows: 30)]))
    let b = try #require(found["b"])
    #expect(HerdrPaneGeometry.pane(at: CGPoint(x: b.midX, y: b.midY), in: found) == "b")
    #expect(HerdrPaneGeometry.pane(at: CGPoint(x: 0, y: 0), in: found) == nil)
  }
}
