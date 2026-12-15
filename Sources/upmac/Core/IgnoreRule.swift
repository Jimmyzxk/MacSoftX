import Foundation

public enum IgnoreScope: String, Codable, Sendable, Equatable {
    case forever
    case until
}

public struct IgnoreRule: Codable, Sendable, Equatable, Identifiable {
    public let providerId: String
    public let name: String
    public let scope: IgnoreScope
    public let until: Date?
    public let createdAt: Date
    public let identity: String?
    public let path: String?

    public var id: String { "\(providerId):\(identity ?? name)" }

    public init(providerId: String, name: String, scope: IgnoreScope, until: Date? = nil, createdAt: Date = Date(), identity: String? = nil, path: String? = nil) {
        self.providerId = providerId == "standalone" ? "apps" : providerId
        self.identity = identity
        self.path = path
        self.name = name
        self.scope = scope
        self.until = until
        self.createdAt = createdAt
    }

    public var isExpired: Bool {
        guard scope == .until, let until = until else { return false }
        return Date() >= until
    }

    init(item: UpdateItem, scope: IgnoreScope, until: Date?) {
        let key: String?
        switch item.providerId {
        case "apps": key = item.bundleId.map { "bundle:" + $0 } ?? item.externalId
        case "brew", "mas": key = item.id
        default: key = nil
        }
        self.init(providerId: item.providerId, name: item.name, scope: scope, until: until,
                  identity: key, path: item.providerId == "apps" ? item.externalId : nil)
    }

    var migrated: IgnoreRule {
        guard providerId == "standalone" else { return self }
        return IgnoreRule(providerId: "apps", name: name, scope: scope, until: until, createdAt: createdAt, identity: identity, path: path)
    }

    public func matches(item: UpdateItem) -> Bool {
        guard (providerId == "standalone" ? "apps" : providerId) == item.providerId else { return false }
        guard let identity else { return name == item.name }
        if item.providerId == "apps" {
            if identity.hasPrefix("bundle:"), let bundle = item.bundleId { return identity == "bundle:" + bundle }
            return path != nil && path == item.externalId
        }
        return identity == item.id
    }

    public func matches(inventoryItem: InventoryItem) -> Bool {
        matches(item: inventoryItem.ruleItem)
    }
}

extension InventoryItem {
    var ruleItem: UpdateItem {
        let provider: String
        let type: Kind
        var external: String?
        switch source {
        case .standalone: provider = "apps"; type = .app; external = path
        case .mas: provider = "mas"; type = .mas; external = id.hasPrefix("mas:") ? String(id.dropFirst(4)) : nil
        case .cask: provider = "brew"; type = .cask
        case .formula: provider = "brew"; type = .formula
        default: provider = sourceId; type = .cli
        }
        return UpdateItem(providerId: provider, name: name, currentVersion: version, kind: type,
                          externalId: external, caskToken: caskIdentifier, bundleId: bundleId)
    }
}

// MARK: - 过滤与快照纯函数

public enum IgnoreRuleFilter {
    /// 是否被忽略（forever 命中 或 until 未过期命中）
    public static func isIgnored(item: UpdateItem, rules: [IgnoreRule]) -> Bool {
        for rule in rules {
            if rule.isExpired { continue }
            if rule.matches(item: item) { return true }
        }
        return false
    }

    /// 过滤已忽略项
    public static func filterIgnored(items: [UpdateItem], rules: [IgnoreRule], skippedOnce: Set<String>) -> [UpdateItem] {
        items.filter { item in
            if skippedOnce.contains(item.id) { return false }
            return !isIgnored(item: item, rules: rules)
        }
    }

    /// 过期自动清理
    public static func cleaned(rules: [IgnoreRule]) -> [IgnoreRule] {
        rules.filter { !$0.isExpired }
    }
}

public enum NotificationSnapshot {
    /// 是否应发通知：只有出现新增可更新项才通知
    public static func shouldNotify(previous: Set<String>?, current: Set<String>) -> Bool {
        guard !current.isEmpty else { return false }
        guard let prev = previous else { return true }
        return !current.subtracting(prev).isEmpty
    }
}

public enum VersionSpanCheckerExtended {
    // 已在 CaskVersionChecker.swift 定义 VersionSpanChecker，此处为别名测试辅助
}
