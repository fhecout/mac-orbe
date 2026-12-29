#!/bin/bash
# Confere a leitura do uso de cada agente e a edição do settings.json do Claude Code, só com arquivos temporários.
set -euo pipefail
cd "$(dirname "$0")/.."
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/main.swift" <<'SWIFT'
import Foundation

func check(_ ok: Bool, _ what: String) { if !ok { print("FALHOU: \(what)"); exit(1) } }
let dir = CommandLine.arguments[1] + "/pasta com espaço"
try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
let script = dir + "/claude-statusline.sh"
try FileManager.default.copyItem(atPath: "Notch/Resources/claude-statusline.sh", toPath: script)
let statusLine = ClaudeStatusLine(scriptPath: script, accountID: "claude-x")
try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)

func command(_ d: Data) -> String? {
    ((try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["statusLine"] as? [String: Any])?["command"] as? String
}
func run(_ command: String, _ input: String) throws -> String {
    let p = Process(), i = Pipe(), o = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", command]
    p.standardInput = i; p.standardOutput = o
    try p.run()
    i.fileHandleForWriting.write(Data(input.utf8)); try i.fileHandleForWriting.close()
    let out = o.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    check(p.terminationStatus == 0, "saída do script")
    return String(decoding: out, as: UTF8.self)
}

// Ligar e desligar devolve o arquivo ao que era, em qualquer posição do campo.
let line = #""statusLine": {"command":"printf 'it'\\''s \"%s\"' \"$(cat | wc -c | tr -d ' ')\"","padding":0,"type":"command"}"#
let samples = ["{}\n", "{\n  \"z\": [1, {\"statusLine\": 2}],\n  \"a\": \"},\\\"\"\n}\n",
               "{\n  \(line),\n  \"b\": 1.50\n}", "{\n  \"b\": 1.50,\n  \(line)\n}", "{ \(line) }", "{\r\n  \(line),\r\n  \"b\": 1\r\n}"]
for text in samples {
    let old = Data(text.utf8)
    let on = try statusLine.connect(to: old)
    check(statusLine.isConnected(in: on) && !statusLine.isConnected(in: old), "ligado: \(text)")
    let off = try statusLine.disconnect(from: on)
    if command(old) != nil { check(off == old, "volta idêntica: \(text)") }
    let same = NSDictionary(dictionary: try JSONSerialization.jsonObject(with: off) as! [String: Any])
        .isEqual(to: try JSONSerialization.jsonObject(with: old) as! [String: Any])
    check(same, "volta equivalente: \(text)")
}
for bad in ["", "[]", "{\"a\": 1", "// nota\n{}"] {
    check((try? statusLine.connect(to: Data(bad.utf8))) == nil, "recusa: \(bad)")
}

// O script guarda só o uso e a status line anterior recebe a entrada inteira.
let payload = #"{"cwd":"/segredo","rate_limits":{"five_hour":{"used_percentage":42.4,"resets_at":2000000000},"seven_day":{"used_percentage":7,"resets_at":2000500000}}}"#
let on = try statusLine.connect(to: Data(samples[2].utf8))
let direct = try run(command(Data(samples[2].utf8))!, payload)
check(try run(command(on)!, payload) == direct && direct.contains("it's"), "status line anterior")
let saved = try Data(contentsOf: URL(fileURLWithPath: dir + "/claude-x.json"))
check(!String(decoding: saved, as: UTF8.self).contains("segredo"), "só o uso é guardado")
_ = try run(command(try statusLine.connect(to: Data("{}".utf8)))!, #"{"cwd":"/"}"#)
check(try Data(contentsOf: URL(fileURLWithPath: dir + "/claude-x.json")) == saved, "sem rate_limits mantém o último")
check(try FileManager.default.contentsOfDirectory(atPath: dir).count == 2, "sem sobras temporárias")

// Leitura do Claude Code: número antigo não substitui o novo; janela nova substitui.
func claude(_ used: Double, _ reset: Int) throws -> UsageReading {
    try ClaudeRateLimits.reading(from: Data("{\"five_hour\":{\"used_percentage\":\(used),\"resets_at\":\(reset)}}".utf8))
}
let decoded = try ClaudeRateLimits.reading(from: saved)
check(decoded[.fiveHours]?.usedPercentage == 42.4 && decoded[.week]?.usedPercentage == 7, "leitura do Claude")
check(try claude(10, 2_000_000_000).merged(with: claude(42, 2_000_000_000))[.fiveHours]?.usedPercentage == 42, "número antigo")
check(try claude(1, 2_000_018_000).merged(with: claude(42, 2_000_000_000))[.fiveHours]?.usedPercentage == 1, "janela nova")
check(try claude(1, 2_000_018_000).merged(with: decoded)[.week]?.usedPercentage == 7, "mantém a semana")

// Respostas dos outros agentes, no formato que cada um devolve.
func reading(_ agent: UsageAgent, _ json: String) throws -> UsageReading { try agent.reading(from: Data(json.utf8)) }
let codexWeek = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":12,"windowDurationMins":10080,"resetsAt":1799030378},"secondary":null},"accountId":"x"}}"#
let week = try reading(.codex, codexWeek)
check(week.windows == [UsageWindow(kind: .week, usedPercentage: 12, resetsAt: Date(timeIntervalSince1970: 1_799_030_378))], "Codex, só semana")
let both = try reading(.codex, #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":5,"windowDurationMins":10080,"resetsAt":1},"secondary":{"usedPercent":9,"windowDurationMins":300,"resetsAt":1}}}}"#)
check(both.windows.map(\.kind) == [.fiveHours, .week], "Codex, a janela mais curta vem primeiro")
let antigravity = try reading(.antigravity, #"{"command":{"data":{"groups":[{"buckets":[{"window":"weekly","remaining_fraction":0.75,"reset_time":"2027-01-04T04:47:13Z"}]},{"buckets":[{"window":"weekly","remaining_fraction":0.5,"reset_time":"2027-01-04T04:47:13Z"},{"window":"weekly","reset_time":null}]}]}}}"#)
check(antigravity.windows.count == 1 && antigravity[.week]?.usedPercentage == 50, "Antigravity, o grupo mais gasto")
let grok = try reading(.grok, #"{"status":"ok","period":"weekly","usedPercent":2.234,"resetsAt":"2027-01-01T17:36:54Z","partialFailure":null}"#)
check(grok[.week]?.resetsAt == Date(timeIntervalSince1970: 1_798_825_014), "Grok, renovação")
check(try reading(.grok, #"{"status":"ok","period":"monthly","usedPercent":2,"resetsAt":"2027-01-01T17:36:54.123Z"}"#)[.month] != nil, "Grok, mês")
for (agent, answer) in [(UsageAgent.codex, #"{"id":2,"error":{"code":-32600}}"#), (.codex, #"{"id":2,"result":{"rateLimits":{"primary":null,"secondary":null}}}"#),
                        (.antigravity, "{}"), (.grok, #"{"status":"error","period":"weekly","usedPercent":0,"resetsAt":"2027-01-01T17:36:54Z"}"#), (.grok, "sem login")] {
    check((try? reading(agent, answer)) == nil, "recusa do \(agent.name): \(answer)")
}

// Execução: responde, falha, demora, e não deixa processo aberto.
func tool(_ name: String, _ body: String) throws -> URL {
    let url = URL(fileURLWithPath: dir + "/" + name)
    try "#!/bin/sh\necho $$ > '\(dir)/\(name).pid'\n\(body)\n".write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}
func isRunning(_ name: String) throws -> Bool {
    let pid = try String(contentsOfFile: dir + "/\(name).pid", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    return kill(Int32(pid)!, 0) == 0
}
func execute(_ name: String, _ body: String, _ agent: UsageAgent = .grok, timeout: TimeInterval = 5) throws -> Data {
    let command = AgentCommand(executable: try tool(name, body), arguments: agent.arguments, searchPath: "/usr/bin:/bin",
                               input: agent.input, isAnswer: agent.isAnswer, timeout: timeout)
    defer { check((try? isRunning(name)) == false, "processo aberto: \(name)") }
    return try command.run()
}
func failure(_ name: String, _ body: String, _ agent: UsageAgent = .grok, timeout: TimeInterval = 5) -> AgentCommand.Failure? {
    do { _ = try execute(name, body, agent, timeout: timeout); return nil } catch { return error as? AgentCommand.Failure }
}
check(String(decoding: try execute("ok", "echo \"$1 $2\"; pwd; ls -A | wc -l"), as: UTF8.self).hasPrefix("usage --json\n"), "argumentos")
check(try execute("grande", "head -c 300000 /dev/zero").count == 300_000, "resposta grande")
check(failure("erro", "echo x; exit 3") == .failed, "saída com erro")
check(failure("trava", "exec sleep 30", timeout: 0.5) == .timedOut, "limite de tempo")
check(failure("teimosa", "trap '' TERM; while :; do sleep 0.2; done", timeout: 0.5) == .timedOut, "ignora o encerramento")
let server = "while read l; do case \"$l\" in *'\"id\":1'*) echo '{\"id\":1,\"result\":{}}'; echo '{\"method\":\"aviso\"}';; *'\"id\":2'*) echo '\(codexWeek)';; esac; done"
check(try UsageAgent.codex.reading(from: execute("codex", server, .codex)) == week, "conversa com o Codex")
let claude = #"{"type":"control_response","response":{"subtype":"success","request_id":"usage","response":{"rate_limits":{"five_hour":{"utilization":42,"resets_at":"2026-12-29T20:00:00.123+00:00"},"seven_day":{"utilization":7.5,"resets_at":null}}}}}"#
check(ClaudeUsageAnswer.isAnswer(Data(claude.utf8)), "resposta do Claude")
check(try ClaudeUsageAnswer.reading(from: Data(claude.utf8)).windows.map(\.usedPercentage) == [42, 7.5], "limite da conta do Claude")
do { _ = try ClaudeUsageAnswer.reading(from: Data(#"{"response":{"response":{"rate_limits":null}}}"#.utf8)); check(false, "conta sem limite") } catch {}
check(failure("fecha", "exec 0<&-; exit 0", .codex) == .failed, "Codex que fecha sem responder")
let missing = AgentCommand(executable: URL(fileURLWithPath: dir + "/nao-existe"), arguments: [], searchPath: "")
do { _ = try missing.run(); check(false, "ferramenta ausente") } catch { check(error as? AgentCommand.Failure == .notStarted, "ferramenta ausente") }
check(CommandLocator(folders: ["/nada", dir]).find("ok") == dir + "/ok" && CommandLocator(folders: [dir]).find("nao-existe") == nil, "procura")
print("Tudo certo.")
SWIFT
swiftc -o "$TMP/teste" Notch/Widgets/Usage/{ClaudeStatusLine,JSONFieldEditor,UsageReading,UsageAgent,AgentCommand}.swift \
  Notch/Services/CommandLocator.swift "$TMP/main.swift"
"$TMP/teste" "$TMP"
