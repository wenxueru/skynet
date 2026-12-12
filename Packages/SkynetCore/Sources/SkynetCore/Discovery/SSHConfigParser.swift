import Foundation

/// A literal host alias declared by an OpenSSH `Host` block.
public struct SSHHostDescriptor: Hashable, Sendable, Identifiable {
    public var alias: String

    public init(alias: String) {
        self.alias = alias
    }

    public var id: BackendID { BackendID("ssh:\(alias)") }
    public var displayName: String { alias }
}

public enum SSHConfigParser {
    /// Returns literal aliases in declaration order. Wildcard and negated
    /// patterns configure matching but do not represent connectable machines.
    public static func hosts(in text: String) -> [SSHHostDescriptor] {
        var seen: Set<String> = []
        var hosts: [SSHHostDescriptor] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.prefix { $0 != "#" }
            let fields = line.split(whereSeparator: \Character.isWhitespace)
            guard fields.first?.lowercased() == "host" else { continue }
            for alias in fields.dropFirst()
            where !alias.contains("*") && !alias.contains("?") && !alias.hasPrefix("!") {
                let name = String(alias)
                if seen.insert(name).inserted {
                    hosts.append(SSHHostDescriptor(alias: name))
                }
            }
        }
        return hosts
    }
}
