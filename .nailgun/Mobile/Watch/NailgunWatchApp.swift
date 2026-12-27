import SwiftUI

/// Nailgun on the Apple Watch: a button pausing the media of every machine of the mesh, else resuming it, and one
/// locking every Mac, through the iPhone app (`PhoneLink`), as the watch cannot join the mesh itself.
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

/// The play/pause and lock buttons, with what the last one did under them.
struct PlayPauseView: View {
  @Environment(PhoneLink.self) private var phone

  var body: some View {
    VStack(spacing: 8) {
      Button {
        phone.playPause()
      } label: {
        Image(systemName: "playpause.fill")
          .font(.system(size: 40))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .disabled(phone.waiting)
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
}
