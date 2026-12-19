import Foundation
import MinigunCore
import NailgunCore

/// `nailgun dictation fine-tune [options]`: prepares manifests, fine-tunes Parakeet TDT v3 with NeMo,
/// converts to FluidAudio CoreML, and swaps into MacParakeet's local cache.
enum DictationCommand {
  private static let mobiusRepoURL = "https://github.com/FluidInference/mobius.git"
  private static let macParakeetApp = "/Applications/MacParakeet.app"
  private static let macParakeetCLI = "/Applications/MacParakeet.app/Contents/MacOS/macparakeet-cli"
  private static let fluidAudioModelsDir = Paths.expand("~/Library/Application Support/FluidAudio/Models")
  private static let targetModelDir = fluidAudioModelsDir + "/parakeet-tdt-0.6b-v3"
  private static let backupModelDir = fluidAudioModelsDir + "/parakeet-tdt-0.6b-v3.stock-backup"

  static func run(_ arguments: [String]) {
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
        try restoreStock(vocabularyPath: options.vocabularyPath)
        return
      }
      try runFineTuningPipeline(options)
    } catch {
      fail("dictation fine-tune failed: \(error)")
    }
  }

  private static func runFineTuningPipeline(_ options: DictationFineTuneOptions) throws {
    try requireCommand("uv")
    try requireCommand("ffmpeg")
    if !options.evalOnly && !options.skipSwap {
      try requireCommand("git")
      try requireCommand("xcrun")
    }

    let fm = FileManager.default
    guard fm.fileExists(atPath: options.rawManifestPath) else {
      fail("Raw manifest not found at \(options.rawManifestPath). Record audio clips there or pass --data-dir.")
    }

    let rawContent = try String(contentsOfFile: options.rawManifestPath, encoding: .utf8)
    let rawEntries = try DictationManifest.parse(rawContent)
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
      "--vocabulary", options.vocabularyPath,
    ]
    if let epochs = options.epochs {
      trainArgs += ["--epochs", String(epochs)]
    }
    if let batchSize = options.batchSize {
      trainArgs += ["--batch-size", String(batchSize)]
    }
    if options.evalOnly {
      trainArgs.append("--eval-only")
    }

    try runChecked("uv", trainArgs)
    if options.evalOnly || options.skipSwap {
      return
    }

    try convertAndSwap(options)
  }

  private static func convertAndSwap(_ options: DictationFineTuneOptions) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: options.nemoOutputPath) else {
      fail("Expected fine-tuned NeMo archive not found: \(options.nemoOutputPath)")
    }
    guard fm.fileExists(atPath: targetModelDir) else {
      fail(
        "MacParakeet v3 cache not found at \(targetModelDir). Open MacParakeet once to download parakeet-tdt-0.6b-v3.")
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

    print("Exporting .nemo checkpoint to CoreML packages...")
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
      print("Quantizing encoder (6-bit palettize) to match stock ANE footprint...")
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

    print("Compiling CoreML packages to .mlmodelc...")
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

    stopMacParakeet()
    if !fm.fileExists(atPath: backupModelDir) {
      print("Backing up stock MacParakeet model to \(backupModelDir)...")
      try fm.copyItem(atPath: targetModelDir, toPath: backupModelDir)
    }

    print("Swapping compiled .mlmodelc bundles into \(targetModelDir)...")
    for bundle in ["Encoder.mlmodelc", "Decoder.mlmodelc", "JointDecisionv3.mlmodelc", "Preprocessor.mlmodelc"] {
      let dest = (targetModelDir as NSString).appendingPathComponent(bundle)
      if fm.fileExists(atPath: dest) {
        try fm.removeItem(atPath: dest)
      }
      try fm.copyItem(atPath: (stagedDir as NSString).appendingPathComponent(bundle), toPath: dest)
    }

    configureAndStartMacParakeet(vocabularyPath: options.vocabularyPath)
    print("Done! MacParakeet is running your fine-tuned Parakeet TDT v3 model.")
    print("Run `nailgun dictation fine-tune --restore` anytime to switch back to stock.")
  }

  private static func restoreStock(vocabularyPath: String) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: backupModelDir) else {
      fail("No stock backup found at \(backupModelDir)")
    }
    stopMacParakeet()
    if fm.fileExists(atPath: targetModelDir) {
      try fm.removeItem(atPath: targetModelDir)
    }
    try fm.copyItem(atPath: backupModelDir, toPath: targetModelDir)
    print("Restored stock model to \(targetModelDir)")
    configureAndStartMacParakeet(vocabularyPath: vocabularyPath)
  }

  private static func stopMacParakeet() {
    guard isMacParakeetRunning() else {
      return
    }
    print("Quitting MacParakeet...")
    _ = try? Shell.run("osascript", ["-e", "tell application \"MacParakeet\" to quit"])
    for _ in 0..<10 {
      if !isMacParakeetRunning() {
        return
      }
      Thread.sleep(forTimeInterval: 1.0)
    }
    _ = try? Shell.run("pkill", ["-x", "MacParakeet"])
    Thread.sleep(forTimeInterval: 1.0)
  }

  private static func isMacParakeetRunning() -> Bool {
    return (try? Shell.run("pgrep", ["-x", "MacParakeet"])) != nil
  }

  private static func configureAndStartMacParakeet(vocabularyPath: String) {
    let fm = FileManager.default
    let cli = Shell.which("macparakeet-cli") ?? (fm.isExecutableFile(atPath: macParakeetCLI) ? macParakeetCLI : nil)
    if let cli {
      print("Configuring MacParakeet (parakeet-v3)...")
      _ = try? Shell.run(cli, ["config", "set", "speech-engine", "parakeet"])
      _ = try? Shell.run(cli, ["config", "set", "parakeet-model", "v3"])
      _ = try? Shell.run(cli, ["config", "set", "custom-vocabulary-boosting", "off"])
      if fm.fileExists(atPath: vocabularyPath) {
        _ = try? Shell.run(cli, ["vocab", "import", "--input", vocabularyPath, "--policy", "replace"])
      }
    }
    if fm.fileExists(atPath: macParakeetApp) {
      print("Launching MacParakeet...")
      _ = try? Shell.run("open", ["-a", macParakeetApp])
    }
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
