import Foundation
import Testing

@testable import NailgunCore

@Suite struct CalculatorTests {
  @Test func evaluatesWithPrecedenceAndParentheses() {
    #expect(Calculator.evaluate("1 + 2 * 3") == 7)
    #expect(Calculator.evaluate("(1 + 2) * 3") == 9)
    #expect(Calculator.evaluate("10 - 4 - 3") == 3)
    #expect(Calculator.evaluate("2 ^ 3 ^ 2") == 512)
    #expect(Calculator.evaluate("-2 ^ 2") == -4)
    #expect(Calculator.evaluate("7 % 3") == 1)
    #expect(Calculator.evaluate("1.5 * 4") == 6)
    #expect(Calculator.evaluate("12 × 3 ÷ 4") == 9)
  }

  @Test func evaluatesFunctionsAndConstants() {
    #expect(Calculator.evaluate("sqrt(16) + abs(-2)") == 6)
    #expect(Calculator.evaluate("round(2.5) + floor(1.9) + ceil(1.1) + trunc(-1.5)") == 5)
    #expect(Calculator.evaluate("log(1000) + log2(8) + ln(e)") == 7)
    #expect(Calculator.evaluate("cos(0) + sin(0) + tan(0)") == 1)
    #expect(Calculator.evaluate("2 * pi") == 2 * Double.pi)
    #expect(Calculator.evaluate("exp(0)") == 1)
  }

  @Test func acceptsALeadingEqualsSign() {
    #expect(Calculator.evaluate("= 1 + 1") == 2)
  }

  @Test func ignoresCurrencySymbolsAndThousandsSeparatorsOfPastedFigures() {
    #expect(Calculator.evaluate("$1,250 * 3") == 3750)
    #expect(Calculator.evaluate("€1,000,000.50 + £0.50") == 1_000_001)
  }

  @Test func ignoresWhatIsNotACalculation() {
    for query in [
      "", "42", "-3", "=42", "slack", "1 +", "2 * (3", "1 / 0", "1..2 + 3", "3 4 + 1", "1,25 + 1", "foo(2)", "sqrt",
      "sqrt(-1)",
    ] {
      #expect(Calculator.evaluate(query) == nil, "\(query)")
    }
  }

  @Test func formatsIntegersWithoutDecimalsAndOthersShortly() {
    #expect(Calculator.format(42) == "42")
    #expect(Calculator.format(-3) == "-3")
    #expect(Calculator.format(1.0 / 3) == "0.3333333333")
    #expect(Calculator.format(2.5) == "2.5")
    #expect(Calculator.format(1e20) == "1e+20")
  }
}

@Suite struct FrecencyTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func weighsPicksByHowRecentTheLastOneIs() {
    var frecency = Frecency()
    frecency.record("old", at: now.addingTimeInterval(-30 * 86_400))
    frecency.record("old", at: now.addingTimeInterval(-30 * 86_400))
    frecency.record("recent", at: now.addingTimeInterval(-60))
    #expect(frecency.score("recent", now: now) == 4)
    #expect(frecency.score("old", now: now) == 0.5)
    #expect(frecency.score("never", now: now) == 0)
  }

  @Test func keepsTheMostUsedEntriesUpToItsLimit() {
    var frecency = Frecency(limit: 2)
    for key in ["a", "a", "b", "c"] {
      frecency.record(key, at: now)
    }
    #expect(frecency.entries.keys.sorted() == ["a", "c"])
  }
}

@Suite struct LauncherRankingTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)
  private let apps = ["Slack", "Safari", "System Settings", "Visual Studio Code", "Messages"].map {
    LauncherApp(name: $0, path: "/Applications/\($0).app")
  }

  private func names(_ query: String, _ frecency: Frecency = Frecency()) -> [String] {
    return Launcher.rank(apps, query: query, frecency: frecency, now: now).map(\.name)
  }

  @Test func ranksTheExactNameThenPrefixesThenWordsThenSubstringsThenLetters() {
    #expect(names("s") == ["Safari", "Slack", "System Settings", "Visual Studio Code", "Messages"])
    #expect(names("settings") == ["System Settings"])
    #expect(names("vsc") == ["Visual Studio Code"])
    #expect(names("ssa") == ["Messages"])
  }

  @Test func breaksTiesWithFrecency() {
    var frecency = Frecency()
    frecency.record("/Applications/Slack.app", at: now)
    #expect(names("s", frecency).prefix(2) == ["Slack", "Safari"])
    #expect(names("", frecency).first == "Slack")
  }

  @Test func listsTheAppsInstalledWithinTheHourFirstWithoutQuery() {
    var installed = apps
    installed[3].installedAt = now.addingTimeInterval(-600)
    installed[4].installedAt = now.addingTimeInterval(-60)
    installed[1].installedAt = now.addingTimeInterval(-7200)
    var frecency = Frecency()
    frecency.record("/Applications/Slack.app", at: now)
    let ranked = Launcher.rank(installed, query: "", frecency: frecency, now: now).map(\.name)
    #expect(ranked.prefix(3) == ["Messages", "Visual Studio Code", "Slack"])
  }

  @Test func ranksTheAppsInstalledWithinTheHourByMatchWithAQuery() {
    var installed = apps
    installed[4].installedAt = now.addingTimeInterval(-60)
    #expect(Launcher.rank(installed, query: "s", frecency: Frecency(), now: now).first?.name == "Safari")
  }
}

@Suite struct LauncherHiddenAppsTests {
  @Test func hidesTheAppsWhoseNameMatchesAGlob() {
    let apps = [
      LauncherApp(name: "Slack", path: "/Applications/Slack.app"),
      LauncherApp(
        name: "https/chrome.google.com/webstore/detail/five9/abc 12",
        path: "~/Applications/Chrome Apps.localized/https:::chrome.google.com:webstore:detail:five9:abc 12.app"),
    ]
    #expect(Launcher.visible(apps, hiding: ["HTTPS/chrome.google.com/webstore/*"]).map(\.name) == ["Slack"])
    #expect(Launcher.visible(apps, hiding: []).count == 2)
  }

  @Test func matchesTheColonsOfAFileNameAsSlashes() {
    let apps = [
      LauncherApp(name: "Slack", path: "/Applications/Slack.app"),
      LauncherApp(
        name: "https:::chrome.google.com:webstore:detail:five9:abc 12",
        path: "~/Applications/Chrome Apps.localized/https:::chrome.google.com:webstore:detail:five9:abc 12.app"),
    ]
    #expect(Launcher.visible(apps, hiding: ["https/chrome.google.com/webstore/*"]).map(\.name) == ["Slack"])
    #expect(Launcher.visible(apps, hiding: ["https://chrome.google.com/webstore/*"]).map(\.name) == ["Slack"])
    #expect(Launcher.visible(apps, hiding: ["https:::chrome.google.com:webstore:*"]).map(\.name) == ["Slack"])
  }

  @Test func neverListsNailgunItself() {
    let apps = [
      LauncherApp(name: "Slack", path: "/Applications/Slack.app"),
      LauncherApp(name: "Nailgun", path: "~/Applications/Nailgun.app"),
    ]
    #expect(Launcher.visible(apps, hiding: []).map(\.name) == ["Slack"])
  }
}

@Suite struct SettingsPanesTests {
  @Test func readsAPaneFromItsExtensionInfo() {
    let info: [String: Any] = [
      "CFBundleIdentifier": "com.apple.Displays-Settings.extension", "CFBundleDisplayName": "Displays",
      "EXAppExtensionAttributes": ["EXExtensionPointIdentifier": "com.apple.Settings.extension.ui"],
    ]
    #expect(
      SettingsPanes.entry(info: info)
        == LauncherApp(name: "Displays", path: "x-apple.systempreferences:com.apple.Displays-Settings.extension"))
  }

  @Test func namesAPaneWithoutDisplayNameFromItsBundleName() {
    for (bundleName, name) in [
      ("SoftwareUpdateSettingsExtension", "Software Update"), ("DisplaysExt", "Displays"),
      ("CDs & DVDs Settings Extension", "CDs & DVDs"), ("Bluetooth", "Bluetooth"),
    ] {
      let info: [String: Any] = [
        "CFBundleIdentifier": "com.apple.x", "CFBundleName": bundleName,
        "EXAppExtensionAttributes": ["EXExtensionPointIdentifier": "com.apple.Settings.extension.ui"],
      ]
      #expect(SettingsPanes.entry(info: info)?.name == name)
    }
  }

  @Test func skipsOtherExtensions() {
    let info: [String: Any] = [
      "CFBundleIdentifier": "com.apple.other", "CFBundleDisplayName": "Other",
      "EXAppExtensionAttributes": ["EXExtensionPointIdentifier": "com.apple.widgetkit-extension"],
    ]
    #expect(SettingsPanes.entry(info: info) == nil)
  }
}

@Suite struct LauncherCommandsTests {
  private let now = Date(timeIntervalSince1970: 1_000_000)

  @Test func namesACommandAfterItsTitleAndKeepsItsSubmenus() {
    let command = Launcher.command("Resume a Session…", in: ["Spaces", "Agents"])
    #expect(command.name == "Resume a Session…")
    #expect(Launcher.isCommand(command))
    #expect(Launcher.menus(of: command) == "Spaces › Agents")
    #expect(Launcher.menus(of: Launcher.command("Quit", in: [])) == "Menu")
    #expect(!Launcher.isCommand(LauncherApp(name: "Safari", path: "/Applications/Safari.app")))
  }

  @Test func listsEveryCommandForAQueryButOnlyTheOnesRunBeforeWithout() {
    let sync = Launcher.command("Sync", in: ["Spaces"])
    let logs = Launcher.command("Show Logs…", in: ["Daemon"])
    var frecency = Frecency()
    frecency.record(logs.path, at: now)
    #expect(Launcher.commands([sync, logs], query: "sy", frecency: frecency, now: now) == [sync, logs])
    #expect(Launcher.commands([sync, logs], query: " ", frecency: frecency, now: now) == [logs])
  }

  @Test func ranksTheCommandsWithTheApps() {
    let apps = [
      LauncherApp(name: "Safari", path: "/Applications/Safari.app"), Launcher.command("Show Logs…", in: ["Daemon"]),
    ]
    #expect(Launcher.rank(apps, query: "logs", frecency: Frecency(), now: now).map(\.name) == ["Show Logs…"])
    #expect(Launcher.rank(apps, query: "daemon logs", frecency: Frecency(), now: now).map(\.name) == ["Show Logs…"])
  }
}
