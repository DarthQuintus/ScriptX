import CoreServices
import Foundation

/// Meldet Änderungen an .js-Dateien (oder anderen mit `suffix`) in einem Ordner (mit Unterordnern) über FSEvents, gebündelt auf dem Haupt-Thread.
public final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void
    private let suffix: String

    public init(path: String, latency: TimeInterval = 0.4, suffix: String = ".js", onChange: @escaping () -> Void) {
        self.onChange = onChange
        self.suffix = suffix
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
            guard let info else { return }
            let paths = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            // „.X.js.icloud“ ist der Platzhalter einer nicht geladenen iCloud-Datei; Ordner ohne Endung können umbenannt worden sein.
            let watcher = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let relevant = paths.contains { p in
                let name = (p as NSString).lastPathComponent
                return name.hasSuffix(watcher.suffix) || name.hasSuffix(watcher.suffix + ".icloud") || !name.contains(".")
            }
            if relevant { watcher.onChange() }
        }
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
        stream = FSEventStreamCreate(nil, callback, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                     latency, FSEventStreamCreateFlags(flags))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
