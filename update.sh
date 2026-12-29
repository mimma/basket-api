#!/usr/bin/env bash
# Azurira biblioteku suterska-ruka. Restart API-ja nije potreban:
# svaka analiza krece u novom procesu (api/worker.py) i ucitava novu verziju.
#
#   ./update.sh              najnoviji main
#   ./update.sh e93c408      odredjeni commit, tag ili grana (npr. za vracanje)
#
# Pokretati kao korisnik ciji je venv, ne preko sudo.
# Ako nova verzija ne prodje proveru, vraca se stara.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

REF="${1:-main}"
VENV="${VENV:-venv}"
PYTHON="$VENV/bin/python"
REPO="git+ssh://git@github.com/mimma/suterska-ruka.git"

fail() { echo "GRESKA: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || fail "ne pokretati kao root/sudo (SSH kljuc i venv pripadaju korisniku)"
[ -x "$PYTHON" ] || fail "nema $PYTHON"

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
    fail "instalacija nije uspela, ostala je stara verzija"
fi

# Isti importi koje API koristi.
if ! "$PYTHON" -c "import api.analysis"; then
    rollback "Nova verzija ne radi sa API-jem"
    fail "azuriranje ponisteno, ostala je stara verzija"
fi

NEW="$(installed_commit)"
echo "Gotovo: ${OLD:0:7} -> ${NEW:0:7}. Vazi od sledece analize."
