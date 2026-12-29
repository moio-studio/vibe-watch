import AppKit
import Darwin

/// Single-instance advisory lock dropped automatically by macOS on exit or crash.
final class Instance {
    private var descriptor: Int32 = -1
    private let directory: URL

    static let bundleID = "studio.moio.vibewatch"

    init(
        directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Instance.bundleID)
    ) {
        self.directory = directory
    }

    func acquire() -> Bool {
        if descriptor >= 0 { return true }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700])
        } catch { return false }
        let path = directory.appendingPathComponent("instance").path
        let fd = Darwin.open(path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return false }
        var item = stat()
        guard fstat(fd, &item) == 0, item.st_uid == getuid(), (item.st_mode & S_IFMT) == S_IFREG,
            flock(fd, LOCK_EX | LOCK_NB) == 0
        else {
            Darwin.close(fd)
            return false
        }
        descriptor = fd
        return true
    }

    func activateOwner() {
        if let owner = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID)
            .first(where: { $0.processIdentifier != getpid() && !$0.isTerminated }),
            let url = owner.bundleURL
        {
            let options = NSWorkspace.OpenConfiguration()
            options.createsNewApplicationInstance = false
            NSWorkspace.shared.openApplication(at: url, configuration: options)
        }
    }

    deinit { if descriptor >= 0 { Darwin.close(descriptor) } }
}
