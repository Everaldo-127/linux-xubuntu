#!/usr/bin/env bash
# PDF Easy v1.0.0 - Everaldo Costa Silva - MIT
# Padrao: Desktop / Area de trabalho -> PASTA-MENU<N> / YYYY-MM-DD-HHMMSS / arquivos
set -uo pipefail
export LC_ALL=C.UTF-8 2>/dev/null || export LC_ALL=en_US.UTF-8 2>/dev/null || true
export LANG=C.UTF-8 2>/dev/null || true
umask 077
PROG="PDF Easy"; PROG_VERSION="7.2.0"; AUTHOR="Everaldo Costa Silva"
export PYBIN="python3"
SESSION_ID="$(date +%Y%m%d-%H%M%S)-$$"
BASE_DIR="${PDF_EASY_DIR:-$HOME/pdf-easy}"
BACKUP_DIR="$BASE_DIR/backups"; REPORT_DIR="$BASE_DIR/reports"; OUT_BASE="$BASE_DIR/saida"
WORK_DIR="$BASE_DIR/.trabalho"
LOG_FILE="$REPORT_DIR/session-$SESSION_ID.log"
TMP_ROOT=$(realpath -m -- /tmp 2>/dev/null || printf '%s' /tmp)
persistent_path(){ local path; path=$(realpath -m -- "$1") || return 1; case "$path" in /tmp|/tmp/*|"$TMP_ROOT"|"$TMP_ROOT"/*) return 1;; esac; }
START_TS="$(date +%s)"
# ---- DESKTOP / AREA DE TRABALHO (auto) ----
detect_desktop(){
  local d=""
  if command -v xdg-user-dir >/dev/null 2>&1; then d=$(xdg-user-dir DESKTOP 2>/dev/null || true); fi
  if [ -z "$d" ] || [ ! -d "$d" ]; then
    if [ -f "$HOME/.config/user-dirs.dirs" ]; then
      # shellcheck disable=SC1091
      . "$HOME/.config/user-dirs.dirs" 2>/dev/null || true
      d="${XDG_DESKTOP_DIR:-}"
      case "$d" in '$HOME/'*) d="$HOME/${d#\$HOME/}";; esac
    fi
  fi
  for c in "$d" "$HOME/Desktop" "$HOME/Área de trabalho" "$HOME/Area de trabalho" "$HOME/Área de Trabalho"; do
    [ -n "$c" ] && [ -d "$c" ] && { printf '%s' "$c"; return 0; }
  done
  printf '%s' "$HOME/Desktop"
}
DESKTOP_DIR="$(detect_desktop)"
DESKTOP_LABEL="$(basename -- "$DESKTOP_DIR")"
# Pasta padrao por menu: DESKTOP/PASTA-MENU<N>/YYYY-MM-DD-HHMMSS
CURRENT_MENU="0"
menu_out_dir(){
  local n="$1" stamp="$2"
  [ -n "$stamp" ] || stamp="$(date '+%Y-%m-%d-%H%M%S')"
  printf '%s/PASTA-MENU%s/%s' "$DESKTOP_DIR" "$n" "$stamp"
}
# Cria sem apagar se existir (mkdir -p nunca apaga)
ensure_menu_out(){
  local dir="$1"
  if ! persistent_path "$dir"; then report_error "Escolha uma pasta de saida fora de /tmp: $dir"; return 1; fi
  mkdir -p -- "$dir" || { report_error "Falha ao criar pasta: $dir"; return 1; }
  CUR_OUT_DIR="$dir"
}
# Mantem compat: OUT_BASE agora aponta para Desktop (raiz das PASTA-MENU)
OUT_BASE="$DESKTOP_DIR"
if [[ "${1:-}" != --help && "${1:-}" != -h && "${1:-}" != --version && "${1:-}" != -V ]]; then
  for directory in "$BASE_DIR" "$BACKUP_DIR" "$REPORT_DIR" "$WORK_DIR"; do
    if ! persistent_path "$directory"; then printf 'ERRO: caminho fora de /tmp: %s\n' "$directory" >&2; exit 1; fi
  done
  mkdir -p -- "$BACKUP_DIR" "$REPORT_DIR" "$WORK_DIR" "$DESKTOP_DIR" || exit 1
  TMPDIR=$(realpath -m -- "$WORK_DIR") || exit 1
  export TMPDIR TMP="$TMPDIR" TEMP="$TMPDIR"
  command -v flock >/dev/null 2>&1 || { printf '%s\n' 'ERRO: flock indisponivel. Instale util-linux.' >&2; exit 1; }
  exec 9<"$BASE_DIR" || exit 1
  flock -n -E 75 9; case $? in 0);; 75) printf 'ERRO: PDF Easy ja em uso: %s\n' "$BASE_DIR" >&2; exit 1;; *) printf 'ERRO: falha ao bloquear: %s\n' "$BASE_DIR" >&2; exit 1;; esac
fi
trap 'exit 130' INT; trap 'exit 143' TERM
UTF8_LOCALE="C.UTF-8"
if command -v locale >/dev/null 2>&1; then _la=$(locale -a 2>/dev/null || true); case "$_la" in *"C.utf8"*) UTF8_LOCALE="C.utf8";; *"C.UTF-8"*) UTF8_LOCALE="C.UTF-8";; *"pt_BR.UTF-8"*) UTF8_LOCALE="pt_BR.UTF-8";; *"en_US.UTF-8"*) UTF8_LOCALE="en_US.UTF-8";; esac; fi
export LC_ALL="$UTF8_LOCALE" LANG="$UTF8_LOCALE"
HAS_TERM=0; [ -t 1 ] && HAS_TERM=1
RESET=''; WHITE=''; YEL=''; GREEN=''; CYAN=''; RED=''; DIM=''
if [ "$HAS_TERM" -eq 1 ] && [ -z "${NO_COLOR:-}" ]; then RESET=$'\033[0m'; WHITE=$'\033[97m'; YEL=$'\033[1;93m'; GREEN=$'\033[1;92m'; CYAN=$'\033[1;96m'; RED=$'\033[1;91m'; DIM=$'\033[90m'; fi
GRAD=(); for n in 229 227 226 220 214 178 142 136; do if [ -n "$RESET" ]; then GRAD+=($'\033[1;38;5;'"$n"'m'); else GRAD+=(""); fi; done
GRN="$GREEN"; ORNG="$YEL"; MAG="$CYAN"
if [ "$HAS_TERM" -eq 1 ] && [ -z "${NO_COLOR:-}" ]; then ORNG=$'\033[1;33m'; MAG=$'\033[1;95m'; fi
term_cols(){ "$PYBIN" -c 'import fcntl, os, struct, sys, termios\nfor fd in (0,1,2):\n    try:\n        c=fcntl.ioctl(fd, termios.TIOCGWINSZ, b"\\x00"*8)[2]; c=struct.unpack("HHHH", fcntl.ioctl(fd, termios.TIOCGWINSZ, b"\\x00"*8))[1]\n        if c and c>=40: print(c); sys.exit(0)\n    except Exception: pass\ntry:\n    fd=os.open("/dev/tty", os.O_RDONLY)\n    try:\n        c=struct.unpack("HHHH", fcntl.ioctl(fd, termios.TIOCGWINSZ, b"\\x00"*8))[1]\n        if c and c>=40: print(c)\n    finally: os.close(fd)\nexcept Exception: pass' 2>/dev/null; }
TERM_COLS="$(term_cols || true)"
if [[ ! "$TERM_COLS" =~ ^[1-9][0-9]{1,3}$ ]]; then TERM_COLS="${COLUMNS:-120}"; fi
if [[ ! "$TERM_COLS" =~ ^[1-9][0-9]{1,3}$ ]] || [ "$TERM_COLS" -lt 40 ]; then TERM_COLS=120; fi
WIDTH="$TERM_COLS"; INNER=$((WIDTH-2)); AVAIL=$((INNER-2))
HL=''; i=0; while [ "$i" -lt "$INNER" ]; do HL="${HL}█"; i=$((i+1)); done
refresh_width(){ local cols; cols=$(term_cols || true); if [[ ! "$cols" =~ ^[1-9][0-9]{1,3}$ ]]; then cols=$(stty size 2>/dev/null || stty size 2>/dev/null <&1 || true); cols="${cols##* }"; fi; if [[ ! "$cols" =~ ^[1-9][0-9]{1,3}$ ]]; then cols=$(tput cols 2>/dev/null || true); fi; if [[ ! "$cols" =~ ^[1-9][0-9]{1,3}$ ]] || [ "$cols" -lt 40 ]; then cols=120; fi; TERM_COLS="$cols"; WIDTH="$cols"; INNER=$((WIDTH-2)); AVAIL=$((INNER-2)); HL=''; local i=0; while [ "$i" -lt "$INNER" ]; do HL="${HL}█"; i=$((i+1)); done; PANEL_RULE=""; printf -v PANEL_RULE "%*s" "$AVAIL" ""; PANEL_RULE="${PANEL_RULE// /─}"; }
refresh_width
PDF_FILE=""; PDF_REAL=""; TOTAL=0; FIRST_PAGE=1; LAST_PAGE=1
GENERATED_FILES=(); ACTIONS=(); WARNINGS=0; ERRORS=0; LAST_OP=""; LAST_DETAIL=""
LAST_JSON=""; LAST_HTML=""; LAST_CSV=""; LAST_TXT=""; CUR_OUT_DIR=""; LAST_REPORT_BASE=""
PDF_PASS=""; PDF_ARGS=""; LAST_BACKUP=""; MISSING_AFTER="nenhum"
is_uint(){ case "$1" in ''|*[!0-9]*) return 1;; esac; return 0; }
trim(){ local v="$1"; v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"; printf '%s' "$v"; }
clean_path(){ local p; p=$(trim "$1"); p="${p#\'}"; p="${p%\'}"; p="${p#\"}"; p="${p%\"}"; case "$p" in "~") p="$HOME";; "~/"*) p="$HOME/${p#\~/}";; esac; printf '%s' "$p"; }
log_event(){ printf '%s | %-7s | %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" >> "$LOG_FILE"; }
log_info(){ log_event "INFO" "$1"; }; log_warn(){ WARNINGS=$((WARNINGS+1)); log_event "WARN" "$1"; }; log_error(){ ERRORS=$((ERRORS+1)); log_event "ERROR" "$1"; }
register_action(){ ACTIONS+=("$1"); log_info "$1"; }
PANEL_TITLE=""; PANEL_LABEL=""; PANEL_VALUE=""; PANEL_NUMBER=""; PANEL_MENU_TEXT=""
if [ -n "$RESET" ]; then PANEL_TITLE=$'\033[1;38;5;226;48;5;24m'; PANEL_LABEL=$'\033[1;38;5;226;48;5;236m'; PANEL_VALUE=$'\033[1;38;5;255;48;5;234m'; PANEL_NUMBER=$'\033[1;38;5;16;48;5;226m'; PANEL_MENU_TEXT=$'\033[1;38;5;226;48;5;234m'; fi
PANEL_RULE=""; printf -v PANEL_RULE "%*s" "$AVAIL" ""; PANEL_RULE="${PANEL_RULE// /─}"
plain_text(){ if [[ "$1" == *$'\033'* ]]; then printf '%s' "$1" | sed -E 's/\x1b\[[0-9;]*m//g'; else printf '%s' "$1"; fi; }
vislen(){ plain_text "$1" | wc -L; }
clip_to(){ local text="$1" width="$2" lo=0 hi mid; if [ "$(vislen "$text")" -le "$width" ]; then printf '%s' "$text"; return; fi; text=$(plain_text "$text"); hi=${#text}; while [ "$lo" -lt "$hi" ]; do mid=$(((lo+hi+1)/2)); if [ "$(vislen "${text:0:mid}")" -le "$width" ]; then lo=$mid; else hi=$((mid-1)); fi; done; printf '%s' "${text:0:lo}"; }
pad_to(){ local text width="$2"; text=$(clip_to "$1" "$width"); printf '%s%*s' "$text" "$((width-$(vislen "$text")))" ''; }
draw_border(){ local color="$1"; printf '%s█%s█%s\n' "$color" "$HL" "$RESET"; }
draw_line(){ local color="$1" fg="$2" text="$3" display; display=$(pad_to "$text" "$AVAIL"); printf '%s█%s %s%s%s %s█%s\n' "$color" "$RESET" "$fg" "$display" "$RESET" "$color" "$RESET"; }
draw_center(){ local color="$1" fg="$2" text="$3" remaining left; text=$(clip_to "$text" "$AVAIL"); remaining=$((AVAIL-$(vislen "$text"))); left=$((remaining/2)); printf '%s█%s %s%*s%s%*s%s %s█%s\n' "$color" "$RESET" "$fg" "$left" '' "$text" "$((remaining-left))" '' "$RESET" "$color" "$RESET"; }
panel_divider(){ draw_line "${GRAD[3]}" "$DIM" "$PANEL_RULE"; }
panel_header(){ draw_border "${GRAD[0]}"; draw_center "${GRAD[3]}" "$PANEL_TITLE${2:-}" "$1"; panel_divider; }
panel_footer(){ if [ "${1:-}" = prompt ]; then panel_divider; else draw_border "${GRAD[7]}"; fi; }
panel_header_closed(){ draw_border "${GRAD[0]}"; draw_center "${GRAD[3]}" "$PANEL_TITLE${2:-}" "$1"; }
panel_field_row(){ local label="$1" value="$2" label_width="$3" tone="${4:-$WHITE}" padded_label padded_value; padded_label=$(pad_to "$label" "$label_width"); padded_value=$(pad_to "$value" "$((AVAIL-label_width-3))"); printf '%s█%s %s%s%s%s %s│%s %s%s%s%s %s█%s\n' "${GRAD[3]}" "$RESET" "$PANEL_LABEL" "$YEL" "$padded_label" "$RESET" "$DIM" "$RESET" "$PANEL_VALUE" "$tone" "$padded_value" "$RESET" "${GRAD[3]}" "$RESET"; }
draw_field(){ local label="$1:" value="$2" part width=$((AVAIL-27)); if [[ -n "$HOME" && "$value" == "$HOME/"* ]]; then value="~${value#"$HOME"}"; fi; value=$(plain_text "$value"); value="${value//$'\t'/ }"; value="${value//$'\n'/ }"; while true; do part=$(clip_to "$value" "$width"); panel_field_row "$label" "$part" 24; if [ "${#part}" -ge "${#value}" ]; then break; fi; value=${value:${#part}}; label=""; done; }
draw_paragraph(){ local text="$1" tone="${2:-$WHITE}" part; text=$(plain_text "$text"); text="${text//$'\t'/ }"; text="${text//$'\n'/ }"; while true; do part=$(clip_to "$text" "$AVAIL"); if [ "${#part}" -lt "${#text}" ] && [[ "$part" == *" "* && "${part: -1}" != " " ]]; then local words="${part% *}"; if [ "${#words}" -gt "$((AVAIL/2))" ]; then part="$words"; fi; fi; draw_line "${GRAD[3]}" "$tone" "$part"; if [ "${#part}" -ge "${#text}" ]; then break; fi; text=${text:${#part}}; text="${text#"${text%%[! ]*}"}"; done; }
panel_simple(){ local footer=""; if [ "$1" = --input ]; then footer=prompt; shift; fi; local title="$1" row label; shift; printf '\n'; panel_header "$title" "$YEL"; for row in "$@"; do case "$row" in ---) panel_divider;; '') continue;; "## "*) draw_center "${GRAD[3]}" "$PANEL_TITLE" "${row:3}";; "["*"] "*) draw_line "${GRAD[3]}" "$PANEL_MENU_TEXT" "$PANEL_NUMBER${row%%]*}]${RESET} $PANEL_MENU_TEXT${row#*] }";; "LISTA "*" - "*) draw_line "${GRAD[3]}" "$PANEL_MENU_TEXT" "$PANEL_NUMBER${row%% - *}${RESET} $PANEL_MENU_TEXT- ${row#* - }";; "✓"*|OK*) draw_paragraph "$row" "$GREEN";; "✗"*|ERRO*|FALHOU*) draw_paragraph "$row" "$RED";; "⚠"*|ATENCAO*|AVISO*) draw_paragraph "$row" "$YEL";; *": "*) label="${row%%: *}"; if [[ "$label" != */* && "$row" != *"://"* ]] && [ "$(vislen "$label")" -lt 28 ]; then draw_field "$label" "${row#*: }"; else draw_paragraph "$row"; fi;; *) draw_paragraph "$row";; esac; done; panel_footer "$footer"; }
panel_menu_2col(){ local title="$1" left_col=$(((AVAIL-3)/2)) right_col; right_col=$((AVAIL-3-left_col)); panel_header_closed "$title" "$YEL"; local left right k max; left=$(pad_to "OPÇÕES 1 A 12" "$left_col"); right=$(pad_to "OPÇÕES 13 A 24" "$right_col"); draw_line "${GRAD[3]}" "$YEL" "$PANEL_TITLE$left${RESET} │ $PANEL_TITLE$right${RESET}"; local left_badge right_badge left_text right_text left_n; left_n=${#MENU_L[@]}; max=${#MENU_L[@]}; [ "${#MENU_R[@]}" -gt "$max" ] && max=${#MENU_R[@]}; for ((k=0; k<max; k++)); do if [ "$k" -lt "${#MENU_L[@]}" ]; then left_badge=$(pad_to "[$((k+1))]" 4); left_text=$(pad_to "${MENU_L[k]}" "$((left_col-5))"); left="$PANEL_NUMBER$left_badge${RESET} $PANEL_MENU_TEXT$left_text${RESET}"; else left=$(pad_to "" "$left_col"); fi; if [ "$k" -lt "${#MENU_R[@]}" ]; then right_badge=$(pad_to "[$((left_n+k+1))]" 4); right_text=$(pad_to "${MENU_R[k]}" "$((right_col-5))"); right="$PANEL_NUMBER$right_badge${RESET} $PANEL_MENU_TEXT$right_text${RESET}"; else right=""; fi; draw_line "${GRAD[3]}" "$WHITE" "$left │ $right"; done; draw_border "${GRAD[7]}"; }
banner(){ printf '\n'; draw_border "${GRAD[0]}"; draw_center "${GRAD[3]}" "$PANEL_TITLE$YEL" ""; draw_center "${GRAD[3]}" "$PANEL_TITLE$YEL" "● ● ●  P D F   E A S Y  ● ● ●"; draw_center "${GRAD[3]}" "$PANEL_TITLE$YEL" ""; draw_border "${GRAD[7]}"; draw_center "${GRAD[3]}" "$YEL" "PDF Easy $PROG_VERSION  |  GERENCIADOR DE PDFs"; draw_center "${GRAD[3]}" "$WHITE" "Autor: $AUTHOR  •  Licenca MIT"; draw_center "${GRAD[3]}" "$CYAN" "Separar  •  Editar  •  Extrair  •  Juntar  •  Backup"; draw_border "${GRAD[7]}"; }
screen_header(){ refresh_width; if [ "$HAS_TERM" -eq 1 ]; then printf '\033[2J\033[3J\033[H'; fi; banner; }
report_error(){ log_error "$*"; panel_simple "ERRO" "$@"; }
ask_same_line(){ local __v="$1" __p="${2:-Escolha: }" __in="" read_ok=0; local -a read_flags=(-r); if [ "${3:-}" = silent ]; then read_flags+=(-s); fi; local _plen; _plen=$(vislen "$__p"); if [ "$_plen" -gt $((AVAIL-4)) ]; then __p="$(clip_to "$__p" "$((AVAIL-7))")... "; _plen=$(vislen "$__p"); fi; if [ -t 0 ] && [ -t 1 ]; then if [ "${4:-}" != attached ]; then draw_border "${GRAD[0]}"; fi; local _pad=$((AVAIL - _plen)); [ "$_pad" -lt 0 ] && _pad=0; printf '%s█%s %s%s%*s %s█%s\n' "${GRAD[3]}" "$RESET" "$YEL" "$__p" "$_pad" '' "${GRAD[3]}" "$RESET"; panel_footer; printf '\033[2A'; printf '\033[%dC' $((2 + _plen)); IFS= read "${read_flags[@]}" __in || [[ -n "$__in" ]] || read_ok=1; if [ "${3:-}" = silent ]; then printf '\033[2B\r'; printf -v "$__v" '%s' "$__in"; return "$read_ok"; fi; local _tt; _tt=$(vislen "$__in"); if [ $((_plen + _tt)) -gt "$AVAIL" ]; then local _maxd=$((AVAIL - _plen - 3)); [ "$_maxd" -lt 1 ] && _maxd=1; local _disp2; _disp2="$(clip_to "$__in" "$_maxd")..."; printf '\033[1A\r\033[2K'; local _pad3=$((AVAIL - _plen - $(vislen "$_disp2"))); [ "$_pad3" -lt 0 ] && _pad3=0; printf '%s█%s %s%s%s%*s %s█%s\n' "${GRAD[3]}" "$RESET" "$YEL" "$__p" "$_disp2" "$_pad3" '' "${GRAD[3]}" "$RESET"; printf '\033[1B\r'; else printf '\033[1B\r'; fi; printf -v "$__v" '%s' "$__in"; return "$read_ok"; fi; if [ "${4:-}" != attached ]; then draw_border "${GRAD[0]}"; fi; printf '%s█%s %s%s' "${GRAD[3]}" "$RESET" "$YEL" "$__p"; IFS= read "${read_flags[@]}" __in || [[ -n "$__in" ]] || read_ok=1; local _disp=""; if [ "${3:-}" != silent ]; then _disp=$(plain_text "$__in"); _disp="${_disp//$'\t'/ }"; fi; local _typed; _typed=$(vislen "$_disp"); if [ $((_plen + _typed)) -gt "$AVAIL" ]; then local _maxd=$((AVAIL - _plen - 3)); [ "$_maxd" -lt 1 ] && _maxd=1; _disp="$(clip_to "$_disp" "$_maxd")..."; _typed=$(vislen "$_disp"); fi; if [ ! -t 0 ]; then printf '%s' "$_disp"; fi; local _used=$((_plen + _typed)); local _pad2=$((AVAIL - _used)); [ "$_pad2" -lt 0 ] && _pad2=0; printf '%*s%s %s█%s\n' "$_pad2" '' "$RESET" "${GRAD[3]}" "$RESET"; panel_footer; printf -v "$__v" '%s' "$__in"; return "$read_ok"; }
ask(){ ask_same_line "$1" "$2"; }
PREP_STARTED=0; progress_live(){ return 0; }; progress_bar(){ progress_live "$1" "$2" "$3"; }
# ---- ABERTURA / NAVEGADOR (reuso seguro) ----
report_desktop_open(){ local file="$1"; local desktop="${XDG_CURRENT_DESKTOP:-}:${XDG_SESSION_DESKTOP:-}:${DESKTOP_SESSION:-}"; case "${desktop,,}" in *xfce*|*xubuntu*) report_desktop_launch exo-open "$file" && return 0;; *kde*|*plasma*) report_desktop_launch kde-open6 "$file" || report_desktop_launch kde-open5 "$file" || report_desktop_launch kde-open "$file" && return 0;; *lxqt*) report_desktop_launch lxqt-open "$file" && return 0;; esac; report_desktop_launch gio open "$file" || report_desktop_launch xdg-open "$file"; }
report_browser_open(){ local file="$1" id directory entry; local -a data_dirs; IFS=: read -r -a data_dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"; while IFS= read -r id; do [[ "$id" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*\.desktop$ ]] || continue; for directory in "${XDG_DATA_HOME:-$HOME/.local/share}" "${data_dirs[@]}" "$HOME/.local/share/flatpak/exports/share" /var/lib/flatpak/exports/share /var/lib/snapd/desktop; do [[ "$directory" = /* ]] || continue; entry="$directory/applications/$id"; [ -f "$entry" ] || continue; if awk '/^\[/ { main = ($0 == "[Desktop Entry]") } main && /^Hidden=true$/ { hidden = 1 } main && /^MimeType=/ { n = split(substr($0, 10), mime, ";"); for (i = 1; i <= n; i++) if (mime[i] == "x-scheme-handler/http" || mime[i] == "x-scheme-handler/https") browser = 1 } END { exit !(browser && !hidden) }' "$entry"; then report_desktop_launch gio launch "$entry" "$file" && return 0; fi; break; done; done < <( { if command -v xdg-settings >/dev/null 2>&1; then xdg-settings get default-web-browser 2>/dev/null || true; fi; if command -v xdg-mime >/dev/null 2>&1; then xdg-mime query default x-scheme-handler/https 2>/dev/null || true; xdg-mime query default text/html 2>/dev/null || true; fi; } ); return 1; }
report_desktop_launch(){ command -v "$1" >/dev/null 2>&1 || return 1; "$@" 9<&- </dev/null >>"$LOG_FILE" 2>&1 & local pid=$! i; for ((i=0; i<10; i++)); do if ! kill -0 "$pid" 2>/dev/null; then wait "$pid"; return $?; fi; sleep 0.05; done; return 0; }
open_in_browser(){ local file="$1" browser="" desktop="" uri; [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || return 1; uri=$("$PYBIN" -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$file") || return 1; if command -v xdg-settings >/dev/null 2>&1; then desktop=$(xdg-settings get default-web-browser 2>/dev/null || true); fi; case "$desktop" in firefox*) browser=firefox;; chromium*) browser=chromium;; google-chrome*) browser=google-chrome;; brave*) browser=brave-browser;; microsoft-edge*) browser=microsoft-edge;; vivaldi*) browser=vivaldi;; opera*) browser=opera;; esac; if [ -n "$browser" ] && report_desktop_launch "$browser" --new-window "$uri"; then return 0; fi; if report_browser_open "$file"; then return 0; fi; for browser in firefox chromium chromium-browser google-chrome brave-browser microsoft-edge vivaldi opera; do if report_desktop_launch "$browser" --new-window "$uri"; then return 0; fi; done; return 1; }

# ---- RELATORIOS (sincronizados: nome = operacao + timestamp + seq, lidos da pasta DESTINO) ----
open_report_file(){
  local format="$1" file="$2"; local -n receipt="$3"
  if [ ! -f "$file" ] || [ ! -r "$file" ]; then local message="Arquivo ausente ou sem permissao de leitura."; log_error "$message $file"; receipt=("ABERTURA INDISPONIVEL" "$format" "$message" "${file##*/}"); return 1; fi
  case "$file" in /*) ;; *) file="$PWD/$file";; esac
  if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    if { [ "$format" = HTML ] && report_browser_open "$file"; } || { [ "$format" != HTML ] && report_desktop_open "$file"; }; then local handler="Aplicativo associado ao formato"; if [ "$format" = HTML ]; then handler="Navegador web"; fi; receipt=("ABERTURA SOLICITADA" "$format" "$handler" "${file##*/}"); return 0; fi
  fi
  local source="$file"; if [ "$format" = HTML ] && [ -r "${file%.html}.txt" ]; then source="${file%.html}.txt"; fi
  local handler="Visualizador do terminal"; if [ "$source" != "$file" ]; then handler="Visualizacao em texto (TXT) no terminal"; fi
  report_open_feedback "LEITURA NO TERMINAL" "" "$format" "$handler" "${source##*/}"; log_info "Leitura no terminal: $source"
  if [ -t 0 ] && [ -t 1 ] && command -v less >/dev/null 2>&1; then LESS= LESSOPEN= LESSCLOSE= less -- "$source"; else "$PYBIN" - "$source" <<'PYVIEW'
import sys, unicodedata
with open(sys.argv[1], encoding="utf-8", errors="replace") as report:
    for line in report: sys.stdout.write("".join(c for c in line if c in "\n\t" or not unicodedata.category(c).startswith("C")))
PYVIEW
  fi
}
report_open_feedback(){ local title="$1" footer="$2" tone="$CYAN" label="Destino:"; shift 2; case "$title" in "ABERTURA SOLICITADA") tone="$GREEN";; "ABERTURA INDISPONIVEL") tone="$RED"; label="Motivo:";; esac; printf '\n'; panel_header "$title" "$tone"; report_panel_fields "" "$label" "$@"; panel_footer "$footer"; }
report_panel_fields(){
  local json="$1"; shift; local label_width=20 value_width; value_width=$((AVAIL-label_width-3)); local field chunk tone
  while IFS=$'\t' read -r field chunk; do
    if [ "$field" = "#" ]; then if [ -n "$chunk" ]; then draw_center "${GRAD[3]}" "$PANEL_TITLE" "$chunk"; fi; continue; fi
    if [ "$field" = "." ]; then field=""; fi; tone="$WHITE"
    if [ "$field" = "Estado:" ]; then case "$chunk" in "Concluída com ocorrências"*) tone="$YEL";; "Concluída"*) tone="$GREEN";; "Não concluída"*) tone="$RED";; esac; fi
    panel_field_row "$field" "$chunk" "$label_width" "$tone"
  done < <("$PYBIN" - "$json" "$value_width" "$HOME" "$@" <<'PYREPORT'
import csv, json
from pathlib import Path
import re, sys, unicodedata
path, width, home, *feedback = sys.argv[1:]; width=int(width); root=Path(path)
def key(v): return "".join(c for c in unicodedata.normalize("NFKD", v.casefold()) if c.isascii() and c.isalnum())
aliases={"operacao":("operacao","operation","acao","op","action","tarefa","tipo_operacao"),"detalhe":("detalhe","detalhes","detail","details","descricao","description","mensagem","resumo","summary","message"),"data":("data","date","timestamp","data_hora","datetime","created_at"),"estado":("estado","status"),"pasta_saida":("pasta_saida","pasta_de_saida","destino"),"alertas":("alertas","avisos","warnings"),"erros":("erros","errors"),"arquivo":("arquivo","file","pdf","pdf_file","input","input_file","source","arquivo_entrada","arquivo_original","pdf_path"),"total_paginas":("total_paginas","paginas","pages","page_count","total_pages","total"),"gerados":("gerados","arquivos_gerados","arquivos_saida","generated","generated_files","outputs","output_files","output")}
fields={key(a):c for c,names in aliases.items() for a in names}; containers={"metadata","metadados","relatorio","report","execucao","execution","dados","result"}
def collect(record,result,depth=0):
    if not isinstance(record,dict) or depth>3: return
    for label,value in record.items():
        n=key(label)
        if value is None or isinstance(value,str) and value.strip() in ("","-","—","'-"): continue
        if n in fields and not isinstance(value,dict): result.setdefault(fields[n],value)
    for label,value in record.items():
        if key(label) in containers: collect(value,result,depth+1)
    for label,value in record.items():
        if key(label) in ("operation","operacao") and isinstance(value,dict):
            for nested,content in value.items():
                if key(nested) in ("name","nome","titulo","label") and isinstance(content,str) and content.strip(): result.setdefault("operacao",content)
            collect(value,result,depth+1)
def cells(t): return sum(0 if unicodedata.combining(ch) else 2 if unicodedata.east_asian_width(ch) in ("W","F") else 1 for ch in t)
def emit(name,value):
    raw=unicodedata.normalize("NFC",str(value))
    if home and raw.startswith(home+"/"): raw="~"+raw[len(home):]
    raw=" ".join("".join(" " if unicodedata.category(c).startswith("C") else c for c in raw).split()); remaining=raw or "-"
    while remaining:
        end=0; used=0
        for ch in remaining:
            sz=cells(ch)
            if used+sz>width: break
            used+=sz; end+=1
        if end<len(remaining):
            sep=max(remaining.rfind(" ",0,end+1),remaining.rfind("/",0,end)+1)
            if sep>0: end=sep
        piece=remaining[:end].rstrip(); print(name+"\t"+piece+" "*(width-cells(piece))); remaining=remaining[end:].lstrip(); name="."
if feedback:
    label,format_name,handler,filename=feedback; emit("Formato:",format_name); emit(label,handler); emit("Arquivo:",filename); sys.exit(0)
data={}
try:
    with root.open(encoding="utf-8-sig") as stream: collect(json.load(stream),data)
except (OSError,ValueError): pass
try:
    with root.with_suffix(".csv").open(encoding="utf-8-sig",newline="") as stream:
        sample=stream.readline(); stream.seek(0); reader=csv.DictReader(stream,delimiter=";" if sample.count(";")>sample.count(",") else ",")
        if {"campo","valor"}.issubset(reader.fieldnames or []):
            record={}; generated=[]
            for row in reader:
                if row.get("secao")=="arquivos_gerados" and row.get("valor"): generated.append(row["valor"])
                elif row.get("campo") and row.get("valor") is not None: record[row["campo"]]=row["valor"]
            if generated: record["gerados"]=generated
            collect(record,data)
        else:
            row=next(reader,{}); collect({k:v for k,v in row.items() if isinstance(k,str)},data)
except (OSError,ValueError,csv.Error): pass
try:
    with root.with_suffix(".txt").open(encoding="utf-8-sig") as stream:
        record={}; generated=[]; in_generated=False
        for _ in range(100):
            row=stream.readline()
            if not row: break
            stripped=row.strip()
            if key(stripped).startswith("arquivosgerados") and ":" not in stripped: in_generated=True; continue
            if in_generated and stripped.startswith("- "): generated.append(stripped[2:]); continue
            if in_generated and (not stripped or stripped.startswith("Nenhum ")): in_generated=False
            label,sep,value=stripped.partition(":")
            if sep:
                in_generated=key(label) in {"gerados","arquivosgerados","generatedfiles"}
                if value.strip(): record[label]=value.strip()
        if generated: record["gerados"]=generated
        collect(record,data)
except (OSError,ValueError): pass
print("#\tRESUMO DA EXECUÇÃO")
for field,label in (("operacao","Operação:"),("estado","Estado:"),("data","Data:")):
    if field in data: emit(label,data[field])
detail=str(data.get("detalhe") or "")
environment=dict(re.findall(r"(?:^| \| )(Sistema|Gerenciador|Encontradas|Faltam|Pendencias): (.*?)(?= \| (?:Sistema|Gerenciador|Encontradas|Faltam|Pendencias): |$)",detail))
if environment and "Sistema" in environment:
    print("#\t"); print("#\tAMBIENTE E FERRAMENTAS")
    for name in ("Sistema","Gerenciador"):
        if environment.get(name): emit(name+":",environment[name])
    available=environment.get("Encontradas","").split()
    if available and available!=["nenhum"]: emit("Disponíveis:",", ".join(available))
    missing=environment.get("Faltam","")
    if missing and key(missing)!="nenhum": emit("Faltavam:",missing)
    if environment.get("Pendencias"): emit("Pendências:",environment["Pendencias"])
else:
    if detail: emit("Detalhe:",detail)
    if "arquivo" in data: emit("Origem:",data["arquivo"])
    if str(data.get("total_paginas","0"))!="0": emit("Total de páginas:",data["total_paginas"])
    occ=[]
    for field in ("alertas","erros"):
        v=data.get(field)
        if v and str(v)!="0": occ.append(f"{v} {field}")
    if occ: emit("Ocorrências:"," | ".join(occ))
    generated=data.get("gerados")
    if generated or data.get("pasta_saida"):
        print("#\t"); print("#\tARQUIVOS DE SAÍDA")
        if "pasta_saida" in data: emit("Pasta:",data["pasta_saida"])
        if isinstance(generated,list):
            emit("Gerados:",len(generated)); folder=str(data.get("pasta_saida","")).rstrip("/")
            for item in generated[:3]:
                path=str(item)
                if folder and path.startswith(folder+"/"): path=path[len(folder)+1:]
                emit("Arquivo:",path)
            if len(generated)>3: emit(".",f"Mais {len(generated)-3} nos relatórios.")
        elif generated is not None: emit("Gerados:",generated)
    if not any(f in data for f in ("operacao","detalhe","arquivo","data","gerados")): emit("Resumo:","Este relatório não registra detalhes da operação.")
PYREPORT
  )
}
report_open_menu(){
  local base="$1" title="${2:-RELATÓRIOS}" choice message="" input_frame=attached index unavailable=0 menu_line="" compact_menu="" unavailable_list=""
  local -a formats=(JSON CSV HTML TXT) feedback=(); local -a files=("$base.json" "$base.csv" "$base.html" "$base.txt")
  for index in "${!formats[@]}"; do compact_menu+="${PANEL_NUMBER}$((index+1))${RESET}${PANEL_MENU_TEXT}${formats[index]}${RESET} "; menu_line+="${PANEL_NUMBER}[$((index+1))]${RESET} ${PANEL_MENU_TEXT}${formats[index]}"; if [ ! -f "${files[index]}" ] || [ ! -r "${files[index]}" ]; then menu_line+="${RED}*${RESET}"; unavailable=1; unavailable_list+=" ${formats[index]}"; fi; menu_line+="${RESET}  ${DIM}│${RESET}  "; done
  menu_line+="${PANEL_NUMBER}[5]${RESET} ${PANEL_MENU_TEXT}Voltar${RESET}  ${DIM}│${RESET}  ${PANEL_NUMBER}[0]${RESET} ${PANEL_MENU_TEXT}Sair${RESET}"
  printf '\n'; panel_header "$title" "$YEL"; report_panel_fields "${files[0]}"; panel_divider; draw_center "${GRAD[3]}" "$PANEL_TITLE" "ABRIR RELATÓRIO"
  if [ "$(vislen "$menu_line")" -gt "$AVAIL" ]; then menu_line="${menu_line//  / }"; fi
  if [ "$(vislen "$menu_line")" -gt "$AVAIL" ]; then menu_line="$compact_menu${PANEL_NUMBER}5${RESET}${PANEL_MENU_TEXT}Voltar${RESET} ${PANEL_NUMBER}0${RESET}${PANEL_MENU_TEXT}Sair${RESET}"; if [ "$unavailable" -eq 1 ]; then draw_line "${GRAD[3]}" "$WHITE" "$menu_line"; draw_paragraph "Indisponíveis:$unavailable_list" "$DIM"; menu_line=""; unavailable=0; fi; fi
  if [ -n "$menu_line" ]; then draw_line "${GRAD[3]}" "$WHITE" "$menu_line"; fi
  if [ "$unavailable" -eq 1 ]; then draw_line "${GRAD[3]}" "$DIM" "* Arquivo indisponível"; fi
  panel_footer prompt
  while true; do
    if [ "${#feedback[@]}" -gt 0 ]; then report_open_feedback "${feedback[0]}" prompt "${feedback[@]:1}"; input_frame=attached; elif [ -n "$message" ]; then panel_simple --input "OPÇÃO INVÁLIDA" "$message"; input_frame=attached; fi
    choice=""; ask_same_line choice "Escolha: " normal "$input_frame" || return 0; input_frame=""; message=""; feedback=(); choice=${choice//[[:space:]]/}
    case "${choice,,}" in 1|json) index=0;; 2|csv) index=1;; 3|html) index=2;; 4|txt) index=3;; 5|voltar) return 0;; 0|sair) screen_header; panel_simple "SAINDO" "Obrigado por usar o PDF Easy!"; exit 0;; *) message="Opção inválida. Escolha de 1 a 5 ou 0."; continue;; esac
    open_report_file "${formats[index]}" "${files[index]}" feedback || true
  done
}

# ---- BACKUP / INSTALACAO / AMBIENTE ----
stem_of(){ local n; n=$(basename -- "$1"); n="${n%.*}"; printf '%s' "$n"|tr -c '[:alnum:]._-' '_'; }
automatic_output_base(){ local directory="$1" prefix="$2" root name existing suffix=1; root="$prefix-$(date '+%Y%m%d-%H%M%S')"; name="$root"; while true; do for existing in "$directory/$name".* "$directory/$name"-*; do if [ -e "$existing" ] || [ -L "$existing" ]; then break; fi; done; if [ ! -e "$existing" ] && [ ! -L "$existing" ]; then printf '%s' "$name"; return; fi; suffix=$((suffix+1)); printf -v name '%s-r%02d' "$root" "$suffix"; done; }
prepare_output_dir(){ if ! persistent_path "$1"; then report_error "Escolha uma pasta de saida fora de /tmp: $1"; return 1; fi; if ! mkdir -p -- "$1"; then report_error "Falha ao criar pasta: $1"; return 1; fi; }
check_pdf_output(){ if ! persistent_path "$1"; then LAST_DETAIL="O arquivo de saída deve ficar fora de /tmp: $1"; report_error "$LAST_DETAIL"; return 1; fi; if [ -e "$1" ] || [ -L "$1" ]; then LAST_DETAIL="O arquivo de saída já existe: $1"; report_error "$LAST_DETAIL"; return 1; fi; }
publish_pdf(){ persistent_path "$2" || return 1; "$PYBIN" - "$1" "$2" <<'PYPUBLISH' >>"$LOG_FILE" 2>&1
import os, shutil, sys
source,target=sys.argv[1:]; created=False
try:
    with open(source,"rb") as original, open(target,"xb") as output: created=True; shutil.copyfileobj(original,output)
except OSError as error:
    if created: os.unlink(target)
    sys.exit(f"Falha ao publicar o PDF: {error}")
PYPUBLISH
}
backup_original(){ local f="$1" name dst; name=$(stem_of "$f"); name=$(automatic_output_base "$BACKUP_DIR" "backup-${name:0:16}"); dst="$BACKUP_DIR/$name.pdf"; mkdir -p -- "$BACKUP_DIR" || return 1; publish_pdf "$f" "$dst" || return 1; LAST_BACKUP="$dst"; log_info "Backup: $dst"; }
install_py_mod(){ local mod="$1" pipname="$2" aptpkg="$3"; "$PYBIN" -c "import $mod" >/dev/null 2>&1 && return 0; if command -v pip3 >/dev/null 2>&1; then pip3 install --break-system-packages --user "$pipname" >>"$LOG_FILE" 2>&1 || pip3 install --user "$pipname" >>"$LOG_FILE" 2>&1 || true; fi; "$PYBIN" -c "import $mod" >/dev/null 2>&1 && return 0; return 1; }
word_writer(){ command -v libreoffice || command -v soffice; }
word_writer_ready(){ local writer stage profile rc=1; writer=$(word_writer) || return 1; stage=$(mktemp -d -- "$WORK_DIR/writer.XXXXXXXX") || return 1; profile=$("$PYBIN" -c 'from pathlib import Path; import sys; print(Path(sys.argv[1]).resolve().as_uri())' "$stage/profile"); if [ -n "$profile" ] && printf '%s\n' 'PDF Easy' > "$stage/teste.txt" && timeout 20 "$writer" "-env:UserInstallation=$profile" --headless --norestore --convert-to 'doc:MS Word 97' --outdir "$stage" "$stage/teste.txt" >>"$LOG_FILE" 2>&1 && [ -s "$stage/teste.doc" ]; then rc=0; fi; rm -rf -- "$stage"; return "$rc"; }
setup_environment(){
  local total_steps=6 os_id="desconhecido" os_name="Linux" pm="nenhum"
  progress_live 1 $total_steps "Etapa 1/6 - Detectando sistema..."; if [ -f /etc/os-release ]; then . /etc/os-release; os_id="${ID:-linux}"; os_name="${PRETTY_NAME:-$os_id}"; fi; log_info "Sistema: $os_name ($os_id)"
  progress_live 2 $total_steps "Etapa 2/6 - Detectando gerenciador..."; if command -v apt-get >/dev/null 2>&1; then pm="apt-get"; elif command -v dnf >/dev/null 2>&1; then pm="dnf"; elif command -v yum >/dev/null 2>&1; then pm="yum"; elif command -v pacman >/dev/null 2>&1; then pm="pacman"; elif command -v zypper >/dev/null 2>&1; then pm="zypper"; elif command -v apk >/dev/null 2>&1; then pm="apk"; elif command -v brew >/dev/null 2>&1; then pm="brew"; fi; log_info "Gerenciador: $pm"
  progress_live 3 $total_steps "Etapa 3/6 - Verificando ferramentas..."; local found_bin=() missing_bin=() WORD_MISSING=()
  for tt in pdfseparate pdfunite pdfinfo pdftotext pdfimages pdftoppm gs convert qpdf python3 pip3; do if command -v "$tt" >/dev/null 2>&1; then found_bin+=("$tt"); else missing_bin+=("$tt"); fi; done
  for mod in fitz reportlab PIL; do "$PYBIN" -c "import $mod" >/dev/null 2>&1 || missing_bin+=("python:$mod"); done
  if word_writer >/dev/null 2>&1; then found_bin+=("LibreOffice"); else missing_bin+=("LibreOffice-Writer"); fi
  if command -v tesseract >/dev/null 2>&1; then found_bin+=(tesseract); else missing_bin+=(tesseract); fi
  log_info "Encontradas: ${found_bin[*]} | Faltam: ${missing_bin[*]:-nenhum}"
  progress_live 4 $total_steps "Etapa 4/6 - Instalando o que falta (sem repetir existente)..."
  # Instalacao idempotente: so tenta o que falta; cada bloco verifica command -v antes de instalar
  if [ "${#missing_bin[@]}" -gt 0 ] && [ "$pm" != "nenhum" ]; then
    for m in "${missing_bin[@]}"; do case "$m" in
      pdfseparate|pdfunite|pdfinfo|pdftotext|pdfimages|pdftoppm) case "$pm" in apt-get) command -v pdfseparate >/dev/null 2>&1 || { sudo -n true 2>/dev/null && sudo apt-get install -y poppler-utils >>"$LOG_FILE" 2>&1 || apt-get install -y poppler-utils >>"$LOG_FILE" 2>&1 || true; };; dnf|yum) sudo "$pm" install -y poppler-utils >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm poppler >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y poppler-tools >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add poppler >>"$LOG_FILE" 2>&1 || true;; brew) brew install poppler >>"$LOG_FILE" 2>&1 || true;; esac;;
      gs) case "$pm" in apt-get) sudo apt-get install -y ghostscript >>"$LOG_FILE" 2>&1 || apt-get install -y ghostscript >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y ghostscript >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm ghostscript >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y ghostscript >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add ghostscript >>"$LOG_FILE" 2>&1 || true;; brew) brew install ghostscript >>"$LOG_FILE" 2>&1 || true;; esac;;
      convert) case "$pm" in apt-get) sudo apt-get install -y imagemagick >>"$LOG_FILE" 2>&1 || apt-get install -y imagemagick >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y ImageMagick >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm imagemagick >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y ImageMagick >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add imagemagick >>"$LOG_FILE" 2>&1 || true;; brew) brew install imagemagick >>"$LOG_FILE" 2>&1 || true;; esac;;
      qpdf) case "$pm" in apt-get) sudo apt-get install -y qpdf >>"$LOG_FILE" 2>&1 || apt-get install -y qpdf >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y qpdf >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm qpdf >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y qpdf >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add qpdf >>"$LOG_FILE" 2>&1 || true;; brew) brew install qpdf >>"$LOG_FILE" 2>&1 || true;; esac;;
      python3|pip3) case "$pm" in apt-get) sudo apt-get install -y python3 python3-pip >>"$LOG_FILE" 2>&1 || apt-get install -y python3 python3-pip >>"$LOG_FILE" 2>&1 || true;; *) true;; esac;;
    esac; done
  fi
  progress_live 5 $total_steps "Etapa 5/6 - Verificando modulos Python..."; install_py_mod fitz PyMuPDF python3-fitz || true; install_py_mod reportlab reportlab python3-reportlab || true; install_py_mod PIL Pillow python3-pil || true
  progress_live 6 $total_steps "Etapa 6/6 - Pronto! Abrindo a tela principal..."
  local still_missing=(); for tt in pdfseparate pdfunite pdfinfo pdftotext pdfimages pdftoppm gs convert qpdf python3 pip3; do command -v "$tt" >/dev/null 2>&1 || still_missing+=("$tt"); done; for mod in fitz reportlab PIL; do "$PYBIN" -c "import $mod" >/dev/null 2>&1 || still_missing+=("python:$mod"); done; still_missing+=("${WORD_MISSING[@]}"); MISSING_AFTER="${still_missing[*]:-nenhum}"
  if [ "${MISSING_AFTER:-nenhum}" != "nenhum" ]; then log_warn "Preparacao com pendencia (so no log): $MISSING_AFTER"; fi
  log_info "Preparacao completa: $os_name | PM: $pm | Pendencias: ${MISSING_AFTER:-nenhum}"
  LAST_OP="Preparacao inicial"; LAST_DETAIL="Sistema: ${os_name:-?} | Gerenciador: ${pm:-?} | Encontradas: ${found_bin[*]:-nenhum} | Faltam: ${missing_bin[*]:-nenhum} | Pendencias: ${MISSING_AFTER:-nenhum} | Destino padrao: $DESKTOP_DIR/PASTA-MENU<N>/DATA"
  PDF_FILE="-"; TOTAL=0; FIRST_PAGE=0; LAST_PAGE=0; CUR_OUT_DIR="$DESKTOP_DIR"; ACTIONS+=("Preparacao inicial concluida"); write_reports || true
}
# ---- PDF BASE / ESCOLHA ----
validate_pdf(){ local input="$1"; if [ -z "$input" ]; then log_error "Caminho vazio."; LAST_DETAIL="ERRO: Caminho vazio."; return 1; fi; if [ ! -f "$input" ]; then log_error "Arquivo nao encontrado: $input"; LAST_DETAIL="ERRO: Arquivo nao encontrado: $input"; return 1; fi; if [ ! -r "$input" ]; then log_error "Sem leitura: $input"; LAST_DETAIL="ERRO: Sem leitura: $input"; return 1; fi; local magic; magic=$(head -c 5 -- "$input" 2>/dev/null|tr -d '\000'||true); if [ "$magic" != "%PDF-" ]; then log_error "Assinatura PDF invalida: $input"; LAST_DETAIL="ERRO: Assinatura PDF invalida: $input"; return 1; fi; local info; info=$(pdfinfo "$input" 2>&1 || true); if [ -z "$info" ]; then info=$("$PYBIN" -c "import sys; import fitz; d=fitz.open(sys.argv[1]); print('Encrypted: yes' if d.is_encrypted else 'Encrypted: no'); print(f'Pages: {d.page_count}')" "$input" 2>&1 || true); fi; local is_enc=0; if printf '%s' "$info" | grep -qi "incorrect password"; then is_enc=1; fi; if printf '%s' "$info" | grep -qi "^Encrypted:.*yes"; then is_enc=1; fi; if [ "$is_enc" -eq 0 ] && printf '%s' "$info" | grep -qi "damaged\|corrupt"; then log_error "PDF corrompido: $input"; LAST_DETAIL="ERRO: PDF corrompido: $input"; return 1; fi; if [ "$is_enc" -eq 1 ]; then LAST_DETAIL="ERRO: PDF com senha. Use a opcao 20 para criar um PDF com senha, ou use um PDF sem senha nas opcoes 1 a 19."; log_error "$LAST_DETAIL"; return 1; else PDF_PASS=""; PDF_ARGS=""; fi; PDF_REAL="$(realpath -- "$input" 2>/dev/null||readlink -f -- "$input"||printf '%s' "$input")"; PDF_FILE="$PDF_REAL"; return 0; }
get_pages(){ local n; n=$(pdfinfo $PDF_ARGS "$1" 2>/dev/null|awk '/^Pages:/{print $2;exit}'); if is_uint "$n" && [ "$n" -gt 0 ]; then printf '%s' "$n"; return 0; fi; n=$("$PYBIN" -c "import sys; import fitz; d=fitz.open(sys.argv[1]); print(d.page_count)" "$1" 2>/dev/null || echo 0); if is_uint "$n"; then printf '%s' "$n"; else printf '0'; fi; }
prep_pdf(){ validate_pdf "$1" || return 1; TOTAL=$(get_pages "$PDF_FILE"); if [ "$TOTAL" -lt 1 ]; then report_error "Nao foi possivel ler paginas."; return 1; fi; FIRST_PAGE=1; LAST_PAGE="$TOTAL"; return 0; }
list_local_dirs(){ local _seen=""; local _d; for _d in "$PWD" "$OUT_BASE" "$BASE_DIR" "$HOME" "$HOME/pdf-easy" "$HOME/Documentos" "$HOME/Downloads" "$DESKTOP_DIR" /tmp; do [ -d "$_d" ] || continue; case " $_seen " in *" $_d "*) continue;; esac; _seen="$_seen $_d"; printf '%s\n' "$_d"; done; for _d in "$PWD"/*; do [ -d "$_d" ] && printf '%s\n' "$_d"; done | sort -u | head -n 30; }
choose_pdf_file(){
  local __out="$1" __label="${2:-PDF}" __pref="${3:-${PREF_DIR:-}}"; local _defdir="$PWD"; if [ -n "$__pref" ] && [ -d "$__pref" ]; then _defdir="$__pref"; fi
  local _dirs=(); while IFS= read -r _d; do [ -n "$_d" ] && _dirs+=("$_d"); done < <(list_local_dirs); local _folder=""
  while true; do
    local _drows=("Pasta atual: $_defdir" "---" "## PASTAS DISPONIVEIS"); local _di=1 _dd; for _dd in "${_dirs[@]}"; do local _ddsp="$_dd"; if [ "${#_ddsp}" -gt $((AVAIL-12)) ]; then _ddsp="...${_dd: -$((AVAIL-15))}"; fi; _drows+=("[$_di] $_ddsp"); _di=$((_di+1)); done
    _drows+=("---" "## COMO ESCOLHER" "Numero: digite o NUMERO DA LISTA ou a pasta completa" "ENTER: usa a pasta atual" "Cancelar: digite 0 para VOLTAR"); panel_simple --input "PASTA - $__label" "${_drows[@]}"
    local _fin=""; ask_same_line _fin "Pasta (ENTER = atual, 0 = cancelar): " normal attached || return 1; _fin=$(clean_path "$_fin"); if [ "$_fin" = "0" ]; then return 1; fi; _folder="$_defdir"
    if [ -n "$_fin" ]; then if is_uint "$_fin" && [ "$_fin" -ge 1 ] 2>/dev/null && [ "$_fin" -le "${#_dirs[@]}" ] 2>/dev/null; then _folder="${_dirs[$((10#$_fin - 1))]}"; else _folder="$_fin"; fi; fi
    if ! _folder=$(cd -P -- "$_folder" 2>/dev/null && printf '%s' "$PWD"); then panel_simple "PASTA INVALIDA" "Nao foi possivel acessar esta pasta." "Escolha outra pasta."; continue; fi
    local _files=(); mapfile -d '' -t _files < <(find "$_folder" -maxdepth 1 -xtype f -iname '*.pdf' -print0 2>/dev/null | LC_ALL="$UTF8_LOCALE" sort -z)
    if [ "${#_files[@]}" -eq 0 ]; then panel_simple "SEM PDFs - $__label" "Nenhum PDF em: $_folder" "Escolha outra pasta da lista."; continue; fi
    printf '\n'; panel_header "ARQUIVOS PDF - $__label" "$YEL"; draw_field "PASTA" "$_folder"; draw_line "${GRAD[3]}" "$WHITE" "${#_files[@]} arquivos encontrados. NUMERO DA LISTA, NAO E O NUMERO DO MENU"; panel_divider
    local _i=1 _f; for _f in "${_files[@]}"; do draw_line "${GRAD[3]}" "$WHITE" "[$_i] $(basename "$_f")"; _i=$((_i+1)); done; panel_footer prompt
    local _inp="" _selected input_frame=attached
    while true; do ask_same_line _inp "Numero DA LISTA ou nome / caminho .pdf: " normal "$input_frame" || return 1; input_frame=""; _inp=$(clean_path "$_inp"); if is_uint "$_inp" && [ "$_inp" -ge 1 ] 2>/dev/null && [ "$_inp" -le "${#_files[@]}" ] 2>/dev/null; then _selected="${_files[$((10#$_inp - 1))]}"; printf -v "$__out" '%s' "$_selected"; return 0; fi; if [ -z "$_inp" ]; then return 1; fi; if [ -f "$_inp" ]; then printf -v "$__out" '%s' "$_inp"; return 0; fi; if [ -f "$_folder/$_inp" ]; then printf -v "$__out" '%s' "$_folder/$_inp"; return 0; fi; panel_simple "NUMERO INVALIDO" "Digite um numero de 1 a ${#_files[@]}."; done
  done
}
# ---- DESTINO PADRAO (explicito, fixo por menu) ----
show_destino_padrao(){
  local menu="$1" stamp="$2"; local dir; dir=$(menu_out_dir "$menu" "$stamp")
  panel_simple --input "DESTINO PADRAO  •  MENU $menu" "Destino fixo deste menu: $DESKTOP_DIR" "Pasta do menu: PASTA-MENU$menu" "Pasta desta execucao (DATA): $stamp" "Pasta completa: $dir" "Os novos arquivos vao para esta pasta. Nenhuma pasta existente sera apagada." "ENTER: usar este destino padrao" "0: VOLTAR"
}
choose_dir(){
  # Compat: agora sempre retorna o destino padrao do menu corrente, salvo escolha explicita
  local __out="$1"; local stamp; stamp="$(date '+%Y-%m-%d-%H%M%S')"; local def; def=$(menu_out_dir "${CURRENT_MENU:-0}" "$stamp")
  show_destino_padrao "${CURRENT_MENU:-0}" "$stamp"
  local _inp=""; ask_same_line _inp "ENTER = destino padrao | 0 = voltar | pasta completa = outro destino: " normal attached || return 1; _inp=$(clean_path "$_inp")
  if [ "$_inp" = "0" ]; then return 1; fi; if [ -z "$_inp" ]; then printf -v "$__out" '%s' "$def"; return 0; fi; printf -v "$__out" '%s' "$_inp"; return 0
}
ask_out_name(){ local _label="${1:-Nome do arquivo de saida}"; OUT_NAME=""; local _n=""; ask_same_line _n "$_label (ENTER = automatico): " || return 1; _n=$(clean_path "$_n"); _n="${_n%.pdf}"; _n="${_n%.PDF}"; if [[ "$_n" == */* ]]; then report_error "Digite somente o nome do novo arquivo, sem o caminho da pasta."; return 1; fi; if [ -n "$_n" ]; then OUT_NAME="$_n"; fi; }
OUT_NAME=""
ask_pdf(){ local inp=""; choose_pdf_file inp "PDF" || return 1; prep_pdf "$(clean_path "$inp")"; }
ask_range(){ local a="" b=""; ask a "Pagina inicial X, numero DA PAGINA (1 a $TOTAL): " || return 1; ask b "Pagina final Y, numero DA PAGINA (1 a $TOTAL): " || return 1; if ! is_uint "$a" || ! is_uint "$b"; then report_error "Pagina invalida."; return 1; fi; FIRST_PAGE=$((10#$a)); LAST_PAGE=$((10#$b)); if [ "$FIRST_PAGE" -lt 1 ] || [ "$LAST_PAGE" -gt "$TOTAL" ] || [ "$FIRST_PAGE" -gt "$LAST_PAGE" ]; then report_error "Intervalo invalido. Total=$TOTAL"; return 1; fi; }
ask_single(){ local a=""; ask a "Pagina X, numero DA PAGINA (1 a $TOTAL): " || return 1; if ! is_uint "$a"; then report_error "Pagina invalida."; return 1; fi; FIRST_PAGE=$((10#$a)); LAST_PAGE=$FIRST_PAGE; if [ "$FIRST_PAGE" -lt 1 ] || [ "$FIRST_PAGE" -gt "$TOTAL" ]; then report_error "Pagina fora do total."; return 1; fi; }
ask_out_dir(){
  local _label="${1:-Nome do arquivo de saida}"; local d=""; choose_dir d || return 1; d=$(clean_path "$d"); if [ -z "$d" ]; then d=$(menu_out_dir "${CURRENT_MENU:-0}" "$(date '+%Y-%m-%d-%H%M%S')"); fi
  # Nunca apaga pasta existente: mkdir -p preserva conteudo
  prepare_output_dir "$d" || return 1; CUR_OUT_DIR="$d"; ask_out_name "$_label"
}
ask_pdf_destination(){
  local destination="" filename="" input_frame="${1:-}" extension="${2:-PDF}"; local stamp; stamp="$(date '+%Y-%m-%d-%H%M%S')"; local def; def=$(menu_out_dir "${CURRENT_MENU:-0}" "$stamp")
  show_destino_padrao "${CURRENT_MENU:-0}" "$stamp"
  ask_same_line destination "ENTER = destino padrao | pasta completa = outro destino: " normal "$input_frame" || return 1; destination=$(clean_path "$destination"); [ "$destination" = "0" ] && return 1; [ -z "$destination" ] && destination="$def"
  while true; do if [ "$extension" = DOC ]; then ask_same_line filename "Nome do novo arquivo .doc: " || return 1; else ask_same_line filename "Nome do novo arquivo PDF: " || return 1; fi; filename=$(clean_path "$filename"); [ "$filename" = "0" ] && return 1; if [[ "${filename,,}" == *."${extension,,}" ]]; then filename=${filename%.*}; fi; case "$filename" in ''|.|..|*/*) panel_simple "NOME INVALIDO" "Digite somente o nome do arquivo.";; *) break;; esac; done
  prepare_output_dir "$destination" || return 1; CUR_OUT_DIR="$destination"; OUT_NAME="$filename"
}

# ---- RELATORIOS: gravacao sincronizada (mesma base para JSON/CSV/HTML/TXT) ----
write_reports(){
  local result_code="${1:-0}" base item; REPORT_SEQ=$(( ${REPORT_SEQ:-0} + 1 )); LAST_JSON=""; LAST_HTML=""; LAST_CSV=""; LAST_TXT=""
  if ! base=$("$PYBIN" - "$REPORT_DIR" "$SESSION_ID" "$REPORT_SEQ" "$PROG" "$PROG_VERSION" "$AUTHOR" "$LAST_OP" "$LAST_DETAIL" "$PDF_FILE" "$CUR_OUT_DIR" "$TOTAL" "$FIRST_PAGE" "$LAST_PAGE" "$WARNINGS" "$ERRORS" "$result_code" "${REPORT_STARTED_AT:-$START_TS}" "${OP_LOG_START:-0}" "$LOG_FILE" "${#GENERATED_FILES[@]}" "${#ACTIONS[@]}" 2>>"$LOG_FILE" 3< <(for item in "${GENERATED_FILES[@]}" "${ACTIONS[@]}"; do printf '%s\0' "$item"; done) <<'PYWRITE'
import csv, errno, json, os, re, shutil, sys, time, unicodedata
from datetime import datetime
from html import escape
from pathlib import Path
from tempfile import TemporaryDirectory
(directory, session, sequence, program, version, author, operation, detail, source, destination, total, first, last, warnings, errors, result_code, started, log_start, log_path, generated_count, action_count) = sys.argv[1:]
total, first, last, warnings, errors, result_code = map(int, (total, first, last, warnings, errors, result_code)); generated_count, action_count = int(generated_count), int(action_count)
with os.fdopen(3, "rb") as stream: items=[os.fsdecode(x) for x in stream.read().split(b"\0")]
generated=items[:generated_count]; actions=items[generated_count:generated_count+action_count]
def slug(v):
    plain=unicodedata.normalize("NFKD", v.casefold()).encode("ascii","ignore").decode(); words=re.findall(r"[a-z0-9]+", plain); prefix="-".join(words[:3]); return prefix[:20].rstrip("-")
now=datetime.now().astimezone(); timestamp=now.strftime("%Y-%m-%d %H:%M:%S"); prefix=f"report-{slug(operation) or 'execucao'}-{now:%Y%m%d-%H%M%S}"; index=int(sequence)
while True:
    identifier=f"{prefix}-{index:03d}"
    if not any(os.path.lexists(Path(directory)/f"{identifier}.{ext}") for ext in ("txt","html","csv","json")): break
    index+=1
status="Concluída"; status_class="good"
if result_code: status, status_class="Não concluída","failed"
elif errors or warnings: status, status_class="Concluída com ocorrências","warn"
log=[]
if os.path.isfile(log_path):
    with open(log_path, encoding="utf-8", errors="replace") as stream: log=[line.rstrip("\n") for i,line in enumerate(stream) if i>=int(log_start)]
if not detail and result_code: detail=next((line.split(" | ",2)[-1] for line in reversed(log) if re.search(r"\|\s*ERROR\s*\|", line)), "")
record={"programa":program,"versao":version,"autor":author,"licenca":"MIT","sessao":session,"data":timestamp,"duracao_seg":max(0,int(time.time())-int(started)),"relatorio":identifier,"operacao":operation,"estado":status,"codigo_saida":result_code,"detalhe":detail,"arquivo":source,"total_paginas":total,"inicio":first,"fim":last,"pasta_saida":destination,"alertas":warnings,"erros":errors,"gerados":generated,"acoes":actions,"log":log}
summary=[("Operação",operation),("Estado",status),("Data",timestamp),("Duração",f"{record['duracao_seg']} s")]
if detail: summary.append(("Detalhe",detail))
if source and source!="-": summary.append(("Arquivo de origem",source))
if first>0 and last>=first: summary.append(("Páginas selecionadas",str(first) if first==last else f"{first} a {last}"))
if total>0: summary.append(("Total de páginas",total))
if destination: summary.append(("Pasta de saída",destination))
def render_text():
    lines=[f"{program} {version} | Relatório de execução","","RESUMO"]; lines.extend(f"{label}: {value}" for label,value in summary); lines.extend([f"Alertas: {warnings} | Erros: {errors}","",f"ARQUIVOS GERADOS ({len(generated)})"]); lines.extend(f"- {path}" for path in generated)
    if not generated: lines.append("Nenhum arquivo gerado.")
    if actions: lines.extend(["","AÇÕES",*(f"- {a}" for a in actions)])
    if log: lines.extend(["","REGISTRO TÉCNICO",*log])
    lines.extend(["",f"Relatório: {identifier}",f"Sessão: {session} | {author} | Licença MIT"]); return "\n".join(lines)+"\n"
def render_csv(stream):
    w=csv.writer(stream); w.writerow(("secao","campo","valor"))
    def row(sec,field,value):
        value=str(value)
        if value.lstrip().startswith(("=","+","-","@")): value=chr(39)+value
        w.writerow((sec,field,value))
    for field,value in record.items():
        if not isinstance(value,list): row("execucao",field,value)
    for field,values in (("arquivos_gerados",generated),("acoes",actions),("log",log)):
        for i,value in enumerate(values,1): row(field,i,value)
def render_html():
    fields="".join(f"<tr><th>{escape(label)}</th><td>{escape(str(value))}</td></tr>" for label,value in summary)
    files="".join(f"<li><code>{escape(path)}</code></li>" for path in generated); files=f"<ol>{files}</ol>" if files else "<p>Nenhum arquivo gerado nesta execucao.</p>"
    action_items="".join(f"<li>{escape(a)}</li>" for a in actions); action_section=f"<section class=\"panel\"><h2>Acoes registradas</h2><ul>{action_items}</ul></section>" if actions else ""
    tech=escape("\n".join(log)); log_section=f"<section class=\"panel\"><h2>Registro tecnico</h2><p>{len(log)} linhas</p><pre>{tech}</pre></section>" if log else ""
    links="".join(f'<a href="{escape(identifier)}.{e}"{c}>{e.upper()}</a>' for e,c in (("json",""),("csv",""),("html",' aria-current="page"'),("txt","")))
    return """<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Relatorio de execucao | PDF Easy</title><style>body{font-family:Arial,Helvetica,sans-serif;background:#0f1115;color:#e6e6e6;margin:0;padding:24px}main{max-width:1200px;margin:0 auto;background:#1a1d24;border:1px solid #333;border-radius:8px;overflow:hidden}header{background:#11141a;color:#fff;text-align:center;padding:24px 16px}header h1{margin:0;font-size:28px}header p{margin:6px 0 0;color:#cfcfcf}section.panel{margin:20px;padding:16px;border:1px solid #333;border-radius:6px;background:#20242e}h2{text-align:center;color:#fff}table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:8px;border-bottom:1px solid #333;vertical-align:top}th{width:220px;background:#262a35;color:#fff}td code{color:#ffd76a}a{color:#7cc4ff}pre{white-space:pre-wrap;word-break:break-word;background:#0b0d11;color:#f5f5f5;padding:12px;border-radius:6px;overflow:auto}footer{text-align:center;padding:16px;border-top:1px solid #333;color:#cfcfcf}footer a{margin:0 8px;color:#7cc4ff}</style></head><body><main>"""+f"""<header><h1>{escape(program)}</h1><p>PDF Easy {escape(version)} &middot; Autor: Everaldo Costa Silva &middot; Licenca MIT</p><p>{escape(operation)}</p></header><section class="panel"><h2>Resumo da execucao</h2><p><strong>Estado:</strong> {escape(status)} &middot; <strong>Data:</strong> {escape(timestamp)}</p><table>{fields}</table></section><section class="panel"><h2>Arquivos gerados</h2>{files}</section>{action_section}{log_section}<footer><p>Relatorios: {links}</p><p>PDF Easy &middot; Everaldo Costa Silva &middot; Licenca MIT</p></footer></main></body></html>"""
root=Path(directory); published=[]
try:
    with TemporaryDirectory(prefix=".relatorio-", dir=root) as temporary:
        stage=Path(temporary); (stage/"txt").write_text(render_text(),encoding="utf-8",errors="replace"); (stage/"html").write_text(render_html(),encoding="utf-8",errors="replace")
        with (stage/"csv").open("w",encoding="utf-8",errors="replace",newline="") as stream: render_csv(stream)
        (stage/"json").write_text(json.dumps(record,ensure_ascii=False,indent=2)+"\n",encoding="utf-8",errors="backslashreplace")
        for ext in ("txt","html","csv","json"):
            target=root/f"{identifier}.{ext}"; staged=stage/ext
            try: os.link(staged,target)
            except OSError as error:
                if error.errno not in (errno.EOPNOTSUPP,errno.EPERM,errno.ENOSYS): raise
                with target.open("xb") as output, staged.open("rb") as original: published.append(target); shutil.copyfileobj(original,output)
            else: published.append(target)
except OSError as error:
    for t in reversed(published): t.unlink()
    sys.exit(f"Falha ao gravar o relatório: {error}")
print(root/identifier)
PYWRITE
  ); then log_error "Nao foi possivel gravar os relatorios de $LAST_OP."; return 1; fi
  LAST_JSON="$base.json"; LAST_HTML="$base.html"; LAST_CSV="$base.csv"; LAST_TXT="$base.txt"; log_info "Relatorios: $base.{json,html,csv,txt}"
}
run_op(){
  GENERATED_FILES=(); ACTIONS=(); WARNINGS=0; ERRORS=0; LAST_OP="$1"; LAST_DETAIL=""; shift; PDF_FILE=""; PDF_REAL=""; TOTAL=0; FIRST_PAGE=0; LAST_PAGE=0; CUR_OUT_DIR=""
  local REPORT_STARTED_AT OP_LOG_START rc=0; REPORT_STARTED_AT=$(date +%s); OP_LOG_START=$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0); screen_header; "$@" 2>>"$LOG_FILE" || rc=$?
  if write_reports "$rc"; then report_open_menu "${LAST_JSON%.json}" "RESULTADO  •  RELATORIOS"; else panel_simple "RESULTADO" "Operacao: $LAST_OP" "${LAST_DETAIL:-Confira o registro da execucao.}" "Arquivos gerados: ${#GENERATED_FILES[@]}" "Nao foi possivel gravar os relatorios."; local choice=""; ask_same_line choice "5 VOLTAR - 0 SAIR: " || return "$rc"; if [ "$choice" = 0 ]; then screen_header; panel_simple "SAINDO" "Obrigado por usar o PDF Easy!"; exit 0; fi; fi; return "$rc"
}
# ---- LER RELATORIOS: le da pasta DESTINO (REPORT_DIR) + sincronizado com write_reports ----
op18_ler_relatorios(){
  screen_header; local -a files=() rows=(); local f
  # Mesma fonte unica dos menus 22/23: list_report_bases() -> REPORT_DIR, report-*.json, mais recentes primeiro, SEM limite.
  mapfile -t files < <(list_report_bases)
  if [ "${#files[@]}" -eq 0 ]; then panel_simple "SEM RELATORIOS" "Nenhum relatorio criado ainda." "Execute uma opcao que gere relatorios."; local _pause=""; ask_same_line _pause "Pressione ENTER para voltar: " || true; return 0; fi
  mapfile -t rows < <("$PYBIN" - "${files[@]/%/.json}" <<'PYLIST'
import json
from pathlib import Path
import sys, unicodedata
def readable(v): return " ".join("".join(" " if unicodedata.category(c).startswith("C") else c for c in str(v)).split())
for i,fn in enumerate(sys.argv[1:],1):
    p=Path(fn)
    try:
        with p.open(encoding="utf-8-sig") as s: m=json.load(s)
    except (OSError,ValueError): m={}
    if not isinstance(m,dict): m={}
    ts=readable(m.get("data") or ""); op=readable(m.get("operacao") or p.stem); st=readable(m.get("estado") or "")
    print(f"LISTA {i} - {ts+'  •  ' if ts else ''}{op}" + (f"  •  {st}" if st else ""))
PYLIST
)
  panel_simple --input "RELATORIOS DISPONIVEIS (mais recentes primeiro)" "Pasta: $REPORT_DIR" "Total de relatorios: ${#files[@]}" "${rows[@]}"
  local sel=""; ask_same_line sel "Numero DA LISTA do relatorio (0 = voltar, NAO e numero do menu): " normal attached || return 0
  if ! is_uint "$sel" || ! [ "$sel" -ge 1 ] 2>/dev/null || ! [ "$sel" -le "${#files[@]}" ] 2>/dev/null; then return 0; fi
  report_open_menu "${files[$((10#$sel-1))]%.json}" "18 - LER RELATORIOS  •  ABRIR FORMATOS"
}
# ---- DELETAR RELATORIOS (23) / DELETAR TODOS (24) ----
list_report_bases(){
  # Emite bases sem extensao, ordenadas por data desc, a partir do REPORT_DIR (fonte unica)
  find "$REPORT_DIR" -maxdepth 1 -type f -name 'report-*.json' -printf '%T@ %p\n' 2>/dev/null | sort -nr | sed -E 's/^[^ ]+ //' | sed -E 's/\.json$//'
}
show_report_tree(){
  local base="$1"; local -a exts=(json csv html txt); local f
  panel_header "RELATORIO SELECIONADO" "$YEL"; draw_field "Base" "$(basename -- "$base")"; draw_field "Pasta" "$REPORT_DIR"
  for e in "${exts[@]}"; do f="$base.$e"; if [ -f "$f" ]; then draw_field "Arquivo $e" "$(basename -- "$f") - $(stat -c%s -- "$f" 2>/dev/null || echo 0) bytes"; else draw_field "Arquivo $e" "ausente"; fi; done; panel_footer
}
delete_one_report(){
  local -a bases=(); while IFS= read -r b; do [ -n "$b" ] && bases+=("$b"); done < <(list_report_bases)
  if [ "${#bases[@]}" -eq 0 ]; then panel_simple "SEM RELATORIOS" "Nenhum relatorio para deletar." "Pasta: $REPORT_DIR"; local _p=""; ask_same_line _p "ENTER para voltar: " || true; return 0; fi
  local -a rows=("Pasta: $REPORT_DIR" "---" "## RELATORIOS (mais recentes primeiro)"); local i=1 b; for b in "${bases[@]}"; do rows+=("LISTA $i - $(basename -- "$b")"); i=$((i+1)); done
  panel_simple --input "DELETAR RELATORIO  •  ESCOLHA UM" "${rows[@]}"
  local sel=""; ask_same_line sel "Numero DA LISTA (0 = voltar): " normal attached || return 0
  if ! is_uint "$sel" || [ "$sel" -lt 1 ] 2>/dev/null || [ "$sel" -gt "${#bases[@]}" ] 2>/dev/null; then return 0; fi
  local base="${bases[$((10#$sel-1))]}"; show_report_tree "$base"
  panel_simple --input "CONFIRMAR EXCLUSAO" "Relatorio: $(basename -- "$base")" "Serao apagados: .json .csv .html .txt deste relatorio." "Esta acao nao apaga os PDFs gerados." "ENTER = CONFIRMAR | 0 = CANCELAR"
  local conf=""; ask_same_line conf "Confirmar? ENTER = SIM, 0 = CANCELAR: " normal attached || return 0
  if [ "$conf" = "0" ] || [ "$conf" = "n" ] || [ "$conf" = "N" ]; then LAST_DETAIL="Exclusao de relatorio cancelada."; return 1; fi
  local ok=1 e; for e in json csv html txt; do if [ -e "$base.$e" ]; then rm -f -- "$base.$e" || ok=0; fi; done
  if [ "$ok" -eq 1 ]; then local _st; _st="$(date '+%Y-%m-%d-%H%M%S')"; local _sd; _sd=$(menu_out_dir 22 "$_st"); prepare_output_dir "$_sd" || return 1; CUR_OUT_DIR="$_sd"; printf 'PDF Easy %s - DELETAR RELATORIO\nData: %s\nRelatorio: %s\nPasta: %s\nPasta de resumo: %s\n' "$PROG_VERSION" "$(date '+%Y-%m-%d %H:%M:%S')" "$(basename -- "$base")" "$REPORT_DIR" "$_sd" > "$_sd/resumo-exclusao-$_st.txt"; GENERATED_FILES=("$_sd/resumo-exclusao-$_st.txt"); LAST_DETAIL="Relatorio deletado: $(basename -- "$base") (.json .csv .html .txt) em $REPORT_DIR | Resumo em $_sd"; register_action "Relatorio deletado: $(basename -- "$base"). Resumo: $_sd"; else LAST_DETAIL="Falha ao deletar relatorio: $(basename -- "$base")"; report_error "$LAST_DETAIL"; return 1; fi
}
delete_all_reports(){
  local count; count=$(list_report_bases | wc -l); count=$(trim "$count")
  panel_simple --input "DELETAR TODOS OS RELATORIOS" "Pasta: $REPORT_DIR" "Relatorios encontrados: $count" "Serao apagados: report-*.json .csv .html .txt" "PDFs preservados: PASTA-MENU (nao serao apagados)" "Resumo desta exclusao: PASTA-MENU23 / DATA" "ENTER = CONFIRMAR | 0 = CANCELAR"
  local conf=""; ask_same_line conf "Confirmar? ENTER = SIM, 0 = CANCELAR: " normal attached || return 0
  if [ "$conf" = "0" ] || [ "$conf" = "n" ] || [ "$conf" = "N" ]; then LAST_DETAIL="Exclusao de todos os relatorios cancelada."; return 1; fi
  local stamp; stamp="$(date '+%Y-%m-%d-%H%M%S')"; local sum_dir; sum_dir=$(menu_out_dir 23 "$stamp"); prepare_output_dir "$sum_dir" || return 1; CUR_OUT_DIR="$sum_dir"
  local -a _lista=(); while IFS= read -r base; do [ -n "$base" ] && _lista+=("$base"); done < <(list_report_bases)
  local base; local deleted=0; for base in "${_lista[@]}"; do local e; for e in json csv html txt; do [ -e "$base.$e" ] && { rm -f -- "$base.$e" && deleted=$((deleted+1)); }; done; done
  { printf 'PDF Easy %s - DELETAR TODOS OS RELATORIOS\nData: %s\nPasta: %s\nRelatorios encontrados: %s\nArquivos apagados: %s\nPasta de resumo: %s\nPDFs preservados: PASTA-MENU\n' "$PROG_VERSION" "$(date '+%Y-%m-%d %H:%M:%S')" "$REPORT_DIR" "$count" "$deleted" "$sum_dir"; printf 'Relatorios apagados:\n'; printf '%s\n' "${_lista[@]:-nenhum}"; } > "$sum_dir/resumo-exclusao-$stamp.txt"
  GENERATED_FILES=("$sum_dir/resumo-exclusao-$stamp.txt"); LAST_DETAIL="Todos os relatorios deletados: $count relatorios em $REPORT_DIR | Resumo em $sum_dir"; register_action "Todos os relatorios deletados ($count). Resumo: $sum_dir";
}
# ---- OPERACOES 1-22 (saida padrao PASTA-MENU<N>/DATA) ----
py_split(){ "$PYBIN" - "$PDF_FILE" "$1" "$2" "$CUR_OUT_DIR" "$3" "$4" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
src,first,last,outdir,base,mode=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5],sys.argv[6]
from pathlib import Path
out=Path(outdir); out.mkdir(parents=True,exist_ok=True)
with fitz.open(src) as d:
    pages=list(range(first-1,last)) if mode=="range" else [p for p in range(first-1,last) if (p+1)%2==(1 if mode=="odd" else 0)]
    for p in pages:
        nd=fitz.open(); nd.insert_pdf(d,from_page=p,to_page=p); nd.save(out/f"{base}-{p+1:03d}.pdf",deflate=True); nd.close()
        print(out/f"{base}-{p+1:03d}.pdf")
PY
}
collect_py(){ while IFS= read -r _l; do [ -n "$_l" ] && GENERATED_FILES+=("$_l"); done; }
op1_separar_todas(){ ask_pdf || return 1; panel_simple --input "01 - SEPARAR TODAS AS PAGINAS" "Origem: ${PDF_FILE##*/}" "Total: $TOTAL paginas" "Destino padrao: $DESKTOP_DIR/PASTA-MENU1/DATA" "Arquivos: PREFIXO-01.pdf, PREFIXO-02.pdf, ..."; ask_out_dir "Prefixo dos arquivos .pdf (ENTER = automatico)" || return 1; local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" pag)}"; LAST_DETAIL="Separar todas as paginas em $CUR_OUT_DIR"; local out; out=$(py_split 1 "$TOTAL" "$base" range); collect_py <<<"$out"; FIRST_PAGE=1; LAST_PAGE="$TOTAL"; register_action "Op1 separar todas: ${#GENERATED_FILES[@]} arquivos"; }
op2_intervalo(){ ask_pdf || return 1; ask_range || return 1; ask_out_dir "Prefixo dos arquivos separados" || return 1; local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" intervalo)}"; LAST_DETAIL="Intervalo $FIRST_PAGE a $LAST_PAGE em $CUR_OUT_DIR"; local out; out=$(py_split "$FIRST_PAGE" "$LAST_PAGE" "$base" range); collect_py <<<"$out"; register_action "Op2 intervalo $FIRST_PAGE-$LAST_PAGE"; }
op3_extrair_uma(){ ask_pdf || return 1; ask_single || return 1; ask_out_dir "Nome do novo arquivo" || return 1; local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" pag)}"; LAST_DETAIL="Extrair pagina $FIRST_PAGE em $CUR_OUT_DIR"; local out; out=$(py_split "$FIRST_PAGE" "$LAST_PAGE" "$base" range); collect_py <<<"$out"; register_action "Op3 extrair pagina $FIRST_PAGE"; }
op_pares_impares(){ local modo="$1"; ask_pdf || return 1; ask_out_dir "Prefixo dos arquivos" || return 1; local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" "${modo,,}")}"; LAST_DETAIL="Extrair paginas $modo em $CUR_OUT_DIR"; local m=even; [ "$modo" = IMPARES ] && m=odd; local out; out=$(py_split 1 "$TOTAL" "$base" "$m"); collect_py <<<"$out"; FIRST_PAGE=1; LAST_PAGE="$TOTAL"; register_action "Op $modo: ${#GENERATED_FILES[@]} paginas"; }
op6_texto_para_pdf(){ ask_pdf || return 1; ask_single || return 1; panel_simple --input "06 - SALVAR PDF DE TEXTO" "Pagina: $FIRST_PAGE" "Destino padrao: $DESKTOP_DIR/PASTA-MENU6/DATA"; ask_pdf_destination attached || return 1; local out="$CUR_OUT_DIR/$OUT_NAME.pdf"; check_pdf_output "$out" || return 1; "$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$out" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
src,pg,out=sys.argv[1],int(sys.argv[2]),sys.argv[3]
with fitz.open(src) as d:
    txt=d[pg-1].get_text()
    if not txt.strip(): sys.exit("Sem texto nesta pagina.")
    nd=fitz.open(); p=nd.new_page(); p.insert_text((44,52),txt,fontsize=10); nd.save(out,deflate=True)
PY
  if [ $? -ne 0 ]; then LAST_DETAIL="Falha ao extrair texto da pagina $FIRST_PAGE."; report_error "$LAST_DETAIL"; return 1; fi; GENERATED_FILES+=("$out"); LAST_DETAIL="Texto da pagina $FIRST_PAGE gravado em $CUR_OUT_DIR"; register_action "Op6 texto -> PDF $out"; }
op7_imagens(){ ask_pdf || return 1; ask_range || return 1; local _d=""; choose_dir _d || return 1; _d=$(clean_path "$_d"); prepare_output_dir "$_d" || return 1; CUR_OUT_DIR="$_d"; OUT_NAME=""; panel_simple "PREFIXO DOS ARQUIVOS" "Destino padrao: $CUR_OUT_DIR" "Deixe em branco para automatico."; local _prefixo_raw=""; ask_same_line _prefixo_raw "Prefixo (ENTER = automatico): " || return 1; _prefixo_raw=$(clean_path "$_prefixo_raw"); local base="${_prefixo_raw:-$(automatic_output_base "$CUR_OUT_DIR" imagem)}"; "$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$CUR_OUT_DIR" "$base" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
from pathlib import Path
src,first,last,outdir,base=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5]; out=Path(outdir); out.mkdir(parents=True,exist_ok=True); n=0
with fitz.open(src) as d:
    for pno in range(first-1,last):
        page=d[pno]; imgs=page.get_images(full=True)
        if not imgs: pix=page.get_pixmap(dpi=150); nd=fitz.open(); np=nd.new_page(width=pix.width,height=pix.height); np.insert_image(np.rect,pixmap=pix); nd.save(out/f"{base}-{n+1:03d}.pdf",deflate=True); nd.close(); print(out/f"{base}-{n+1:03d}.pdf"); n+=1; continue
        for im in imgs:
            try: data=d.extract_image(im[0])["image"]
            except Exception: continue
            nd=fitz.open(); np=nd.new_page(width=595,height=842); np.insert_image(np.rect,stream=data); nd.save(out/f"{base}-{n+1:03d}.pdf",deflate=True); nd.close(); print(out/f"{base}-{n+1:03d}.pdf"); n+=1
PY
  local _py=""; _py=$("$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$CUR_OUT_DIR" "$base" 2>>"$LOG_FILE" <<'PY2'
import sys, fitz
from pathlib import Path
src,first,last,outdir,base=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5]; out=Path(outdir); n=0
with fitz.open(src) as d:
    for pno in range(first-1,last):
        page=d[pno]; imgs=page.get_images(full=True)
        if not imgs:
            pix=page.get_pixmap(dpi=150); nd=fitz.open(); np=nd.new_page(width=pix.width,height=pix.height); np.insert_image(np.rect,pixmap=pix); nd.save(out/f"{base}-{n+1:03d}.pdf",deflate=True); nd.close(); print(out/f"{base}-{n+1:03d}.pdf"); n+=1; continue
        for im in imgs:
            try: data=d.extract_image(im[0])["image"]
            except Exception: continue
            nd=fitz.open(); np=nd.new_page(width=595,height=842); np.insert_image(np.rect,stream=data); nd.save(out/f"{base}-{n+1:03d}.pdf",deflate=True); nd.close(); print(out/f"{base}-{n+1:03d}.pdf"); n+=1
PY2
); collect_py <<<"$_py"; if [ "${#GENERATED_FILES[@]}" -eq 0 ]; then LAST_DETAIL="Nenhum PDF criado em $CUR_OUT_DIR"; return 1; fi; LAST_DETAIL="Imagens $FIRST_PAGE-$LAST_PAGE: ${#GENERATED_FILES[@]} PDFs em $CUR_OUT_DIR"; register_action "Op7 imagens: ${#GENERATED_FILES[@]} PDFs"; }
op_contraste(){ local modo="$1"; ask_pdf || return 1; if [ "$modo" = "UMA" ]; then ask_single || return 1; else ask_range || return 1; fi; ask_out_dir "Prefixo dos arquivos com contraste" || return 1; local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" contraste)}"; "$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$CUR_OUT_DIR" "$base" <<'PY' 2>>"$LOG_FILE"
import sys, math, fitz
from PIL import Image
src,first,last,outdir,base=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5]
from pathlib import Path; out=Path(outdir)
with fitz.open(src) as d:
    for pno in range(first-1,last):
        page=d[pno]; pix=page.get_pixmap(matrix=fitz.Matrix(200/72,200/72),colorspace=fitz.csRGB)
        with Image.frombytes("RGB",(pix.width,pix.height),pix.samples) as img:
            gray=img.convert("L"); lo,hi=gray.getextrema(); gray.close()
            if lo==hi: lo,hi=0,255
            def curve(v): return 1/(1+math.exp(-4.5*(v-0.5)))
            b,w=curve(0),curve(1); lut=[round(255*(curve(max(0,min(1,(v-lo)/(hi-lo))))-b)/(w-b)) for v in range(256)]
            with img.point(lut*3) as enh:
                nd=fitz.open(); np=nd.new_page(width=page.rect.width,height=page.rect.height); np.insert_image(np.rect,pixmap=fitz.Pixmap(fitz.csRGB,pix.width,pix.height,enh.tobytes(),False)); nd.save(out/f"{base}-{pno+1:03d}.pdf",deflate=True); nd.close(); print(out/f"{base}-{pno+1:03d}.pdf")
PY
  local _o; _o=$("$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$CUR_OUT_DIR" "$base" 2>>"$LOG_FILE" <<'PY2'
import sys, math, fitz
from PIL import Image
src,first,last,outdir,base=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4],sys.argv[5]
from pathlib import Path; out=Path(outdir)
with fitz.open(src) as d:
    for pno in range(first-1,last):
        page=d[pno]; pix=page.get_pixmap(matrix=fitz.Matrix(200/72,200/72),colorspace=fitz.csRGB)
        with Image.frombytes("RGB",(pix.width,pix.height),pix.samples) as img:
            gray=img.convert("L"); lo,hi=gray.getextrema(); gray.close()
            if lo==hi: lo,hi=0,255
            def curve(v): return 1/(1+math.exp(-4.5*(v-0.5)))
            b,w=curve(0),curve(1); lut=[round(255*(curve(max(0,min(1,(v-lo)/(hi-lo))))-b)/(w-b)) for v in range(256)]
            with img.point(lut*3) as enh:
                nd=fitz.open(); np=nd.new_page(width=page.rect.width,height=page.rect.height); np.insert_image(np.rect,pixmap=fitz.Pixmap(fitz.csRGB,pix.width,pix.height,enh.tobytes(),False)); nd.save(out/f"{base}-{pno+1:03d}.pdf",deflate=True); nd.close(); print(out/f"{base}-{pno+1:03d}.pdf")
PY2
); collect_py <<<"$_o"; LAST_DETAIL="Contraste $FIRST_PAGE-$LAST_PAGE em $CUR_OUT_DIR"; register_action "Op contraste $modo"; }
op10_mudar_texto(){ ask_pdf || return 1; local main="$PDF_FILE" main_total="$TOTAL"; ask_single || return 1; local pg="$FIRST_PAGE"; panel_simple --input "TEXTO A TROCAR" "PDF: $(basename "$main") ($main_total paginas)" "Pagina: $pg" "Digite o texto antigo exatamente como esta no PDF."; local antigo=""; ask_same_line antigo "Texto antigo (exato) na pagina $pg: " normal attached || return 1; if [ -z "$antigo" ]; then report_error "Texto antigo nao pode ficar vazio."; return 1; fi; local novo=""; ask novo "Novo texto: " || return 1; if [ -z "$novo" ]; then report_error "Novo texto nao pode ficar vazio."; return 1; fi; ask_out_dir "Nome do novo arquivo com texto alterado" || return 1; local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" editado)}.pdf"; check_pdf_output "$out" || return 1; LAST_DETAIL="Mudar texto pagina $pg em $CUR_OUT_DIR"; "$PYBIN" - "$main" "$out" "$pg" "$antigo" "$novo" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
src,dst,pg,old,new=sys.argv[1],sys.argv[2],int(sys.argv[3]),sys.argv[4],sys.argv[5]
with fitz.open(src) as doc:
    page=doc[pg-1]; found=0; jobs=[]
    for block in page.get_text("dict")["blocks"]:
        if block.get("type")!=0: continue
        for line in block["lines"]:
            lt="".join(s["text"] for s in line["spans"])
            if old in lt: found+=lt.count(old); jobs.append((line["bbox"],line["spans"][0],lt.replace(old,new)))
    if not found: sys.exit("Texto nao encontrado.")
    for bbox,span,_ in jobs: page.add_redact_annot(fitz.Rect(bbox),fill=(1,1,1))
    page.apply_redactions()
    for bbox,span,text in jobs: page.insert_text(span["origin"],text,fontsize=span["size"],fontname="helv",color=(0,0,0))
    doc.save(dst,deflate=True)
PY
  if [ $? -ne 0 ]; then report_error "Falha ao mudar texto."; return 1; fi; GENERATED_FILES+=("$out"); LAST_DETAIL="Mudar texto pagina $pg em $CUR_OUT_DIR"; register_action "Op10 mudar texto p$pg -> $out"; }
op_add_page(){ local onde="$1" main="" srcfile="" selection="" prompt page_input main_total=0 src_total=0 src_page=0 alvo=0 out; panel_simple "ADICIONAR PAGINA $onde" "Escolha o PDF principal e o PDF que fornece a pagina."; for role in principal origem; do while true; do prompt="Caminho do PDF $role (ENTER = lista): "; ask_same_line selection "$prompt" || return 1; selection=$(clean_path "$selection"); [ "$selection" = "0" ] && return 1; if [ -z "$selection" ] || [ -d "$selection" ]; then choose_pdf_file selection "PDF $role" "$selection" || return 1; fi; if prep_pdf "$selection"; then break; fi; panel_simple "PDF INVALIDO" "${LAST_DETAIL:-Nao foi possivel ler este PDF.}"; done; if [ "$role" = principal ]; then main="$PDF_FILE"; main_total="$TOTAL"; else srcfile="$PDF_FILE"; src_total="$TOTAL"; fi; done; while true; do ask_same_line page_input "Pagina de origem a adicionar (1 a $src_total): " || return 1; page_input=$(trim "$page_input"); [ "$page_input" = "0" ] && return 1; if is_uint "$page_input" && [ "$page_input" -ge 1 ] 2>/dev/null && [ "$page_input" -le "$src_total" ] 2>/dev/null; then src_page=$((10#$page_input)); break; fi; panel_simple "PAGINA INVALIDA" "Informe 1 a $src_total."; done; while true; do ask_same_line page_input "Inserir $onde de qual pagina (1 a $main_total)? " || return 1; page_input=$(trim "$page_input"); [ "$page_input" = "0" ] && return 1; if is_uint "$page_input" && [ "$page_input" -ge 1 ] 2>/dev/null && [ "$page_input" -le "$main_total" ] 2>/dev/null; then alvo=$((10#$page_input)); break; fi; panel_simple "PAGINA INVALIDA" "Informe 1 a $main_total."; done; panel_simple --input "SALVAR PDF COM PAGINA ADICIONADA" "Destino padrao: $DESKTOP_DIR/PASTA-MENU${CURRENT_MENU}/DATA"; ask_pdf_destination attached || return 1; out="$CUR_OUT_DIR/$OUT_NAME.pdf"; check_pdf_output "$out" || return 1; local _ins=0; if [ "$onde" = "ANTES" ]; then _ins=$((alvo-1)); else _ins=$((alvo)); fi; "$PYBIN" - "$main" "$srcfile" "$out" "$src_page" "$_ins" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
main,src,out,sp,ins=sys.argv[1],sys.argv[2],sys.argv[3],int(sys.argv[4]),int(sys.argv[5])
with fitz.open(main) as md, fitz.open(src) as sd: md.insert_pdf(sd,from_page=sp-1,to_page=sp-1,start_at=ins); md.save(out,deflate=True)
PY
  if [ $? -ne 0 ]; then report_error "Falha ao adicionar pagina."; return 1; fi; GENERATED_FILES+=("$out"); LAST_DETAIL="Adicionar pagina $onde $alvo em $CUR_OUT_DIR"; register_action "Op add $onde $alvo -> $out"; }
op_delete(){ local modo="$1"; ask_pdf || return 1; if [ "$modo" = "UMA" ]; then ask_single || return 1; else ask_range || return 1; fi; ask_out_dir "Nome do novo arquivo sem as paginas" || return 1; local main="$PDF_FILE" out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" sem-pag)}.pdf"; local _f="$FIRST_PAGE" _l="$LAST_PAGE" _t="$TOTAL"; if [ "$_f" -lt 1 ] || [ "$_l" -gt "$_t" ] || [ "$_f" -gt "$_l" ]; then report_error "Intervalo invalido."; return 1; fi; if [ $((_l-_f+1)) -ge "$_t" ]; then report_error "Nao pode deletar todas as paginas."; return 1; fi; check_pdf_output "$out" || return 1; backup_original "$PDF_FILE" || { report_error "Falha ao criar backup."; return 1; }; "$PYBIN" - "$main" "$out" "$_f" "$_l" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
src,out,first,last=sys.argv[1],sys.argv[2],int(sys.argv[3]),int(sys.argv[4])
with fitz.open(src) as d: d.delete_pages(first-1,last-1); d.save(out,deflate=True)
PY
  if [ $? -ne 0 ]; then report_error "Falha ao deletar paginas."; return 1; fi; GENERATED_FILES+=("$out"); LAST_DETAIL="Deletar $modo $_f-$_l em $CUR_OUT_DIR"; register_action "Op delete $modo $_f-$_l -> $out"; }
op_view(){ local modo="$1"; ask_pdf || return 1; if [ "$modo" = "UMA" ]; then ask_single || return 1; else ask_range || return 1; fi; local preview_dir out; preview_dir=$(menu_out_dir "${CURRENT_MENU}" "$(date '+%Y-%m-%d-%H%M%S')"); prepare_output_dir "$preview_dir" || return 1; out="$preview_dir/previa-$FIRST_PAGE-$LAST_PAGE.pdf"; "$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$out" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
src,first,last,out=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),sys.argv[4]
with fitz.open(src) as s, fitz.open() as p: p.insert_pdf(s,from_page=first-1,to_page=last-1); p.save(out,deflate=True)
PY
  if [ $? -ne 0 ]; then report_error "Falha ao preparar previa."; return 1; fi; GENERATED_FILES+=("$out"); CUR_OUT_DIR="$preview_dir"; register_action "Previa $FIRST_PAGE-$LAST_PAGE em $preview_dir"; if ! open_in_browser "$out"; then LAST_DETAIL="Previa salva em $preview_dir, navegador indisponivel."; return 1; fi; LAST_DETAIL="Previa aberta no navegador: $preview_dir"; }
op17_juntar(){ panel_simple "17 - JUNTAR PDFs" "1) Arquivo 1" "2) Arquivo 2" "3) Pasta destino padrao" "4) Nome do novo arquivo"; local pdf1="" pdf2="" out="" nome="" pasta=""; choose_pdf_file pdf1 "1o PDF" || return 1; validate_pdf "$(clean_path "$pdf1")" || return 1; pdf1="$PDF_REAL"; choose_pdf_file pdf2 "2o PDF" || return 1; validate_pdf "$(clean_path "$pdf2")" || return 1; pdf2="$PDF_REAL"; if [ "$pdf1" = "$pdf2" ]; then LAST_DETAIL="ERRO: Escolha 2 PDFs diferentes."; return 1; fi; panel_simple "PASTA DESTINO PADRAO" "Destino: $DESKTOP_DIR/PASTA-MENU17/DATA" "ENTER = padrao | pasta completa = outro destino"; local _d=""; ask_same_line _d "Destino (ENTER = padrao): " normal attached || return 1; _d=$(clean_path "$_d"); if [ -z "$_d" ]; then pasta=$(menu_out_dir 17 "$(date '+%Y-%m-%d-%H%M%S')"); else pasta="$_d"; fi; prepare_output_dir "$pasta" || return 1; CUR_OUT_DIR="$pasta"; nome=""; while [ -z "$nome" ]; do local _n=""; ask_same_line _n "Nome do novo arquivo: " || return 1; _n=$(clean_path "$_n"); _n="${_n%.pdf}"; _n="${_n%.PDF}"; if [ -z "$_n" ]; then panel_simple "NOME VAZIO" "O nome nao pode ficar vazio."; continue; fi; nome="$_n"; done; OUT_NAME="$nome"; out="$CUR_OUT_DIR/${nome}.pdf"; check_pdf_output "$out" || return 1; "$PYBIN" - "$pdf1" "$pdf2" "$out" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
a,b,out=sys.argv[1],sys.argv[2],sys.argv[3]
with fitz.open(a) as d1, fitz.open(b) as d2: d1.insert_pdf(d2); d1.save(out,deflate=True)
PY
  if [ $? -ne 0 ]; then report_error "Falha ao juntar."; return 1; fi; GENERATED_FILES+=("$out"); TOTAL=$(get_pages "$out"); FIRST_PAGE=1; LAST_PAGE="$TOTAL"; PDF_FILE="$out"; LAST_DETAIL="Juntar 2 PDFs em $CUR_OUT_DIR"; register_action "Op17 juntar -> $out"; }
op19_converter_doc(){ ask_pdf || return 1; local writer; if ! writer=$(word_writer); then LAST_DETAIL="LibreOffice Writer indisponivel."; report_error "$LAST_DETAIL"; return 1; fi; panel_simple --input "19 - CONVERTER PDF EM .DOC" "Origem: ${PDF_FILE##*/}" "Destino padrao: $DESKTOP_DIR/PASTA-MENU19/DATA"; ask_pdf_destination attached DOC || return 1; local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" documento)}.doc"; check_pdf_output "$out" || return 1; local stage; stage=$(mktemp -d -- "$WORK_DIR/word.XXXXXXXX") || { report_error "Falha ao preparar conversao."; return 1; }; "$PYBIN" - "$PDF_FILE" "$stage" "$writer" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
from pathlib import Path
src,folder,writer=sys.argv[1],sys.argv[2],sys.argv[3]; work=Path(folder); odt=work/"documento.odt"
import subprocess, zipfile
with fitz.open(src) as d:
    txt="\n".join(d[p].get_text() for p in range(d.page_count))
    (work/"texto.txt").write_text(txt,encoding="utf-8")
    subprocess.run([writer,"--headless","--norestore","--convert-to","doc:MS Word 97","--outdir",str(work),str(work/"texto.txt")],check=True,timeout=180)
PY
  if [ $? -ne 0 ] || [ ! -f "$stage/texto.doc" ]; then rm -rf -- "$stage"; report_error "Falha ao converter para .doc."; return 1; fi; if ! publish_pdf "$stage/texto.doc" "$out"; then rm -rf -- "$stage"; report_error "Falha ao salvar .doc."; return 1; fi; rm -rf -- "$stage"; GENERATED_FILES+=("$out"); LAST_DETAIL="DOC gerado em $CUR_OUT_DIR"; register_action "Conversao PDF -> DOC -> $out"; }
op20_senha(){ ask_pdf || return 1; panel_simple "20 - CRIAR PDF COM SENHA" "Destino padrao: $DESKTOP_DIR/PASTA-MENU20/DATA"; ask_out_dir "Nome do novo arquivo com senha" || return 1; local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" com-senha)}.pdf"; check_pdf_output "$out" || return 1; panel_simple --input "SENHA - OPCAO 20" "Digite a senha 2 vezes, igual."; local s1="" s2=""; ask_same_line s1 "Senha: " silent || return 1; ask_same_line s2 "Repita a senha: " silent || return 1; if [ "$s1" != "$s2" ]; then report_error "Senhas diferentes."; return 1; fi; if [ -z "$s1" ]; then report_error "Senha vazia."; return 1; fi; local main="$PDF_FILE" _ok=0; if command -v qpdf >/dev/null 2>&1; then if qpdf --encrypt "$s1" "$s1" 128 -- "$main" "$out" >>"$LOG_FILE" 2>&1; then [ -f "$out" ] && [ -s "$out" ] && _ok=1; else rm -f -- "$out"; fi; fi; if [ "$_ok" -eq 0 ]; then "$PYBIN" - "$main" "$out" "$s1" <<'PY' 2>>"$LOG_FILE"
import sys, fitz
src,out,pw=sys.argv[1],sys.argv[2],sys.argv[3]
with fitz.open(src) as d: d.save(out,deflate=True,encryption=fitz.PDF_ENCRYPT_AES_256,user_pw=pw,owner_pw=pw,permissions=fitz.PDF_PERM_PRINT|fitz.PDF_PERM_COPY)
PY
  [ $? -eq 0 ] && [ -f "$out" ] && _ok=1; fi; if [ "$_ok" -eq 0 ]; then report_error "Falha ao criar PDF com senha."; return 1; fi; GENERATED_FILES+=("$out"); LAST_DETAIL="PDF com senha em $CUR_OUT_DIR"; register_action "Op20 senha -> $out"; }
op21_abrir_documentacao(){ local url="https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/Guia-PDF-Easy.pdf"; panel_simple "21 - DOCUMENTAÇÃO DO PROGRAMA" "Abrindo a documentação no navegador web..." "Link: $url"; local opened=0; if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then if command -v xdg-open >/dev/null 2>&1; then xdg-open "$url" >>"$LOG_FILE" 2>&1 & opened=1; fi; if [ "$opened" -eq 0 ] && command -v gio >/dev/null 2>&1; then gio open "$url" >>"$LOG_FILE" 2>&1 & opened=1; fi; if [ "$opened" -eq 0 ]; then for b in firefox chromium chromium-browser google-chrome brave-browser microsoft-edge vivaldi opera; do if command -v "$b" >/dev/null 2>&1; then report_desktop_launch "$b" --new-window "$url" && opened=1 && break; fi; done; fi; fi; if [ "$opened" -eq 1 ]; then LAST_OP="Abrir DOCUMENTAÇÃO"; LAST_DETAIL="Documentação aberta: $url"; register_action "Op21 documentacao -> $url"; panel_simple "DOCUMENTAÇÃO ABERTA" "A documentação foi aberta no navegador web." "$url"; else LAST_DETAIL="Navegador indisponível. Link: $url"; log_warn "$LAST_DETAIL"; panel_simple "NAVEGADOR INDISPONÍVEL" "Copie o link no navegador:" "$url"; fi; ask_same_line _voltar "ENTER para voltar: " normal attached || true; }
op_sair(){ screen_header; panel_simple "SAINDO" "Obrigado por usar o PDF Easy!"; exit 0; }
MENU_L=("Separar todas as paginas" "Separar intervalo de paginas" "Extrair uma pagina" "Extrair paginas pares" "Extrair paginas impares" "Extrair texto e criar PDF" "Extrair imagens e criar PDF" "Ajustar contraste (uma pagina)" "Ajustar contraste (intervalo)" "Mudar texto (uma pagina)" "Adicionar pagina ANTES de outra" "Adicionar pagina APOS outra")
MENU_R=("Deletar uma pagina" "Deletar intervalo de paginas" "Visualizar uma pagina" "Visualizar intervalo de paginas" "Juntar 2 PDFs em 1" "Ler relatorios (abrir formatos)" "Converter PDF em .DOC" "Criar PDF com senha" "Abrir DOCUMENTACAO do programa" "Deletar relatorio" "Deletar todos os relatorios" "SAIR")
main_menu(){ local choice="" rc=0; while true; do screen_header; panel_menu_2col "MENU PRINCIPAL  •  PDF Easy $PROG_VERSION" || true; ask_same_line choice "Escolha: " normal attached || { rc=$?; if [ "$rc" -eq 1 ]; then break; fi; choice=""; }; choice=$(trim "$choice"); case "$choice" in
  1) CURRENT_MENU=1; run_op "Separar todas as paginas" op1_separar_todas || true;;
  2) CURRENT_MENU=2; run_op "Separar intervalo de paginas" op2_intervalo || true;;
  3) CURRENT_MENU=3; run_op "Extrair uma pagina" op3_extrair_uma || true;;
  4) CURRENT_MENU=4; run_op "Extrair paginas pares" op_pares_impares PARES || true;;
  5) CURRENT_MENU=5; run_op "Extrair paginas impares" op_pares_impares IMPARES || true;;
  6) CURRENT_MENU=6; run_op "Extrair texto e criar PDF" op6_texto_para_pdf || true;;
  7) CURRENT_MENU=7; run_op "Extrair imagens e criar PDF" op7_imagens || true;;
  8) CURRENT_MENU=8; run_op "Ajustar contraste (uma pagina)" op_contraste UMA || true;;
  9) CURRENT_MENU=9; run_op "Ajustar contraste (intervalo)" op_contraste INTERVALO || true;;
  10) CURRENT_MENU=10; run_op "Mudar texto (uma pagina)" op10_mudar_texto || true;;
  11) CURRENT_MENU=11; run_op "Adicionar pagina ANTES de outra" op_add_page ANTES || true;;
  12) CURRENT_MENU=12; run_op "Adicionar pagina APOS outra" op_add_page APOS || true;;
  13) CURRENT_MENU=13; run_op "Deletar uma pagina" op_delete UMA || true;;
  14) CURRENT_MENU=14; run_op "Deletar intervalo de paginas" op_delete INTERVALO || true;;
  15) CURRENT_MENU=15; run_op "Visualizar uma pagina" op_view UMA || true;;
  16) CURRENT_MENU=16; run_op "Visualizar intervalo de paginas" op_view INTERVALO || true;;
  17) CURRENT_MENU=17; run_op "Juntar 2 PDFs em 1" op17_juntar || true;;
  18) CURRENT_MENU=18; op18_ler_relatorios || true;;
  19) CURRENT_MENU=19; run_op "Converter PDF em .DOC" op19_converter_doc || true;;
  20) CURRENT_MENU=20; run_op "Criar PDF com senha" op20_senha || true;;
  21) CURRENT_MENU=21; op21_abrir_documentacao || true;;
  22) CURRENT_MENU=22; run_op "Deletar relatorio" delete_one_report || true;;
  23) CURRENT_MENU=23; run_op "Deletar todos os relatorios" delete_all_reports || true;;
  24) op_sair;;
  0) op_sair;;
  *) panel_simple "OPCAO INVALIDA" "Escolha de 0 a 24."; sleep 1;;
esac; done; }
if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then printf 'Uso: %s [--help] [--version]\n' "$0"; printf 'PDF Easy %s - %s - Licenca MIT\n' "$PROG_VERSION" "$AUTHOR"; exit 0; fi
if [[ "${1:-}" == --version || "${1:-}" == -V ]]; then printf 'PDF Easy %s\n' "$PROG_VERSION"; exit 0; fi
if [ -t 0 ] && [ -t 1 ]; then printf '\033[2J\033[3J\033[H'; setup_environment; main_menu; else setup_environment; printf 'PDF Easy %s pronto. Execute em um terminal interativo para abrir o menu.\n' "$PROG_VERSION"; fi
