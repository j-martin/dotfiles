import AppIntents
import MeshCore
import SwiftUI
import UserNotifications

@main
struct NailgunMobileApp: App {
  @UIApplicationDelegateAdaptor(PushDelegate.self) private var push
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
    UNUserNotificationCenter.current().delegate = ForegroundNotifications.shared
    PushDelegate.client = client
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
        PushDelegate.ask()
        client.registerPushToken()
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

/// Shows the notifications as banners with the app open too, e.g. an agent needing the user (`AgentAlert`).
final class ForegroundNotifications: NSObject, UNUserNotificationCenterDelegate, Sendable {
  static let shared = ForegroundNotifications()

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions {
    return [.banner, .sound, .list]
  }
}

/// Registers the device with APNs once notifications are allowed, its token given to the `MeshClient`.
final class PushDelegate: NSObject, UIApplicationDelegate {
  @MainActor static var client: MeshClient?

  /// Asks for the permission to notify, the first time, then registers.
  @MainActor static func ask() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
      guard granted else {
        return
      }
      Task { @MainActor in UIApplication.shared.registerForRemoteNotifications() }
    }
  }

  func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    let hex = APNsDevices.hex(token)
    Task { @MainActor in Self.client?.pushToken = hex }
  }

  func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
    Task { @MainActor in Self.client?.write("Could not register for notifications: \(error)", level: "error") }
  }
}
