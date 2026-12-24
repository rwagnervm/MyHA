#!/usr/bin/env bash
# Copia a configuração do Home Assistant para este repositório, limpa as senhas
# do Frigate e procura segredos antes do commit. Não faz commit nem push.
#
# Uso:  scripts/sync-from-ha.sh            # sincroniza e verifica
#       scripts/sync-from-ha.sh --check    # só verifica segredos no repo
#
# Variáveis:
#   HA_SSH       host SSH do Home Assistant (padrão: HomeAssistant, do ~/.ssh/config)
#   FRIGATE_DIR  pasta da config do Frigate no HA

set -euo pipefail

HA_SSH="${HA_SSH:-HomeAssistant}"
FRIGATE_DIR="${FRIGATE_DIR:-/addon_configs/ccab4aaf_frigate-fa}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-sync}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
chmod 700 "$TMP"

red()   { printf '\033[31m%s\033[0m\n' "$*"; }
green() { printf '\033[32m%s\033[0m\n' "$*"; }

# ---------------------------------------------------------------- sincronizar
sync_files() {
  echo "==> Baixando arquivos de $HA_SSH:/config"
  mkdir -p "$TMP/ha"
  # Lista explícita do que é versionado. secrets.yaml, .storage, bancos,
  # chaves e snapshots nunca saem do HA.
  ssh "$HA_SSH" 'cd /config && tar czf - \
      --exclude="__pycache__" --exclude="*.pyc" \
      configuration.yaml automations.yaml scripts.yaml scenes.yaml groups.yaml cameras.yaml \
      secrets.yaml.example dashboards \
      $(ls scripts/*.sh scripts/*.example 2>/dev/null) \
      esphome/custom_components esphome/secrets.yaml.example \
      $(ls esphome/*.yaml | grep -v "^esphome/secrets.yaml$")' \
    | tar xzf - -C "$TMP/ha"

  # Pastas espelhadas (arquivos apagados no HA somem do repo também)
  for d in dashboards esphome scripts; do
    rsync -a --delete \
      --exclude 'sync-from-ha.sh' --exclude 'secrets.yaml' --exclude '.gitignore' \
      "$TMP/ha/$d/" "$REPO/$d/"
  done
  for f in configuration.yaml automations.yaml scripts.yaml scenes.yaml groups.yaml cameras.yaml secrets.yaml.example; do
    cp "$TMP/ha/$f" "$REPO/$f"
  done

  echo "==> Baixando e limpando a config do Frigate"
  ssh "$HA_SSH" "cat '$FRIGATE_DIR/config.yml'" > "$TMP/frigate.yml"
  python3 -I - "$TMP/frigate.yml" "$REPO/frigate.yaml" <<'EOF'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src).read()
secrets = {}
# Senha do MQTT (bloco mqtt:) e demais "password:"
m = re.search(r"^mqtt:\n(?:[ \t]+.*\n)*?[ \t]+password:[ \t]*(\S+)", s, re.M)
if m:
    # a mesma senha pode estar nas câmeras: lá ela vira {FRIGATE_RTSP_PASSWORD}
    secrets[m.group(1).strip("\"'")] = "{FRIGATE_RTSP_PASSWORD}"
    s = s[:m.start(1)] + "{FRIGATE_MQTT_PASSWORD}" + s[m.end(1):]
for v in re.findall(r"^[ \t]+password:[ \t]*(\S+)", s, re.M):
    v = v.strip("\"'")
    if not v.startswith("{FRIGATE_"):
        secrets.setdefault(v, "{FRIGATE_RTSP_PASSWORD}")
# Senhas dentro de URLs de câmera (usuário:senha@host)
for v in re.findall(r"[a-z0-9]+://[^:/\s]+:([^\s]+)@[\w.\-]+(?::\d+)?(?:/|\s|$|#)", s):
    if not v.startswith("{FRIGATE_"):
        secrets.setdefault(v, "{FRIGATE_RTSP_PASSWORD}")
for v, ph in sorted(secrets.items(), key=lambda x: -len(x[0])):
    s = s.replace(v, ph)
# Credenciais em query string (ex.: tuya://...&email=...&password=...)
s = re.sub(r"(email|password|token)=[^&\s]+", lambda m: f"{m.group(1)}={{FRIGATE_{m.group(1).upper()}}}", s)
open(dst, "w").write(s)
print(f"    {len(secrets)} senha(s) substituída(s) por variáveis {{FRIGATE_*}}")
EOF
}

# ---------------------------------------------------------------- verificar
check_secrets() {
  echo "==> Procurando segredos nos arquivos que iriam para o git"
  # Valores reais vindos do HA (ficam só em memória/arquivo temporário)
  ssh "$HA_SSH" "cat /config/secrets.yaml /config/esphome/secrets.yaml; \
                 cat /config/scripts/*.env 2>/dev/null; \
                 grep -h 'password:' '$FRIGATE_DIR/config.yml' '$FRIGATE_DIR/go2rtc_homekit.yml' 2>/dev/null" \
    > "$TMP/raw"
  python3 -I - "$TMP/raw" "$TMP/long" "$TMP/short" <<'EOF'
import re, sys
raw, long_f, short_f = sys.argv[1:]
vals = set()
for line in open(raw, errors="ignore"):
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    m = re.match(r"^([A-Za-z0-9_]+)\s*[:=]\s*(.+)$", line)
    if not m:
        continue
    k, v = m.group(1).lower(), m.group(2).strip().strip("\"'")
    # Comandos/URLs inteiros: extrai só as credenciais embutidas
    for c in re.findall(r"-u\s+\"?[^:\s\"]+:([^\"\s]+)", v) + re.findall(r"://[^:/\s]+:([^@\s]+)@", v):
        vals.add(c)
    # Valor inteiro só para chaves que são credenciais (IPs, usuários e IDs não)
    if re.search(r"pass|key|token|secret|auth|code|ssid|rf_", k) and " " not in v \
            and not v.startswith(("http", "{")):
        vals.add(v)
vals = {v for v in vals if len(v) >= 4 and v.upper() != "PREENCHER"}
open(long_f, "w").write("\n".join(v for v in vals if len(v) >= 8) + "\n")
open(short_f, "w").write("\n".join(v for v in vals if len(v) < 8) + "\n")
EOF
  cd "$REPO"
  mapfile -t files < <(git ls-files --cached --others --exclude-standard)
  local found=0
  # Valores longos: substring; curtos (ex.: código do alarme): palavra inteira
  if grep -nIF -f "$TMP/long" -- "${files[@]}" >/dev/null 2>&1; then
    grep -lIF -f "$TMP/long" -- "${files[@]}" | sed 's/^/    segredo real em: /'; found=1
  fi
  if grep -nIFw -f "$TMP/short" -- "${files[@]}" >/dev/null 2>&1; then
    grep -lIFw -f "$TMP/short" -- "${files[@]}" | sed 's/^/    valor curto suspeito em: /'; found=1
  fi
  # Padrões genéricos
  if grep -nIE -- '-----BEGIN [A-Z ]*PRIVATE KEY-----|Bearer [A-Za-z0-9]{16,}|[a-z]+://[^:/ ]+:[^{@ ]+@' "${files[@]}" \
       | grep -v '^\.stubs/' ; then
    found=1
  fi
  # ESPHome: números longos literais (códigos RF/IR de controles e sensores)
  # devem ficar em esphome/secrets.yaml como !secret
  if grep -nIE '(state|code|data|address):[[:space:]]*"?(0x[0-9A-Fa-f]{5,}|[0-9]{6,})"?' esphome/*.yaml; then
    red "    ↑ código literal em YAML do ESPHome: mova para esphome/secrets.yaml (!secret)"
    found=1
  fi
  if [[ $found -ne 0 ]]; then
    red "!! Possíveis segredos encontrados. NÃO faça commit antes de corrigir."
    exit 1
  fi
  green "OK: nenhum segredo conhecido nos arquivos versionados."

  echo "==> Conferindo se os stubs do CI cobrem todos os !secret"
  local missing=0 key
  # HA: arquivos da raiz + dashboards  |  ESPHome: esphome/*.yaml
  while read -r key; do
    grep -q "^$key:" .stubs/secrets.yaml || { red "    falta '$key' em .stubs/secrets.yaml"; missing=1; }
  done < <(cat ./*.yaml dashboards/*.yaml 2>/dev/null | grep -o '!secret [A-Za-z0-9_]*' | awk '{print $2}' | sort -u)
  while read -r key; do
    grep -q "^$key:" .stubs/esphome_secrets.yaml || { red "    falta '$key' em .stubs/esphome_secrets.yaml"; missing=1; }
  done < <(cat esphome/*.yaml | grep -o '!secret [A-Za-z0-9_]*' | awk '{print $2}' | sort -u)
  [[ $missing -eq 0 ]] && green "OK: stubs completos." || red "!! Complete os stubs acima, senão o CI falha."
}

case "$MODE" in
  --check) check_secrets ;;
  sync)    sync_files; check_secrets; echo; git -C "$REPO" status --short ;;
  *)       sed -n '2,10p' "$0"; exit 2 ;;
esac
