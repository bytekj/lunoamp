// lunoamp: command line music player for macOS.
// Stub only. Playback, library and EQ come in later steps (see README.md).

import Foundation

let version = "0.0.1"

let usage = """
lunoamp \(version): command line music player for macOS (work in progress)

Usage:
  lunoamp play <file>        Play a local audio file (not implemented yet)
  lunoamp eq                 Show the 9-band EQ (not implemented yet)
  lunoamp --help             Show this help
  lunoamp --version          Show the version
"""

let args = Array(CommandLine.arguments.dropFirst())

switch args.first {
case nil, "-h", "--help", "help":
    print(usage)
case "-v", "--version":
    print(version)
case let command?:
    FileHandle.standardError.write("lunoamp: '\(command)' is not implemented yet.\n".data(using: .utf8)!)
    exit(1)
}
