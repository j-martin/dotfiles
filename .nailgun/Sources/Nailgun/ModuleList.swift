import AppKit
import NailgunApps
import NailgunAudio
import NailgunCore
import NailgunDictation
import NailgunHerdr
import NailgunKit
import NailgunReminders
import NailgunSpaces
import Yams

/// The ported modules, started by the daemon. Add a module here once ported.
enum Modules {
  static let all: [Module.Type] = [
    MeshModule.self, MeshInputModule.self, AudioModule.self, UsbModule.self, PowerModule.self,
    HomeAutomationModule.self, WifiModule.self,
    BraveModule.self, GoogleChromeModule.self, SafariModule.self, GoogleMeetModule.self, MeetingBarModule.self,
    DeskPadModule.self,
    LinksModule.self,
    EmacsModule.self, ObsidianModule.self, JetBrainsModule.self, FinderModule.self,
    MessagesModule.self, NotificationCenterModule.self, SiriModule.self, ActivityMonitorModule.self,
    AutoQuitModule.self, SelectionModule.self, ActivityModule.self, WindowSwitcherModule.self, UTCClockModule.self,
    ScreenshotModule.self,
    SlackModule.self, SlackTodosModule.self, RemindersModule.self, SchedulesModule.self, JobsModule.self,
    HerdrModule.self, HerdrNotificationsModule.self, LauncherModule.self, SpacesModule.self, DictationModule.self,
  ]
}
