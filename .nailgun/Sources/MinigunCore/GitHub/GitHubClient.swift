import Foundation

/// GitHub's API with the token of `gh`, without running it: `GH_TOKEN` or `GITHUB_TOKEN`, else the token `gh auth
/// login` stored in the keychain, or in its `hosts.yml` when it had no keychain.
public enum GitHubClient {
  private static let host = "github.com"

  /// Returns the API, throwing without a token.
  public static func api() throws -> GitHubAPI {
    return GitHubAPI(token: try token()) { method, url, headers, body in
      let answer = try HTTP.send(method, url, headers: headers, body: body, timeout: 60)
      return (answer.data, answer.response.value(forHTTPHeaderField: "Link"))
    }
  }

  /// Whether a token is found.
  public static var hasToken: Bool {
    return (try? token()) != nil
  }

  private static func token() throws -> String {
    let environment = ProcessInfo.processInfo.environment
    if let token = environment["GH_TOKEN"] ?? environment["GITHUB_TOKEN"], !token.isEmpty {
      return token
    }
    let directory = environment["GH_CONFIG_DIR"].map(Paths.expand) ?? Paths.expand("~/.config/gh")
    let hosts = try String(contentsOfFile: directory + "/hosts.yml", encoding: .utf8)
    if let token = GitHubAPI.hostsToken(hostsYAML: hosts, host: host) {
      return token
    }
    guard let user = GitHubAPI.user(hostsYAML: hosts, host: host) else {
      throw GitHubAPI.Failure("not logged in to \(host), run `gh auth login`")
    }
    return GitHubAPI.token(keyringValue: try Keyring.get(service: "gh:" + host, account: user))
  }
}
