import AppKit
import NailgunCore
import NailgunKit

/// Sends the selected text, or the clipboard, as an iMessage.
package final class MessagesModule: Module {
  package static let name = "messages"

  private static let previewLength = 300

  private let context: ModuleContext

  package init(context: ModuleContext) {
    self.context = context
  }

  package func start() {
    context.automation.register("messages.sendSelection") { [weak self] _ in self?.sendSelection() }
  }

  /// Sends the selected text, or the clipboard when nothing is selected, to the private setting `iMessageRecipient`
  /// after a confirmation.
  func sendSelection() {
    guard let recipient = context.settings.value("iMessageRecipient", as: String.self), !recipient.isEmpty else {
      Alert.show("No 'iMessageRecipient' in \(Settings.privatePath)")
      return
    }
    Selection.textOrClipboard { [weak self] text, _ in
      guard !text.isEmpty else {
        Alert.show("Nothing selected and clipboard is empty")
        return
      }
      var preview = text
      if preview.count > Self.previewLength {
        preview = String(preview.prefix(Self.previewLength)) + "…"
      }
      self?.confirm(recipient: recipient, preview: preview) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
          self?.send(text, to: recipient)
        }
      }
    }
  }

  private func confirm(recipient: String, preview: String, onConfirm: @escaping () -> Void) {
    let row = PickerRow(
      text: "💬 Send to \(recipient)?",
      subText: preview.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "),
      id: 0)
    Picker.shared.show(
      PickerRequest(
        placeholder: "⏎ to confirm, esc to cancel", rows: { _ in [row] },
        onChoose: { chosen, _ in
          if chosen != nil {
            onConfirm()
          }
        }))
  }

  private func send(_ text: String, to recipient: String) {
    DispatchQueue.global().async { [context] in
      do {
        try SystemCommand.sendMessage(to: recipient, text: text)
        DispatchQueue.main.async {
          Alert.show("iMessage sent to \(recipient)")
        }
      } catch {
        context.log("Could not send the iMessage to \(recipient): \(error)", level: "error", logger: Self.name)
        DispatchQueue.main.async {
          Alert.show("iMessage failed to send")
        }
      }
    }
  }
}
