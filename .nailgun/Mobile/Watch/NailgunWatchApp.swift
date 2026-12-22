import SwiftUI

/// Nailgun on the Apple Watch: one button pausing the media of every machine of the mesh, else resuming it, through
/// the iPhone app (`PhoneLink`), as the watch cannot join the mesh itself.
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

/// The play/pause button, with what it did under it.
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
