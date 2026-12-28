import MeshCore
import SwiftUI
import VisionKit

/// Pairs with a machine by scanning the QR code `mesh pair` shows (`MeshPairing.Invitation`): adds it as a host,
/// then pairs with its code.
struct ScanPairingButton: View {
  @Environment(MeshClient.self) private var client
  @State private var scanning = false
  @State private var pairing = false
  @State private var result: String?

  var body: some View {
    Button {
      scanning = true
    } label: {
      if pairing {
        ProgressView()
      } else {
        Label("Scan a Pairing Code…", systemImage: "qrcode.viewfinder")
      }
    }
    .disabled(pairing || !DataScannerViewController.isSupported)
    .sheet(isPresented: $scanning) {
      NavigationStack {
        QRScanner { text in
          guard let invitation = MeshPairing.Invitation.parse(text) else {
            return false
          }
          scanning = false
          pair(invitation)
          return true
        }
        .ignoresSafeArea()
        .navigationTitle("Scan `mesh pair`")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = false } }
        }
      }
    }
    .alert(
      "Pairing", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } }), presenting: result
    ) { _ in
      Button("OK") { result = nil }
    } message: { text in
      Text(text)
    }
  }

  private func pair(_ invitation: MeshPairing.Invitation) {
    pairing = true
    Task {
      do {
        let host = try await client.pair(invitation)
        result = "Paired with \(host.name): this device signs in as \(host.user) with its key."
      } catch {
        result = "\(error)"
      }
      pairing = false
    }
  }
}

/// Pairs with a machine reached through the mesh, asked over it, its user confirming there (`MeshPairInvite`).
struct MeshPairingButton: View {
  @Environment(MeshClient.self) private var client
  @State private var pairing: String?
  @State private var result: String?

  var body: some View {
    Menu {
      ForEach(client.unpairedMachines, id: \.self) { machine in
        Button(machine) { pair(machine) }
      }
    } label: {
      if let pairing {
        Label("Confirm on \(pairing)…", systemImage: "hourglass")
      } else {
        Label("Pair With a Machine of the Mesh…", systemImage: "point.3.connected.trianglepath.dotted")
      }
    }
    .disabled(pairing != nil || client.unpairedMachines.isEmpty)
    .alert(
      "Pairing", isPresented: Binding(get: { result != nil }, set: { if !$0 { result = nil } }), presenting: result
    ) { _ in
      Button("OK") { result = nil }
    } message: { text in
      Text(text)
    }
  }

  private func pair(_ machine: String) {
    pairing = machine
    Task {
      do {
        let host = try await client.pair(machine: machine)
        result = "Paired with \(host.name): this device signs in as \(host.user) with its key."
      } catch {
        result = "\(error)"
      }
      pairing = nil
    }
  }
}

/// The camera scanning QR codes, each one read passed to `found` until it returns true.
private struct QRScanner: UIViewControllerRepresentable {
  let found: (String) -> Bool

  func makeUIViewController(context: Context) -> DataScannerViewController {
    let scanner = DataScannerViewController(
      recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced, isHighlightingEnabled: true)
    scanner.delegate = context.coordinator
    return scanner
  }

  /// Starts scanning once shown: before, the scanner has no window and refuses.
  func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
    if !scanner.isScanning {
      try? scanner.startScanning()
    }
  }

  func makeCoordinator() -> Coordinator {
    return Coordinator(found: found)
  }

  final class Coordinator: NSObject, DataScannerViewControllerDelegate {
    private let found: (String) -> Bool
    private var done = false

    init(found: @escaping (String) -> Bool) {
      self.found = found
    }

    func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
      for case .barcode(let barcode) in items where !done {
        if let text = barcode.payloadStringValue, found(text) {
          done = true
          scanner.stopScanning()
        }
      }
    }
  }
}
