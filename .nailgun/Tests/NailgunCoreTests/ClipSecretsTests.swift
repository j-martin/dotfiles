import Testing

@testable import NailgunCore

@Suite struct ClipSecretsTests {
  @Test func findsAPrivateKey() {
    #expect(ClipSecrets.rules(in: "x\n-----BEGIN OPENSSH PRIVATE KEY-----\nabc") == ["private-key"])
  }

  @Test func findsAGitHubToken() {
    #expect(ClipSecrets.rules(in: "token ghp_" + String(repeating: "a", count: 36)) == ["github-token"])
  }

  @Test func findsAnAWSAccessKey() {
    #expect(ClipSecrets.rules(in: "AKIAABCDEFGHIJKLMNOP") == ["aws-access-key"])
  }

  @Test func ignoresAPublicKeyAndPlainText() {
    #expect(ClipSecrets.rules(in: "-----BEGIN PUBLIC KEY-----\nhello world sk-short") == [])
  }
}
