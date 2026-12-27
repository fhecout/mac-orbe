# Plugins

Um plugin acrescenta um widget ao Mac Orbe sem compilar nem reinstalar o aplicativo. Ele é escrito em JavaScript e descreve o que mostrar; o Orbe desenha com os próprios componentes.

## Instalar

1. Abra **Configurações > Plugins**.
2. Escolha **Instalar de uma pasta…**, ou cole o endereço de um repositório público do GitHub, do GitLab ou do Bitbucket e clique em **Instalar do repositório**.
3. Confira os domínios que ele pede e confirme.
4. Adicione o widget pelo ícone de grade do painel, ou em Configurações > Widgets.

O endereço pode ser a página do repositório (`https://github.com/dono/plugin`) ou um link para a pasta do plugin (`https://github.com/dono/plugin/tree/main/pasta`). Também aceito `git@github.com:dono/plugin.git`: o download é sempre por https, sem Git e sem SSH. O repositório precisa ser público e o arquivo baixado, ter no máximo 8 MB. Se houver mais de um plugin, o Orbe pergunta qual instalar. Nomes de branch com `/` não são aceitos; use a tag ou o commit.

Para testar agora, instale `Examples/Plugins/copos-de-agua.orbeplugin`. Para atualizar um plugin, instale a versão nova por cima: os dados dele são mantidos.

## Criar

Um plugin é uma pasta com dois arquivos. Qualquer outro arquivo é ignorado na instalação.

```text
meu-plugin.orbeplugin/
├── manifest.json
└── main.js
```

### manifest.json

| Campo | Obrigatório | Uso |
|---|---|---|
| `id` | sim | Identificador único, em minúsculas: `com.exemplo.meu-plugin`. |
| `name`, `version` | sim | Nome (até 40 caracteres) e versão. |
| `apiVersion` | sim | Sempre `1`. |
| `sizes` | sim | Um ou mais de `compact`, `small`, `medium`, `large`, `wide`, `full`. |
| `author`, `description` | não | Aparecem ao instalar. |
| `symbol` | não | Nome de um ícone do SF Symbols. |
| `refreshSeconds` | não | Intervalo do evento `refresh`, de 5 a 86400. |
| `permissions.network` | não | Até 10 domínios exatos, sem `https://`, porta, IP nem curinga. |

### main.js

```js
const { ui, storage } = orbe;

orbe.on("add", (amount) => storage.set("total", storage.get("total", 0) + amount));

orbe.render(({ size }) => ui.column([
  ui.text(storage.get("total", 0), { style: "large" }),
  ui.button("Somar", "add", { value: 1, symbol: "plus" }),
]));
```

| Função | O que faz |
|---|---|
| `orbe.render(fn)` | Registra a função que devolve a interface. Recebe `{ size }`. |
| `orbe.on(nome, fn)` | Responde a um botão ou ao evento `refresh`. A tela é redesenhada quando a função termina, inclusive se for `async`. |
| `orbe.update()` | Pede um redesenho fora de um evento. |
| `orbe.storage.get(chave, padrão)`, `set`, `remove` | Dados do plugin, até 256 KB no total. |
| `orbe.fetch(url, { method, headers, body })` | Pedido HTTPS a um domínio aprovado. Devolve `{ status, ok, text, json() }`. |
| `orbe.log(...)` | Escreve no console do sistema, só na versão Debug. |

### Elementos

| Elemento | Opções |
|---|---|
| `ui.text(texto)` | `style`: `title`, `caption` ou `large`; `color` |
| `ui.icon(símbolo)` | `style: "large"`; `color` |
| `ui.button(texto, ação)` | `value`, `symbol`, `color`; `style: "icon"` mostra só o ícone e usa o texto como dica |
| `ui.progress(0 a 1)` | `color` |
| `ui.ring(0 a 1)` | `text` no centro; `color` |
| `ui.row([...])`, `ui.column([...])` | `spacing`; `align`: `start`, `center` ou `end` |
| `ui.list([...])` | Coluna com rolagem; mesmas opções |
| `ui.spacer()` | Ocupa o espaço que sobra |

Cores: `blue`, `green`, `orange`, `red`, `purple`, `pink`, `yellow`, `white`, `secondary` e `tertiary`. Uma interface pode ter até 200 elementos e 8 níveis.

### Internet

```json
"permissions": { "network": ["api.open-meteo.com"] }
```

```js
let temperature = "…";

orbe.on("refresh", async () => {
  try {
    const reply = await orbe.fetch("https://api.open-meteo.com/v1/forecast?latitude=-23.55&longitude=-46.63&current=temperature_2m");
    temperature = `${reply.json().current.temperature_2m} °C`;
  } catch {
    temperature = "Sem conexão";
  }
});

orbe.render(() => orbe.ui.text(temperature, { style: "large" }));
```

Limites: resposta de até 1 MB, envio de até 256 KB e 4 pedidos ao mesmo tempo. Um erro não tratado aparece no lugar do widget. Não guarde chaves secretas no `main.js`: quem recebe o plugin consegue lê-las.

## Ciclo de vida

O plugin roda enquanto algum widget dele está visível. O evento `refresh` é enviado ao abrir o painel e depois a cada `refreshSeconds`. Cerca de 2 segundos depois de o painel fechar, o processo é encerrado e as variáveis se perdem. O que precisa durar deve ir para `orbe.storage`. Não há `setTimeout` nem trabalho em segundo plano.

## Segurança

- **Processo separado:** cada plugin roda em uma cópia do executável iniciada com `--plugin-host`, com o perfil `pure-computation` do macOS, sem acesso a arquivos. Se o isolamento falhar, o plugin não roda.
- **Internet pelo Orbe:** quem faz o pedido é o aplicativo, que confere o domínio também a cada redirecionamento. Só HTTPS, sem cookies nem credenciais salvas.
- **Aprovação:** os domínios valem como estavam na instalação. Editar o manifesto depois não libera domínios novos.
- **Travamentos:** um plugin que não responde em 3 segundos é encerrado e só volta quando você pede. Uma falha nele não derruba o Orbe.
- **Repositório:** o download só sai de github.com, gitlab.com ou bitbucket.org, e só segue redirecionamento dentro do mesmo site. O zip é conferido antes de abrir: sem caminhos `..`, sem atalhos simbólicos e com limite de tamanho. Nada do repositório é executado.
- **O que isso não cobre:** um plugin pode enviar aos domínios aprovados o que você digitar ou guardar nele. Não há limite de memória, nem assinatura que comprove o autor.

## Por dentro

| Arquivo em `Notch/Plugins/` | Papel |
|---|---|
| `Core/PluginManifest.swift`, `PluginLibrary.swift` | Validação e cópia para `~/Library/Application Support/Notch/Plugins` |
| `Core/PluginRepository.swift`, `PluginArchive.swift`, `PluginRepositoryDownload.swift` | Endereço, download e leitura do repositório público |
| `Core/PluginEngine.swift` | JavaScriptCore e a API `orbe` |
| `Core/PluginHost.swift` | Entrada do processo isolado |
| `Core/PluginProcess.swift`, `PluginProtocol.swift` | Mensagens em JSON, uma por linha, e o limite de tempo |
| `Core/PluginNetwork.swift` | Domínios permitidos e pedidos |
| `Core/PluginRuntime.swift` | Liga e desliga o processo conforme os widgets visíveis |
| `PluginService.swift`, `PluginWidget.swift`, `PluginsSection.swift` | Estado, desenho e página de Configurações. Depois do download, o aviso de instalação volta para a thread principal. |

Testes: `./Scripts/test.sh`. Os de `PluginRuntimeTests` usam processos isolados de verdade e falham em um terminal que já esteja dentro de uma sandbox.
