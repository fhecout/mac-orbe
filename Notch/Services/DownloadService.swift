import AppKit
import SwiftUI

/// Avisa quando um download termina na pasta Downloads.
/// Só olha os nomes e os tamanhos dos arquivos da pasta; não abre nem lê o conteúdo de nenhum.
/// Fica desligado até a pessoa ativar, porque o macOS pede permissão para a pasta Downloads.
final class DownloadService: ObservableObject {
    @Published private(set) var watching = false
    /// O macOS negou o acesso à pasta.
    @Published private(set) var denied = false

    private let settings: AppSettings
    private let activities: ActivityManager
    private var source: DispatchSourceFileSystemObject?
    private var known = Set<String>()
    private var pending: [String: (size: Int64, steady: Int, checks: Int)] = [:]
    private var poll: Timer?
    /// Extensões que os navegadores usam enquanto o download ainda não acabou.
    private static let partial: Set<String> = ["crdownload", "download", "part", "partial", "tmp", "opdownload", "aria2"]

    init(settings: AppSettings, activities: ActivityManager) {
        self.settings = settings
        self.activities = activities
    }

    var folder: URL {
        #if DEBUG
        if let p = UserDefaults.standard.string(forKey: "debugDownloads") { return URL(fileURLWithPath: p) }
        #endif
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    func start(force: Bool = false) {
        stop()
        guard settings.downloadAlerts || force else { return }
        // Listar a pasta é o que faz o macOS perguntar pela permissão, uma única vez.
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { denied = true; return }
        let fd = open(folder.path, O_EVTONLY)
        guard fd >= 0 else { denied = true; return }
        denied = false
        known = Set(names)
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        s.setEventHandler { [weak self] in self?.scan() }
        s.setCancelHandler { close(fd) }
        s.resume()
        source = s
        watching = true
    }

    func stop() {
        source?.cancel(); source = nil
        poll?.invalidate(); poll = nil
        pending.removeAll()
        watching = false
    }

    private func scan() {
        guard let list = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
        let names = Set(list)
        for name in names.subtracting(known) where !name.hasPrefix(".") {
            let ext = (name as NSString).pathExtension.lowercased()
            guard !Self.partial.contains(ext) else { continue }
            pending[name] = (-1, 0, 0)
        }
        known = names
        guard !pending.isEmpty, poll == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        poll = t
    }

    /// Um arquivo só conta como pronto quando não há mais a versão parcial ao lado e o tamanho parou de mudar.
    private func check() {
        let fm = FileManager.default
        for (name, state) in pending {
            let url = folder.appendingPathComponent(name)
            guard fm.fileExists(atPath: url.path), state.checks < 21_600 else { pending[name] = nil; continue }
            let stillPartial = Self.partial.contains { fm.fileExists(atPath: url.path + "." + $0) }
            let size = Self.size(of: url)
            if stillPartial || size <= 0 || size != state.size {
                pending[name] = (size, 0, state.checks + 1)
            } else if state.steady >= 1 {
                pending[name] = nil
                if Self.cameFromInternet(url) { announce(url) }
            } else {
                pending[name] = (size, state.steady + 1, state.checks + 1)
            }
        }
        if pending.isEmpty { poll?.invalidate(); poll = nil }
    }

    private static func size(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .totalFileAllocatedSizeKey, .isDirectoryKey])
        if values?.isDirectory == true { return 1 }
        return Int64(values?.fileSize ?? values?.totalFileAllocatedSize ?? 0)
    }

    /// Navegadores marcam o que baixam com o atributo de quarentena. Arquivo arrastado ou salvo por outro app não tem.
    private static func cameFromInternet(_ url: URL) -> Bool {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "debugDownloads") != nil { return true }
        #endif
        return getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0
    }

    func announce(_ url: URL) {
        SoundService.play(.done)
        OrbeState.shared.cheer()
        activities.post(TemporaryActivity(
            symbol: "arrow.down.circle.fill", tint: NotchColors.green,
            title: "Download terminou",
            subtitle: settings.privacyMode ? "Arquivo novo em Downloads" : url.lastPathComponent,
            actionTitle: "Abrir", action: { NSWorkspace.shared.open(url) },
            secondaryTitle: "Mostrar", secondaryAction: { NSWorkspace.shared.activateFileViewerSelecting([url]) },
            duration: 8, art: AnyView(OrbeBadge(mood: .happy))))
    }
}
