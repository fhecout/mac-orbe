import AppKit
import SwiftUI
import QuickLookThumbnailing
import QuickLookUI
import UniformTypeIdentifiers

struct TrayItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case file, link, text }
    var id = UUID()
    var kind: Kind
    /// Referência (bookmark) ao arquivo original. O arquivo nunca é copiado nem movido.
    var bookmark: Data?
    var path: String?
    var text: String?
    var added = Date()
}

/// Bandeja temporária. Guarda apenas referências aos arquivos originais.
/// Remover um item da bandeja NUNCA apaga nem move o arquivo de verdade.
final class FileService: NSObject, ObservableObject, QLPreviewPanelDataSource {
    @Published private(set) var items: [TrayItem] = []
    @Published private(set) var thumbnails: [UUID: NSImage] = [:]
    private var previewURLs: [URL] = []
    private weak var manager: NotchManager?

    override init() {
        super.init()
        items = JSONStore.load([TrayItem].self, "tray") ?? []
    }

    func attach(_ manager: NotchManager) {
        self.manager = manager
        manager.onDrop = { [weak self] providers in self?.receive(providers) }
    }

    private func save() { JSONStore.save(items, "tray") }

    // MARK: - Entrada

    func receive(_ providers: [NSItemProvider]) {
        let group = DispatchGroup()
        var incoming: [TrayItem] = []
        let lock = NSLock()
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url, url.isFileURL, let item = FileService.makeFileItem(url) {
                        lock.lock(); incoming.append(item); lock.unlock()
                    }
                    group.leave()
                }
            } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        lock.lock(); incoming.append(TrayItem(kind: .link, text: url.absoluteString)); lock.unlock()
                    }
                    group.leave()
                }
            } else if p.canLoadObject(ofClass: NSString.self) {
                group.enter()
                _ = p.loadObject(ofClass: NSString.self) { value, _ in
                    if let s = value as? String, !s.isEmpty {
                        let isLink = s.hasPrefix("http://") || s.hasPrefix("https://")
                        lock.lock(); incoming.append(TrayItem(kind: isLink ? .link : .text, text: String(s.prefix(20_000)))); lock.unlock()
                    }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self, !incoming.isEmpty else {
                self?.manager?.close(force: true)
                return
            }
            let existing = Set(self.items.compactMap(\.path))
            let fresh = incoming.filter { $0.path == nil || !existing.contains($0.path!) }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                self.items.insert(contentsOf: fresh, at: 0)
            }
            self.save()
            self.manager?.dropPulse += 1
            self.manager?.open(showing: .fileTray)
        }
    }

    static func makeFileItem(_ url: URL) -> TrayItem? {
        let bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        return TrayItem(kind: .file, bookmark: bookmark, path: url.path)
    }

    // MARK: - Leitura

    /// Resolve a referência; devolve nil se o arquivo foi movido para um lugar inalcançável ou apagado.
    func url(for item: TrayItem) -> URL? {
        guard item.kind == .file else { return item.kind == .link ? item.text.flatMap(URL.init(string:)) : nil }
        if let data = item.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        if let path = item.path, FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        return nil
    }

    func isAvailable(_ item: TrayItem) -> Bool { item.kind != .file || url(for: item) != nil }

    func name(for item: TrayItem) -> String {
        switch item.kind {
        case .file: return url(for: item)?.lastPathComponent ?? (item.path.map { ($0 as NSString).lastPathComponent } ?? "Arquivo")
        case .link: return item.text.flatMap { URL(string: $0)?.host } ?? "Link"
        case .text: return item.text.map { String($0.prefix(40)) } ?? "Texto"
        }
    }

    func loadThumbnail(for item: TrayItem) {
        guard thumbnails[item.id] == nil, item.kind == .file, let url = url(for: item) else { return }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 96, height: 96),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .all)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
            let image = rep?.nsImage ?? NSWorkspace.shared.icon(forFile: url.path)
            DispatchQueue.main.async { self?.thumbnails[item.id] = image }
        }
    }

    // MARK: - Ações (nenhuma altera o arquivo original)

    func remove(_ item: TrayItem) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { items.removeAll { $0.id == item.id } }
        thumbnails[item.id] = nil
        save()
    }

    func clear() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { items.removeAll() }
        thumbnails.removeAll()
        save()
    }

    func open(_ item: TrayItem) {
        if let url = url(for: item) { NSWorkspace.shared.open(url) }
    }

    func revealInFinder(_ item: TrayItem) {
        if let url = url(for: item), url.isFileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    func copyPath(_ item: TrayItem) {
        guard let url = url(for: item) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.isFileURL ? url.path : url.absoluteString, forType: .string)
    }

    func copy(_ item: TrayItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if item.kind == .text, let t = item.text {
            pb.setString(t, forType: .string)
        } else if let url = url(for: item) {
            pb.writeObjects([url as NSURL])
        }
    }

    func share(_ item: TrayItem, airDrop: Bool = false) {
        var objects: [Any] = []
        if item.kind == .text, let t = item.text { objects = [t] } else if let url = url(for: item) { objects = [url] }
        guard !objects.isEmpty else { return }
        if airDrop, let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: objects) {
            service.perform(withItems: objects)
            return
        }
        guard let view = manager?.panel?.contentView else { return }
        let picker = NSSharingServicePicker(items: objects)
        let loc = view.convert(view.window?.mouseLocationOutsideOfEventStream ?? .zero, from: nil)
        picker.show(relativeTo: NSRect(x: loc.x, y: loc.y, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    func quickLook(_ item: TrayItem) {
        guard let url = url(for: item), url.isFileURL, let panel = QLPreviewPanel.shared() else { return }
        previewURLs = [url]
        panel.dataSource = self
        panel.reloadData()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { previewURLs[index] as NSURL }

    // MARK: - Solta e faz (sempre cria um arquivo novo ao lado; o original fica como está)

    func isImage(_ item: TrayItem) -> Bool {
        guard item.kind == .file, let url = url(for: item) else { return false }
        return UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    /// Cria uma cópia menor da imagem (lado maior com até 1600 pixels) na mesma pasta.
    func shrink(_ item: TrayItem) {
        guard let source = url(for: item), source.isFileURL else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FileService.makeSmaller(source)
            DispatchQueue.main.async { self.finish(result, from: source, done: "Imagem menor criada", failed: "Não consegui diminuir esta imagem") }
        }
    }

    /// Cria um .zip do arquivo ou da pasta, na mesma pasta.
    func zip(_ item: TrayItem) {
        guard let source = url(for: item), source.isFileURL else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let target = FileService.freeName(source.deletingPathExtension().lastPathComponent, ext: "zip", in: source.deletingLastPathComponent())
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            p.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, target.path]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            let ok = (try? p.run()) != nil
            if ok { p.waitUntilExit() }
            let result = ok && p.terminationStatus == 0 && FileManager.default.fileExists(atPath: target.path) ? target : nil
            DispatchQueue.main.async { self.finish(result, from: source, done: "Zip criado", failed: "Não consegui criar o zip") }
        }
    }

    private func finish(_ result: URL?, from source: URL, done: String, failed: String) {
        guard let result, let item = FileService.makeFileItem(result) else {
            manager?.present(TemporaryActivity(symbol: "exclamationmark.triangle.fill", tint: NotchColors.orange, title: failed, duration: 4))
            return
        }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { items.insert(item, at: 0) }
        save()
        manager?.dropPulse += 1
        OrbeState.shared.cheer(for: 4)
        let before = FileService.byteCount(source), after = FileService.byteCount(result)
        let f = ByteCountFormatter()
        f.countStyle = .file
        let sizes = before > 0 && after > 0 ? "De \(f.string(fromByteCount: before)) para \(f.string(fromByteCount: after))" : result.lastPathComponent
        manager?.present(TemporaryActivity(symbol: "checkmark.circle.fill", tint: NotchColors.green, title: done, subtitle: sizes,
                                           actionTitle: "Mostrar", action: { NSWorkspace.shared.activateFileViewerSelecting([result]) }, duration: 6))
    }

    private static func byteCount(_ url: URL) -> Int64 {
        let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        return v?.isDirectory == true ? 0 : Int64(v?.fileSize ?? 0)
    }

    private static func freeName(_ base: String, ext: String, in folder: URL) -> URL {
        var url = folder.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    private static func makeSmaller(_ source: URL) -> URL? {
        guard let src = CGImageSourceCreateWithURL(source as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 1600]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
        // Imagem com transparência continua PNG; o resto vira JPEG, que é o que mais reduz.
        let alpha: Set<CGImageAlphaInfo> = [.first, .last, .premultipliedFirst, .premultipliedLast]
        let keepPNG = alpha.contains(image.alphaInfo)
        let type = keepPNG ? UTType.png : UTType.jpeg
        let target = freeName(source.deletingPathExtension().lastPathComponent + " menor", ext: keepPNG ? "png" : "jpg",
                              in: source.deletingLastPathComponent())
        guard let dest = CGImageDestinationCreateWithURL(target as CFURL, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? target : nil
    }

    /// Provedor para arrastar o item para fora da bandeja.
    func itemProvider(for item: TrayItem) -> NSItemProvider {
        if item.kind == .text, let t = item.text { return NSItemProvider(object: t as NSString) }
        if let url = url(for: item) { return NSItemProvider(object: url as NSURL) }
        return NSItemProvider()
    }
}
