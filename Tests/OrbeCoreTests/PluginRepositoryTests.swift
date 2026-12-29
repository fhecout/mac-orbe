import Foundation
import Testing
@testable import OrbeCore

@Suite struct PluginRepositoryTests {
    @Test func parsesRepositoryPages() throws {
        let github = try PluginRepository.parse("https://github.com/Example/Water.git")
        #expect(github == PluginRepository(host: .github, path: "Example/Water", ref: nil, subdirectory: nil))
        #expect(github.archiveURL.absoluteString == "https://codeload.github.com/Example/Water/zip/HEAD")

        let nested = try PluginRepository.parse("https://gitlab.com/group/sub/plugin")
        #expect(nested.path == "group/sub/plugin")
        #expect(nested.archiveURL.absoluteString == "https://gitlab.com/group/sub/plugin/-/archive/HEAD/plugin-HEAD.zip")

        let bitbucket = try PluginRepository.parse("bitbucket.org/team/plugin")
        #expect(bitbucket.host == .bitbucket)
        #expect(bitbucket.archiveURL.absoluteString == "https://bitbucket.org/team/plugin/get/HEAD.zip")
    }

    @Test func parsesFolderLinksAndSSHForms() throws {
        let github = try PluginRepository.parse("https://github.com/Example/Water/tree/main/plugins/water")
        #expect(github.ref == "main")
        #expect(github.subdirectory == "plugins/water")
        #expect(github.archiveURL.absoluteString == "https://codeload.github.com/Example/Water/zip/main")

        let gitlab = try PluginRepository.parse("https://gitlab.com/group/plugin/-/tree/v1/widget")
        #expect(gitlab.ref == "v1")
        #expect(gitlab.subdirectory == "widget")

        let bitbucket = try PluginRepository.parse("https://bitbucket.org/team/plugin/src/master/widget")
        #expect(bitbucket.ref == "master")
        #expect(bitbucket.subdirectory == "widget")

        #expect(try PluginRepository.parse("git@github.com:Example/Water.git").path == "Example/Water")
        #expect(try PluginRepository.parse("ssh://git@gitlab.com/group/plugin.git").host == .gitlab)
    }

    @Test(arguments: [
        "https://example.com/owner/repo",
        "http://github.com/owner/repo",
        "https://github.com/owner",
        "https://github.com/owner/repo/blob/main/main.js",
        "https://user:pass@github.com/owner/repo",
        "https://github.com/owner/repo?download=1",
        "https://github.com/owner/../secret",
        "https://bitbucket.org/team/plugin/extra",
        "file:///tmp/repo",
    ])
    func rejectsUnsafeOrAmbiguousAddresses(_ text: String) {
        #expect(throws: PluginError.self) { try PluginRepository.parse(text) }
    }
}

@Suite struct PluginArchiveTests {
    @Test func findsThePluginInsideTheDownloadedFolder() throws {
        let box = try Sandbox()
        let zip = try zipData([
            "water-main/README.md": Data("readme".utf8),
            "water-main/plugin/manifest.json": manifestJSON(),
            "water-main/plugin/main.js": Data("1".utf8),
        ])
        let folder = box.url.appendingPathComponent("out")
        try PluginArchive.extract(zip, to: folder)
        let found = try PluginArchive.plugins(in: folder, subdirectory: nil)
        #expect(found.count == 1)
        #expect(try PluginPackage.read(at: found[0]).manifest.id == "com.example.demo")
        #expect(try PluginArchive.plugins(in: folder, subdirectory: "plugin").count == 1)
    }

    @Test func listsSeveralPlugins() throws {
        let box = try Sandbox()
        let zip = try zipData([
            "repo/one/manifest.json": manifestJSON(["id": "com.example.one"]),
            "repo/one/main.js": Data("1".utf8),
            "repo/two/manifest.json": manifestJSON(["id": "com.example.two"]),
            "repo/two/main.js": Data("2".utf8),
        ])
        let folder = box.url.appendingPathComponent("out")
        try PluginArchive.extract(zip, to: folder)
        #expect(try PluginArchive.plugins(in: folder, subdirectory: nil).map(\.lastPathComponent) == ["one", "two"])
    }

    @Test func rejectsTraversalSymlinksAndBombs() throws {
        #expect(throws: PluginError.self) { try PluginArchive.inspect(zipData(["../escape.txt": Data("x".utf8)])) }
        #expect(throws: PluginError.self) { try PluginArchive.inspect(zipData(["/tmp/escape.txt": Data("x".utf8)])) }
        #expect(throws: PluginError.self) { try PluginArchive.inspect(zipData(["link": Data("/etc/hosts".utf8)], symlink: true)) }
        #expect(throws: PluginError.self) { try PluginArchive.inspect(Data("not a zip".utf8)) }
    }

    @Test func refusesAFolderOutsideTheRepository() throws {
        let box = try Sandbox()
        _ = try box.plugin("plugin")
        #expect(throws: PluginError.self) { try PluginArchive.plugins(in: box.url, subdirectory: "../plugin") }
    }
}

/// Builds a stored (uncompressed) zip. Enough for the inspector and for `ditto`.
private func zipData(_ files: [String: Data], symlink: Bool = false) throws -> Data {
    var local = Data()
    var central = Data()
    var offset = 0
    for (name, body) in files.sorted(by: { $0.key < $1.key }) {
        let nameData = Data(name.utf8)
        var header = Data()
        header.append(contentsOf: u32(0x0403_4b50) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0))
        header.append(contentsOf: u32(0) + u32(UInt32(body.count)) + u32(UInt32(body.count)))
        header.append(contentsOf: u16(UInt16(nameData.count)) + u16(0))
        header.append(nameData)
        header.append(body)
        local.append(header)

        var entry = Data()
        let mode: UInt32 = symlink ? 0xA1FF : 0x81A4
        entry.append(contentsOf: u32(0x0201_4b50) + u16(0x0314) + u16(20) + u16(0) + u16(0) + u16(0) + u16(0))
        entry.append(contentsOf: u32(0) + u32(UInt32(body.count)) + u32(UInt32(body.count)))
        entry.append(contentsOf: u16(UInt16(nameData.count)) + u16(0) + u16(0) + u16(0) + u16(0))
        entry.append(contentsOf: u32(mode << 16) + u32(UInt32(offset)))
        entry.append(nameData)
        central.append(entry)
        offset += header.count
    }
    var end = Data()
    end.append(contentsOf: u32(0x0605_4b50) + u16(0) + u16(0))
    end.append(contentsOf: u16(UInt16(files.count)) + u16(UInt16(files.count)))
    end.append(contentsOf: u32(UInt32(central.count)) + u32(UInt32(local.count)) + u16(0))
    return local + central + end
}

private func u16(_ value: UInt16) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
private func u32(_ value: UInt32) -> [UInt8] {
    [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8(value >> 24)]
}
