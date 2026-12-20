import NailgunCore
import Testing

@Suite struct DictationQuotesTests {
  @Test func quotesTheWordAfterQuoteUnquote() {
    #expect(DictationQuotes.apply("The quote unquote age.") == "The \"age\".")
    #expect(DictationQuotes.apply("The quote, unquote, age is fine") == "The \"age\" is fine")
    #expect(DictationQuotes.apply("Quote unquote experts") == "\"experts\"")
  }

  @Test func quotesTheWordsBetweenQuoteAndUnquote() {
    #expect(DictationQuotes.apply("He said quote ship it unquote.") == "He said \"ship it\".")
    #expect(DictationQuotes.apply("He said quote, ship it, end quote and left") == "He said \"ship it\" and left")
  }

  @Test func leavesTextWithoutSpokenQuotesAlone() {
    #expect(DictationQuotes.apply("Send me a quote for the job.") == "Send me a quote for the job.")
    #expect(DictationQuotes.apply("A quote. Then more unquote") == "A quote. Then more unquote")
  }
}
