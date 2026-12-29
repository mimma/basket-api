#!/usr/bin/env bash
# Azurira biblioteku suterska-ruka i restartuje API (systemd).
#
#   ./update.sh              najnoviji main
#   ./update.sh e93c408      odredjeni commit, tag ili grana (npr. za vracanje)
#
# Ime servisa: SERVICE_NAME=moj-servis ./update.sh (podrazumevano basket-api).
# Pokretati kao korisnik ciji je venv, ne preko sudo; sudo se trazi samo za restart.
# Ako nova verzija ne prodje proveru ili se servis ne podigne, vraca se stara.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

REF="${1:-main}"
SERVICE_NAME="${SERVICE_NAME:-basket-api}"
VENV="${VENV:-venv}"
PYTHON="$VENV/bin/python"
REPO="git+ssh://git@github.com/mimma/suterska-ruka.git"

fail() { echo "GRESKA: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || fail "ne pokretati kao root/sudo (SSH kljuc i venv pripadaju korisniku)"
[ -x "$PYTHON" ] || fail "nema $PYTHON"
systemctl cat "$SERVICE_NAME" >/dev/null 2>&1 \
    || fail "nema systemd servisa '$SERVICE_NAME'; zadaj SERVICE_NAME=ime ./update.sh"

installed_commit() {
    "$PYTHON" - <<'PY'
import json
from importlib.metadata import PackageNotFoundError, distribution
try:
    info = json.loads(distribution("suterska-ruka").read_text("direct_url.json") or "{}")
    print(info.get("vcs_info", {}).get("commit_id", ""))
except PackageNotFoundError:
    print("")
PY
}

install() {
    # --no-deps: verzije mediapipe/numpy/opencv odredjuje requirements.txt
    # --force-reinstall: broj verzije biblioteke se ne menja pri svakom commitu
    "$PYTHON" -m pip install --quiet --no-deps --force-reinstall --no-cache-dir \
        "suterska-ruka @ $REPO@$1"
}

restart() {
    sudo systemctl restart "$SERVICE_NAME" || return 1
    sleep 5
    systemctl is-active --quiet "$SERVICE_NAME"
}

rollback() {
    [ -n "$OLD" ] || fail "$1; stara verzija nije poznata, nema na sta da se vrati"
    echo "$1; vracam staru verziju ${OLD:0:7}" >&2
    install "$OLD" || fail "vracanje stare verzije nije uspelo"
}

OLD="$(installed_commit)"
echo "Trenutna verzija: ${OLD:0:7}"
echo "Instaliram: $REF"
if ! install "$REF"; then
    # pip skida pre nego sto brise staru, ali proveri da je stara ostala
    [ "$(installed_commit)" = "$OLD" ] || rollback "Instalacija nije uspela"
    fail "instalacija nije uspela, API nije restartovan i radi kao pre"
fi

# Isti importi koje API koristi, pre nego sto se dira servis koji radi.
if ! "$PYTHON" -c "import api.analysis"; then
    rollback "Nova verzija ne radi sa API-jem"
    fail "azuriranje ponisteno, API nije restartovan"
fi

NEW="$(installed_commit)"
echo "Restartujem $SERVICE_NAME"
if ! restart; then
    rollback "Servis se nije podigao"
    restart || fail "servis ne radi ni sa starom verzijom: journalctl -u $SERVICE_NAME -n 50"
    fail "azuriranje ponisteno, servis radi sa starom verzijom"
fi

echo "Gotovo: ${OLD:0:7} -> ${NEW:0:7}, $SERVICE_NAME radi"
