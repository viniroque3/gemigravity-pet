<p align="center">
  <img src="assets/app-icon-1024.png" width="140" alt="GemiGravity Pet">
</p>

<h1 align="center">GemiGravity Pet</h1>

<p align="center">
  Um desktop pet vetorial nativo e ultraleve que funde os ícones do <strong>Gemini</strong> e <strong>Google Antigravity</strong> — reagindo em tempo real ao seu agente de código em <strong>macOS</strong>, <strong>Windows</strong> e <strong>Linux</strong>.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-Swift%20%2B%20WKWebView-black" alt="macOS">
  <img src="https://img.shields.io/badge/Windows-.NET%208%20%2B%20WebView2-0078D6" alt="Windows">
  <img src="https://img.shields.io/badge/Linux-GTK3%20%2B%20WebKit2GTK-FCC624" alt="Linux">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License">
</p>

---

## Recursos

- **Visual vetorial nítido em Retina**: SVG animado com corpo delta-arco Antigravity, estrela Gemini de 4 pontas e órbita 3D real (bolinhas passam por trás e pela frente do mascote).
- **10 animações em tempo real**: conectadas aos lifecycle hooks nativos do Google Antigravity (`~/.gemini/config/hooks.json`).
- **Caixa de comando arredondada + Microfone**: clique no pet para abrir uma barra estilo Spotlight, digitar ou ditar comandos por voz (reconhecimento nativo do sistema) e enviar direto ao `agy`.
- **Seletor dos 2 assuntos mais recentes**: antes de executar um prompt, escolha entre as 2 conversas mais recentes do Antigravity ou clique em **+ Abrir novo assunto**.
- **Drag-and-drop de arquivos**: arraste arquivos ou pastas diretamente sobre o pet para anexá-los ao comando (com chips removíveis e `--add-dir` automático).
- **Aprovação interativa de comandos sensíveis**: para comandos críticos (`sudo`, `git push`, `rm -rf`, etc.), o pet exibe um card em português claro com **Autorizar** / **Negar**.
- **Conclusão personalizada**: ao finalizar cada tarefa, o pet comemora citando seu primeiro nome e o resumo da tarefa concluída.
- **Controle pelo celular via QR Code (`/mobile`)**: ative **Conectar Celular (QR Code)** no menu do pet para gerar um QR Code protegido por token de sessão e enviar comandos por texto/voz, escolher assunto e autorizar/negar ações direto do celular (Wi-Fi local ou Tailscale).
- **Interações de desktop**: eye-tracking do cursor, arrastar pela tela, 3 tamanhos (Small / Medium / Large), Mini Mode (esconde na borda), Do Not Disturb (DND) e ícone na barra de menu / bandeja.

---

## Galeria de Animações

| Estado | Preview | Quando aparece | Comando rápido |
| :--- | :---: | :--- | :--- |
| **Idle** | <img src="docs/previews/state-idle.gif" width="96" alt="Idle"> | Flutuando em antigravidade, seguindo o cursor com os olhos e piscando naturalmente | `/idle` |
| **Thinking** | <img src="docs/previews/state-thinking.gif" width="96" alt="Thinking"> | `PreInvocation` — segura um martelinho batendo de um lado para o outro com faíscas | `/think` |
| **Working** | <img src="docs/previews/state-working.gif" width="96" alt="Working"> | `PostToolUse` — executando ferramentas (comandos, leitura/edição de arquivos) | `/work` |
| **Planning** | <img src="docs/previews/state-planning.gif" width="96" alt="Planning"> | Elaborando plano de implementação — prancheta blueprint com checklist e lápis desenhando | `/plan` |
| **Subagents (Swarm)** | <img src="docs/previews/state-swarm.gif" width="96" alt="Swarm"> | Comandando subagentes — batuta de maestro + 3 mini-agentes com capacetes amarelos de construtor | `/swarm` |
| **Searching Web** | <img src="docs/previews/state-searching.gif" width="96" alt="Searching"> | Pesquisando na internet — globo wireframe com radar + lupa escaneando | `/search` |
| **Needs Approval** | <img src="docs/previews/state-approval.gif" width="96" alt="Approval"> | Comando sensível — escudo âmbar piscando + card interativo **Autorizar / Negar** | `/approval` |
| **Happy** | <img src="docs/previews/state-happy.gif" width="96" alt="Happy"> | `Stop` — comemora com salto duplo, confetes e aviso personalizado da tarefa concluída | `/happy` |
| **Error** | <img src="docs/previews/state-error.gif" width="96" alt="Error"> | Falha em ferramenta — olhos `X X`, vibração e triângulo de alerta vermelho piscando | `/error` |
| **Sleeping** | <img src="docs/previews/state-sleeping.gif" width="96" alt="Sleeping"> | 60s de inatividade — olhos fechados e letras `z Z Z` subindo acima da cabeça | `/sleep` |

---

## Instalação por Sistema Operacional

### 1. Conectar os Hooks do Antigravity (todos os sistemas)

```bash
git clone https://github.com/viniroque3/gemigravity-pet.git
cd gemigravity-pet
python3 scripts/install-hooks.py
```

O instalador preserva quaisquer hooks existentes em `~/.gemini/config/hooks.json` e adiciona apenas o bloco `"gemigravity-pet"`.

---

### macOS (Nativo Swift + AppKit + WKWebView)

**Pré-requisitos:** macOS 13+, Xcode Command Line Tools (`swiftc`), Python 3.

```bash
chmod +x build.sh
./build.sh
cp -R dist/GemiGravityPet.app /Applications/GemiGravityPet.app
open /Applications/GemiGravityPet.app
```

> Na primeira vez que usar o microfone, o macOS solicitará permissão de **Microfone** e **Reconhecimento de Fala**.

---

### Windows (.NET 8 + WinForms + WebView2)

**Pré-requisitos:** Windows 10/11, [.NET 8 SDK](https://dotnet.microsoft.com/download/dotnet/8.0), Microsoft Edge WebView2 Runtime (já incluso no Windows 11).

```powershell
.\windows\build.ps1
.\dist\windows\GemiGravityPet.exe
```

---

### Linux (GTK3 + WebKit2GTK)

**Pré-requisitos (Debian/Ubuntu):**

```bash
sudo apt install python3-gi gir1.2-gtk-3.0 gir1.2-webkit2-4.1
```

**Instalar e executar:**

```bash
chmod +x linux/install.sh
./linux/install.sh
python3 linux/gemigravity_pet.py
```

---

## Arquitetura

```text
gemigravity-pet/
├── web/
│   ├── pet.html                # Mascote SVG animado, caixa de comando, chips de anexos e cards
│   └── mobile.html             # Interface PWA mobile (controle remoto por texto/voz e aprovações)
├── Sources/
│   └── main.swift              # App nativo macOS (AppKit + WKWebView + NWListener + Speech)
├── build.sh                    # Build do bundle macOS (.app) com AppIconWhite.icns
├── windows/
│   ├── GemiGravityPet.csproj   # Projeto .NET 8 Windows
│   ├── Program.cs              # App nativo Windows (WinForms + WebView2 + HttpListener + Speech)
│   └── build.ps1               # Build single-file Windows (.exe)
├── linux/
│   ├── gemigravity_pet.py      # App nativo Linux (GTK3 + WebKit2GTK + ThreadingHTTPServer)
│   └── install.sh              # Instala atalho .desktop no Linux
├── hook/
│   └── agy-pet-hook.py         # Adaptador de lifecycle hooks do Google Antigravity
├── scripts/
│   └── install-hooks.py        # Registrador automático e seguro para ~/.gemini/config/hooks.json
├── assets/
│   ├── app-icon.svg            # Arte vetorial do ícone (fundo branco)
│   └── app-icon-1024.png       # Ícone 1024×1024
├── docs/previews/              # GIFs animados das 10 animações
└── .github/workflows/
    └── release.yml             # CI multiplataforma (macOS, Windows e Linux)
```

---

## API HTTP Local (`127.0.0.1:23334`)

O pet roda um servidor HTTP apenas em `localhost` (nunca exposto na rede):

- `GET /health` — verifica se o pet está ativo.
- `POST /state` — atualiza o estado em tempo real:
  ```json
  { "state": "planning", "label": "Elaborando plano..." }
  ```
- `POST /permission` — exibe o card de autorização e aguarda a decisão (`allow`, `deny` ou `ask`):
  ```json
  { "tool": "Comando no terminal", "detail": "Vou enviar código para o Git." }
  ```

## Privacidade & Segurança

- Nenhum token, chave de API ou dado pessoal é salvo no repositório.
- O servidor HTTP escuta exclusivamente em `127.0.0.1`.
- Comandos de rotina não são bloqueados; apenas padrões potencialmente destrutivos acionam o card interativo de autorização.

## Licença

[MIT](LICENSE)
