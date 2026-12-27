import Testing

@testable import NailgunFoundation

@Suite struct SpinnerTests {
  @Test func showsWhatIsLoading() {
    #expect(Spinner.text("the events of the mesh") == "Loading the events of the mesh...")
  }
}
