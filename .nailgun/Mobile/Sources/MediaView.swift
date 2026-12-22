import SwiftUI

/// Pauses every player of every machine, the device's too, and resumes on the one machine that paused last.
struct MediaView: View {
  @Environment(MeshClient.self) private var client
  @State private var waiting = false
  @State private var result: String?

  var body: some View {
    Form {
      Section {
        Button("Pause Everywhere", systemImage: "pause.fill") { pause() }
          .disabled(waiting)
        Button("Resume", systemImage: "play.fill") { resume() }
          .disabled(waiting)
      } footer: {
        Text(
          "Resuming plays on one machine only, the one that paused last, Music losing to any other player. "
            + "This device pauses the other apps only while Nailgun is open.")
      }
      if waiting {
        Section { ProgressView() }
      } else if let result {
        Section { Text(result) }
      }
    }
    .navigationTitle("Media")
  }

  private func pause() {
    waiting = true
    client.pauseEverywhere { count in
      waiting = false
      result = count == 0 ? "Nothing was playing" : "Paused on \(count) machine" + (count == 1 ? "" : "s")
    }
  }

  private func resume() {
    waiting = true
    client.resumeOne { machine in
      waiting = false
      result = machine.map { "Resumed on \($0)" } ?? "Nothing paused to resume"
    }
  }
}
