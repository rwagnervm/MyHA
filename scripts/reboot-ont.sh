#!/bin/bash
# Reinicia o roteador da operadora (ONT Nokia "GPON Home Gateway").
# Uso:
#   ./reboot-ont.sh --test-login   # so testa o login (nao reinicia)
#   ./reboot-ont.sh --reboot       # faz login e reinicia
# Funciona no Linux e no Home Assistant (shell_command). Precisa de bash, curl e python3 com o pacote cryptography.

# ====== CONFIGURACAO ======
# Credenciais ficam em reboot-ont.env (fora do git). Modelo: reboot-ont.env.example
ONT_HOST="http://192.168.1.254"; ONT_USER="COLOQUE_USUARIO"; ONT_PASS="COLOQUE_SENHA"
ENV_FILE="$(dirname "$0")/reboot-ont.env"; [[ -f "$ENV_FILE" ]] && source "$ENV_FILE"
# ============================

set -euo pipefail
ONT="$ONT_HOST"
MODE="${1:-}"
[[ "$MODE" == "--test-login" || "$MODE" == "--reboot" ]] || { sed -n '2,6p' "$0"; exit 2; }
[[ "$ONT_USER" != COLOQUE_* && "$ONT_PASS" != COLOQUE_* ]] || { echo "Edite ONT_USER e ONT_PASS no topo do script"; exit 1; }

for c in curl python3; do command -v $c >/dev/null || { echo "Falta $c"; exit 1; }; done
python3 -c "import cryptography" 2>/dev/null || { echo "Falta o pacote python cryptography"; exit 1; }

W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
JAR="$W/cookies"

# encrypt_body <pem>  (texto puro no stdin) -> "encrypted=1&ct=...&ck=..."
# AES-128-CBC/PKCS7 no texto; chave+iv ("b64key b64iv") cifrados com RSA PKCS#1 v1.5 (igual ao JS do firmware).
encrypt_body() {
  python3 -c '
import sys, os, base64
from cryptography.hazmat.primitives import padding, serialization
from cryptography.hazmat.primitives.asymmetric import padding as apad
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
data = sys.stdin.buffer.read()
pub = serialization.load_pem_public_key(open(sys.argv[1], "rb").read())
k, iv = os.urandom(16), os.urandom(16)
p = padding.PKCS7(128).padder(); data = p.update(data) + p.finalize()
e = Cipher(algorithms.AES(k), modes.CBC(iv)).encryptor(); ct = e.update(data) + e.finalize()
ct = base64.b64encode(ct).decode().replace("+", "-").replace("/", "_").rstrip("=")
info = (base64.b64encode(k).decode() + " " + base64.b64encode(iv).decode()).encode()
ck = base64.b64encode(pub.encrypt(info, apad.PKCS1v15())).decode()
ck = ck.replace("+", "-").replace("/", "_").replace("=", ".")
sys.stdout.write("encrypted=1&ct=" + ct + "&ck=" + ck)
' "$1"
}
urlenc()     { python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe="-_.!~*\x27()"),end="")' "$1"; }
rand_b64e()  { python3 -c 'import os,base64;print(base64.b64encode(os.urandom(16)).decode().replace("+","-").replace("/","_").replace("=","."),end="")'; }

# --- 1. Pagina de login: chave publica, nonce e token ---
curl -s -m 10 -c "$JAR" -b "$JAR" "$ONT/" -o "$W/login.html"
sed -n "/BEGIN PUBLIC KEY/,/END PUBLIC KEY/p" "$W/login.html" \
  | sed -e "s/^.*\(-----BEGIN\)/\1/" -e "s/\(KEY-----\).*$/\1/" -e 's/\\$//' > "$W/pub.pem"
NONCE=$(grep -o 'var nonce = "[^"]*"' "$W/login.html" | head -1 | cut -d'"' -f2)
TOKEN=$(grep -o 'var token *="[^"]*"' "$W/login.html" | head -1 | cut -d'"' -f2)
[[ -s "$W/pub.pem" && -n "$NONCE" && -n "$TOKEN" ]] || { echo "Nao achei chave/nonce/token na pagina de login (firmware mudou?)"; exit 1; }

# --- 2. Monta e criptografa o POST (AES-128-CBC + chave AES cifrada com RSA) ---
# chave/iv de resposta que o roteador usa para cifrar as respostas (nao usamos, mas o login exige)
BODY=$(printf '%s' "&username=${ONT_USER}&password=$(urlenc "$ONT_PASS")&csrf_token=${TOKEN}&nonce=${NONCE}&enckey=$(rand_b64e)&enciv=$(rand_b64e)" | encrypt_body "$W/pub.pem")

# --- 3. Login: o roteador responde HTTP 299 quando da certo ---
CODE=$(curl -s -m 10 -c "$JAR" -b "$JAR" -o "$W/resp.html" -D "$W/hdr" -w '%{http_code}' \
  -H 'Content-Type: application/x-www-form-urlencoded; charset=UTF-8' -H 'X-Requested-With: XMLHttpRequest' \
  --data-raw "$BODY" "$ONT/login.cgi")
if [[ "$CODE" != 299 ]]; then echo "Login falhou (HTTP $CODE). Usuario/senha errados ou outra sessao aberta?"; exit 1; fi
echo "Login OK"

if [[ "$MODE" == "--test-login" ]]; then
  curl -s -m 10 -b "$JAR" "$ONT/login.cgi?out" -o /dev/null || true
  echo "Teste concluido (sem reiniciar). Sessao encerrada."; exit 0
fi

# --- 4. Reinicio ---
# Igual ao botao "Reboot" do firmware: POST cifrado para /reboot.cgi?reboot com "data&csrf_token=<token da pagina>".
curl -s -m 10 -c "$JAR" -b "$JAR" "$ONT/reboot.cgi" -o "$W/reboot.html"
RTOKEN=$(grep -oE "csrf_token=[A-Za-z0-9]+'" "$W/reboot.html" | head -1 | sed -E "s/csrf_token=([A-Za-z0-9]+)'/\1/")
sed -n "/BEGIN PUBLIC KEY/,/END PUBLIC KEY/p" "$W/reboot.html" \
  | sed -e "s/^.*\(-----BEGIN\)/\1/" -e "s/\(KEY-----\).*$/\1/" -e 's/\\$//' > "$W/pub2.pem"
[[ -s "$W/pub2.pem" ]] || cp "$W/pub.pem" "$W/pub2.pem"
[[ -n "$RTOKEN" ]] || { echo "Nao achei o token na pagina de reboot (sessao invalida?); abortando sem reiniciar."; exit 1; }
RESP=$(curl -s -m 15 -b "$JAR" -H 'Content-Type: application/x-www-form-urlencoded; charset=UTF-8' \
  -H 'X-Requested-With: XMLHttpRequest' --data-raw "$(printf %s "data&csrf_token=${RTOKEN}" | encrypt_body "$W/pub2.pem")" \
  "$ONT/reboot.cgi?reboot" || true)
case "$RESP" in
  *"done reboot"*) echo "Roteador reiniciando. A internet volta em ~2-3 minutos." ;;
  *qtnupgrading*)  echo "Roteador recusou: Wi-Fi interno atualizando. Tente de novo em 2 minutos."; exit 1 ;;
  *)               echo "Resposta inesperada: ${RESP:0:200}"; exit 1 ;;
esac
