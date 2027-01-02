#if canImport(CoreServices)
  import CoreServices
  import Foundation

  /// Calls back on `queue` (the main one by default) when files under some directories change, coalescing the changes of
  /// `latency` seconds, through FSEvents: macOS only.
  package final class FileWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: ([String]) -> Void

    /// Watches the existing directories of `paths`, recursively.
    package init(
      paths: [String], latency: Double = 0.3, queue: DispatchQueue = .main, onChange: @escaping ([String]) -> Void
    ) {
      self.onChange = onChange
      let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
      if existing.isEmpty {
        return
      }
      var context = FSEventStreamContext(
        version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
      let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
        let watcher = Unmanaged<FileWatcher>.fromOpaque(info!).takeUnretainedValue()
        let changed = (unsafeBitCast(paths, to: NSArray.self) as? [String]) ?? []
        watcher.onChange(Array(changed.prefix(count)))
      }
      stream = FSEventStreamCreate(
        kCFAllocatorDefault, callback, &context, existing as CFArray,
        FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
        FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents))
      guard let stream else {
        return
      }
      FSEventStreamSetDispatchQueue(stream, queue)
      FSEventStreamStart(stream)
    }

    /// Stops watching.
    package func stop() {
      guard let stream else {
        return
      }
      FSEventStreamStop(stream)
      FSEventStreamInvalidate(stream)
      FSEventStreamRelease(stream)
      self.stream = nil
    }

    deinit {
      stop()
    }
  }
#endif
