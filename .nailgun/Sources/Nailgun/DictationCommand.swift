import Foundation
import NailgunAudio
import NailgunCore
import NailgunFoundation
import NailgunKit
import Yams

/// `nailgun dictation fine-tune [options]`: prepares manifests, fine-tunes Parakeet TDT v3 with NeMo,
/// converts to FluidAudio CoreML, and installs it as the model of the daemon's dictation.
enum DictationCommand {
  private static let mobiusRepoURL = "https://github.com/FluidInference/mobius.git"
  /// The stock model FluidAudio downloads once, for the daemon's dictation: the base the fine-tuned bundles go on.
  private static let stockModelDir = Paths.expand(
    "~/Library/Application Support/FluidAudio/Models/parakeet-tdt-0.6b-v3-coreml")

  static func run(_ arguments: [String]) {
    if arguments.first == "list" || arguments.first == "ls" {
      list(Array(arguments.dropFirst()))
      return
    }
    if arguments.first == "import" {
      importDatabases(Array(arguments.dropFirst()))
      return
    }
    if arguments.first == "input" || arguments.first == "in" {
      input(Array(arguments.dropFirst()))
      return
    }
    if arguments.first == "vocabulary" {
      vocabulary(Array(arguments.dropFirst()))
      return
    }
    let options: DictationFineTuneOptions
    do {
      options = try DictationCLI.parse(arguments)
    } catch {
      fail("\(error)\n\n" + DictationCLI.usage)
    }
    if options.showHelp {
      print(DictationCLI.usage)
      exit(0)
    }

    do {
      if options.restore {
        try restoreStock(modelDir: options.paths.modelDir)
        return
      }
      try runTimed(options)
    } catch {
      fail("dictation fine-tune failed: \(error)")
    }
  }

  /// `nailgun dictation vocabulary`: prints the words the model is biased toward and the replacements.
  private static func vocabulary(_ arguments: [String]) {
    if arguments.contains("--help") || arguments.contains("-h") {
      print(DictationVocabulary.usage)
      return
    }
    guard arguments.allSatisfy({ $0 == "--json" }) else {
      fail(DictationVocabulary.usage)
    }
    do {
      let config = try SnippetsConfig.read(path: SnippetsConfig.defaultPath)
      let vocabulary =
        try DictationVocabulary.load(config)
        ?? DictationVocabulary(words: [], replacements: DictationReplacements([]), source: nil)
      if arguments.contains("--json") {
        OutputFormat.print(json: try vocabulary.json())
      } else {
        print(vocabulary.text())
      }
    } catch {
      fail("Could not read the dictation vocabulary: \(error)")
    }
  }

  static let inputUsage = """
    Usage: nailgun dictation input [--output|-o json|yaml]

    Shows the input device dictation records from: the system's default input, which `audioInputPriority` in
    nailgun.yaml and Pick Input Device… choose.
    """

  /// `nailgun dictation input [--output|-o json|yaml]`: prints the device dictation records from.
  private static func input(_ arguments: [String]) {
    if arguments.contains("--help") || arguments.contains("-h") {
      print(inputUsage)
      return
    }
    guard arguments.allSatisfy({ $0 == "--json" }) else {
      fail(inputUsage)
    }
    let input = AudioDevices.dictationInput
    guard arguments.contains("--json") else {
      print(DictationInput.summary(input))
      return
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
      OutputFormat.print(json: try encoder.encode(input))
    } catch {
      fail("Could not encode the input device: \(error)")
    }
  }

  static let importUsage = """
    Usage: nailgun dictation import <database.sqlite>...
           nailgun dictation import [--yes]

    Merges the dictations of other databases, e.g. another machine's `dictations.sqlite`, into this one, so
    `nailgun dictation fine-tune` trains on them too: the dictations it lacks are added, the ones it has take what was
    said and the clip from the other database when they have none, and a correction made here is never replaced.
    Without a path, in a mesh, copies the database of each machine of the mesh over ssh, once confirmed (`--yes`,
    `-y`: without asking), a machine without one skipped: the hosts of the `mesh` setting, with this machine's key for
    each (`mesh pair`), and the machines linking here, through the tunnels they open (`mesh status`'s reach).
    """

  /// `nailgun dictation import <path>...`: merges other dictation databases into this machine's.
  private static func importDatabases(_ arguments: [String]) {
    if arguments.contains("--help") || arguments.contains("-h") {
      print(importUsage)
      return
    }
    if arguments.allSatisfy({ ["--yes", "-y"].contains($0) }) {
      importFromMesh(confirmed: !arguments.isEmpty)
      return
    }
    guard arguments.allSatisfy({ !$0.hasPrefix("-") }) else {
      fail(importUsage)
    }
    let paths = dictationPaths()
    do {
      let database = try DictationDatabase(path: paths.databasePath)
      for argument in arguments {
        let path = Paths.expand(argument)
        guard URL(fileURLWithPath: path).standardized.path != URL(fileURLWithPath: paths.databasePath).standardized.path
        else {
          fail("\(path) is this machine's dictation database: nothing to import")
        }
        let counts = try database.importDictations(from: path)
        print(
          "Imported \(path): \(counts.added) added, \(counts.completed) completed, \(counts.unchanged) already there")
      }
      print("\(try database.correctedCount()) dictations to train on in \(paths.databasePath)")
    } catch {
      fail("dictation import failed: \(error)")
    }
  }

  /// `nailgun dictation import [--yes]`: copies the dictation database of each host of the mesh, once `confirmed` or
  /// asked, then merges them here.
  private static func importFromMesh(confirmed: Bool) {
    let hosts: [MeshSettings.Host]
    do {
      hosts = try MeshSettings.load()?.hosts ?? []
    } catch {
      fail("\(error)")
    }
    let reach = (try? MeshCLI.fullStatus())?.reach ?? [:]
    let sources = DictationMeshImport.sources(hosts: hosts, reach: reach)
    guard !sources.isEmpty else {
      fail(
        "No machine of the mesh to copy the dictations of: no host in the setting, none linking here\n\n" + importUsage)
    }
    if !confirmed {
      do {
        guard try TerminalPrompter().confirm(DictationMeshImport.question(sources), default: false) else {
          return
        }
      } catch {
        fail("\(error), `--yes` copies them without asking")
      }
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("dictations-\(UUID().uuidString)")
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      fail("Could not make \(directory.path): \(error)")
    }
    defer { try? FileManager.default.removeItem(at: directory) }
    var copies: [String] = []
    for source in sources {
      let copy = directory.appendingPathComponent("\(source.name).sqlite").path
      print("Copying the dictations of \(source.name)…")
      switch copyDatabase(source.sshArguments, to: copy) {
      case .copied: copies.append(copy)
      case .missing: print("\(source.name) has no dictation database, skipped")
      case .failed(let reason): print("Could not copy the dictations of \(source.name): \(reason)")
      }
    }
    guard !copies.isEmpty else {
      fail("No dictation database copied")
    }
    importDatabases(copies)
  }

  private enum Copy {
    case copied
    case missing
    case failed(String)
  }

  /// Copies a dictation database to `path`, running ssh with `arguments` (`DictationMeshImport`).
  private static func copyDatabase(_ arguments: [String], to path: String) -> Copy {
    guard FileManager.default.createFile(atPath: path, contents: nil), let output = FileHandle(forWritingAtPath: path)
    else {
      return .failed("could not write \(path)")
    }
    defer { try? output.close() }
    let errors = Pipe()
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Shell.which("ssh") ?? "/usr/bin/ssh")
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = errors
    do {
      try process.run()
    } catch {
      return .failed("\(error)")
    }
    let message = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    switch process.terminationStatus {
    case 0: return .copied
    case DictationMeshImport.noDatabaseStatus: return .missing
    default: return .failed(message.trimmingCharacters(in: .whitespacesAndNewlines))
    }
  }

  /// Returns the paths of the dictation data, from the `dictation` settings.
  private static func dictationPaths() -> DictationPaths {
    let settings = YAMLSettings.merged(paths: [YAMLSettings.publicPath, YAMLSettings.privatePath])["dictation"]
      .flatMap { try? YAMLDecoder().decode(DictationSettings.self, from: $0) }
    return DictationPaths(dataDir: settings?.dataDir ?? DictationPaths.defaultDataDir)
  }

  /// `nailgun dictation list`: prints the dictations, the training data marked, and the space they take.
  private static func list(_ arguments: [String]) {
    let options: DictationListing.Options
    do {
      options = try DictationListing.parse(arguments)
    } catch {
      fail("\(error)\n\n" + DictationListing.usage)
    }
    if options.showHelp {
      print(DictationListing.usage)
      return
    }
    let paths = dictationPaths()
    do {
      var rows: [DictationDatabase.Listed] = []
      if FileManager.default.fileExists(atPath: paths.databasePath) {
        rows = try DictationDatabase(path: paths.databasePath).listed()
      }
      if options.training {
        rows = rows.filter(\.isTraining)
      }
      let totals = DictationListing.Totals(rows, databaseBytes: DictationDatabase.fileBytes(path: paths.databasePath))
      if options.json {
        OutputFormat.print(json: try DictationListing.json(rows, totals: totals))
      } else {
        print(DictationListing.render(rows, totals: totals, databasePath: paths.databasePath))
      }
    } catch {
      fail("dictation list failed: \(error)")
    }
  }

  /// Runs the fine-tuning, telling how long it should take from the last runs of its kind, then records how long it
  /// took, for the next runs' estimates and the daemon's progress.
  private static func runTimed(_ options: DictationFineTuneOptions) throws {
    let kind = DictationFineTuneEstimate.kind(evalOnly: options.evalOnly, skipSwap: options.skipSwap)
    let databasePath = options.paths.databasePath
    let seconds =
      FileManager.default.fileExists(atPath: databasePath)
      ? try DictationDatabase(path: databasePath).fineTuneRunSeconds(
        kind: kind, last: DictationFineTuneEstimate.runsAveraged) : []
    let estimate = DictationFineTuneEstimate(seconds: seconds)
    if let estimate {
      print("Fine-tuning takes \(estimate.expected).")
    }
    let started = Date()
    try runFineTuningPipeline(
      options,
      progress: { message in
        guard let estimate else {
          return message
        }
        return "[\(estimate.progress(elapsed: Date().timeIntervalSince(started)))] \(message)"
      })
    let elapsed = Date().timeIntervalSince(started)
    try DictationDatabase(path: databasePath).recordFineTuneRun(kind: kind, startedAt: started, seconds: elapsed)
    print("Took \(DictationFineTuneEstimate.duration(elapsed)).")
  }

  private static func runFineTuningPipeline(
    _ options: DictationFineTuneOptions, progress: (String) -> String
  ) throws {
    try requireCommand("uv")
    try requireCommand("ffmpeg")
    if !options.evalOnly && !options.skipSwap {
      try requireCommand("git")
      try requireCommand("xcrun")
    }

    let fm = FileManager.default
    guard fm.fileExists(atPath: options.paths.databasePath) else {
      fail("No dictations at \(options.paths.databasePath): dictate, then ⇥ to edit and ⌘⏎ to save what you said.")
    }
    if fm.fileExists(atPath: options.clipsDir) {
      try fm.removeItem(atPath: options.clipsDir)
    }
    let rawEntries = try DictationDatabase(path: options.paths.databasePath).exportCorrected(to: options.clipsDir)
    print("Exported \(rawEntries.count) corrected dictations to \(options.clipsDir)")
    let normalizedDir = (options.manifestsDir as NSString).appendingPathComponent("normalized_wavs")

    var normalizedEntries: [DictationEntry] = []
    var skipped = 0
    for entry in rawEntries {
      guard fm.fileExists(atPath: entry.audioFilepath) else {
        skipped += 1
        continue
      }
      let (wavPath, duration) = try ensure16kMono(entry.audioFilepath, normalizedDir: normalizedDir)
      normalizedEntries.append(DictationEntry(audioFilepath: wavPath, duration: duration, text: entry.text))
    }

    var replayEntries: [DictationEntry] = []
    if let replayPath = options.replayManifest {
      let replayContent = try String(contentsOfFile: replayPath, encoding: .utf8)
      replayEntries = try DictationManifest.parse(replayContent)
    }

    let split = try DictationManifest.split(
      normalizedEntries,
      valRatio: options.valRatio,
      minDuration: options.minDuration,
      maxDuration: options.maxDuration,
      seed: options.seed,
      replay: replayEntries,
      replayRatio: options.replayRatio)

    try fm.createDirectory(atPath: options.manifestsDir, withIntermediateDirectories: true)
    let trainManifestPath = (options.manifestsDir as NSString).appendingPathComponent("train_manifest.jsonl")
    let valManifestPath = (options.manifestsDir as NSString).appendingPathComponent("val_manifest.jsonl")
    try DictationManifest.encode(split.train).write(toFile: trainManifestPath, atomically: true, encoding: .utf8)
    try DictationManifest.encode(split.validation).write(toFile: valManifestPath, atomically: true, encoding: .utf8)

    let trainMin = split.train.reduce(0.0) { $0 + $1.duration } / 60.0
    let valMin = split.validation.reduce(0.0) { $0 + $1.duration } / 60.0
    print(String(format: "Prepared %d train clips (%.1f min) -> %@", split.train.count, trainMin, trainManifestPath))
    print(String(format: "Prepared %d val clips (%.1f min) -> %@", split.validation.count, valMin, valManifestPath))
    if skipped > 0 {
      print("Skipped \(skipped) missing audio entries.")
    }

    let scriptPath = try findFinetuneScript()
    var trainArgs = [
      "run", scriptPath,
      "--train-manifest", trainManifestPath,
      "--val-manifest", valManifestPath,
      "--output-dir", options.outputDir,
      "--lr", String(options.learningRate),
    ]
    let words = (try? SnippetsConfig.read(path: SnippetsConfig.defaultPath))?.vocabulary?.words ?? []
    if !words.isEmpty {
      trainArgs += ["--words"] + words
    }
    if let epochs = options.epochs {
      trainArgs += ["--epochs", String(epochs)]
    }
    if let batchSize = options.batchSize {
      trainArgs += ["--batch-size", String(batchSize)]
    }
    if options.evalOnly {
      trainArgs.append("--eval-only")
    }

    print(progress("Fine-tuning..."))
    try runChecked("uv", trainArgs)
    if options.evalOnly || options.skipSwap {
      return
    }

    try convertAndSwap(options, progress: progress)
  }

  private static func convertAndSwap(_ options: DictationFineTuneOptions, progress: (String) -> String) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: options.nemoOutputPath) else {
      fail("Expected fine-tuned NeMo archive not found: \(options.nemoOutputPath)")
    }
    guard fm.fileExists(atPath: stockModelDir) else {
      fail(
        "Stock model not found at \(stockModelDir). Enable `dictation` in nailgun.yaml so the daemon downloads it once."
      )
    }

    let mobiusDir = (options.cacheDir as NSString).appendingPathComponent("mobius")
    let parakeetDir = (mobiusDir as NSString).appendingPathComponent("models/stt/parakeet-tdt-v3-0.6b/coreml")
    if !fm.fileExists(atPath: (mobiusDir as NSString).appendingPathComponent(".git")) {
      try fm.createDirectory(atPath: options.cacheDir, withIntermediateDirectories: true)
      try runChecked("git", ["clone", "--depth", "1", mobiusRepoURL, mobiusDir])
    }

    let buildDir = (options.cacheDir as NSString).appendingPathComponent("coreml_build")
    let exportDir = (buildDir as NSString).appendingPathComponent("parakeet_coreml")
    let quantDir = (buildDir as NSString).appendingPathComponent("parakeet_coreml_quantized")
    let stagedDir = (buildDir as NSString).appendingPathComponent("staged_mlmodelc")
    if fm.fileExists(atPath: buildDir) {
      try fm.removeItem(atPath: buildDir)
    }
    try fm.createDirectory(atPath: exportDir, withIntermediateDirectories: true)
    try fm.createDirectory(atPath: stagedDir, withIntermediateDirectories: true)

    print(progress("Exporting .nemo checkpoint to CoreML packages..."))
    try runChecked("uv", ["sync"], in: parakeetDir)
    try runChecked(
      "uv",
      [
        "run", "python", "convert-parakeet.py",
        "--nemo-path", options.nemoOutputPath,
        "--output-dir", exportDir,
        "--compute-precision", "FLOAT16",
      ],
      in: parakeetDir)

    var encoderPackage = (exportDir as NSString).appendingPathComponent("parakeet_encoder.mlpackage")
    if options.quantizeEncoder {
      print(progress("Quantizing encoder (6-bit palettize) to match stock ANE footprint..."))
      try runChecked(
        "uv",
        [
          "run", "python", "quantize_coreml.py",
          "--input-dir", exportDir,
          "--output-root", quantDir,
          "--compute-units", "ALL",
          "-c", "encoder-palettize",
        ],
        in: parakeetDir)
      if let quantized = findDirectory(named: "parakeet_encoder.mlpackage", under: quantDir) {
        encoderPackage = quantized
      } else {
        print("Warning: quantized encoder not found; falling back to FP16 encoder.")
      }
    }

    print(progress("Compiling CoreML packages to .mlmodelc..."))
    let compileTmp = (buildDir as NSString).appendingPathComponent("compiled_tmp")
    try compileMLPackage(
      encoderPackage, to: (stagedDir as NSString).appendingPathComponent("Encoder.mlmodelc"), tmpDir: compileTmp)
    try compileMLPackage(
      (exportDir as NSString).appendingPathComponent("parakeet_decoder.mlpackage"),
      to: (stagedDir as NSString).appendingPathComponent("Decoder.mlmodelc"),
      tmpDir: compileTmp)
    try compileMLPackage(
      (exportDir as NSString).appendingPathComponent("parakeet_joint_decision_single_step.mlpackage"),
      to: (stagedDir as NSString).appendingPathComponent("JointDecisionv3.mlmodelc"),
      tmpDir: compileTmp)
    try compileMLPackage(
      (exportDir as NSString).appendingPathComponent("parakeet_preprocessor.mlpackage"),
      to: (stagedDir as NSString).appendingPathComponent("Preprocessor.mlmodelc"),
      tmpDir: compileTmp)

    let modelDir = options.paths.modelDir
    print(progress("Installing the fine-tuned model in \(modelDir)..."))
    if fm.fileExists(atPath: modelDir) {
      try fm.removeItem(atPath: modelDir)
    }
    try fm.copyItem(atPath: stockModelDir, toPath: modelDir)
    for bundle in ["Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc", "Preprocessor.mlmodelc"] {
      let dest = (modelDir as NSString).appendingPathComponent(bundle)
      if fm.fileExists(atPath: dest) {
        try fm.removeItem(atPath: dest)
      }
      try fm.copyItem(atPath: (stagedDir as NSString).appendingPathComponent(bundle), toPath: dest)
    }
    reloadDaemonModel()
    print("Done! nailgun's dictation now uses your fine-tuned Parakeet TDT v3 model.")
    print("Run `nailgun dictation fine-tune --restore` anytime to switch back to stock.")
  }

  /// Removes the fine-tuned model, so the daemon goes back to the stock one.
  private static func restoreStock(modelDir: String) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: modelDir) else {
      print("No fine-tuned model at \(modelDir): the stock model is already in use.")
      return
    }
    try fm.removeItem(atPath: modelDir)
    print("Removed the fine-tuned model \(modelDir)")
    reloadDaemonModel()
  }

  /// Asks the running daemon to load the dictation model again.
  private static func reloadDaemonModel() {
    guard let binary = Bundle.main.executablePath,
      (try? Shell.run(binary, ["daemon", "action", "dictation.reloadModel"])) != nil
    else {
      print("Could not reach the daemon: restart it to load the model.")
      return
    }
    print("Asked the daemon to load the model again.")
  }

  private static func compileMLPackage(_ src: String, to dest: String, tmpDir: String) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: src) else {
      fail("Missing exported CoreML package: \(src)")
    }
    if fm.fileExists(atPath: tmpDir) {
      try fm.removeItem(atPath: tmpDir)
    }
    try fm.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
    try runChecked("xcrun", ["coremlcompiler", "compile", src, tmpDir])

    let stem = ((src as NSString).lastPathComponent as NSString).deletingPathExtension
    let compiled = (tmpDir as NSString).appendingPathComponent(stem + ".mlmodelc")
    guard fm.fileExists(atPath: compiled) else {
      fail("coremlcompiler did not produce expected bundle: \(compiled)")
    }
    if fm.fileExists(atPath: dest) {
      try fm.removeItem(atPath: dest)
    }
    try fm.moveItem(atPath: compiled, toPath: dest)
  }

  private static func findDirectory(named name: String, under root: String) -> String? {
    guard let enumerator = FileManager.default.enumerator(atPath: root) else {
      return nil
    }
    for case let relative as String in enumerator {
      if (relative as NSString).lastPathComponent == name {
        return (root as NSString).appendingPathComponent(relative)
      }
    }
    return nil
  }

  private static func ensure16kMono(_ audioPath: String, normalizedDir: String) throws -> (String, Double) {
    let probeData = try Shell.run(
      "ffprobe",
      [
        "-v", "error", "-select_streams", "a:0",
        "-show_entries", "stream=sample_rate,channels:format=duration",
        "-of", "csv=p=0", audioPath,
      ])
    let probe = String(decoding: probeData, as: UTF8.self)
    let lines = probe.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    let streamFields = (lines.first ?? "").split(separator: ",")
    let sampleRate = Int(streamFields.first ?? "") ?? 0
    let channels = Int(streamFields.dropFirst().first ?? "") ?? 0
    let duration = Double(lines.last ?? "") ?? 0.0

    if sampleRate == 16000 && channels == 1 && audioPath.lowercased().hasSuffix(".wav") {
      return (audioPath, duration)
    }

    try FileManager.default.createDirectory(atPath: normalizedDir, withIntermediateDirectories: true)
    let stem = ((audioPath as NSString).lastPathComponent as NSString).deletingPathExtension
    let outPath = (normalizedDir as NSString).appendingPathComponent(stem + ".wav")
    try runChecked(
      "ffmpeg",
      [
        "-y", "-loglevel", "error", "-i", audioPath,
        "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", outPath,
      ])
    let outProbeData = try Shell.run(
      "ffprobe",
      ["-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", outPath])
    let outProbe = String(decoding: outProbeData, as: UTF8.self)
    return (outPath, Double(outProbe.trimmingCharacters(in: .whitespacesAndNewlines)) ?? duration)
  }

  private static func findFinetuneScript() throws -> String {
    let source =
      ProcessInfo.processInfo.environment["NAILGUN_SOURCE"]
      ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".nailgun").path
    let path = (source as NSString).appendingPathComponent("scripts/dictation-finetune-nemo.py")
    guard FileManager.default.fileExists(atPath: path) else {
      fail("NeMo fine-tuning script not found at \(path)")
    }
    return path
  }

  private static func requireCommand(_ name: String) throws {
    guard Shell.which(name) != nil else {
      fail("Required command not found: \(name)")
    }
  }

  private static func runChecked(_ program: String, _ arguments: [String], in directory: String? = nil) throws {
    let cwd = directory ?? FileManager.default.currentDirectoryPath
    let status = try Shell.runAttached(program, arguments, in: cwd)
    if status != 0 {
      fail("Command failed (\(status)): \(program) \(arguments.joined(separator: " "))")
    }
  }
}
