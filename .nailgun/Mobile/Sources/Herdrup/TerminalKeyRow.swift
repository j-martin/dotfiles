// Copyright herdrup contributors (https://github.com/themartianapp/herdrup), Apache License 2.0.
// From App/TerminalKeyRow.swift at fc69902cb052e58e0ba9a0aa3f6964433624057c.
// Modified for Nailgun: every key sends its bytes straight to the SSH terminal, herdrup's caps, haptics and images
// replaced by plain SwiftUI buttons and SF Symbols, smaller, the jump to the latest output dropped.

import SwiftUI

/// The terminal's quick keys: esc, space, the arrows, end and the jump to the top, tab and back-tab, a sticky ctrl,
/// ^P and ^C, with Return pinned on the trailing edge.
struct TerminalKeyRow: View {
  @Binding var ctrlArmed: Bool
  let send: (String) -> Void

  var body: some View {
    HStack(spacing: 8) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          cap("esc", "\u{1b}")
          cap("space", " ", minWidth: 52)
          group {
            cap(image: "arrow.left", "\u{1b}[D")
            cap(image: "arrow.up", "\u{1b}[A")
            cap(image: "arrow.down", "\u{1b}[B")
            cap(image: "arrow.right", "\u{1b}[C")
          }
          group {
            cap("end", "\u{1b}[F")
            // Ctrl+Home, the jump to the top of a mouse-mode agent such as Claude Code.
            cap(image: "arrow.up.to.line", "\u{1b}[1;5H")
          }
          group {
            cap("tab", "\t")
            // Back-tab, which cycles Claude Code's modes.
            cap("S-Tab", "\u{1b}[Z")
          }
          group {
            Button {
              ctrlArmed.toggle()
            } label: {
              Text("ctrl").frame(minWidth: 34, minHeight: 26)
            }
            .buttonStyle(.bordered)
            .tint(ctrlArmed ? .accentColor : .secondary)
            cap("^P", "\u{10}")
            cap("^C", "\u{03}")
          }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
      }
      cap(image: "return", "\r", primary: true)
        .padding(.trailing, 12)
    }
    .font(.footnote)
    .controlSize(.small)
    .background(.bar)
  }

  private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    HStack(spacing: 2) { content() }
  }

  private func cap(
    _ label: String? = nil, image: String? = nil, _ sequence: String, primary: Bool = false, minWidth: CGFloat = 34
  ) -> some View {
    Button {
      ctrlArmed = false
      send(sequence)
    } label: {
      Group {
        if let image {
          Image(systemName: image)
        } else {
          Text(label ?? "")
        }
      }
      .frame(minWidth: minWidth, minHeight: 26)
    }
    .buttonStyle(.bordered)
    .tint(primary ? .accentColor : .secondary)
    .accessibilityLabel(Text(label ?? image ?? ""))
  }
}
