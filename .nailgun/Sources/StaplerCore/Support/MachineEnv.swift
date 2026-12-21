import Foundation
import Yams

/// The kind of machine this is, e.g. `work` or `personal`: the `machineEnv` setting of `nailgun.yaml`, the private
/// file's winning, maps host name globs to an env. The shell exports it as `MISE_ENV` from the file `write` caches.
public struct MachineEnv: Decodable, Equatable, Sendable {
  /// A host name glob, e.g. `nesto*`, and the env of the machines it matches.
  public struct Host: Decodable, Equatable, Sendable {
    public var match: String
    public var env: String

    public init(match: String, env: String) {
      self.match = match
      self.env = env
    }
  }

  /// The env of a host name no glob matches.
  public var `default`: String
  /// The globs, the first one matching winning.
  public var hosts: [Host]

  public init(default: String = Self.fallback, hosts: [Host] = []) {
    self.default = `default`
    self.hosts = hosts
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.default = try container.decodeIfPresent(String.self, forKey: .default) ?? Self.fallback
    self.hosts = try container.decodeIfPresent([Host].self, forKey: .hosts) ?? []
  }

  private enum CodingKeys: String, CodingKey {
    case `default`, hosts
  }

  /// The env without a `machineEnv` setting: my own computer.
  public static let fallback = "personal"
  /// The setting's key in `nailgun.yaml`.
  public static let settingKey = "machineEnv"
  /// The file `write` caches the env in, read by the shell without running anything.
  public static let cachePath = Paths.expand("~/.local/share/machine/env")

  /// Returns the env of `hostName`, its domain ignored: the first glob matching it, else `default`.
  public func env(hostName: String) -> String {
    let short = String(hostName.split(separator: ".", maxSplits: 1).first ?? "")
    return hosts.first { fnmatch($0.match, short, 0) == 0 }?.env ?? self.default
  }

  /// Returns the setting of `paths`, the default one when missing; an invalid one throws.
  public static func load(paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath]) throws -> MachineEnv {
    var errors: [String] = []
    let settings = YAMLSettings.merged(paths: paths) { path, error in errors.append("\(path): \(error)") }
    guard errors.isEmpty else {
      throw Failure(description: "Could not read the settings, " + errors.joined(separator: ", "))
    }
    guard let node = settings[settingKey] else {
      return MachineEnv()
    }
    do {
      return try YAMLDecoder().decode(MachineEnv.self, from: node)
    } catch {
      throw Failure(description: "Invalid \(settingKey) setting: \(error)")
    }
  }

  /// Returns the env of this machine from the settings of `paths`.
  public static func current(paths: [String] = [YAMLSettings.publicPath, YAMLSettings.privatePath]) throws -> String {
    return try load(paths: paths).env(hostName: hostName())
  }

  /// Returns this machine's env: `$MISE_ENV`, else `current()`, else `fallback`, e.g. for a daemon started without
  /// the shell's environment.
  public static func resolved() -> String {
    if let env = ProcessInfo.processInfo.environment["MISE_ENV"], !env.isEmpty {
      return env
    }
    return (try? current()) ?? fallback
  }

  /// Writes `env` to `path`, creating its directory, when it differs from what the file holds.
  public static func write(_ env: String, to path: String = cachePath) throws {
    if (try? String(contentsOfFile: path, encoding: .utf8)) == env {
      return
    }
    let directory = (path as NSString).deletingLastPathComponent
    try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    try env.write(toFile: path, atomically: true, encoding: .utf8)
  }

  /// Returns the host name the shell sees (`$HOST`), e.g. `nesto-ltjarcher`.
  public static func hostName() -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    guard gethostname(&buffer, buffer.count) == 0 else {
      return ProcessInfo.processInfo.hostName
    }
    let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
    return String(decoding: bytes, as: UTF8.self)
  }

  /// An unreadable or invalid setting.
  public struct Failure: Error, CustomStringConvertible {
    public var description: String
  }
}
