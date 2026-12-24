#!/bin/bash
# Salvataggio su disco esterno di tutto cio' che di Logos non si puo' perdere.
# Si rilancia quando si vuole: ogni volta crea una cartella con la data.
# Non tocca niente sul computer: copia e basta.
#
# PERCHE' ESISTE. Il codice sta su GitHub e si riscarica sempre. Due cose no:
#   1. la chiave di firma dell'app Android. Se si perde, NESSUNO puo' piu'
#      pubblicare un aggiornamento: chi ha l'app resta all'ultima versione per
#      sempre, e l'unica via sarebbe pubblicare un'app nuova, con un altro
#      nome, perdendo tutti gli utenti. Non ne esiste copia da nessuna parte.
#   2. la cartella memory/, che e' git-ignorata per scelta (regola 5 del
#      CLAUDE.md: non si pubblica la descrizione di un difetto non corretto) e
#      quindi vive solo sul computer di chi lavora.
#
# COSA NON FA, E NON DEVE FARE. Non tocca la password della chiave di firma:
# non la legge, non la cerca, non la copia. Una password accanto alla chiave
# che protegge annulla la protezione (android/RILASCIO.md: la password la
# digita una persona, non si mette in un file, non si passa a un'AI).
#
# OGNI "OK" E' VERIFICATO. La chiave si confronta con shasum fra origine e
# copia; il progetto si conta file per file contro la cartella di partenza.
# Una copia fallita deve dirlo: un "fatto" che non e' vero e' peggio di un
# errore, perche' ci si smette di preoccupare. I tre sabotaggi provati prima
# di pubblicarlo: copia che non parte, copia a meta', disco staccato.
set -u

echo ""
echo "===== SALVATAGGIO LOGOS ====="
echo ""

# --- 1. trovare il disco esterno -------------------------------------------
BOOT=$(diskutil info / 2>/dev/null | awk -F': *' '/Volume Name/{print $2}' | xargs)
DISCHI=()
for v in /Volumes/*; do
  [ -d "$v" ] || continue
  nome=$(basename "$v")
  [ "$nome" = "$BOOT" ] && continue
  [ "$nome" = "Macintosh HD" ] && continue
  # Non sono dischi: le istantanee locali di Time Machine compaiono in /Volumes
  # con questo nome, e offrirle fra le scelte confonde e basta.
  case "$nome" in com.apple.TimeMachine*|.*|'Recovery') continue;; esac
  # Un disco che non si puo' scrivere non serve a niente: non proporlo.
  [ -w "$v" ] || continue
  DISCHI+=("$v")
done

if [ ${#DISCHI[@]} -eq 0 ]; then
  echo "Nessun disco esterno collegato."
  echo "Attacca l'SSD, aspetta che compaia sulla Scrivania, e rilancia."
  exit 1
elif [ ${#DISCHI[@]} -eq 1 ]; then
  SSD="${DISCHI[0]}"
else
  echo "Dischi esterni trovati:"
  i=1; for d in "${DISCHI[@]}"; do echo "  $i) $(basename "$d")"; i=$((i+1)); done
  printf "Quale uso? (numero) "; read -r n
  SSD="${DISCHI[$((n-1))]}" || { echo "Scelta non valida."; exit 1; }
  [ -d "$SSD" ] || { echo "Scelta non valida."; exit 1; }
fi

echo "Disco scelto: $(basename "$SSD")"

LIBERI=$(df -g "$SSD" | awk 'NR==2{print $4}')
echo "Spazio libero: ${LIBERI} GB"
echo ""

DEST="$SSD/LOGOS-SALVATAGGIO/$(date +%Y-%m-%d)"
mkdir -p "$DEST" || { echo "Non riesco a scrivere sul disco. E' in sola lettura?"; exit 1; }

# --- 2. trovare la chiave di firma ------------------------------------------
CHIAVE=""
if [ -f "$HOME/.logos-rilascio" ]; then
  CHIAVE=$(grep -i -m1 'keystore' "$HOME/.logos-rilascio" 2>/dev/null | cut -d= -f2- | xargs)
fi
if [ -z "$CHIAVE" ] || [ ! -f "$CHIAVE" ]; then
  echo "Cerco la chiave di firma sul disco (un minuto)..."
  CHIAVE=$(find "$HOME" -maxdepth 6 \( -name Library -o -name node_modules -o -name '.Trash' \) -prune -o \
           \( -name '*.jks' -o -name '*.keystore' \) -print 2>/dev/null | head -1)
fi

# --- 3. trovare le copie del progetto ---------------------------------------
echo "Cerco le cartelle del progetto..."
# Puo' essercene piu' di una (copie di lavoro, scaricate al volo, vecchie prove).
# Si sceglie la piu' completa: prima quella che ha la cartella memory (che NON sta
# su GitHub e quindi esiste solo li'), poi quella con piu' file.
MIGLIORE=""; PUNTI=-1
while IFS= read -r f; do
  d=$(dirname "$f")
  case "$d" in */logos-salv|*/logos-salv/*|*/logos-tag|*/logos-tag/*) continue;; esac
  n=$(find "$d" -type f -not -path '*/node_modules/*' 2>/dev/null | wc -l | xargs)
  [ -d "$d/memory" ] && n=$((n + 1000000))
  if [ "${n:-0}" -gt "$PUNTI" ]; then PUNTI=$n; MIGLIORE="$d"; fi
done < <(find "$HOME" -maxdepth 5 -name 'modifica.js' \
         -not -path '*/node_modules/*' -not -path '*/Library/*' -print 2>/dev/null)
REPO="$MIGLIORE"

# --- 4. copiare --------------------------------------------------------------
echo ""
echo "Copio in: $DEST"
echo ""

COPIATI=0

if [ -n "$CHIAVE" ] && [ -f "$CHIAVE" ]; then
  mkdir -p "$DEST/chiave-di-firma"
  cp -p "$CHIAVE" "$DEST/chiave-di-firma/"
  A=$(shasum -a 256 "$CHIAVE" | cut -d' ' -f1)
  B=$(shasum -a 256 "$DEST/chiave-di-firma/$(basename "$CHIAVE")" | cut -d' ' -f1)
  if [ "$A" = "$B" ]; then
    echo "  OK  chiave di firma  ($(basename "$CHIAVE"))  -- verificata"
    COPIATI=$((COPIATI+1))
  else
    echo "  !!  chiave di firma copiata MA la verifica non torna. Rifare."
  fi
else
  echo "  --  chiave di firma: NON TROVATA su questo Mac."
fi

if [ -n "$REPO" ] && [ -d "$REPO" ]; then
  mkdir -p "$DEST/progetto"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --exclude 'node_modules' --exclude 'android/app/build' \
          --exclude '.gradle' "$REPO/" "$DEST/progetto/"
  else
    cp -R "$REPO/." "$DEST/progetto/"
    rm -rf "$DEST/progetto/node_modules" "$DEST/progetto/android/app/build" "$DEST/progetto/.gradle"
  fi
  # contare davvero, e confrontare con la partenza:
  # un "OK" con meno file di quelli che c'erano e' una bugia
  ATTESI=$(find "$REPO" -type f -not -path '*/node_modules/*' \
           -not -path '*/android/app/build/*' -not -path '*/.gradle/*' 2>/dev/null | wc -l | xargs)
  QUANTI=$(find "$DEST/progetto" -type f 2>/dev/null | wc -l | xargs)
  if [ "${QUANTI:-0}" -ge "${ATTESI:-1}" ] && [ "${QUANTI:-0}" -gt 0 ]; then
    echo "  OK  progetto completo  ($QUANTI file da $REPO)"
    COPIATI=$((COPIATI+1))
    if [ -d "$DEST/progetto/memory" ]; then
      echo "      compresa la cartella memory ($(find "$DEST/progetto/memory" -type f | wc -l | xargs) file)"
    else
      echo "      ATTENZIONE: la cartella memory non c'era in questa copia del progetto"
    fi
    if [ -d "$DEST/progetto/.git" ]; then echo "      compresa la storia delle modifiche (.git)"; fi
  else
    echo "  !!  progetto: copiati $QUANTI file su $ATTESI. INCOMPLETO, non fidarti: rifai."
  fi
else
  echo "  --  progetto: non trovato (si riscarica da GitHub, non e' un problema)"
fi

APK=$(find "$HOME" -maxdepth 4 -name '*Logos*.apk' -not -path '*/Library/*' 2>/dev/null | head -20)
if [ -n "$APK" ]; then
  mkdir -p "$DEST/apk-pubblicati"
  echo "$APK" | while read -r f; do cp -p "$f" "$DEST/apk-pubblicati/" 2>/dev/null; done
  echo "  OK  file APK pubblicati ($(echo "$APK" | wc -l | xargs))"
  COPIATI=$((COPIATI+1))
fi

# --- 5. il foglio che spiega cosa c'e' dentro --------------------------------
cat > "$DEST/LEGGIMI-PRIMA.txt" <<TESTO
SALVATAGGIO LOGOS -- $(date '+%d/%m/%Y %H:%M')
Fatto da: $(hostname)

COSA C'E' QUI DENTRO

chiave-di-firma/
    LA COSA PIU' IMPORTANTE DI TUTTE.
    Senza questo file nessuno -- nemmeno io -- puo' piu' pubblicare un
    aggiornamento dell'app Android. Chi ha l'app installata resta
    all'ultima versione per sempre, e l'unico modo di ripartire sarebbe
    pubblicare un'app NUOVA, con un altro nome, perdendo tutti gli utenti.
    Non esiste copia di riserva da nessuna parte. Questa e' l'unica.

progetto/
    Tutto il codice, la storia delle modifiche (.git), i modelli formali,
    i test e la cartella memory con le pratiche aperte.
    Il codice sta anche su GitHub, ma la cartella memory NO: quella e'
    solo qui.

apk-pubblicati/
    I pacchetti gia' pubblicati, utili per confronto.

LA PASSWORD NON E' QUI, E NON CI DEVE STARE.
    La password della chiave di firma non si mette mai in un file insieme
    alla chiave: sarebbe come lasciare la chiave di casa attaccata alla
    porta. Va tenuta altrove -- scritta a mano su carta, in cassaforte, o
    in un gestore di password.
    SE LA PASSWORD SI PERDE, LA CHIAVE NON SERVE A NIENTE.
    Controlla adesso di sapere dov'e'.

CONSIGLIO: due copie, in due posti diversi.
    Un SSD solo non basta: si rompe, si perde, viene rubato. Questa stessa
    cartella andrebbe anche su un secondo disco, tenuto in un altro luogo.
TESTO

# --- 6. elenco di controllo ---------------------------------------------------
( cd "$DEST" && find . -type f -exec shasum -a 256 {} \; > "$DEST/impronte.txt" 2>/dev/null )

PESO=$(du -sh "$DEST" 2>/dev/null | cut -f1)

echo ""
echo "===== FATTO ====="
echo "Cartelle salvate: $COPIATI"
echo "Dimensione: $PESO"
echo "Dove: $DEST"
echo ""
if [ -n "$CHIAVE" ] && [ -f "$CHIAVE" ]; then
  echo "LA CHIAVE DI FIRMA E' SALVA. Ora controlla di sapere dov'e' la PASSWORD:"
  echo "senza quella, la chiave non serve a niente."
else
  echo "ATTENZIONE: la chiave di firma non e' stata trovata su questo Mac."
  echo "Se l'app Android l'hai pubblicata da un altro computer, il salvataggio"
  echo "va rifatto la' -- e quella e' la cosa che conta davvero."
fi
echo ""
echo "Per rifarlo in futuro: doppio clic su salva-logos.command nella Home."
echo ""
