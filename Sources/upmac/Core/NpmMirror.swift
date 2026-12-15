import Foundation

/// npm 只读扫描的镜像加速器
///
/// 背景：用户全局 registry 通常是 https://registry.npmjs.org/，国内直连单次请求可达 10s+，
/// `npm outdated -g` 会按包逐个请求，一轮下来常超过 90 秒。这里为**只读扫描**临时指定可用镜像，
/// 不修改用户的 ~/.npmrc，也不影响 `update()` 实际安装时使用的源。
public enum NpmMirror: Sendable {

    /// 候选镜像，按国内可用性排序
    private static let candidates = [
        "https://registry.npmmirror.com",
        "https://mirrors.cloud.tencent.com/npm/",
        "https://registry.npmjs.org"
    ]

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cached: String?

    /// 返回本次扫描应使用的 registry；探测失败时返回 nil（交回 npm 默认行为）
    public static func current() async -> String? {
        if let cached = cacheLock.withLock({ cached }) { return cached.isEmpty ? nil : cached }
        let mirror = await probe()
        cacheLock.withLock { cached = mirror ?? "" }
        return mirror
    }

    private static func probe() async -> String? {
        for candidate in candidates.prefix(1) {
            guard let url = URL(string: candidate + "/-/ping") else { continue }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
            request.httpMethod = "HEAD"
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, (200..<400).contains(http.statusCode) { return candidate }
            } catch {
                if Task.isCancelled { return nil }
                continue
            }
        }
        return nil
    }

    /// 仅供测试重置缓存
    public static func resetCache() {
        cacheLock.lock()
        cached = nil
        cacheLock.unlock()
    }
}
