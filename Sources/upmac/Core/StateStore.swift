import Foundation
import Darwin

/// 固定锁文件不会随 JSON 原子替换而换 inode。所有进程按相同顺序加锁。
public final class StateStore: @unchecked Sendable {
    public static let shared = StateStore()
    private let lock = NSLock()
    private var writeError: String?
    private init() {}

    public static var lastWriteError: String? {
        shared.lock.withLock { shared.writeError }
    }

    @discardableResult
    public static func update(_ mutate: (inout [String: Any]) throws -> Void) -> Result<Void, Error> {
        update(at: AppScanService.defaultStatePath, mutate)
    }

    public static func read() -> [String: Any] { read(at: AppScanService.defaultStatePath) }

    @discardableResult
    public static func update(at path: String, _ mutate: (inout [String: Any]) throws -> Void) -> Result<Void, Error> {
        shared.lock.withLock {
            do {
                try withFileLock(path, mode: LOCK_EX) {
                    let current = try dictionary(path)
                    var root = try current ?? dictionary(path + ".bak") ?? [:]
                    try mutate(&root)
                    guard JSONSerialization.isValidJSONObject(root) else { throw CocoaError(.propertyListWriteInvalid) }
                    let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
                    if current == nil && FileManager.default.fileExists(atPath: path) {
                        try FileManager.default.moveItem(atPath: path, toPath: path + ".corrupt-" + UUID().uuidString)
                    }
                    for target in [path, path + ".bak"] {
                        try data.write(to: URL(fileURLWithPath: target), options: .atomic)
                        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target)
                    }
                }
                shared.writeError = nil
                return .success(())
            } catch {
                shared.writeError = error.localizedDescription
                return .failure(error)
            }
        }
    }

    public static func read(at path: String) -> [String: Any] {
        shared.lock.withLock {
            (try? withFileLock(path, mode: LOCK_SH) {
                (try? dictionary(path)) ?? (try? dictionary(path + ".bak")) ?? [:]
            }) ?? [:]
        }
    }

    // IO 失败时禁止将不可读的主文件当作损坏 JSON 覆盖。
    private static func dictionary(_ path: String) throws -> [String: Any]? {
        do {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    private static func withFileLock<T>(_ path: String, mode: Int32, body: () throws -> T) throws -> T {
        let dir = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { close(fd) }
        while flock(fd, mode) != 0 {
            if errno != EINTR { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        }
        return try body()
    }
}
