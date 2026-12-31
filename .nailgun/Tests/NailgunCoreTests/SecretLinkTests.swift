import Foundation
import Testing

@testable import NailgunCore

@Suite struct SecretLinkTests {
  @Test func linksTheKeychainItemToItsVaultAndItem() {
    let comment = SecretLink.comment(vault: "Private", item: "abc123")
    #expect(comment == "1password:Private/abc123")
    let link = SecretLink.parse(comment: comment)
    #expect(link?.vault == "Private" && link?.item == "abc123")
    #expect(SecretLink.parse(comment: "a note") == nil)
    #expect(SecretLink.parse(comment: "1password:Private/") == nil)
  }

  @Test func templatesAPasswordItemLinkedToTheKeychain() throws {
    let data = SecretLink.itemTemplate(title: "APNs", password: "s3cret", service: "nailgun-apns", account: "KEY")
    #expect(SecretLink.field("password", in: data) == "s3cret")
    #expect(SecretLink.field(SecretLink.serviceField, in: data) == "nailgun-apns")
    #expect(SecretLink.field(SecretLink.accountField, in: data) == "KEY")
    #expect(SecretLink.field("missing", in: data) == nil)
  }
}
