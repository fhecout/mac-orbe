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

## Uso do plano no notch

Em Configurações > Widgets > Uso dos agentes, marque o que deve aparecer. Vem tudo desligado, e o backup das configurações não leva essa escolha.

- **Notch fechado:** um anel por agente, que enche conforme a janela mais curta do plano: 5 horas, quando existe, ou a semana. Fica amarelo a partir de 80% e vermelho a partir de 95%.
- **Widget "Uso dos agentes":** as porcentagens de cada janela, com a renovação. Tem os tamanhos pequeno e grande.

Depois da renovação, o anel fica vazio até chegar um número novo.

### Claude Code

Cada pasta de configuração (`~/.claude`, `~/.claude-pessoal`…) é uma conta, com o próprio limite.

O número vem do próprio Claude Code, pelo campo `rate_limits` que ele entrega à [status line](https://code.claude.com/docs/en/statusline) nos planos pagos. Ele só existe depois da primeira resposta da sessão e só atualiza enquanto você usa o Claude Code.

Ligar uma conta muda só o campo `statusLine` do `settings.json` dela. Se você já tinha uma status line, ela continua rodando, e uma cópia do arquivo fica em `settings.json.antes-do-orbe`. Desligar desfaz a mudança. O Mac Orbe só abre o `settings.json` das contas ligadas. O script guarda em `~/Library/Application Support/Notch/uso` só as porcentagens e os horários: nada de conversas, credenciais ou rede. Antes de apagar o Mac Orbe, desligue as contas.

### Codex, Antigravity e Grok

O Mac Orbe executa um comando de cada ferramenta ligada, ao abrir, a cada 15 minutos e ao abrir o painel:

| Agente | Comando |
|---|---|
| Codex | `codex app-server --disable plugins`, método `account/rateLimits/read` |
| Antigravity | `agy usage --json` |
| Grok | `grok usage --json` |

A ferramenta precisa estar instalada e com a conta do plano conectada. Ela consulta a própria empresa pela internet, com o login que você já fez. O Mac Orbe não lê esse login nem muda as configurações dela, e aproveita da resposta só a porcentagem, a janela e a renovação. No Antigravity, que tem uma cota por grupo de modelos, vale a mais gasta.

O comando do Grok não está na documentação oficial. Se o formato mudar, o anel fica vazio e o motivo aparece em Configurações.

### Teste

`Scripts/testar-uso.sh` confere as leituras, a execução dos comandos e a edição do `settings.json`, com arquivos temporários e ferramentas falsas.

## Ícones

Quando a origem do evento contém "Claude", "ChatGPT", "Codex", "Cursor", "Discord", "Spotify" ou "Xcode", o notch mostra o ícone do aplicativo instalado neste Mac (lido do sistema, nada embutido).

## Codex e outras ferramentas

Qualquer ferramenta que consiga rodar um comando ao terminar pode chamar `notch-event`. No Codex, a opção `notify` do `~/.codex/config.toml` pode chamar o mesmo comando, se você ainda não a usa para outra coisa. Em builds do Xcode, uma fase "Run Script" ou um comportamento de "Build succeeds" pode chamar o mesmo comando. GitHub Actions não tem como avisar um Mac local sem um serviço intermediário, então não foi integrado.
