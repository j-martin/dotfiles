import SwiftUI

@main
struct NailgunMobileApp: App {
  @State private var client = MeshClient()
  @Environment(\.scenePhase) private var scenePhase

  var body: some Scene {
    WindowGroup {
      ContentView()
        .environment(client)
    }
    .onChange(of: scenePhase, initial: true) { _, phase in
      switch phase {
      case .active:
        client.start()
      case .background:
        client.stop()
      default:
        break
      }
    }
  }
}

/// The tabs of the app.
struct ContentView: View {
  var body: some View {
    TabView {
      Tab("Mesh", systemImage: "point.3.connected.trianglepath.dotted") {
        NavigationStack { MeshView() }
      }
      Tab("Media", systemImage: "playpause") {
        NavigationStack { MediaView() }
      }
      Tab("Send", systemImage: "paperplane") {
        NavigationStack { SendView() }
      }
      Tab("Events", systemImage: "tray") {
        NavigationStack { EventsView() }
      }
      Tab("Settings", systemImage: "gear") {
        NavigationStack { SettingsView() }
      }
    }
  }
}
