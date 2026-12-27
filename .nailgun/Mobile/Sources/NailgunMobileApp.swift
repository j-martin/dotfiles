import AppIntents
import SwiftUI

@main
struct NailgunMobileApp: App {
  @State private var client: MeshClient
  @Environment(\.scenePhase) private var scenePhase
  /// Answers the watch app, even with the app in the background, woken by its message.
  private let watch: WatchRelay

  init() {
    let client = MeshClient()
    _client = State(initialValue: client)
    AppDependencyManager.shared.add(dependency: client)
    watch = WatchRelay(client: client)
    watch.activate()
  }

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

/// The tabs of the app, five at most: a sixth would put the last ones under iOS's More, which nests their navigation
/// in its own and shows two back buttons.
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
      Tab("Shells", systemImage: "terminal") {
        NavigationStack { ShellsView() }
      }
      Tab("Settings", systemImage: "gear") {
        NavigationStack { SettingsView() }
      }
    }
  }
}
