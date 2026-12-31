<p align="center">
  <img src="Documentation/midia/capa.png" alt="Mac Orbe" width="760">
</p>

<h1 align="center">Mac Orbe</h1>

<p align="center">
  <b>A little guy named Orbe lives in your MacBook's notch.</b><br>
  Move your cursor to the top of the screen and he opens up.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-0B0D0C" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-FF5A4F" alt="Swift, SwiftUI and AppKit">
  <img src="https://img.shields.io/badge/dependencies-none-2AC84D" alt="No dependencies">
  <img src="https://img.shields.io/badge/license-MIT-FFC42A" alt="MIT license">
</p>

<p align="center">
  <b>English</b> · <a href="#português">Português</a>
</p>

![Mac Orbe opening](Documentation/midia/demo.gif)

▶️ [Watch the launch video](Documentation/midia/mac-orbe.mp4) (44 seconds, with sound)

Mac Orbe is a native macOS app that turns the notch into a small control center: music, calendar, files, timer, notes and your favorite apps. It is open source. Change it, improve it, make your own Orbe.

## Contents

- [What it does](#what-it-does)
- [Install](#install)
- [How to use it](#how-to-use-it)
- [Make it yours with AI](#make-it-yours-with-ai)
- [Project structure](#project-structure)
- [Connect your coding agent](#connect-your-coding-agent)
- [Privacy](#privacy)
- [Known limits](#known-limits)
- [Contributing](#contributing)

## What it does

| Page | What you get |
|---|---|
| **Home** | Spotify and Apple Music player, cards for Claude, ChatGPT, WhatsApp and Discord, calendar, and an app shelf |
| **Focus** | Timer, battery, CPU, memory, coding agents and notes |
| **Meeting** | Your talking points in large type, right below the camera, with auto-scroll |
| **Files** | File tray, clipboard history (off until you turn it on) and camera mirror |
| **Quick access** | Volume of each app, output and microphone; what is using the CPU and memory; who is using the internet, with ping and speed tests |

**And Orbe?** He sits in the corner of the panel. He blinks, follows your cursor with his eyes, dances when music plays and celebrates when a coding agent finishes. Click him and he jumps.

**New in 0.9.0**

- **Update from inside the app:** when a new version is out, Mac Orbe shows **Update now ("Atualizar agora")** in **Settings > General ("Geral") > Updates ("Atualizações")** and in the menu bar menu. It downloads the version from GitHub, checks the file, swaps the app and reopens by itself.
- **Update automatically ("Atualizar automaticamente"):** turn it on in the same place and Orbe does all of that on its own while the Mac is idle. It is off by default.
- **If the new version does not open, the previous one comes back.** The old app is only removed after the new one opens.

If you are on 0.8.1 or earlier, download 0.9.0 by hand this time. The button works from 0.9.0 onwards. After an update, macOS may ask for permissions such as calendar or camera again.

**New in 0.8.1**

- **Three new Orbe looks:** Backend, DevOps and QA, in **Settings > Orbe**. Backend grabs a coffee at work.
- **Orbe follows your Focus:** Do Not Disturb, Work and Personal change him on their own if you grant Full Disk Access. Without it, set up each Focus in System Settings > Focus > Focus Filters > Mac Orbe. You can also pick the mode by hand in **Settings > Orbe**, or with the links `macorbe://modo/trabalho`, `naoperturbe`, `pessoal` and `auto` (handy in the Shortcuts app).
- **Claude limit for the whole account:** the number now includes what you use on the website and app, not only in the terminal.

Made by [Nicolas Almeida](https://github.com/AlmeidaSNicolas).

**New in 0.8.0**

- **Sound, Performance and Network, one click away:** three buttons at the top of the open notch.
  - **Sound:** a volume for each app, plus the output device and the microphone. The first time you change an app's volume, macOS asks for permission to use system audio.
  - **Performance:** what is using the CPU and the memory, grouped by app.
  - **Network:** who is using the internet right now, with ping and speed tests that only run when you click.
- **Orbe looks:** in **Settings > Orbe** pick Original, DJ or Dev and a color. He shows up in the closed notch and naps after 2 idle minutes. Made by [Nicolas Almeida](https://github.com/AlmeidaSNicolas).
- **Usage percentage next to the ring:** the closed notch now shows the number (turn it off in **Settings > Widgets**). When the reading is old, ring and number turn grey and the widget says how long ago it was updated. Made by [Nicolas Almeida](https://github.com/AlmeidaSNicolas).

**New in 0.7.0**

- **Codex, Antigravity and Grok usage in the notch:** besides Claude Code, the ring and the "Uso dos agentes" widget show how much of your plan you have used in these three tools. It is off by default: turn each one on in **Settings > Widgets**. Made by [Lucas Canto](https://github.com/eulucaslim).

**New in 0.6.0**

- **Claude Code usage in the notch:** a ring at the edge of the notch fills up as you use the 5-hour window of your plan, and the "Uso dos agentes" widget shows the 5-hour and weekly percentages with the renewal time. It is off by default: turn it on in **Settings > Widgets**. It works on paid plans and reads no conversations; to include what you use on the website and app, it asks Claude Code for your account total every 5 minutes. Made by [Lucas Canto](https://github.com/eulucaslim).
- **Installer in `.dmg`:** open it and drag Mac Orbe to your Applications folder.

**New in 0.5.0**

- **Album cover with no setup:** with Spotify or Apple Music open, the cover, the song name and the controls show up in the panel right away. The first time, macOS asks if Mac Orbe can control the music app. To turn it off, go to **Settings > Widgets**. Made by [Lucas Canto](https://github.com/eulucaslim).
- **New version alert:** turn it on in **Settings > General ("Geral") > Updates ("Atualizações")** and Orbe tells you in the notch when a new version is out, with a button that opens the download page. It never downloads or installs anything by itself, and it is off by default. Made by [Nicolas Almeida](https://github.com/AlmeidaSNicolas).

**New in 0.4.0**

- **Screenshots, the easy way:** press `⇧⌘S`, drag an area and let go. The screenshot flies up to the notch, already copied, so you just paste with `⌘V`. Click a window to grab only that window, or press Space for the whole screen. Prefer other keys? Change them in **Settings > Shortcuts** ("Atalhos").
- **Download alerts:** Orbe tells you when a download finishes.
- **Ask ChatGPT in the notch:** the answer comes through Codex, OpenAI's official tool. You need Codex installed and signed in. Without it, the card copies your question and opens ChatGPT.
- **Water and break reminders:** a little cup by the notch reminds you to drink water and take a break.
- **Orbe's mood:** he gets sleepy when the battery is low and sweats when the Mac is under heavy load.
- **Bluetooth headphones:** an alert when they connect, with the battery level when macOS reports it.
- **Smaller images and zip files:** right-click a file in the tray. The result is a new file next to the original.
- **Pull request alerts:** for the public GitHub repositories you add.
- **Long commands:** put `Scripts/orbe` in front of a build or test, and Orbe tells you when it ends.
- **Dancing to the beat:** Orbe follows the rhythm of Spotify or Apple Music.
- **Every monitor:** the notch and its alerts show on all your monitors at once, and the panel opens on the one your cursor is on. In **Settings > Displays** ("Telas") you pick which monitors get Orbe, one by one.
- **New Settings window:** a sidebar with one icon per page, a short description on each page and a drawing of your monitors in their real arrangement. It can be resized and goes full screen.
- **Panel editor:** in **Settings > Panel** ("Painel") you build each page: drag widgets to reorder, change their size, and add new ones from the widget catalog.
- **Search and backup:** search any setting from the sidebar, and export or import your settings and pages as a file.

Download alerts, reminders, pull request alerts and dancing to the beat are off until you turn them on in **Settings > Widgets**.

| Home | Focus |
|---|---|
| ![Home](Documentation/midia/shot-inicio.png) | ![Focus](Documentation/midia/shot-foco.png) |
| **Meeting** | **Files** |
| ![Meeting](Documentation/midia/shot-reuniao.png) | ![Files](Documentation/midia/shot-arquivos.png) |

> The app interface is in Portuguese for now. Translating it is a great first contribution, and there is a ready-made prompt for it below.

## Install

You need a Mac with macOS 15 or later. A MacBook with a notch is ideal. On other screens, Orbe draws an island at the top.

### Download the app

1. Download `Mac-Orbe.dmg` from the [latest release](https://github.com/fhecout/mac-orbe/releases/latest).
2. Open it and drag **Mac Orbe** to the **Applications** folder.
3. Open Mac Orbe from there. macOS blocks it the first time, because the app is not notarized by Apple. Close the warning (do not move the app to the Trash).
4. Go to **System Settings > Privacy & Security**, scroll down to **Security** and click **Open Anyway**. Confirm with your password or Touch ID.

You need to do this for each version you download by hand. Because the download has a local (ad-hoc) signature, macOS may ask for permissions such as calendar or camera again after an update.

### Build from source

You also need Xcode 16 or later.

```bash
git clone https://github.com/fhecout/mac-orbe.git
```

```bash
cd mac-orbe && make run
```

Prefer not to use git? Click **Code > Download ZIP**, unzip it, open Terminal in the folder and run `make run`.

`make run` builds the app, installs it in `~/Applications/Mac Orbe.app` and opens it. The other common tasks are `make build`, `make dmg`, `make test` and `make clean`.

## How to use it

- **Open:** move the cursor to the notch. Move it away and the panel closes. `Esc` also closes it.
- **Pin:** click the pin, or pull the top bar down.
- **Change page:** swipe sideways on the trackpad.
- **Edit widgets:** click the grid icon.
- **Keep a file:** drag it to the notch. Only a reference is stored, so removing it from the tray never deletes or moves the original.
- **More options:** right-click the notch.

| Shortcut | Action | Shortcut | Action |
|---|---|---|---|
| `⌃⌥N` | Open | `⌃⌥O` | New note |
| `⌃⌥M` | Music | `⌃⌥T` | Timer |
| `⌃⌥C` | Calendar | `⌃⌥P` | Pin |
| `⌃⌥B` | File tray | `⇧⌘S` | Screenshot |

You can change every shortcut in Settings.

## Make it yours with AI

![Different Orbes](Documentation/midia/your-orbe.gif)

You don't need to know Swift. Download the project, open the folder in an AI coding tool (Claude Code, Codex, Cursor or another one) and paste a prompt.

**Start here**

```text
This is Mac Orbe, a native macOS app in Swift, SwiftUI and AppKit that lives in the MacBook notch.
Read README.md and Documentation/MANUTENCAO.md first. Then explain in simple words how the project
is organized and suggest three small improvements I could make. Do not change any file yet.
```

**Change how Orbe looks**

```text
In Notch/DesignSystem/Orbe.swift, make Orbe [purple, with three eyes and a small top hat].
Keep his blinking, the eyes that follow the cursor and the jump on click.
Build with ./Scripts/build.sh --install --open and fix any error until it opens.
```

**Create a widget**

```text
Create a new widget for Mac Orbe that [counts how many glasses of water I drank today].
Follow the pattern of the files in Notch/Widgets, register it in WidgetRegistry.swift and add any
new Swift file to Notch.xcodeproj. Use only public Apple APIs, with no external libraries, no
account and no network. Save data locally. Then build with ./Scripts/build.sh --install --open.
```

**Translate the app**

```text
The Mac Orbe interface is written in Portuguese. Move all user-facing text to a String Catalog,
keep Portuguese and add [English]. The app must follow the system language.
Do not change any behavior. Build it and list everything you translated.
```

**Rules worth adding to any prompt:** no private APIs, no telemetry, ask for a permission only when the user turns the feature on, and never delete original files from the tray.

## Project structure

The internal names are still `Notch`, the first name of the project.

```text
Notch/
├── App/            Startup, menu bar and welcome window
├── Core/           Window, states, mouse and screens
├── DesignSystem/   Colors, shapes, materials and Orbe (Orbe.swift)
├── Motion/         Durations, springs and transitions
├── Persistence/    Local storage
├── Resources/      App icon
├── Services/       Music, audio, sounds
├── Settings/       Preferences
├── Views/          Open, closed and preview states
└── Widgets/        One folder per widget
Scripts/            Build, icon and coding-agent hooks
Video/              Launch video, animated in code
Documentation/      Technical notes (Portuguese)
```

Good places to start: `DesignSystem/Orbe.swift` for the character, `Motion/SpringPresets.swift` for the feel of the animation and `Widgets/` for new features.

## Connect your coding agent

Any tool can send an event to Orbe. He listens only on your own Mac.

```bash
./Scripts/notch-event done "Build finished" "Claude Code" "My project"
```

The statuses are `running`, `processing`, `waiting`, `done` and `error`. For a long command, put `Scripts/orbe` in front of it:

```bash
./Scripts/orbe npm run build
```

To connect Claude Code with its official hooks, see [`Documentation/AGENTES.md`](Documentation/AGENTES.md).

To keep an eye on your Claude Code, Codex, Antigravity and Grok plan limits in the notch, turn them on in **Settings > Widgets > Agent usage ("Uso dos agentes")**.

## Privacy

- No account, no server and no telemetry.
- Your data stays in `~/Library/Application Support/Notch`.
- Calendar, camera, Downloads folder, system audio and screen recording (screenshots) permissions are requested only when you use the feature that needs them. Automation is requested the first time Spotify or Apple Music is detected, to show the album cover; you can turn it off in Settings.
- For the Orbe to follow your Focus, you can grant Full Disk Access; the app only reads the file where macOS records which Focus is on.
- Download alerts look only at the names, sizes and download mark of files in the Downloads folder, never at their contents.
- To dance to the beat, Orbe listens only to Spotify or Apple Music, and only while the panel is open. Nothing is recorded.
- To change the volume of one app, its sound passes through Orbe on the way to the speakers, only while that app is not at 100%. Nothing is recorded.
- The network screen counts how much data each app uses, never what is in it, and only while it is open.
- Clipboard history is off by default. Content marked as confidential, or coming from password managers, is ignored.
- The only internet connections are:
  - the Spotify album cover, while music is on;
  - your question to ChatGPT, sent to OpenAI through Codex, if you choose to get answers in the notch;
  - the pull request list from GitHub, every 5 minutes, if you add a repository;
  - your plan usage, checked by the tool itself (Claude Code every 5 minutes; Codex, Antigravity or Grok every 15), only if you turn it on;
  - the new version check and download on GitHub, only if you turn it on in Settings or ask for it;
  - the ping (to 1.1.1.1) and the macOS speed test (Apple servers), only when you click Test.

## Known limits

- Music control works with Spotify and Apple Music only.
- On the other monitors Orbe shows the closed notch, the running activity and the alerts. The full panel opens on one monitor at a time.
- The music visualizer is decorative. It does not read the real audio.
- Headphone battery appears only when macOS reports it. Some models show only that they connected.
- Each ChatGPT question in the notch is independent, and it does not appear in your ChatGPT history.
- Pull request alerts work only with public repositories.
- The Discord buttons send keyboard shortcuts and need the Accessibility permission. The real mute state is not shown.
- Following the Focus through Full Disk Access only covers Do Not Disturb, Work and Personal; for the others, use the Focus filter. It reads a file macOS does not document, so a system update can break it, and after updating the app you may need to grant Full Disk Access again.
- The downloadable version is not notarized by Apple.

## Contributing

1. Fork the repository and create a branch.
2. Make your change and check that `make build` ends with `BUILD SUCCEEDED`.
3. Open a pull request with a screenshot or a short video.

Bugs and ideas are welcome in [Issues](https://github.com/fhecout/mac-orbe/issues). Made a different Orbe? Show it there too.

## Why "Orbe"?

*Orbe* is Portuguese for orb. It is a small world of your own at the top of the screen, and the O is an eye that is always open.

## License

[MIT](LICENSE). Use it, change it and share it. Third-party notes are in [LICENSES.md](LICENSES.md).

Made by [Felipe Couto](https://github.com/fhecout).

---

# Português

<p>
  <a href="#mac-orbe">English</a> · <b>Português</b>
</p>

**Um bonequinho chamado Orbe mora no notch do seu MacBook.** Leve o cursor até o topo da tela e ele abre.

O Mac Orbe é um aplicativo nativo para macOS que transforma o recorte da câmera em uma pequena central: música, calendário, arquivos, timer, notas e seus apps favoritos. O código é aberto. Mude, melhore e faça o seu próprio Orbe.

▶️ [Assista ao vídeo de lançamento](Documentation/midia/mac-orbe.mp4) (44 segundos, com som)

## O que ele faz

| Página | O que tem |
|---|---|
| **Início** | Player do Spotify e do Apple Music, cartões de Claude, ChatGPT, WhatsApp e Discord, calendário e uma prateleira de apps |
| **Foco** | Timer, bateria, processador, memória, agentes de código e notas |
| **Reunião** | Sua pauta em letra grande, logo abaixo da câmera, com rolagem automática |
| **Arquivos** | Bandeja de arquivos, histórico da área de transferência (desligado até você ligar) e espelho da câmera |
| **Acesso rápido** | Volume de cada app, da saída e do microfone; o que está usando o processador e a memória; quem está usando a internet, com teste de ping e de velocidade |

**E o Orbe?** Ele fica no canto do painel. Pisca, segue o cursor com os olhos, dança quando toca música e comemora quando um agente de código termina. Clique nele e ele pula.

**Novidades da 0.9.0**

- **Atualização por dentro do app:** quando sai uma versão nova, o Mac Orbe mostra **Atualizar agora** em **Configurações > Geral > Atualizações** e também no menu da barra de menus. Ele baixa a versão daqui do GitHub, confere o arquivo, troca o aplicativo e reabre sozinho.
- **Atualizar automaticamente:** ligue essa opção no mesmo lugar e ele faz tudo isso sozinho quando o Mac estiver parado. Vem desligada.
- **Se a versão nova não abrir, a anterior volta.** O aplicativo antigo só sai depois que o novo abre.

Quem está na 0.8.1 ou em uma versão anterior precisa baixar a 0.9.0 à mão desta vez. O botão vale da 0.9.0 em diante. Depois de atualizar, o macOS pode pedir de novo permissões como calendário ou câmera.

**Novidades da 0.8.1**

- **Três visuais novos do Orbe:** Backend, DevOps e QA, em **Configurações > Orbe**. O Backend pega um café no trabalho.
- **O Orbe acompanha o seu foco:** Não perturbe, Trabalho e Pessoal mudam o jeito dele sozinhos se você liberar o Acesso Total ao Disco. Sem isso, configure cada foco em Ajustes do Sistema > Foco > Filtros de foco > Mac Orbe. Também dá para escolher o modo à mão em **Configurações > Orbe**, ou com os links `macorbe://modo/trabalho`, `naoperturbe`, `pessoal` e `auto` (úteis no app Atalhos).
- **Limite do Claude da conta inteira:** o número agora conta também o uso pelo site e pelo app, não só pelo terminal.

Feito por [Nicolas Almeida](https://github.com/AlmeidaSNicolas).

**Novidades da 0.8.0**

- **Som, Desempenho e Rede a um clique:** três botões no topo do notch aberto.
  - **Som:** um volume para cada aplicativo, além da saída e do microfone. Na primeira vez que você muda o volume de um aplicativo, o macOS pede permissão para usar o áudio do sistema.
  - **Desempenho:** o que está usando o processador e a memória, agrupado por aplicativo.
  - **Rede:** quem está usando a internet agora, com testes de ping e de velocidade que só rodam quando você clica.
- **Visuais do Orbe:** em **Configurações > Orbe** escolha entre Original, DJ e Dev e a cor. Ele aparece no notch fechado e tira uma soneca depois de 2 minutos sem uso. Feito por [Nicolas Almeida](https://github.com/AlmeidaSNicolas).
- **Porcentagem ao lado do anel:** o notch fechado agora mostra o número (dá para desligar em **Configurações > Widgets**). Quando a leitura está velha, o anel e o número ficam cinza e o widget diz há quanto tempo foi atualizado. Feito por [Nicolas Almeida](https://github.com/AlmeidaSNicolas).

**Novidades da 0.7.0**

- **Uso do Codex, Antigravity e Grok no notch:** além do Claude Code, o anel e o widget "Uso dos agentes" mostram quanto do plano você já usou nessas três ferramentas. Vem desligado: ligue cada uma em **Configurações > Widgets**. Feito por [Lucas Canto](https://github.com/eulucaslim).

**Novidades da 0.6.0**

- **Uso do Claude Code no notch:** um anel na ponta do notch enche conforme você usa a janela de 5 horas do seu plano, e o widget "Uso dos agentes" mostra as porcentagens de 5 horas e da semana, com a hora da renovação. Vem desligado: ligue em **Configurações > Widgets**. Funciona nos planos pagos e não lê conversas; para contar também o uso pelo site e pelo app, pede ao Claude Code o total da conta a cada 5 minutos. Feito por [Lucas Canto](https://github.com/eulucaslim).
- **Instalador em `.dmg`:** abra e arraste o Mac Orbe para a pasta Aplicativos.

**Novidades da 0.5.0**

- **Capa do álbum sem configurar nada:** com o Spotify ou o Apple Music aberto, a capa, o nome da música e os controles já aparecem no painel. Na primeira vez o macOS pergunta se o Mac Orbe pode controlar o aplicativo de música. Para desligar, vá em **Configurações > Widgets**. Feito por [Lucas Canto](https://github.com/eulucaslim).
- **Aviso de versão nova:** ligue em **Configurações > Geral > Atualizações** e o Orbe avisa no notch quando sair uma versão nova, com um botão que abre a página de download. Ele não baixa nem instala nada sozinho e vem desligado. Feito por [Nicolas Almeida](https://github.com/AlmeidaSNicolas).

**Novidades da 0.4.0**

- **Print de tela do jeito fácil:** aperte `⇧⌘S`, arraste a área e solte. O print sobe até o notch, já copiado, e é só colar com `⌘V`. Clique em uma janela para pegar só ela, ou aperte Espaço para a tela inteira. Prefere outras teclas? Troque em **Configurações > Atalhos**.
- **Aviso de download:** o Orbe avisa quando um download termina.
- **Pergunte ao ChatGPT no notch:** a resposta vem pelo Codex, a ferramenta oficial da OpenAI. É preciso ter o Codex instalado e com a conta conectada. Sem ele, o cartão copia a pergunta e abre o ChatGPT.
- **Lembretes de água e de pausa:** um copinho no notch lembra você de beber água e fazer uma pausa.
- **Humor do Orbe:** ele fica com sono quando a bateria está fraca e sua quando o Mac está pesado.
- **Fone Bluetooth:** um aviso quando ele conecta, com a bateria quando o macOS informa.
- **Diminuir imagem e criar zip:** clique com o botão direito em um arquivo da bandeja. O resultado é um arquivo novo ao lado do original.
- **Aviso de pull request:** para os repositórios públicos do GitHub que você cadastrar.
- **Comandos demorados:** coloque `Scripts/orbe` na frente de um build ou teste e o Orbe avisa quando acabar.
- **Dança no ritmo:** o Orbe acompanha as batidas do Spotify ou do Apple Music.
- **Todos os monitores:** o notch e os avisos aparecem em todos os seus monitores ao mesmo tempo, e o painel abre naquele em que o cursor está. Em **Configurações > Telas** você escolhe, um por um, quais monitores recebem o Orbe.
- **Configurações novas:** barra lateral com um ícone por página, um resumo em cada página e um desenho dos seus monitores na posição real. A janela pode ser redimensionada e vai para tela cheia.
- **Editor do painel:** em **Configurações > Painel** você monta cada página: arrasta os widgets para trocar de lugar, muda o tamanho e adiciona novos pelo catálogo.
- **Busca e backup:** procure qualquer ajuste pela barra lateral, e exporte ou importe suas configurações e páginas em um arquivo.

Os avisos de download e de pull request, os lembretes e a dança no ritmo ficam desligados até você ligar em **Configurações > Widgets**.

## Instalar

Você precisa de um Mac com macOS 15 ou mais novo. O ideal é um MacBook com notch. Em outras telas, o Orbe desenha uma ilha no topo.

### Baixar o aplicativo

1. Baixe o `Mac-Orbe.dmg` na [versão mais recente](https://github.com/fhecout/mac-orbe/releases/latest).
2. Abra e arraste o **Mac Orbe** para a pasta **Applications** (Aplicativos).
3. Abra o Mac Orbe por lá. O macOS bloqueia na primeira vez, porque ele não é autenticado pela Apple. Feche o aviso (não mova o aplicativo para o Lixo).
4. Vá em **Ajustes do Sistema > Privacidade e Segurança**, desça até **Segurança** e clique em **Abrir Mesmo Assim**. Confirme com sua senha ou Touch ID.

Isso é necessário a cada versão que você baixar à mão. Como o download tem assinatura local (ad-hoc), o macOS pode pedir de novo permissões como calendário ou câmera depois de uma atualização.

### Compilar pelo código

Você também precisa do Xcode 16 ou mais novo.

```bash
git clone https://github.com/fhecout/mac-orbe.git
```

```bash
cd mac-orbe && make run
```

Não usa git? Clique em **Code > Download ZIP**, descompacte, abra o Terminal na pasta e rode `make run`.

O `make run` compila, instala em `~/Applications/Mac Orbe.app` e abre. As outras tarefas comuns são `make build`, `make dmg`, `make test` e `make clean`.

## Como usar

- **Abrir:** leve o cursor até o notch. Tire o cursor e o painel fecha. `Esc` também fecha.
- **Fixar:** clique no alfinete ou puxe a barra de cima para baixo.
- **Trocar de página:** deslize para os lados no trackpad.
- **Editar widgets:** clique no ícone de grade.
- **Guardar um arquivo:** arraste até o notch. Só uma referência é guardada, então remover da bandeja nunca apaga nem move o original.
- **Mais opções:** clique com o botão direito no notch.

Atalhos: `⌃⌥N` abre, `⌃⌥M` música, `⌃⌥C` calendário, `⌃⌥B` bandeja, `⌃⌥O` nova nota, `⌃⌥T` timer, `⌃⌥P` fixa e `⇧⌘S` tira print: arraste a área e cole com `⌘V`. Todos podem ser trocados em Configurações.

## Mude com IA

Você não precisa saber Swift. Baixe o projeto, abra a pasta em uma ferramenta de código com IA (Claude Code, Codex, Cursor ou outra) e cole um prompt.

**Comece por aqui**

```text
Este é o Mac Orbe, um aplicativo nativo para macOS em Swift, SwiftUI e AppKit que vive no notch do MacBook.
Leia primeiro o README.md e o Documentation/MANUTENCAO.md. Depois me explique em palavras simples como o
projeto é organizado e sugira três melhorias pequenas que eu possa fazer. Não altere nenhum arquivo ainda.
```

**Mude a aparência do Orbe**

```text
Em Notch/DesignSystem/Orbe.swift, deixe o Orbe [roxo, com três olhos e uma cartola pequena].
Mantenha a piscada, os olhos que seguem o cursor e o pulo ao clicar.
Compile com ./Scripts/build.sh --install --open e corrija os erros até ele abrir.
```

**Crie um widget**

```text
Crie um widget novo para o Mac Orbe que [conte quantos copos de água eu bebi hoje].
Siga o padrão dos arquivos em Notch/Widgets, registre em WidgetRegistry.swift e adicione os arquivos
Swift novos ao Notch.xcodeproj. Use só APIs públicas da Apple, sem bibliotecas externas, sem conta e
sem rede. Salve os dados localmente. Depois compile com ./Scripts/build.sh --install --open.
```

**Traduza o aplicativo**

```text
A interface do Mac Orbe está em português. Mova todos os textos visíveis para um String Catalog,
mantenha o português e adicione [inglês]. O aplicativo deve seguir o idioma do sistema.
Não mude nenhum comportamento. Compile e liste tudo o que você traduziu.
```

**Regras que valem para qualquer prompt:** nada de APIs privadas, nada de telemetria, pedir permissão só quando a pessoa ligar o recurso e nunca apagar arquivos originais da bandeja.

## Ligue o seu agente de código

Qualquer ferramenta pode mandar um evento para o Orbe. Ele escuta apenas no seu próprio Mac.

```bash
./Scripts/notch-event done "Compilação concluída" "Claude Code" "Meu projeto"
```

Para um comando demorado, coloque `Scripts/orbe` na frente:

```bash
./Scripts/orbe npm run build
```

Para acompanhar no notch o limite do seu plano no Claude Code, Codex, Antigravity e Grok, ligue cada um em **Configurações > Widgets > Uso dos agentes**.

Para ligar o Claude Code pelos hooks oficiais, veja [`Documentation/AGENTES.md`](Documentation/AGENTES.md). A arquitetura e as medições estão em [`Documentation/MANUTENCAO.md`](Documentation/MANUTENCAO.md).

## Privacidade

- Sem conta, sem servidor e sem telemetria.
- Seus dados ficam em `~/Library/Application Support/Notch`.
- As permissões de calendário, câmera, pasta Downloads, áudio do sistema e gravação de tela (prints) só são pedidas quando você usa o recurso que precisa delas. A de automação é pedida na primeira vez que o Spotify ou o Apple Music é detectado, para mostrar a capa do álbum; dá para desligar nas Configurações.
- Para o Orbe acompanhar o foco, você pode liberar o Acesso Total ao Disco; o app só lê o arquivo onde o macOS anota qual foco está ligado.
- O aviso de download olha só o nome, o tamanho e a marca de download dos arquivos da pasta Downloads, nunca o conteúdo.
- Para dançar no ritmo, o Orbe ouve só o Spotify ou o Apple Music, e só com o painel aberto. Nada é gravado.
- Para mudar o volume de um aplicativo, o som dele passa pelo Orbe a caminho do alto-falante, só enquanto esse aplicativo não está em 100%. Nada é gravado.
- A tela de rede conta quantos dados cada aplicativo usa, nunca o conteúdo, e só enquanto está aberta.
- O histórico da área de transferência vem desligado e ignora conteúdo confidencial e gerenciadores de senhas.
- As conexões com a internet são só estas:
  - a capa do álbum do Spotify, quando a música está ativa;
  - a sua pergunta ao ChatGPT, enviada à OpenAI pelo Codex, se você escolher responder no notch;
  - a lista de pull requests do GitHub, a cada 5 minutos, se você cadastrar um repositório;
  - o uso do seu plano, consultado pela própria ferramenta (Claude Code a cada 5 minutos; Codex, Antigravity ou Grok a cada 15), só se você ligar;
  - a consulta e o download de versão nova no GitHub, só se você ligar ou pedir nas Configurações;
  - o ping (para 1.1.1.1) e o teste de velocidade do macOS (servidores da Apple), só quando você clica em Testar.

## Limites conhecidos

- O controle de música funciona só com Spotify e Apple Music, e o visualizador é decorativo.
- Nos outros monitores o Orbe mostra o notch fechado, a atividade em andamento e os avisos. O painel completo abre em um monitor por vez.
- A bateria do fone só aparece quando o macOS informa. Em alguns modelos, o aviso mostra só que ele conectou.
- Cada pergunta ao ChatGPT no notch é independente da anterior e não aparece no histórico do ChatGPT.
- O aviso de pull request funciona só com repositórios públicos.
- Os botões do Discord enviam atalhos de teclado e pedem a permissão de Acessibilidade. O estado real do microfone não aparece.
- Acompanhar o foco pelo Acesso Total ao Disco vale só para Não perturbe, Trabalho e Pessoal; nos outros, use o filtro de foco. Ele lê um arquivo que o macOS não documenta, então uma atualização do sistema pode quebrar isso, e depois de atualizar o app talvez seja preciso liberar o Acesso Total ao Disco de novo.
- A versão para baixar não é autenticada pela Apple.

## Contribua

Faça um fork, crie uma branch, confira se `make build` termina com `BUILD SUCCEEDED` e abra um pull request com uma imagem ou um vídeo curto. Erros, ideias e Orbes diferentes são bem-vindos nas [Issues](https://github.com/fhecout/mac-orbe/issues).

## Por que "Orbe"?

Um orbe é um pequeno mundo. É o seu, no topo da tela, e o O é um olho sempre aberto.

## Licença

[MIT](LICENSE). Use, mude e compartilhe.

Feito por [Felipe Couto](https://github.com/fhecout).
