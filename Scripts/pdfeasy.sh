#!/usr/bin/env bash
# PDF Easy v7.1.0 - Everaldo Costa Silva - MIT
# pdfseparate + poppler + ghostscript + imagemagick + python
set -uo pipefail
export LC_ALL=C.UTF-8 2>/dev/null || export LC_ALL=en_US.UTF-8 2>/dev/null || true
export LANG=C.UTF-8 2>/dev/null || true
umask 077
PROG="PDF Easy"; PROG_VERSION="7.1.0"; AUTHOR="Everaldo Costa Silva"
export PYBIN="python3"
SESSION_ID="$(date +%Y%m%d-%H%M%S)-$$"
BASE_DIR="${PDF_EASY_DIR:-$HOME/pdf-easy}"
BACKUP_DIR="$BASE_DIR/backups"; REPORT_DIR="$BASE_DIR/reports"; OUT_BASE="$BASE_DIR/saida"
WORK_DIR="$BASE_DIR/.trabalho"
LOG_FILE="$REPORT_DIR/session-$SESSION_ID.log"
TMP_ROOT=$(realpath -m -- /tmp 2>/dev/null || printf '%s' /tmp)
persistent_path(){
  local path
  path=$(realpath -m -- "$1") || return 1
  case "$path" in /tmp|/tmp/*|"$TMP_ROOT"|"$TMP_ROOT"/*) return 1;; esac
}
START_TS="$(date +%s)"
if [[ "${1:-}" != --help && "${1:-}" != -h && "${1:-}" != --version && "${1:-}" != -V ]]; then
  for directory in "$BASE_DIR" "$BACKUP_DIR" "$REPORT_DIR" "$OUT_BASE" "$WORK_DIR"; do
    if ! persistent_path "$directory"; then
      printf 'ERRO: escolha um caminho fora de /tmp para guardar os arquivos: %s\n' "$directory" >&2
      exit 1
    fi
  done
  mkdir -p -- "$BACKUP_DIR" "$REPORT_DIR" "$OUT_BASE" "$WORK_DIR" || exit 1
  TMPDIR=$(realpath -m -- "$WORK_DIR") || exit 1
  export TMPDIR TMP="$TMPDIR" TEMP="$TMPDIR"
  command -v flock >/dev/null 2>&1 || { printf '%s\n' 'ERRO: flock indisponivel. Instale o pacote util-linux.' >&2; exit 1; }
  exec 9<"$BASE_DIR" || exit 1
  flock -n -E 75 9
  case $? in
    0) ;;
    75) printf 'ERRO: o PDF Easy ja esta em uso nesta pasta: %s\n' "$BASE_DIR" >&2; exit 1;;
    *) printf 'ERRO: falha ao bloquear a pasta de trabalho: %s\n' "$BASE_DIR" >&2; exit 1;;
  esac
fi
trap 'exit 130' INT; trap 'exit 143' TERM
UTF8_LOCALE="C.UTF-8"
if command -v locale >/dev/null 2>&1; then
  _la=$(locale -a 2>/dev/null || true)
  case "$_la" in *"C.utf8"*) UTF8_LOCALE="C.utf8";; *"C.UTF-8"*) UTF8_LOCALE="C.UTF-8";; *"pt_BR.UTF-8"*) UTF8_LOCALE="pt_BR.UTF-8";; *"en_US.UTF-8"*) UTF8_LOCALE="en_US.UTF-8";; esac
fi
export LC_ALL="$UTF8_LOCALE" LANG="$UTF8_LOCALE"
HAS_TERM=0; [ -t 1 ] && HAS_TERM=1
RESET=''; WHITE=''; YEL=''; GREEN=''; CYAN=''; RED=''; DIM=''
if [ "$HAS_TERM" -eq 1 ] && [ -z "${NO_COLOR:-}" ]; then RESET=$'\033[0m'; WHITE=$'\033[97m'; YEL=$'\033[1;93m'; GREEN=$'\033[1;92m'; CYAN=$'\033[1;96m'; RED=$'\033[1;91m'; DIM=$'\033[90m'; fi
GRAD=()
for n in 229 227 226 220 214 178 142 136; do
  if [ -n "$RESET" ]; then GRAD+=($'\033[1;38;5;'"$n"'m'); else GRAD+=(""); fi
done
GRN="$GREEN"; ORNG="$YEL"; MAG="$CYAN"
if [ "$HAS_TERM" -eq 1 ] && [ -z "${NO_COLOR:-}" ]; then ORNG=$'\033[1;33m'; MAG=$'\033[1;95m'; fi
TERM_COLS=""
if [ "$HAS_TERM" -eq 1 ]; then
  terminal_size=$(stty size </dev/tty 2>/dev/null || stty size 2>/dev/null <&1 || true)
  TERM_COLS="${terminal_size##* }"
  if [[ ! "$TERM_COLS" =~ ^[1-9][0-9]{1,3}$ ]]; then TERM_COLS=$(tput cols 2>/dev/null || true); fi
fi
if [[ ! "$TERM_COLS" =~ ^[1-9][0-9]{1,3}$ ]]; then TERM_COLS="${COLUMNS:-120}"; fi
if [[ ! "$TERM_COLS" =~ ^[1-9][0-9]{1,3}$ ]] || [ "$TERM_COLS" -lt 40 ]; then TERM_COLS=120; fi
WIDTH="$TERM_COLS"
INNER=$((WIDTH-2)); AVAIL=$((INNER-2))
HL=''; i=0; while [ "$i" -lt "$INNER" ]; do HL="${HL}█"; i=$((i+1)); done

refresh_width(){
  local sz cols
  sz=$(stty size </dev/tty 2>/dev/null || stty size 2>/dev/null <&1 || true)
  cols="${sz##* }"
  if [[ ! "$cols" =~ ^[1-9][0-9]{1,3}$ ]]; then cols=$(tput cols 2>/dev/null || true); fi
  if [[ ! "$cols" =~ ^[1-9][0-9]{1,3}$ ]]; then cols="${COLUMNS:-120}"; fi
  if [[ ! "$cols" =~ ^[1-9][0-9]{1,3}$ ]] || [ "$cols" -lt 40 ]; then cols=120; fi
  TERM_COLS="$cols"; WIDTH="$cols"; INNER=$((WIDTH-2)); AVAIL=$((INNER-2))
  HL=''; local i=0; while [ "$i" -lt "$INNER" ]; do HL="${HL}█"; i=$((i+1)); done
}
PDF_FILE=""; PDF_REAL=""; TOTAL=0; FIRST_PAGE=1; LAST_PAGE=1
GENERATED_FILES=(); ACTIONS=(); WARNINGS=0; ERRORS=0; LAST_OP=""; LAST_DETAIL=""
LAST_JSON=""; LAST_HTML=""; LAST_CSV=""; LAST_TXT=""; CUR_OUT_DIR=""
LAST_REPORT_BASE=""
PDF_PASS=""; PDF_ARGS=""; LAST_BACKUP=""; MISSING_AFTER="nenhum"
is_uint(){ case "$1" in ''|*[!0-9]*) return 1;; esac; return 0; }
trim(){ local v="$1"; v="${v#"${v%%[![:space:]]*}"}"; v="${v%"${v##*[![:space:]]}"}"; printf '%s' "$v"; }
clean_path(){ local p; p=$(trim "$1"); p="${p#\'}"; p="${p%\'}"; p="${p#\"}"; p="${p%\"}"; case "$p" in "~") p="$HOME";; "~/"*) p="$HOME/${p#\~/}";; esac; printf '%s' "$p"; }
log_event(){ printf '%s | %-7s | %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" >> "$LOG_FILE"; }
log_info(){ log_event "INFO" "$1"; }
log_warn(){ WARNINGS=$((WARNINGS+1)); log_event "WARN" "$1"; }
log_error(){ ERRORS=$((ERRORS+1)); log_event "ERROR" "$1"; }
register_action(){ ACTIONS+=("$1"); log_info "$1"; }
# ============ APRESENTAÇÃO DOS PAINÉIS - CORES NOS TÍTULOS E MENUS ============
PANEL_TITLE=""; PANEL_LABEL=""; PANEL_VALUE=""; PANEL_NUMBER=""; PANEL_MENU_TEXT=""
if [ -n "$RESET" ]; then
  PANEL_TITLE=$'\033[1;38;5;226;48;5;24m'
  PANEL_LABEL=$'\033[1;38;5;226;48;5;236m'
  PANEL_VALUE=$'\033[1;38;5;255;48;5;234m'
  PANEL_NUMBER=$'\033[1;38;5;16;48;5;226m'
  PANEL_MENU_TEXT=$'\033[1;38;5;226;48;5;234m'
fi
PANEL_RULE=""
printf -v PANEL_RULE "%*s" "$AVAIL" ""
PANEL_RULE="${PANEL_RULE// /─}"
plain_text(){
  if [[ "$1" == *$'\033'* ]]; then printf '%s' "$1" | sed -E 's/\x1b\[[0-9;]*m//g'
  else printf '%s' "$1"; fi
}
vislen(){ plain_text "$1" | wc -L; }
clip_to(){
  local text="$1" width="$2" lo=0 hi mid
  if [ "$(vislen "$text")" -le "$width" ]; then printf '%s' "$text"; return; fi
  text=$(plain_text "$text")
  hi=${#text}
  while [ "$lo" -lt "$hi" ]; do
    mid=$(((lo+hi+1)/2))
    if [ "$(vislen "${text:0:mid}")" -le "$width" ]; then lo=$mid; else hi=$((mid-1)); fi
  done
  printf '%s' "${text:0:lo}"
}
pad_to(){
  local text width="$2"
  text=$(clip_to "$1" "$width")
  printf '%s%*s' "$text" "$((width-$(vislen "$text")))" ''
}
draw_border(){ local color="$1"; printf '%s█%s█%s\n' "$color" "$HL" "$RESET"; }
draw_line(){
  local color="$1" fg="$2" text="$3" display
  display=$(pad_to "$text" "$AVAIL")
  printf '%s█%s %s%s%s %s█%s\n' "$color" "$RESET" "$fg" "$display" "$RESET" "$color" "$RESET"
}
draw_center(){
  local color="$1" fg="$2" text="$3" remaining left
  text=$(clip_to "$text" "$AVAIL")
  remaining=$((AVAIL-$(vislen "$text")))
  left=$((remaining/2))
  printf '%s█%s %s%*s%s%*s%s %s█%s\n' "$color" "$RESET" "$fg" "$left" '' "$text" "$((remaining-left))" '' "$RESET" "$color" "$RESET"
}
panel_divider(){ draw_line "${GRAD[3]}" "$DIM" "$PANEL_RULE"; }
panel_header(){
  draw_border "${GRAD[0]}"
  draw_center "${GRAD[3]}" "$PANEL_TITLE${2:-}" "$1"
  panel_divider
}
panel_footer(){
  if [ "${1:-}" = prompt ]; then panel_divider; else draw_border "${GRAD[7]}"; fi
}
panel_header_closed(){
  draw_border "${GRAD[0]}"
  draw_center "${GRAD[3]}" "$PANEL_TITLE${2:-}" "$1"
}
panel_field_row(){
  local label="$1" value="$2" label_width="$3" tone="${4:-$WHITE}" padded_label padded_value
  padded_label=$(pad_to "$label" "$label_width")
  padded_value=$(pad_to "$value" "$((AVAIL-label_width-3))")
  printf '%s█%s %s%s%s%s %s│%s %s%s%s%s %s█%s\n' \
    "${GRAD[3]}" "$RESET" "$PANEL_LABEL" "$YEL" "$padded_label" "$RESET" "$DIM" "$RESET" \
    "$PANEL_VALUE" "$tone" "$padded_value" "$RESET" "${GRAD[3]}" "$RESET"
}
draw_field(){
  local label="$1:" value="$2" part width=$((AVAIL-23))
  if [[ -n "$HOME" && "$value" == "$HOME/"* ]]; then value="~${value#"$HOME"}"; fi
  value=$(plain_text "$value")
  value="${value//$'\t'/ }"
  value="${value//$'\n'/ }"
  while true; do
    part=$(clip_to "$value" "$width")
    panel_field_row "$label" "$part" 20
    if [ "${#part}" -ge "${#value}" ]; then break; fi
    value=${value:${#part}}
    label=""
  done
}
draw_paragraph(){
  local text="$1" tone="${2:-$WHITE}" part
  text=$(plain_text "$text")
  text="${text//$'\t'/ }"
  text="${text//$'\n'/ }"
  while true; do
    part=$(clip_to "$text" "$AVAIL")
    if [ "${#part}" -lt "${#text}" ] && [[ "$part" == *" "* && "${part: -1}" != " " ]]; then
      local words="${part% *}"
      if [ "${#words}" -gt "$((AVAIL/2))" ]; then part="$words"; fi
    fi
    draw_line "${GRAD[3]}" "$tone" "$part"
    if [ "${#part}" -ge "${#text}" ]; then break; fi
    text=${text:${#part}}
    text="${text#"${text%%[! ]*}"}"
  done
}
panel_simple(){
  local footer=""
  if [ "$1" = --input ]; then footer=prompt; shift; fi
  local title="$1" row label
  shift
  printf '\n'
  panel_header "$title" "$YEL"
  for row in "$@"; do
    case "$row" in
      ---) panel_divider ;;
      '') continue ;;
      "## "*) draw_center "${GRAD[3]}" "$PANEL_TITLE" "${row:3}" ;;
      "["*"] "*)
        draw_line "${GRAD[3]}" "$PANEL_MENU_TEXT" "$PANEL_NUMBER${row%%]*}]${RESET} $PANEL_MENU_TEXT${row#*] }" ;;
      "LISTA "*" - "*)
        draw_line "${GRAD[3]}" "$PANEL_MENU_TEXT" "$PANEL_NUMBER${row%% - *}${RESET} $PANEL_MENU_TEXT- ${row#* - }" ;;
      "✓"*|OK*) draw_paragraph "$row" "$GREEN" ;;
      "✗"*|ERRO*|FALHOU*) draw_paragraph "$row" "$RED" ;;
      "⚠"*|ATENCAO*|AVISO*) draw_paragraph "$row" "$YEL" ;;
      *": "*)
        label="${row%%: *}"
        if [[ "$label" != */* && "$row" != *"://"* ]] && [ "$(vislen "$label")" -lt 20 ]; then
          draw_field "$label" "${row#*: }"
        else
          draw_paragraph "$row"
        fi ;;
      *) draw_paragraph "$row" ;;
    esac
  done
  panel_footer "$footer"
}
panel_menu_2col(){
  local title="$1" left_col=$(((AVAIL-3)/2)) right_col
  right_col=$((AVAIL-3-left_col))
  panel_header_closed "$title" "$YEL"
  local left right k max
  left=$(pad_to "OPÇÕES 1 A 11" "$left_col")
  right=$(pad_to "OPÇÕES 12 A 22" "$right_col")
  draw_line "${GRAD[3]}" "$YEL" "$PANEL_TITLE$left${RESET} │ $PANEL_TITLE$right${RESET}"
  local left_badge right_badge left_text right_text left_n
  left_n=${#MENU_L[@]}
  max=${#MENU_L[@]}; [ "${#MENU_R[@]}" -gt "$max" ] && max=${#MENU_R[@]}
  for ((k=0; k<max; k++)); do
    if [ "$k" -lt "${#MENU_L[@]}" ]; then
      left_badge=$(pad_to "[$((k+1))]" 4)
      left_text=$(pad_to "${MENU_L[k]}" "$((left_col-5))")
      left="$PANEL_NUMBER$left_badge${RESET} $PANEL_MENU_TEXT$left_text${RESET}"
    else left=$(pad_to "" "$left_col"); fi
    if [ "$k" -lt "${#MENU_R[@]}" ]; then
      right_badge=$(pad_to "[$((left_n+k+1))]" 4)
      right_text=$(pad_to "${MENU_R[k]}" "$((right_col-5))")
      right="$PANEL_NUMBER$right_badge${RESET} $PANEL_MENU_TEXT$right_text${RESET}"
    else right=""; fi
    draw_line "${GRAD[3]}" "$WHITE" "$left │ $right"
  done
  draw_border "${GRAD[7]}"
}
banner(){
  printf '\n'
  draw_border "${GRAD[0]}"
  draw_center "${GRAD[3]}" "$PANEL_TITLE$YEL" ""
  draw_center "${GRAD[3]}" "$PANEL_TITLE$YEL" "● ● ●  P D F   E A S Y  ● ● ●"
  draw_center "${GRAD[3]}" "$PANEL_TITLE$YEL" ""
  draw_border "${GRAD[7]}"
  draw_center "${GRAD[3]}" "$YEL" "PDF Easy $PROG_VERSION  |  GERENCIADOR DE PDFs"
  draw_center "${GRAD[3]}" "$WHITE" "Autor: $AUTHOR  •  Licenca MIT"
  draw_center "${GRAD[3]}" "$CYAN" "Separar  •  Editar  •  Extrair  •  Juntar  •  Backup"
  draw_border "${GRAD[7]}"
}
screen_header(){ refresh_width; if [ "$HAS_TERM" -eq 1 ]; then printf '\033[2J\033[H'; fi; banner; }
report_error(){ log_error "$*"; panel_simple "ERRO" "$@"; }
ask_same_line(){
  local __v="$1" __p="${2:-Escolha: }" __in="" read_ok=0
  local -a read_flags=(-r)
  if [ "${3:-}" = silent ]; then read_flags+=(-s); fi
  local _plen; _plen=$(vislen "$__p")
  if [ "$_plen" -gt $((AVAIL-4)) ]; then __p="$(clip_to "$__p" "$((AVAIL-7))")... "; _plen=$(vislen "$__p"); fi
  if [ -t 0 ] && [ -t 1 ]; then
    if [ "${4:-}" != attached ]; then draw_border "${GRAD[0]}"; fi
    local _pad=$((AVAIL - _plen)); [ "$_pad" -lt 0 ] && _pad=0
    printf '%s█%s %s%s%*s %s█%s\n' "${GRAD[3]}" "$RESET" "$YEL" "$__p" "$_pad" '' "${GRAD[3]}" "$RESET"
    panel_footer
    printf '\033[2A'
    printf '\033[%dC' $((2 + _plen))
    IFS= read "${read_flags[@]}" __in || [[ -n "$__in" ]] || read_ok=1
    if [ "${3:-}" = silent ]; then
      printf '\033[2B\r'
      printf -v "$__v" '%s' "$__in"
      return "$read_ok"
    fi
    local _tt; _tt=$(vislen "$__in")
    if [ $((_plen + _tt)) -gt "$AVAIL" ]; then
      local _maxd=$((AVAIL - _plen - 3)); [ "$_maxd" -lt 1 ] && _maxd=1
      local _disp2; _disp2="$(clip_to "$__in" "$_maxd")..."
      printf '\033[1A\r\033[2K'
      local _pad3=$((AVAIL - _plen - $(vislen "$_disp2"))); [ "$_pad3" -lt 0 ] && _pad3=0
      printf '%s█%s %s%s%s%*s %s█%s\n' "${GRAD[3]}" "$RESET" "$YEL" "$__p" "$_disp2" "$_pad3" '' "${GRAD[3]}" "$RESET"
      printf '\033[1B\r'
    else
      printf '\033[1B\r'
    fi
    printf -v "$__v" '%s' "$__in"
    return "$read_ok"
  fi
  if [ "${4:-}" != attached ]; then draw_border "${GRAD[0]}"; fi
  printf '%s█%s %s%s' "${GRAD[3]}" "$RESET" "$YEL" "$__p"
  IFS= read "${read_flags[@]}" __in || [[ -n "$__in" ]] || read_ok=1
  local _disp=""
  if [ "${3:-}" != silent ]; then
    _disp=$(plain_text "$__in")
    _disp="${_disp//$'\t'/ }"
  fi
  local _typed; _typed=$(vislen "$_disp")
  if [ $((_plen + _typed)) -gt "$AVAIL" ]; then local _maxd=$((AVAIL - _plen - 3)); [ "$_maxd" -lt 1 ] && _maxd=1; _disp="$(clip_to "$_disp" "$_maxd")..."; _typed=$(vislen "$_disp"); fi
  if [ ! -t 0 ]; then printf '%s' "$_disp"; fi
  local _used=$((_plen + _typed))
  local _pad2=$((AVAIL - _used)); [ "$_pad2" -lt 0 ] && _pad2=0
  printf '%*s%s %s█%s\n' "$_pad2" '' "$RESET" "${GRAD[3]}" "$RESET"
  panel_footer
  printf -v "$__v" '%s' "$__in"
  return "$read_ok"
}
ask(){ ask_same_line "$1" "$2"; }
PREP_STARTED=0
progress_live(){ return 0; }
progress_bar(){ progress_live "$1" "$2" "$3"; }
# ============ ABERTURA DE RELATORIOS ============
report_desktop_open(){
  local file="$1"
  local desktop="${XDG_CURRENT_DESKTOP:-}:${XDG_SESSION_DESKTOP:-}:${DESKTOP_SESSION:-}"
  case "${desktop,,}" in
    *xfce*|*xubuntu*)
      report_desktop_launch exo-open "$file" && return 0 ;;
    *kde*|*plasma*)
      report_desktop_launch kde-open6 "$file" ||
        report_desktop_launch kde-open5 "$file" ||
        report_desktop_launch kde-open "$file" && return 0 ;;
    *lxqt*)
      report_desktop_launch lxqt-open "$file" && return 0 ;;
  esac
  report_desktop_launch gio open "$file" || report_desktop_launch xdg-open "$file"
}
report_browser_open(){
  local file="$1" id directory entry
  local -a data_dirs
  IFS=: read -r -a data_dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  while IFS= read -r id; do
    [[ "$id" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*\.desktop$ ]] || continue
    for directory in "${XDG_DATA_HOME:-$HOME/.local/share}" "${data_dirs[@]}" \
      "$HOME/.local/share/flatpak/exports/share" /var/lib/flatpak/exports/share /var/lib/snapd/desktop; do
      [[ "$directory" = /* ]] || continue
      entry="$directory/applications/$id"
      [ -f "$entry" ] || continue
      if awk '
        /^\[/ { main = ($0 == "[Desktop Entry]") }
        main && /^Hidden=true$/ { hidden = 1 }
        main && /^MimeType=/ {
          n = split(substr($0, 10), mime, ";")
          for (i = 1; i <= n; i++)
            if (mime[i] == "x-scheme-handler/http" || mime[i] == "x-scheme-handler/https") browser = 1
        }
        END { exit !(browser && !hidden) }
      ' "$entry"; then
        report_desktop_launch gio launch "$entry" "$file" && return 0
      fi
      break
    done
  done < <(
    if command -v xdg-settings >/dev/null 2>&1; then
      xdg-settings get default-web-browser 2>/dev/null || true
    fi
    if command -v xdg-mime >/dev/null 2>&1; then
      xdg-mime query default x-scheme-handler/https 2>/dev/null || true
      xdg-mime query default text/html 2>/dev/null || true
    fi
  )
  return 1
}
report_desktop_launch(){
  command -v "$1" >/dev/null 2>&1 || return 1
  "$@" 9<&- </dev/null >>"$LOG_FILE" 2>&1 &
  local pid=$! i
  for ((i=0; i<10; i++)); do
    if ! kill -0 "$pid" 2>/dev/null; then wait "$pid"; return $?; fi
    sleep 0.05
  done
  return 0
}
open_report_file(){
  local format="$1" file="$2"
  local -n receipt="$3"
  if [ ! -f "$file" ] || [ ! -r "$file" ]; then
    local message="Arquivo ausente ou sem permissão de leitura."
    log_error "$message $file"
    receipt=("ABERTURA INDISPONÍVEL" "$format" "$message" "${file##*/}")
    return 1
  fi
  case "$file" in /*) ;; *) file="$PWD/$file";; esac
  if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    if { [ "$format" = HTML ] && report_browser_open "$file"; } ||
       { [ "$format" != HTML ] && report_desktop_open "$file"; }; then
      local handler="Aplicativo associado ao formato"
      if [ "$format" = HTML ]; then handler="Navegador web"; fi
      receipt=("ABERTURA SOLICITADA" "$format" "$handler" "${file##*/}")
      return 0
    fi
  fi
  local source="$file"
  if [ "$format" = HTML ] && [ -r "${file%.html}.txt" ]; then
    source="${file%.html}.txt"
  fi
  local handler="Visualizador do terminal"
  if [ "$source" != "$file" ]; then handler="Visualização em texto (TXT) no terminal"; fi
  report_open_feedback "LEITURA NO TERMINAL" "" "$format" "$handler" "${source##*/}"
  log_info "Leitura do relatorio no terminal: $source"
  if [ -t 0 ] && [ -t 1 ] && command -v less >/dev/null 2>&1; then
    LESS= LESSOPEN= LESSCLOSE= less -- "$source"
  else
    "$PYBIN" - "$source" <<'PYVIEW'
import sys
import unicodedata
with open(sys.argv[1], encoding="utf-8", errors="replace") as report:
    for line in report:
        sys.stdout.write("".join(c for c in line if c in "\n\t" or not unicodedata.category(c).startswith("C")))
PYVIEW
  fi
}
report_open_feedback(){
  local title="$1" footer="$2" tone="$CYAN" label="Destino:"
  shift 2
  case "$title" in
    "ABERTURA SOLICITADA") tone="$GREEN" ;;
    "ABERTURA INDISPONÍVEL") tone="$RED"; label="Motivo:" ;;
  esac
  printf '\n'
  panel_header "$title" "$tone"
  report_panel_fields "" "$label" "$@"
  panel_footer "$footer"
}
report_panel_fields(){
  local json="$1"; shift
  local label_width=20 value_width
  value_width=$((AVAIL-label_width-3))
  local field chunk tone
  while IFS=$'\t' read -r field chunk; do
    if [ "$field" = "#" ]; then
      if [ -n "$chunk" ]; then draw_center "${GRAD[3]}" "$PANEL_TITLE" "$chunk"; fi
      continue
    fi
    if [ "$field" = "." ]; then field=""; fi
    tone="$WHITE"
    if [ "$field" = "Estado:" ]; then
      case "$chunk" in
        "Concluída com ocorrências"*) tone="$YEL";;
        "Concluída"*) tone="$GREEN";;
        "Não concluída"*) tone="$RED";;
      esac
    fi
    panel_field_row "$field" "$chunk" "$label_width" "$tone"
  done < <("$PYBIN" - "$json" "$value_width" "$HOME" "$@" <<'PYREPORT'
import csv
import json
from pathlib import Path
import re
import sys
import unicodedata
path, width, home, *feedback = sys.argv[1:]
width = int(width)
root = Path(path)
def key(value):
    return "".join(c for c in unicodedata.normalize("NFKD", value.casefold())
                   if c.isascii() and c.isalnum())
aliases = {
    "operacao": ("operacao", "operation", "acao", "op", "action", "tarefa", "tipo_operacao"),
    "detalhe": ("detalhe", "detalhes", "detail", "details", "descricao", "description", "mensagem", "resumo", "summary", "message"),
    "data": ("data", "date", "timestamp", "data_hora", "datetime", "created_at"),
    "estado": ("estado", "status"),
    "pasta_saida": ("pasta_saida", "pasta_de_saida", "destino"),
    "alertas": ("alertas", "avisos", "warnings"),
    "erros": ("erros", "errors"),
    "arquivo": ("arquivo", "file", "pdf", "pdf_file", "input", "input_file", "source", "arquivo_entrada", "arquivo_original", "pdf_path"),
    "total_paginas": ("total_paginas", "paginas", "pages", "page_count", "total_pages", "total"),
    "gerados": ("gerados", "arquivos_gerados", "arquivos_saida", "generated", "generated_files", "outputs", "output_files", "output"),
}
fields = {key(alias): canonical for canonical, names in aliases.items() for alias in names}
containers = {"metadata", "metadados", "relatorio", "report", "execucao", "execution", "dados", "result"}
def collect(record, result, depth=0):
    if not isinstance(record, dict) or depth>3:
        return
    for label, value in record.items():
        normalized = key(label)
        if value is None or isinstance(value, str) and value.strip() in ("", "-", "—", chr(39) + "-"):
            continue
        if normalized in fields and not isinstance(value, dict):
            result.setdefault(fields[normalized], value)
    for label, value in record.items():
        if key(label) in containers:
            collect(value, result, depth+1)
    for label, value in record.items():
        if key(label) in ("operation", "operacao") and isinstance(value, dict):
            for nested, content in value.items():
                if key(nested) in ("name", "nome", "titulo", "label") and isinstance(content, str) and content.strip():
                    result.setdefault("operacao", content)
            collect(value, result, depth+1)
def cells(text):
    return sum(0 if unicodedata.combining(char) else 2 if unicodedata.east_asian_width(char) in ("W", "F") else 1 for char in text)
def emit(name, value):
    raw = unicodedata.normalize("NFC", str(value))
    if home and raw.startswith(home + "/"):
        raw = "~" + raw[len(home):]
    raw = " ".join("".join(" " if unicodedata.category(c).startswith("C") else c for c in raw).split())
    remaining = raw or "-"
    while remaining:
        end = 0
        used = 0
        for character in remaining:
            size = cells(character)
            if used + size > width:
                break
            used += size
            end += 1
        if end < len(remaining):
            separator = max(remaining.rfind(" ", 0, end + 1), remaining.rfind("/", 0, end) + 1)
            if separator > 0:
                end = separator
        piece = remaining[:end].rstrip()
        print(name + "\t" + piece + " " * (width - cells(piece)))
        remaining = remaining[end:].lstrip()
        name = "."
if feedback:
    label, format_name, handler, filename = feedback
    emit("Formato:", format_name)
    emit(label, handler)
    emit("Arquivo:", filename)
    sys.exit(0)
data = {}
try:
    with root.open(encoding="utf-8-sig") as stream:
        collect(json.load(stream), data)
except (OSError, ValueError):
    pass
try:
    with root.with_suffix(".csv").open(encoding="utf-8-sig", newline="") as stream:
        sample = stream.readline()
        stream.seek(0)
        reader = csv.DictReader(stream, delimiter=";" if sample.count(";") > sample.count(",") else ",")
        if {"campo", "valor"}.issubset(reader.fieldnames or []):
            record = {}
            generated = []
            for row in reader:
                if row.get("secao") == "arquivos_gerados" and row.get("valor"):
                    generated.append(row["valor"])
                elif row.get("campo") and row.get("valor") is not None:
                    record[row["campo"]] = row["valor"]
            if generated:
                record["gerados"] = generated
            collect(record, data)
        else:
            row = next(reader, {})
            collect({k: v for k, v in row.items() if isinstance(k, str)}, data)
except (OSError, ValueError, csv.Error):
    pass
try:
    with root.with_suffix(".txt").open(encoding="utf-8-sig") as stream:
        record = {}
        generated = []
        in_generated = False
        for _ in range(100):
            row = stream.readline()
            if not row:
                break
            stripped = row.strip()
            if key(stripped).startswith("arquivosgerados") and ":" not in stripped:
                in_generated = True
                continue
            if in_generated and stripped.startswith("- "):
                generated.append(stripped[2:])
                continue
            if in_generated and (not stripped or stripped.startswith("Nenhum ")):
                in_generated = False
            label, separator, value = stripped.partition(":")
            if separator:
                in_generated = key(label) in {"gerados", "arquivosgerados", "generatedfiles"}
                if value.strip():
                    record[label] = value.strip()
        if generated:
            record["gerados"] = generated
        collect(record, data)
except (OSError, ValueError):
    pass
print("#\tRESUMO DA EXECUÇÃO")
for field, label in (("operacao", "Operação:"), ("estado", "Estado:"), ("data", "Data:")):
    if field in data:
        emit(label, data[field])
detail = str(data.get("detalhe") or "")
environment = dict(re.findall(r"(?:^| \| )(Sistema|Gerenciador|Encontradas|Faltam|Pendencias): (.*?)(?= \| (?:Sistema|Gerenciador|Encontradas|Faltam|Pendencias): |$)", detail))
if environment and "Sistema" in environment:
    print("#\t")
    print("#\tAMBIENTE E FERRAMENTAS")
    for name in ("Sistema", "Gerenciador"):
        if environment.get(name):
            emit(name + ":", environment[name])
    available = environment.get("Encontradas", "").split()
    if available and available != ["nenhum"]:
        emit("Disponíveis:", ", ".join(available))
    missing = environment.get("Faltam", "")
    if missing and key(missing) != "nenhum":
        emit("Faltavam:", missing)
    if environment.get("Pendencias"):
        emit("Pendências:", environment["Pendencias"])
else:
    if detail:
        emit("Detalhe:", detail)
    if "arquivo" in data:
        emit("Origem:", data["arquivo"])
    if str(data.get("total_paginas", "0")) != "0":
        emit("Total de páginas:", data["total_paginas"])
    occurrences = []
    for field in ("alertas", "erros"):
        value = data.get(field)
        if value and str(value) != "0":
            occurrences.append(f"{value} {field}")
    if occurrences:
        emit("Ocorrências:", " | ".join(occurrences))
    generated = data.get("gerados")
    if generated or data.get("pasta_saida"):
        print("#\t")
        print("#\tARQUIVOS DE SAÍDA")
        if "pasta_saida" in data:
            emit("Pasta:", data["pasta_saida"])
        if isinstance(generated, list):
            emit("Gerados:", len(generated))
            folder = str(data.get("pasta_saida", "")).rstrip("/")
            for item in generated[:3]:
                path = str(item)
                if folder and path.startswith(folder + "/"):
                    path = path[len(folder) + 1:]
                emit("Arquivo:", path)
            if len(generated) > 3:
                emit(".", f"Mais {len(generated) - 3} nos relatórios.")
        elif generated is not None:
            emit("Gerados:", generated)
    if not any(field in data for field in ("operacao", "detalhe", "arquivo", "data", "gerados")):
        emit("Resumo:", "Este relatório não registra detalhes da operação.")
PYREPORT
  )
}
open_in_browser(){
  local file="$1" browser="" desktop="" uri
  [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || return 1
  uri=$("$PYBIN" -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$file") || return 1
  if command -v xdg-settings >/dev/null 2>&1; then
    desktop=$(xdg-settings get default-web-browser 2>/dev/null || true)
  fi
  case "$desktop" in
    firefox*) browser=firefox ;;
    chromium*) browser=chromium ;;
    google-chrome*) browser=google-chrome ;;
    brave*) browser=brave-browser ;;
    microsoft-edge*) browser=microsoft-edge ;;
    vivaldi*) browser=vivaldi ;;
    opera*) browser=opera ;;
  esac
  if [ -n "$browser" ] && report_desktop_launch "$browser" --new-window "$uri"; then return 0; fi
  if report_browser_open "$file"; then return 0; fi
  for browser in firefox chromium chromium-browser google-chrome brave-browser microsoft-edge vivaldi opera; do
    if report_desktop_launch "$browser" --new-window "$uri"; then return 0; fi
  done
  return 1
}
report_open_menu(){
  local base="$1" title="${2:-RELATÓRIOS}" choice message="" input_frame=attached index unavailable=0 menu_line="" compact_menu="" unavailable_list=""
  local -a formats=(JSON CSV HTML TXT) feedback=()
  local -a files=("$base.json" "$base.csv" "$base.html" "$base.txt")
  for index in "${!formats[@]}"; do
    compact_menu+="${PANEL_NUMBER}$((index+1))${RESET}${PANEL_MENU_TEXT}${formats[index]}${RESET} "
    menu_line+="${PANEL_NUMBER}[$((index+1))]${RESET} ${PANEL_MENU_TEXT}${formats[index]}"
    if [ ! -f "${files[index]}" ] || [ ! -r "${files[index]}" ]; then
      menu_line+="${RED}*${RESET}"
      unavailable=1
      unavailable_list+=" ${formats[index]}"
    fi
    menu_line+="${RESET}  ${DIM}│${RESET}  "
  done
  menu_line+="${PANEL_NUMBER}[5]${RESET} ${PANEL_MENU_TEXT}Voltar${RESET}  ${DIM}│${RESET}  ${PANEL_NUMBER}[0]${RESET} ${PANEL_MENU_TEXT}Sair${RESET}"
  printf '\n'
  panel_header "$title" "$YEL"
  report_panel_fields "${files[0]}"
  panel_divider
  draw_center "${GRAD[3]}" "$PANEL_TITLE" "ABRIR RELATÓRIO"
  if [ "$(vislen "$menu_line")" -gt "$AVAIL" ]; then menu_line="${menu_line//  / }"; fi
  if [ "$(vislen "$menu_line")" -gt "$AVAIL" ]; then
    menu_line="$compact_menu${PANEL_NUMBER}5${RESET}${PANEL_MENU_TEXT}Voltar${RESET} ${PANEL_NUMBER}0${RESET}${PANEL_MENU_TEXT}Sair${RESET}"
    if [ "$unavailable" -eq 1 ]; then
      draw_line "${GRAD[3]}" "$WHITE" "$menu_line"
      draw_paragraph "Indisponíveis:$unavailable_list" "$DIM"
      menu_line=""
      unavailable=0
    fi
  fi
  if [ -n "$menu_line" ]; then draw_line "${GRAD[3]}" "$WHITE" "$menu_line"; fi
  if [ "$unavailable" -eq 1 ]; then
    draw_line "${GRAD[3]}" "$DIM" "* Arquivo indisponível"
  fi
  panel_footer prompt
  while true; do
    if [ "${#feedback[@]}" -gt 0 ]; then
      report_open_feedback "${feedback[0]}" prompt "${feedback[@]:1}"
      input_frame=attached
    elif [ -n "$message" ]; then
      panel_simple --input "OPÇÃO INVÁLIDA" "$message"
      input_frame=attached
    fi
    choice=""
    ask_same_line choice "Escolha: " normal "$input_frame" || return 0
    input_frame=""
    message=""
    feedback=()
    choice=${choice//[[:space:]]/}
    case "${choice,,}" in
      1|json) index=0;;
      2|csv) index=1;;
      3|html) index=2;;
      4|txt) index=3;;
      5|voltar) return 0;;
      0|sair) screen_header; panel_simple "SAINDO" "Obrigado por usar o PDF Easy!"; exit 0;;
      *) message="Opção inválida. Escolha de 1 a 5 ou 0."; continue;;
    esac
    open_report_file "${formats[index]}" "${files[index]}" feedback || true
  done
}
backup_original(){
  local f="$1" name dst
  name=$(stem_of "$f")
  name=$(automatic_output_base "$BACKUP_DIR" "backup-${name:0:16}")
  dst="$BACKUP_DIR/$name.pdf"
  mkdir -p -- "$BACKUP_DIR" || return 1
  publish_pdf "$f" "$dst" || return 1
  LAST_BACKUP="$dst"
  log_info "Backup: $dst"
}
install_py_mod(){ local mod="$1" pipname="$2" aptpkg="$3"; "$PYBIN" -c "import $mod" >/dev/null 2>&1 && return 0; if command -v pip3 >/dev/null 2>&1; then pip3 install --break-system-packages --user "$pipname" >>"$LOG_FILE" 2>&1 || pip3 install --user "$pipname" >>"$LOG_FILE" 2>&1 || true; fi; "$PYBIN" -c "import $mod" >/dev/null 2>&1 && return 0; if [ -n "$aptpkg" ]; then if command -v apt-get >/dev/null 2>&1; then sudo -n true 2>/dev/null && sudo apt-get install -y "$aptpkg" >>"$LOG_FILE" 2>&1 || apt-get install -y "$aptpkg" >>"$LOG_FILE" 2>&1 || true; elif command -v dnf >/dev/null 2>&1; then sudo -n true 2>/dev/null && sudo dnf install -y "python3-$pipname" >>"$LOG_FILE" 2>&1 || dnf install -y "python3-$pipname" >>"$LOG_FILE" 2>&1 || true; elif command -v yum >/dev/null 2>&1; then sudo -n true 2>/dev/null && sudo yum install -y "python3-$pipname" >>"$LOG_FILE" 2>&1 || yum install -y "python3-$pipname" >>"$LOG_FILE" 2>&1 || true; elif command -v pacman >/dev/null 2>&1; then local _low; _low=$(printf '%s' "$pipname" | tr 'A-Z' 'a-z'); sudo -n true 2>/dev/null && sudo pacman -S --noconfirm "python-$_low" >>"$LOG_FILE" 2>&1 || pacman -S --noconfirm "python-$_low" >>"$LOG_FILE" 2>&1 || true; elif command -v zypper >/dev/null 2>&1; then sudo -n true 2>/dev/null && sudo zypper install -y "python3-$pipname" >>"$LOG_FILE" 2>&1 || zypper install -y "python3-$pipname" >>"$LOG_FILE" 2>&1 || true; fi; fi; "$PYBIN" -c "import $mod" >/dev/null 2>&1 && return 0; return 1; }
word_writer(){ command -v libreoffice || command -v soffice; }
word_writer_ready(){
  local writer stage profile rc=1
  writer=$(word_writer) || return 1
  stage=$(mktemp -d -- "$WORK_DIR/writer.XXXXXXXX") || return 1
  profile=$("$PYBIN" -c 'from pathlib import Path; import sys; print(Path(sys.argv[1]).resolve().as_uri())' "$stage/profile")
  if [ -n "$profile" ] && printf '%s\n' 'PDF Easy' > "$stage/teste.txt" &&
     timeout 20 "$writer" "-env:UserInstallation=$profile" --headless --norestore \
       --convert-to 'doc:MS Word 97' --outdir "$stage" "$stage/teste.txt" >>"$LOG_FILE" 2>&1 &&
     [ -s "$stage/teste.doc" ]; then
    rc=0
  fi
  rm -rf -- "$stage"
  return "$rc"
}
install_word_package(){
  local manager="$1" package="$2"
  local -a admin=()
  if [ "$EUID" -ne 0 ] && [ "$manager" != brew ]; then
    command -v sudo >/dev/null 2>&1 || return 1
    admin=(sudo)
  fi
  case "$manager" in
    apt-get)
      if "${admin[@]}" apt-get install -y "$package"; then return 0; fi
      if [ "${word_apt_refreshed:-0}" -ne 0 ]; then return 1; fi
      word_apt_refreshed=1
      "${admin[@]}" apt-get update && "${admin[@]}" apt-get install -y "$package" ;;
    dnf|yum) "${admin[@]}" "$manager" install -y "$package" ;;
    pacman) "${admin[@]}" pacman -S --needed --noconfirm "$package" ;;
    zypper) "${admin[@]}" zypper --non-interactive install "$package" ;;
    apk) "${admin[@]}" apk add "$package" ;;
    brew)
      if [ "$package" = libreoffice ]; then
        [ "$(uname -s)" = Darwin ] && brew install --cask "$package"
      else brew install "$package"; fi ;;
    *) return 1 ;;
  esac
}
prepare_word_tools(){
  local manager="$1" writer_package="" ocr_package="" portuguese="" english="" languages word_apt_refreshed=0
  case "$manager" in
    apt-get) writer_package=libreoffice-writer; ocr_package=tesseract-ocr; portuguese=tesseract-ocr-por; english=tesseract-ocr-eng ;;
    dnf|yum) writer_package=libreoffice-writer; ocr_package=tesseract; portuguese=tesseract-langpack-por; english=tesseract-langpack-eng ;;
    pacman) writer_package=libreoffice-fresh; ocr_package=tesseract; portuguese=tesseract-data-por; english=tesseract-data-eng ;;
    zypper) writer_package=libreoffice-writer; ocr_package=tesseract-ocr; portuguese=tesseract-ocr-traineddata-portuguese; english=tesseract-ocr-traineddata-english ;;
    apk) writer_package=libreoffice-writer; ocr_package=tesseract-ocr; portuguese=tesseract-ocr-data-por; english=tesseract-ocr-data-eng ;;
    brew) writer_package=libreoffice; ocr_package=tesseract; portuguese=tesseract-lang ;;
  esac
  WORD_MISSING=()
  if ! word_writer_ready; then
    if [ -n "$writer_package" ]; then
      install_word_package "$manager" "$writer_package" >>"$LOG_FILE" 2>&1 || log_warn "Falha ao instalar $writer_package."
    fi
    if ! word_writer_ready; then WORD_MISSING+=("LibreOffice-Writer"); fi
  fi
  if ! command -v tesseract >/dev/null 2>&1 && [ -n "$ocr_package" ]; then
    install_word_package "$manager" "$ocr_package" >>"$LOG_FILE" 2>&1 || log_warn "Falha ao instalar $ocr_package."
  fi
  if ! command -v tesseract >/dev/null 2>&1; then WORD_MISSING+=(tesseract); return 0; fi
  languages=$(tesseract --list-langs 2>/dev/null || true)
  if ! printf '%s\n' "$languages" | grep -qx por && [ -n "$portuguese" ]; then
    install_word_package "$manager" "$portuguese" >>"$LOG_FILE" 2>&1 || log_warn "Falha ao instalar $portuguese."
  fi
  if ! printf '%s\n' "$languages" | grep -qx eng && [ -n "$english" ]; then
    install_word_package "$manager" "$english" >>"$LOG_FILE" 2>&1 || log_warn "Falha ao instalar $english."
  fi
  languages=$(tesseract --list-langs 2>/dev/null || true)
  if ! printf '%s\n' "$languages" | grep -qx por; then WORD_MISSING+=("OCR-português"); fi
  if ! printf '%s\n' "$languages" | grep -qx eng; then WORD_MISSING+=("OCR-inglês"); fi
}
setup_environment(){
  local total_steps=6
  local os_id="desconhecido" os_name="Linux" pm="" pm_install="" pm_update=""
  progress_live 1 $total_steps "Etapa 1/6 - Detectando sistema..."
  if [ -f /etc/os-release ]; then . /etc/os-release; os_id="${ID:-linux}"; os_name="${PRETTY_NAME:-$os_id}"; fi
  log_info "Sistema: $os_name ($os_id)"
  progress_live 2 $total_steps "Etapa 2/6 - Detectando gerenciador de pacotes..."
  if command -v apt-get >/dev/null 2>&1; then pm="apt-get"; pm_install="apt-get install -y"; pm_update="apt-get update";
  elif command -v dnf >/dev/null 2>&1; then pm="dnf"; pm_install="dnf install -y"; pm_update="dnf check-update || true";
  elif command -v yum >/dev/null 2>&1; then pm="yum"; pm_install="yum install -y"; pm_update="yum check-update || true";
  elif command -v pacman >/dev/null 2>&1; then pm="pacman"; pm_install="pacman -S --noconfirm"; pm_update="pacman -Sy";
  elif command -v zypper >/dev/null 2>&1; then pm="zypper"; pm_install="zypper install -y"; pm_update="zypper refresh";
  elif command -v apk >/dev/null 2>&1; then pm="apk"; pm_install="apk add"; pm_update="apk update";
  elif command -v brew >/dev/null 2>&1; then pm="brew"; pm_install="brew install"; pm_update="brew update";
  else pm="nenhum"; fi
  log_info "Gerenciador: $pm"
  progress_live 3 $total_steps "Etapa 3/6 - Verificando ferramentas..."
  local found_bin=() missing_bin=() WORD_MISSING=()
  for tt in pdfseparate pdfunite pdfinfo pdftotext pdfimages pdftoppm gs convert qpdf python3 pip3; do if command -v "$tt" >/dev/null 2>&1; then found_bin+=("$tt"); else missing_bin+=("$tt"); fi; done
  for mod in fitz reportlab PIL; do "$PYBIN" -c "import $mod" >/dev/null 2>&1 || missing_bin+=("python:$mod"); done
  if word_writer >/dev/null 2>&1; then found_bin+=("LibreOffice"); else missing_bin+=("LibreOffice-Writer"); fi
  if command -v tesseract >/dev/null 2>&1; then found_bin+=(tesseract); else missing_bin+=(tesseract); fi
  log_info "Encontradas: ${found_bin[*]} | Faltam: ${missing_bin[*]:-nenhum}"
  progress_live 4 $total_steps "Etapa 4/6 - Instalando o que falta..."
  if [ "${#missing_bin[@]}" -gt 0 ] && [ "$pm" != "nenhum" ]; then
    if [ "$pm" = "apt-get" ] && [ "$(id -u)" -eq 0 ]; then $pm_update >>"$LOG_FILE" 2>&1 || true; fi
    for m in "${missing_bin[@]}"; do case "$m" in
      pdfseparate|pdfunite|pdfinfo|pdftotext|pdfimages|pdftoppm) case "$pm" in apt-get) sudo -n true 2>/dev/null && sudo apt-get install -y poppler-utils >>"$LOG_FILE" 2>&1 || apt-get install -y poppler-utils >>"$LOG_FILE" 2>&1 || sudo apt-get install -y poppler-utils >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y poppler-utils >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm poppler >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y poppler-tools >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add poppler >>"$LOG_FILE" 2>&1 || true;; brew) brew install poppler >>"$LOG_FILE" 2>&1 || true;; esac;;
      gs) case "$pm" in apt-get) sudo apt-get install -y ghostscript >>"$LOG_FILE" 2>&1 || apt-get install -y ghostscript >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y ghostscript >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm ghostscript >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y ghostscript >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add ghostscript >>"$LOG_FILE" 2>&1 || true;; brew) brew install ghostscript >>"$LOG_FILE" 2>&1 || true;; esac;;
      convert) case "$pm" in apt-get) sudo apt-get install -y imagemagick >>"$LOG_FILE" 2>&1 || apt-get install -y imagemagick >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y ImageMagick >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm imagemagick >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y ImageMagick >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add imagemagick >>"$LOG_FILE" 2>&1 || true;; brew) brew install imagemagick >>"$LOG_FILE" 2>&1 || true;; esac;;
      qpdf) case "$pm" in apt-get) sudo apt-get install -y qpdf >>"$LOG_FILE" 2>&1 || apt-get install -y qpdf >>"$LOG_FILE" 2>&1 || true;; dnf|yum) sudo "$pm" install -y qpdf >>"$LOG_FILE" 2>&1 || true;; pacman) sudo pacman -S --noconfirm qpdf >>"$LOG_FILE" 2>&1 || true;; zypper) sudo zypper install -y qpdf >>"$LOG_FILE" 2>&1 || true;; apk) sudo apk add qpdf >>"$LOG_FILE" 2>&1 || true;; brew) brew install qpdf >>"$LOG_FILE" 2>&1 || true;; esac;;
      python3|pip3) case "$pm" in apt-get) sudo apt-get install -y python3 python3-pip >>"$LOG_FILE" 2>&1 || apt-get install -y python3 python3-pip >>"$LOG_FILE" 2>&1 || true;; *) true;; esac;;
    esac; done
  fi
  prepare_word_tools "$pm"
  progress_live 5 $total_steps "Etapa 5/6 - Verificando modulos Python..."
  install_py_mod fitz PyMuPDF python3-fitz || true
  install_py_mod reportlab reportlab python3-reportlab || true
  install_py_mod PIL Pillow python3-pil || true
  progress_live 6 $total_steps "Etapa 6/6 - Pronto! Abrindo a tela principal..."
  local still_missing=(); for tt in pdfseparate pdfunite pdfinfo pdftotext pdfimages pdftoppm gs convert qpdf python3 pip3; do command -v "$tt" >/dev/null 2>&1 || still_missing+=("$tt"); done; for mod in fitz reportlab PIL; do "$PYBIN" -c "import $mod" >/dev/null 2>&1 || still_missing+=("python:$mod"); done; still_missing+=("${WORD_MISSING[@]}"); MISSING_AFTER="${still_missing[*]:-nenhum}"
  if [ "${MISSING_AFTER:-nenhum}" != "nenhum" ]; then log_warn "Preparacao terminou com pendencia (so no log): $MISSING_AFTER"; fi
  log_info "Preparacao completa: $os_name | PM: $pm | Pendencias: ${MISSING_AFTER:-nenhum}"
  LAST_OP="Preparacao inicial"
  LAST_DETAIL="Sistema: ${os_name:-?} | Gerenciador: ${pm:-?} | Encontradas: ${found_bin[*]:-nenhum} | Faltam: ${missing_bin[*]:-nenhum} | Pendencias: ${MISSING_AFTER:-nenhum}"
  PDF_FILE="-"; TOTAL=0; FIRST_PAGE=0; LAST_PAGE=0; CUR_OUT_DIR="${OUT_BASE:-}"
  ACTIONS+=("Preparacao inicial concluida")
  write_reports || true
}
# ---------- OPÇÃO 19 - CONVERTER PDF EM .DOC (padrão dos demais) ----------
op19_converter_doc(){
  ask_pdf || return 1
  local writer
  if ! writer=$(word_writer); then
    LAST_DETAIL="LibreOffice Writer indisponível. Consulte as pendências da preparação inicial."
    report_error "$LAST_DETAIL"
    return 1
  fi
  panel_simple --input "19 - CONVERTER PDF EM .DOC" "Origem: ${PDF_FILE##*/}" "Informe a pasta de destino e o nome do novo documento Word."
  ask_out_dir "Nome do novo arquivo .doc" || return 1
  local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" documento)}.doc"
  check_pdf_output "$out" || return 1
  local stage conversion
  stage=$(mktemp -d -- "$WORK_DIR/word.XXXXXXXX") || { report_error "Falha ao preparar a conversão para Word."; return 1; }
  LAST_DETAIL="Converter o PDF em documento Word editável."
  if ! conversion=$("$PYBIN" - "$PDF_FILE" "$stage" "$writer" 2>>"$LOG_FILE" <<'PYWORD'
from pathlib import Path
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile
import fitz
source, folder, writer = sys.argv[1:]
work = Path(folder)
odt = work / "documento.odt"
doc = work / "documento.doc"
mime = "application/vnd.oasis.opendocument.text"
namespaces = {"office": "urn:oasis:names:tc:opendocument:xmlns:office:1.0","text": "urn:oasis:names:tc:opendocument:xmlns:text:1.0","style": "urn:oasis:names:tc:opendocument:xmlns:style:1.0","fo": "urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0","draw": "urn:oasis:names:tc:opendocument:xmlns:drawing:1.0","svg": "urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0","xlink": "http://www.w3.org/1999/xlink","manifest": "urn:oasis:names:tc:opendocument:xmlns:manifest:1.0"}
for prefix, uri in namespaces.items():
    ET.register_namespace(prefix, uri)
def qname(name):
    prefix, local = name.split(":", 1)
    return "{" + namespaces[prefix] + "}" + local
def element(name, parent=None, attributes=None):
    attrs = {qname(k): v for k, v in (attributes or {}).items()}
    return ET.Element(qname(name), attrs) if parent is None else ET.SubElement(parent, qname(name), attrs)
def xml(node):
    return ET.tostring(node, encoding="utf-8", xml_declaration=True)
def text_only(value):
    return re.sub(r"[\x00-\x08\x0b-\x1f\ud800-\udfff\ufffe\uffff]", "", value)
def ocr_text(page, executable, languages):
    if not executable or not languages:
        return ""
    try:
        pix = page.get_pixmap(matrix=fitz.Matrix(300 / 72, 300 / 72), colorspace=fitz.csGRAY)
        result = subprocess.run([executable, "stdin", "stdout", "-l", "+".join(languages)], input=pix.tobytes("png"), capture_output=True, check=True, timeout=90)
        return result.stdout.decode("utf-8", errors="replace")
    except (OSError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"OCR da página {page.number + 1}: {error}", file=sys.stderr)
        return ""
try:
    ocr = shutil.which("tesseract")
    languages = []
    if ocr:
        result = subprocess.run([ocr, "--list-langs"], capture_output=True, text=True, timeout=10)
        available = (result.stdout + result.stderr).splitlines()
        languages = [lang for lang in ("por", "eng") if lang in available]
    content = element("office:document-content", attributes={"office:version": "1.2"})
    styles = element("office:automatic-styles", content)
    page_style = element("style:style", styles, {"style:name": "NovaPagina", "style:family": "paragraph"})
    element("style:paragraph-properties", page_style, {"fo:break-before": "page"})
    body = element("office:text", element("office:body", content))
    manifest = element("manifest:manifest", attributes={"manifest:version": "1.2"})
    element("manifest:file-entry", manifest, {"manifest:full-path": "/", "manifest:media-type": mime})
    element("manifest:file-entry", manifest, {"manifest:full-path": "content.xml", "manifest:media-type": "text/xml"})
    image_count = 0; ocr_count = 0; raster_count = 0
    with fitz.open(source) as pdf, ZipFile(odt, "w", ZIP_DEFLATED) as archive:
        archive.writestr("mimetype", mime, ZIP_STORED)
        def image_frame(parent, pix, width, height):
            if pix.colorspace and pix.colorspace.n > 3:
                pix = fitz.Pixmap(fitz.csRGB, pix)
            filename = f"Pictures/figura-{len(manifest)}.png"
            archive.writestr(filename, pix.tobytes("png"))
            element("manifest:file-entry", manifest, {"manifest:full-path": filename, "manifest:media-type": "image/png"})
            scale = min(1, 440 / max(width, 1), 535 / max(height, 1))
            frame = element("draw:frame", parent, {"draw:name": filename.split("/")[-1], "text:anchor-type": "as-char", "svg:width": f"{max(1, width * scale) / 72:.3f}in", "svg:height": f"{max(1, height * scale) / 72:.3f}in"})
            element("draw:image", frame, {"xlink:href": filename, "xlink:type": "simple", "xlink:show": "embed", "xlink:actuate": "onLoad"})
        for page in pdf:
            before = len(body)
            data = page.get_text("dict", sort=True)
            blocks = data["blocks"]
            native = any(span["text"].strip() for block in blocks if block["type"] == 0 for line in block["lines"] for span in line["spans"])
            if not native and (any(block["type"] == 1 for block in blocks) or page.get_drawings()):
                recognized = ocr_text(page, ocr, languages).strip()
                if recognized:
                    for line in recognized.splitlines():
                        if line.strip():
                            element("text:p", body).text = text_only(line)
                    ocr_count += 1
                else:
                    pix = page.get_pixmap(matrix=fitz.Matrix(2, 2), colorspace=fitz.csRGB)
                    image_frame(element("text:p", body), pix, page.rect.width, page.rect.height)
                    raster_count += 1
            else:
                for block in blocks:
                    if block["type"] == 0:
                        for line in block["lines"]:
                            value = text_only("".join(span["text"] for span in line["spans"]))
                            if value.strip():
                                element("text:p", body).text = value
                    elif block["type"] == 1:
                        x0, y0, x1, y1 = block["bbox"]
                        image_frame(element("text:p", body), fitz.Pixmap(block["image"]), x1 - x0, y1 - y0)
                        image_count += 1
            if len(body) == before:
                element("text:p", body)
            if page.number:
                body[before].set(qname("text:style-name"), "NovaPagina")
        archive.writestr("content.xml", xml(content))
        archive.writestr("META-INF/manifest.xml", xml(manifest))
    subprocess.run([writer, "-env:UserInstallation=" + (work / "profile").resolve().as_uri(), "--headless", "--norestore", "--convert-to", "doc:MS Word 97", "--outdir", str(work.resolve()), str(odt.resolve())], stdout=sys.stderr, stderr=sys.stderr, check=True, timeout=180)
    with doc.open("rb") as result:
        if result.read(8) != bytes.fromhex("D0CF11E0A1B11AE1"):
            raise ValueError("o Writer não gerou um .doc Word 97–2003 válido")
except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as error:
    sys.exit(f"Falha ao converter para .doc: {error}")
print(f"{image_count}|{ocr_count}|{raster_count}")
PYWORD
); then
    rm -rf -- "$stage"
    LAST_DETAIL="Falha ao converter para .doc. Consulte o registro técnico da execução."
    report_error "$LAST_DETAIL"
    return 1
  fi
  if ! publish_pdf "$stage/documento.doc" "$out"; then
    rm -rf -- "$stage"
    LAST_DETAIL="Falha ao salvar o documento Word: $out"
    report_error "$LAST_DETAIL"
    return 1
  fi
  rm -rf -- "$stage"
  local images ocr_pages raster_pages
  IFS='|' read -r images ocr_pages raster_pages <<<"$conversion"
  GENERATED_FILES+=("$out"); FIRST_PAGE=1; LAST_PAGE="$TOTAL"
  LAST_DETAIL="Documento Word 97–2003 gerado a partir de $TOTAL páginas."
  if [ "$ocr_pages" -gt 0 ]; then register_action "Páginas processadas com OCR: $ocr_pages."; fi
  if [ "$raster_pages" -gt 0 ]; then LAST_DETAIL+=" Páginas mantidas como imagem: $raster_pages."; log_warn "$raster_pages páginas não tinham texto reconhecível e foram incluídas como imagem."; fi
  register_action "Conversão PDF → DOC concluída. Imagens incorporadas: $images."
}
# ---------- PDF base ----------
validate_pdf(){
  local input="$1"; if [ -z "$input" ]; then log_error "Caminho vazio."; LAST_DETAIL="ERRO: Caminho vazio."; return 1; fi
  if [ ! -f "$input" ]; then log_error "Arquivo nao encontrado: $input"; LAST_DETAIL="ERRO: Arquivo nao encontrado: $input"; return 1; fi
  if [ ! -r "$input" ]; then log_error "Sem leitura: $input"; LAST_DETAIL="ERRO: Sem leitura: $input"; return 1; fi
  local magic; magic=$(head -c 5 -- "$input" 2>/dev/null|tr -d '\000'||true)
  if [ "$magic" != "%PDF-" ]; then log_error "Assinatura PDF invalida: $input"; LAST_DETAIL="ERRO: Assinatura PDF invalida (nao e PDF ou esta corrompido): $input"; return 1; fi
  local info; info=$(pdfinfo "$input" 2>&1 || true)
  if [ -z "$info" ]; then info=$("$PYBIN" -c "import sys; import fitz; d=fitz.open(sys.argv[1]); print('Encrypted: yes' if d.is_encrypted else 'Encrypted: no'); print(f'Pages: {d.page_count}')" "$input" 2>&1 || true); fi
  local is_enc=0
  if printf '%s' "$info" | grep -qi "incorrect password"; then is_enc=1; fi
  if printf '%s' "$info" | grep -qi "^Encrypted:.*yes"; then is_enc=1; fi
  if [ "$is_enc" -eq 0 ] && printf '%s' "$info" | grep -qi "damaged\|corrupt"; then log_error "PDF corrompido: $input"; log_error "$info"; LAST_DETAIL="ERRO: PDF corrompido ou ilegivel: $input"; return 1; fi
  if [ "$is_enc" -eq 1 ]; then
    log_error "PDF com senha recusado sem pedir senha: $input"; LAST_DETAIL="ERRO: PDF com senha. A criacao nao pede senha. Use a opcao 20 para criar um PDF com senha, ou use um PDF sem senha nas opcoes 1 a 19."
    return 1
  else
    PDF_PASS=""; PDF_ARGS=""
  fi
  PDF_REAL="$(realpath -- "$input" 2>/dev/null||readlink -f -- "$input"||printf '%s' "$input")"
  PDF_FILE="$PDF_REAL"; return 0
}
get_pages(){ local n; n=$(pdfinfo $PDF_ARGS "$1" 2>/dev/null|awk '/^Pages:/{print $2;exit}'); if is_uint "$n" && [ "$n" -gt 0 ]; then printf '%s' "$n"; return 0; fi; n=$("$PYBIN" -c "import sys; import fitz; d=fitz.open(sys.argv[1]); print(d.page_count)" "$1" 2>/dev/null || echo 0); if is_uint "$n"; then printf '%s' "$n"; else printf '0'; fi; }
prep_pdf(){
  validate_pdf "$1" || return 1
  TOTAL=$(get_pages "$PDF_FILE"); if [ "$TOTAL" -lt 1 ]; then report_error "Nao foi possivel ler paginas."; return 1; fi
  FIRST_PAGE=1; LAST_PAGE="$TOTAL"; return 0
}
list_local_pdfs(){ local _seen=""; local _f; for _d in "$PWD" "$OUT_BASE" "$BASE_DIR" "$HOME" "$HOME/pdf-easy" /tmp; do [ -d "$_d" ] || continue; while IFS= read -r _f; do [ -n "$_f" ] || continue; case "$_seen" in *"$_f"*) continue;; esac; _seen="$_seen$_f
"; printf '%s\n' "$_f"; done < <(find "$_d" -maxdepth 3 -type f -iname '*.pdf' 2>/dev/null | sort); done | sort -u; }
list_local_dirs(){ local _seen=""; local _d; for _d in "$PWD" "$OUT_BASE" "$BASE_DIR" "$HOME" "$HOME/pdf-easy" "$HOME/Documentos" "$HOME/Downloads" /tmp; do [ -d "$_d" ] || continue; case " $_seen " in *" $_d "*) continue;; esac; _seen="$_seen $_d"; printf '%s\n' "$_d"; done; for _d in "$PWD"/*; do [ -d "$_d" ] && printf '%s\n' "$_d"; done | sort -u | head -n 30; }
choose_pdf_file(){
  local __out="$1" __label="${2:-PDF}" __pref="${3:-${PREF_DIR:-}}"
  local _defdir="$PWD"; if [ -n "$__pref" ] && [ -d "$__pref" ]; then _defdir="$__pref"; fi
  local _dirs=(); while IFS= read -r _d; do [ -n "$_d" ] && _dirs+=("$_d"); done < <(list_local_dirs)
  local _folder="" _files=()
  while true; do
    local _drows=("Pasta atual: $_defdir" "---" "## PASTAS DISPONIVEIS")
    local _di=1 _dd
    for _dd in "${_dirs[@]}"; do local _ddsp="$_dd"; if [ "${#_ddsp}" -gt $((AVAIL-12)) ]; then _ddsp="...${_dd: -$((AVAIL-15))}"; fi; _drows+=("[$_di] $_ddsp"); _di=$((_di+1)); done
    _drows+=("---" "## COMO ESCOLHER" "Numero: digite o NUMERO DA LISTA ou a pasta completa" "ENTER: usa a pasta atual" "Cancelar: digite 0 para VOLTAR")
    panel_simple --input "PASTA - $__label" "${_drows[@]}"
    local _fin=""; ask_same_line _fin "Pasta (ENTER = atual, 0 = cancelar): " normal attached || return 1
    _fin=$(clean_path "$_fin")
    if [ "$_fin" = "0" ]; then return 1; fi
    _folder="$_defdir"
    if [ -n "$_fin" ]; then
      if is_uint "$_fin" && [ "$_fin" -ge 1 ] 2>/dev/null && [ "$_fin" -le "${#_dirs[@]}" ] 2>/dev/null; then
        _folder="${_dirs[$((10#$_fin - 1))]}"
      else
        _folder="$_fin"
      fi
    fi
    if ! _folder=$(cd -P -- "$_folder" 2>/dev/null && printf '%s' "$PWD"); then
      panel_simple "PASTA INVALIDA" "Nao foi possivel acessar esta pasta." "Escolha outra pasta."
      continue
    fi
    mapfile -d '' -t _files < <(find "$_folder" -maxdepth 1 -xtype f -iname '*.pdf' -print0 2>/dev/null | LC_ALL="$UTF8_LOCALE" sort -z)
    if [ "${#_files[@]}" -eq 0 ]; then panel_simple "SEM PDFs - $__label" "Nenhum PDF em: $_folder" "Escolha outra pasta da lista."; continue; fi
    break
  done
  local _pagemap=""; _pagemap=$("$PYBIN" - "${_files[@]}" <<'PY' 2>/dev/null || true
import sys
try:
    import fitz
    for f in sys.argv[1:]:
        try:
            d=fitz.open(f); print(f"{f}|{d.page_count}"); d.close()
        except Exception:
            print(f"{f}|-")
except Exception:
    for f in sys.argv[1:]:
        print(f"{f}|-")
PY
)
  local _cnum=4 _cpag=7 _ctam=9
  local _carq=$((AVAIL - _cnum - _cpag - _ctam - 9))
  printf '\n'
  panel_header "ARQUIVOS PDF - $__label" "$YEL"
  draw_field "PASTA" "$_folder"
  draw_line "${GRAD[3]}" "$WHITE" "${#_files[@]} arquivos encontrados. NUMERO DA LISTA, NAO E O NUMERO DO MENU"
  draw_line "${GRAD[3]}" "$WHITE" "Digite o NUMERO DA LISTA ou o nome / caminho completo do PDF"
  panel_divider
  local _h_num _h_arq _h_pag _h_tam
  _h_num=$(pad_to "NUM" "$_cnum"); _h_arq=$(pad_to "ARQUIVO" "$_carq"); _h_pag=$(pad_to "PAGINAS" "$_cpag"); _h_tam=$(pad_to "TAMANHO" "$_ctam")
  printf '%s█%s %s%s%s │ %s%s%s │ %s%s%s │ %s%s%s %s█%s\n' "${GRAD[3]}" "$RESET" "$PANEL_TITLE" "$_h_num" "$RESET" "$PANEL_TITLE" "$_h_arq" "$RESET" "$PANEL_TITLE" "$_h_pag" "$RESET" "$PANEL_TITLE" "$_h_tam" "$RESET" "${GRAD[3]}" "$RESET"
  panel_divider
  local _i=1 _f
  for _f in "${_files[@]}"; do
    local _base; _base=$(basename "$_f")
    local _dsp="$_base"; if [ "$(vislen "$_dsp")" -gt "$_carq" ]; then _dsp="...${_base: -$((_carq-3))}"; fi
    local _pg="-"; local _line2; _line2=$(printf '%s' "$_pagemap" | grep -F -- "$_f|" | head -1); [ -n "$_line2" ] && _pg="${_line2##*|}"
    local _bytes=0; _bytes=$(stat -c%s -- "$_f" 2>/dev/null || echo 0)
    local _sz="-"; if [ "$_bytes" -ge 1048576 ]; then _sz="$(awk -v b="$_bytes" 'BEGIN{printf "%.1f MB", b/1048576}')"; elif [ "$_bytes" -ge 1024 ]; then _sz="$((_bytes/1024)) KB"; else _sz="${_bytes} B"; fi
    local _n1 _a1 _p1 _t1
    _n1=$(pad_to "$_i" "$_cnum"); _a1=$(pad_to "$_dsp" "$_carq"); _p1=$(pad_to "$_pg" "$_cpag"); _t1=$(pad_to "$_sz" "$_ctam")
    printf '%s█%s %s%s%s │ %s%s%s │ %s%s%s │ %s%s%s %s█%s\n' "${GRAD[3]}" "$RESET" "$PANEL_LABEL$YEL" "$_n1" "$RESET" "$PANEL_VALUE$WHITE" "$_a1" "$RESET" "$PANEL_VALUE$WHITE" "$_p1" "$RESET" "$PANEL_TITLE" "$_t1" "$RESET" "${GRAD[3]}" "$RESET"
    _i=$((_i+1))
  done
  panel_footer prompt
  local _inp="" _selected input_frame=attached
  while true; do
    ask_same_line _inp "Numero DA LISTA ou nome / caminho .pdf: " normal "$input_frame" || return 1
    input_frame=""
    _inp=$(clean_path "$_inp")
    if is_uint "$_inp" && [ "$_inp" -ge 1 ] 2>/dev/null && [ "$_inp" -le "${#_files[@]}" ] 2>/dev/null; then
      _selected="${_files[$((10#$_inp - 1))]}"
      if [ ! -f "$_selected" ] || [ ! -r "$_selected" ]; then
        panel_simple "PDF INDISPONIVEL" "O arquivo selecionado saiu da pasta ou perdeu a permissao de leitura."
        continue
      fi
      printf -v "$__out" '%s' "$_selected"
      return 0
    fi
    if [ -z "$_inp" ]; then return 1; fi
    if is_uint "$_inp" ]; then panel_simple "NUMERO INVALIDO" "Digite um numero de 1 a ${#_files[@]}." "Ou digite o nome / caminho completo do PDF."; continue; fi
    break
  done
  if [ ! -f "$_inp" ]; then
    local _cand=""; for _cand in "${_files[@]}"; do if [ "$(basename "$_cand")" = "$(basename "$_inp")" ]; then printf -v "$__out" '%s' "$_cand"; return 0; fi; done
    if [ -f "$_folder/$_inp" ]; then printf -v "$__out" '%s' "$_folder/$_inp"; return 0; fi
  fi
  printf -v "$__out" '%s' "$_inp"; return 0
}
choose_dir(){
  local __out="$1"; local _dirs=(); while IFS= read -r _d; do if [ -n "$_d" ] && persistent_path "$_d"; then _dirs+=("$_d"); fi; done < <(list_local_dirs)
  local _rows=("Pasta padrao: $OUT_BASE" "---" "## PASTAS DISPONIVEIS")
  local _maxd=$((AVAIL - 12)); [ "$_maxd" -lt 20 ] && _maxd=20; local _i=1; for _d in "${_dirs[@]}"; do local _dsp="$_d"; if [ "${#_dsp}" -gt "$_maxd" ]; then _dsp="...${_dsp: -$((_maxd-3))}"; fi; _rows+=("[$_i] $_dsp"); _i=$((_i+1)); done
  _rows+=("---" "## COMO ESCOLHER" "Numero: digite o NUMERO DA LISTA ou a pasta completa" "ENTER: usa a pasta padrao" "Cancelar: digite 0 para VOLTAR")
  panel_simple --input "PASTAS LOCAIS - CAMINHO ONDE CRIAR O NOVO ARQUIVO" "${_rows[@]}"
  local _inp=""; ask_same_line _inp "Numero DA LISTA ou pasta completa (ENTER = padrao): " normal attached || return 1
  _inp=$(clean_path "$_inp")
  if [ "$_inp" = "0" ]; then return 1; fi
  if [ -z "$_inp" ]; then printf -v "$__out" '%s' "$OUT_BASE"; return 0; fi
  if is_uint "$_inp" && [ "$_inp" -ge 1 ] 2>/dev/null && [ "$_inp" -le "${#_dirs[@]}" ] 2>/dev/null; then printf -v "$__out" '%s' "${_dirs[$((10#$_inp-1))]}"; return 0; fi
  if [ ! -d "$_inp" ]; then local _cand=""; for _cand in "${_dirs[@]}"; do if [ "$(basename "$_cand")" = "$(basename "$_inp")" ]; then printf -v "$__out" '%s' "$_cand"; return 0; fi; done; for _d in "$PWD" "$HOME" "$HOME/pdf-easy" "$OUT_BASE"; do if [ -d "$_d/$_inp" ]; then printf -v "$__out" '%s' "$_d/$_inp"; return 0; fi; done; fi
  printf -v "$__out" '%s' "$_inp"; return 0
}
ask_out_name(){
  local _label="${1:-Nome do arquivo de saida}"
  OUT_NAME=""; local _n=""; ask_same_line _n "$_label (ENTER = automatico): " || return 1
  _n=$(clean_path "$_n"); _n="${_n%.pdf}"; _n="${_n%.PDF}"
  if [[ "$_n" == */* ]]; then
    report_error "Digite somente o nome do novo arquivo, sem o caminho da pasta."
    return 1
  fi
  if [ -n "$_n" ]; then OUT_NAME="$_n"; fi
}
OUT_NAME=""
ask_pdf(){ local inp=""; choose_pdf_file inp "PDF" || return 1; prep_pdf "$(clean_path "$inp")"; }
ask_range(){
  local a="" b=""; ask a "Pagina inicial X, numero DA PAGINA (1 a $TOTAL): " || return 1; ask b "Pagina final Y, numero DA PAGINA (1 a $TOTAL): " || return 1
  if ! is_uint "$a" || ! is_uint "$b"; then report_error "Pagina invalida."; return 1; fi
  FIRST_PAGE=$((10#$a)); LAST_PAGE=$((10#$b))
  if [ "$FIRST_PAGE" -lt 1 ] || [ "$LAST_PAGE" -gt "$TOTAL" ] || [ "$FIRST_PAGE" -gt "$LAST_PAGE" ]; then report_error "Intervalo invalido. Total=$TOTAL"; return 1; fi
}
ask_single(){ local a=""; ask a "Pagina X, numero DA PAGINA (1 a $TOTAL): " || return 1; if ! is_uint "$a"; then report_error "Pagina invalida."; return 1; fi; FIRST_PAGE=$((10#$a)); LAST_PAGE=$FIRST_PAGE; if [ "$FIRST_PAGE" -lt 1 ] || [ "$FIRST_PAGE" -gt "$TOTAL" ]; then report_error "Pagina fora do total."; return 1; fi; }
ask_out_dir(){
  local _label="${1:-Nome do arquivo de saida}"
  local d=""; choose_dir d || return 1
  d=$(clean_path "$d"); if [ -z "$d" ]; then d="$OUT_BASE"; fi
  prepare_output_dir "$d" || return 1
  CUR_OUT_DIR="$d"
  ask_out_name "$_label"
}
ask_pdf_destination(){
  local destination="" filename="" input_frame="${1:-}" extension="${2:-PDF}"
  while [ -z "$destination" ]; do
    ask_same_line destination "Caminho da pasta de destino: " normal "$input_frame" || return 1
    input_frame=""
    destination=$(clean_path "$destination")
    [ "$destination" = "0" ] && return 1
  done
  while true; do
    if [ "$extension" = DOC ]; then
      ask_same_line filename "Nome do novo arquivo .doc: " || return 1
    else
      ask_same_line filename "Nome do novo arquivo PDF: " || return 1
    fi
    filename=$(clean_path "$filename")
    [ "$filename" = "0" ] && return 1
    if [[ "${filename,,}" == *."${extension,,}" ]]; then filename=${filename%.*}; fi
    case "$filename" in
      ''|.|..|*/*) panel_simple "NOME INVALIDO" "Digite somente o nome do arquivo.";;
      *) break;;
    esac
  done
  prepare_output_dir "$destination" || return 1
  CUR_OUT_DIR="$destination"
  OUT_NAME="$filename"
}
stem_of(){ local n; n=$(basename -- "$1"); n="${n%.*}"; printf '%s' "$n"|tr -c '[:alnum:]._-' '_'; }
automatic_output_base(){
  local directory="$1" prefix="$2" root name existing suffix=1
  root="$prefix-$(date '+%Y%m%d-%H%M%S')"
  name="$root"
  while true; do
    for existing in "$directory/$name".* "$directory/$name"-*; do
      if [ -e "$existing" ] || [ -L "$existing" ]; then break; fi
    done
    if [ ! -e "$existing" ] && [ ! -L "$existing" ]; then printf '%s' "$name"; return; fi
    suffix=$((suffix+1))
    printf -v name '%s-r%02d' "$root" "$suffix"
  done
}
prepare_output_dir(){
  if ! persistent_path "$1"; then
    report_error "Escolha uma pasta de saida fora de /tmp: $1"
    return 1
  fi
  if ! mkdir -p -- "$1"; then report_error "Falha ao criar pasta: $1"; return 1; fi
}
check_pdf_output(){
  if ! persistent_path "$1"; then
    LAST_DETAIL="O arquivo de saída deve ficar fora de /tmp: $1"
    report_error "$LAST_DETAIL"
    return 1
  fi
  if [ -e "$1" ] || [ -L "$1" ]; then
    LAST_DETAIL="O arquivo de saída já existe: $1"
    report_error "$LAST_DETAIL"
    return 1
  fi
}
publish_pdf(){
  persistent_path "$2" || return 1
  "$PYBIN" - "$1" "$2" <<'PYPUBLISH' >>"$LOG_FILE" 2>&1
import os
import shutil
import sys
source, target = sys.argv[1:]
created = False
try:
    with open(source, "rb") as original, open(target, "xb") as output:
        created = True
        shutil.copyfileobj(original, output)
except OSError as error:
    if created:
        os.unlink(target)
    sys.exit(f"Falha ao publicar o PDF: {error}")
PYPUBLISH
}
# ---------- Relatorios ----------
write_reports(){
  local result_code="${1:-0}" base item
  REPORT_SEQ=$(( ${REPORT_SEQ:-0} + 1 ))
  LAST_JSON=""; LAST_HTML=""; LAST_CSV=""; LAST_TXT=""
  if ! base=$(
    "$PYBIN" - "$REPORT_DIR" "$SESSION_ID" "$REPORT_SEQ" "$PROG" "$PROG_VERSION" "$AUTHOR" "$LAST_OP" "$LAST_DETAIL" \
      "$PDF_FILE" "$CUR_OUT_DIR" "$TOTAL" "$FIRST_PAGE" "$LAST_PAGE" "$WARNINGS" "$ERRORS" "$result_code" \
      "${REPORT_STARTED_AT:-$START_TS}" "${OP_LOG_START:-0}" "$LOG_FILE" \
      "${#GENERATED_FILES[@]}" "${#ACTIONS[@]}" 2>>"$LOG_FILE" 3< <(
        for item in "${GENERATED_FILES[@]}" "${ACTIONS[@]}"; do printf '%s\0' "$item"; done
      ) <<'PYWRITE'
import csv
import errno
from datetime import datetime
from html import escape
import json
import os
from pathlib import Path
import re
import shutil
import sys
from tempfile import TemporaryDirectory
import time
import unicodedata
(directory, session, sequence, program, version, author, operation, detail, source, destination, total, first, last, warnings, errors, result_code, started, log_start, log_path, generated_count, action_count) = sys.argv[1:]
total, first, last, warnings, errors, result_code = map(int, (total, first, last, warnings, errors, result_code))
generated_count, action_count = int(generated_count), int(action_count)
with os.fdopen(3, "rb") as stream:
    items = [os.fsdecode(item) for item in stream.read().split(b"\0")]
generated = items[:generated_count]
actions = items[generated_count:generated_count + action_count]
def slug(value):
    plain = unicodedata.normalize("NFKD", value.casefold()).encode("ascii", "ignore").decode()
    words = re.findall(r"[a-z0-9]+", plain)
    prefix = "-".join(words[:3])
    return prefix[:20].rstrip("-")
now = datetime.now().astimezone()
timestamp = now.strftime("%Y-%m-%d %H:%M:%S")
prefix = f"report-{slug(operation) or 'execucao'}-{now:%Y%m%d-%H%M%S}"
index = int(sequence)
while True:
    identifier = f"{prefix}-{index:03d}"
    if not any(os.path.lexists(Path(directory) / f"{identifier}.{ext}") for ext in ("txt", "html", "csv", "json")):
        break
    index += 1
status = "Concluída"
status_class = "good"
if result_code:
    status, status_class = "Não concluída", "failed"
elif errors or warnings:
    status, status_class = "Concluída com ocorrências", "warn"
log = []
if os.path.isfile(log_path):
    with open(log_path, encoding="utf-8", errors="replace") as stream:
        log = [line.rstrip("\n") for index, line in enumerate(stream) if index >= int(log_start)]
if not detail and result_code:
    detail = next((line.split(" | ", 2)[-1] for line in reversed(log) if re.search(r"\|\s*ERROR\s*\|", line)), "")
record = {"programa": program, "versao": version, "autor": author, "licenca": "MIT", "sessao": session, "data": timestamp, "duracao_seg": max(0, int(time.time()) - int(started)), "relatorio": identifier, "operacao": operation, "estado": status, "codigo_saida": result_code, "detalhe": detail, "arquivo": source, "total_paginas": total, "inicio": first, "fim": last, "pasta_saida": destination, "alertas": warnings, "erros": errors, "gerados": generated, "acoes": actions, "log": log}
summary = [("Operação", operation), ("Estado", status), ("Data", timestamp), ("Duração", f"{record['duracao_seg']} s")]
if detail:
    summary.append(("Detalhe", detail))
if source and source != "-":
    summary.append(("Arquivo de origem", source))
if first > 0 and last >= first:
    summary.append(("Páginas selecionadas", str(first) if first == last else f"{first} a {last}"))
if total > 0:
    summary.append(("Total de páginas", total))
if destination:
    summary.append(("Pasta de saída", destination))
def render_text():
    lines = [f"{program} {version} | Relatório de execução", "", "RESUMO"]
    lines.extend(f"{label}: {value}" for label, value in summary)
    lines.extend([f"Alertas: {warnings} | Erros: {errors}", "", f"ARQUIVOS GERADOS ({len(generated)})"])
    lines.extend(f"- {path}" for path in generated)
    if not generated:
        lines.append("Nenhum arquivo gerado.")
    if actions:
        lines.extend(["", "AÇÕES", *(f"- {action}" for action in actions)])
    if log:
        lines.extend(["", "REGISTRO TÉCNICO", *log])
    lines.extend(["", f"Relatório: {identifier}", f"Sessão: {session} | {author} | Licença MIT"])
    return "\n".join(lines) + "\n"
def render_csv(stream):
    writer = csv.writer(stream)
    writer.writerow(("secao", "campo", "valor"))
    def row(section, field, value):
        value = str(value)
        if value.lstrip().startswith(("=", "+", "-", "@")):
            value = chr(39) + value
        writer.writerow((section, field, value))
    for field, value in record.items():
        if not isinstance(value, list):
            row("execucao", field, value)
    for field, values in (("arquivos_gerados", generated), ("acoes", actions), ("log", log)):
        for index, value in enumerate(values, 1):
            row(field, index, value)
def render_html():
    fields = "".join(f"<tr><th>{escape(label)}</th><td>{escape(str(value))}</td></tr>" for label, value in summary)
    files = "".join(f"<li><code>{escape(path)}</code></li>" for path in generated)
    files = f"<ol>{files}</ol>" if files else "<p>Nenhum arquivo gerado nesta execucao.</p>"
    action_items = "".join(f"<li>{escape(action)}</li>" for action in actions)
    action_section = f"<section class=\"panel\"><h2>Acoes registradas</h2><ul>{action_items}</ul></section>" if actions else ""
    tech = escape("\n".join(log))
    log_section = f"<section class=\"panel\"><h2>Registro tecnico</h2><p>{len(log)} linhas</p><pre>{tech}</pre></section>" if log else ""
    report_links = "".join(f'<a href="{escape(identifier)}.{extension}"{current}>{extension.upper()}</a>' for extension, current in (("json", ""), ("csv", ""), ("html", ' aria-current="page"'), ("txt", "")))
    return """<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Relatorio de execucao | PDF Easy</title><style>body{font-family:Arial,Helvetica,sans-serif;background:#0f1115;color:#e6e6e6;margin:0;padding:24px}main{max-width:1200px;margin:0 auto;background:#1a1d24;border:1px solid #333;border-radius:8px;overflow:hidden}header{background:#11141a;color:#fff;text-align:center;padding:24px 16px}header h1{margin:0;font-size:28px}header p{margin:6px 0 0;color:#cfcfcf}section.panel{margin:20px;padding:16px;border:1px solid #333;border-radius:6px;background:#20242e}h2{text-align:center;color:#fff}table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:8px;border-bottom:1px solid #333;vertical-align:top}th{width:220px;background:#262a35;color:#fff}td code{color:#ffd76a}a{color:#7cc4ff}pre{white-space:pre-wrap;word-break:break-word;background:#0b0d11;color:#f5f5f5;padding:12px;border-radius:6px;overflow:auto}footer{text-align:center;padding:16px;border-top:1px solid #333;color:#cfcfcf}footer a{margin:0 8px;color:#7cc4ff}</style></head><body><main>""" + f"""<header><h1>{escape(program)}</h1><p>PDF Easy {escape(version)} &middot; Autor: Everaldo Costa Silva &middot; Licenca MIT</p><p>{escape(operation)}</p></header><section class="panel"><h2>Resumo da execucao</h2><p><strong>Estado:</strong> {escape(status)} &middot; <strong>Data:</strong> {escape(timestamp)}</p><table>{fields}</table></section><section class="panel"><h2>Arquivos gerados</h2>{files}</section>{action_section}{log_section}<footer><p>Relatorios: {report_links}</p><p>PDF Easy &middot; Everaldo Costa Silva &middot; Licenca MIT</p></footer></main></body></html>"""

root = Path(directory)
published = []
try:
    with TemporaryDirectory(prefix=".relatorio-", dir=root) as temporary:
        stage = Path(temporary)
        (stage / "txt").write_text(render_text(), encoding="utf-8", errors="replace")
        (stage / "html").write_text(render_html(), encoding="utf-8", errors="replace")
        with (stage / "csv").open("w", encoding="utf-8", errors="replace", newline="") as stream:
            render_csv(stream)
        (stage / "json").write_text(json.dumps(record, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", errors="backslashreplace")
        for extension in ("txt", "html", "csv", "json"):
            target = root / f"{identifier}.{extension}"
            staged = stage / extension
            try:
                os.link(staged, target)
            except OSError as error:
                if error.errno not in (errno.EOPNOTSUPP, errno.EPERM, errno.ENOSYS):
                    raise
                with target.open("xb") as output, staged.open("rb") as original:
                    published.append(target)
                    shutil.copyfileobj(original, output)
            else:
                published.append(target)
except OSError as error:
    for target in reversed(published):
        target.unlink()
    sys.exit(f"Falha ao gravar o relatório: {error}")
print(root / identifier)
PYWRITE
  ); then
    log_error "Nao foi possivel gravar os relatorios de $LAST_OP."
    return 1
  fi
  LAST_JSON="$base.json"; LAST_HTML="$base.html"; LAST_CSV="$base.csv"; LAST_TXT="$base.txt"
  log_info "Relatorios: $base.{json,html,csv,txt}"
}
run_op(){
  GENERATED_FILES=(); ACTIONS=(); WARNINGS=0; ERRORS=0
  LAST_OP="$1"; LAST_DETAIL=""; shift
  PDF_FILE=""; PDF_REAL=""; TOTAL=0; FIRST_PAGE=0; LAST_PAGE=0; CUR_OUT_DIR=""
  local REPORT_STARTED_AT OP_LOG_START rc=0
  REPORT_STARTED_AT=$(date +%s)
  OP_LOG_START=$(wc -l < "$LOG_FILE" 2>/dev/null || echo 0)
  screen_header
  "$@" 2>>"$LOG_FILE" || rc=$?
  if write_reports "$rc"; then
    report_open_menu "${LAST_JSON%.json}" "RESULTADO  •  RELATORIOS"
  else
    panel_simple "RESULTADO" "Operacao: $LAST_OP" "${LAST_DETAIL:-Confira o registro da execucao.}" "Arquivos gerados: ${#GENERATED_FILES[@]}" "Nao foi possivel gravar os relatorios."
    local choice=""
    ask_same_line choice "5 VOLTAR - 0 SAIR: " || return "$rc"
    if [ "$choice" = 0 ]; then screen_header; panel_simple "SAINDO" "Obrigado por usar o PDF Easy!"; exit 0; fi
  fi
  return "$rc"
}
op18_ler_relatorios(){
  screen_header
  local -a files=() rows=()
  local f
  while IFS= read -r -d '' f; do files+=("$f"); done < <(find "$REPORT_DIR" -maxdepth 1 -type f -name 'report-*.json' -printf '%T@ %p\0' | sort -znr | head -z -n 20 | cut -z -d ' ' -f 2-)
  if [ "${#files[@]}" -eq 0 ]; then
    panel_simple "SEM RELATORIOS" "Nenhum relatorio criado ainda." "Execute uma opcao que gere relatorios."
    local _pause=""
    ask_same_line _pause "Pressione ENTER para voltar: " || true
    return 0
  fi
  mapfile -t rows < <("$PYBIN" - "${files[@]}" <<'PYLIST'
import json
from pathlib import Path
import sys
import unicodedata
def readable(value):
    return " ".join("".join(" " if unicodedata.category(c).startswith("C") else c for c in str(value)).split())
for index, filename in enumerate(sys.argv[1:], 1):
    path = Path(filename)
    try:
        with path.open(encoding="utf-8-sig") as stream:
            metadata = json.load(stream)
    except (OSError, ValueError):
        metadata = {}
    if not isinstance(metadata, dict):
        metadata = {}
    timestamp = readable(metadata.get("data") or "")
    operation = readable(metadata.get("operacao") or path.stem)
    print(f"LISTA {index} - {timestamp + '  •  ' if timestamp else ''}{operation}")
PYLIST
  )
  panel_simple --input "RELATORIOS DISPONIVEIS (mais recentes primeiro)" "${rows[@]}"
  local sel=""
  ask_same_line sel "Numero DA LISTA do relatorio (0 = voltar, NAO e numero do menu): " normal attached || return 0
  if ! is_uint "$sel" || ! [ "$sel" -ge 1 ] 2>/dev/null || ! [ "$sel" -le "${#files[@]}" ] 2>/dev/null; then return 0; fi
  report_open_menu "${files[$((10#$sel-1))]%.json}" "18 - LER RELATORIOS  •  ABRIR FORMATOS"
}
output_page_number(){
  if [ -n "$OUT_NAME" ]; then printf '%06d' "$1"; else printf '%03d' "$1"; fi
}
separate_pdf_selection(){
  local first="$1" last="$2" step="$3" base="$4" multiple="${5:-1}" page tmp target rc=0
  local -a targets=() pages=()
  for ((page=first; page<=last; page+=step)); do
    target="$CUR_OUT_DIR/$base.pdf"
    if [ "$multiple" -eq 1 ]; then target="$CUR_OUT_DIR/$base-$(output_page_number "$page").pdf"; fi
    check_pdf_output "$target" || return 1
    pages+=("$page")
    targets+=("$target")
  done
  tmp=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX") || { report_error "Falha ao preparar a separacao do PDF."; return 1; }
  if [ "${#pages[@]}" -gt 0 ]; then
    if [ "$step" -eq 1 ] && ! pdfseparate $PDF_ARGS -f "$first" -l "$last" "$PDF_FILE" "$tmp/%d.pdf" >>"$LOG_FILE" 2>&1; then
      report_error "Falha ao separar as paginas do PDF. Consulte o registro tecnico."
      rc=1
    fi
    if [ "$rc" -eq 0 ]; then
      local i
      for i in "${!pages[@]}"; do
        page="${pages[i]}"
        if [ "$step" -ne 1 ] && ! pdfseparate $PDF_ARGS -f "$page" -l "$page" "$PDF_FILE" "$tmp/%d.pdf" >>"$LOG_FILE" 2>&1; then
          report_error "Falha ao separar a pagina $page."
          rc=1
          break
        fi
        if publish_pdf "$tmp/$page.pdf" "${targets[i]}"; then
          GENERATED_FILES+=("${targets[i]}")
          rm -f -- "$tmp/$page.pdf"
        else
          report_error "Falha ao salvar a pagina $page: ${targets[i]}"
          rc=1
          break
        fi
      done
    fi
  fi
  rm -rf -- "$tmp"
  return "$rc"
}
op1_separar_todas(){
  ask_pdf || return 1
  panel_simple --input "01 - SEPARAR TODAS AS PAGINAS" "Origem: ${PDF_FILE##*/}" "Total: $TOTAL paginas" "Informe a pasta de destino e o prefixo dos arquivos .pdf." "Arquivos gerados: PREFIXO-01.pdf, PREFIXO-02.pdf, ..."
  ask_out_dir "Prefixo dos arquivos .pdf (ENTER = automatico)" || return 1
  local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" pag)}"
  LAST_DETAIL="Separar todas as paginas com pdfseparate em $CUR_OUT_DIR"
  separate_pdf_selection 1 "$TOTAL" 1 "$base" || return 1
  FIRST_PAGE=1; LAST_PAGE="$TOTAL"
  register_action "Op1 separar todas: ${#GENERATED_FILES[@]} arquivos"
}
op2_intervalo(){
  ask_pdf || return 1; ask_range || return 1; ask_out_dir "Prefixo dos arquivos separados" || return 1
  local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" intervalo)}"
  LAST_DETAIL="Intervalo $FIRST_PAGE a $LAST_PAGE com pdfseparate"
  separate_pdf_selection "$FIRST_PAGE" "$LAST_PAGE" 1 "$base" || return 1
  register_action "Op2 intervalo $FIRST_PAGE-$LAST_PAGE"
}
op3_extrair_uma(){
  ask_pdf || return 1; ask_single || return 1; ask_out_dir "Nome do novo arquivo" || return 1
  local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" pag)}"
  LAST_DETAIL="Extrair pagina $FIRST_PAGE"
  separate_pdf_selection "$FIRST_PAGE" "$LAST_PAGE" 1 "$base" 0 || return 1
  register_action "Op3 extrair pagina $FIRST_PAGE"
}
op_pares_impares(){
  local modo="$1"; ask_pdf || return 1; ask_out_dir "Prefixo dos arquivos" || return 1
  local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" "${modo,,}")}" start=2
  if [ "$modo" = IMPARES ]; then start=1; fi
  LAST_DETAIL="Extrair paginas $modo de 1 a $TOTAL"
  separate_pdf_selection "$start" "$TOTAL" 2 "$base" || return 1
  FIRST_PAGE=1; LAST_PAGE="$TOTAL"
  register_action "Op $modo: ${#GENERATED_FILES[@]} paginas"
}
op6_texto_para_pdf(){
  local source="" page_input=""
  panel_simple "06 - EXTRAIR TEXTO E CRIAR PDF" "Informe o caminho do PDF ou pressione ENTER para escolher na lista." "Digite 0 para voltar."
  while true; do
    ask_same_line source "Caminho do PDF de origem (ENTER = lista): " || return 1
    source=$(clean_path "$source")
    if [ "$source" = "0" ]; then return 1; fi
    if [ -z "$source" ] || [ -d "$source" ]; then
      choose_pdf_file source "PDF" "$source" || return 1
    fi
    if prep_pdf "$source"; then break; fi
    panel_simple "PDF INVALIDO" "${LAST_DETAIL:-Nao foi possivel ler este PDF.}"
  done
  while true; do
    ask_same_line page_input "Numero da pagina (1 a $TOTAL, 0 volta): " || return 1
    page_input=$(trim "$page_input")
    if [ "$page_input" = "0" ]; then return 1; fi
    if is_uint "$page_input" && [ "$page_input" -ge 1 ] 2>/dev/null && [ "$page_input" -le "$TOTAL" ] 2>/dev/null; then
      FIRST_PAGE=$((10#$page_input)); LAST_PAGE="$FIRST_PAGE"; break
    fi
    panel_simple "PAGINA INVALIDA" "Informe um numero de 1 a $TOTAL."
  done
  panel_simple --input "06 - SALVAR PDF DE TEXTO" "Pagina selecionada: $FIRST_PAGE" "Informe a pasta de destino e o nome do novo arquivo." "Digite 0 em qualquer campo para voltar."
  ask_pdf_destination attached || return 1
  local out="$CUR_OUT_DIR/$OUT_NAME.pdf"
  local method
  if ! method=$("$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$out" 2>&1 <<'PYTEXT'
import errno, os, re, shutil, subprocess, sys, tempfile, textwrap, unicodedata
from pathlib import Path
import fitz
source, page_number, target = sys.argv[1:]
try:
    mode = "texto selecionavel"
    with fitz.open(source) as document:
        page = document[int(page_number) - 1]
        text = page.get_text(sort=True)
        image_blocks = page.get_image_info()
        needs_ocr = bool(image_blocks) or (not text.strip() and bool(page.get_drawings()))
        if needs_ocr:
            ocr = shutil.which("tesseract")
            if not ocr:
                sys.exit("A pagina contem imagens. Instale o Tesseract e o idioma portugues para analisar seu texto.")
            listed = subprocess.run([ocr, "--list-langs"], capture_output=True, text=True, check=True, timeout=10)
            listing = listed.stdout + listed.stderr
            match = re.search(r'List of available languages in "([^"]+)"', listing)
            tessdata = match.group(1) if match else os.environ.get("TESSDATA_PREFIX")
            available = set(listing.splitlines())
            languages = [lang for lang in ("por", "eng") if lang in available]
            if not languages:
                sys.exit("Instale o idioma por ou eng para o Tesseract.")
            if text.strip():
                if not tessdata:
                    sys.exit("O diretorio do Tesseract nao foi localizado. Configure TESSDATA_PREFIX.")
                textpage = page.get_textpage_ocr(language="+".join(languages), dpi=300, full=False, tessdata=tessdata)
                text = page.get_text(textpage=textpage, sort=True)
            else:
                image = page.get_pixmap(dpi=300, colorspace=fitz.csGRAY)
                result = subprocess.run([ocr, "stdin", "stdout", "-l", "+".join(languages)], input=image.tobytes("png"), stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True, timeout=90)
                text = result.stdout.decode("utf-8")
            mode = "OCR " + "+".join(languages)
        else:
            converter = shutil.which("pdftotext")
            if converter:
                result = subprocess.run([converter, "-f", page_number, "-l", page_number, "-enc", "UTF-8", "-nopgbrk", os.path.abspath(source), "-"], stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
                if result.returncode == 0:
                    extracted = result.stdout.decode("utf-8")
                    if extracted.strip():
                        text = extracted
    text = unicodedata.normalize("NFC", text)
    text = "".join(char for char in text if char in "\n\t" or not unicodedata.category(char).startswith("C"))
    if not text.strip():
        sys.exit("Nao foi encontrado texto nesta pagina.")
    fonts = []
    fc_match = shutil.which("fc-match")
    if fc_match:
        result = subprocess.run([fc_match, "-f", "%{file}", "DejaVu Sans Mono"], capture_output=True, text=True)
        if result.returncode == 0 and Path(result.stdout).is_file():
            fonts.append(fitz.Font(fontfile=result.stdout))
    fonts.extend((fitz.Font("helv"), fitz.Font("cjk")))
    font_size = 10
    glyphs = {}
    for char in set("".join(text.expandtabs(4).splitlines())):
        font = next((font for font in fonts if font.has_glyph(ord(char))), None)
        if font is None:
            sys.exit(f"A fonte disponivel nao cobre o caractere U+{ord(char):04X}.")
        glyphs[char] = (font, font.text_length(char, fontsize=font_size))
    with tempfile.TemporaryDirectory(dir=Path(target).parent) as stage, fitz.open() as output:
        page = output.new_page()
        writer = fitz.TextWriter(page.rect)
        y = 52
        columns = int((page.rect.width - 88) / max(width for _, width in glyphs.values()))
        for original_line in text.expandtabs(4).splitlines():
            lines = textwrap.wrap(original_line, width=columns, break_on_hyphens=False) or [""]
            for line in lines:
                if y > page.rect.height - 44:
                    writer.write_text(page)
                    page = output.new_page()
                    writer = fitz.TextWriter(page.rect)
                    y = 52
                x = 44
                start = 0
                while start < len(line):
                    font = glyphs[line[start]][0]
                    end = start + 1
                    while end < len(line) and glyphs[line[end]][0] is font:
                        end += 1
                    run = line[start:end]
                    writer.append((x, y), run, font=font, fontsize=font_size)
                    x += sum(glyphs[char][1] for char in run)
                    start = end
                y += 14
        writer.write_text(page)
        staged = Path(stage) / "texto.pdf"
        output.save(staged, garbage=4, deflate=True)
        try:
            os.link(staged, target)
        except OSError as exc:
            if exc.errno not in (errno.EOPNOTSUPP, errno.EPERM, errno.EXDEV, errno.ENOSYS):
                raise
            with open(target, "xb") as destination:
                try:
                    with staged.open("rb") as original:
                        shutil.copyfileobj(original, destination)
                    destination.flush()
                except BaseException:
                    os.unlink(target)
                    raise
    print(mode)
except FileExistsError:
    sys.exit("Ja existe um PDF com esse nome na pasta escolhida.")
except (OSError, RuntimeError, ValueError, subprocess.SubprocessError) as exc:
    sys.exit(f"Falha ao extrair o texto ou criar o PDF: {exc}")
PYTEXT
); then
    LAST_DETAIL="Falha ao extrair texto da pagina $FIRST_PAGE."
    report_error "${method:-$LAST_DETAIL}"
    return 1
  fi
  GENERATED_FILES+=("$out")
  LAST_DETAIL="Texto da pagina $FIRST_PAGE gravado em PDF ($method)."
  register_action "Op6 texto -> PDF $out"
}
op7_imagens(){
  ask_pdf || return 1; ask_range || return 1
  local _d=""; choose_dir _d || return 1; _d=$(clean_path "$_d"); if [ -z "$_d" ]; then _d="$OUT_BASE"; fi
  prepare_output_dir "$_d" || return 1
  CUR_OUT_DIR="$_d"; OUT_NAME=""
  panel_simple "PREFIXO DOS ARQUIVOS" "Deixe prefixo e nome em branco para usar imagem + data + sequência." "Digite 00000000*.pdf para criar 00000001.pdf, 00000002.pdf..." "O * vira o numero da sequencia, sempre com 8 digitos." "Ex: 00000000*.pdf + fotos = fotos-00000001.pdf"
  local _prefixo_raw=""; ask_same_line _prefixo_raw "Prefixo (ENTER = automático): " || return 1
  _prefixo_raw=$(clean_path "$_prefixo_raw")
  local _nome_raw=""; ask_same_line _nome_raw "Nome base (ex: fotos, ENTER = sem nome): " || return 1
  _nome_raw=$(clean_path "$_nome_raw")
  local _pfx="$_prefixo_raw"; _pfx="${_pfx%.pdf}"; _pfx="${_pfx%.PDF}"; _pfx="${_pfx//\*/}"; _pfx="${_pfx// /}"; _pfx="${_pfx%-}"; _pfx="${_pfx%_}"
  local _nome="$_nome_raw"; _nome="${_nome%.pdf}"; _nome="${_nome%.PDF}"; _nome="${_nome//\*/}"; _nome="${_nome// /}"
  local _width=8; local _pfx_text=""
  if [ -n "$_pfx" ]; then
    if [[ "$_pfx" =~ ^0+$ ]]; then _width=${#_pfx}; [ "$_width" -lt 4 ] && _width=8; else _pfx_text="$_pfx"; fi
  fi
  local _base=""; if [ -n "$_nome" ]; then _base="$_nome"; elif [ -n "$_pfx_text" ]; then _base="$_pfx_text"; fi
  if [ -n "$_nome" ] && [ -n "$_pfx_text" ] && [ "$_nome" != "$_pfx_text" ]; then _base="${_nome}-${_pfx_text}"; fi
  if [ -z "$_pfx" ] && [ -z "$_nome" ]; then _base=$(automatic_output_base "$CUR_OUT_DIR" imagem); _width=3; fi
  if [[ "$_base" == */* ]]; then report_error "Digite somente o nome ou o prefixo dos arquivos."; return 1; fi
  local _pyout=""
  _pyout=$("$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$CUR_OUT_DIR" "$_base" "$_width" <<'PY' 2>>"$LOG_FILE"
import sys, os
try:
    import fitz
except Exception:
    try:
        import subprocess as _sp
        _sp.run([sys.executable, "-m", "pip", "install", "--user", "-q", "PyMuPDF"], timeout=120)
        import fitz
    except Exception as e:
        print(f"ERRO|PyMuPDF ausente e nao foi possivel instalar: {e}")
        sys.exit(3)
src, first, last, outdir, base, width = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4], sys.argv[5], int(sys.argv[6])
try:
    doc = fitz.open(src)
except Exception as e:
    print(f"ERRO|Nao foi possivel abrir o PDF: {e}")
    sys.exit(2)
os.makedirs(outdir, exist_ok=True)
occ = []
for pno in range(first-1, min(last, doc.page_count)):
    page = doc[pno]
    try:
        lst = page.get_images(full=True)
    except Exception:
        lst = []
    if not lst:
        try:
            info = page.get_image_info(xrefs=True)
            for it in info:
                if it.get("xref"):
                    lst.append((it["xref"],))
        except Exception:
            pass
    for im in lst:
        xref = im[0]
        if not xref:
            continue
        try:
            d = doc.extract_image(xref)
            occ.append((pno, xref, d["image"], d["width"], d["height"]))
        except Exception:
            try:
                pix = fitz.Pixmap(doc, xref)
                if pix.n - pix.alpha > 4:
                    pix = fitz.Pixmap(fitz.csRGB, pix)
                occ.append((pno, xref, pix.tobytes("png"), pix.width, pix.height))
            except Exception as e2:
                print(f"AVISO|Imagem xref {xref} da pagina {pno+1} nao pode ser lida: {e2}")
used_fallback = False
if not occ:
    used_fallback = True
    for pno in range(first-1, min(last, doc.page_count)):
        page = doc[pno]
        pix = page.get_pixmap(dpi=150)
        occ.append((pno, 0, pix.tobytes("png"), pix.width, pix.height))
def output_name(number):
    seq = f"{number:0{width}d}"
    return os.path.join(outdir, f"{base}-{seq}.pdf" if base else f"{seq}.pdf")
for number in range(1, len(occ) + 1):
    target = output_name(number)
    if os.path.lexists(target):
        print(f"ERRO|O arquivo de saída já existe: {target}")
        sys.exit(1)
n = 0
for (pno, xref, blob, w, h) in occ:
    n += 1
    out = output_name(n)
    try:
        nd = fitz.open()
        pw = max(72.0, w * 72.0 / 150.0)
        ph = max(72.0, h * 72.0 / 150.0)
        npage = nd.new_page(width=pw, height=ph)
        npage.insert_image(fitz.Rect(0, 0, pw, ph), stream=blob)
        with open(out, "xb") as destination:
            try:
                nd.save(destination, garbage=4, deflate=True)
                destination.flush()
            except Exception:
                os.unlink(out)
                raise
        nd.close()
        print(f"OK|{out}|pagina={pno+1}")
    except Exception as e:
        print(f"ERRO|Nao foi possivel criar {out}: {e}")
print(f"TOTAL|{n}|fallback={1 if used_fallback else 0}")
PY
)
  local _line="" _created=0 _err=""
  while IFS= read -r _line; do
    case "$_line" in
      OK\|*) GENERATED_FILES+=("${_line#OK|}"); GENERATED_FILES[-1]="${GENERATED_FILES[-1]%%|pagina=*}"; _created=$((_created+1));;
      ERRO\|*) _err="${_line#ERRO|}"; log_error "Op7: $_err";;
      AVISO\|*) log_warn "Op7: ${_line#AVISO|}";;
    esac
  done <<EOF
$_pyout
EOF
  if [ "$_created" -eq 0 ]; then
    if [ -n "$_err" ]; then LAST_DETAIL="ERRO: $_err"; else LAST_DETAIL="ERRO: Nenhum PDF criado. Veja o log em $LOG_FILE"; fi
    log_error "Op7: nenhum PDF criado. Saida Python: $_pyout"
    register_action "Op7 imagens: 0 PDFs (falha)"
    return 1
  fi
  local _fb=""; case "$_pyout" in *fallback=1*) _fb=" (sem imagem embutida, usei render da pagina)";; esac
  LAST_DETAIL="Extrair imagens $FIRST_PAGE-$LAST_PAGE: $_created PDFs criados (1 por imagem)$_fb em $CUR_OUT_DIR"
  register_action "Op7 imagens: $_created PDFs"
}
op_contraste(){
  local modo="$1"
  ask_pdf || return 1
  if [ "$modo" = "UMA" ]; then ask_single || return 1; else ask_range || return 1; fi
  ask_out_dir "Prefixo dos arquivos com contraste" || return 1
  local base="${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" contraste)}" number page failure
  local -a outputs=()
  for ((page=FIRST_PAGE; page<=LAST_PAGE; page++)); do
    number=$(output_page_number "$page")
    outputs+=("$CUR_OUT_DIR/$base-$number.pdf")
  done
  if ! failure=$("$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "${outputs[@]}" 2>&1 <<'PYCONTRAST'
import math, os, sys, tempfile
from pathlib import Path
import fitz
from PIL import Image
source, first, *targets = sys.argv[1:]
targets = [Path(name) for name in targets]
published = []
try:
    for target in targets:
        if os.path.lexists(target):
            raise FileExistsError(target.name)
    with tempfile.TemporaryDirectory(dir=targets[0].parent) as stage, fitz.open(source) as document:
        for index in range(len(targets)):
            original = document[int(first) - 1 + index]
            pix = original.get_pixmap(matrix=fitz.Matrix(200 / 72, 200 / 72), colorspace=fitz.csRGB)
            with Image.frombytes("RGB", (pix.width, pix.height), pix.samples) as image:
                gray = image.convert("L")
                low, high = gray.getextrema()
                gray.close()
                if low == high:
                    low, high = 0, 255
                strength = 4.5
                def curve(value):
                    return 1 / (1 + math.exp(-strength * (value - 0.5)))
                black, white = curve(0), curve(1)
                lut = [round(255 * (curve(max(0, min(1, (value - low) / (high - low)))) - black) / (white - black)) for value in range(256)]
                with image.point(lut * 3) as enhanced, fitz.open() as output:
                    page = output.new_page(width=original.rect.width, height=original.rect.height)
                    raster = fitz.Pixmap(fitz.csRGB, pix.width, pix.height, enhanced.tobytes(), False)
                    page.insert_image(page.rect, pixmap=raster, keep_proportion=False)
                    output.save(Path(stage) / f"{index}.pdf", deflate=True)
        for index, target in enumerate(targets):
            os.link(Path(stage) / f"{index}.pdf", target)
            published.append(target)
except Exception as exc:
    for target in published:
        target.unlink()
    if isinstance(exc, FileExistsError):
        sys.exit(f"Ja existe um arquivo com este nome: {exc}")
    sys.exit(f"Falha ao ajustar o contraste: {exc}")
PYCONTRAST
); then
    LAST_DETAIL="Falha ao ajustar o contraste das paginas $FIRST_PAGE-$LAST_PAGE."
    report_error "${failure:-$LAST_DETAIL}"
    return 1
  fi
  GENERATED_FILES+=("${outputs[@]}")
  LAST_DETAIL="Contraste ajustado nas paginas $FIRST_PAGE-$LAST_PAGE (200 dpi)."
  register_action "Op contraste $modo"
}
op10_mudar_texto(){
  ask_pdf || return 1; local main="$PDF_FILE"; local main_total="$TOTAL"
  ask_single || return 1; local pg="$FIRST_PAGE"
  panel_simple --input "TEXTO A TROCAR" "PDF: $(basename "$main") ($main_total paginas)" "Pagina: $pg" "Digite o texto antigo exatamente como esta no PDF." "O texto novo substitui TODAS as ocorrencias na pagina."
  local antigo=""; ask_same_line antigo "Texto antigo (exato) na pagina $pg: " normal attached || return 1
  if [ -z "$antigo" ]; then report_error "Texto antigo nao pode ficar vazio."; return 1; fi
  local novo=""; ask novo "Novo texto: " || return 1
  if [ -z "$novo" ]; then report_error "Novo texto nao pode ficar vazio."; return 1; fi
  if [ "$antigo" = "$novo" ]; then report_error "Texto novo igual ao antigo. Nada a trocar."; return 1; fi
  ask_out_dir "Nome do novo arquivo com texto alterado" || return 1
  local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" editado)}.pdf"
  check_pdf_output "$out" || return 1
  panel_simple --input "CONFIRMAR" "PDF: $(basename "$main")" "Pagina: $pg de $main_total" "Texto antigo: $antigo" "Texto novo: $novo" "Pasta destino: $CUR_OUT_DIR" "Novo arquivo: $(basename "$out")"
  local _conf=""; ask_same_line _conf "Confirmar? ENTER = SIM, 0 = CANCELAR: " normal attached || return 1
  if [ "$_conf" = "0" ] || [ "$_conf" = "n" ] || [ "$_conf" = "N" ]; then log_info "Op10 cancelada pelo usuario"; LAST_DETAIL="Mudar texto cancelada pelo usuario."; return 1; fi
  LAST_DETAIL="Mudar texto pagina $pg: '$antigo' -> '$novo'"
  local stage staged
  stage=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX") || { report_error "Falha ao preparar a edicao do PDF."; return 1; }
  staged="$stage/resultado.pdf"
  local _res; _res=$("$PYBIN" - "$main" "$staged" "$pg" "$antigo" "$novo" <<'PY' 2>>"$LOG_FILE"
import sys
try:
    import fitz
except Exception as e:
    print(f"ERRO|PyMuPDF ausente: {e}"); sys.exit(3)
src, dst, pg, old, new = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]
def map_font(fn):
    f = (fn or "").lower()
    bold = "bold" in f
    ital = ("italic" in f) or ("oblique" in f)
    if ("times" in f) or ("serif" in f):
        if bold and ital: return "tibi"
        if bold: return "tibo"
        if ital: return "tiit"
        return "tiro"
    if ("courier" in f) or ("mono" in f) or ("consolas" in f):
        if bold and ital: return "cobi"
        if bold: return "cobo"
        if ital: return "coit"
        return "cour"
    if bold and ital: return "hebi"
    if bold: return "hebo"
    if ital: return "heit"
    return "helv"
try:
    doc = fitz.open(src)
    if doc.is_encrypted:
        print("ERRO|PDF com senha."); sys.exit(2)
    if pg < 1 or pg > doc.page_count:
        print(f"ERRO|Pagina invalida. Total={doc.page_count}"); sys.exit(2)
    page = doc[pg-1]
    d = page.get_text("dict")
    jobs = []
    found = 0
    for block in d["blocks"]:
        if block.get("type") != 0:
            continue
        for line in block["lines"]:
            line_text = "".join(s["text"] for s in line["spans"])
            if old in line_text:
                found += line_text.count(old)
                new_line = line_text.replace(old, new)
                first = line["spans"][0]
                jobs.append((line["bbox"], (first["origin"][0], first["origin"][1]), first["size"], map_font(first["font"]), new_line))
    if found == 0:
        print("ERRO|Texto nao encontrado na pagina."); sys.exit(2)
    for bbox, origin, fsize, fname, new_line in jobs:
        page.add_redact_annot(fitz.Rect(bbox), fill=(1, 1, 1))
    page.apply_redactions()
    for bbox, origin, fsize, fname, new_line in jobs:
        page.insert_text(origin, new_line, fontsize=fsize, fontname=fname, color=(0, 0, 0))
    doc.save(dst, garbage=4, deflate=True)
    doc.close()
    print(f"OK|{found}")
    sys.exit(0)
except SystemExit:
    raise
except Exception as e:
    print(f"ERRO|{e}"); sys.exit(1)
PY
)
  local _rc=$?
  if [ "$_rc" -eq 2 ]; then rm -rf -- "$stage"; local _msg="${_res#ERRO|}"; report_error "$_msg"; LAST_DETAIL="ERRO: $_msg"; return 1; fi
  if [ "$_rc" -ne 0 ] || [ ! -f "$staged" ] || [ ! -s "$staged" ]; then rm -rf -- "$stage"; report_error "Falha ao mudar texto. Veja o log em $LOG_FILE"; LAST_DETAIL="ERRO: Falha ao mudar texto pagina $pg. Veja o log em $LOG_FILE"; return 1; fi
  local _got; _got=$(get_pages "$staged" 2>/dev/null || echo 0)
  if [ "$_got" -ne "$main_total" ]; then rm -rf -- "$stage"; report_error "Novo PDF com paginas erradas. Esperado $main_total, obtido $_got."; LAST_DETAIL="ERRO: Novo PDF com paginas erradas."; return 1; fi
  local _chk; _chk=$("$PYBIN" - "$staged" "$pg" "$novo" <<'PY' 2>/dev/null || echo 0
import sys
try:
    import fitz
    doc = fitz.open(sys.argv[1]); pg = int(sys.argv[2]); txt = sys.argv[3]
    print(1 if txt in doc[pg-1].get_text() else 0)
except Exception:
    print(0)
PY
)
  if [ "$_chk" != "1" ]; then rm -rf -- "$stage"; report_error "Novo texto nao foi gravado no novo PDF."; LAST_DETAIL="ERRO: Novo texto nao foi gravado no novo PDF."; return 1; fi
  if ! publish_pdf "$staged" "$out"; then
    rm -rf -- "$stage"
    report_error "Falha ao salvar o novo PDF em $out."
    return 1
  fi
  rm -rf -- "$stage"
  GENERATED_FILES+=("$out"); LAST_DETAIL="Mudar texto pagina $pg: '$antigo' -> '$novo' (${_res#OK|}) ocorrencia(s) em $CUR_OUT_DIR"; register_action "Op10 mudar texto p$pg -> $out"
}
op_add_page(){
  local onde="$1" main="" srcfile="" selection="" role prompt page_input
  local main_total=0 src_total=0 src_page=0 alvo=0 out
  panel_simple "ADICIONAR PAGINA $onde" "Escolha o PDF principal e o PDF que fornece a pagina." "Digite o caminho ou pressione ENTER para escolher na lista."
  for role in principal origem; do
    while true; do
      prompt="Caminho do PDF $role (ENTER = lista): "
      ask_same_line selection "$prompt" || return 1
      selection=$(clean_path "$selection")
      [ "$selection" = "0" ] && return 1
      if [ -z "$selection" ] || [ -d "$selection" ]; then
        local folder="$selection"
        if [ -z "$folder" ] && [ -n "$main" ]; then folder=$(dirname -- "$main"); fi
        choose_pdf_file selection "PDF $role" "$folder" || return 1
      fi
      if prep_pdf "$selection"; then break; fi
      panel_simple "PDF INVALIDO" "${LAST_DETAIL:-Nao foi possivel ler este PDF.}" "Escolha outro PDF ou digite 0 para voltar."
    done
    if [ "$role" = principal ]; then
      main="$PDF_FILE"
      main_total="$TOTAL"
    else
      srcfile="$PDF_FILE"
      src_total="$TOTAL"
    fi
  done
  for role in origem principal; do
    local limit="$src_total"
    prompt="Pagina de origem a adicionar (1 a $src_total): "
    if [ "$role" = principal ]; then
      limit="$main_total"
      prompt="Inserir $onde de qual pagina (1 a $main_total)? "
    fi
    while true; do
      ask_same_line page_input "$prompt" || return 1
      page_input=$(trim "$page_input")
      [ "$page_input" = "0" ] && return 1
      if is_uint "$page_input" && [ "$page_input" -ge 1 ] 2>/dev/null && [ "$page_input" -le "$limit" ] 2>/dev/null; then
        break
      fi
      panel_simple "PAGINA INVALIDA" "Informe um numero de 1 a $limit ou digite 0 para voltar."
    done
    if [ "$role" = origem ]; then src_page=$((10#$page_input)); else alvo=$((10#$page_input)); fi
  done
  PDF_FILE="$main"; PDF_REAL="$main"; TOTAL="$main_total"; FIRST_PAGE="$alvo"; LAST_PAGE="$alvo"
  panel_simple --input "SALVAR PDF COM PAGINA ADICIONADA" "Informe a pasta de destino e o nome do novo arquivo." "Digite 0 em qualquer campo para voltar."
  local destination_frame=attached
  while true; do
    ask_pdf_destination "$destination_frame" || return 1
    destination_frame=""
    out="$CUR_OUT_DIR/$OUT_NAME.pdf"
    if [ ! -e "$out" ] && [ ! -L "$out" ]; then break; fi
    panel_simple "ARQUIVO JA EXISTE" "Informe outro nome ou outra pasta para o novo PDF."
  done
  panel_simple --input "CONFIRMAR" "PDF principal: $(basename "$main") ($main_total paginas)" "Pagina a adicionar: $src_page de $(basename "$srcfile")" "Inserir: $onde a pagina $alvo" "Pasta destino: $CUR_OUT_DIR" "Novo arquivo: $(basename "$out")"
  local _conf=""; ask_same_line _conf "Confirmar? ENTER = SIM, 0 = CANCELAR: " normal attached || return 1
  if [ "$_conf" = "0" ] || [ "$_conf" = "n" ] || [ "$_conf" = "N" ]; then log_info "Op add $onde cancelada pelo usuario"; LAST_DETAIL="Adicionar pagina cancelada pelo usuario."; return 1; fi
  LAST_DETAIL="Adicionar pagina $onde pagina $alvo em $main"
  local _esperado=$((main_total + 1)) tmp staged
  tmp=$(mktemp -d -- "$CUR_OUT_DIR/.pdf-easy.XXXXXXXX") || {
    report_error "Nao foi possivel preparar o arquivo na pasta de destino."
    return 1
  }
  staged="$tmp/resultado.pdf"
  local _insert_at=0; if [ "$onde" = "ANTES" ]; then _insert_at=$((alvo - 1)); else _insert_at=$((alvo)); fi
  "$PYBIN" - "$main" "$srcfile" "$staged" "$src_page" "$_insert_at" <<'PY' >>"$LOG_FILE" 2>&1
import sys
try:
    import fitz
except Exception as e:
    print(f"ERRO|PyMuPDF ausente: {e}"); sys.exit(3)
main, src, out, src_page, insert_at = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
try:
    md = fitz.open(main); sd = fitz.open(src)
    if md.is_encrypted or sd.is_encrypted:
        print("ERRO|PDF com senha."); sys.exit(2)
    if src_page < 1 or src_page > sd.page_count:
        print(f"ERRO|Pagina de origem invalida. Total origem={sd.page_count}"); sys.exit(2)
    if insert_at < 0 or insert_at > md.page_count:
        print(f"ERRO|Posicao de insercao invalida. Total principal={md.page_count}"); sys.exit(2)
    md.insert_pdf(sd, from_page=src_page-1, to_page=src_page-1, start_at=insert_at)
    md.save(out, garbage=4, deflate=True)
    md.close(); sd.close()
    print("OK"); sys.exit(0)
except SystemExit:
    raise
except Exception as e:
    print(f"ERRO|{e}"); sys.exit(1)
PY
  local _got=0
  if [ -f "$staged" ]; then _got=$(get_pages "$staged" 2>/dev/null || echo 0); fi
  if [ "$_got" -ne "$_esperado" ] &&
     command -v pdfseparate >/dev/null 2>&1 && command -v pdfunite >/dev/null 2>&1; then
    rm -f -- "$staged"
    if pdfseparate "$main" "$tmp/main-%d.pdf" >>"$LOG_FILE" 2>&1 &&
       pdfseparate "$srcfile" "$tmp/src-%d.pdf" >>"$LOG_FILE" 2>&1; then
      local parts=() i
      for ((i=1; i<=main_total; i++)); do
        if [ "$onde" = "ANTES" ] && [ "$i" -eq "$alvo" ]; then parts+=("$tmp/src-$src_page.pdf"); fi
        parts+=("$tmp/main-$i.pdf")
        if [ "$onde" = "APOS" ] && [ "$i" -eq "$alvo" ]; then parts+=("$tmp/src-$src_page.pdf"); fi
      done
      if pdfunite "${parts[@]}" "$staged" >>"$LOG_FILE" 2>&1; then
        _got=$(get_pages "$staged" 2>/dev/null || echo 0)
      fi
    fi
  fi
  if [ "$_got" -ne "$_esperado" ]; then
    rm -rf -- "$tmp"
    LAST_DETAIL="ERRO: Falha ao adicionar pagina $onde $alvo. Veja o log em $LOG_FILE"
    report_error "Falha ao adicionar pagina. Esperado $_esperado paginas, obtido $_got."
    return 1
  fi
  if ! publish_pdf "$staged" "$out"; then
    rm -rf -- "$tmp"
    LAST_DETAIL="ERRO: Nao foi possivel gravar o novo PDF em $CUR_OUT_DIR."
    report_error "$LAST_DETAIL"
    return 1
  fi
  rm -rf -- "$tmp"
  GENERATED_FILES+=("$out")
  LAST_DETAIL="Adicionar pagina $onde pagina $alvo: pagina $src_page de $(basename "$srcfile") inserida, novo PDF com $_got paginas em $CUR_OUT_DIR"
  register_action "Op add $onde $alvo -> $out"
}
op_delete(){
  local modo="$1"; ask_pdf || return 1
  if [ "$modo" = "UMA" ]; then ask_single || return 1; else ask_range || return 1; fi
  ask_out_dir "Nome do novo arquivo sem as paginas" || return 1
  local main="$PDF_FILE"
  local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" sem-pag)}.pdf"
  LAST_DETAIL="Deletar $modo $FIRST_PAGE-$LAST_PAGE de $main"
  local _del_first="$FIRST_PAGE" _del_last="$LAST_PAGE" _total="$TOTAL"
  if [ "$_del_first" -lt 1 ] || [ "$_del_last" -gt "$_total" ] || [ "$_del_first" -gt "$_del_last" ]; then report_error "Intervalo invalido. Total=$_total"; return 1; fi
  if [ "$((_del_last - _del_first + 1))" -ge "$_total" ]; then report_error "Nao pode deletar todas as paginas. Total=$_total"; return 1; fi
  check_pdf_output "$out" || return 1
  backup_original "$PDF_FILE" || { report_error "Falha ao criar o backup do PDF original."; return 1; }
  local stage staged
  stage=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX") || { report_error "Falha ao preparar a exclusao das paginas."; return 1; }
  staged="$stage/resultado.pdf"
  local _ok=0
  _ok=$("$PYBIN" - "$main" "$staged" "$_del_first" "$_del_last" <<'PY' 2>>"$LOG_FILE"
import sys
try:
    import fitz
except Exception as e:
    print(f"ERRO|PyMuPDF ausente: {e}"); sys.exit(3)
src, out, first, last = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
try:
    doc = fitz.open(src)
    if doc.is_encrypted:
        print("ERRO|PDF com senha."); sys.exit(2)
    if first < 1 or last > doc.page_count or first > last:
        print(f"ERRO|Intervalo invalido. Total={doc.page_count}"); sys.exit(2)
    if (last - first + 1) >= doc.page_count:
        print("ERRO|Nao pode deletar todas as paginas."); sys.exit(2)
    doc.delete_pages(first-1, last-1)
    doc.save(out, garbage=4, deflate=True)
    doc.close()
    print("OK")
    sys.exit(0)
except SystemExit:
    raise
except Exception as e:
    print(f"ERRO|{e}"); sys.exit(1)
PY
) || _ok=0
  local _esperado=$((_total - (_del_last - _del_first + 1)))
  local _got=0; if [ -f "$staged" ]; then _got=$(get_pages "$staged" 2>/dev/null || echo 0); fi
  if [ -f "$staged" ] && [ "$_got" -eq "$_esperado" ]; then
    if ! publish_pdf "$staged" "$out"; then
      rm -rf -- "$stage"; report_error "Falha ao salvar o novo PDF em $out."; return 1
    fi
    rm -rf -- "$stage"
    GENERATED_FILES+=("$out"); LAST_DETAIL="Deletar $modo $_del_first-$_del_last: novo PDF com $_got paginas em $CUR_OUT_DIR"; register_action "Op delete $modo $_del_first-$_del_last -> $out"; return 0
  fi
  rm -f -- "$staged"
  if command -v pdfseparate >/dev/null 2>&1 && command -v pdfunite >/dev/null 2>&1; then
    local tmp; tmp=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX")
    if pdfseparate $PDF_ARGS "$main" "$tmp/p-%d.pdf" >>"$LOG_FILE" 2>&1; then
      local parts=(); local i; for ((i=1;i<=_total;i++)); do if [ "$i" -ge "$_del_first" ] && [ "$i" -le "$_del_last" ]; then continue; fi; parts+=("$tmp/p-$i.pdf"); done
      if [ "${#parts[@]}" -gt 0 ] && pdfunite "${parts[@]}" "$staged" >>"$LOG_FILE" 2>&1; then
        rm -rf "$tmp"
        _got=$(get_pages "$staged" 2>/dev/null || echo 0)
        if [ "$_got" -eq "$_esperado" ] && publish_pdf "$staged" "$out"; then rm -rf -- "$stage"; GENERATED_FILES+=("$out"); LAST_DETAIL="Deletar $modo $_del_first-$_del_last: novo PDF com $_got paginas em $CUR_OUT_DIR"; register_action "Op delete $modo $_del_first-$_del_last -> $out (fallback)"; return 0; fi
      fi
    fi
    rm -rf "$tmp"
  fi
  rm -rf -- "$stage"; report_error "Falha ao deletar paginas. Esperado $_esperado paginas, obtido $_got."; LAST_DETAIL="ERRO: Falha ao deletar paginas $_del_first-$_del_last. Veja o log em $LOG_FILE"; return 1
}
op_view(){
  local modo="$1"
  ask_pdf || return 1
  if [ "$modo" = "UMA" ]; then ask_single || return 1; else ask_range || return 1; fi
  local preview_dir out expected page interval
  interval="$FIRST_PAGE"
  if [ "$FIRST_PAGE" -ne "$LAST_PAGE" ]; then interval="$FIRST_PAGE a $LAST_PAGE"; fi
  prepare_output_dir "$OUT_BASE/visualizacoes" || return 1
  preview_dir=$(mktemp -d -- "$OUT_BASE/visualizacoes/preview.XXXXXXXX") || {
    report_error "Falha ao preparar a visualizacao."
    return 1
  }
  out="$preview_dir/$(automatic_output_base "$preview_dir" "previa-$FIRST_PAGE-$LAST_PAGE").pdf"
  expected=$((LAST_PAGE-FIRST_PAGE+1))
  if ! "$PYBIN" - "$PDF_FILE" "$FIRST_PAGE" "$LAST_PAGE" "$out" <<'PYPREVIEW' >>"$LOG_FILE" 2>&1
import sys
import fitz
path, first, last, output = sys.argv[1:]
with fitz.open(path) as source, fitz.open() as preview:
    preview.insert_pdf(source, from_page=int(first) - 1, to_page=int(last) - 1)
    preview.save(output, deflate=True)
PYPREVIEW
  then
    local -a parts=()
    rm -f -- "$out"
    if pdfseparate -f "$FIRST_PAGE" -l "$LAST_PAGE" "$PDF_FILE" "$preview_dir/parte-%d.pdf" >>"$LOG_FILE" 2>&1; then
      for ((page=FIRST_PAGE; page<=LAST_PAGE; page++)); do parts+=("$preview_dir/parte-$page.pdf"); done
      if [ "$expected" -eq 1 ]; then
        mv -- "${parts[0]}" "$out"
      else
        pdfunite "${parts[@]}" "$out" >>"$LOG_FILE" 2>&1
        rm -f -- "${parts[@]}"
      fi
    fi
  fi
  if [ ! -s "$out" ] || [ "$(get_pages "$out")" -ne "$expected" ]; then
    rm -rf -- "$preview_dir"
    LAST_DETAIL="Falha ao preparar as páginas $interval para visualização."
    report_error "$LAST_DETAIL"
    return 1
  fi
  GENERATED_FILES+=("$out")
  CUR_OUT_DIR="$preview_dir"
  register_action "Prévia criada com as páginas $interval."
  if ! open_in_browser "$out"; then
    LAST_DETAIL="Prévia salva, mas não foi possível abrir o navegador nesta sessão."
    log_error "$LAST_DETAIL"
    return 1
  fi
  LAST_DETAIL="Abertura solicitada no navegador. Prévia com as páginas $interval."
}
op17_juntar(){
  panel_simple "17 - JUNTAR PDFs" "1) Arquivo 1" "2) Arquivo 2" "3) Pasta destino" "4) Nome do novo arquivo"
  local pdf1="" pdf2="" out="" nome="" pasta=""
  panel_simple "ARQUIVO 1" "Escolha o primeiro PDF a juntar."
  choose_pdf_file pdf1 "1o PDF" || return 1
  validate_pdf "$(clean_path "$pdf1")" || return 1; pdf1="$PDF_REAL"
  panel_simple "ARQUIVO 1 CONFIRMADO" "Arquivo 1: $(basename "$pdf1")"
  panel_simple "ARQUIVO 2" "Escolha o segundo PDF a juntar."
  choose_pdf_file pdf2 "2o PDF" || return 1
  validate_pdf "$(clean_path "$pdf2")" || return 1; pdf2="$PDF_REAL"
  if [ "$pdf1" = "$pdf2" ]; then log_error "Op17: mesmo arquivo escolhido 2x: $pdf1"; LAST_DETAIL="ERRO: Escolha 2 PDFs diferentes para juntar."; return 1; fi
  panel_simple "ARQUIVO 2 CONFIRMADO" "Arquivo 2: $(basename "$pdf2")"
  panel_simple "PASTA DESTINO" "Escolha a pasta onde salvar o novo .pdf."
  choose_dir pasta || return 1
  pasta=$(clean_path "$pasta"); if [ -z "$pasta" ]; then pasta="$OUT_BASE"; fi
  prepare_output_dir "$pasta" || return 1
  CUR_OUT_DIR="$pasta"
  panel_simple "PASTA DESTINO CONFIRMADA" "Pasta destino: $CUR_OUT_DIR"
  panel_simple "NOME DO NOVO ARQUIVO" "Digite o nome do novo arquivo a ser criado." "Sem .pdf, o programa adiciona .pdf." "Exemplo: meu-arquivo-juntado"
  nome=""
  while [ -z "$nome" ]; do
    local _n=""; ask_same_line _n "Nome do novo arquivo: " || return 1
    _n=$(clean_path "$_n"); _n="${_n%.pdf}"; _n="${_n%.PDF}"
    if [ -z "$_n" ]; then panel_simple "NOME VAZIO" "O nome nao pode ficar vazio." "Digite o nome do novo arquivo a ser criado."; continue; fi
    nome="$_n"
  done
  OUT_NAME="$nome"
  out="$CUR_OUT_DIR/${nome}.pdf"
  if [ "$out" = "$pdf1" ] || [ "$out" = "$pdf2" ]; then log_error "Op17: saida igual a entrada: $out"; LAST_DETAIL="ERRO: O nome do novo arquivo nao pode ser igual a um dos PDFs de entrada."; return 1; fi
  check_pdf_output "$out" || return 1
  panel_simple --input "CONFIRMAR JUNCAO" "Arquivo 1: $(basename "$pdf1")" "Arquivo 2: $(basename "$pdf2")" "Pasta destino: $CUR_OUT_DIR" "Novo arquivo: ${nome}.pdf"
  local _conf=""; ask_same_line _conf "Confirmar juncao? ENTER = SIM, 0 = CANCELAR: " normal attached || return 1
  if [ "$_conf" = "0" ] || [ "$_conf" = "n" ] || [ "$_conf" = "N" ]; then log_info "Op17 cancelada pelo usuario"; LAST_DETAIL="Juntar cancelado pelo usuario."; return 1; fi
  local _p1 _p2; _p1=$(get_pages "$pdf1"); _p2=$(get_pages "$pdf2")
  local _esperado17=$((_p1 + _p2))
  local stage staged
  stage=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX") || { report_error "Falha ao preparar a juncao dos PDFs."; return 1; }
  staged="$stage/resultado.pdf"
  local _ok17=0
  "$PYBIN" - "$pdf1" "$pdf2" "$staged" <<'PY' >>"$LOG_FILE" 2>&1
import sys
try:
    import fitz
except Exception as e:
    print(f"ERRO|PyMuPDF ausente: {e}"); sys.exit(3)
a, b, out = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    d1 = fitz.open(a); d2 = fitz.open(b)
    if d1.is_encrypted or d2.is_encrypted:
        print("ERRO|PDF com senha."); sys.exit(2)
    d1.insert_pdf(d2)
    d1.save(out, garbage=4, deflate=True)
    d1.close(); d2.close()
    print("OK"); sys.exit(0)
except SystemExit:
    raise
except Exception as e:
    print(f"ERRO|{e}"); sys.exit(1)
PY
  if [ "$?" -eq 0 ] && [ -f "$staged" ] && [ -s "$staged" ]; then local _pt0; _pt0=$(get_pages "$staged"); if [ "$_pt0" -eq "$_esperado17" ]; then _ok17=1; fi; fi
  if [ "$_ok17" -eq 0 ]; then
    rm -f -- "$staged"
    if command -v pdfseparate >/dev/null 2>&1 && command -v pdfunite >/dev/null 2>&1; then
      local _tmp; _tmp=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX")
      if pdfseparate $PDF_ARGS "$pdf1" "$_tmp/p1-%d.pdf" >>"$LOG_FILE" 2>&1 && pdfseparate $PDF_ARGS "$pdf2" "$_tmp/p2-%d.pdf" >>"$LOG_FILE" 2>&1; then
        local _parts=(); local _i
        for ((_i=1;_i<=_p1;_i++)); do [ -f "$_tmp/p1-$_i.pdf" ] && _parts+=("$_tmp/p1-$_i.pdf"); done
        for ((_i=1;_i<=_p2;_i++)); do [ -f "$_tmp/p2-$_i.pdf" ] && _parts+=("$_tmp/p2-$_i.pdf"); done
        if [ "${#_parts[@]}" -eq "$_esperado17" ] && pdfunite "${_parts[@]}" "$staged" >>"$LOG_FILE" 2>&1; then
          local _pt1; _pt1=$(get_pages "$staged"); if [ "$_pt1" -eq "$_esperado17" ]; then _ok17=1; fi
        fi
      fi
      rm -rf "$_tmp"
    fi
  fi
  if [ "$_ok17" -eq 0 ]; then rm -rf -- "$stage"; log_error "Op17: falha ao juntar $pdf1 + $pdf2"; LAST_DETAIL="ERRO: Falha ao juntar os 2 PDFs. Veja o log em $LOG_FILE"; return 1; fi
  if ! publish_pdf "$staged" "$out"; then
    rm -rf -- "$stage"; report_error "Falha ao salvar o novo PDF em $out."; return 1
  fi
  rm -rf -- "$stage"
  local _pt; _pt=$(get_pages "$out")
  LAST_DETAIL="Juntar 2 PDFs em 1 -> $out (arquivo 1: $_p1 pags + arquivo 2: $_p2 pags = novo: $_pt pags)"
  GENERATED_FILES+=("$out"); TOTAL="$_pt"; FIRST_PAGE=1; LAST_PAGE="$_pt"; PDF_FILE="$out"; register_action "Op17 juntar 2 PDFs ($pdf1 + $pdf2) -> $out"
}
op20_senha(){
  ask_pdf || return 1
  panel_simple "20 - CRIAR PDF COM SENHA" "Informe a pasta de destino e o nome do novo arquivo com senha."
  ask_out_dir "Nome do novo arquivo com senha" || return 1
  local out="$CUR_OUT_DIR/${OUT_NAME:-$(automatic_output_base "$CUR_OUT_DIR" com-senha)}.pdf"
  check_pdf_output "$out" || return 1
  panel_simple --input "SENHA - OPCAO 20" "Digite a senha 2 vezes, igual." "Sem senha, o PDF ficara sem senha e sem permissao."
  local s1="" s2=""; ask_same_line s1 "Senha: " silent || return 1; ask_same_line s2 "Repita a senha: " silent || return 1
  if [ "$s1" != "$s2" ]; then report_error "Senhas diferentes."; return 1; fi
  if [ -z "$s1" ]; then report_error "Senha vazia."; return 1; fi
  local main="$PDF_FILE"
  LAST_DETAIL="Criar PDF com senha em $CUR_OUT_DIR"
  local _ok=0
  if command -v qpdf >/dev/null 2>&1; then
    if qpdf --encrypt "$s1" "$s1" 128 -- "$main" "$out" >>"$LOG_FILE" 2>&1; then
      if [ -f "$out" ] && [ -s "$out" ]; then _ok=1; fi
    else
      rm -f -- "$out"
    fi
  fi
  if [ "$_ok" -eq 0 ]; then
    local stage staged; stage=$(mktemp -d -- "$WORK_DIR/pdf.XXXXXXXX") || { report_error "Falha ao preparar o PDF com senha."; return 1; }
    staged="$stage/resultado.pdf"
    "$PYBIN" - "$main" "$staged" "$s1" <<'PY' >>"$LOG_FILE" 2>&1
import sys
try:
    import fitz
except Exception as e:
    print(f"ERRO|PyMuPDF ausente: {e}"); sys.exit(3)
src, out, senha = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    doc = fitz.open(src)
    if doc.is_encrypted:
        print("ERRO|PDF com senha."); sys.exit(2)
    doc.save(out, garbage=4, deflate=True, encryption=fitz.PDF_ENCRYPT_AES_256, user_pw=senha, owner_pw=senha, permissions=fitz.PDF_PERM_PRINT|fitz.PDF_PERM_COPY)
    doc.close()
    print("OK"); sys.exit(0)
except SystemExit:
    raise
except Exception as e:
    print(f"ERRO|{e}"); sys.exit(1)
PY
    if [ "$?" -eq 0 ] && [ -f "$staged" ] && [ -s "$staged" ]; then
      if publish_pdf "$staged" "$out"; then _ok=1; fi
    fi
    rm -rf -- "$stage"
  fi
  if [ "$_ok" -eq 0 ]; then
    report_error "Falha ao criar o PDF com senha. Veja o log em $LOG_FILE"
    return 1
  fi
  GENERATED_FILES+=("$out"); LAST_DETAIL="PDF com senha criado em $CUR_OUT_DIR"; register_action "Op20 senha -> $out"
}

op21_abrir_documentacao(){
  local url="https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/Guia-PDF-Easy.pdf"
  panel_simple "21 - DOCUMENTAÇÃO DO PROGRAMA" "Abrindo a documentação no navegador web..." "Link: $url"
  local opened=0
  if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    if command -v xdg-open >/dev/null 2>&1; then xdg-open "$url" >>"$LOG_FILE" 2>&1 & opened=1; fi
    if [ "$opened" -eq 0 ] && command -v gio >/dev/null 2>&1; then gio open "$url" >>"$LOG_FILE" 2>&1 & opened=1; fi
    if [ "$opened" -eq 0 ]; then
      for b in firefox chromium chromium-browser google-chrome brave-browser microsoft-edge vivaldi opera; do
        if command -v "$b" >/dev/null 2>&1; then report_desktop_launch "$b" --new-window "$url" && opened=1 && break; fi
      done
    fi
  fi
  if [ "$opened" -eq 1 ]; then
    LAST_OP="Abrir DOCUMENTAÇÃO"; LAST_DETAIL="Documentação aberta no navegador: $url"; register_action "Op21 documentacao -> $url"
    panel_simple "DOCUMENTAÇÃO ABERTA" "A documentação foi aberta no navegador web." "Se o navegador não abriu, copie o link:" "$url"
  else
    LAST_DETAIL="Navegador indisponível. Link: $url"; log_warn "$LAST_DETAIL"
    panel_simple "NAVEGADOR INDISPONÍVEL" "Não foi possível abrir o navegador automaticamente." "Copie o link no navegador:" "$url"
  fi
  ask_same_line _voltar "ENTER para voltar: " normal attached || true
}

op_sair(){
  screen_header
  panel_simple "SAINDO" "Obrigado por usar o PDF Easy!"
  exit 0
}
MENU_L=("Separar todas as paginas" "Separar intervalo de paginas" "Extrair uma pagina" "Extrair paginas pares" "Extrair paginas impares" "Extrair texto e criar PDF" "Extrair imagens e criar PDF" "Ajustar contraste (uma pagina)" "Ajustar contraste (intervalo)" "Mudar texto (uma pagina)" "Adicionar pagina ANTES de outra")
MENU_R=("Adicionar pagina APOS outra" "Deletar uma pagina" "Deletar intervalo de paginas" "Visualizar uma pagina" "Visualizar intervalo de paginas" "Juntar 2 PDFs em 1" "Ler relatorios (abrir formatos)" "Converter PDF em .DOC" "Criar PDF com senha" "Abrir DOCUMENTACAO do programa" "SAIR")
main_menu(){
  local choice="" rc=0
  while true; do
    screen_header
    panel_menu_2col "MENU PRINCIPAL  •  PDF Easy $PROG_VERSION" || true
    ask_same_line choice "Escolha: " normal attached || { rc=$?; if [ "$rc" -eq 1 ]; then break; fi; choice=""; }
    choice=$(trim "$choice")
    case "$choice" in
      1) run_op "Separar todas as paginas" op1_separar_todas || true ;;
      2) run_op "Separar intervalo de paginas" op2_intervalo || true ;;
      3) run_op "Extrair uma pagina" op3_extrair_uma || true ;;
      4) run_op "Extrair paginas pares" op_pares_impares PARES || true ;;
      5) run_op "Extrair paginas impares" op_pares_impares IMPARES || true ;;
      6) run_op "Extrair texto e criar PDF" op6_texto_para_pdf || true ;;
      7) run_op "Extrair imagens e criar PDF" op7_imagens || true ;;
      8) run_op "Ajustar contraste (uma pagina)" op_contraste UMA || true ;;
      9) run_op "Ajustar contraste (intervalo)" op_contraste INTERVALO || true ;;
      10) run_op "Mudar texto (uma pagina)" op10_mudar_texto || true ;;
      11) run_op "Adicionar pagina ANTES de outra" op_add_page ANTES || true ;;
      12) run_op "Adicionar pagina APOS outra" op_add_page APOS || true ;;
      13) run_op "Deletar uma pagina" op_delete UMA || true ;;
      14) run_op "Deletar intervalo de paginas" op_delete INTERVALO || true ;;
      15) run_op "Visualizar uma pagina" op_view UMA || true ;;
      16) run_op "Visualizar intervalo de paginas" op_view INTERVALO || true ;;
      17) run_op "Juntar 2 PDFs em 1" op17_juntar || true ;;
      18) op18_ler_relatorios || true ;;
      19) run_op "Converter PDF em .DOC" op19_converter_doc || true ;;
      20) run_op "Criar PDF com senha" op20_senha || true ;;
      21) op21_abrir_documentacao || true ;;
      22) op_sair ;;
      0) op_sair ;;
      *) panel_simple "OPCAO INVALIDA" "Escolha de 0 a 22."; sleep 1 ;;
    esac
  done
}
if [[ "${1:-}" == --help || "${1:-}" == -h ]]; then
  printf 'Uso: %s [--help] [--version]\n' "$0"
  printf 'PDF Easy %s - %s - Licenca MIT\n' "$PROG_VERSION" "$AUTHOR"
  exit 0
fi
if [[ "${1:-}" == --version || "${1:-}" == -V ]]; then
  printf 'PDF Easy %s\n' "$PROG_VERSION"
  exit 0
fi
if [ -t 0 ] && [ -t 1 ]; then
  setup_environment
  main_menu
else
  setup_environment
  printf 'PDF Easy %s pronto. Execute em um terminal interativo para abrir o menu.\n' "$PROG_VERSION"
fi
