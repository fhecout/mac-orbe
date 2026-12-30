import AppKit
import CryptoKit
import Security

/// Baixa a versão nova de Releases, confere e troca o aplicativo no mesmo lugar.
/// Nenhuma proteção do macOS é desligada: se a pasta não puder ser alterada, a pessoa é levada à página de download.
final class UpdateInstaller {
    enum Failure: LocalizedError {
        case download, corrupted, invalid, needsNewerSystem(String), location, replace

        var errorDescription: String? {
            switch self {
            case .download: return "Não consegui baixar a atualização. Confira a internet."
            case .corrupted: return "O arquivo baixado não confere com o publicado, então não instalei."
            case .invalid: return "O pacote baixado não é um Mac Orbe válido, então não instalei."
            case .needsNewerSystem(let version): return "Essa versão precisa do macOS \(version) ou mais novo."
            case .location: return "Mova o Mac Orbe para a pasta Aplicativos para ele poder se atualizar."
            case .replace: return "O macOS não deixou trocar o aplicativo. Baixe pela página."
            }
        }
    }

    private var observation: NSKeyValueObservation?
    /// Atualizar troca o próprio app e o abre de novo: nunca duas vezes ao mesmo tempo.
    private(set) var isBusy = false

    /// O app precisa estar em uma pasta que possa ser alterada, fora do .dmg e da cópia temporária do macOS.
    static var canReplaceApp: Bool {
        let app = Bundle.main.bundleURL
        return app.pathExtension == "app"
            && !app.path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
            && FileManager.default.isWritableFile(atPath: app.path)
    }

    /// `progress` e `completion` chegam na fila principal. Em caso de sucesso, falta só encerrar o app: ele reabre sozinho.
    func install(_ release: UpdateService.Release, progress: @escaping (Double) -> Void, completion: @escaping (Result<Void, Error>) -> Void) {
        guard !isBusy else { return }
        guard Self.canReplaceApp else { completion(.failure(Failure.location)); return }
        guard let package = release.package else { completion(.failure(Failure.invalid)); return }
        isBusy = true
        func finish(_ result: Result<Void, Error>) {
            DispatchQueue.main.async {
                self.observation = nil
                self.isBusy = false
                completion(result)
            }
        }
        let task = URLSession.shared.downloadTask(with: URLRequest(url: package.url, timeoutInterval: 60)) { file, response, _ in
            // O arquivo temporário some quando este bloco termina, então tudo é feito aqui, fora da fila principal.
            guard let file, UpdateService.succeeded(response) else { finish(.failure(Failure.download)); return }
            finish(Result { try Self.replaceApp(with: file, package: package, version: release.version) })
        }
        observation = task.progress.observe(\.fractionCompleted) { value, _ in
            let fraction = value.fractionCompleted
            DispatchQueue.main.async { progress(fraction) }
        }
        task.resume()
    }

    // MARK: - Conferir e trocar

    private static func replaceApp(with zip: URL, package: UpdateService.Package, version: String) throws {
        let fm = FileManager.default
        let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard digest == package.sha256 else { throw Failure.corrupted }

        let current = Bundle.main.bundleURL
        // Pasta temporária no mesmo disco do app, para a troca ser só uma mudança de nome.
        let work: URL
        do { work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: current, create: true) }
        catch { throw Failure.location }
        var keepWork = false
        defer { if !keepWork { try? fm.removeItem(at: work) } }

        let unpacked = work.appendingPathComponent("novo")
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, unpacked.path]
        unzip.standardError = FileHandle.nullDevice
        do { try unzip.run() } catch { throw Failure.corrupted }
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw Failure.corrupted }

        let app = unpacked.appendingPathComponent("Mac Orbe.app")
        try validate(app, version: version)

        let previous = work.appendingPathComponent("anterior.app")
        do { try fm.moveItem(at: current, to: previous) } catch { throw Failure.replace }
        do {
            try fm.moveItem(at: app, to: current)
            try reopen(current, previous: previous, work: work)
            keepWork = true
        } catch {
            // Qualquer problema: a versão que estava funcionando volta para o lugar.
            try? fm.removeItem(at: current)
            try? fm.moveItem(at: previous, to: current)
            // Se nem isso der certo, a cópia fica guardada em vez de ser apagada.
            keepWork = fm.fileExists(atPath: previous.path)
            throw Failure.replace
        }
    }

    private static func validate(_ app: URL, version: String) throws {
        guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              let found = info["CFBundleShortVersionString"] as? String, found == version
        else { throw Failure.invalid }
        if let minimum = info["LSMinimumSystemVersion"] as? String {
            let system = ProcessInfo.processInfo.operatingSystemVersion
            if UpdateService.isNewer(minimum, than: "\(system.majorVersion).\(system.minorVersion).\(system.patchVersion)") {
                throw Failure.needsNewerSystem(minimum)
            }
        }
        // Assinatura íntegra: nenhum arquivo do pacote foi alterado depois de assinado.
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
        else { throw Failure.invalid }
    }

    /// Um script curto espera este processo sair e abre a versão nova. Se ela não ficar aberta, a anterior volta.
    private static func reopen(_ app: URL, previous: URL, work: URL) throws {
        let executable = Bundle.main.executableURL?.lastPathComponent ?? "Mac Orbe"
        let script = """
        i=0; while kill -0 "$1" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.2; i=$((i+1)); done
        kill -0 "$1" 2>/dev/null && exit 0
        running() { /bin/ps -axo comm= | /usr/bin/grep -Fxq "$APP/Contents/MacOS/$NAME"; }
        APP="$2"; NAME="$5"
        /usr/bin/open "$APP"
        sleep 8
        if ! running; then
          /bin/mv "$APP" "$4/com-problema.app" && /bin/mv "$3" "$APP" || exit 1
          /usr/bin/open "$APP"
        fi
        /bin/rm -rf "$4"
        """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "orbe-atualizar", String(ProcessInfo.processInfo.processIdentifier),
                            app.path, previous.path, work.path, executable]
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        try helper.run()
    }
}
