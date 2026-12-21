import AppKit
import NailgunCore
import NailgunKit

/// Registers `links.open`, which routes the URL it is given with `LinkRouter`.
final class LinksModule: Module {
  static let name = "links"

  private let context: ModuleContext

  required init(context: ModuleContext) {
    self.context = context
  }

  func start() {
    context.automation.register("links.open") { arguments in
      guard let url = arguments.first?.string else {
        return
      }
      LinkRouter.handle(url)
    }
  }
}
