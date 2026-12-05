import Foundation
import MinigunCore

// `minigun space <command>` is `nailgun space <command>`; `minigun <command>` is a shortcut.
var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "space" {
  arguments.removeFirst()
}
exit(SpaceCLI.run(arguments, program: "minigun space"))
