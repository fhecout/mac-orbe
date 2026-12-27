# Agentes de IA no notch

O Mac Orbe escuta em `http://127.0.0.1:47821/event`, somente neste Mac. Ele mostra exatamente o que o agente envia: não lê conversas, não lê credenciais e não inventa progresso. Para desligar: Configurações > Privacidade > Agentes de IA.

## Protocolo

```
POST http://127.0.0.1:47821/event
{"source":"Claude Code","status":"running","title":"Implementando interface","project":"Meu projeto","progress":null}
```

| Campo | Uso |
|---|---|
| `source` | Nome da ferramenta. |
| `status` | `running`, `processing`, `waiting`, `done` ou `error`. |
| `title` | Uma linha sobre o que está acontecendo. |
| `project` | Nome do projeto (opcional). |
| `progress` | Número de 0 a 1, ou `null` quando não há progresso real. |
| `session` | Identificador para distinguir tarefas paralelas (opcional). |
| `bundleId`, `path` | O que o botão Abrir deve trazer para frente (opcional). |

`running` e `processing` aparecem nas laterais do notch fechado. `done`, `error` e `waiting` abrem um aviso com o botão Abrir.

## Pela linha de comando

```bash
./Scripts/notch-event done "Implementação concluída." "Claude Code" "Meu projeto"
```

## Build, testes e outros comandos demorados

Coloque `Scripts/orbe` na frente do comando. O Orbe mostra que está trabalhando e avisa quando termina, com o tempo que levou, ou quando falha.

```bash
Scripts/orbe npm run build
Scripts/orbe xcodebuild -scheme MeuApp build
```

O script só fala com o Mac Orbe neste Mac (127.0.0.1) e devolve o mesmo código de saída do comando.

## Claude Code (hooks oficiais)

Para ligar, adicione os hooks em `~/.claude/settings.json`. Os eventos `UserPromptSubmit`, `PreToolUse`, `Notification`, `Stop` e `SessionEnd` chamam `Scripts/notch-claude-hook`, que traduz cada evento em uma linha curta:

| Evento | No notch |
|---|---|
| Você mandou um pedido | Ícone do Claude à esquerda e pontinhos à direita: "Pensando" |
| Claude usa uma ferramenta | "Editando Arquivo.swift", "Lendo…", "Pesquisando na web", ou a descrição do comando |
| Claude precisa de você | Aviso laranja com o botão Abrir |
| Claude terminou a vez | Aviso verde "Terminou. Sua vez." |
| Sessão fechada | Some da lista, sem aviso |

O script não envia o texto dos pedidos nem o conteúdo dos arquivos, só o nome da ferramenta e do arquivo, e só para `127.0.0.1`. Com várias sessões ao mesmo tempo, o notch mostra a quantidade ao lado do ícone.

Para desligar: apague o bloco `hooks` de `~/.claude/settings.json`, ou desligue em Configurações > Privacidade > Agentes de IA. Sessões do Claude Code já abertas só passam a avisar depois de reiniciadas.

## Ícones

Quando a origem do evento contém "Claude", "ChatGPT", "Codex", "Cursor", "Discord", "Spotify" ou "Xcode", o notch mostra o ícone do aplicativo instalado neste Mac (lido do sistema, nada embutido).

## Codex e outras ferramentas

Qualquer ferramenta que consiga rodar um comando ao terminar pode chamar `notch-event`. No Codex, a opção `notify` do `~/.codex/config.toml` pode chamar o mesmo comando, se você ainda não a usa para outra coisa. Em builds do Xcode, uma fase "Run Script" ou um comportamento de "Build succeeds" pode chamar o mesmo comando. GitHub Actions não tem como avisar um Mac local sem um serviço intermediário, então não foi integrado.
