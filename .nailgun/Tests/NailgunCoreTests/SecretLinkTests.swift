import Foundation
import Testing

@testable import NailgunCore

@Suite struct SecretLinkTests {
  @Test func linksTheKeychainItemToItsVaultAndItem() {
    let comment = SecretLink.comment(vault: "vault", item: "item")
    #expect(comment == "1password:vault/item")
    let link = SecretLink.parse(comment: comment)
    #expect(link?.vault == "vault" && link?.item == "item")
    #expect(SecretLink.parse(comment: "a note") == nil)
    #expect(SecretLink.parse(comment: "1password:vault/") == nil)
  }

  @Test func templatesAPasswordItemLinkedToTheKeychain() throws {
    let data = SecretLink.itemTemplate(title: "APNs", password: "s3cret", service: "nailgun-apns", account: "KEY")
    #expect(SecretLink.field("password", in: data) == "s3cret")
    #expect(SecretLink.field(SecretLink.serviceField, in: data) == "nailgun-apns")
    #expect(SecretLink.field(SecretLink.accountField, in: data) == "KEY")
    #expect(SecretLink.field("missing", in: data) == nil)
  }
}
