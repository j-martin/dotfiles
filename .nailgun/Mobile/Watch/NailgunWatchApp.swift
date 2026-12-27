import SwiftUI

/// Nailgun on the Apple Watch: a button pausing the media of every machine of the mesh, one resuming it on the
/// machine that paused last, and one locking every Mac, through the iPhone app (`PhoneLink`), as the watch cannot join the mesh itself.
@main
struct NailgunWatchApp: App {
  @State private var phone = PhoneLink()

  var body: some Scene {
    WindowGroup {
      PlayPauseView()
        .environment(phone)
    }
  }
}

/// The pause, play and lock buttons, with what the last one did under them.
struct PlayPauseView: View {
  @Environment(PhoneLink.self) private var phone

  var body: some View {
    VStack(spacing: 8) {
      HStack(spacing: 8) {
        mediaButton("pause.fill") { phone.pause() }
        mediaButton("play.fill") { phone.play() }
      }
      Button {
        phone.lockAll()
      } label: {
        Label("Lock", systemImage: "lock.fill")
          .frame(maxWidth: .infinity)
      }
      .disabled(phone.waiting)
      if phone.waiting {
        ProgressView()
      } else {
        Text(phone.result ?? "Pause everywhere, or resume")
          .font(.footnote)
          .multilineTextAlignment(.center)
      }
    }
    .padding(.horizontal)
  }

  private func mediaButton(_ symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 34))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .buttonStyle(.borderedProminent)
    .disabled(phone.waiting)
  }
}
