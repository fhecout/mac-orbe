import Foundation

/// A public GitHub, GitLab or Bitbucket repository that may contain a plugin.
struct PluginRepository: Equatable {
    enum Host: String, Equatable {
        case github, gitlab, bitbucket

        var site: String {
            switch self {
            case .github: return "github.com"
            case .gitlab: return "gitlab.com"
            case .bitbucket: return "bitbucket.org"
            }
        }

        /// Hosts allowed to answer the download, including the archive redirect used by GitHub.
        var downloadHosts: Set<String> {
            switch self {
            case .github: return ["github.com", "codeload.github.com"]
            case .gitlab: return ["gitlab.com"]
            case .bitbucket: return ["bitbucket.org"]
            }
        }
    }

    var host: Host
    /// `owner/repo`, or a GitLab path that may include groups.
    var path: String
    /// Branch, tag or commit. Nil means the default branch.
    var ref: String?
    /// Folder inside the repository. Nil means "find the plugin".
    var subdirectory: String?

    var pageURL: String {
        var text = "https://\(host.site)/\(path)"
        if let ref { text += host == .bitbucket ? "/src/\(ref)" : (host == .gitlab ? "/-/tree/\(ref)" : "/tree/\(ref)") }
        if let subdirectory { text += "/\(subdirectory)" }
        return text
    }

    /// Archive of the requested revision. `HEAD` is the default branch on all three sites.
    var archiveURL: URL {
        let revision = ref ?? "HEAD"
        let name = path.split(separator: "/").last.map(String.init) ?? path
        switch host {
        case .github:
            return URL(string: "https://codeload.github.com/\(path)/zip/\(revision)")!
        case .gitlab:
            return URL(string: "https://gitlab.com/\(path)/-/archive/\(revision)/\(name)-\(revision).zip")!
        case .bitbucket:
            return URL(string: "https://bitbucket.org/\(path)/get/\(revision).zip")!
        }
    }

    static func parse(_ text: String) throws -> PluginRepository {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 400 else { throw PluginError("Cole o endereço do repositório.") }
        guard trimmed.unicodeScalars.allSatisfy({ !$0.properties.isBidiControl && $0.properties.generalCategory != .control }) else {
            throw PluginError("O endereço tem caracteres que não são aceitos.")
        }
        let normalized = try normalize(trimmed)
        guard let url = URL(string: normalized), url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil, url.query == nil, url.fragment == nil, let hostName = url.host?.lowercased() else {
            throw PluginError("Use um endereço https de um repositório público no GitHub, no GitLab ou no Bitbucket.")
        }
        guard let host = Host(site: hostName) else {
            throw PluginError("Só aceito repositórios públicos do GitHub, do GitLab e do Bitbucket.")
        }
        let parts = url.path.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        return try split(host: host, parts: parts)
    }

    /// Turns `git@host:owner/repo.git` and `ssh://git@host/owner/repo` into the https page. No SSH connection is made.
    private static func normalize(_ text: String) throws -> String {
        if text.hasPrefix("git@"), let colon = text.firstIndex(of: ":") {
            let host = String(text[text.index(text.startIndex, offsetBy: 4)..<colon])
            let path = String(text[text.index(after: colon)...])
            return "https://\(host)/\(path)"
        }
        if text.hasPrefix("ssh://git@") { return "https://" + text.dropFirst("ssh://git@".count) }
        if text.hasPrefix("http://") { throw PluginError("O endereço precisa começar com https://.") }
        if !text.contains("://") { return "https://" + text }
        return text
    }

    private static func split(host: Host, parts: [String]) throws -> PluginRepository {
        var parts = parts
        if let last = parts.last, last.hasSuffix(".git") { parts[parts.count - 1] = String(last.dropLast(4)) }
        guard parts.count >= 2, parts.allSatisfy(isSegment) else {
            throw PluginError("O endereço precisa ter o dono e o nome do repositório.")
        }
        let marker: String
        switch host {
        case .github: marker = "tree"
        case .gitlab: marker = "-"
        case .bitbucket: marker = "src"
        }
        guard let index = parts.firstIndex(of: marker) else {
            // GitHub and Bitbucket repositories are always owner/name. GitLab may include groups.
            guard host == .gitlab || parts.count == 2 else {
                throw PluginError("Use o endereço do repositório, ou um link para a pasta do plugin.")
            }
            return PluginRepository(host: host, path: parts.joined(separator: "/"), ref: nil, subdirectory: nil)
        }
        let repoParts: [String]
        let rest: [String]
        if host == .gitlab {
            guard index >= 2, parts.indices.contains(index + 1), parts[index + 1] == "tree" else {
                throw PluginError("Use o endereço da página do repositório, ou um link /-/tree/ da pasta do plugin.")
            }
            repoParts = Array(parts[..<index])
            rest = Array(parts[(index + 2)...])
        } else {
            guard index >= 2 else { throw PluginError("O endereço precisa ter o dono e o nome do repositório.") }
            repoParts = Array(parts[..<index])
            rest = Array(parts[(index + 1)...])
        }
        guard host != .bitbucket || repoParts.count == 2 else { throw PluginError("O endereço do Bitbucket está incompleto.") }
        guard let ref = rest.first, isRef(ref) else { throw PluginError("O nome da branch ou da tag não é aceito.") }
        let folder = rest.dropFirst().joined(separator: "/")
        return PluginRepository(host: host, path: repoParts.joined(separator: "/"), ref: ref,
                                subdirectory: folder.isEmpty ? nil : folder)
    }

    private static func isSegment(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 100 && text != "." && text != ".."
            && text.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-")).contains($0) }
    }

    /// Slashes are refused: in a page URL they cannot be told apart from the folder that follows.
    private static func isRef(_ text: String) -> Bool {
        isSegment(text) && text.count <= 80
    }
}

private extension PluginRepository.Host {
    init?(site: String) {
        switch site {
        case "github.com", "www.github.com": self = .github
        case "gitlab.com", "www.gitlab.com": self = .gitlab
        case "bitbucket.org", "www.bitbucket.org": self = .bitbucket
        default: return nil
        }
    }
}
