# My Home Assistant Setup

[![Home Assistant CI](https://github.com/rwagnervm/MyHA/actions/workflows/ha.yml/badge.svg)](https://github.com/rwagnervm/MyHA/actions/workflows/ha.yml)

Configurações, automações e firmwares da minha casa, rodando no **Home Assistant**
com um ecossistema de dispositivos **ESPHome** feitos em casa, câmeras com
**Frigate** e assistentes de voz.

## 📌 Arquitetura

```text
                 ┌──────────────────────── Acesso remoto ───────────────────────┐
                 │  Cloudflare Tunnel (Cloudflared)    Tailscale (VPN/backup)   │
                 └──────────────────────────────┬───────────────────────────────┘
                                                │
┌───────────────────────────── Home Assistant OS (x86-64) ─────────────────────────────┐
│  Home Assistant Core                                                                 │
│   ├─ ESPHome API ─────────► ~20 dispositivos ESP8266 (luzes, IR, RF, medidores...)   │
│   ├─ Frigate ─────────────► câmeras IP (detecção de objetos com OpenVINO + go2rtc)   │
│   ├─ MQTT (Mosquitto) ────► rastreador GPS do carro                                  │
│   ├─ ZHA ─────────────────► dispositivos Zigbee                                      │
│   ├─ Tuya / LocalTuya ────► campainha com câmera e outros aparelhos Tuya             │
│   ├─ Assist (voz) ────────► Echo Show com TECHO5, Whisper/Piper, Gemini              │
│   └─ Alexa / Google ──────► comandos de voz pelas assistentes                        │
│  Apps (add-ons): Plex, Sonarr, Prowlarr, qBittorrent, Music Assistant, Matter Hub... │
└──────────────────────────────────────────────────────────────────────────────────────┘
```

- **Servidor:** mini PC x86-64 com **Home Assistant OS**.
- **Rede:** mesh Wi-Fi com uma rede 2,4 GHz separada para os dispositivos IoT.
- **Acesso remoto:** túnel da Cloudflare, sem abrir portas no roteador. O
  Tailscale fica como acesso alternativo.
- **Voz:** pipeline do Assist com intents locais primeiro e Google Gemini como
  agente de conversa. O satélite de voz é um Echo Show 5 desbloqueado rodando
  [TECHO5](https://github.com/HuskerMinion/techo5), que também mostra
  painéis e a câmera da rua.

## 🧩 Apps (add-ons)

| App | Para que uso |
|-----|--------------|
| **Plex Media Server** | Servidor de filmes e séries para as TVs e celulares da casa. |
| **Sonarr** | Gerencia as séries: acompanha os lançamentos, procura os episódios novos nos indexadores do Prowlarr, manda baixar no qBittorrent e depois renomeia e organiza os arquivos na pasta de séries. |
| **Prowlarr** | Central de indexadores de torrent. Os indexadores são cadastrados só nele, que os sincroniza com o Sonarr. Também permite busca manual, enviando o download para o qBittorrent. |
| **qBittorrent** | Cliente BitTorrent que baixa filmes e séries para o Plex, inclusive os pedidos do Sonarr e do Prowlarr. |
| **Cloudflared** | Cloudflare Tunnel: acesso externo ao HA com HTTPS, sem abrir portas nem precisar de IP público. |
| **Tailscale** | VPN mesh, usada como acesso remoto alternativo quando o túnel falha. |
| **Frigate (Full Access)** | NVR com detecção de pessoas e veículos (OpenVINO), gravação e go2rtc para vídeo ao vivo e áudio bidirecional. A configuração está em [`frigate.yaml`](frigate.yaml). |
| **ESPHome Device Builder** | Compila e atualiza pela rede (OTA) os firmwares da pasta [`esphome/`](esphome). |
| **Mosquitto broker** | Broker MQTT (rastreador do carro e integrações). |
| **Home-Assistant-Matter-Hub** | Expõe entidades do HA como dispositivos Matter para outros ecossistemas (Alexa, Google, Apple). |
| **Music Assistant** | Biblioteca de músicas e rádios tocando nas caixas e Echos da casa. |
| **Whisper / Piper / Voice Support** | Reconhecimento de fala e voz sintetizada locais para o Assist. |
| **Home Assistant MCP Server** | Permite que assistentes de IA (Claude) consultem e administrem o HA. |
| **Studio Code Server** | Editor VS Code no navegador para editar a configuração. |
| **Advanced SSH & Web Terminal** | Acesso SSH ao sistema. |

## 📦 Componentes do HACS

### Integrações (`custom_components/`)

| Integração | Uso |
|------------|-----|
| [Alexa Media Player](https://github.com/alandtse/alexa_media_player) | Controla os Echos: anúncios falados (TTS), campainha tocando nas Alexas, rotinas. |
| [Frigate](https://github.com/blakeblackshear/frigate-hass-integration) | Entidades, eventos, snapshots e clipes do Frigate no HA. |
| [WebRTC Camera](https://github.com/AlexxIT/WebRTC) | Card `custom:webrtc-camera` com vídeo de baixa latência e áudio bidirecional pela go2rtc do Frigate. |
| [LocalTuya](https://github.com/rospogrigio/localtuya) | Controle local (sem nuvem) de aparelhos Tuya, como o LED da campainha. |
| [TP-Link Deco](https://github.com/amosyuen/ha-tplink-deco) | Lista os clientes do mesh Wi-Fi e detecta presença. |
| [HA-MCP Tools](https://github.com/homeassistant-ai/ha-mcp) | Componente de apoio do servidor MCP (edição de automações e configurações pela IA). |
| [Global Health Score](https://github.com/HA-Pulse/home-assistant-global-health-score) | Nota de saúde da instalação (entidades indisponíveis, atualizações, erros). |

### Frontend (`www/community/`)

| Card | Uso |
|------|-----|
| [mini-graph-card](https://github.com/kalkih/mini-graph-card) | Gráficos compactos de energia, temperatura e umidade. |

## 🔌 Dispositivos ESPHome

Todos os firmwares estão em [`esphome/`](esphome). Quase todos usam ESP8266
(módulos ESP-01, ESP8285, ESP-12 e Wemos D1 mini), com API
criptografada e atualização OTA. As senhas ficam em `esphome/secrets.yaml`.

### Iluminação

| Arquivo | Função |
|---------|--------|
| `luz-sala.yaml` | Luzes da sala e da garagem. Também é a **bridge RF 433 MHz** (componente próprio `rf433`) que recebe os sensores de porta (frente e fundos) e de movimento (escada e garagem). |
| `luz-cozinha.yaml` | Luzes da cozinha, da mesa e da sala 2, e o botão da campainha antiga. |
| `luz-escada.yaml` | Luzes da escada (teto e arandela). |
| `luz-quintal.yaml` | Luzes do quintal e da área de serviço. |
| `luz-varanda.yaml`, `luz-varanda-tras.yaml` | Varandas da frente e de trás. |
| `luz-banheiro-teto.yaml`, `luz-banheiro-espelho.yaml` | Banheiro: teto e espelho, sincronizados por automação. |
| `luz-lavabo-teto.yaml`, `luz-lavabo-espelho.yaml` | Lavabo: teto e espelho, sincronizados por automação. |
| `luz-quarto.yaml` | Quarto do Wagner: luz, sensor DHT de temperatura e umidade e receptor IR. |
| `luz-quarto-paula.yaml` | Quarto da Paula: luz e sensor DHT. |
| `luz-quarto-pedro.yaml` | Quarto do Pedro: luz. |
| `luz-aquario.yaml` | Iluminação do aquário. |

### Clima e ventilação

| Arquivo | Função |
|---------|--------|
| `ir-quarto-wagner.yaml` | Emissor e receptor IR para o **ar-condicionado Samsung** (componente próprio `samsung_ac_climate`, baseado na IRremoteESP8266). Acompanha o estado quando o controle remoto original é usado. |
| `ir-quarto-paula.yaml` | Emissor e receptor IR para o **ar-condicionado LG** (`climate_ir_lg`), usando a temperatura do quarto vinda do HA. |
| `ventilador-quarto-wagner.yaml` | Ventilador de teto com 3 velocidades em relés com *interlock*. |
| `ventilador-paula.yaml` | Ventilador da Paula. |

### Acesso e segurança

| Arquivo | Função |
|---------|--------|
| `portao-garagem.yaml` | Controla o motor do portão (`cover`) com fins de curso para o estado aberto/fechado. Decodifica os controles RF 433 MHz (`rf433`), para que o controle do carro também apareça no HA. |

### Energia e eletrodomésticos

| Arquivo | Função |
|---------|--------|
| `medidor-geral.yaml` | Medidor da casa toda com **PZEM-004T** (tensão, corrente, potência, energia, frequência, fator de potência). |
| `medidor-geladeira.yaml` | Tomada com medição dedicada à geladeira (consumo diário). |
| `sanduicheira.yaml` | Tomada inteligente da sanduicheira. |

### Robô aspirador (`robo-x500.yaml`)

O robô **Neatsvor X500** dependia da nuvem do fabricante (WeBack), que deixou de
funcionar. O módulo Wi-Fi original (ESP-12S) foi regravado com ESPHome. Fiz a
engenharia reversa do protocolo UART entre o módulo e a placa do robô:

- limpeza automática, localizada, de bordas e em zigue-zague, passar pano,
  parar, voltar à base e potência de sucção;
- estado, erro, bateria e mop encaixado lidos dos quadros de status. A limpeza
  automática aspira ou passa pano conforme o reservatório encaixado;
- botão **Ciclo de limpeza**, de três estágios: limpar, voltar à base e parar.
  Ele decide pelo estado real do robô.

### Componentes próprios (`esphome/custom_components/`)

- `rf433`: recepção e decodificação de controles e sensores RF 433 MHz.
- `samsung_ac_climate`: plataforma `climate` para ar-condicionado Samsung por IR.
- `nfc`: leitor NFC (experimental, sem uso no momento).

## 📷 Câmeras e campainha

- **Frigate** com duas câmeras externas (rua e garagem) que detectam pessoas e
  carros. As detecções ligam a luz da garagem à noite e geram notificações
  com foto.
- A **campainha com câmera** (Tuya) entra por dois caminhos: pela nuvem
  (evento do botão) e localmente (LED). O vídeo e o **áudio bidirecional**
  passam pela go2rtc do Frigate (fonte `tuya://`).
- Dashboards de câmera com `custom:webrtc-camera`. O Echo Show mostra a rua ao
  vivo quando tocam a campainha.

## 🖥️ Dashboards

Os dashboards ficam em YAML na pasta [`dashboards/`](dashboards) e são
registrados no `configuration.yaml`:

| Arquivo | Endereço | Uso |
|---------|----------|-----|
| `wagner.yaml` | `/lovelace-yaml` | Energia: consumo da casa x geração solar e tensão da rede. |
| `camera.yaml` | `/dashboard-camera` | Câmeras ao vivo (rua, garagem, campainha e outras) com `custom:webrtc-camera`. |
| `campainha.yaml` | `/doorbell-test` | Campainha com áudio bidirecional, aberta pela notificação do celular. |
| `echo-casa.yaml` | `/echo-casa` | Painel de toque do Echo Show com luzes, ar-condicionado, TVs, portão e robô aspirador. |
| `echo-rua.yaml` | `/echo-rua` | Tela padrão do Echo Show com a câmera da rua. |

A URL da câmera que não passa pelo Frigate fica no `secrets.yaml` (`!secret`).

## 🤖 Automações em destaque

1. **Luzes sincronizadas (paralelo virtual):** banheiro e lavabo têm duas
   luminárias. Qualquer interruptor liga as duas, e a automação identifica
   quem originou o evento para evitar loops.
2. **Campainha:** quando tocam, o celular recebe uma notificação com a foto da
   câmera e um atalho para o painel com áudio bidirecional. As Alexas tocam o
   aviso e o Echo Show abre a câmera da rua.
3. **Saída de casa:** quando todos saem, o alarme é armado e o celular pergunta
   se deve desligar o que ficou ligado.
4. **Garagem:** a luz acende à noite quando o Frigate detecta uma pessoa e
   apaga sozinha quando não há mais movimento.
5. **Portão:** notifica, com foto, quando o portão abre ou fecha. Pela
   notificação dá para fechar o portão.
6. **Estacionamento:** quando o Bluetooth do celular desconecta do carro, o
   celular recebe o local onde o carro ficou estacionado.
7. **Internet:** avisa quando a velocidade cai. O script `reiniciar_internet`
   reinicia o roteador da operadora (`scripts/reboot-ont.sh`).
8. **Vigia de erros:** notifica quando alguma automação ou script falha.
9. **Echo Show:** segurar o dedo no relógio abre o painel da casa.
10. **Robô aspirador:** notifica quando o robô trava, com o motivo, e quando
    termina a limpeza e volta para a base. Pelas notificações dá para parar e
    reiniciar a limpeza.

## 🔒 Segurança

Nenhuma credencial é versionada:

- `secrets.yaml` (raiz) e `esphome/secrets.yaml` ficam fora do git
  ([`.gitignore`](.gitignore) em modo lista de permissão). Os arquivos usam
  `!secret`.
- No [`frigate.yaml`](frigate.yaml) as senhas aparecem como `{FRIGATE_RTSP_PASSWORD}`
  e `{FRIGATE_MQTT_PASSWORD}`.
- As credenciais do roteador ficam em `scripts/reboot-ont.env`, que não é
  versionado. Há um modelo em `scripts/reboot-ont.env.example`.
- Chave do Google (`SERVICE_ACCOUNT.json`), banco de dados, `.storage/`,
  gravações e snapshots nunca entram no repositório.

## 🔄 Como este repositório é atualizado

A configuração é editada no próprio Home Assistant. Para publicar, rodo
[`scripts/sync-from-ha.sh`](scripts/sync-from-ha.sh) no computador:

1. Copia por SSH só os arquivos versionados (configuração, automações,
   dashboards, ESPHome e scripts).
2. Copia a config do Frigate para `frigate.yaml`, trocando as senhas por
   `{FRIGATE_*}`.
3. Busca no repositório as senhas reais lidas do HA (`secrets.yaml`, segredos
   do ESPHome, Frigate e `.env`), além de chaves privadas, tokens e URLs com
   senha. Se encontrar algo, para com erro.
4. Confere se os stubs do CI têm todas as chaves usadas em `!secret`.

O script não faz commit. `scripts/sync-from-ha.sh --check` só faz a verificação.

## ⚙️ Integração contínua (GitHub Actions)

O workflow [`.github/workflows/ha.yml`](.github/workflows/ha.yml) roda a cada
push, a cada pull request e diariamente ao meio-dia:

- **yamllint e remark-lint:** formatação dos `.yaml` e `.md`.
- **Home Assistant Configuration Check:** valida a configuração nas versões
  *stable*, *beta* e *dev* do HA e avisa antes que uma atualização quebre algo.
- **ESPHome config check:** valida todos os dispositivos de `esphome/` com a
  versão atual do ESPHome.
- **Stubs (`.stubs/`):** segredos falsos usados só pelo CI, para validar sem
  as credenciais reais.
