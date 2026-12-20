import Foundation
import MinigunCore

// `minigun space <command>` (or `s`) is `nailgun space <command>`; `minigun <command>` is a shortcut, but
// `minigun machine` is `nailgun utils machine`.
var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "machine" {
  exit(MachineCLI.run(Array(arguments.dropFirst()), program: "minigun machine"))
}
if arguments.first == "space" || arguments.first == "s" {
  arguments.removeFirst()
}
exit(SpaceCLI.run(arguments, program: "minigun space"))
