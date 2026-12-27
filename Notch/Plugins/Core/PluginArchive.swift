import Foundation

/// Checks a downloaded zip before anything is written to disk, then finds the plugin folders inside it.
enum PluginArchive {
    static let downloadLimit = 8 * 1024 * 1024
    static let unpackedLimit = 20 * 1024 * 1024
    static let entryLimit = 2_000
    static let searchDepth = 4

    /// Rejects zip bombs, path traversal and symbolic links. Does not extract.
    static func inspect(_ data: Data) throws {
        guard data.count >= 22, data.starts(with: [0x50, 0x4B]) else { throw PluginError("O repositório não devolveu um arquivo zip.") }
        guard data.count <= downloadLimit else { throw PluginError("O repositório é grande demais (máximo de 8 MB).") }
        let end = try endOfCentralDirectory(data)
        guard end.entries <= entryLimit else { throw PluginError("O repositório tem arquivos demais.") }
        var offset = end.directory
        var unpacked = 0
        for _ in 0..<end.entries {
            let entry = try centralEntry(data, at: &offset)
            try check(name: entry.name, mode: entry.mode)
            unpacked += entry.size
            guard unpacked <= unpackedLimit else { throw PluginError("O repositório descompactado passa de 20 MB.") }
        }
    }

    /// Extracts with `ditto`, which is part of macOS, into an empty folder. The zip is inspected again first.
    static func extract(_ data: Data, to folder: URL) throws {
        try inspect(data)
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let zip = folder.appendingPathComponent("repository.zip")
        try data.write(to: zip)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zip.path, folder.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try? files.removeItem(at: zip)
        guard process.terminationStatus == 0 else { throw PluginError("Não consegui abrir o arquivo do repositório.") }
        try rejectLinks(in: folder)
    }

    /// Plugin folders: the one named in the URL, or every folder that has `manifest.json` and `main.js`.
    static func plugins(in root: URL, subdirectory: String?) throws -> [URL] {
        let base = try contentRoot(root)
        if let subdirectory {
            let folder = try safeFolder(base, subdirectory)
            guard isPlugin(folder) else { throw PluginError("A pasta \(subdirectory) não tem manifest.json e main.js.") }
            return [folder]
        }
        if isPlugin(base) { return [base] }
        var found: [URL] = []
        try collect(base, depth: 0, into: &found)
        guard !found.isEmpty else { throw PluginError("Não encontrei um plugin neste repositório. Ele precisa ter manifest.json e main.js.") }
        return found.sorted { $0.path < $1.path }
    }

    // MARK: - Zip

    private struct DirectoryEnd { var entries: Int; var directory: Int }
    private struct Entry { var name: String; var size: Int; var mode: UInt16 }

    private static func endOfCentralDirectory(_ data: Data) throws -> DirectoryEnd {
        let start = max(0, data.count - 22 - 65_535)
        var index = data.count - 22
        while index >= start {
            if u32(data, index) == 0x0605_4b50 {
                let entries = Int(u16(data, index + 10))
                let size = Int(u32(data, index + 12))
                let directory = Int(u32(data, index + 16))
                guard u16(data, index + 4) == 0, u16(data, index + 6) == 0, Int(u16(data, index + 8)) == entries,
                      directory >= 0, size >= 0, directory + size <= index else {
                    throw PluginError("O arquivo do repositório está incompleto ou dividido.")
                }
                return DirectoryEnd(entries: entries, directory: directory)
            }
            index -= 1
        }
        throw PluginError("O arquivo do repositório está incompleto.")
    }

    private static func centralEntry(_ data: Data, at offset: inout Int) throws -> Entry {
        guard offset + 46 <= data.count, u32(data, offset) == 0x0201_4b50 else { throw PluginError("O arquivo do repositório está corrompido.") }
        let flags = u16(data, offset + 8)
        let method = u16(data, offset + 10)
        let size = Int(u32(data, offset + 24))
        let nameLength = Int(u16(data, offset + 28))
        let extra = Int(u16(data, offset + 30))
        let comment = Int(u16(data, offset + 32))
        let mode = UInt16(u32(data, offset + 38) >> 16)
        let nameStart = offset + 46
        guard flags & 0x1 == 0 else { throw PluginError("O repositório veio protegido por senha.") }
        guard method == 0 || method == 8 else { throw PluginError("O arquivo do repositório usa uma compressão que não é aceita.") }
        guard size != 0xFFFF_FFFF, nameStart + nameLength + extra + comment <= data.count,
              let name = String(data: data[nameStart..<(nameStart + nameLength)], encoding: .utf8) else {
            throw PluginError("O arquivo do repositório está corrompido.")
        }
        offset = nameStart + nameLength + extra + comment
        return Entry(name: name, size: size, mode: mode)
    }

    private static func check(name: String, mode: UInt16) throws {
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        let trimmed = name.hasSuffix("/") ? Array(parts.dropLast()) : parts
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0"),
              trimmed.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 200 }) else {
            throw PluginError("O repositório tem um caminho de arquivo que não é aceito.")
        }
        // Unix mode lives in the high bits. A missing mode is treated as a regular file and checked again after extraction.
        if mode & 0xF000 == 0xA000 { throw PluginError("O repositório tem um atalho simbólico, que não é aceito.") }
    }

    private static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
    }

    // MARK: - Folders

    private static func rejectLinks(in folder: URL) throws {
        let files = FileManager.default
        guard let enumerator = files.enumerator(at: folder, includingPropertiesForKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey],
                                                options: []) else { return }
        var unpacked = 0
        var count = 0
        for case let url as URL in enumerator {
            count += 1
            guard count <= entryLimit + 1 else { throw PluginError("O repositório tem arquivos demais.") }
            let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
            if values.isSymbolicLink == true { throw PluginError("O repositório tem um atalho simbólico, que não é aceito.") }
            if values.isRegularFile == true { unpacked += values.fileSize ?? 0 }
            guard unpacked <= unpackedLimit else { throw PluginError("O repositório descompactado passa de 20 MB.") }
        }
    }

    /// Hosting sites wrap the files in a single folder named after the repository and the revision.
    private static func contentRoot(_ root: URL) throws -> URL {
        let children = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                                   options: [.skipsHiddenFiles])
            .filter { $0.lastPathComponent != "repository.zip" }
        if children.count == 1, (try? children[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return children[0]
        }
        return root
    }

    private static func safeFolder(_ root: URL, _ subdirectory: String) throws -> URL {
        let parts = subdirectory.split(separator: "/").map(String.init)
        guard !parts.isEmpty, parts.allSatisfy({ $0 != "." && $0 != ".." && !$0.contains("\\") }) else {
            throw PluginError("A pasta indicada no endereço não é aceita.")
        }
        var folder = root
        for part in parts { folder.appendPathComponent(part, isDirectory: true) }
        let resolved = folder.standardizedFileURL.path
        guard resolved == root.standardizedFileURL.path || resolved.hasPrefix(root.standardizedFileURL.path + "/") else {
            throw PluginError("A pasta indicada no endereço não é aceita.")
        }
        return folder
    }

    private static func isPlugin(_ folder: URL) -> Bool {
        let files = FileManager.default
        return ["manifest.json", "main.js"].allSatisfy { name in
            var isDirectory: ObjCBool = false
            let path = folder.appendingPathComponent(name).path
            return files.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
                && (try? files.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeRegular
        }
    }

    private static func collect(_ folder: URL, depth: Int, into found: inout [URL]) throws {
        guard depth < searchDepth else { return }
        let children = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                                   options: [.skipsHiddenFiles])
        for child in children {
            let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
            if isPlugin(child) { found.append(child) } else { try collect(child, depth: depth + 1, into: &found) }
            guard found.count <= 20 else { throw PluginError("O repositório tem plugins demais para instalar de uma vez.") }
        }
    }
}
