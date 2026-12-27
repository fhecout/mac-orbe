import Foundation
import JavaScriptCore

/// Runs one plugin's JavaScript. The script sees the language itself and the `orbe` object, nothing else:
/// no files, no processes, no direct network.
final class PluginEngine {
    private let context: JSContext
    private let send: (PluginMessage) -> Void
    private var bridge: JSValue!
    /// Sizes currently on screen, in the order they were requested.
    private var sizes: [String] = []

    init(send: @escaping (PluginMessage) -> Void) {
        self.send = send
        context = JSContext()
        context.exceptionHandler = { _, error in send(PluginMessage(kind: .failure, text: Self.describe(error))) }
        let post: @convention(block) (String) -> Void = { json in
            guard let message = try? JSONDecoder().decode(PluginMessage.self, from: Data(json.utf8)) else { return }
            send(message)
        }
        bridge = context.evaluateScript(Self.prelude)?.call(withArguments: [JSValue(object: post, in: context) as Any, PluginStorage.limit])
        warmUp()
    }

    func handle(_ command: PluginCommand) {
        switch command.kind {
        case .load:
            bridge.invokeMethod("start", withArguments: [command.storage ?? [:]])
            context.evaluateScript(command.source ?? "", withSourceURL: URL(string: "main.js"))
        case .render:
            guard let size = command.size else { return }
            if !sizes.contains(size) { sizes.append(size) }
            draw(size)
        case .event:
            bridge.invokeMethod("emit", withArguments: [command.name ?? "", command.value ?? "null"])
        case .response:
            bridge.invokeMethod("settle", withArguments: [command.id ?? 0, command.status ?? 0, command.body ?? "", command.error ?? ""])
        }
        // Promise callbacks already ran: JavaScriptCore drains them when each call above returns.
        if bridge.invokeMethod("takeDirty", withArguments: [])?.toBool() == true { sizes.forEach(draw) }
    }

    private func draw(_ size: String) {
        guard let result = bridge.invokeMethod("draw", withArguments: [size]), result.isString else { return }
        send(PluginMessage(kind: .tree, size: size, tree: result.toString()))
    }

    /// Loads locale, date and regular expression data now, because the sandbox blocks file access later.
    private func warmUp() {
        context.evaluateScript("""
        (() => {
          let total = 0;
          for (let i = 0; i < 200000; i++) total += i;
          return [total, new Date().toLocaleString("pt-BR"), new Date().toLocaleString(), (1234.5).toLocaleString("pt-BR"),
                  new Intl.NumberFormat("en-US").format(1.5), "á".localeCompare("b"), "á".normalize("NFD"), /a+b/iu.test("aab")].length;
        })()
        """)
    }

    private static func describe(_ error: JSValue?) -> String {
        guard let error else { return "Erro desconhecido." }
        let line = error.isObject ? error.objectForKeyedSubscript("line") : nil
        let suffix = line.map { $0.isNumber ? " (linha \($0.toInt32()))" : "" } ?? ""
        return String((error.toString() ?? "Erro desconhecido.").prefix(300)) + suffix
    }

    /// Builds the public `orbe` API and returns the private functions used by `handle`.
    private static let prelude = #"""
    (function (send, storageLimit) {
      "use strict";
      const { stringify, parse } = JSON;
      const handlers = new Map(), waiting = new Map(), data = new Map();
      let renderer = null, dirty = false, nextRequest = 1;

      const post = (message) => send(stringify(message));
      const describe = (e) => String(e).slice(0, 300) + (e && typeof e.line === "number" ? ` (linha ${e.line})` : "");
      const fail = (e) => post({ kind: "failure", text: describe(e) });
      const log = (...parts) => post({ kind: "log", text: parts.map((p) => typeof p === "string" ? p : stringify(p)).join(" ").slice(0, 1000) });
      const needFunction = (fn, name) => { if (typeof fn !== "function") throw new TypeError(`${name} precisa receber uma função.`); };

      const ui = Object.freeze({
        text: (text, options) => ({ ...options, type: "text", text: String(text) }),
        icon: (symbol, options) => ({ ...options, type: "icon", symbol: String(symbol) }),
        button: (text, action, options) => ({ ...options, type: "button", text: String(text), action: String(action) }),
        progress: (progress, options) => ({ ...options, type: "progress", progress: Number(progress) }),
        ring: (progress, options) => ({ ...options, type: "ring", progress: Number(progress) }),
        row: (children, options) => ({ ...options, type: "row", children }),
        column: (children, options) => ({ ...options, type: "column", children }),
        list: (children, options) => ({ ...options, type: "list", children }),
        spacer: () => ({ type: "spacer" }),
      });

      const storage = Object.freeze({
        get(key, fallback = null) {
          const saved = data.get(String(key));
          return saved === undefined ? fallback : parse(saved);
        },
        set(key, value) {
          const name = String(key), text = stringify(value);
          if (text === undefined) return storage.remove(name);
          let size = name.length + text.length;
          for (const [k, v] of data) if (k !== name) size += k.length + v.length;
          if (size > storageLimit) throw new Error("O armazenamento do plugin está cheio.");
          data.set(name, text);
          post({ kind: "store", key: name, value: text });
        },
        remove(key) {
          data.delete(String(key));
          post({ kind: "store", key: String(key) });
        },
      });

      const orbe = Object.freeze({
        apiVersion: 1,
        ui,
        storage,
        log,
        render(fn) { needFunction(fn, "orbe.render"); renderer = fn; dirty = true; },
        on(name, fn) { needFunction(fn, "orbe.on"); handlers.set(String(name), fn); },
        update() { dirty = true; },
        fetch(url, options = {}) {
          return new Promise((resolve, reject) => {
            const id = nextRequest++;
            const headers = {};
            for (const [k, v] of Object.entries(options.headers ?? {})) headers[k] = String(v);
            const body = options.body == null ? undefined : typeof options.body === "string" ? options.body : stringify(options.body);
            waiting.set(id, { resolve, reject });
            post({ kind: "fetch", id, url: String(url), method: String(options.method ?? "GET"), headers, body });
          });
        },
      });
      Object.defineProperty(globalThis, "orbe", { value: orbe });
      Object.defineProperty(globalThis, "console", { value: Object.freeze({ log, info: log, warn: log, error: log }) });

      return {
        start(saved) { for (const key of Object.keys(saved)) data.set(key, saved[key]); },
        draw(size) {
          if (!renderer) throw new Error("O plugin não chamou orbe.render.");
          return stringify(renderer({ size })) ?? "null";
        },
        emit(name, value) {
          const handler = handlers.get(name);
          if (!handler) return;
          new Promise((resolve) => resolve(handler(parse(value)))).then(() => { dirty = true; }, fail);
        },
        settle(id, status, text, error) {
          const request = waiting.get(id);
          if (!request) return;
          waiting.delete(id);
          if (error) request.reject(new Error(error));
          else request.resolve({ status, ok: status >= 200 && status < 300, text, json: () => parse(text) });
        },
        takeDirty() { const was = dirty && renderer !== null; dirty = false; return was; },
      };
    })
    """#
}
