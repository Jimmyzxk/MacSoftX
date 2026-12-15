import Foundation

/// gem 只读扫描的镜像加速器
///
/// 背景：用户 gem sources 通常直连 https://rubygems.org/，国内 `gem outdated` 逐包请求可累积到 90s+。
/// 与 `NpmMirror` 同构：仅为只读扫描临时指定镜像，不改用户的 gem sources 全局配置。
public enum GemMirror: Sendable {

    /// 国内 RubyGems 镜像，按实测可用性排序
    private static let candidates = [
        "https://mirrors.cloud.tencent.com/rubygems/",
        "https://mirrors.aliyun.com/rubygems/",
        "https://gems.ruby-china.com/"
    ]

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cached: String?

    /// 返回本次扫描应使用的 gem source；探测失败时返回 nil（交回 gem 默认行为）
    public static func current() async -> String? {
        if let cached = cacheLock.withLock({ cached }) { return cached.isEmpty ? nil : cached }
        let mirror = await probe()
        cacheLock.withLock { cached = mirror ?? "" }
        return mirror
    }

    private static func probe() async -> String? {
        for candidate in candidates {
            guard let url = URL(string: candidate) else { continue }
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 1.5)
            request.httpMethod = "HEAD"
            do {
                let (_, response) = try await URLSession.shared.data(for: request)
                if let http = response as? HTTPURLResponse, (200..<500).contains(http.statusCode) { return candidate }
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
