# Manutenção

## Ambiente em que foi construído

MacBook com Apple M5 (Mac17,4), 16 GB, macOS 27.2.1, Xcode 27.3, Swift 6.4. Tela interna 1710 × 1107 pt a 2x, 60 Hz. Notch físico de 185 × 33,5 pt, medido por `NSScreen` (`safeAreaInsets`, `auxiliaryTopLeftArea`, `auxiliaryTopRightArea`). Nenhuma dimensão do notch é fixa no código.

O projeto compila para macOS 15 ou mais novo. Liquid Glass usa `glassEffect` no macOS 26+ e material translúcido antes disso.

## Arquitetura

```
Notch/
├── App/            entrada, AppDelegate, AppEnvironment (reúne os serviços)
├── Core/           NotchManager (estado, janela, mouse), NotchPanel, ScreenManager,
│                   MouseTracker, ActivityManager, HotKeyManager, StatusItemController,
│                   WidgetLayout (páginas e tamanhos), PermissionManager
├── DesignSystem/   cores, tipografia, espaçamentos, materiais, DynamicNotchShape, componentes
├── Motion/         MotionTokens, SpringPresets, NotchAnimations, NotchTransitions, MotionSettings
├── Views/          raiz, painel aberto, aviso temporário, editor de widgets
├── Widgets/        um diretório por widget + WidgetRegistry
├── Plugins/        widgets instalados sem recompilar (ver PLUGINS.md)
├── Services/       música, calendário, bateria e sistema, arquivos
├── Settings/       AppSettings (UserDefaults) e a janela de configurações
└── Persistence/    JSONStore (arquivos em ~/Library/Application Support/Notch)
```

Pontos que explicam o comportamento:

- **Janela**: um `NSPanel` sem borda, não ativador, acima da barra de menus, de tamanho fixo e transparente. O notch é desenhado dentro dele por `DynamicNotchShape`, cujos largura, altura e raios são animáveis juntos.
- **Vários monitores**: o `ScreenManager` escolhe a tela ativa (a do cursor, entre as permitidas) e publica as outras em `mirrors`. O `NotchManager` mantém uma janela leve por tela repetida (`MirrorNotchView`), que desenha o notch fechado, a atividade e os avisos com as medidas daquela tela. Quando o cursor chega a outra tela com o notch fechado, a janela principal muda para ela. As telas desligadas ficam em `excludedScreens`, pelo identificador estável do monitor.
- **Cliques atravessam**: `ignoresMouseEvents` fica ligado sempre que o cursor está fora da forma visível, então a parte transparente nunca bloqueia os menus nem os aplicativos atrás.
- **Foco**: `becomesKeyOnlyIfNeeded` faz o painel só pegar o teclado quando um campo de texto é clicado. Ao fechar, o teclado volta para o aplicativo anterior.
- **Estados**: `NotchState` tem dez casos. Só o `NotchManager` troca de estado, sempre dentro de uma mola interrompível. Abrir passa por `expanding` (forma cresce, conteúdo entra depois) e fechar por `collapsing` (conteúdo some, forma encolhe).
- **Atividades**: serviços publicam no `ActivityManager`. Atividades contínuas vão para as laterais por prioridade (temporizador, agentes, música). Os anéis de uso (`UsageService`) ficam sempre visíveis nas pontas e não disputam essa prioridade. Avisos temporários viram um aviso discreto se o painel já estiver aberto, então nunca fecham a bandeja nem o editor.
- **Som, Desempenho e Rede**: telas de acesso rápido da barra de cima (`Widgets/Central`), abertas por `NotchManager.showCentral`. Só medem enquanto estão à vista. Processos vêm do `ps` e do `libproc`, rede do `nettop` (por pseudoterminal, porque com um cano comum ele segura a saída) e `ProcessOwner` agrupa os ajudantes no aplicativo certo.
- **Volume por aplicativo**: o macOS não tem esse controle. `AppVolumeTap` recebe o som do app por um process tap, aplica o volume e toca na mesma saída. O app só é silenciado depois que o Orbe comprova que ouve o som dele; sem a permissão, o som continua normal.
- **Persistência**: JSON simples em vez de SwiftData, porque os dados são poucas listas pequenas.

## Criar um widget novo

1. Acrescente o caso em `WidgetKind` (`Core/WidgetLayout.swift`) com título, ícone e tamanhos suportados.
2. Crie a view em `Widgets/<Nome>/`, recebendo `size: WidgetSize`.
3. Adicione uma linha em `Widgets/WidgetRegistry.swift`.

Ele aparece sozinho na galeria do modo de edição e nas configurações.

Para criar um widget sem mexer no aplicativo, veja [`PLUGINS.md`](PLUGINS.md).

## Testes automatizados

`./Scripts/test.sh` testa os plugins, a leitura do layout e os atalhos de edição. Funciona só com as Command Line Tools. O `Package.swift` existe apenas para isso; o aplicativo continua sendo compilado pelo `Notch.xcodeproj`.

## Ajustar o movimento

Todas as durações estão em `Motion/MotionTokens.swift` e todas as molas em `Motion/SpringPresets.swift`. Velocidade, elasticidade e intensidade também mudam em Configurações > Animações, com visualização ao vivo.

## Testar sem o mouse

A compilação Debug aceita comandos em `http://127.0.0.1:47821/debug/<comando>` (`open`, `close`, `page=1`, `edit=1`, `timer=25`, `snapshot=/caminho.png`, `stats`, `uso` (ou `uso=claude` para ligar e desligar a conta), `screens` para conferir a escolha de tela com três monitores de exemplo, `fakescreens=1` e `fakemirror=1` para ver a página Telas e o notch repetido sem outro monitor). Eles não existem na versão Release.

## Medições (23/12/2026, neste Mac, com `ps` e `top`)

| Situação | CPU | Memória |
|---|---|---|
| Fechado, sem atividade, 20 s | 0,0% | 29 MB |
| Compacto com um agente ativo, 10 s sem mexer o mouse | cerca de 0,4% | 63 a 72 MB após abrir o painel |
| Compacto, com o mouse em uso em outros aplicativos | cerca de 1% | idem |

Energy Impact pelo Instruments e contagem de quadros durante as animações não foram medidos.

## Assinatura

`Scripts/build.sh` assina com o certificado "Apple Development" do Keychain, se existir, e cai para assinatura local (ad-hoc) se não existir. Com o certificado, o macOS lembra as permissões entre atualizações. Não é preciso conta paga de desenvolvedor.

## Limites conhecidos

- Controle de música só para Apple Music e Spotify. YouTube, Safari e Chrome não oferecem interface pública de controle.
- O visualizador de música é decorativo: não lê o áudio real.
- "Abrir evento" abre o aplicativo Calendário, não o evento específico.
- Temperatura não aparece: não há interface pública para lê-la.
- Itens da barra de menus de outros aplicativos não podem ser reorganizados por API pública.
- A detecção de tela cheia observa se a janela da barra de menus está visível. Funciona por observação, não por uma API dedicada.

## Redesign de 23/12/2026

- **Alturas dinâmicas:** `Core/WidgetMetrics.swift` decide a altura de cada linha pelo estado do widget (música tocando 116, desconectado 56, cartões de apps 80, Dock 86, demais 132).
- **Cartões de apps:** `Widgets/Apps/AppCards.swift` (Claude, ChatGPT, WhatsApp, Discord). O layout novo é salvo em `layout2.json`.
- **Dock magnético:** `Widgets/Shortcuts/ShortcutsWidget.swift` (`DockRow`). Liga e desliga no menu "…" dos favoritos.
- **Áudio:** `Services/AudioActivityService.swift` lê do Core Audio quais apps usam o microfone ou tocam som. Serve para o indicador do Discord e para a pausa automática da música (Configurações > Widgets > Música, desligada por padrão).
- **Discord:** os botões enviam ⌘⇧M e ⌘⇧D direto ao Discord e exigem a permissão de Acessibilidade. O estado mutado não é conhecido; para isso seria preciso o RPC oficial do Discord com um aplicativo próprio no portal de desenvolvedores.
- **Durações:** todas em `Motion/MotionTokens.swift`.
- Não feito nesta rodada: central de vídeo com título e miniatura (pede extensão de navegador), perfis de uso, arrastar para reorganizar o Dock, galeria visual de widgets.

## Largura por página e pauta de reunião

- Cada página tem `columns` (8 a 26) em `WidgetPage`. O painel estica para os lados conforme esse número; a largura das configurações vale para 12 colunas. No modo de edição há dois botões para deixar a página mais estreita ou mais larga.
- O tamanho "Largo" ocupa 8 colunas; "Largura completa" ocupa a linha toda da página.
- O leiaute é salvo em `layout4.json` (era `layout3.json` nesta rodada). Widgets que a versão atual não conhece são ignorados na leitura, sem perder o resto da página.
- A página "Reunião" usa `Widgets/Prompter/PrompterWidget.swift`, que lê as mesmas notas do widget Notas.
- O tema "Borda de vidro" fica em `DesignSystem/Materials.swift` (`NotchBackground`, caso `.edge`).

## Prévia, brilho, puxar para fixar, rolagem, contagem e sons

- Prévia: `Views/PeekView.swift` (`PeekContent.current` decide o que mostrar). O `NotchManager` marca `peeking` ao entrar em `.hovering`; o painel só abre inteiro depois de `previewDwell`.
- Brilho que segue o cursor: `PointerGlow` e `PointerGlowOverlay` no mesmo arquivo; o ponto é atualizado em `NotchManager.updateGlow`.
- Puxar para fixar: `NotchManager.dragPull` / `endPull`, ligado ao arrasto da barra de cima em `ExpandedNotchView`.
- Capa no fundo do player: `MusicService.glowImage` desfoca a capa uma vez por música.
- Rolagem automática da pauta: `PrompterWidget.toggleRolling`.
- Contagem para a reunião: `CalendarService.soon` e `updateCountdown` (atividade ao vivo "meeting", abre a pauta).
- Sons: `Services/SoundService.swift`, gerados no próprio app.
- Tudo pode ser desligado em Configurações > Interações.
- Comandos de teste (só na versão Debug): `/debug/mouse=dx,dy`, `/debug/pull=N`, `/debug/endpull`, `/debug/sound=open|close|done`.

## Fluidez da abertura (24/12/2026)

Medido com `FrameMeter` (só em Debug): `/debug/fps` começa a gravar e `/debug/fpsread` devolve o intervalo entre quadros em milissegundos.

- Antes: a primeira abertura parava a thread principal por 636 ms e as seguintes perdiam de 1 a 4 quadros, porque o painel inteiro era construído 70 ms depois de a forma começar a crescer.
- Agora o painel é montado antes (`contentMounted`), 0,2 s depois de o cursor chegar, e some da memória 8 s depois de fechar. Ao iniciar, `prewarm()` faz um ensaio com a janela transparente.
- O conteúdo já nasce no tamanho final. Só a máscara anima, então não há novo cálculo de layout a cada quadro.
- `panelRevealed` diz aos widgets se o painel está visível. A câmera e a rolagem da pauta param quando ele fica falso.
- A camada do painel precisa ficar fora da pilha da prévia e dos avisos: junta, o tamanho dela empurra os dois para fora da tela.

## Orbe e o nome novo (24/12/2026)

- O aplicativo se chama Mac Orbe. O alvo do Xcode, o módulo, o identificador (`local.felipe.notch`) e a pasta de dados continuam `Notch`, para não perder permissões nem preferências.
- `DesignSystem/Orbe.swift`: `OrbeFigure` só desenha; `OrbeCorner` decide humor, piscada, pulo e olhar; `WelcomeView` são as boas-vindas (uma vez, e ao clicar no Orbe).
- Medido com o Orbe na tela: abrir perde no máximo 1 quadro, fechar nenhum. Aberto, o aplicativo usa cerca de 6% de um núcleo; fechado, 0%.
- Vídeo: `Video/src/films/orbe.js` (cenas), `Video/src/orbe.js` (personagem), `Video/src/mac3d.js` (notebook). Render: `node render.mjs --film orbe --gpu 1 --workers 5 --out output/orbe-mudo.mp4`. Tudo é cortado em 150 BPM.
