#!/usr/bin/env bash
# MIT License
#
# Copyright (c) 2026 Everaldo Costa Silva
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
set -Eeuo pipefail
umask 077

if [[ ${EUID:-$(id -u)} -eq 0 ]]; then
  printf 'Execute como usuário normal, sem iniciar o instalador com sudo.\n' >&2
  exit 1
fi

APP_TITLE='GIT-MENU Desktop'
[[ -n "${HOME:-}" && "$HOME" == /* && "$HOME" != "/" && -d "$HOME" ]] || { printf 'ERRO: HOME inválido.\n' >&2; exit 1; }
HOME_PHYSICAL="$(cd -- "$HOME" 2>/dev/null && pwd -P)" || exit 1
[[ -O "$HOME_PHYSICAL" ]] || { printf 'ERRO: HOME não pertence ao usuário.\n' >&2; exit 1; }
HOME="$HOME_PHYSICAL"; export HOME
for protected_dir in "$HOME/.local" "$HOME/.local/share" "$HOME/.local/state" "$HOME/.local/share/applications"; do
  [[ ! -L "$protected_dir" ]] || { printf 'ERRO: caminho protegido é link simbólico: %s\n' "$protected_dir" >&2; exit 1; }
done
BASE="$HOME/.local/share/github-manager"
SESSION_DATA_DIR="$HOME/.local/state/github-manager/session-data"
[[ ! -L "$HOME/.local/state/github-manager" && ! -L "$SESSION_DATA_DIR" ]] || { printf 'ERRO: caminho privado de sessão é link simbólico.\n' >&2; exit 1; }
mkdir -p -- "$SESSION_DATA_DIR" && chmod 700 "$SESSION_DATA_DIR" || { printf 'ERRO: não foi possível proteger dados da sessão.\n' >&2; exit 1; }
TMPDIR="$SESSION_DATA_DIR"; export TMPDIR
APP="$BASE/github-manager.sh"
GUI="$BASE/github-manager-gui.py"
REPORTER="$BASE/git_menu_reports.py"
APP_ENTRY="$HOME/.local/share/applications/GitHub-Manager.desktop"
[[ ! -L "$BASE" && ! -L "$APP_ENTRY" ]] || { printf 'ERRO: instalação/atalho é link simbólico.\n' >&2; exit 1; }
if command -v xdg-user-dir >/dev/null 2>&1; then DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || true)"; else DESKTOP_DIR=''; fi
case "$DESKTOP_DIR" in
  "$HOME/Desktop"|"$HOME/Área de trabalho"|"$HOME/Área de Trabalho") ;;
  *) DESKTOP_DIR='';;
esac
if [[ -z "$DESKTOP_DIR" ]]; then
  DESKTOP_DIR="$HOME/Desktop"
  for candidate in "$HOME/Área de trabalho" "$HOME/Área de Trabalho" "$HOME/Desktop"; do
    if [[ -d "$candidate" && ! -L "$candidate" ]]; then DESKTOP_DIR="$candidate"; break; fi
  done
fi
[[ "$DESKTOP_DIR" == "$HOME"/* && ! -L "$DESKTOP_DIR" && ( "${DESKTOP_DIR##*/}" == Desktop || "${DESKTOP_DIR##*/}" == 'Área de trabalho' || "${DESKTOP_DIR##*/}" == 'Área de Trabalho' ) ]] || {
  printf 'ERRO: diretório da Área de Trabalho deve estar dentro de HOME e não pode ser link simbólico.\n' >&2
  exit 1
}
if [[ -d "$DESKTOP_DIR" ]]; then
  DESKTOP_DIR="$(cd -- "$DESKTOP_DIR" 2>/dev/null && pwd -P)" || exit 1
fi
[[ "$DESKTOP_DIR" == "$HOME"/* ]] || { printf 'ERRO: Área de Trabalho fora de HOME.\n' >&2; exit 1; }
DESKTOP_ENTRY="$DESKTOP_DIR/GitHub-Manager.desktop"

UI_WIDTH=160
UI_TTY=0; UI_COLOR=0; UI_UTF8=0; UI_OPEN=0; UI_STEP=0; UI_TOTAL=20
UI_START=$SECONDS
UI_SECTION=''; UI_EVENTS=(); UI_TABLE=0; UI_PENDING=0; UI_PANEL_STEP=0
UI_STAGE=0; UI_STAGE_START=0; UI_STAGE_TOTAL=0
ui_record() {
  local kind=$1 field=$2 value=$3 status=${4:-}
  field=${field//[[:cntrl:]]/?}; value=${value//[[:cntrl:]]/?}; status=${status//[[:cntrl:]]/?}
  UI_EVENTS+=("$(date '+%Y-%m-%d %H:%M:%S')" "$UI_SECTION" "$kind" "$field" "$value" "$status" "$UI_STEP")
}
ui_cols=''
if [[ -t 1 ]]; then UI_TTY=1; ui_fd=1
elif [[ -t 0 ]]; then ui_fd=0
elif [[ -t 2 ]]; then ui_fd=2
else ui_fd=''; fi
if [[ -z "$ui_fd" ]]; then
  ui_size=$( { stty size </dev/tty; } 2>/dev/null || true)
  if [[ "$ui_size" =~ ^[0-9]+[[:space:]][1-9][0-9]*$ ]]; then ui_cols=${ui_size##* }; ui_fd=tty; fi
fi
if [[ -n "$ui_fd" && "$ui_fd" != tty ]]; then
  ui_size=$( { stty size </dev/tty; } 2>/dev/null || stty size <&3 2>/dev/null || true) 3<&"$ui_fd"
  if [[ "$ui_size" =~ ^[0-9]+[[:space:]][0-9]+$ ]]; then ui_cols=${ui_size##* }; fi
fi
if [[ ! "$ui_cols" =~ ^[1-9][0-9]*$ ]] && (( UI_TTY )); then ui_cols=$(unset COLUMNS LINES; tput cols 2>/dev/null || true); fi
[[ "$ui_cols" =~ ^[1-9][0-9]*$ ]] || ui_cols=${COLUMNS:-100}
[[ "$ui_cols" =~ ^[1-9][0-9]*$ ]] || ui_cols=100
ui_resize_colors=$(tput colors 2>/dev/null || true)
if (( ui_cols < 150 )) && [[ -n "$ui_fd" && ! ${NO_COLOR+x} && ${GIT_MENU_NO_RESIZE:-0} != 1 && "$ui_resize_colors" =~ ^[0-9]+$ ]] && (( ui_resize_colors >= 8 )); then
  case "${TERM:-dumb}" in
    xterm*|rxvt*|vte*|alacritty*|foot*|kitty*)
      ui_rows=${ui_size%% *}; [[ "$ui_rows" =~ ^[1-9][0-9]*$ ]] || ui_rows=42
      if (( UI_TTY )); then
        printf '\033[9;1t\033[8;%d;160t' "$ui_rows"
      elif [[ -t 2 ]]; then
        printf '\033[9;1t\033[8;%d;160t' "$ui_rows" >&2
      else
        { printf '\033[9;1t\033[8;%d;160t' "$ui_rows" >/dev/tty; } 2>/dev/null || :
      fi
      sleep 0.35
      if [[ "$ui_fd" == tty ]]; then ui_size=$( { stty size </dev/tty; } 2>/dev/null || true)
      else ui_size=$( { stty size </dev/tty; } 2>/dev/null || stty size <&3 2>/dev/null || true) 3<&"$ui_fd"; fi
      if [[ "$ui_size" =~ ^[0-9]+[[:space:]][1-9][0-9]*$ ]]; then ui_cols=${ui_size##* }; fi
      ;;
  esac
fi
UI_WIDTH=$ui_cols
(( UI_WIDTH > 160 )) && UI_WIDTH=160
(( UI_WIDTH < 20 )) && UI_WIDTH=20
if (( UI_TTY )) && [[ ${TERM:-dumb} != dumb && ! ${NO_COLOR+x} ]]; then
  ui_colors=$(tput colors 2>/dev/null || true)
  if [[ "$ui_colors" =~ ^[0-9]+$ ]] && (( ui_colors >= 8 )); then UI_COLOR=1; fi
fi
case "${LC_ALL:-${LC_CTYPE:-${LANG:-C}}}" in *[Uu][Tt][Ff]*8*) UI_UTF8=1;; esac
UI_EDGE='|'; UI_BLOCK='='; UI_FULL='#'; UI_EMPTY='-'; UI_SEP='|'
if (( UI_UTF8 )); then UI_EDGE='█'; UI_BLOCK='█'; UI_FULL='■'; UI_EMPTY='·'; UI_SEP='│'; fi
UI_RESET=''; UI_YELLOW=$'\033[1;33m'; UI_GREEN=$'\033[1;32m'
UI_RED=$'\033[1;31m'; UI_WHITE=$'\033[1;37m'; UI_DIM=$'\033[0;37m'
if (( UI_COLOR )); then UI_RESET=$'\033[0m'; fi
ui_ink() { if (( UI_COLOR )); then printf '%s' "$1"; fi; }
ui_repeat() { local n=$1 ch=$2 i; for ((i=0;i<n;i++)); do printf '%s' "$ch"; done; }
ui_edge() { ui_ink "$UI_YELLOW"; printf '%s%s' "$UI_EDGE" "$UI_RESET"; }
ui_border() {
  local i band color
  for ((i=0;i<UI_WIDTH;i++)); do
    if (( UI_COLOR )); then
      if (( ui_colors >= 256 )); then
        case $((i*6/UI_WIDTH)) in
          0|5) color=$'\033[38;5;208m';;
          1|4) color=$'\033[38;5;220m';;
          *) color=$'\033[38;5;226m';;
        esac
      elif (( i < UI_WIDTH/4 || i >= UI_WIDTH*3/4 )); then color=$'\033[1;33m'
      else color=$'\033[0;33m'; fi
      printf '%s' "$color"
    fi
    printf '%s' "$UI_BLOCK"
  done
  printf '%s\n' "$UI_RESET"
}
ui_clear_progress() {
  if (( UI_PENDING )); then printf '\r\033[2K'; UI_PENDING=0; fi
}
ui_line() {
  local value=$1 color=${2:-$UI_DIM} width=$((UI_WIDTH-4)) part
  ui_clear_progress
  (( UI_COLOR )) || color=''
  value=${value//[[:cntrl:]]/?}
  while (( ${#value} > width )); do
    part=${value:0:width}; value=${value:width}
    ui_edge; printf ' %s%s%s%*s ' "$color" "$part" "$UI_RESET" "$((width-${#part}))" ''; ui_edge; printf '\n'
  done
  ui_edge; printf ' %s%s%s%*s ' "$color" "$value" "$UI_RESET" "$((width-${#value}))" ''; ui_edge; printf '\n'
}
ui_split_value() {
  local v=$1 cap=$2 i
  UI_PART=${v:0:cap}; UI_REST=${v:cap}
  if [[ -n "$UI_REST" && "$v" == */* ]]; then
    for ((i=${#UI_PART}-1;i>=cap/2;i--)); do
      if [[ ${UI_PART:i:1} == / ]]; then UI_PART=${v:0:i+1}; UI_REST=${v:i+1}; break; fi
    done
  fi
}
ui_cell() {
  local value=$1 width=$2 color=$3 padding
  (( UI_COLOR )) || color=''
  padding=$((width-${#value}))
  (( padding < 0 )) && padding=0
  printf '%s%s%s%*s' "$color" "$value" "$UI_RESET" "$padding" ''
}
ui_divider() { printf ' '; ui_ink "$UI_YELLOW"; printf '%s%s ' "$UI_SEP" "$UI_RESET"; }
ui_table_row() {
  local key=$1 value=$2 status=$3 color=${4:-$UI_WHITE}
  local label=27 result=16 cap k v st keyrest valrest statusrest
  ui_clear_progress
  if (( UI_WIDTH < 94 )); then label=20; result=14; fi
  if (( UI_WIDTH < 65 )); then label=14; result=10; fi
  cap=$((UI_WIDTH-4-label-result-6))
  if (( cap < 10 )); then
    ui_line "$key: $value ${status:+[$status]}" "$color"; return
  fi
  key=${key//[[:cntrl:]]/?}; value=${value//[[:cntrl:]]/?}; status=${status//[[:cntrl:]]/?}
  while :; do
    st=${status:0:result}; statusrest=${status:result}
    k=${key:0:label}; keyrest=${key:label}
    ui_split_value "$value" "$cap"; v=$UI_PART; valrest=$UI_REST
    ui_edge; printf ' '; ui_cell "$k" "$label" "$UI_YELLOW"; ui_divider
    ui_cell "$v" "$cap" "$UI_WHITE"; ui_divider
    ui_cell "$st" "$result" "$color"; printf ' '; ui_edge; printf '\n'
    key=$keyrest; value=$valrest; status=$statusrest
    [[ -n "$key$value$status" ]] || break
  done
}
ui_table_header() {
  if (( ! UI_TABLE )); then
    UI_TABLE=1
    ui_table_row 'CAMPO / ETAPA' 'INFORMAÇÃO' 'SITUAÇÃO' "$UI_YELLOW"
  fi
}
ui_field() {
  local key=$1 value=$2 color=${3:-$UI_WHITE} status='' shown
  if [[ -n "$UI_RED" && "$color" == "$UI_RED" ]]; then status='ERRO/ALERTA'; elif [[ -n "$UI_GREEN" && "$color" == "$UI_GREEN" ]]; then status='OK'; fi
  case "$value" in *AUSENTE*|INSUFICIENTE*|*INOPERANTE*) status='ALERTA';; *'| OK'|OK|FUNCIONAL|CONCLUÍDO|CRIADO|SUCESSO|Desnecessária) status='OK';; esac
  [[ "$key" == ERRO ]] && status='ERRO'
  shown=$value
  case "$shown" in *' | OK') shown=${shown% | OK};; esac
  case "$shown" in INSUFICIENTE\ \|\ *) shown=${shown#INSUFICIENTE | };; esac
  if [[ "$key" == ERRO || "$status" == ERRO/ALERTA ]]; then
    status='ERRO'; color=$UI_RED
  elif [[ "$status" == ALERTA ]]; then color=$UI_YELLOW
  elif [[ "$status" == OK ]]; then color=$UI_GREEN
  else status='—'; color=$UI_DIM
  fi
  ui_record campo "$key" "$shown" "$status"
  ui_table_header; ui_table_row "$key" "$shown" "$status" "$color"
}
ui_stage_percent() {
  UI_STAGE_DONE=$((UI_STEP-UI_STAGE_START))
  (( UI_STAGE_DONE < 0 )) && UI_STAGE_DONE=0
  (( UI_STAGE_DONE > UI_STAGE_TOTAL )) && UI_STAGE_DONE=$UI_STAGE_TOTAL
  UI_STAGE_PCT=0
  if (( UI_STAGE_TOTAL )); then UI_STAGE_PCT=$((UI_STAGE_DONE*100/UI_STAGE_TOTAL)); fi
  UI_GLOBAL_PCT=$((UI_STEP*100/UI_TOTAL))
}
ui_bar() {
  local count=$1 percent=$2 fill
  fill=$((count*percent/100))
  printf '%s%s' "$(ui_repeat "$fill" "$UI_FULL")" "$(ui_repeat "$((count-fill))" "$UI_EMPTY")"
}
ui_progress_display() {
  local width=$((UI_WIDTH-4)) bars label pad color=$UI_GREEN
  (( UI_COLOR )) || color=''
  ui_stage_percent
  bars=$((width-31))
  if (( bars >= 5 )); then
    printf -v label 'PROGRESSO [%s] %3d%% (%02d/%02d)' "$(ui_bar "$bars" "$UI_GLOBAL_PCT")" "$UI_GLOBAL_PCT" "$UI_STEP" "$UI_TOTAL"
  else
    printf -v label 'TOTAL %d%%' "$UI_GLOBAL_PCT"
  fi
  pad=$((width-${#label}))
  ui_edge; printf ' %s%s%s%*s ' "$color" "$label" "$UI_RESET" "$pad" ''; ui_edge
}
ui_close() {
  if (( UI_OPEN )); then
    if (( UI_PENDING )); then printf '\n'; UI_PENDING=0
    elif (( UI_PANEL_STEP )); then ui_progress_display; printf '\n'; fi
    ui_border; UI_OPEN=0
  fi
}
ui_panel() {
  ui_close; printf '\n'; ui_border; UI_OPEN=1; UI_TABLE=0; UI_PANEL_STEP=0
  UI_SECTION=$1; ui_record painel 'Título' "$1"
  case "$1" in
    'ETAPA 1/4'*) UI_STAGE=1; UI_STAGE_START=0; UI_STAGE_TOTAL=6;;
    'ETAPA 2/4'*) UI_STAGE=2; UI_STAGE_START=6; UI_STAGE_TOTAL=4;;
    'ETAPA 3/4'*) UI_STAGE=3; UI_STAGE_START=10; UI_STAGE_TOTAL=6;;
    'ETAPA 4/4'*) UI_STAGE=4; UI_STAGE_START=16; UI_STAGE_TOTAL=4;;
  esac
  local pad=$(( (UI_WIDTH-4-${#1})/2 ))
  (( pad < 0 )) && pad=0
  ui_line "$(printf '%*s%s' "$pad" '' "$1")" "$UI_YELLOW"
  ui_border
}
ui_progress() {
  local msg=$1 label status
  UI_STEP=$((UI_STEP+1)); UI_PANEL_STEP=$UI_STEP
  ui_stage_percent
  printf -v label 'MARCO %02d/%02d' "$UI_STEP" "$UI_TOTAL"
  printf -v status 'E:%d%% G:%d%%' "$UI_STAGE_PCT" "$UI_GLOBAL_PCT"
  ui_record progresso "$label" "$msg" "$status"
  ui_table_header; ui_table_row "$label" "$msg" "OK" "$UI_GREEN"
  if (( UI_TTY && UI_COLOR )); then
    ui_progress_display; UI_PENDING=1
  fi
}
ui_error() {
  if (( ! UI_OPEN )); then ui_panel 'FALHA NA INSTALAÇÃO'; fi
  ui_field 'ERRO' "$*" "$UI_RED"; ui_close
}
say() { ui_record mensagem Ação "$*" "EM CURSO"; ui_table_header; ui_table_row "Ação" "$*" "EM CURSO" "$UI_YELLOW"; }
fail() { ui_error "$*"; exit 1; }
ui_package() {
  local label=$1 log rc=0 line count=0
  shift
  log=$(mktemp "$SESSION_DATA_DIR/git-menu-install.XXXXXXXX") || return 1
  ui_field 'Ação' "$label — em andamento"
  "$@" >"$log" 2>&1 || rc=$?
  if (( rc != 0 )); then
    ui_field 'Código de saída' "$rc" "$UI_RED"
    while IFS= read -r line; do
      (( count+=1 )); ui_record mensagem Diagnóstico "$line" ERRO; ui_table_header; ui_table_row "Diagnóstico" "$line" ERRO "$UI_RED"
      (( count >= 8 )) && break
    done < <(tail -n 8 -- "$log")
  fi
  rm -f -- "$log"
  return "$rc"
}
have_tkinter() { command -v python3 >/dev/null 2>&1 && python3 -c 'import tkinter, tkinter.ttk, urllib.request, json, threading, subprocess' >/dev/null 2>&1; }
version_at_least() {
  local actual="$1" required="$2" first
  command -v sort >/dev/null 2>&1 || return 1
  first="$(printf '%s\n%s\n' "$actual" "$required" | sort -V | head -n1)"
  [[ "$first" == "$required" ]]
}
command_version() {
  case "$1" in
    python3) python3 --version 2>&1 | awk '{print $2}' ;;
    curl) curl --version 2>/dev/null | head -n1 | awk '{print $2}' ;;
    jq) jq --version 2>/dev/null | sed 's/^jq-//' ;;
    zenity) zenity --version 2>/dev/null | head -n1 ;;
    git) git --version 2>/dev/null | awk '{print $3}' ;;
    *) printf '0' ;;
  esac
}

ui_panel 'GIT-MENU Desktop V1.0.0 | INSTALADOR LINUX'
ui_field 'Autor' 'Everaldo Costa Silva'
ui_field 'Licença' 'MIT'
ui_field 'Progresso' '20 marcos reais de instalação'
ui_field 'Início' "$(date '+%d/%m/%Y %H:%M:%S')"
ui_panel 'ETAPA 1/4 | DIAGNÓSTICO E DEPENDÊNCIAS'
[[ -r /etc/os-release ]] && . /etc/os-release || true
DISTRO="${PRETTY_NAME:-Linux não identificado}"
ui_field 'Sistema' "$DISTRO"
ui_field 'Kernel' "$(uname -r)"
ui_field 'Arquitetura' "$(uname -m)"
ui_field 'Usuário' "${USER:-$(id -un)}"
ui_progress 'Ambiente identificado'

PM=''; PACKAGES=(); UPDATE=(); INSTALL=()
if command -v apt-get >/dev/null 2>&1; then
  PM=apt; PACKAGES=(python3 python3-tk curl jq git coreutils diffutils findutils tar gzip zenity); UPDATE=(apt-get update); INSTALL=(apt-get install -y)
elif command -v dnf >/dev/null 2>&1; then
  PM=dnf; PACKAGES=(python3 python3-tkinter curl jq git coreutils diffutils findutils tar gzip zenity); UPDATE=(dnf makecache); INSTALL=(dnf install -y)
elif command -v yum >/dev/null 2>&1; then
  PM=yum; PACKAGES=(python3 python3-tkinter curl jq git coreutils diffutils findutils tar gzip zenity); UPDATE=(); INSTALL=(yum install -y)
elif command -v pacman >/dev/null 2>&1; then
  PM=pacman; PACKAGES=(python tk curl jq git coreutils diffutils findutils tar gzip zenity); UPDATE=(); INSTALL=(pacman -S --needed --noconfirm)
elif command -v zypper >/dev/null 2>&1; then
  PM=zypper; PACKAGES=(python3 python3-tk curl jq git coreutils diffutils findutils tar gzip zenity); UPDATE=(zypper --non-interactive refresh); INSTALL=(zypper --non-interactive install -y)
elif command -v apk >/dev/null 2>&1; then
  PM=apk; PACKAGES=(python3 py3-tkinter curl jq git coreutils diffutils findutils tar gzip zenity); UPDATE=(apk update); INSTALL=(apk add --no-cache)
else
  fail 'Gerenciador de pacotes não reconhecido. Compatíveis: apt, dnf, yum, pacman, zypper e apk. Instalação interrompida sem alterar o aplicativo.'
fi
ui_field 'Gerenciador de pacotes' "$PM"
ui_progress 'Gerenciador identificado'

if command -v sudo >/dev/null 2>&1; then PRIV=(sudo)
elif command -v doas >/dev/null 2>&1; then PRIV=(doas)
else PRIV=(); fi
MIN_PYTHON='3.8'; MIN_CURL='7.60.0'; MIN_JQ='1.5'; MIN_GIT='2.20.0'
missing=0
for c in python3 curl jq git tar gzip zenity diff cmp find base64; do command -v "$c" >/dev/null 2>&1 || { ui_field "$c" 'AUSENTE' "$UI_RED"; missing=1; }; done
have_tkinter || { ui_field 'Python/Tkinter' 'AUSENTE OU INOPERANTE' "$UI_RED"; missing=1; }
for spec in "python3:$MIN_PYTHON" "curl:$MIN_CURL" "jq:$MIN_JQ" "git:$MIN_GIT"; do
  c="${spec%%:*}"; req="${spec#*:}"
  if command -v "$c" >/dev/null 2>&1; then
    got="$(command_version "$c" || true)"
    if ! version_at_least "$got" "$req"; then ui_field "$c" "INSUFICIENTE | ${got:-desconhecida} | mínimo $req" "$UI_RED"; missing=1
    else ui_field "$c" "$got | mínimo $req | OK" "$UI_GREEN"; fi
  fi
done
ui_progress 'Dependências e versões verificadas'
if (( missing )); then
  ((${#PRIV[@]})) || fail 'Faltam dependências/versões e não há sudo/doas. Nenhum arquivo do aplicativo foi alterado.'
  say "Instalando dependencias pelo gerenciador $PM."
  ui_close
  if [[ "${PRIV[0]}" == sudo ]]; then sudo -v || fail 'Autenticacao sudo recusada.'; fi
  ui_panel 'ETAPA 1/4 | PREPARAÇÃO DE PACOTES' 
  if ((${#UPDATE[@]})); then ui_package "Atualizando indices" "${PRIV[@]}" "${UPDATE[@]}" || fail 'Falha ao atualizar os índices de pacotes. O aplicativo ainda não foi alterado.'; fi
  ui_progress "Indices processados"
  ui_package "Instalando dependencias" "${PRIV[@]}" "${INSTALL[@]}" "${PACKAGES[@]}" || fail 'Falha ao instalar dependências. O aplicativo ainda não foi alterado.'
else
  ui_field 'Instalação de pacotes' 'Desnecessária' "$UI_GREEN"
  ui_progress 'Atualização de índices dispensada'
fi
ui_progress 'Preparação dos pacotes concluída'

say 'Revalidando dependências e versões mínimas.'
for c in python3 curl jq git tar gzip zenity diff cmp find base64; do command -v "$c" >/dev/null 2>&1 || fail "Dependência ausente após instalação: $c"; done
have_tkinter || fail 'Tkinter ou módulos Python necessários não funcionam após a instalação.'
for spec in "python3:$MIN_PYTHON" "curl:$MIN_CURL" "jq:$MIN_JQ" "git:$MIN_GIT"; do
  c="${spec%%:*}"; req="${spec#*:}"; got="$(command_version "$c" || true)"
  version_at_least "$got" "$req" || fail "Versão insuficiente para $c: atual=${got:-desconhecida}; mínimo=$req. Nenhum arquivo do aplicativo foi alterado."
done
python3 -c 'import tkinter, tkinter.ttk, urllib.request, json, threading, subprocess' || fail 'Falha no teste funcional de Python/Tkinter.'

ui_field 'Python/Tkinter' 'FUNCIONAL' "$UI_GREEN"
ui_progress 'Revalidação concluída'
ui_panel 'ETAPA 2/4 | BACKUP E ROLLBACK'
STAMP="$(date '+%Y%m%d-%H%M%S')"
BACKUP_ROOT="$HOME/.local/state/github-manager-backups"
[[ ! -L "$BACKUP_ROOT" ]] || fail 'A pasta de backups é um link simbólico. Operação bloqueada.'
mkdir -p "$BACKUP_ROOT" || fail 'Não foi possível preparar a pasta de backups.'
BACKUP="$(mktemp -d "$BACKUP_ROOT/$STAMP.XXXXXXXX")" || fail 'Não foi possível criar uma pasta exclusiva para o backup.'
chmod 700 "$BACKUP" || fail 'Não foi possível proteger as permissões do backup.'
mkdir -m 700 "$BACKUP/original" || fail 'Não foi possível criar a pasta original do backup.'
ui_progress "Diretório de backup preparado"
{
  printf 'Data: %s\nDistribuição: %s\nGerenciador: %s\n' "$(date -Is 2>/dev/null || date)" "$DISTRO" "$PM"
  for c in python3 curl jq git; do printf '%s: %s\n' "$c" "$(command_version "$c" 2>/dev/null || echo ausente)"; done
} > "$BACKUP/ambiente.txt"
if command -v dpkg-query >/dev/null 2>&1; then dpkg-query -W -f='${binary:Package}\t${Version}\n' > "$BACKUP/pacotes-instalados.txt" 2>/dev/null || true
elif command -v rpm >/dev/null 2>&1; then rpm -qa > "$BACKUP/pacotes-instalados.txt" 2>/dev/null || true
elif command -v pacman >/dev/null 2>&1; then pacman -Q > "$BACKUP/pacotes-instalados.txt" 2>/dev/null || true
elif command -v apk >/dev/null 2>&1; then apk info -vv > "$BACKUP/pacotes-instalados.txt" 2>/dev/null || true
fi
ui_progress 'Inventário do ambiente registrado'
had_base=0; had_desktop=0; had_app_entry=0
[[ ! -L "$BASE" && ! -L "$DESKTOP_ENTRY" && ! -L "$APP_ENTRY" ]] || fail 'Link simbólico detectado em caminho que seria copiado/substituído.'
if [[ -e "$BASE" ]]; then
  [[ -d "$BASE" ]] || fail 'O caminho da instalação existe, mas não é diretório.'
  had_base=1
  cp -a -- "$BASE" "$BACKUP/original/github-manager" || fail 'Não foi possível copiar a instalação anterior.'
fi
if [[ -e "$DESKTOP_ENTRY" ]]; then
  [[ -f "$DESKTOP_ENTRY" ]] || fail 'O atalho da Área de Trabalho não é arquivo regular.'
  had_desktop=1
  cp -a -- "$DESKTOP_ENTRY" "$BACKUP/original/Desktop-GitHub-Manager.desktop" || fail 'Não foi possível copiar o atalho da Área de Trabalho.'
fi
if [[ -e "$APP_ENTRY" ]]; then
  [[ -f "$APP_ENTRY" ]] || fail 'O atalho do menu não é arquivo regular.'
  had_app_entry=1
  cp -a -- "$APP_ENTRY" "$BACKUP/original/Applications-GitHub-Manager.desktop" || fail 'Não foi possível copiar o atalho do menu de aplicações.'
fi
ui_progress 'Estado anterior preservado (quando existente)'
cat > "$BACKUP/rollback.sh" <<ROLLBACK_EOF
#!/usr/bin/env bash
set -Eeuo pipefail
BASE_PATH=$(printf '%q' "$BASE")
DESKTOP_PATH=$(printf '%q' "$DESKTOP_ENTRY")
APP_ENTRY_PATH=$(printf '%q' "$APP_ENTRY")
BACKUP_PATH=$(printf '%q' "$BACKUP")
HAD_BASE=$had_base
HAD_DESKTOP=$had_desktop
HAD_APP_ENTRY=$had_app_entry
[[ -n "\$HOME" && "\$HOME" == /* && "\$HOME" != "/" ]] || { echo "HOME inválido; rollback bloqueado." >&2; exit 1; }
[[ ! -L "\$HOME/.local" && ! -L "\$HOME/.local/share" && ! -L "\$HOME/.local/state" && ! -L "\$HOME/.local/share/applications" ]] || { echo "Diretório pai simbólico; rollback bloqueado." >&2; exit 1; }
[[ "\$BASE_PATH" == "\$HOME/.local/share/github-manager" && "\$BASE_PATH" != "/" && ! -L "\$BASE_PATH" ]] || { echo "Caminho BASE inesperado/link simbólico; rollback bloqueado." >&2; exit 1; }
[[ "\$APP_ENTRY_PATH" == "\$HOME/.local/share/applications/GitHub-Manager.desktop" && ! -L "\$APP_ENTRY_PATH" ]] || { echo "Caminho do menu inesperado/link simbólico; rollback bloqueado." >&2; exit 1; }
[[ -n "\$DESKTOP_PATH" && "\$DESKTOP_PATH" != "/" && "\$DESKTOP_PATH" == */GitHub-Manager.desktop && ! -L "\$DESKTOP_PATH" && ! -L "$(dirname -- "\$DESKTOP_PATH")" ]] || { echo "Caminho da Área de Trabalho inesperado/link simbólico; rollback bloqueado." >&2; exit 1; }
[[ "\$BACKUP_PATH" == "\$HOME/.local/state/github-manager-backups/"* && -d "\$BACKUP_PATH/original" && ! -L "\$BACKUP_PATH" && ! -L "\$BACKUP_PATH/original" && ! -L "\$HOME/.local/state/github-manager-backups" ]] || { echo "Backup inválido; rollback bloqueado." >&2; exit 1; }
if (( HAD_BASE )); then [[ -d "\$BACKUP_PATH/original/github-manager" && ! -L "\$BACKUP_PATH/original/github-manager" ]] || { echo "Cópia original da instalação ausente/inválida; rollback bloqueado." >&2; exit 1; }; fi
if (( HAD_DESKTOP )); then [[ -f "\$BACKUP_PATH/original/Desktop-GitHub-Manager.desktop" && ! -L "\$BACKUP_PATH/original/Desktop-GitHub-Manager.desktop" ]] || { echo "Cópia original do atalho ausente/inválida; rollback bloqueado." >&2; exit 1; }; fi
if (( HAD_APP_ENTRY )); then [[ -f "\$BACKUP_PATH/original/Applications-GitHub-Manager.desktop" && ! -L "\$BACKUP_PATH/original/Applications-GitHub-Manager.desktop" ]] || { echo "Cópia original do menu ausente/inválida; rollback bloqueado." >&2; exit 1; }; fi
STAGE=''
if (( HAD_BASE )); then
  STAGE=\$(mktemp -d "\$HOME/.local/share/.git-menu-restore.XXXXXXXX")
  cp -a -- "\$BACKUP_PATH/original/github-manager" "\$STAGE/github-manager"
fi
DISPLACED=\$(mktemp -d "\$BACKUP_PATH/rollback-displaced.XXXXXXXX")
if [[ -e "\$BASE_PATH" ]]; then
  [[ -d "\$BASE_PATH" && ! -L "\$BASE_PATH" ]] || exit 1
  mv -- "\$BASE_PATH" "\$DISPLACED/github-manager"
fi
if (( HAD_BASE )); then
  if ! mv -- "\$STAGE/github-manager" "\$BASE_PATH"; then
    if [[ ! -e "\$BASE_PATH" && -d "\$DISPLACED/github-manager" ]]; then
      mv -- "\$DISPLACED/github-manager" "\$BASE_PATH" || :
    fi
    echo "Falha ao restaurar a instalação; cópias preservadas." >&2
    exit 1
  fi
  rmdir -- "\$STAGE"
fi
if (( HAD_DESKTOP )); then
  rm -f -- "\$DESKTOP_PATH"
  cp -a -- "\$BACKUP_PATH/original/Desktop-GitHub-Manager.desktop" "\$DESKTOP_PATH"
else
  rm -f -- "\$DESKTOP_PATH"
fi
if (( HAD_APP_ENTRY )); then
  rm -f -- "\$APP_ENTRY_PATH"
  cp -a -- "\$BACKUP_PATH/original/Applications-GitHub-Manager.desktop" "\$APP_ENTRY_PATH"
else
  rm -f -- "\$APP_ENTRY_PATH"
fi
printf 'Rollback concluído. Backup usado: %s\n' "\$BACKUP_PATH"
ROLLBACK_EOF
chmod 700 "$BACKUP/rollback.sh"
trap 'status=$?; if (( status != 0 )); then printf "\nFalha após o backup; tentando restaurar o estado anterior...\n" >&2; "$BACKUP/rollback.sh" || true; fi' EXIT
ui_field 'Backup' 'CONCLUÍDO' "$UI_GREEN"
ui_field 'Local' "$BACKUP"
ui_progress 'Rollback local criado'

ui_panel 'ETAPA 3/4 | INSTALAÇÃO DO APLICATIVO'
[[ ! -L "$BASE" && ! -L "$DESKTOP_DIR" && ! -L "$HOME/.local/share/applications" && ! -L "$DESKTOP_ENTRY" && ! -L "$APP_ENTRY" ]] || fail 'Link simbólico detectado no destino de instalação/atalho.'
mkdir -p "$BASE" "$DESKTOP_DIR" "$HOME/.local/share/applications" || fail 'Não foi possível preparar as pastas de instalação.'
APP="$BASE/github-manager.sh"; GUI="$BASE/github-manager-gui.py"
[[ ! -L "$APP" && ! -L "$GUI" && ! -L "$REPORTER" && ( ! -e "$REPORTER" || -f "$REPORTER" ) ]] || fail 'O núcleo ou a interface existente é um link simbólico. Instalação bloqueada.'
ui_progress "Destinos de instalação preparados"
APP_TMP="$(mktemp "$BASE/.github-manager.sh.XXXXXXXX")" || fail 'Não foi possível preparar o núcleo Bash temporário.'
cat > "$APP_TMP" <<'GITHUB_MANAGER_APP_EOF_9A71C2'
#!/usr/bin/env bash
# MIT License
#
# Copyright (c) 2026 Everaldo Costa Silva
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
umask 077
APP_TITLE="GIT-MENU Desktop"
command -v curl >/dev/null 2>&1 || { printf 'Dependência ausente: curl. Execute novamente o instalador.\n' >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { printf 'Dependência ausente: jq. Execute novamente o instalador.\n' >&2; exit 1; }
if [[ "${1:-}" != "--task" ]]; then
  command -v zenity >/dev/null 2>&1 || { printf 'Dependência ausente: zenity. Execute novamente o instalador.\n' >&2; exit 1; }
fi
GUI_LAST_PROMPT=""
GUI_CANCELLED=0
audit_log() {
  local action="$1" detail="${2:-}"
  detail=${detail//[[:cntrl:]]/?}; action=${action//[[:cntrl:]]/?}
  builtin printf '\nAUDITORIA | %s | %s\n' "$action" "$detail"
}
printf() {
  builtin printf "$@"
  local rendered=""
  if [[ "${1-}" != "-v" ]]; then
    builtin printf -v rendered "$@" 2>/dev/null || rendered=""
    case "$rendered" in
      *$'\n') ;;
      *)
        if [[ -n "${rendered//[[:space:]]/}" ]]; then GUI_LAST_PROMPT="${rendered##*$'\n'}"; fi
        ;;
    esac
  fi
}
gui_read() {
  local _gr_target="${1:-value}" _gr_value="" _gr_prompt="${2:-${GUI_LAST_PROMPT:-Informe o valor solicitado}}" _gr_result
  GUI_LAST_PROMPT=""
  if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then
    _gr_prompt="${_gr_prompt//$'\n'/ }"
    builtin printf '\n__GUI_PROMPT__%s\n' "$_gr_prompt"
    if ! IFS= read -r _gr_value; then _gr_value=""; fi
    builtin printf -v "$_gr_target" '%s' "$_gr_value"
    return 0
  fi
  case "$_gr_prompt" in
    *"Selecione o arquivo local"*) _gr_result=$(zenity --file-selection --title="$APP_TITLE" --text="$_gr_prompt" 2>/dev/null) || _gr_result="";;
    *"Diretório de destino"*) _gr_result=$(zenity --file-selection --directory --title="$APP_TITLE" --text="$_gr_prompt" 2>/dev/null) || _gr_result="";;
    *) _gr_result=$(zenity --entry --title="$APP_TITLE" --text="$_gr_prompt" --width=560 2>/dev/null) || _gr_result="";;
  esac
  builtin printf -v "$_gr_target" '%s' "$_gr_result"
}
ask() {
  gui_read "$1" "$2"
}
PROGRAM_NAME="GIT-MENU Desktop"
API_URL="https://api.github.com"
API_VERSION="2022-11-28"
GITHUB_USER="${GITHUB_USER:-}"
GITHUB_TOKEN="${GITHUB_TOKEN:-}"
export -n GITHUB_TOKEN
if [[ "${1:-}" == "--task" && "${GITHUB_TOKEN_STDIN:-}" == 1 ]]; then
  IFS= read -r GITHUB_TOKEN || { printf 'Credencial indisponível.\n' >&2; exit 1; }
fi
unset GITHUB_TOKEN_STDIN
SSH_KEY="${SSH_KEY:-}"
SESSION_DATA_DIR="$HOME/.local/state/github-manager/session-data"
[[ ! -L "$HOME/.local/state" && ! -L "$HOME/.local/state/github-manager" && ! -L "$SESSION_DATA_DIR" ]] || { printf 'Diretório privado de sessão inválido.\n' >&2; exit 1; }
mkdir -p -- "$SESSION_DATA_DIR" && chmod 700 "$SESSION_DATA_DIR" || { printf 'Não foi possível proteger os dados da sessão.\n' >&2; exit 1; }
TMPDIR="$SESSION_DATA_DIR"; export TMPDIR
SESSION_DIR="$(mktemp -d "$SESSION_DATA_DIR/session.XXXXXXXX")" || { printf 'Não foi possível criar diretório privado da sessão.\n' >&2; exit 1; }
chmod 700 "$SESSION_DIR" || exit 1
cleanup() {
  if [[ -n "${SESSION_DIR:-}" && -d "$SESSION_DIR" && ! -L "$SESSION_DIR" && "$SESSION_DIR" == "$SESSION_DATA_DIR"/session.* ]]; then
    if [[ -O "$SESSION_DIR" ]]; then
      find -P "$SESSION_DIR" -xdev -depth -delete 2>/dev/null || printf 'Aviso: limpeza da sessão incompleta.\n' >&2
    fi
  else
    printf 'AVISO: limpeza bloqueada por validação de caminho.\n' >&2
  fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
valid_name() {
  case "$1" in
    ""|*[!a-zA-Z0-9._-]*) return 1 ;;
    *) return 0 ;;
  esac
}
urlencode() {
  jq -nr --arg value "$1" '$value|@uri'
}
github_curl() {
  [[ -n "$GITHUB_TOKEN" && "$GITHUB_TOKEN" != *$'\r'* && "$GITHUB_TOKEN" != *$'\n'* ]] || return 1
  builtin printf 'Authorization: Bearer %s\n' "$GITHUB_TOKEN" |
    command curl -q --proto '=https' --globoff --connect-timeout 15 --max-time 300 -H @- "$@"
}
api() {
  local method="$1"
  local endpoint="$2"
  local data="${3:-}"
  local output="${4:-$SESSION_DIR/response.json}"
  local status curl_rc
  API_LAST_STATUS=000
  API_LAST_METHOD="$method"
  API_LAST_ENDPOINT="$endpoint"

  case "$output" in
    "$SESSION_DIR"/*) ;;
    *) printf 'Erro: saída da API fora da área temporária protegida.\n' >&2; return 1 ;;
  esac
  if ! mkdir -p "$SESSION_DIR"; then
    printf 'Erro: não foi possível preparar o diretório temporário.\n' >&2
    return 1
  fi
  : > "$output" || {
    printf 'Erro: não foi possível criar o arquivo de resposta: %s\n' "$output" >&2
    return 1
  }

  if [ -n "$data" ]; then
    status=$(github_curl -sS -o "$output" -w '%{http_code}' \
      -X "$method" \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: $API_VERSION" \
      -H "Content-Type: application/json" \
      --data-binary "$data" \
      "$API_URL$endpoint")
    curl_rc=$?
  else
    status=$(github_curl -sS -o "$output" -w '%{http_code}' \
      -X "$method" \
      -H "Accept: application/vnd.github+json" \
      -H "X-GitHub-Api-Version: $API_VERSION" \
      "$API_URL$endpoint")
    curl_rc=$?
  fi

  API_LAST_STATUS="$status"
  if [ "$curl_rc" -ne 0 ]; then
    printf 'Falha de comunicação com o GitHub (curl: %s).\n' "$curl_rc" >&2
    [ -s "$output" ] && jq -r '.message // empty' "$output" 2>/dev/null
    return 1
  fi

  case "$status" in
    200|201|202|204) return 0 ;;
    401)
      printf '\nErro de autenticação (HTTP 401). Token inválido, expirado ou sem permissão.\n'
      printf 'Gere um novo PAT em https://github.com/settings/tokens e tente novamente.\n'
      [ -s "$output" ] && jq -r '.message // empty' "$output" 2>/dev/null
      return 1
      ;;
    403)
      printf '\nAcesso negado (HTTP 403).\n'
      if jq -e '.message | test("rate limit|API rate limit"; "i")' "$output" >/dev/null 2>&1; then
        printf 'Limite de requisições da API do GitHub atingido. Aguarde alguns minutos e tente de novo.\n'
        remaining=$(jq -r '.message // empty' "$output" 2>/dev/null)
        [ -n "$remaining" ] && printf 'Detalhe: %s\n' "$remaining"
      else
        printf 'O token não tem permissão suficiente para esta operação ou o recurso está protegido.\n'
        [ -s "$output" ] && jq -r '.message // empty' "$output" 2>/dev/null
      fi
      return 1
      ;;
    404)
      printf '\nRecurso não encontrado (HTTP 404). Verifique o nome do repositório, branch ou caminho.\n'
      [ -s "$output" ] && jq -r '.message // empty' "$output" 2>/dev/null
      return 1
      ;;
    422)
      printf '\nDados inválidos (HTTP 422). O GitHub rejeitou a operação.\n'
      printf 'Etapa: %s %s\n' "$method" "$endpoint"
      if [ -s "$output" ]; then
        jq -r '.message // empty, (.errors[]? | if type == "object" then to_entries | map("\(.key)=\(.value|tostring)") | join(", ") else tostring end), (.documentation_url // empty)' "$output" 2>/dev/null
      fi
      return 1
      ;;
    429)
      printf '\nMuitas requisições (HTTP 429). Limite de taxa excedido. Aguarde e tente novamente.\n'
      [ -s "$output" ] && jq -r '.message // empty' "$output" 2>/dev/null
      return 1
      ;;
    *)
      printf '\nErro na API do GitHub (HTTP %s).\n' "$status"
      if [ -s "$output" ]; then
        jq -r '.message // .' "$output" 2>/dev/null || cat "$output"
      fi
      return 1
      ;;
  esac
}
ensure_login() {
  if [ -z "$GITHUB_USER" ] || [ -z "$GITHUB_TOKEN" ]; then
    printf '\nFaça login no GitHub primeiro.\n'
    return 1
  fi
  return 0
}
logout_github() {
  GITHUB_USER=""
  GITHUB_TOKEN=""
  SSH_KEY=""
  printf '\nSessão encerrada.\n'
}
list_repositories() {
  local page count repo default_branch private kind path depth indent total=0
  ensure_login || return 1
  page=1
  while :; do
    if ! api GET \
      "/user/repos?affiliation=owner&per_page=100&page=$page&sort=full_name" \
      "" "$SESSION_DIR/repos.json"; then
      return 1
    fi
    count=$(jq 'length' "$SESSION_DIR/repos.json" 2>/dev/null)
    [ -n "$count" ] || return 1
    [ "$count" -gt 0 ] || break
    total=$((total+count))
    while IFS="$(printf '\t')" read -r repo default_branch private; do
      [ -n "$repo" ] || continue
      printf '\n============================================================\n'
      printf 'REPOSITÓRIO      : %s\n' "$repo"
      printf 'BRANCH PRINCIPAL : %s\n' "$default_branch"
      printf 'PRIVADO          : %s\n' "$private"
      printf '%s\n' 'DIRETÓRIOS E SUBPASTAS:'
      if api GET \
        "/repos/$GITHUB_USER/$(urlencode "$repo")/git/trees/$(urlencode "$default_branch")?recursive=1" \
        "" "$SESSION_DIR/tree.json"; then
        if [ "$(jq -r '.truncated // false' "$SESSION_DIR/tree.json" 2>/dev/null)" = "true" ]; then
          printf '  AVISO: a API informou que a árvore foi truncada.\n'
        fi
        jq -r '.tree[]? | select(.type == "tree" or .type == "blob") | [.type,.path] | @tsv' \
          "$SESSION_DIR/tree.json" |
        while IFS="$(printf '\t')" read -r kind path; do
          [ -n "$path" ] || continue
          depth=$(printf '%s\n' "$path" | awk -F '/' '{print NF-1}')
          indent="  "
          while [ "$depth" -gt 0 ]; do
            indent="${indent}  "
            depth=$((depth - 1))
          done
          if [ "$kind" = "tree" ]; then printf '%s📁 %s\n' "$indent" "$path"; else printf '%s📄 %s\n' "$indent" "$path"; fi
        done
        if ! jq -e '.tree[]? | select(.type == "tree" or .type == "blob")' \
          "$SESSION_DIR/tree.json" >/dev/null 2>&1; then
          printf '  (Nenhuma pasta ou arquivo encontrado.)\n'
        fi
      else
        printf '  Não foi possível consultar os diretórios desta branch.\n'
      fi
    done < <(
      jq -r '.[] | [.name,.default_branch,(.private|tostring)] | @tsv' \
        "$SESSION_DIR/repos.json"
    )
    [ "$count" -lt 100 ] && break
    page=$((page + 1))
  done
  if (( total==0 )); then printf "Nenhum repositório encontrado.\n"; fi
}
confirm_creation() {
  local _cc_answer
  while :; do
    ask _cc_answer "Confirma a criação? [1] Criar | [0] Cancelar"
    case "$_cc_answer" in 1|s|S|sim|SIM|Sim) return 0;; 0|n|N|nao|não|NAO|NÃO|'') printf 'Operação cancelada.\n'; return 130;; *) printf 'Opção inválida; escolha 1 ou 0.\n';; esac
  done
}
create_repository_main() {
  local name description visibility payload
  ensure_login || return 1
  printf '\n=== CRIAR REPOSITÓRIO ===\n'
  while :; do
    ask name 'Nome do novo repositório (ex.: projeto-linux; 0 = voltar):'
    [[ "$name" != 0 && -n "$name" ]] || return 130
    if valid_name "$name" && [[ "$name" != . && "$name" != .. && "${#name}" -le 100 ]]; then break; fi
    printf 'Nome inválido. Use letras, números, ponto, hífen ou sublinhado (até 100 caracteres).\n'
  done
  ask description 'Descrição do repositório (ENTER = sem descrição):'
  while :; do
    ask visibility 'Qual a visibilidade do repositório? [1] Privado | [2] Público | [0] Cancelar'
    case "$visibility" in
      1|s|S|sim|SIM|Sim) visibility=true; break;;
      2|n|N|nao|não|NAO|NÃO) visibility=false; break;;
      0|'') return 130;;
      *) printf 'Opção inválida.\n';;
    esac
  done
  printf 'Conta GitHub: %s\nRepositório: %s\nVisibilidade: %s\n' "$GITHUB_USER" "$name" "$([[ "$visibility" == true ]] && printf Privado || printf Público)"
  printf "Descrição: %s\nInicialização: README e branch principal padrão.\n" "${description:-Sem descrição}"
  confirm_creation || return $?
  payload=$(jq -n --arg name "$name" --arg description "$description" --argjson private "$visibility" '{name:$name,description:$description,private:$private,auto_init:true}') || return 1
  printf "Solicitando criação ao GitHub…\n"
  if ! api POST "/user/repos" "$payload" "$SESSION_DIR/create-repository.json"; then
    printf 'Erro: criação não confirmada (HTTP %s).\n' "${API_LAST_STATUS:-000}"
    case "${API_LAST_STATUS:-000}" in
      401) printf 'Ação: abra PREFERÊNCIAS e escolha Trocar usuário GitHub para autenticar novamente.\n';;
      403|404) printf 'Ação: confira o proprietário do recurso e a permissão Administration (write) ou Repository creation (write) do PAT. Para PAT clássico: repo (privado) ou public_repo (público).\n';;
      422) printf 'Ação: confira se o nome já existe ou se a política do GitHub permite a criação.\n';;
      000) printf 'Ação: confira a conexão; verifique a conta antes de repetir.\n';;
    esac
    return 1
  fi
  if ! jq -e --arg name "$name" --argjson private "$visibility" '(.name|ascii_downcase)==($name|ascii_downcase) and .private==$private and (.id|type=="number")' "$SESSION_DIR/create-repository.json" >/dev/null; then
    printf 'Alerta: resposta inesperada após criação; verifique a conta antes de repetir.\n'; return 1
  fi
  printf 'OK: criação confirmada pelo GitHub (HTTP %s).\nRepositório: %s\nBranch principal: %s\n' "${API_LAST_STATUS:-201}" "$(jq -r '.full_name // .name' "$SESSION_DIR/create-repository.json")" "$(jq -r '.default_branch // "indisponível"' "$SESSION_DIR/create-repository.json")"
}

remote_number_pick() {
  local _pick_target="$1" _pick_title="$2" _pick_answer _pick_i _pick_value
  shift 2
  local -a _pick_choices=("$@")
  nav_begin
  printf '\n=== %s ===\n' "$_pick_title"
  if (( ! ${#_pick_choices[@]} )); then printf 'Nenhuma opção disponível.\n'; return 1; fi
  for ((_pick_i=0;_pick_i<${#_pick_choices[@]};_pick_i++)); do
    _pick_value=${_pick_choices[_pick_i]}
    if [[ "$_pick_title" == 'REPOSITÓRIOS DISPONÍVEIS' ]]; then
      if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then nav_item "$((_pick_i+1))" "Repositório: $_pick_value"; else printf '[%d] Repositório: %s\n' "$((_pick_i+1))" "$_pick_value"; fi
    elif [[ "$_pick_title" == "CORRESPONDÊNCIAS REMOTAS PARA COMPARAÇÃO" ]]; then
      local _mr _mb _mp
      IFS=$'\t' read -r _mr _mb _mp <<< "$_pick_value"
      if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then nav_item "$((_pick_i+1))" "Repositório: $_mr | Branch: $_mb | Arquivo: $_mp"; else printf '[%d] Repositório: %s | Branch: %s | Arquivo: %s\n' "$((_pick_i+1))" "$_mr" "$_mb" "$_mp"; fi
    elif [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then nav_item "$((_pick_i+1))" "${_pick_value:-/ (RAIZ)}"
    else printf '[%d] %s\n' "$((_pick_i+1))" "${_pick_value:-/ (RAIZ)}"; fi
  done
  nav_choices "${#_pick_choices[@]}"
  while :; do
    ask _pick_answer "$_pick_title — clique em uma opção ou informe o número [1–${#_pick_choices[@]}] | [0] Voltar ao menu:"
    [[ -z "$_pick_answer" || "$_pick_answer" == 0 ]] && { printf 'Seleção cancelada.\n'; return 130; }
    if [[ "$_pick_answer" =~ ^[1-9][0-9]{0,8}$ ]] && (( 10#$_pick_answer <= ${#_pick_choices[@]} )); then
      _pick_value=${_pick_choices[10#$_pick_answer-1]}
      builtin printf -v "$_pick_target" '%s' "$_pick_value"
      printf 'Selecionado: %s\n' "${_pick_value:-/ (RAIZ)}"
      return 0
    fi
    printf 'Opção inválida.\n'
  done
}
remote_pick_repository() {
  local _rp_target="$1" _rp_first="${2:-}" _rp_page=1 _rp_count _rp_item
  local -a _rp_names=()
  ensure_login || return 1
  printf 'Consultando repositórios da conta: %s\n' "$GITHUB_USER"
  while :; do
    api GET "/user/repos?affiliation=owner&per_page=100&page=$_rp_page&sort=full_name" "" "$SESSION_DIR/pick-repos.json" || return 1
    _rp_count=$(jq -er 'if type=="array" then length else error("Lista inválida") end' "$SESSION_DIR/pick-repos.json") || return 1
    while IFS= read -r _rp_item; do valid_name "$_rp_item" && _rp_names+=("$_rp_item"); done < <(jq -r '.[] | .name | strings' "$SESSION_DIR/pick-repos.json")
    (( _rp_count<100 )) && break
    _rp_page=$((_rp_page+1))
  done
  if [[ -n "$_rp_first" ]]; then
    local -a _rp_sorted=("$_rp_first")
    for _rp_item in "${_rp_names[@]}"; do [[ "$_rp_item" == "$_rp_first" ]] || _rp_sorted+=("$_rp_item"); done
    _rp_names=("${_rp_sorted[@]}")
    printf 'Opção 1 = repositório de origem: %s\n' "$_rp_first"
  fi
  remote_number_pick "$_rp_target" "REPOSITÓRIOS DISPONÍVEIS" "${_rp_names[@]}"
}
remote_pick_branch() {
  local _rb_target="$1" _rb_repo="$2" _rb_default="$3" _rb_mode="${4:-all}" _rb_page=1 _rb_count _rb_item
  local -a _rb_names=()
  printf 'Repositório: %s\nBranch principal: %s\n' "$_rb_repo" "$_rb_default"
  if [[ "$_rb_mode" == main ]]; then
    builtin printf -v "$_rb_target" '%s' "$_rb_default"; return 0
  fi
  while :; do
    api GET "/repos/$GITHUB_USER/$(urlencode "$_rb_repo")/branches?per_page=100&page=$_rb_page" "" "$SESSION_DIR/pick-branches.json" || return 1
    _rb_count=$(jq -er 'if type=="array" then length else error("Lista inválida") end' "$SESSION_DIR/pick-branches.json") || return 1
    while IFS= read -r _rb_item; do
      [[ -n "$_rb_item" && "$_rb_item" != *[[:cntrl:]]* ]] || continue
      [[ "$_rb_mode" == secondary && "$_rb_item" == "$_rb_default" ]] && continue
      _rb_names+=("$_rb_item")
    done < <(jq -r '.[] | .name | strings | select(explode|all(.>=32 and .!=127))' "$SESSION_DIR/pick-branches.json")
    (( _rb_count<100 )) && break
    _rb_page=$((_rb_page+1))
  done
  if (( ${#_rb_names[@]} == 1 )); then
    builtin printf -v "$_rb_target" '%s' "${_rb_names[0]}"
    printf 'Branch (única opção): %s\n' "${_rb_names[0]}"
    return 0
  fi
  remote_number_pick "$_rb_target" "BRANCHES DISPONÍVEIS" "${_rb_names[@]}"
}
nav_begin() {
  if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then builtin printf '\n__GUI_NAV_BEGIN__\n'; fi
}
nav_item() {
  if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then builtin printf '__GUI_NAV_ITEM__%s\t%s\n' "$1" "$2"; fi
}
nav_choices() {
  if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then
    local _nc_i _nc_max=$1 _nc_start=${2:-1}
    builtin printf '__GUI_NAV_CHOICES__'
    for ((_nc_i=_nc_start;_nc_i<=_nc_max;_nc_i++)); do builtin printf '%s ' "$_nc_i"; done
    builtin printf '0\n'
  fi
}
remote_tree_browse() {
  local _nav_target="$1" _nav_type="$2" _nav_mode="$3" _nav_current="${4:-}" _nav_limit="${5:-}" _nav_tree="${6:-$SESSION_DIR/pick-tree.json}" _nav_path _nav_kind _nav_answer _nav_i _nav_role _nav_prompt
  local -a _nav_actions=() _nav_paths=() _nav_labels=()
  while :; do
    nav_begin
    _nav_actions=(); _nav_paths=(); _nav_labels=()
    printf '\n=== NAVEGAÇÃO REMOTA ===\nPasta atual: %s\n' "${_nav_current:-/}"
    if [[ "$_nav_type" == tree && ( "$_nav_mode" != nonroot || -n "$_nav_current" ) ]]; then
      _nav_actions+=(select); _nav_paths+=("$_nav_current"); _nav_labels+=("Selecionar pasta atual: ${_nav_current:-/}")
    fi
    if [[ "$_nav_type" == tree && "$_nav_mode" == destination ]]; then
      _nav_actions+=(create); _nav_paths+=(""); _nav_labels+=("+ Criar nova pasta aqui")
    fi
    if [[ -n "$_nav_current" && "$_nav_current" != "$_nav_limit" ]]; then
      _nav_actions+=(up); _nav_paths+=(""); _nav_labels+=("↑ Subir para pasta pai (..)")
    fi
    while IFS=$'\t' read -r _nav_kind _nav_path; do
      [[ -n "$_nav_path" ]] || continue
      if [[ "$_nav_kind" == tree ]]; then
        _nav_actions+=(down); _nav_paths+=("$_nav_path"); _nav_labels+=("↓ ${_nav_path##*/}/")
      elif [[ "$_nav_type" == blob && "$_nav_kind" == blob ]]; then
        _nav_actions+=(select); _nav_paths+=("$_nav_path"); _nav_labels+=("${_nav_path##*/}")
      fi
    done < <(jq -r --arg parent "$_nav_current" '
      .tree[] | select(.type=="tree" or .type=="blob") |
      select(.path|strings|explode|all(.>=32 and .!=127 and .!=92)) |
      select((.path|split("/")|.[0:-1]|join("/"))==$parent) |
      [.type,.path] | @tsv' "$_nav_tree")
    for ((_nav_i=0;_nav_i<${#_nav_labels[@]};_nav_i++)); do
      printf '[%d] %s\n' "$((_nav_i+1))" "${_nav_labels[_nav_i]}"
    done
    nav_choices "${#_nav_actions[@]}"
    if [[ "$_nav_type" == blob ]]; then _nav_role="ARQUIVO"; else _nav_role="${NAV_ROLE:-PASTA}"; fi
    if [[ "$_nav_type" == tree && "$_nav_mode" != nonroot ]]; then
      _nav_prompt="${_nav_role} — clique em um item; ENTER seleciona a pasta atual (${_nav_current:-/}) | [0] Voltar ao menu:"
    else
      _nav_prompt="${_nav_role} — clique em um item (pasta atual: ${_nav_current:-/}) | [0] Voltar ao menu:"
    fi
    ask _nav_answer "$_nav_prompt"
    if [[ -z "$_nav_answer" && "$_nav_type" == tree && "$_nav_mode" != nonroot ]]; then
      builtin printf -v "$_nav_target" '%s' "$_nav_current"
      printf 'Selecionado: %s\n' "${_nav_current:-/}"
      return 0
    fi
    [[ -z "$_nav_answer" || "$_nav_answer" == 0 ]] && return 130
    if ! [[ "$_nav_answer" =~ ^[1-9][0-9]{0,8}$ ]] || (( 10#$_nav_answer > ${#_nav_actions[@]} )); then
      printf 'Opção inválida.\n'; continue
    fi
    _nav_i=$((10#$_nav_answer-1))
    case "${_nav_actions[_nav_i]}" in
      up) if [[ "$_nav_current" == */* ]]; then _nav_current=${_nav_current%/*}; else _nav_current=""; fi;;
      down) _nav_current=${_nav_paths[_nav_i]};;
      create)
        local _nav_new=""
        ask _nav_new "Pasta pai: ${_nav_current:-/} — nome da nova pasta (0 = voltar):"
        [[ -n "$_nav_new" && "$_nav_new" != 0 ]] || continue
        validate_remote_folder "$_nav_new" || { printf 'Caminho inválido.\n'; continue; }
        _nav_new="${_nav_current:+$_nav_current/}$_nav_new"
        builtin printf -v "$_nav_target" '%s' "$_nav_new"; printf 'Selecionado: %s\n' "$_nav_new"; return 0;;
      select) builtin printf -v "$_nav_target" '%s' "${_nav_paths[_nav_i]}"; printf 'Selecionado: %s\n' "${_nav_paths[_nav_i]:-/}"; return 0;;
    esac
  done
}
remote_pick_tree() {
  local _rt_target="$1" _rt_repo="$2" _rt_branch="$3" _rt_type="$4" _rt_mode="${5:-existing}" _rt_answer _rt_parent _rt_new
  printf 'Repositório: %s\nBranch: %s\n' "$_rt_repo" "$_rt_branch"
  api GET "/repos/$GITHUB_USER/$(urlencode "$_rt_repo")/git/trees/$(urlencode "$_rt_branch")?recursive=1" "" "$SESSION_DIR/pick-tree.json" || return 1
  jq -e '.tree | type=="array"' "$SESSION_DIR/pick-tree.json" >/dev/null || return 1
  if [[ "$(jq -r '.truncated // false' "$SESSION_DIR/pick-tree.json")" == true ]]; then
    printf 'Erro: árvore truncada. Seleção cancelada para evitar lista incompleta.\n'; return 1
  fi
  NAV_ROLE="PASTA"
  if [[ "$_rt_type" == tree && "$_rt_mode" == destination ]]; then
    NAV_ROLE="PASTA DE DESTINO"
  fi
  if [[ "$_rt_type" == tree && "$_rt_mode" == new ]]; then
    NAV_ROLE="PASTA PAI DA NOVA PASTA"
    remote_tree_browse _rt_parent tree existing || return $?
    ask _rt_new "Pasta pai: ${_rt_parent:-/} — informe somente o nome da nova pasta:"
    [[ -n "$_rt_new" ]] || return 130
    validate_remote_folder "$_rt_new" || { printf 'Caminho inválido.\n'; return 1; }
    builtin printf -v "$_rt_target" '%s' "${_rt_parent:+$_rt_parent/}$_rt_new"
  else
    remote_tree_browse "$_rt_target" "$_rt_type" "$_rt_mode"
  fi
}
remote_pick_list_file() {
  local _rf_target="$1" _rf_scope="${2:-}"
  remote_tree_browse "$_rf_target" blob existing "$_rf_scope" "$_rf_scope" "$SESSION_DIR/remote-files-tree.json"
}

select_repository() {
  local name
  ensure_login || return 1
  remote_pick_repository name || return $?
  valid_name "$name" || {
    printf 'Nome inválido.\n'
    return 1
  }
  if ! api GET "/repos/$GITHUB_USER/$(urlencode "$name")" \
    "" "$SESSION_DIR/repo.json"; then
    return 1
  fi
  if [ ! -s "$SESSION_DIR/repo.json" ] || ! jq -e 'type == "object" and (.default_branch | type == "string" and length > 0)' "$SESSION_DIR/repo.json" >/dev/null 2>&1; then
    printf 'Erro: a resposta do GitHub está vazia ou inválida; o repositório não foi selecionado.\n'
    return 1
  fi
  SELECTED_REPO="$name"
  DEFAULT_BRANCH=$(jq -r '.default_branch' "$SESSION_DIR/repo.json") || {
    SELECTED_REPO=""
    DEFAULT_BRANCH=""
    printf 'Erro: não foi possível identificar a branch principal.\n'
    return 1
  }
  return 0
}
upload_file() {
  local file remote_path encoded_repo encoded_path sha http_code answer local_dir
  ensure_login || return 1
  command -v base64 >/dev/null 2>&1 || { printf 'Erro: base64 não está disponível.\n'; return 1; }
  local_dir="$(get_local_base_dir)" || return 1
  printf '\n=== ENVIAR ARQUIVO LOCAL AO GITHUB ===\n'
  printf 'Diretório local configurado: %s\n' "$local_dir"
  select_repository || return $?
  select_local_name "$local_dir" file local_dir || return $?
  case "$file" in ""|"."|".."|*/*|*\\*) printf 'Erro: informe somente o nome do arquivo, sem caminhos.\n'; return 1 ;; esac
  [[ -f "$local_dir/$file" && ! -L "$local_dir/$file" ]] || { printf 'Erro: arquivo não encontrado: %s/%s\n' "$local_dir" "$file"; return 1; }
  [ -r "$local_dir/$file" ] || { printf 'Erro: o arquivo não possui permissão de leitura.\n'; return 1; }
  local fsize
  fsize=$(wc -c < "$local_dir/$file" 2>/dev/null || echo 0)
  if [ "$fsize" -gt 52428800 ]; then
    printf 'AVISO: arquivo com %s bytes. A API Contents do GitHub não é adequada para arquivos grandes (>50 MB).\n' "$fsize"
    printf 'Para arquivos grandes prefira git commit + push ou Git LFS.\n'
  fi
  if [ "$fsize" -gt 104857600 ]; then
    printf 'Erro: arquivo acima de 100 MB. Operação cancelada para evitar falha da API.\n'
    return 1
  fi
  remote_path="$file"
  encoded_repo=$(urlencode "$SELECTED_REPO") || return 1
  encoded_path=$(urlencode_path "$remote_path") || return 1
  if ! base64 < "$local_dir/$file" | tr -d '\r\n' > "$SESSION_DIR/upload-content.b64"; then
    printf 'Erro: não foi possível codificar o arquivo.\n'; return 1
  fi
  http_code=$(github_curl -sS -o "$SESSION_DIR/content.json" -w '%{http_code}' \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$encoded_repo/contents/$encoded_path?ref=$(urlencode "$DEFAULT_BRANCH")") || {
    printf 'Falha de comunicação ao consultar o arquivo remoto.\n'; return 1;
  }
  sha=""
  case "$http_code" in
    200) sha=$(jq -r '.sha // empty' "$SESSION_DIR/content.json"); [ -n "$sha" ] || { printf 'Não foi possível obter o SHA remoto.\n'; return 1; } ;;
    404) ;;
    *) printf 'Erro ao consultar arquivo remoto (HTTP %s).\n' "$http_code"; jq -r '.message // empty' "$SESSION_DIR/content.json" 2>/dev/null; return 1 ;;
  esac
  if [ -n "$sha" ]; then
    printf 'O arquivo já existe na MAIN. Atualizar? (s=ATUALIZA / n=MANTÉM): '
    gui_read answer
    case "$answer" in s|S|sim|SIM) ;; *) printf 'Arquivo remoto mantido. Envio cancelado.\n'; return 0 ;; esac
  fi
  if ! jq -n \
    --arg message "Envio de $remote_path via GIT-MENU Desktop" \
    --rawfile content "$SESSION_DIR/upload-content.b64" \
    --arg branch "$DEFAULT_BRANCH" --arg sha "$sha" \
    '{message:$message,content:($content|gsub("[\\r\\n]";"")),branch:$branch} + (if $sha != "" then {sha:$sha} else {} end)' \
    > "$SESSION_DIR/upload-payload.json"; then
    printf 'Erro ao preparar o envio.\n'; return 1
  fi
  http_code=$(github_curl -sS -o "$SESSION_DIR/upload.json" -w '%{http_code}' -X PUT \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    -H 'Content-Type: application/json' \
    --data-binary "@$SESSION_DIR/upload-payload.json" \
    "$API_URL/repos/$GITHUB_USER/$encoded_repo/contents/$encoded_path") || {
    printf 'Falha de comunicação durante o envio.\n'; return 1;
  }
  case "$http_code" in
    200|201)
      if jq -e '.content.sha and .commit.sha' "$SESSION_DIR/upload.json" >/dev/null 2>&1; then
        printf 'Arquivo enviado/atualizado com sucesso: %s\n' "$remote_path"
      else
        printf 'Erro: a API não confirmou o envio.\n'; jq -r '.message // empty' "$SESSION_DIR/upload.json" 2>/dev/null; return 1
      fi ;;
    *) printf 'Falha no envio (HTTP %s).\n' "$http_code"; jq -r '.message // empty' "$SESSION_DIR/upload.json" 2>/dev/null; return 1 ;;
  esac
}
download_file() {
  local branch path output encoded_path filename repo_encoded local_dir
  select_repository || return $?
  local_dir="$(get_local_base_dir)" || return 1
  remote_pick_branch branch "$SELECTED_REPO" "$DEFAULT_BRANCH" "all" || return $?
  [ -n "$branch" ] || branch="$DEFAULT_BRANCH"
  remote_pick_tree path "$SELECTED_REPO" "$branch" blob existing || return $?
  [ -n "$path" ] || {
    printf 'Caminho inválido.\n'
    return 1
  }
  select_local_directory "$local_dir" local_dir || return $?
  filename="${path##*/}"
  [ -n "$filename" ] || {
    printf 'O caminho informado não contém um nome de arquivo válido.\n'
    return 1
  }
  case "$filename" in ""|"."|".."|*/*|*\\*) printf 'Nome de arquivo remoto inválido.\n'; return 1 ;; esac
  [[ -d "$local_dir" && ! -L "$local_dir" ]] || { printf 'Diretório local inválido ou link simbólico.\n'; return 1; }
  output="$local_dir/$filename"
  if [[ -e "$output" || -L "$output" ]]; then
    printf 'O destino local já existe. Para evitar sobrescrita, download cancelado: %s\n' "$output"
    return 1
  fi
  encoded_path=$(urlencode_path "$path") || return 1
  repo_encoded=$(urlencode "$SELECTED_REPO") || return 1
  if ! api GET \
    "/repos/$GITHUB_USER/$repo_encoded/contents/$encoded_path?ref=$(urlencode "$branch")" \
    "" "$SESSION_DIR/content.json"; then
    return 1
  fi
  if [ "$(jq -r '.type // empty' "$SESSION_DIR/content.json")" != "file" ]; then
    printf 'O caminho informado não corresponde a um arquivo.\n'
    return 1
  fi
  if ! jq -e '(.encoding == "base64") and (.content | type == "string")' "$SESSION_DIR/content.json" >/dev/null; then
    printf "Erro: conteúdo indisponível em base64; download não realizado.\n"; return 1
  fi
  local temp_output
  temp_output="$(mktemp "$local_dir/.github-manager-download.XXXXXXXX")" || { printf 'Não foi possível criar arquivo temporário no destino.\n'; return 1; }
  if ! jq -r '.content // empty' "$SESSION_DIR/content.json" | tr -d '\n' | base64 -d > "$temp_output"; then
    rm -f -- "$temp_output"
    printf 'Falha ao gravar o arquivo temporário; destino final preservado.\n'
    return 1
  fi
  chmod 600 "$temp_output" || { rm -f -- "$temp_output"; return 1; }
  if ! ln -- "$temp_output" "$output"; then
    rm -f -- "$temp_output"
    printf 'O destino passou a existir ou não pode ser criado; nenhum arquivo foi sobrescrito.\n'
    return 1
  fi
  rm -f -- "$temp_output"
  printf '\nArquivo copiado com segurança para: %s\n' "$output"
}
delete_remote_file() {
  local repo branch path message sha payload repo_encoded encoded_path
  ensure_login || return 1
  printf '\n=== EXCLUIR ARQUIVO REMOTO ===\n'
  select_repository || return $?
  repo="$SELECTED_REPO"; repo_encoded=$(urlencode "$repo") || return 1
  remote_pick_branch branch "$repo" "$DEFAULT_BRANCH" all || return $?
  remote_pick_tree path "$repo" "$branch" blob existing || return $?
  jq -e --arg p "$path" 'any(.tree[]; .path==$p and .type=="blob" and (.mode=="100644" or .mode=="100755"))' "$SESSION_DIR/pick-tree.json" >/dev/null || { printf 'Erro: arquivo especial ou indisponível.\n'; return 1; }
  encoded_path=$(urlencode_path "$path") || return 1
  api GET "/repos/$GITHUB_USER/$repo_encoded/contents/$encoded_path?ref=$(urlencode "$branch")" "" "$SESSION_DIR/delete-file-check.json" || return 1
  sha=$(jq -er 'select(.type=="file")|.sha|select(type=="string" and length>0)' "$SESSION_DIR/delete-file-check.json") || { printf 'Erro: SHA do arquivo indisponível.\n'; return 1; }
  jq -e --arg p "$path" --arg sha "$sha" 'any(.tree[];.path==$p and .sha==$sha)' "$SESSION_DIR/pick-tree.json" >/dev/null || { printf 'Erro: arquivo alterado após a seleção. Repita a consulta.\n'; return 1; }
  printf 'Repositório: %s\nBranch: %s\nArquivo: %s\n' "$repo" "$branch" "$path"
  message="Exclusão de $path via GIT-MENU Desktop"
  confirm_deletion || return $?
  payload=$(jq -n --arg message "$message" --arg sha "$sha" --arg branch "$branch" '{message:$message,sha:$sha,branch:$branch}') || return 1
  api DELETE "/repos/$GITHUB_USER/$repo_encoded/contents/$encoded_path" "$payload" "$SESSION_DIR/delete-file-result.json" || return 1
  [[ "${API_LAST_STATUS:-}" == 200 ]] && jq -e '(.commit.sha|type=="string")' "$SESSION_DIR/delete-file-result.json" >/dev/null || { printf 'Erro: exclusão não confirmada.\n'; return 1; }
  printf 'OK: arquivo excluído.\nArquivo: %s\n' "$path"
}
urlencode_path() {
  local remaining component encoded separator
  remaining="$1"
  encoded=""
  separator=""
  while :; do
    case "$remaining" in
      */*) component="${remaining%%/*}"; remaining="${remaining#*/}" ;;
      *) component="$remaining"; remaining="" ;;
    esac
    encoded="${encoded}${separator}$(urlencode "$component")" || return 1
    separator="/"
    [ -n "$remaining" ] || break
  done
  printf '%s' "$encoded"
}
validate_remote_folder() {
  local folder remaining component
  folder="$1"
  [[ -n "$folder" && "$folder" != *[[:cntrl:]]* ]] || return 1
  case "$folder" in /*|*/|*//*|*\\*) return 1 ;; esac
  remaining="$folder"
  while :; do
    case "$remaining" in
      */*) component="${remaining%%/*}"; remaining="${remaining#*/}" ;;
      *) component="$remaining"; remaining="" ;;
    esac
    case "$component" in ""|"."|"..") return 1 ;; esac
    [ -n "$remaining" ] || break
  done
  return 0
}
create_remote_folder() {
  local _cf_mode="$1" _cf_branch _cf_folder _cf_folder_name _cf_parent="" _cf_repo _cf_path _cf_marker _cf_status _cf_payload _cf_empty=0 _cf_ref _cf_location
  ensure_login || return 1
  select_repository || return $?
  _cf_repo=$(urlencode "$SELECTED_REPO") || return 1
  _cf_branch="$DEFAULT_BRANCH"
  if [[ "$_cf_mode" == secondary ]]; then
    remote_pick_branch _cf_branch "$SELECTED_REPO" "$DEFAULT_BRANCH" secondary || return $?
    [[ "$_cf_branch" != "$DEFAULT_BRANCH" && -n "$_cf_branch" ]] || { printf 'Erro: branch secundária inválida.\n'; return 1; }
  fi
  _cf_ref=$(urlencode "$_cf_branch") || return 1
  _cf_status=$(github_curl -sS -o "$SESSION_DIR/create-branch-check.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$_cf_repo/branches/$_cf_ref") || { printf 'Erro: falha de comunicação.\n'; return 1; }
  case "$_cf_status" in
    200) :;;
    404|409)
      if [[ "$_cf_mode" != main ]]; then printf 'Erro: branch secundária inexistente ou indisponível.\n'; return 1; fi
      api GET "/repos/$GITHUB_USER/$_cf_repo/branches?per_page=1" "" "$SESSION_DIR/create-branches-check.json" || return 1
      jq -e 'type=="array" and length==0' "$SESSION_DIR/create-branches-check.json" >/dev/null || { printf 'Erro: branch principal indisponível.\n'; return 1; }
      _cf_empty=1
      printf 'Repositório sem branches. A primeira pasta inicializará a branch principal.\n'
      ;;
    *) printf 'Erro ao consultar branch (HTTP %s).\n' "$_cf_status"; jq -r '.message // empty' "$SESSION_DIR/create-branch-check.json" 2>/dev/null; return 1;;
  esac
  if (( !_cf_empty )); then
    remote_pick_tree _cf_parent "$SELECTED_REPO" "$_cf_branch" tree existing || return $?
  else
    printf 'A primeira pasta será criada na raiz do repositório.\n'
  fi
  while :; do
    ask _cf_folder_name 'Nome da pasta a criar (0 = cancelar):'
    [[ "$_cf_folder_name" != 0 && -n "$_cf_folder_name" ]] || return 130
    if validate_remote_folder "$_cf_folder_name" && [[ "$_cf_folder_name" != */* ]]; then break; fi
    printf 'Nome inválido. Informe apenas o nome da pasta, sem /, . ou ...\n'
  done
  _cf_folder="${_cf_parent:+$_cf_parent/}$_cf_folder_name"
  _cf_path=$(urlencode_path "$_cf_folder") || return 1
  _cf_marker=$(urlencode_path "$_cf_folder/.gitkeep") || return 1
  if (( !_cf_empty )); then
    _cf_status=$(github_curl -sS -o "$SESSION_DIR/create-folder-check.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$_cf_repo/contents/$_cf_path?ref=$_cf_ref") || return 1
    case "$_cf_status" in
      404) :;;
      200) printf 'Erro: o caminho já existe; nenhuma alteração realizada.\n'; return 1;;
      *) printf 'Erro ao verificar destino (HTTP %s).\n' "$_cf_status"; jq -r '.message // empty' "$SESSION_DIR/create-folder-check.json" 2>/dev/null; return 1;;
    esac
  fi
  printf 'Repositório: %s\nBranch: %s\nNova pasta: %s\n' "$SELECTED_REPO" "$_cf_branch" "$_cf_folder"
  printf "Arquivo de controle: .gitkeep\n"
  _cf_payload=$(jq -n --arg message "Criar pasta $_cf_folder via GIT-MENU Desktop" --arg branch "$_cf_branch" --argjson empty "$_cf_empty" '{message:$message,content:"Cg=="} + (if $empty==1 then {} else {branch:$branch} end)') || return 1
  if ! api PUT "/repos/$GITHUB_USER/$_cf_repo/contents/$_cf_marker" "$_cf_payload" "$SESSION_DIR/create-folder-result.json"; then
    printf 'Erro: pasta não criada. Confira a permissão Contents: escrita e a proteção da branch.\n'; return 1
  fi
  if ! jq -e --arg path "$_cf_folder/.gitkeep" '.content.path==$path and (.commit.sha|type=="string")' "$SESSION_DIR/create-folder-result.json" >/dev/null; then
    printf 'Alerta: resposta inesperada após gravação; confira o destino antes de repetir.\n'; return 1
  fi
  printf 'OK: pasta criada.\nPasta: %s\nArquivo de controle: .gitkeep\n' "$_cf_folder"
}
create_folder_main() { create_remote_folder main; }
delete_remote_folder() {
  local _df_mode="$1" _df_branch _df_folder _df_repo _df_ref _df_path _df_sha _df_encoded _df_payload _df_total _df_done=0
  ensure_login || return 1
  printf '\n=== EXCLUIR PASTA REMOTA ===\n'
  select_repository || return $?
  _df_branch="$DEFAULT_BRANCH"
  if [[ "$_df_mode" == secondary ]]; then
    remote_pick_branch _df_branch "$SELECTED_REPO" "$DEFAULT_BRANCH" secondary || return $?
    [[ -n "$_df_branch" && "$_df_branch" != "$DEFAULT_BRANCH" ]] || return 1
  fi
  remote_pick_tree _df_folder "$SELECTED_REPO" "$_df_branch" tree nonroot || return $?
  validate_remote_folder "$_df_folder" || { printf 'Erro: pasta inválida; raiz protegida.\n'; return 1; }
  _df_repo=$(urlencode "$SELECTED_REPO") || return 1
  _df_ref=$(urlencode "$_df_branch") || return 1
  api GET "/repos/$GITHUB_USER/$_df_repo/git/trees/$_df_ref?recursive=1" "" "$SESSION_DIR/delete-folder-tree.json" || return 1
  jq -e '.truncated!=true and (.tree|type=="array")' "$SESSION_DIR/delete-folder-tree.json" >/dev/null || { printf 'Erro: árvore incompleta; nenhuma exclusão realizada.\n'; return 1; }
  jq -e --arg p "$_df_folder/" 'all(.tree[]|select(.path|startswith($p)); .type=="tree" or (.type=="blob" and (.mode=="100644" or .mode=="100755") and (.path|explode|all(.>=32 and .!=127 and .!=92)) and (.sha|type=="string")))' "$SESSION_DIR/delete-folder-tree.json" >/dev/null || { printf 'Erro: arquivo especial ou caminho não suportado na pasta; nenhuma exclusão realizada.\n'; return 1; }
  jq -r --arg p "$_df_folder/" '.tree[]|select(.type=="blob" and (.path|startswith($p)))|[.path,.sha]|@tsv' "$SESSION_DIR/delete-folder-tree.json" > "$SESSION_DIR/delete-folder-files.tsv" || return 1
  _df_total=$(wc -l < "$SESSION_DIR/delete-folder-files.tsv"); (( _df_total>0 )) || { printf 'Nenhum arquivo encontrado; nenhuma alteração realizada.\n'; return 1; }
  printf 'Repositório: %s\nBranch: %s\nPasta: %s\nArquivos a excluir: %s\n' "$SELECTED_REPO" "$_df_branch" "$_df_folder" "$_df_total"
  while IFS=$'\t' read -r _df_path _df_sha; do printf 'Arquivo: %s\n' "$_df_path"; done < "$SESSION_DIR/delete-folder-files.tsv"
  confirm_deletion || return $?
  while IFS=$'\t' read -r _df_path _df_sha; do
    _df_encoded=$(urlencode_path "$_df_path") || return 1
    _df_payload=$(jq -n --arg message "Excluir $_df_path via GIT-MENU Desktop" --arg sha "$_df_sha" --arg branch "$_df_branch" '{message:$message,sha:$sha,branch:$branch}') || return 1
    if ! api DELETE "/repos/$GITHUB_USER/$_df_repo/contents/$_df_encoded" "$_df_payload" "$SESSION_DIR/delete-folder-result.json"; then
      printf 'Erro: exclusão interrompida em %s.\nArquivos excluídos: %s de %s\n' "$_df_path" "$_df_done" "$_df_total"; return 1
    fi
    [[ "${API_LAST_STATUS:-}" == 200 ]] && jq -e '(.commit.sha|type=="string")' "$SESSION_DIR/delete-folder-result.json" >/dev/null || { printf 'Erro: exclusão não confirmada. Arquivos confirmados: %s de %s\n' "$_df_done" "$_df_total"; return 1; }
    _df_done=$((_df_done+1))
    printf 'OK: arquivo excluído: %s\n' "$_df_path"
  done < "$SESSION_DIR/delete-folder-files.tsv"
  printf 'OK: exclusão concluída.\nArquivos excluídos: %s de %s\n' "$_df_done" "$_df_total"
}
delete_folder_main() { delete_remote_folder main; }
create_secondary_branch() {
  local branch_name repo_encoded branch_encoded payload commit_sha status
  ensure_login || return 1
  select_repository || return $?
  printf '\n=== CRIAR BRANCH SECUNDÁRIA ===\n'
  ask branch_name "Repositório $SELECTED_REPO — nome da nova branch (0 = voltar):"
  [[ "$branch_name" != 0 && -n "$branch_name" ]] || return 130
  [[ -n "$branch_name" && "$branch_name" != "$DEFAULT_BRANCH" ]] || { printf 'Nome inválido ou igual à principal.\n'; return 1; }
  git check-ref-format "refs/heads/$branch_name" >/dev/null 2>&1 || { printf 'Nome de branch inválido.\n'; return 1; }
  repo_encoded=$(urlencode "$SELECTED_REPO") || return 1
  branch_encoded=$(urlencode "$branch_name") || return 1
  api GET "/repos/$GITHUB_USER/$repo_encoded/branches?per_page=1" "" "$SESSION_DIR/new-branch-existing-list.json" || return 1
  jq -e 'type=="array" and length>0' "$SESSION_DIR/new-branch-existing-list.json" >/dev/null || { printf 'Erro: o repositório ainda não tem uma branch principal inicializada. Crie primeiro um arquivo na MAIN e depois tente criar a branch secundária.\n'; return 1; }
  status=$(github_curl -sS -o "$SESSION_DIR/new-branch-existing.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$repo_encoded/branches/$branch_encoded") || return 1
  case "$status" in 404) :;; 200) printf 'Erro: branch já existe.\n'; return 1;; *) printf 'Erro ao verificar branch (HTTP %s).\n' "$status"; jq -r '.message // empty' "$SESSION_DIR/new-branch-existing.json" 2>/dev/null; return 1;; esac
  api GET "/repos/$GITHUB_USER/$repo_encoded/branches/$(urlencode "$DEFAULT_BRANCH")" "" "$SESSION_DIR/new-branch-base.json" || return 1
  commit_sha=$(jq -er '.commit.sha | select(type=="string" and test("^[0-9a-f]{40}$"))' "$SESSION_DIR/new-branch-base.json") || { printf 'Erro: não foi possível obter o commit atual da branch principal.\n'; return 1; }
  printf 'Repositório: %s\nBranch principal: %s\nNova branch: %s\nPonto de partida: commit atual da branch principal.\n' "$SELECTED_REPO" "$DEFAULT_BRANCH" "$branch_name"
  confirm_creation || return $?
  payload=$(jq -n --arg ref "refs/heads/$branch_name" --arg sha "$commit_sha" '{ref:$ref,sha:$sha}') || return 1
  api POST "/repos/$GITHUB_USER/$repo_encoded/git/refs" "$payload" "$SESSION_DIR/new-branch.json" || return 1
  jq -e --arg ref "refs/heads/$branch_name" --arg sha "$commit_sha" '.ref==$ref and .object.sha==$sha' "$SESSION_DIR/new-branch.json" >/dev/null || { printf 'Erro: confirmação da nova branch indisponível.\n'; return 1; }
  printf 'BRANCH secundária criada: %s\nOK: branch criada a partir da principal; a branch principal não foi alterada.\n' "$branch_name"
}

delete_secondary_branch() {
  local branch_name repo_encoded branch_encoded confirm status
  ensure_login || return 1
  printf "\n=== EXCLUIR BRANCH SECUNDÁRIA ===\n"
  select_repository || return $?
  printf '\nBRANCH PRINCIPAL protegida: %s\n' "$DEFAULT_BRANCH"
  remote_pick_branch branch_name "$SELECTED_REPO" "$DEFAULT_BRANCH" "secondary" || return $?
  [ -n "$branch_name" ] || {
    printf 'Nome de branch inválido.\n'
    return 1
  }
  if [ "$branch_name" = "$DEFAULT_BRANCH" ]; then
    printf 'Operação bloqueada: não é permitido deletar a BRANCH PRINCIPAL.\n'
    return 1
  fi
  repo_encoded=$(urlencode "$SELECTED_REPO") || return 1
  branch_encoded=$(urlencode_path "$branch_name") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/branches/$branch_encoded" "" "$SESSION_DIR/branch-to-delete.json"; then
    printf 'A branch informada não foi localizada ou não pode ser consultada.\n'
    return 1
  fi
  printf '\nRepositório : %s\n' "$SELECTED_REPO"
  printf 'Branch      : %s\n' "$branch_name"
  printf "Atenção: exclusão permanente da branch selecionada.\n"
  confirm_deletion || return $?
  api GET "/repos/$GITHUB_USER/$repo_encoded" "" "$SESSION_DIR/delete-branch-recheck.json" || return 1
  jq -e --arg b "$branch_name" '(.default_branch|type=="string") and .default_branch!=$b' "$SESSION_DIR/delete-branch-recheck.json" >/dev/null || { printf "Erro: branch principal protegida.\n"; return 1; }
  status=$(github_curl -sS -o "$SESSION_DIR/delete-secondary-branch.json" -w '%{http_code}' \
    -X DELETE \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/git/refs/heads/$branch_encoded") || {
    printf 'Falha de comunicação ao deletar a branch.\n'
    return 1
  }
  case "$status" in
    204) printf 'BRANCH secundária "%s" deletada com sucesso.\n' "$branch_name"; audit_log "DELETE_BRANCH" "$SELECTED_REPO/$branch_name" ;;
    *)
      printf 'Falha ao deletar a branch (HTTP %s).\n' "$status"
      jq -r '.message // empty' "$SESSION_DIR/delete-secondary-branch.json" 2>/dev/null
      return 1
      ;;
  esac
}
rename_secondary_branch() {
  local old_branch new_branch repo_encoded old_ref_encoded new_ref_encoded sha payload confirm status
  ensure_login || return 1
  select_repository || return $?
  printf '\nBRANCH PRINCIPAL protegida: %s\n' "$DEFAULT_BRANCH"
  remote_pick_branch old_branch "$SELECTED_REPO" "$DEFAULT_BRANCH" "secondary" || return $?
  [ -n "$old_branch" ] || {
    printf 'Nome de branch inválido.\n'
    return 1
  }
  if [ "$old_branch" = "$DEFAULT_BRANCH" ]; then
    printf 'Operação bloqueada: não é permitido renomear a BRANCH PRINCIPAL.\n'
    return 1
  fi
  printf 'Novo nome da BRANCH secundária: '
  gui_read new_branch
  [ -n "$new_branch" ] || {
    printf 'Novo nome de branch inválido.\n'
    return 1
  }
  [ "$old_branch" != "$new_branch" ] || {
    printf 'O nome novo é igual ao nome atual. Nenhuma alteração realizada.\n'
    return 1
  }
  if [ "$new_branch" = "$DEFAULT_BRANCH" ]; then
    printf 'O novo nome não pode ser o da BRANCH PRINCIPAL.\n'
    return 1
  fi
  if command -v git >/dev/null 2>&1 && ! git check-ref-format "refs/heads/$new_branch" >/dev/null 2>&1; then
    printf 'Novo nome de branch inválido segundo as regras do Git.\n'
    return 1
  fi
  repo_encoded=$(urlencode "$SELECTED_REPO") || return 1
  old_ref_encoded=$(urlencode_path "$old_branch") || return 1
  new_ref_encoded=$(urlencode_path "$new_branch") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/git/ref/heads/$old_ref_encoded" "" "$SESSION_DIR/rename-branch-old-ref.json"; then
    printf 'A BRANCH atual não foi localizada.\n'
    return 1
  fi
  sha=$(jq -r '.object.sha // empty' "$SESSION_DIR/rename-branch-old-ref.json")
  [ -n "$sha" ] || {
    printf 'Não foi possível obter o commit da BRANCH atual.\n'
    return 1
  }
  status=$(github_curl -sS -o "$SESSION_DIR/rename-branch-new-check.json" -w '%{http_code}' \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/git/ref/heads/$new_ref_encoded") || {
    printf 'Falha ao verificar o novo nome da BRANCH.\n'
    return 1
  }
  case "$status" in
    200)
      printf 'Já existe uma BRANCH chamada "%s".\n' "$new_branch"
      return 1
      ;;
    404) ;;
    *)
      printf 'Falha ao verificar o novo nome (HTTP %s).\n' "$status"
      jq -r '.message // empty' "$SESSION_DIR/rename-branch-new-check.json" 2>/dev/null
      return 1
      ;;
  esac
  printf '\nRepositório : %s\n' "$SELECTED_REPO"
  printf 'BRANCH atual: %s\n' "$old_branch"
  printf 'Novo nome   : %s\n' "$new_branch"
  printf 'A operação criará a nova referência e depois excluirá a antiga.\n'
  ask confirm 'Confirma a renomeação da branch? [1] Renomear | [0] Cancelar:'
  [[ "$confirm" == 1 || "$confirm" == RENOMEAR ]] || {
    printf 'Operação cancelada.\n'
    return 0
  }
  payload=$(jq -n --arg ref "refs/heads/$new_branch" --arg sha "$sha" '{ref:$ref,sha:$sha}') || return 1
  if ! api POST "/repos/$GITHUB_USER/$repo_encoded/git/refs" "$payload" "$SESSION_DIR/rename-branch-create.json"; then
    printf 'Não foi possível criar a nova BRANCH; a antiga foi mantida.\n'
    return 1
  fi
  status=$(github_curl -sS -o "$SESSION_DIR/rename-branch-delete.json" -w '%{http_code}' \
    -X DELETE \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/git/refs/heads/$old_ref_encoded") || {
    printf 'A nova BRANCH foi criada, mas houve falha de comunicação ao excluir a antiga.\n'
    printf 'Nova BRANCH: %s | BRANCH antiga ainda pode existir: %s\n' "$new_branch" "$old_branch"
    return 1
  }
  case "$status" in
    204) printf 'BRANCH renomeada: %s -> %s\n' "$old_branch" "$new_branch" ;;
    *)
      printf 'A nova BRANCH foi criada, mas a antiga não foi excluída (HTTP %s).\n' "$status"
      jq -r '.message // empty' "$SESSION_DIR/rename-branch-delete.json" 2>/dev/null
      printf 'Verifique as duas BRANCHES no GitHub antes de repetir a operação.\n'
      return 1
      ;;
  esac
}
create_folder_secondary_branch() { create_remote_folder secondary; }
delete_folder_secondary_branch() { delete_remote_folder secondary; }
rename_folder_secondary_branch() {
  local repo branch_name old_folder new_folder repo_encoded branch_ref_encoded
  local branch_sha commit_tree_sha tree_status old_prefix new_prefix confirm
  local payload new_tree_sha new_commit_sha update_status default_branch
  ensure_login || return 1
  printf '\n=== RENOMEAR PASTA ===\n'
  remote_pick_repository repo || return $?
  valid_name "$repo" || { printf 'Nome de repositório inválido.\n'; return 1; }
  repo_encoded=$(urlencode "$repo") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded" "" "$SESSION_DIR/rename-folder-repo.json"; then
    return 1
  fi
  default_branch=$(jq -r '.default_branch // "main"' "$SESSION_DIR/rename-folder-repo.json")
  SELECTED_REPO="$repo"
  DEFAULT_BRANCH="$default_branch"
  remote_pick_branch branch_name "$repo" "$default_branch" "all" || return $?
  [ -n "$branch_name" ] || branch_name="$default_branch"
  branch_ref_encoded=$(urlencode_path "$branch_name") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/git/ref/heads/$branch_ref_encoded" "" "$SESSION_DIR/rename-folder-branch-ref.json"; then
    printf 'A branch não foi localizada: %s\n' "$branch_name"
    return 1
  fi
  branch_sha=$(jq -r '.object.sha // empty' "$SESSION_DIR/rename-folder-branch-ref.json")
  [ -n "$branch_sha" ] || {
    printf 'Não foi possível obter o commit da branch.\n'
    return 1
  }
  remote_pick_tree old_folder "$repo" "$branch_name" tree nonroot || return $?
  old_folder=$(printf '%s' "$old_folder" | sed 's#^/*##;s#/*$##')
  validate_remote_folder "$old_folder" || {
    printf 'Caminho atual inválido. Exemplo: docs/guias\n'
    return 1
  }
  remote_pick_tree new_folder "$repo" "$branch_name" tree new || return $?
  new_folder=$(printf '%s' "$new_folder" | sed 's#^/*##;s#/*$##')
  validate_remote_folder "$new_folder" || {
    printf 'Novo caminho inválido. Exemplo: docs/manuais\n'
    return 1
  }
  [ "$old_folder" != "$new_folder" ] || {
    printf 'O caminho novo é igual ao atual. Nenhuma alteração realizada.\n'
    return 1
  }
  old_prefix="$old_folder/"
  new_prefix="$new_folder/"
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/git/commits/$branch_sha" "" "$SESSION_DIR/rename-folder-commit.json"; then
    return 1
  fi
  commit_tree_sha=$(jq -r '.tree.sha // empty' "$SESSION_DIR/rename-folder-commit.json")
  [ -n "$commit_tree_sha" ] || {
    printf 'Não foi possível obter a árvore da branch.\n'
    return 1
  }
  tree_status=$(github_curl -sS -o "$SESSION_DIR/rename-folder-tree.json" -w '%{http_code}' \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/git/trees/$commit_tree_sha?recursive=1") || {
    printf 'Falha ao consultar a árvore da branch.\n'
    return 1
  }
  [ "$tree_status" = 200 ] || {
    printf 'Falha ao consultar a árvore (HTTP %s).\n' "$tree_status"
    jq -r '.message // empty' "$SESSION_DIR/rename-folder-tree.json" 2>/dev/null
    return 1
  }
  if [ "$(jq -r '.truncated // false' "$SESSION_DIR/rename-folder-tree.json")" = true ]; then
    printf 'A árvore do repositório foi truncada pela API. Renomeação cancelada para evitar alterações incompletas.\n'
    return 1
  fi
  if ! jq -e --arg prefix "$old_prefix" '.tree[]? | select(.type == "blob" and (.path | startswith($prefix)))' \
    "$SESSION_DIR/rename-folder-tree.json" >/dev/null 2>&1; then
    printf 'A pasta atual não contém arquivos ou não foi encontrada: %s\n' "$old_folder"
    return 1
  fi
  if jq -e --arg prefix "$new_prefix" --arg exact "$new_folder" \
    '.tree[]? | select(.path == $exact or (.path | startswith($prefix)))' \
    "$SESSION_DIR/rename-folder-tree.json" >/dev/null 2>&1; then
    printf 'O destino já existe: %s. Renomeação cancelada para evitar sobrescrita.\n' "$new_folder"
    return 1
  fi
  printf '\nRepositório : %s\n' "$repo"
  printf 'Branch      : %s\n' "$branch_name"
  printf 'Pasta atual : %s\n' "$old_folder"
  printf 'Novo caminho: %s\n' "$new_folder"
  printf 'Arquivos que serão movidos:\n'
  jq -r --arg prefix "$old_prefix" '.tree[]? | select(.type == "blob" and (.path | startswith($prefix))) | .path' \
    "$SESSION_DIR/rename-folder-tree.json"
  ask confirm 'Confirma a renomeação da pasta e dos arquivos listados? [1] Renomear | [0] Cancelar:'
  [[ "$confirm" == 1 || "$confirm" == RENOMEAR ]] || {
    printf 'Operação cancelada.\n'
    return 0
  }
  payload=$(jq -c --arg old_prefix "$old_prefix" --arg new_prefix "$new_prefix" --arg base_tree "$commit_tree_sha" '
    {base_tree:$base_tree,tree:[
      (.tree[]? | select(.type == "blob" and (.path | startswith($old_prefix))) |
        {path:( $new_prefix + (.path | ltrimstr($old_prefix))),mode:.mode,type:"blob",sha:.sha}),
      (.tree[]? | select(.type == "blob" and (.path | startswith($old_prefix))) |
        {path:.path,mode:.mode,type:"blob",sha:null})
    ]}
  ' "$SESSION_DIR/rename-folder-tree.json") || {
    printf 'Não foi possível preparar a árvore da renomeação.\n'
    return 1
  }
  if ! api POST "/repos/$GITHUB_USER/$repo_encoded/git/trees" "$payload" "$SESSION_DIR/rename-folder-new-tree.json"; then
    printf 'Não foi possível criar a nova árvore. A branch não foi alterada.\n'
    return 1
  fi
  new_tree_sha=$(jq -r '.sha // empty' "$SESSION_DIR/rename-folder-new-tree.json")
  [ -n "$new_tree_sha" ] || {
    printf 'A API não retornou o SHA da nova árvore.\n'
    return 1
  }
  payload=$(jq -n \
    --arg message "Renomear pasta $old_folder para $new_folder" \
    --arg tree "$new_tree_sha" \
    --arg parent "$branch_sha" \
    '{message:$message,tree:$tree,parents:[$parent]}') || return 1
  if ! api POST "/repos/$GITHUB_USER/$repo_encoded/git/commits" "$payload" "$SESSION_DIR/rename-folder-new-commit.json"; then
    printf 'Não foi possível criar o commit. A branch não foi alterada.\n'
    return 1
  fi
  new_commit_sha=$(jq -r '.sha // empty' "$SESSION_DIR/rename-folder-new-commit.json")
  [ -n "$new_commit_sha" ] || {
    printf 'A API não retornou o SHA do novo commit.\n'
    return 1
  }
  payload=$(jq -n --arg sha "$new_commit_sha" '{sha:$sha,force:false}') || return 1
  update_status=$(github_curl -sS -o "$SESSION_DIR/rename-folder-update-ref.json" -w '%{http_code}' \
    -X PATCH \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    -H 'Content-Type: application/json' \
    --data-binary "$payload" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/git/refs/heads/$branch_ref_encoded") || {
    printf 'Falha de comunicação ao atualizar a branch.\n'
    return 1
  }
  case "$update_status" in
    200)
      printf 'Pasta renomeada com sucesso: %s -> %s (branch: %s)\n' "$old_folder" "$new_folder" "$branch_name"
      printf 'Os arquivos e subpastas foram preservados no novo caminho.\n'
      audit_log "RENAME_FOLDER" "$repo/$branch_name: $old_folder -> $new_folder"
      ;;
    *)
      printf 'Falha ao atualizar a branch (HTTP %s). A árvore e o commit foram preparados,\n' "$update_status"
      printf 'mas a branch não foi atualizada.\n'
      jq -r '.message // empty' "$SESSION_DIR/rename-folder-update-ref.json" 2>/dev/null
      return 1
      ;;
  esac
}

compare_local_remote_file() {
  local file local_path local_date repo branch path encoded_repo encoded_path
  local remote_date http_code temp_remote local_dir diff_status
  ensure_login || return 1
  local_dir="$(get_local_base_dir)" || return 1
  printf '\n=== COMPARAR ARQUIVO LOCAL COM REMOTO NO GITHUB ===\n'
  printf '\n=== ARQUIVO LOCAL ===\n'
  printf 'Diretório local configurado: %s\n' "$local_dir"
  select_local_name "$local_dir" file local_dir || return $?
  case "$file" in
    ""|"."|".."|*/*|*\\*)
      printf 'Erro: informe somente o nome do arquivo, sem caminhos.\n'
      return 1
      ;;
  esac
  local_path="$local_dir/$file"
  if [ ! -f "$local_path" ] || [ -L "$local_path" ] || [ ! -r "$local_path" ]; then
    printf 'Erro: arquivo local inexistente ou sem permissão de leitura: %s\n' "$local_path"
    return 1
  fi
  if ! command -v diff >/dev/null 2>&1 || ! command -v cmp >/dev/null 2>&1; then
    printf 'Erro: os comandos diff e cmp são necessários.\n'
    return 1
  fi
  local_date=$(stat -c '%y' "$local_path" 2>/dev/null || stat -f '%Sm' "$local_path" 2>/dev/null || printf 'indisponível')
  printf '\n=== ARQUIVO REMOTO NO GITHUB ===\n'
  select_repository || return $?
  repo="$SELECTED_REPO"
  remote_pick_branch branch "$repo" "$DEFAULT_BRANCH" all || return $?
  [[ -n "$branch" ]] || { printf 'Selecione uma branch remota.\n'; return 1; }
  remote_pick_tree path "$repo" "$branch" blob existing || return $?
  [[ -n "$path" ]] || { printf 'Selecione um arquivo remoto.\n'; return 1; }
  encoded_repo=$(urlencode "$repo") || return 1
  encoded_path=$(urlencode_path "$path") || return 1
  http_code=$(github_curl -sS -o "$SESSION_DIR/compare-content.json" -w '%{http_code}' \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$encoded_repo/contents/$encoded_path?ref=$(urlencode "$branch")") || return 1
  if [ "$http_code" != 200 ]; then
    printf 'Erro ao baixar arquivo remoto (HTTP %s).\n' "$http_code"
    jq -r '.message // empty' "$SESSION_DIR/compare-content.json" 2>/dev/null
    return 1
  fi
  if [ "$(jq -r '.type // empty' "$SESSION_DIR/compare-content.json")" != "file" ]; then
    printf 'O resultado remoto não é um arquivo.\n'
    return 1
  fi
  temp_remote="$SESSION_DIR/remote-file"
  if ! jq -e '(.encoding == "base64") and (.content|type=="string")' "$SESSION_DIR/compare-content.json" >/dev/null || ! (set -o pipefail; jq -r '.content' "$SESSION_DIR/compare-content.json" | tr -d '\n' | base64 -d > "$temp_remote"); then
    printf 'Não foi possível decodificar o conteúdo remoto.\n'
    return 1
  fi
  remote_date=$(api GET "/repos/$GITHUB_USER/$encoded_repo/commits?path=$encoded_path&sha=$(urlencode "$branch")&per_page=1" "" "$SESSION_DIR/compare-commits.json" && jq -r '.[0].commit.committer.date // .[0].commit.author.date // "indisponível"' "$SESSION_DIR/compare-commits.json" 2>/dev/null)
  [ -n "$remote_date" ] || remote_date='indisponível'
  printf '\n=== COMPARAÇÃO LOCAL / GITHUB ===\n'
  printf 'ARQUIVO LOCAL  : %s\n' "$local_path"
  printf 'DATA LOCAL     : %s\n' "$local_date"
  printf 'REPOSITÓRIO    : %s/%s\n' "$GITHUB_USER" "$repo"
  printf 'BRANCH REMOTA  : %s\n' "$branch"
  printf 'CAMINHO REMOTO : %s\n' "$path"
  printf 'DATA REMOTA    : %s (último commit)\n' "$remote_date"
  printf '============================================================\n'
  diff_status=0
  cmp -s -- "$local_path" "$temp_remote" || diff_status=$?
  case "$diff_status" in
    0) printf 'Resultado: Arquivos idênticos.\n'; return 0;;
    1) printf 'Resultado: Arquivos diferentes.\nDiferenças: local (-) / remoto (+)\n';;
    *) printf 'Erro: comparação binária não concluída.\n'; return 1;;
  esac
  if diff -u --label "LOCAL: $file" --label "REMOTO: $repo/$path ($branch)" "$local_path" "$temp_remote"; then
    :
  else
    diff_status=$?
    if [ "$diff_status" -gt 1 ]; then
      printf 'Não foi possível gerar a comparação textual; o arquivo pode ser binário.\n'
      return 1
    fi
  fi
  return 0
}
select_attachment_paths() {
  local mode="$1" chosen_folder dir selected normalized index item
  local -a indexes=() paths=()
  dir="$(get_local_base_dir)" || return 1
  printf '\n=== ORIGEM LOCAL ===\n'
  printf 'Selecione a pasta que contém os arquivos.\n'
  select_local_directory "$dir" chosen_folder || return $?
  dir="$chosen_folder"
  while :; do
    if [[ "$mode" == single || "$mode" == multi ]]; then
      local_recursive_file_list "$dir" || return 1
    else
      local_nav_list "$dir" "$mode" || return 1
    fi
    case "$mode" in
      single) printf 'Origem local — clique em um arquivo da pasta atual; a lista também permite trocar de pasta ou cancelar: ';;
      multi) printf 'Origem local — clique nos arquivos para marcar/desmarcar; CONTINUAR confirma a seleção: ';;
      all) printf 'Origem local — clique em “Todos os arquivos” ou em uma subpasta: ';;
    esac
    gui_read selected
    [[ -z "$selected" || "$selected" == 0 ]] && return 130
    local_nav_move "$selected" dir && continue
    paths=()
    if [[ "$mode" == all && "$selected" == 1 ]]; then
      for item in "${LOCAL_FILES[@]}"; do paths+=("$dir/$item"); done
    elif [[ "$mode" != all ]]; then
      normalized=${selected//,/ }
      read -r -a indexes <<< "$normalized"
      if [[ "$mode" == single && ${#indexes[@]} != 1 ]]; then printf 'Escolha somente um número.\n'; continue; fi
      for index in "${indexes[@]}"; do
        if ! local_number_valid "$index"; then paths=(); break; fi
        item="$dir/${LOCAL_FILES[10#$index-1]}"
        local duplicate=0 existing
        for existing in "${paths[@]}"; do [[ "$existing" == "$item" ]] && duplicate=1; done
        (( duplicate )) || paths+=("$item")
      done
    fi
    (( ${#paths[@]} )) && break
    printf 'Seleção inválida.\n'
  done
  GITHUB_ATTACHMENTS_JSON="$(builtin printf '%s\0' "${paths[@]}" | python3 -c 'import sys,json; print(json.dumps([x.decode("utf-8") for x in sys.stdin.buffer.read().split(b"\0") if x],ensure_ascii=False))')" || return 1
  GITHUB_ATTACHMENTS_BASE_DIR="$dir"
  printf '\n=== ORIGEM SELECIONADA ===\nPasta: %s\nArquivos: %d\n' "$dir" "${#paths[@]}"
  for item in "${paths[@]}"; do printf '  %s\n' "${item#"$dir"/}"; done
}
transfer_all_files() {
  local transfer_mode
  printf '\n=== ENVIAR / MOVER TODOS OS ARQUIVOS ===\n[1] Enviar todos os arquivos de uma pasta local (sem excluir a origem)\n[2] Mover arquivos de uma pasta remota entre branches/repositórios\n[0] Voltar ao menu\n'
  ask transfer_mode 'O que deseja fazer? [1] Enviar arquivos de uma pasta local | [2] Mover arquivos remotos | [0] Voltar ao menu:'
  case "$transfer_mode" in
    1) select_attachment_paths all || return $?; upload_selected_attachments;;
    2) move_all_branch_flexible;;
    0|'') return 130;;
    *) printf 'Opção inválida.\n'; return 1;;
  esac
}
upload_selected_attachments() {
  if [[ -z "${GITHUB_ATTACHMENTS_JSON:-}" ]]; then
    select_attachment_paths multi || return $?
  fi
  local attachments_json="${GITHUB_ATTACHMENTS_JSON:-[]}"
  local count index file relative_path remote_path encoded_repo encoded_path sha http_code answer failed=0 sent=0 skipped=0 source_root
  local branch dest_folder overwrite_all=""
  ensure_login || return 1
  command -v base64 >/dev/null 2>&1 || { printf 'Erro: base64 nao esta disponivel.\n'; return 1; }
  count=$(jq -e 'if type=="array" and all(.[]; type=="string" and length>0 and (explode|all(.>=32 and .!=127))) then length else error("Lista inválida") end' <<< "$attachments_json" 2>/dev/null) || { printf 'Lista de anexos invalida.\n'; return 1; }
  (( count > 0 )) || { printf 'Nenhum arquivo foi selecionado.\n'; return 1; }
  source_root=${GITHUB_ATTACHMENTS_BASE_DIR:-$(get_local_base_dir)}
  source_root=$(cd -- "$source_root" 2>/dev/null && pwd -P) || { printf 'Pasta local de origem inacessível.\n'; return 1; }
  printf '\n=== ENVIAR %s ARQUIVO(S) ANEXO(S) AO GITHUB ===\n' "$count"
  select_repository || return $?
  remote_pick_branch branch "$SELECTED_REPO" "$DEFAULT_BRANCH" "all" || return $?
  [ -n "$branch" ] || branch="$DEFAULT_BRANCH"
  if ! api GET "/repos/$GITHUB_USER/$(urlencode "$SELECTED_REPO")/branches/$(urlencode "$branch")" "" "$SESSION_DIR/attach-branch.json"; then
    printf 'Branch nao encontrada: %s\n' "$branch"
    return 1
  fi
  remote_pick_tree dest_folder "$SELECTED_REPO" "$branch" tree destination || return $?
  dest_folder=${dest_folder#/}; dest_folder=${dest_folder%/}
  if [ -n "$dest_folder" ]; then
    validate_remote_folder "$dest_folder" || { printf 'Pasta de destino invalida.\n'; return 1; }
  fi
  printf "\n=== DESTINO SELECIONADO ===\nRepositório: %s\nBranch: %s\nPasta: %s\nArquivos: %s\n" "$SELECTED_REPO" "$branch" "${dest_folder:-/}" "$count"
  for ((index=0; index<count; index++)); do
    file=$(jq -er ".[$index] | strings | select(length>0)" <<< "$attachments_json") || return 1
    if [[ "$source_root" == / ]]; then
      [[ "$file" == /* ]] || { printf 'Arquivo fora da pasta de origem: %s\n' "$file"; return 1; }
      relative_path=${file#/}
    else
      [[ "$file" == "$source_root/"* ]] || { printf 'Arquivo fora da pasta de origem: %s\n' "$file"; return 1; }
      relative_path=${file#"$source_root"/}
    fi
    validate_remote_folder "$relative_path" || { printf 'Caminho de arquivo local inválido: %s\n' "$relative_path"; return 1; }
    if [[ -n "$dest_folder" ]]; then remote_path="$dest_folder/$relative_path"; else remote_path="$relative_path"; fi
    printf '  %s  →  %s/%s/%s\n' "$relative_path" "$SELECTED_REPO" "$branch" "$remote_path"
  done
  ask answer 'Confirma o envio de todos os arquivos listados? [1] Enviar | [0] Cancelar:'
  case "$answer" in 1|s|S|sim|SIM) ;; *) printf 'Operação cancelada.\n'; return 130;; esac
  encoded_repo=$(urlencode "$SELECTED_REPO") || return 1
  for ((index=0; index<count; index++)); do
    file=$(jq -r ".[$index]" <<< "$attachments_json") || { failed=$((failed+1)); continue; }
    if [[ ! -f "$file" || -L "$file" || ! -r "$file" ]]; then
      printf '[FALHA] Arquivo inexistente ou sem leitura: %s
' "$file"; failed=$((failed+1)); continue
    fi
    if (( $(wc -c < "$file") > 104857600 )); then printf "[FALHA] Arquivo acima de 100 MB: %s\n" "$file"; failed=$((failed+1)); continue; fi
    if [[ "$source_root" == / ]]; then
      [[ "$file" == /* ]] || { printf '[FALHA] Arquivo fora da pasta de origem: %s\n' "$file"; failed=$((failed+1)); continue; }
      relative_path=${file#/}
    else
      [[ "$file" == "$source_root/"* ]] || { printf '[FALHA] Arquivo fora da pasta de origem: %s\n' "$file"; failed=$((failed+1)); continue; }
      relative_path=${file#"$source_root"/}
    fi
    if [ -n "$dest_folder" ]; then remote_path="$dest_folder/$relative_path"; else remote_path="$relative_path"; fi
    encoded_path=$(urlencode_path "$remote_path") || { failed=$((failed+1)); continue; }
    if ! base64 < "$file" | tr -d '\r\n' > "$SESSION_DIR/upload-content.b64"; then
      printf '[FALHA] Nao foi possivel ler/codificar: %s\n' "$file"; failed=$((failed+1)); continue
    fi
    http_code=$(github_curl -sS -o "$SESSION_DIR/content.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$encoded_repo/contents/$encoded_path?ref=$(urlencode "$branch")") || http_code=000
    sha=""
    case "$http_code" in
      200) sha=$(jq -r 'if .type=="file" then .sha // empty else empty end' "$SESSION_DIR/content.json"); [[ -n "$sha" ]] || { printf "[FALHA] Destino não é arquivo ou SHA indisponível: %s\n" "$remote_path"; failed=$((failed+1)); continue; };;
      404) ;;
      *) printf '[FALHA] Consulta de %s (HTTP %s).\n' "$remote_path" "$http_code"; failed=$((failed+1)); continue;;
    esac
    if [[ -n "$sha" ]]; then
      if [[ -n "$overwrite_all" ]]; then answer=$overwrite_all
      else
        ask answer "$remote_path já existe na branch $branch. [1] Atualizar este | [2] Atualizar todos | [3] Manter todos | [0] Manter este:"
        case "$answer" in 2) overwrite_all=1; answer=1;; 3) overwrite_all=0; answer=0;; esac
      fi
      case "$answer" in 1|s|S|sim|SIM) ;; *) printf '[IGNORADO] %s\n' "$remote_path"; skipped=$((skipped+1)); continue;; esac
    fi
    if ! jq -n --arg message "Envio de $remote_path via GIT-MENU Desktop" --rawfile content "$SESSION_DIR/upload-content.b64" --arg branch "$branch" --arg sha "$sha" '{message:$message,content:($content|gsub("[\\r\\n]";"")),branch:$branch} + (if $sha != "" then {sha:$sha} else {} end)' > "$SESSION_DIR/upload-payload.json"; then
      printf '[FALHA] Preparacao do envio: %s\n' "$remote_path"; failed=$((failed+1)); continue
    fi
    http_code=$(github_curl -sS -o "$SESSION_DIR/upload.json" -w '%{http_code}' -X PUT -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" -H 'Content-Type: application/json' --data-binary "@$SESSION_DIR/upload-payload.json" "$API_URL/repos/$GITHUB_USER/$encoded_repo/contents/$encoded_path") || http_code=000
    if [[ "$http_code" == 200 || "$http_code" == 201 ]] && jq -e '.content.sha and .commit.sha' "$SESSION_DIR/upload.json" >/dev/null 2>&1; then
      printf '[OK] Enviado: %s -> %s/%s/%s\n' "$file" "$SELECTED_REPO" "$branch" "$remote_path"; sent=$((sent+1))
    else
      printf '[FALHA] %s (HTTP %s): %s\n' "$remote_path" "$http_code" "$(jq -r '.message // "sem detalhes"' "$SESSION_DIR/upload.json" 2>/dev/null)"; failed=$((failed+1))
    fi
  done
  printf '\nRESUMO: %s enviado(s), %s com falha, %s ignorado(s), %s selecionado(s) | Repo: %s | Branch: %s | Pasta: %s\n' "$sent" "$failed" "$skipped" "$count" "$SELECTED_REPO" "$branch" "${dest_folder:-/}"
  (( failed == 0 )) || return 1
  (( sent > 0 )) || return 130
  return 0
}
LOCAL_DIR_CONFIG="$HOME/.config/github-manager/current-directory"
get_local_base_dir() {
  local saved_dir="" default_dir=""
  if [[ -r "$LOCAL_DIR_CONFIG" ]]; then
    IFS= read -r saved_dir < "$LOCAL_DIR_CONFIG" || true
  fi
  if [[ -n "$saved_dir" && -d "$saved_dir" ]]; then
    (cd -- "$saved_dir" 2>/dev/null && pwd -P) || pwd -P
  else
    if [[ -n "${XDG_DOWNLOAD_DIR:-}" && -d "$XDG_DOWNLOAD_DIR" ]]; then
      default_dir="$XDG_DOWNLOAD_DIR"
    elif command -v xdg-user-dir >/dev/null 2>&1; then
      default_dir="$(xdg-user-dir DOWNLOAD 2>/dev/null || true)"
    fi
    if [[ -n "$default_dir" && -d "$default_dir" ]]; then
      (cd -- "$default_dir" 2>/dev/null && pwd -P) || pwd -P
    elif [[ -d "$HOME/Downloads" ]]; then
      (cd -- "$HOME/Downloads" 2>/dev/null && pwd -P) || pwd -P
    else
      pwd -P
    fi
  fi
}
local_file_list() {
  local _lf_dir="$1" _lf_mode="${2:-single}" _lf_entry _lf_i _lf_absolute _lf_display _lf_eligible
  local -a _lf_find_args=(-P "$1" -mindepth 1)
  [[ "$_lf_mode" == all || "$_lf_mode" == recursive ]] || _lf_find_args+=(-maxdepth 1)
  _lf_find_args+=(\( -path '*/.git' -o -name .git \) -prune -o \( -type f -o -type l \) -print0)
  LOCAL_FILES=(); LOCAL_DISPLAY_FILES=(); LOCAL_DISPLAY_ELIGIBLE=()
  while IFS= read -r -d '' _lf_entry; do
    _lf_absolute="$_lf_entry"
    if [[ "$_lf_mode" == all || "$_lf_mode" == recursive ]]; then
      if [[ "$_lf_dir" == / ]]; then _lf_entry=${_lf_entry#/}; else _lf_entry=${_lf_entry#"$_lf_dir"/}; fi
    else
      _lf_entry=${_lf_entry##*/}
    fi
    _lf_display="$_lf_entry"
    if [[ "$_lf_display" == *[[:cntrl:]]* ]]; then printf -v _lf_display '%q' "$_lf_display"; fi
    LOCAL_DISPLAY_FILES+=("$_lf_display")
    _lf_eligible=0
    if [[ -r "$_lf_absolute" && -f "$_lf_absolute" && ! -L "$_lf_absolute" && "$_lf_entry" != *[[:cntrl:]]* && "$_lf_entry" != *\\* ]]; then
      LOCAL_FILES+=("$_lf_entry"); _lf_eligible=1
    fi
    LOCAL_DISPLAY_ELIGIBLE+=("$_lf_eligible")
  done < <(find "${_lf_find_args[@]}" 2>/dev/null | sort -z)
  printf '\nARQUIVOS LOCAIS | %s\n' "$_lf_dir"
  printf 'Arquivos encontrados: %d | disponíveis para esta ação: %d\n' "${#LOCAL_DISPLAY_FILES[@]}" "${#LOCAL_FILES[@]}"
  for ((_lf_i=0;_lf_i<${#LOCAL_DISPLAY_FILES[@]};_lf_i++)); do
    if [[ "$_lf_mode" == directory || "$_lf_mode" == all ]]; then
      printf 'Arquivo: %s\n' "${LOCAL_DISPLAY_FILES[_lf_i]}"
    elif [[ "${LOCAL_DISPLAY_ELIGIBLE[_lf_i]}" == 0 ]]; then
      printf 'Arquivo encontrado (indisponível para esta ação): %s\n' "${LOCAL_DISPLAY_FILES[_lf_i]}"
    fi
  done
  if [[ "$_lf_mode" != directory && "$_lf_mode" != all && "$_lf_mode" != recursive && ( "${GUI_EMBEDDED:-0}" != 1 || "$_lf_mode" == multi ) ]]; then
    for ((_lf_i=0;_lf_i<${#LOCAL_FILES[@]};_lf_i++)); do printf '[%d] %s\n' "$((_lf_i+1))" "${LOCAL_FILES[_lf_i]}"; done
  fi
  if (( ! ${#LOCAL_DISPLAY_FILES[@]} )); then printf 'Nenhum arquivo encontrado.\n'; fi
}
local_number_valid() {
  [[ "$1" =~ ^[1-9][0-9]{0,8}$ ]] && (( 10#$1 <= ${#LOCAL_FILES[@]} ))
}
local_recursive_file_list() {
  local _lr_dir="$1" _lr_index
  nav_begin
  [[ -d "$_lr_dir" && -r "$_lr_dir" && -x "$_lr_dir" && ! -L "$_lr_dir" ]] || { printf 'Erro: diretório local inacessível.\n'; return 1; }
  local_file_list "$_lr_dir" recursive
  LOCAL_NAV_PATHS=(); LOCAL_NAV_LABELS=(); LOCAL_NAV_OFFSET=0
  for ((_lr_index=0;_lr_index<${#LOCAL_FILES[@]};_lr_index++)); do
    nav_item "$((_lr_index+1))" "${LOCAL_FILES[_lr_index]}"
  done
  LOCAL_NAV_CUSTOM=$((${#LOCAL_FILES[@]}+1)); LOCAL_NAV_TEXT=''
  nav_item "$LOCAL_NAV_CUSTOM" 'Informar outra pasta local'
  nav_item 0 'Voltar ao menu'
  builtin printf 'Arquivos disponíveis (inclui subpastas):\n'
  if [[ "${GUI_EMBEDDED:-0}" != 1 ]]; then
    for ((_lr_index=0;_lr_index<${#LOCAL_FILES[@]};_lr_index++)); do
      builtin printf '[%d] %s\n' "$((_lr_index+1))" "${LOCAL_FILES[_lr_index]}"
    done
  fi
  if [[ "${GUI_EMBEDDED:-0}" != 1 ]]; then
    builtin printf '[%d] Informar outra pasta local\n[0] Voltar ao menu\n' "$LOCAL_NAV_CUSTOM"
  fi
  nav_choices "$LOCAL_NAV_CUSTOM"
}
local_nav_list() {
  local _ln_dir="$1" _ln_mode="${2:-single}" _ln_item _ln_index
  nav_begin
  [[ -d "$_ln_dir" && -r "$_ln_dir" && -x "$_ln_dir" && ! -L "$_ln_dir" ]] || { printf 'Erro: diretório inacessível.\n'; return 1; }
  local_file_list "$_ln_dir" "$_ln_mode"
  LOCAL_NAV_PATHS=(); LOCAL_NAV_LABELS=()
  LOCAL_NAV_OFFSET=${#LOCAL_FILES[@]}
  if [[ "$_ln_mode" == directory ]]; then LOCAL_NAV_OFFSET=1
  elif [[ "$_ln_mode" == all ]]; then LOCAL_NAV_OFFSET=1; fi
  if [[ ( "$_ln_mode" == single || "$_ln_mode" == search ) && "${GUI_EMBEDDED:-0}" == 1 ]]; then
    for ((_ln_index=0;_ln_index<${#LOCAL_FILES[@]};_ln_index++)); do
      nav_item "$((_ln_index+1))" "${LOCAL_FILES[_ln_index]}"
    done
  fi
  if [[ "$_ln_dir" != / ]]; then
    LOCAL_NAV_PATHS+=("$(dirname -- "$_ln_dir")"); LOCAL_NAV_LABELS+=("↑ Subir para pasta pai (..)")
  fi
  while IFS= read -r -d '' _ln_item; do
    [[ -d "$_ln_item" && ! -L "$_ln_item" && -r "$_ln_item" && -x "$_ln_item" && "${_ln_item##*/}" != *[[:cntrl:]]* ]] || continue
    LOCAL_NAV_PATHS+=("$_ln_item"); LOCAL_NAV_LABELS+=("↓ ${_ln_item##*/}/")
  done < <(find -P "$_ln_dir" -mindepth 1 -maxdepth 1 -type d -print0 2>/dev/null | sort -z)
  printf '\n=== NAVEGAÇÃO DE PASTAS LOCAIS ===\n'
  if [[ "$_ln_mode" == directory ]]; then nav_item 1 'Selecionar pasta atual'; elif [[ "$_ln_mode" == all ]]; then nav_item 1 'Todos os arquivos'; fi
  for ((_ln_index=0;_ln_index<${#LOCAL_NAV_PATHS[@]};_ln_index++)); do nav_item "$((LOCAL_NAV_OFFSET+_ln_index+1))" "${LOCAL_NAV_LABELS[_ln_index]}"; done
  local _ln_last=$((LOCAL_NAV_OFFSET+${#LOCAL_NAV_PATHS[@]}))
  LOCAL_NAV_TEXT=''
  if [[ "$_ln_mode" == search ]]; then _ln_last=$((_ln_last+1)); LOCAL_NAV_TEXT=$_ln_last; nav_item "$LOCAL_NAV_TEXT" 'Pesquisar por texto'; fi
  _ln_last=$((_ln_last+1)); LOCAL_NAV_CUSTOM=$_ln_last
  nav_item "$LOCAL_NAV_CUSTOM" 'Informar caminho'; nav_item 0 'Voltar ao menu'
  builtin printf 'Opções de navegação: '
  if [[ "$_ln_mode" == directory ]]; then builtin printf '[1] Selecionar pasta atual  |  '
  elif [[ "$_ln_mode" == all ]]; then builtin printf '[1] Todos os arquivos  |  '; fi
  for ((_ln_index=0;_ln_index<${#LOCAL_NAV_PATHS[@]};_ln_index++)); do
    builtin printf '[%d] %s  |  ' "$((LOCAL_NAV_OFFSET+_ln_index+1))" "${LOCAL_NAV_LABELS[_ln_index]}"
  done
  [[ -z "$LOCAL_NAV_TEXT" ]] || builtin printf '[%d] Pesquisar por texto  |  ' "$LOCAL_NAV_TEXT"
  builtin printf '[%d] Informar caminho  |  [0] Voltar ao menu\n' "$LOCAL_NAV_CUSTOM"
  nav_choices "$_ln_last"
}
local_nav_move() {
  local _lm_answer="$1" _lm_target="$2" _lm_idx _lm_dir _lm_path
  if [[ "$_lm_answer" == "${LOCAL_NAV_CUSTOM:-}" ]]; then
    printf 'Caminho da pasta (ENTER = manter atual): '; gui_read _lm_path
    [[ -n "$_lm_path" ]] || return 0
    case "$_lm_path" in
      '~') _lm_path="$HOME";;
      '~/'*) _lm_path="$HOME/${_lm_path#\~/}";;
      /*) :;;
      *) _lm_path="${!_lm_target}/$_lm_path";;
    esac
    _lm_dir="$(cd -- "$_lm_path" 2>/dev/null && pwd -P)" || { printf 'Pasta não acessível.\n'; return 0; }
    [[ "$_lm_dir" != *[[:cntrl:]]* && -r "$_lm_dir" && -x "$_lm_dir" ]] || { printf 'Pasta inválida.\n'; return 0; }
    builtin printf -v "$_lm_target" '%s' "$_lm_dir"
    return 0
  fi
  [[ "$_lm_answer" =~ ^[1-9][0-9]{0,8}$ ]] || return 1
  _lm_idx=$((10#$_lm_answer-LOCAL_NAV_OFFSET-1))
  (( _lm_idx>=0 && _lm_idx<${#LOCAL_NAV_PATHS[@]} )) || return 1
  [[ ! -L "${LOCAL_NAV_PATHS[_lm_idx]}" ]] || { printf 'Pasta simbólica não selecionável.\n'; return 0; }
  _lm_dir="$(cd -- "${LOCAL_NAV_PATHS[_lm_idx]}" 2>/dev/null && pwd -P)" || { printf 'Pasta não acessível.\n'; return 0; }
  builtin printf -v "$_lm_target" '%s' "$_lm_dir"
  return 0
}
select_local_name() {
  local _sl_dir="$1" _sl_target="$2" _sl_dir_target="$3" _sl_selected _sl_name
  while :; do
    local_nav_list "$_sl_dir" single || return 1
    ask _sl_selected "Origem local — clique em um arquivo ou subpasta; use as opções da lista para informar caminho ou cancelar:"
    [[ -z "$_sl_selected" || "$_sl_selected" == 0 ]] && return 130
    if local_number_valid "$_sl_selected"; then
      _sl_name="${LOCAL_FILES[10#$_sl_selected-1]}"
      builtin printf -v "$_sl_target" '%s' "$_sl_name"
      builtin printf -v "$_sl_dir_target" '%s' "$_sl_dir"
      printf 'Arquivo selecionado: %s/%s\n' "${_sl_dir%/}" "$_sl_name"
      return 0
    fi
    local_nav_move "$_sl_selected" _sl_dir && continue
    printf 'Opção inválida.\n'
  done
}
select_local_directory() {
  local _sd_dir="$1" _sd_target="$2" _sd_selected
  while :; do
    local_nav_list "$_sd_dir" directory || return 1
    ask _sd_selected "Pasta local — clique em uma subpasta ou em Selecionar pasta atual; use a lista para informar caminho ou cancelar:"
    [[ -z "$_sd_selected" || "$_sd_selected" == 0 ]] && return 130
    if [[ "$_sd_selected" == 1 ]]; then
      builtin printf -v "$_sd_target" '%s' "$_sd_dir"
      printf 'Pasta selecionada: %s\n' "$_sd_dir"
      return 0
    fi
    local_nav_move "$_sd_selected" _sd_dir && continue
    printf 'Opção inválida.\n'
  done
}
list_local_files() {
  local local_dir
  local_dir="$(get_local_base_dir)" || return 1
  local_file_list "$local_dir" all
}
change_current_directory() {
  local requested_dir resolved_dir config_dir temp_config
  local current_dir
  current_dir="$(get_local_base_dir)" || current_dir="$PWD"
  select_local_directory "$current_dir" requested_dir || return $?
  resolved_dir="$requested_dir"
  config_dir="$(dirname "$LOCAL_DIR_CONFIG")"
  mkdir -p "$config_dir" || { printf 'Não foi possível criar a configuração local.\n'; return 1; }
  temp_config="$(mktemp "$config_dir/.current-directory.XXXXXX")" || return 1
  if ! printf '%s\n' "$resolved_dir" > "$temp_config" || ! chmod 600 "$temp_config" || ! mv -f -- "$temp_config" "$LOCAL_DIR_CONFIG"; then
    rm -f -- "$temp_config"
    printf 'Falha ao salvar o diretório local. A configuração anterior foi preservada.\n'
    return 1
  fi
  printf 'Diretório local alterado e salvo: %s\n' "$resolved_dir"
  printf 'As tarefas que usam arquivos locais (comparar, enviar, baixar, listar e anexos)\n'
  printf 'utilizarão este caminho mesmo após fechar e reabrir o aplicativo.\n'
}
search_file() {
  local page count repo default_branch branch path search_term bpage
  ensure_login || return 1
  local search_dir search_choice
  search_dir="$(get_local_base_dir)" || return 1
  while :; do
    local_nav_list "$search_dir" search || return 1
    ask search_choice "Pesquisa remota — clique em um arquivo ou pasta, ou: [$LOCAL_NAV_TEXT] Pesquisar por texto | [0] Voltar:"
    [[ -z "$search_choice" || "$search_choice" == 0 ]] && return 130
    if [[ "$search_choice" == "$LOCAL_NAV_TEXT" ]]; then printf 'Nome ou trecho do nome do arquivo: '; gui_read search_term; break; fi
    if local_number_valid "$search_choice"; then search_term="${LOCAL_FILES[10#$search_choice-1]}"; break; fi
    local_nav_move "$search_choice" search_dir && continue
    printf 'Opção inválida.\n'
  done
  printf "Termo de pesquisa: %s\n" "$search_term"
  : > "$SESSION_DIR/search-hits.txt"
  [ -n "$search_term" ] || {
    printf 'Termo de pesquisa inválido.\n'
    return 1
  }
  page=1
  while :; do
    if ! api GET \
      "/user/repos?affiliation=owner&per_page=100&page=$page&sort=full_name" \
      "" "$SESSION_DIR/repos.json"; then
      return 1
    fi
    count=$(jq 'length' "$SESSION_DIR/repos.json")
    [ "$count" -gt 0 ] || break
    while IFS="$(printf '\t')" read -r repo default_branch; do
      [ -n "$repo" ] || continue
      : > "$SESSION_DIR/search-branches.txt"
      bpage=1
      while :; do
        api GET "/repos/$GITHUB_USER/$(urlencode "$repo")/branches?per_page=100&page=$bpage" "" "$SESSION_DIR/branches.json" || break
        jq -r '.[].name' "$SESSION_DIR/branches.json" >> "$SESSION_DIR/search-branches.txt" || break
        [ "$(jq 'length' "$SESSION_DIR/branches.json")" -ge 100 ] || break
        bpage=$((bpage+1))
      done
      while IFS= read -r branch; do
        [ -n "$branch" ] || continue
        if ! api GET \
          "/repos/$GITHUB_USER/$(urlencode "$repo")/git/trees/$(urlencode "$branch")?recursive=1" \
          "" "$SESSION_DIR/tree.json"; then
          continue
        fi
        if [ "$(jq -r '.truncated // false' "$SESSION_DIR/tree.json")" = "true" ]; then
          printf 'Aviso: árvore truncada em %s / %s; resultados parciais.\n' "$repo" "$branch"
        fi
        jq -r --arg term "$search_term" '
          .tree[]?
          | select(.type == "blob")
          | select(.path | ascii_downcase | contains($term | ascii_downcase))
          | .path
        ' "$SESSION_DIR/tree.json" |
        while IFS= read -r path; do
          printf 'Repositório: %s | Branch: %s | Caminho: %s\n' \
            "$repo" "$branch" "$path"
          echo x >> "$SESSION_DIR/search-hits.txt"
        done
      done < "$SESSION_DIR/search-branches.txt"
    done < <(
      jq -r '.[] | [.name,.default_branch] | @tsv' "$SESSION_DIR/repos.json"
    )
    [ "$count" -lt 100 ] && break
    page=$((page + 1))
  done
  [ -s "$SESSION_DIR/search-hits.txt" ] || printf 'Nenhum arquivo encontrado para o termo: %s\n' "$search_term"
}
clone_third_party_repository() {
  local url destination destination_parent base_dir
  command -v git >/dev/null 2>&1 || {
    printf 'Git não está instalado.\n'
    return 1
  }
  printf 'URL HTTPS ou SSH do repositório: '
  gui_read url
  [ -n "$url" ] || {
    printf 'URL inválida.\n'
    return 1
  }
  case "$url" in
    https://*|ssh://*|git@*:* ) ;;
    *) printf 'Origem bloqueada: use somente URL HTTPS ou SSH. Caminhos locais e protocolos auxiliares não são aceitos.\n'; return 1 ;;
  esac
  base_dir="$(get_local_base_dir)" || return 1
  select_local_directory "$base_dir" base_dir || return $?
  printf 'Nome da pasta de destino (ENTER = nome do repositório): '
  gui_read destination
  if [ -n "$destination" ]; then
    case "$destination" in
      /*) ;;
      *) destination="$base_dir/$destination" ;;
    esac
    destination_parent="$(dirname -- "$destination")"
    [[ -d "$destination_parent" && ! -L "$destination_parent" ]] || { printf 'Pasta pai do destino inexistente ou simbólica.\n'; return 1; }
    [[ ! -e "$destination" && ! -L "$destination" ]] || { printf 'O destino já existe. Clone cancelado para evitar sobrescrita.\n'; return 1; }
    git -c protocol.allow=never -c protocol.https.allow=always -c protocol.ssh.allow=always -c protocol.file.allow=never -c protocol.ext.allow=never clone -- "$url" "$destination"
  else
    git -C "$base_dir" -c protocol.allow=never -c protocol.https.allow=always -c protocol.ssh.allow=always -c protocol.file.allow=never -c protocol.ext.allow=never clone -- "$url"
  fi
}

confirm_deletion() {
  local _cd_answer
  ask _cd_answer "Confirma a exclusão? [1] Excluir | [0] Cancelar:"
  case "$_cd_answer" in 1|DELETAR|deletar|s|S|sim|SIM) return 0;; *) printf 'Operação cancelada.\n'; return 130;; esac
}
delete_repository() {
  local name encoded
  ensure_login || return 1
  printf '\n=== EXCLUIR REPOSITÓRIO ===\n'
  remote_pick_repository name || return $?
  valid_name "$name" || return 1
  encoded=$(urlencode "$name") || return 1
  api GET "/repos/$GITHUB_USER/$encoded" "" "$SESSION_DIR/delete-repo-check.json" || return 1
  printf 'Repositório: %s/%s\nAtenção: exclusão permanente do repositório completo.\n' "$GITHUB_USER" "$name"
  confirm_deletion || return $?
  api DELETE "/repos/$GITHUB_USER/$encoded" || return 1
  [[ "${API_LAST_STATUS:-}" == 204 ]] || { printf 'Erro: exclusão não confirmada pelo GitHub.\n'; return 1; }
  printf 'OK: repositório excluído.\n'
  audit_log DELETE_REPO "$GITHUB_USER/$name"
}
rename_repository() {
  local old_name new_name payload _rr_answer
  ensure_login || return 1
  printf '\n=== RENOMEAR REPOSITÓRIO ===\n'
  remote_pick_repository old_name || return $?
  valid_name "$old_name" || {
    printf 'Nome inválido.\n'
    return 1
  }
  printf 'Novo nome do repositório: '
  gui_read new_name
  valid_name "$new_name" || {
    printf 'Novo nome inválido.\n'
    return 1
  }
  [ "$new_name" != "$old_name" ] || { printf 'O novo nome é igual ao atual; nada a renomear.\n'; return 1; }
  if [ "${new_name,,}" != "${old_name,,}" ] && api GET "/repos/$GITHUB_USER/$(urlencode "$new_name")" "" "$SESSION_DIR/rename-repo-check.json" >/dev/null 2>&1; then
    printf 'Erro: já existe um repositório chamado %s.\n' "$new_name"; return 1
  fi
  printf 'Repositório atual: %s/%s\nNovo nome: %s/%s\n' "$GITHUB_USER" "$old_name" "$GITHUB_USER" "$new_name"
  ask _rr_answer "Confirma a renomeação? [1] Renomear | [0] Cancelar"
  case "$_rr_answer" in 1|s|S|sim|SIM) ;; *) printf 'Operação cancelada.\n'; return 130 ;; esac
  payload=$(jq -n --arg name "$new_name" '{name:$name}') || return 1
  if api PATCH "/repos/$GITHUB_USER/$(urlencode "$old_name")" "$payload"; then
    printf 'OK: repositório renomeado para: %s\n' "$new_name"
    audit_log RENAME_REPO "$GITHUB_USER/$old_name -> $new_name"
  else
    printf 'Erro: renomeação não concluída.\n'; return 1
  fi
}

remote_file_paths() {
  local repo="$1" branch="$2" folder="$3" display_mode="${4:-eligible}" repo_encoded branch_encoded prefix
  repo_encoded=$(urlencode "$repo") || return 1
  branch_encoded=$(urlencode "$branch") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/git/trees/$branch_encoded?recursive=1" "" "$SESSION_DIR/remote-files-tree.json"; then return 1; fi
  if [ "$(jq -r '.truncated // false' "$SESSION_DIR/remote-files-tree.json")" = "true" ]; then
    printf 'Erro: árvore truncada; seleção cancelada para evitar resultados parciais.\n'; return 1
  fi
  if [ -n "$folder" ]; then
    prefix="$folder/"
    if [ "$display_mode" = display ]; then
      jq -r --arg prefix "$prefix" '.tree[]? | select(.type == "blob") | select(.path | startswith($prefix)) | .path' "$SESSION_DIR/remote-files-tree.json" > "$SESSION_DIR/remote-files-paths.txt"
    else
      jq -r --arg prefix "$prefix" '.tree[]? | select(.type == "blob") | select(.path|explode|all(.>=32 and .!=127 and .!=92)) | select(.path | startswith($prefix)) | .path' "$SESSION_DIR/remote-files-tree.json" > "$SESSION_DIR/remote-files-paths.txt"
    fi
  else
    if [ "$display_mode" = display ]; then
      jq -r '.tree[]? | select(.type == "blob") | .path' "$SESSION_DIR/remote-files-tree.json" > "$SESSION_DIR/remote-files-paths.txt"
    else
      jq -r '.tree[]? | select(.type == "blob") | select(.path|explode|all(.>=32 and .!=127 and .!=92)) | .path' "$SESSION_DIR/remote-files-tree.json" > "$SESSION_DIR/remote-files-paths.txt"
    fi
  fi
}

choose_repository_branch() {
  local mode="$1" repo repo_encoded branch
  remote_pick_repository repo || return $?
  valid_name "$repo" || { printf 'Nome de repositório inválido.\n'; return 1; }
  repo_encoded=$(urlencode "$repo") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded" "" "$SESSION_DIR/move-repo.json"; then return 1; fi
  DEFAULT_BRANCH=$(jq -r '.default_branch // "main"' "$SESSION_DIR/move-repo.json")
  if [ "$mode" = "main" ]; then
    branch="$DEFAULT_BRANCH"
    printf 'Usando MAIN: %s\n' "$branch"
  else
    remote_pick_branch branch "$repo" "$DEFAULT_BRANCH" "secondary" || return $?
    [ -n "$branch" ] || { printf 'Informe uma BRANCH secundária.\n'; return 1; }
    [ "$branch" != "$DEFAULT_BRANCH" ] || { printf 'A branch informada é a MAIN, não uma branch secundária.\n'; return 1; }
    if ! api GET "/repos/$GITHUB_USER/$repo_encoded/branches/$(urlencode "$branch")" "" "$SESSION_DIR/move-branch.json"; then return 1; fi
  fi
  SELECTED_REPO="$repo"
  SELECTED_BRANCH="$branch"
}

list_remote_folder_files() {
  local mode="$1" folder total
  ensure_login || return 1
  if [ "$mode" = "main" ]; then printf '\n=== ARQUIVOS DA MAIN ===\n'; else printf '\n=== ARQUIVOS DA BRANCH SECUNDÁRIA ===\n'; fi
  choose_repository_branch "$mode" || return $?
  remote_pick_tree folder "$SELECTED_REPO" "$SELECTED_BRANCH" tree existing || return $?
  folder=${folder#/}; folder=${folder%/}
  if [ -n "$folder" ]; then validate_remote_folder "$folder" || { printf 'Caminho de pasta inválido.\n'; return 1; }; fi
  remote_file_paths "$SELECTED_REPO" "$SELECTED_BRANCH" "$folder" display || return 1
  total=$(wc -l < "$SESSION_DIR/remote-files-paths.txt" | tr -d ' ')
  if [ "$total" -eq 0 ]; then printf 'Nenhum arquivo encontrado.\n'; return 0; fi
  printf '\nRepositório : %s\n' "$SELECTED_REPO"
  printf 'Branch      : %s\n' "$SELECTED_BRANCH"
  printf 'Pasta       : %s\n' "${folder:-/}"
  printf 'Arquivos encontrados: %s\n' "$total"
  while IFS= read -r path; do printf "Arquivo: %s\n" "$path"; done < "$SESSION_DIR/remote-files-paths.txt"
}

move_remote_files() {
  local mode="$1" source_repo source_repo_encoded source_branch source_default source_folder
  local destination_repo destination_repo_encoded destination_branch destination_default destination_folder
  local source_path relative_path destination_path destination_encoded target_status answer
  local selected_numbers index item source_encoded source_sha payload status moved failed
  local -a source_paths=() selected_paths=() destination_paths=() indexes=()
  local -A seen_indexes=() seen_destinations=()
  ensure_login || return 1
  if [[ "$mode" == main ]]; then
    printf '\n=== MOVER ARQUIVO NA MAIN ===\n'
  else
    printf '\n=== MOVER ARQUIVO NA BRANCH SECUNDÁRIA ===\n'
  fi
  printf '\n=== ORIGEM NO GITHUB ===\n'
  remote_pick_repository source_repo || return $?
  valid_name "$source_repo" || { printf 'Repositório de origem inválido.\n'; return 1; }
  source_repo_encoded=$(urlencode "$source_repo") || return 1
  api GET "/repos/$GITHUB_USER/$source_repo_encoded" "" "$SESSION_DIR/move-source-repo.json" || return 1
  source_default=$(jq -er '.default_branch | strings | select(length>0)' "$SESSION_DIR/move-source-repo.json") || { printf 'Branch principal da origem indisponível.\n'; return 1; }
  if [[ "$mode" == main ]]; then
    source_branch="$source_default"
  else
    remote_pick_branch source_branch "$source_repo" "$source_default" secondary || return $?
    [[ -n "$source_branch" && "$source_branch" != "$source_default" ]] || { printf 'Selecione uma branch secundária de origem.\n'; return 1; }
  fi
  printf 'Repositório de origem: %s\nBranch de origem: %s\n' "$source_repo" "$source_branch"
  printf '\nSelecione a pasta remota de origem; pressione ENTER na raiz para usar a raiz do repositório.\n'
  remote_pick_tree source_folder "$source_repo" "$source_branch" tree existing || return $?
  remote_file_paths "$source_repo" "$source_branch" "$source_folder" || return 1
  if [[ -n "$source_folder" ]] && ! jq -e --arg p "$source_folder" 'any(.tree[]; .type=="tree" and .path==$p)' "$SESSION_DIR/remote-files-tree.json" >/dev/null; then
    printf 'A pasta de origem não existe na branch selecionada: %s\n' "$source_folder"
    return 1
  fi
  while IFS= read -r item; do
    [[ -n "$item" ]] || continue
    if jq -e --arg p "$item" 'any(.tree[]; .path==$p and .mode=="100644")' "$SESSION_DIR/remote-files-tree.json" >/dev/null; then
      source_paths+=("$item")
    fi
  done < "$SESSION_DIR/remote-files-paths.txt"
  (("${#source_paths[@]}")) || { printf 'Nenhum arquivo regular disponível na pasta de origem do GitHub.\n'; return 1; }
  printf '\nArquivos remotos disponíveis em %s:\n' "${source_folder:-/}"
  nav_begin
  for ((index=0; index<${#source_paths[@]}; index++)); do
    nav_item "$((index+1))" "${source_paths[index]}"
    [[ "${GUI_EMBEDDED:-0}" == 1 ]] || printf '[%d] %s\n' "$((index+1))" "${source_paths[index]}"
  done
  nav_choices "${#source_paths[@]}"
  while :; do
    printf 'Arquivos por número (clique em vários ou digite separados por vírgula; Enviar confirma): '
    gui_read selected_numbers
    [[ -n "$selected_numbers" ]] || { printf 'Selecione ao menos um arquivo.\n'; continue; }
    selected_numbers=${selected_numbers//,/ }
    read -r -a indexes <<< "$selected_numbers"
    selected_paths=(); seen_indexes=()
    local invalid_selection=0
    for index in "${indexes[@]}"; do
      [[ "$index" =~ ^[1-9][0-9]{0,8}$ ]] || { invalid_selection=1; break; }
      (( 10#$index <= ${#source_paths[@]} )) || { invalid_selection=1; break; }
      item=${source_paths[10#$index-1]}
      if [[ -z "${seen_indexes[$index]+x}" ]]; then
        selected_paths+=("$item")
        seen_indexes[$index]=1
      fi
    done
    (( invalid_selection == 0 && ${#selected_paths[@]} > 0 )) && break
    printf 'Seleção inválida. Use números da lista separados por vírgula.\n'
  done
  printf '\n=== DESTINO NO GITHUB ===\n'
  remote_pick_repository destination_repo "$source_repo" || return $?
  destination_repo_encoded=$(urlencode "$destination_repo") || return 1
  api GET "/repos/$GITHUB_USER/$destination_repo_encoded" "" "$SESSION_DIR/move-destination-repo.json" || return 1
  destination_default=$(jq -er '.default_branch | strings | select(length>0)' "$SESSION_DIR/move-destination-repo.json") || { printf 'Branch principal do destino indisponível.\n'; return 1; }
  remote_pick_branch destination_branch "$destination_repo" "$destination_default" all || return $?
  api GET "/repos/$GITHUB_USER/$destination_repo_encoded/branches/$(urlencode "$destination_branch")" "" "$SESSION_DIR/move-destination-branch.json" || return 1
  printf 'Repositório de destino: %s\nBranch de destino: %s\n' "$destination_repo" "$destination_branch"
  printf '\nSelecione a pasta remota de destino; pressione ENTER na raiz para mover para a raiz do repositório.\n'
  remote_pick_tree destination_folder "$destination_repo" "$destination_branch" tree existing || return $?
  for source_path in "${selected_paths[@]}"; do
    if [[ -n "$source_folder" ]]; then relative_path=${source_path#"$source_folder"/}; else relative_path="$source_path"; fi
    [[ "$relative_path" != "$source_path" || -z "$source_folder" ]] || { printf 'Caminho de origem fora da pasta selecionada: %s\n' "$source_path"; return 1; }
    if [[ -n "$destination_folder" ]]; then destination_path="$destination_folder/$relative_path"; else destination_path="$relative_path"; fi
    if [[ "$source_repo" == "$destination_repo" && "$source_branch" == "$destination_branch" && "$source_path" == "$destination_path" ]]; then
      printf 'Origem e destino são iguais para %s. Nenhum arquivo foi movido.\n' "$source_path"
      return 1
    fi
    [[ -z "${seen_destinations[$destination_path]+x}" ]] || { printf 'Dois arquivos seriam gravados no mesmo destino: %s\n' "$destination_path"; return 1; }
    seen_destinations[$destination_path]=1
    destination_paths+=("$destination_path")
  done
  for destination_path in "${destination_paths[@]}"; do
    destination_encoded=$(urlencode_path "$destination_path") || return 1
    target_status=$(github_curl -sS -o "$SESSION_DIR/move-target.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$destination_repo_encoded/contents/$destination_encoded?ref=$(urlencode "$destination_branch")") || target_status=000
    case "$target_status" in
      404) ;;
      200) printf 'Destino já existe: %s/%s/%s. Nenhum arquivo foi movido.\n' "$destination_repo" "$destination_branch" "$destination_path"; return 1;;
      *) printf 'Não foi possível validar o destino %s (HTTP %s). Nenhum arquivo foi movido.\n' "$destination_path" "$target_status"; jq -r '.message // empty' "$SESSION_DIR/move-target.json" 2>/dev/null; return 1;;
    esac
  done
  printf '\n=== PRÉVIA DA MOVIMENTAÇÃO ===\n'
  printf 'Origem: %s / %s / %s\nDestino: %s / %s / %s\nArquivos: %s\n' "$source_repo" "$source_branch" "${source_folder:-/}" "$destination_repo" "$destination_branch" "${destination_folder:-/}" "${#selected_paths[@]}"
  for ((index=0; index<${#selected_paths[@]}; index++)); do
    printf '  %s  ->  %s\n' "${selected_paths[index]}" "${destination_paths[index]}"
  done
  ask answer 'Confirma mover os arquivos remotos listados? [1] Mover | [0] Cancelar:'
  case "$answer" in 1|s|S|sim|SIM) :;; *) printf 'Operação cancelada. Nenhum arquivo foi alterado.\n'; return 130;; esac
  moved=0; failed=0
  for ((index=0; index<${#selected_paths[@]}; index++)); do
    source_path=${selected_paths[index]}; destination_path=${destination_paths[index]}
    source_encoded=$(urlencode_path "$source_path") || { failed=$((failed+1)); continue; }
    destination_encoded=$(urlencode_path "$destination_path") || { failed=$((failed+1)); continue; }
    if ! api GET "/repos/$GITHUB_USER/$source_repo_encoded/contents/$source_encoded?ref=$(urlencode "$source_branch")" "" "$SESSION_DIR/move-source.json"; then
      printf '[FALHA] Não foi possível ler a origem remota: %s\n' "$source_path"; failed=$((failed+1)); continue
    fi
    source_sha=$(jq -er '.sha | strings | select(length>0)' "$SESSION_DIR/move-source.json") || { printf '[FALHA] SHA da origem indisponível: %s\n' "$source_path"; failed=$((failed+1)); continue; }
    if ! jq -e '.type=="file" and .encoding=="base64" and (.content|type=="string")' "$SESSION_DIR/move-source.json" >/dev/null; then
      printf '[FALHA] Conteúdo remoto não disponível pela API: %s\n' "$source_path"; failed=$((failed+1)); continue
    fi
    if ! jq -n --arg message "Mover $source_path para $destination_repo/$destination_branch/$destination_path via GIT-MENU Desktop" --arg branch "$destination_branch" --slurpfile source "$SESSION_DIR/move-source.json" '{message:$message,branch:$branch,content:($source[0].content|gsub("[\\r\\n]";""))}' > "$SESSION_DIR/move-upload-payload.json"; then
      printf '[FALHA] Não foi possível preparar o destino: %s\n' "$destination_path"; failed=$((failed+1)); continue
    fi
    status=$(github_curl -sS -o "$SESSION_DIR/move-upload.json" -w '%{http_code}' -X PUT \
      -H 'Accept: application/vnd.github+json' \
      -H "X-GitHub-Api-Version: $API_VERSION" \
      -H 'Content-Type: application/json' \
      --data-binary "@$SESSION_DIR/move-upload-payload.json" \
      "$API_URL/repos/$GITHUB_USER/$destination_repo_encoded/contents/$destination_encoded") || status=000
    case "$status" in
      200|201) ;;
      *) printf '[FALHA] Destino não gravado (HTTP %s); origem preservada: %s\n' "$status" "$source_path"; jq -r '.message // empty, (.errors[]? | if type=="object" then to_entries | map("\(.key)=\(.value|tostring)") | join(", ") else tostring end)' "$SESSION_DIR/move-upload.json" 2>/dev/null; failed=$((failed+1)); continue;;
    esac
    if ! jq -e --arg p "$destination_path" '(.content.path==$p) and (.commit.sha|type=="string")' "$SESSION_DIR/move-upload.json" >/dev/null; then
      printf '[FALHA] A API não confirmou o destino; origem preservada: %s\n' "$source_path"; failed=$((failed+1)); continue
    fi
    payload=$(jq -n --arg message "Remover origem após mover para $destination_repo/$destination_branch/$destination_path" --arg sha "$source_sha" --arg branch "$source_branch" '{message:$message,sha:$sha,branch:$branch}') || { printf '[ATENÇÃO] Destino gravado; origem mantida: %s\n' "$source_path"; failed=$((failed+1)); continue; }
    if ! api DELETE "/repos/$GITHUB_USER/$source_repo_encoded/contents/$source_encoded" "$payload" "$SESSION_DIR/move-delete.json"; then
      printf '[ATENÇÃO] Destino gravado, mas origem não removida: %s\n' "$source_path"; failed=$((failed+1)); continue
    fi
    moved=$((moved+1))
    printf '[OK] %s/%s/%s -> %s/%s/%s\n' "$source_repo" "$source_branch" "$source_path" "$destination_repo" "$destination_branch" "$destination_path"
  done
  printf '\nRESUMO: %s movido(s), %s com falha, de %s selecionado(s).\n' "$moved" "$failed" "${#selected_paths[@]}"
  (( failed == 0 ))
}
list_main_repository_files() { list_remote_folder_files "main"; }
list_secondary_branch_files() { list_remote_folder_files "secondary"; }
move_main_repository_files() { move_remote_files "main"; }
move_secondary_branch_files() { move_remote_files "secondary"; }

move_all_files_bulk() {
  local mode="$1" source_folder="${2:-}" destination_folder repo branch repo_encoded branch_encoded
  local destination_repo destination_branch destination_repo_encoded destination_default choice
  local source_path base_name destination_path source_encoded destination_encoded
  local source_status source_sha target_status target_sha payload status total moved failed answer i
  local -a paths=() destinations=()
  ensure_login || return 1
  printf '\n=== MOVIMENTAÇÃO EM LOTE DE ARQUIVOS ===\n'
  printf '\n=== ORIGEM NO GITHUB ===\n'
  remote_pick_repository repo || return $?
  valid_name "$repo" || { printf 'Nome de repositório inválido.\n'; return 1; }
  repo_encoded=$(urlencode "$repo") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded" "" "$SESSION_DIR/bulk-repo.json"; then return 1; fi
  remote_pick_branch branch "$repo" "$(jq -r '.default_branch // "main"' "$SESSION_DIR/bulk-repo.json")" "$mode" || return $?
  [ -n "$branch" ] || { printf 'Branch não informada.\n'; return 1; }
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/branches/$(urlencode "$branch")" "" "$SESSION_DIR/bulk-branch.json"; then
    printf 'A branch "%s" não foi encontrada ou não está acessível.\n' "$branch"
    return 1
  fi
  DEFAULT_BRANCH=$(jq -r '.default_branch // "main"' "$SESSION_DIR/bulk-repo.json")
  if [ "$mode" = "main" ] && [ "$branch" != "$DEFAULT_BRANCH" ]; then
    printf 'Esta opção exige a branch principal do repositório: %s\n' "$DEFAULT_BRANCH"; return 1
  fi
  if [ "$mode" = "secondary" ] && [ "$branch" = "$DEFAULT_BRANCH" ]; then
    printf 'Esta opção exige uma branch secundária, diferente de %s.\n' "$DEFAULT_BRANCH"; return 1
  fi
  SELECTED_REPO="$repo"; SELECTED_BRANCH="$branch"
  printf 'Repositório de origem: %s\nBranch de origem: %s\n' "$repo" "$branch"
  printf '\nSelecione a pasta remota de origem; pressione ENTER na raiz para usar a raiz do repositório.\n'
  remote_pick_tree source_folder "$repo" "$branch" tree existing || return $?
  remote_file_paths "$repo" "$branch" "$source_folder" || return 1
  if [ -n "$source_folder" ] && ! jq -e --arg p "$source_folder" 'any(.tree[]; .type=="tree" and .path==$p)' "$SESSION_DIR/remote-files-tree.json" >/dev/null; then
    printf 'A pasta de origem não existe na branch selecionada: %s\n' "$source_folder"
    return 1
  fi
  printf 'Pasta de origem: %s\n' "${source_folder:-/}"
  printf '\n=== DESTINO NO GITHUB ===\n'
  remote_pick_repository destination_repo "$repo" || return $?
  destination_repo_encoded=$(urlencode "$destination_repo") || return 1
  api GET "/repos/$GITHUB_USER/$destination_repo_encoded" "" "$SESSION_DIR/bulk-destination-repo.json" || return 1
  destination_default=$(jq -er '.default_branch | strings | select(length>0)' "$SESSION_DIR/bulk-destination-repo.json") || { printf 'Branch principal do destino indisponível.\n'; return 1; }
  remote_pick_branch destination_branch "$destination_repo" "$destination_default" all || return $?
  api GET "/repos/$GITHUB_USER/$destination_repo_encoded/branches/$(urlencode "$destination_branch")" "" "$SESSION_DIR/bulk-destination-branch.json" || return 1
  printf 'Repositório de destino: %s\nBranch de destino: %s\n' "$destination_repo" "$destination_branch"
  printf '\nSelecione a pasta remota de destino; pressione ENTER na raiz para mover para a raiz do repositório.\n'
  remote_pick_tree destination_folder "$destination_repo" "$destination_branch" tree existing || return $?
  if [[ "$destination_repo" == "$repo" && "$destination_branch" == "$branch" ]] && { [ "$destination_folder" = "$source_folder" ] || { [ -n "$source_folder" ] && [[ "$destination_folder" == "$source_folder/"* ]]; }; }; then
    printf 'Destino não pode ser a própria origem nem uma subpasta dela.\n'; return 1
  fi
  if [ "$(jq -r '.truncated // false' "$SESSION_DIR/remote-files-tree.json")" = "true" ]; then
    printf 'A listagem da árvore do GitHub veio truncada. Operação cancelada para evitar mover apenas parte dos arquivos.\n'
    return 1
  fi
  while IFS= read -r source_path; do
    [ -n "$source_path" ] || continue
    if [[ "$destination_repo" == "$repo" && "$destination_branch" == "$branch" && -z "$source_folder" && -n "$destination_folder" && "$source_path" == "$destination_folder/"* ]]; then continue; fi
    if ! jq -e --arg p "$source_path" 'any(.tree[]; .path==$p and .mode=="100644")' "$SESSION_DIR/remote-files-tree.json" >/dev/null; then
      printf "Erro: arquivo especial ou executável na origem: %s. Nenhuma alteração realizada.\n" "$source_path"; return 1
    fi
    base_name=${source_path#"${source_folder:+$source_folder/}"}
    [ -n "$destination_folder" ] && destination_path="$destination_folder/$base_name" || destination_path="$base_name"
    [[ "$repo" == "$destination_repo" && "$branch" == "$destination_branch" && "$source_path" == "$destination_path" ]] && continue
    paths+=("$source_path")
    destinations+=("$destination_path")
  done < "$SESSION_DIR/remote-files-paths.txt"
  total=${#paths[@]}
  if [ "$total" -eq 0 ]; then printf 'Nenhum arquivo elegível foi encontrado.\n'; return 0; fi
  local other
  for ((i=0; i<total; i++)); do
    for ((other=i+1; other<total; other++)); do
      if [[ "${destinations[i]}" == "${destinations[other]}" ]]; then
        printf 'Colisão de caminhos: %s. Nenhuma alteração foi feita.\n' "${destinations[i]}"; return 1
      fi
    done
  done
  for destination_path in "${destinations[@]}"; do
    destination_encoded=$(urlencode_path "$destination_path") || return 1
    target_status=$(github_curl -sS -o "$SESSION_DIR/bulk-preflight.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$destination_repo_encoded/contents/$destination_encoded?ref=$(urlencode "$destination_branch")") || target_status=000
    case "$target_status" in
      404) ;;
      200) printf 'Destino já existe: %s. Nenhum arquivo foi alterado. Escolha outra pasta de destino.\n' "$destination_path"; return 1 ;;
      *) printf 'Não foi possível validar o destino %s (HTTP %s). Nenhum arquivo foi alterado.\n' "$destination_path" "$target_status"; return 1 ;;
    esac
  done
  printf '\n=== PRÉVIA DA MOVIMENTAÇÃO ===\n'
  printf 'Origem: %s / %s / %s\nDestino: %s / %s / %s\nArquivos selecionados: %s\n' "$repo" "$branch" "${source_folder:-/}" "$destination_repo" "$destination_branch" "${destination_folder:-/}" "$total"
  printf '\nPrévia da movimentação:\n'
  for ((i=0; i<total; i++)); do printf '  %s  ->  %s\n' "${paths[$i]}" "${destinations[$i]}"; done
  ask answer 'Confirma mover TODOS os arquivos listados? [1] Mover | [0] Cancelar:'
  case "$answer" in 1|s|S|sim|SIM) ;; *) printf 'Operação cancelada. Nenhum arquivo foi alterado.\n'; return 130 ;; esac
  branch_encoded=$(urlencode "$branch") || return 1
  moved=0; failed=0
  for ((i=0; i<total; i++)); do
    source_path=${paths[$i]}; destination_path=${destinations[$i]}
    source_encoded=$(urlencode_path "$source_path") || { printf 'Falha ao codificar origem: %s\n' "$source_path"; failed=$((failed+1)); continue; }
    destination_encoded=$(urlencode_path "$destination_path") || { printf 'Falha ao codificar destino: %s\n' "$destination_path"; failed=$((failed+1)); continue; }
    source_status=$(github_curl -sS -o "$SESSION_DIR/bulk-source.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$repo_encoded/contents/$source_encoded?ref=$branch_encoded") || source_status=000
    if [ "$source_status" != 200 ]; then printf '[FALHA] Leitura de %s (HTTP %s).\n' "$source_path" "$source_status"; failed=$((failed+1)); continue; fi
    source_sha=$(jq -r '.sha // empty' "$SESSION_DIR/bulk-source.json")
    if [ -z "$source_sha" ] || ! jq -e '.content and (.encoding == "base64")' "$SESSION_DIR/bulk-source.json" >/dev/null 2>&1; then
      printf '[FALHA] Conteúdo não disponível pela API (possível arquivo acima do limite de Contents API): %s\n' "$source_path"; failed=$((failed+1)); continue
    fi
    jq -r '.content' "$SESSION_DIR/bulk-source.json" | tr -d '\r\n' > "$SESSION_DIR/bulk-content.b64" || { failed=$((failed+1)); continue; }
    target_status=$(github_curl -sS -o "$SESSION_DIR/bulk-target.json" -w '%{http_code}' -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" "$API_URL/repos/$GITHUB_USER/$destination_repo_encoded/contents/$destination_encoded?ref=$(urlencode "$destination_branch")") || target_status=000
    target_sha=""
    case "$target_status" in
      404) ;;
      200) printf '[PULADO] O destino já existe: %s (nenhum arquivo será sobrescrito).\n' "$destination_path"; failed=$((failed+1)); continue ;;
      *) printf '[FALHA] Verificação do destino %s (HTTP %s).\n' "$destination_path" "$target_status"; failed=$((failed+1)); continue ;;
    esac
    if ! jq -n --arg message "Mover $source_path para $destination_repo/$destination_branch/$destination_path" --rawfile content "$SESSION_DIR/bulk-content.b64" --arg branch "$destination_branch" '{message:$message,content:$content,branch:$branch}' > "$SESSION_DIR/bulk-upload.json"; then failed=$((failed+1)); continue; fi
    status=$(github_curl -sS -o "$SESSION_DIR/bulk-upload-result.json" -w '%{http_code}' -X PUT -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" -H 'Content-Type: application/json' --data-binary "@$SESSION_DIR/bulk-upload.json" "$API_URL/repos/$GITHUB_USER/$destination_repo_encoded/contents/$destination_encoded") || status=000
    case "$status" in 200|201) ;; *) printf '[FALHA] Upload de %s (HTTP %s); origem preservada.\n' "$destination_path" "$status"; failed=$((failed+1)); continue ;; esac
    if ! jq -e --arg p "$destination_path" '.content.path == $p and (.commit.sha|type=="string")' "$SESSION_DIR/bulk-upload-result.json" >/dev/null; then
      printf "[FALHA] Destino não confirmado por SHA: %s; origem preservada.\n" "$destination_path"; failed=$((failed+1)); continue
    fi
    payload=$(jq -n --arg message "Remover origem após movimentação para $destination_path" --arg sha "$source_sha" --arg branch "$SELECTED_BRANCH" '{message:$message,sha:$sha,branch:$branch}') || { printf '[ATENÇÃO] Destino gravado; falha ao preparar remoção de %s.\n' "$source_path"; failed=$((failed+1)); continue; }
    status=$(github_curl -sS -o "$SESSION_DIR/bulk-delete-result.json" -w '%{http_code}' -X DELETE -H 'Accept: application/vnd.github+json' -H "X-GitHub-Api-Version: $API_VERSION" -H 'Content-Type: application/json' --data-binary "$payload" "$API_URL/repos/$GITHUB_USER/$repo_encoded/contents/$source_encoded") || status=000
    if [ "$status" = 200 ] || [ "$status" = 204 ]; then printf '[OK] %s -> %s\n' "$source_path" "$destination_path"; moved=$((moved+1)); else printf '[ATENÇÃO] Destino gravado, mas origem não removida: %s (HTTP %s).\n' "$source_path" "$status"; failed=$((failed+1)); fi
  done
  printf '\nRESUMO: %s movido(s), %s com falha/ignorados, de %s arquivo(s).\n' "$moved" "$failed" "$total"
  [ "$failed" -eq 0 ]
}
move_all_repository_folder_files() { move_all_files_bulk "folder"; }
move_all_main_branch_files() { move_all_files_bulk "main"; }
move_all_secondary_branch_files() { move_all_files_bulk "secondary"; }

upload_local_file_to_github() {
  local local_folder file_name dest_repo dest_branch dest_folder
  local local_path remote_path repo_encoded path_encoded
  local http_code sha status answer fsize resolved_dir
  ensure_login || return 1
  command -v base64 >/dev/null 2>&1 || { printf 'Erro: base64 não está disponível.\n'; return 1; }
  printf '\n=== ENVIAR ARQUIVO LOCAL AO GITHUB ===\n'
  resolved_dir="$(get_local_base_dir)" || return 1
  select_local_name "$resolved_dir" file_name resolved_dir || return $?
  case "$file_name" in ""|"."|".."|*/*|*\\*) printf 'Informe somente o nome do arquivo, sem caminhos.\n'; return 1 ;; esac
  local_path="$resolved_dir/$file_name"
  [[ -f "$local_path" && ! -L "$local_path" ]] || { printf 'Arquivo não encontrado: %s\n' "$local_path"; return 1; }
  [ -r "$local_path" ] || { printf 'Sem permissão de leitura: %s\n' "$local_path"; return 1; }
  fsize=$(wc -c < "$local_path" 2>/dev/null || echo 0)
  if [ "$fsize" -gt 52428800 ]; then
    printf 'AVISO: arquivo com %s bytes. A API Contents não é ideal acima de 50 MB.\n' "$fsize"
  fi
  if [ "$fsize" -gt 104857600 ]; then
    printf 'Erro: arquivo acima de 100 MB. Use git commit/push ou Git LFS.\n'
    return 1
  fi
  remote_pick_repository dest_repo || return $?
  valid_name "$dest_repo" || { printf 'Nome de repositório inválido.\n'; return 1; }
  repo_encoded=$(urlencode "$dest_repo") || return 1
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded" "" "$SESSION_DIR/up-local-repo.json"; then return 1; fi
  DEFAULT_BRANCH=$(jq -r '.default_branch // "main"' "$SESSION_DIR/up-local-repo.json")
  remote_pick_branch dest_branch "$dest_repo" "$DEFAULT_BRANCH" "all" || return $?
  [ -n "$dest_branch" ] || dest_branch="$DEFAULT_BRANCH"
  if ! api GET "/repos/$GITHUB_USER/$repo_encoded/branches/$(urlencode "$dest_branch")" "" "$SESSION_DIR/up-local-branch.json"; then
    printf 'Branch de destino não encontrada: %s\n' "$dest_branch"
    return 1
  fi
  remote_pick_tree dest_folder "$dest_repo" "$dest_branch" tree destination || return $?
  dest_folder=${dest_folder#/}; dest_folder=${dest_folder%/}
  if [ -n "$dest_folder" ]; then
    validate_remote_folder "$dest_folder" || { printf 'Pasta de destino inválida.\n'; return 1; }
    remote_path="$dest_folder/$file_name"
  else
    remote_path="$file_name"
  fi
  printf '\nLocal   : %s\n' "$local_path"
  printf 'Destino : %s / %s / %s\n' "$dest_repo" "$dest_branch" "$remote_path"
  ask answer 'Confirma o envio do arquivo selecionado? [1] Enviar | [0] Cancelar:'
  case "$answer" in 1|s|S|sim|SIM) ;; *) printf 'Operação cancelada.\n'; return 130 ;; esac
  if ! base64 < "$local_path" | tr -d '\r\n' > "$SESSION_DIR/upload-content.b64"; then
    printf 'Erro ao codificar o arquivo.\n'; return 1
  fi
  path_encoded=$(urlencode_path "$remote_path") || return 1
  http_code=$(github_curl -sS -o "$SESSION_DIR/content.json" -w '%{http_code}' \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/contents/$path_encoded?ref=$(urlencode "$dest_branch")") || http_code=000
  sha=""
  case "$http_code" in
    200)
      sha=$(jq -r 'if .type=="file" then .sha // empty else empty end' "$SESSION_DIR/content.json")
      ask answer 'O arquivo remoto já existe. [1] Atualizar | [0] Manter e cancelar:'
      case "$answer" in 1|s|S|sim|SIM) ;; *) printf 'Remoto mantido. Envio cancelado.\n'; return 130 ;; esac
      [ -n "$sha" ] || { printf 'SHA remoto indisponível.\n'; return 1; }
      ;;
    404) ;;
    *) printf 'Erro ao consultar remoto (HTTP %s).\n' "$http_code"; jq -r '.message // empty' "$SESSION_DIR/content.json" 2>/dev/null; return 1 ;;
  esac
  if ! jq -n --arg message "Envio de $remote_path via GIT-MENU Desktop" \
    --rawfile content "$SESSION_DIR/upload-content.b64" --arg branch "$dest_branch" --arg sha "$sha" \
    '{message:$message,content:($content|gsub("[\\r\\n]";"")),branch:$branch} + (if $sha != "" then {sha:$sha} else {} end)' \
    > "$SESSION_DIR/upload-payload.json"; then
    printf 'Erro ao preparar o envio.\n'; return 1
  fi
  status=$(github_curl -sS -o "$SESSION_DIR/upload.json" -w '%{http_code}' -X PUT \
    -H 'Accept: application/vnd.github+json' \
    -H "X-GitHub-Api-Version: $API_VERSION" -H 'Content-Type: application/json' \
    --data-binary "@$SESSION_DIR/upload-payload.json" \
    "$API_URL/repos/$GITHUB_USER/$repo_encoded/contents/$path_encoded") || status=000
  case "$status" in
    200|201)
      if jq -e '.content.sha and .commit.sha' "$SESSION_DIR/upload.json" >/dev/null 2>&1; then
        printf 'Arquivo enviado com sucesso: %s -> %s/%s/%s\n' "$file_name" "$dest_repo" "$dest_branch" "$remote_path"
      else
        printf 'A API não confirmou o envio.\n'
        jq -r '.message // empty' "$SESSION_DIR/upload.json" 2>/dev/null
        return 1
      fi
      ;;
    *)
      printf 'Falha no envio (HTTP %s).\n' "$status"
      jq -r '.message // empty' "$SESSION_DIR/upload.json" 2>/dev/null
      return 1
      ;;
  esac
}


move_all_branch_flexible() {
  local src_repo src_branch src_folder dest_mode dest_repo dest_branch dest_folder
  local src_repo_enc dest_repo_enc src_branch_enc dest_branch_enc
  local source_path base_name destination_path source_encoded destination_encoded
  local source_status source_sha target_status payload status total moved failed answer i
  local -a paths=() destinations=()
  ensure_login || return 1
  printf '\n=== MOVER TODOS OS ARQUIVOS DA BRANCH ===\n'
  remote_pick_repository src_repo || return $?
  valid_name "$src_repo" || { printf 'Nome de repositório inválido.\n'; return 1; }
  src_repo_enc=$(urlencode "$src_repo") || return 1
  if ! api GET "/repos/$GITHUB_USER/$src_repo_enc" "" "$SESSION_DIR/flex-src-repo.json"; then return 1; fi
  remote_pick_branch src_branch "$src_repo" "$(jq -r '.default_branch // "main"' "$SESSION_DIR/flex-src-repo.json")" "all" || return $?
  [ -n "$src_branch" ] || { printf 'Branch de origem não informada.\n'; return 1; }
  if ! api GET "/repos/$GITHUB_USER/$src_repo_enc/branches/$(urlencode "$src_branch")" "" "$SESSION_DIR/flex-src-branch.json"; then
    printf 'Branch de origem não encontrada.\n'; return 1
  fi
  remote_pick_tree src_folder "$src_repo" "$src_branch" tree existing || return $?
  src_folder=${src_folder#/}; src_folder=${src_folder%/}
  if [ -n "$src_folder" ]; then
    validate_remote_folder "$src_folder" || { printf 'Pasta de origem inválida.\n'; return 1; }
  fi
  remote_pick_repository dest_repo "$src_repo" || return $?
  dest_repo_enc=$(urlencode "$dest_repo") || return 1
  api GET "/repos/$GITHUB_USER/$dest_repo_enc" "" "$SESSION_DIR/flex-dest-repo.json" || return 1
  remote_pick_branch dest_branch "$dest_repo" "$(jq -r '.default_branch // "main"' "$SESSION_DIR/flex-dest-repo.json")" all || return $?
  remote_pick_tree dest_folder "$dest_repo" "$dest_branch" tree destination || return $?
  dest_folder=${dest_folder#/}; dest_folder=${dest_folder%/}
  if [ -n "$dest_folder" ]; then
    validate_remote_folder "$dest_folder" || { printf 'Pasta de destino inválida.\n'; return 1; }
  fi
  if [ "$src_repo" = "$dest_repo" ] && [ "$src_branch" = "$dest_branch" ]; then
    if [ "${src_folder:-}" = "${dest_folder:-}" ]; then
      printf 'Origem e destino são idênticos. Nada a mover.\n'
      return 0
    fi
  fi
  remote_file_paths "$src_repo" "$src_branch" "$src_folder" || return 1
  if [ "$(jq -r '.truncated // false' "$SESSION_DIR/remote-files-tree.json")" = "true" ]; then
    printf 'A árvore do GitHub veio truncada. Operação cancelada.\n'
    return 1
  fi
  while IFS= read -r source_path; do
    [ -n "$source_path" ] || continue
    base_name=${source_path##*/}
    if [ -n "$dest_folder" ]; then destination_path="$dest_folder/$base_name"; else destination_path="$base_name"; fi
    if [ "$src_repo" = "$dest_repo" ] && [ "$src_branch" = "$dest_branch" ] && [ "$source_path" = "$destination_path" ]; then
      continue
    fi
    paths+=("$source_path")
    destinations+=("$destination_path")
  done < "$SESSION_DIR/remote-files-paths.txt"
  total=${#paths[@]}
  if [ "$total" -eq 0 ]; then printf 'Nenhum arquivo elegível encontrado.\n'; return 0; fi
  local -A seen_dest=()
  for destination_path in "${destinations[@]}"; do
    if [[ -n "${seen_dest[$destination_path]+x}" ]]; then
      printf 'Colisão de nomes no destino: "%s". Nenhuma alteração feita.\n' "$destination_path"
      return 1
    fi
    seen_dest[$destination_path]=1
  done
  for destination_path in "${destinations[@]}"; do
    destination_encoded=$(urlencode_path "$destination_path") || return 1
    target_status=$(github_curl -sS -o "$SESSION_DIR/flex-preflight.json" -w '%{http_code}' \
      -H 'Accept: application/vnd.github+json' \
      -H "X-GitHub-Api-Version: $API_VERSION" \
      "$API_URL/repos/$GITHUB_USER/$dest_repo_enc/contents/$destination_encoded?ref=$(urlencode "$dest_branch")") || target_status=000
    case "$target_status" in
      404) ;;
      200) printf 'Destino já existe: %s. Escolha outra pasta. Nenhuma alteração feita.\n' "$destination_path"; return 1 ;;
      *) printf 'Não foi possível validar destino %s (HTTP %s). Nenhuma alteração feita.\n' "$destination_path" "$target_status"; return 1 ;;
    esac
  done
  printf '\nOrigem : %s / %s / %s\n' "$src_repo" "$src_branch" "${src_folder:-/}"
  printf 'Destino: %s / %s / %s\n' "$dest_repo" "$dest_branch" "${dest_folder:-/}"
  printf 'Arquivos: %s\n' "$total"
  printf '\nPrévia:\n'
  for ((i=0; i<total; i++)); do printf '  %s  ->  %s\n' "${paths[$i]}" "${destinations[$i]}"; done
  ask answer 'Confirma mover todos os arquivos listados? [1] Mover | [0] Cancelar:'
  case "$answer" in 1|s|S|sim|SIM) ;; *) printf 'Operação cancelada.\n'; return 130 ;; esac
  src_branch_enc=$(urlencode "$src_branch") || return 1
  dest_branch_enc=$(urlencode "$dest_branch") || return 1
  moved=0; failed=0
  for ((i=0; i<total; i++)); do
    source_path=${paths[$i]}; destination_path=${destinations[$i]}
    source_encoded=$(urlencode_path "$source_path") || { failed=$((failed+1)); continue; }
    destination_encoded=$(urlencode_path "$destination_path") || { failed=$((failed+1)); continue; }
    source_status=$(github_curl -sS -o "$SESSION_DIR/flex-source.json" -w '%{http_code}' \
      -H 'Accept: application/vnd.github+json' \
      -H "X-GitHub-Api-Version: $API_VERSION" \
      "$API_URL/repos/$GITHUB_USER/$src_repo_enc/contents/$source_encoded?ref=$src_branch_enc") || source_status=000
    if [ "$source_status" != 200 ]; then printf '[FALHA] Leitura %s (HTTP %s)\n' "$source_path" "$source_status"; failed=$((failed+1)); continue; fi
    source_sha=$(jq -r '.sha // empty' "$SESSION_DIR/flex-source.json")
    if [ -z "$source_sha" ] || ! jq -e '.content and (.encoding == "base64")' "$SESSION_DIR/flex-source.json" >/dev/null 2>&1; then
      printf '[FALHA] Conteúdo indisponível (possível arquivo grande): %s\n' "$source_path"; failed=$((failed+1)); continue
    fi
    jq -r '.content' "$SESSION_DIR/flex-source.json" | tr -d '\r\n' > "$SESSION_DIR/flex-content.b64" || { failed=$((failed+1)); continue; }
    if ! jq -n --arg message "Mover $source_path para $destination_path" --rawfile content "$SESSION_DIR/flex-content.b64" --arg branch "$dest_branch" \
      '{message:$message,content:$content,branch:$branch}' > "$SESSION_DIR/flex-upload.json"; then failed=$((failed+1)); continue; fi
    status=$(github_curl -sS -o "$SESSION_DIR/flex-upload-result.json" -w '%{http_code}' -X PUT \
      -H 'Accept: application/vnd.github+json' \
      -H "X-GitHub-Api-Version: $API_VERSION" -H 'Content-Type: application/json' \
      --data-binary "@$SESSION_DIR/flex-upload.json" \
      "$API_URL/repos/$GITHUB_USER/$dest_repo_enc/contents/$destination_encoded") || status=000
    case "$status" in 200|201) ;; *) printf '[FALHA] Upload %s (HTTP %s); origem preservada.\n' "$destination_path" "$status"; failed=$((failed+1)); continue ;; esac
    payload=$(jq -n --arg message "Remover origem após mover para $destination_path" --arg sha "$source_sha" --arg branch "$src_branch" \
      '{message:$message,sha:$sha,branch:$branch}') || { printf '[ATENÇÃO] Destino gravado; falha ao preparar remoção de %s.\n' "$source_path"; failed=$((failed+1)); continue; }
    status=$(github_curl -sS -o "$SESSION_DIR/flex-delete-result.json" -w '%{http_code}' -X DELETE \
      -H 'Accept: application/vnd.github+json' \
      -H "X-GitHub-Api-Version: $API_VERSION" -H 'Content-Type: application/json' \
      --data-binary "$payload" \
      "$API_URL/repos/$GITHUB_USER/$src_repo_enc/contents/$source_encoded") || status=000
    if [ "$status" = 200 ] || [ "$status" = 204 ]; then
      printf '[OK] %s -> %s/%s/%s\n' "$source_path" "$dest_repo" "$dest_branch" "$destination_path"
      moved=$((moved+1))
    else
      printf '[ATENÇÃO] Destino gravado, origem não removida: %s (HTTP %s)\n' "$source_path" "$status"
      failed=$((failed+1))
    fi
  done
  printf '\nRESUMO: %s movido(s), %s com falha/ignorados, de %s arquivo(s).\n' "$moved" "$failed" "$total"
  [ "$failed" -eq 0 ]
}


GUI_LOG="$SESSION_DIR/gui.log"
cleanup_gui() { cleanup 2>/dev/null || :; }
trap cleanup_gui EXIT

show_login() {
  local credentials code
  while :; do
    credentials=$(zenity --forms \
      --title="$APP_TITLE | Login" \
      --text="G I T   L O C A L\nGERENCIADOR DE REPOSITÓRIOS GITHUB\n\nCriar token PAT: https://github.com/settings/tokens\n\nEntre com suas credenciais. O token é usado somente nesta sessão e não será salvo em arquivo." \
      --add-entry="Usuário GitHub" \
      --add-password="Personal Access Token (PAT)" \
      --separator='|' --width=620 --height=300 2>/dev/null) || return 1
    IFS='|' read -r GITHUB_USER GITHUB_TOKEN <<< "$credentials"
    if [[ -z "$GITHUB_USER" || -z "$GITHUB_TOKEN" ]]; then
      zenity --error --title="$APP_TITLE | Login" --text="Informe o usuário e o token PAT." 2>/dev/null || :
      continue
    fi
    code=$(github_curl -sS -o "$SESSION_DIR/gui-login.json" -w '%{http_code}' \
      -H 'Accept: application/vnd.github+json' \
      -H "X-GitHub-Api-Version: $API_VERSION" \
      "$API_URL/user" 2>/dev/null) || code=000
    if [[ "$code" == 200 ]] && jq -e --arg u "$GITHUB_USER" '(.login|ascii_downcase)==($u|ascii_downcase)' "$SESSION_DIR/gui-login.json" >/dev/null 2>&1; then
      GITHUB_USER=$(jq -r '.login' "$SESSION_DIR/gui-login.json")
      return 0
    fi
    GITHUB_TOKEN=""
    zenity --error --title="$APP_TITLE | Login recusado" --text="Não foi possível validar o login/token (HTTP ${code}). Confira o usuário, o PAT e as permissões." 2>/dev/null || :
  done
}

repository_details() {
  printf '\n=== INFORMAÇÕES DO REPOSITÓRIO ===\n'
  select_repository || return $?
  jq -r '"Repositório: "+(.full_name//"—"),"Descrição: "+(.description//"—"),"Visibilidade: "+(.visibility//"—"),"Branch principal: "+(.default_branch//"—"),"Linguagem: "+(.language//"—"),"Tamanho (KB): "+(.size|tostring),"Criado em: "+(.created_at//"—"),"Atualizado em: "+(.updated_at//"—"),"URL: "+(.html_url//"—")' "$SESSION_DIR/repo.json"
}
list_repository_branches() {
  local page=1 count
  printf '\n=== BRANCHES DO REPOSITÓRIO ===\n'
  select_repository || return $?
  printf 'Repositório: %s\nBranch principal: %s\n' "$SELECTED_REPO" "$DEFAULT_BRANCH"
  while :; do
    api GET "/repos/$GITHUB_USER/$(urlencode "$SELECTED_REPO")/branches?per_page=100&page=$page" "" "$SESSION_DIR/extra-branches.json" || return 1
    count=$(jq -er 'if type=="array" then length else error("Resposta inválida") end' "$SESSION_DIR/extra-branches.json") || return 1
    jq -r '.[] | "Branch: "+.name+" | Protegida: "+(.protected|tostring)+" | SHA: "+.commit.sha' "$SESSION_DIR/extra-branches.json" || return 1
    ((count<100)) && break
    page=$((page+1))
  done
}
list_recent_commits() {
  local branch
  printf '\n=== HISTÓRICO RECENTE DE COMMITS ===\n'
  select_repository || return $?
  remote_pick_branch branch "$SELECTED_REPO" "$DEFAULT_BRANCH" "all" || return $?
  branch=${branch:-$DEFAULT_BRANCH}
  printf 'Repositório: %s\nBranch: %s\nLimite: 30 commits recentes\n' "$SELECTED_REPO" "$branch"
  api GET "/repos/$GITHUB_USER/$(urlencode "$SELECTED_REPO")/commits?sha=$(urlencode "$branch")&per_page=30" "" "$SESSION_DIR/extra-commits.json" || return 1
  jq -r '.[] | "Commit: "+.sha+" | Data: "+(.commit.author.date//"—")+" | Autor: "+(.commit.author.name//"—")+" | Mensagem: "+((.commit.message//"")|split("\n")[0])' "$SESSION_DIR/extra-commits.json"
}
repository_status() {
  printf '\n=== STATUS DO REPOSITÓRIO NO GITHUB ===\n'
  select_repository || return $?
  jq -r '"Repositório: "+(.full_name//"—"),
    "Estado: "+(if .disabled then "Desativado" elif .archived then "Arquivado" else "Ativo" end),
    "Visibilidade: "+(.visibility//(if .private then "Privado" else "Público" end)),
    "Branch principal: "+(.default_branch//"—"),
    "Issues abertas: "+(.open_issues_count|tostring),
    "Último push: "+(.pushed_at//"—"),
    "Última atualização: "+(.updated_at//"—"),
    "URL: "+(.html_url//"—")' "$SESSION_DIR/repo.json"
}
local_simple_name() {
  [[ -n "$1" && "$1" != "." && "$1" != ".." && "$1" != */* && "$1" != *\\* && "$1" != *[[:cntrl:]]* ]]
}
copy_local_file() {
  local dir source target dest_dir answer
  dir="$(get_local_base_dir)" || return 1
  printf '\n=== COPIAR ARQUIVO LOCAL ===\n'
  printf '\n=== ORIGEM LOCAL ===\n'
  select_local_name "$dir" source dir || return $?
  printf '\n=== DESTINO LOCAL ===\n'
  dest_dir=$dir
  select_local_directory "$dest_dir" dest_dir || return $?
  printf 'Nome da cópia (ENTER = nome original): '; gui_read target
  target=${target:-$source}
  local_simple_name "$target" || { printf 'Nome inválido.\n'; return 1; }
  [[ -f "$dir/$source" && ! -L "$dir/$source" && ! -e "$dest_dir/$target" && ! -L "$dest_dir/$target" ]] || { printf 'Erro: origem inválida ou destino existente.\n'; return 1; }
  printf "Origem: %s\nDestino: %s\n" "$dir/$source" "$dest_dir/$target"
  ask answer 'Confirma a cópia? [1] Copiar | [0] Cancelar:'
  case "$answer" in 1|s|S|sim|SIM) ;; *) return 130;; esac
  python3 - "$dir/$source" "$dest_dir/$target" <<'PY_COPY_LOCAL'
import os,sys,shutil,stat
src,dst=sys.argv[1:]
with os.fdopen(os.open(src,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK),"rb") as inp:
    if not stat.S_ISREG(os.fstat(inp.fileno()).st_mode): raise ValueError("Origem não é arquivo regular")
    fd=os.open(dst,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
    try:
        with os.fdopen(fd,"wb") as out: shutil.copyfileobj(inp,out)
    except BaseException:
        os.unlink(dst); raise
PY_COPY_LOCAL
  local rc=$?
  ((rc==0)) || return "$rc"
  printf 'OK: cópia criada sem sobrescrever.\nArquivo: %s\n' "$dest_dir/$target"
}
download_repository_readme() {
  local dir name branch
  printf '\n=== BAIXAR README DO REPOSITÓRIO ===\n'
  select_repository || return $?
  dir="$(get_local_base_dir)" || return 1
  remote_pick_branch branch "$SELECTED_REPO" "$DEFAULT_BRANCH" all || return $?
  select_local_directory "$dir" dir || return $?
  api GET "/repos/$GITHUB_USER/$(urlencode "$SELECTED_REPO")/readme?ref=$(urlencode "$branch")" "" "$SESSION_DIR/extra-readme.json" || return 1
  name=$(jq -er '.name | strings' "$SESSION_DIR/extra-readme.json") || return 1
  name="$SELECTED_REPO-$name"
  local_simple_name "$name" || return 1
  python3 - "$SESSION_DIR/extra-readme.json" "$dir/$name" <<'PY_README_LOCAL'
import os,sys,json,base64
with open(sys.argv[1],encoding="utf-8") as f: obj=json.load(f)
if obj.get("encoding")!="base64": raise ValueError("README sem conteúdo base64")
data=base64.b64decode("".join(obj["content"].split()),validate=True)
fd=os.open(sys.argv[2],os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
try:
    with os.fdopen(fd,"wb") as f: f.write(data)
except BaseException:
    os.unlink(sys.argv[2]); raise
PY_README_LOCAL
  local rc=$?
  ((rc==0)) || { printf 'Erro: download não concluído; nenhum destino existente foi sobrescrito.\n'; return "$rc"; }
  printf 'Repositório: %s\nArquivo: %s\nOK: README salvo.\n' "$SELECTED_REPO" "$dir/$name"
}
create_local_folder() {
  local dir name answer
  dir="$(get_local_base_dir)" || return 1
  printf '\n=== CRIAR PASTA LOCAL ===\n'
  select_local_directory "$dir" dir || return $?
  [[ -w "$dir" && -x "$dir" ]] || { printf "Erro: sem permissão de escrita na pasta %s.\n" "$dir"; return 1; }
  ask name "Pasta pai $dir — nome da nova pasta local (0 = voltar):"
  [[ "$name" != 0 && -n "$name" ]] || return 130
  local_simple_name "$name" || { printf 'Nome inválido.\n'; return 1; }
  [[ ! -e "$dir/$name" && ! -L "$dir/$name" ]] || { printf "Erro: caminho existente.\n"; return 1; }
  printf "Nova pasta: %s\n" "$dir/$name"
  confirm_creation || return $?
  mkdir -m 700 -- "$dir/$name" || { printf "Erro: criação local não concluída.\n"; return 1; }
  printf 'Pasta: %s\nOK: pasta criada.\n' "$dir/$name"
}
rename_local_file() {
  local dir source target
  dir="$(get_local_base_dir)" || return 1
  printf '\n=== RENOMEAR ARQUIVO LOCAL ===\n'
  select_local_name "$dir" source dir || return $?
  printf 'Novo nome (sem caminho): '; gui_read target
  local_simple_name "$target" || return 1
  [[ -f "$dir/$source" && ! -L "$dir/$source" && ! -e "$dir/$target" && ! -L "$dir/$target" ]] || { printf 'Erro: origem inválida ou nome já existente.\n'; return 1; }
  mv -n -- "$dir/$source" "$dir/$target" || return 1
  [[ ! -e "$dir/$source" && -f "$dir/$target" ]] || { printf 'Erro: renomeação não concluída.\n'; return 1; }
  printf 'Nome anterior: %s\nNovo nome: %s\nOK: arquivo renomeado.\n' "$source" "$target"
}
trash_local_file() {
  local dir source answer
  command -v gio >/dev/null 2>&1 || { printf 'Erro: gio ausente; nenhuma exclusão permanente será feita.\n'; return 1; }
  dir="$(get_local_base_dir)" || return 1
  printf '\n=== MOVER ARQUIVO LOCAL PARA LIXEIRA ===\n'
  select_local_name "$dir" source dir || return $?
  printf "Arquivo local: %s\nDestino: Lixeira (sem exclusão permanente).\n" "$dir/$source"
  ask answer "Mover o arquivo para a lixeira? [1] Mover | [0] Cancelar"
  case "$answer" in 1|s|S|sim|SIM) :;; *) printf "Cancelado.\n"; return 130;; esac
  [[ -f "$dir/$source" && ! -L "$dir/$source" ]] || return 1
  gio trash -- "$dir/$source" || return 1
  printf 'Arquivo: %s\nOK: enviado à lixeira.\n' "$source"
}

show_menu() {
  zenity --list --radiolist \
    --title="$APP_TITLE | Menu principal" \
    --text="Olá, ${GITHUB_USER}.\nSelecione uma tarefa e clique em OK. As operações são executadas pelas funções do script original." \
    --column="Selecionar" --column="Nº" --column="Categoria" --column="Tarefa" \
    --hide-column=1 --print-column=2 --separator='' \
    --width=1080 --height=760 --ok-label="Executar tarefa" --cancel-label="Sair" \
    FALSE 1 CONSULTAR 'Listar repositórios e pastas' \
    FALSE 2 CONSULTAR 'Pesquisar arquivo / caminho' \
    FALSE 3 CONSULTAR 'Listar arquivos locais' \
    FALSE 4 CONSULTAR 'Listar arquivos da MAIN' \
    FALSE 5 CONSULTAR 'Listar arquivos da BRANCH' \
    FALSE 6 CONSULTAR 'Consultar informações do repositório' \
    FALSE 7 CONSULTAR 'Listar branches do repositório' \
    FALSE 8 CONSULTAR 'Listar commits recentes' \
    FALSE 9 CONSULTAR 'Consultar status do repositório' \
    FALSE 10 'COMPARAR / MOVER' 'Comparar arquivo local/remoto' \
    FALSE 11 'COMPARAR / MOVER' 'Mover arquivo da MAIN' \
    FALSE 12 'COMPARAR / MOVER' 'Mover arquivo da BRANCH' \
    FALSE 13 'COMPARAR / MOVER' 'MOVER TODOS arquivos da BRANCH main para pasta' \
    FALSE 14 'COMPARAR / MOVER' 'MOVER TODOS arquivos da BRANCH secundária para pasta' \
    FALSE 15 'COMPARAR / MOVER' 'Copiar arquivo local' \
    FALSE 16 'ENVIAR ARQUIVOS' 'Enviar TODOS arquivos de qualquer pasta para...' \
    FALSE 17 'ENVIAR ARQUIVOS' 'Baixar arquivo remoto' \
    FALSE 18 'ENVIAR ARQUIVOS' 'Enviar arquivo ao GitHub' \
    FALSE 19 'ENVIAR ARQUIVOS' 'Clonar repositório de terceiros' \
    FALSE 20 'ENVIAR ARQUIVOS' 'Enviar diversos anexos' \
    FALSE 21 'ENVIAR ARQUIVOS' 'Baixar README do repositório' \
    FALSE 22 CRIAR 'Criar REPOSITÓRIO' \
    FALSE 23 CRIAR 'Criar BRANCH secundária' \
    FALSE 24 CRIAR 'Criar PASTA no REPOSITÓRIO' \
    FALSE 25 CRIAR 'Criar pasta na BRANCH' \
    FALSE 26 CRIAR 'Criar pasta local' \
    FALSE 27 RENOMEAR 'Renomear repositório' \
    FALSE 28 RENOMEAR 'Renomear BRANCH secundária' \
    FALSE 29 RENOMEAR 'Renomear pasta (MAIN ou BRANCH)' \
    FALSE 30 RENOMEAR 'Renomear arquivo local' \
    FALSE 31 EXCLUIR 'Excluir REPOSITÓRIO' \
    FALSE 32 EXCLUIR 'Excluir BRANCH secundária' \
    FALSE 33 EXCLUIR 'Excluir pasta do REPOSITÓRIO' \
    FALSE 34 EXCLUIR 'Excluir pasta da BRANCH secundária' \
    FALSE 35 EXCLUIR 'Excluir arquivo remoto' \
    FALSE 36 EXCLUIR 'Mover arquivo local para lixeira' \
    FALSE 37 'MUDAR pasta / LOGOFF' 'Mudar diretório local' \
    FALSE 38 'MUDAR pasta / LOGOFF' 'Trocar usuário GitHub' 2>/dev/null
}
save_core_report() {
  [[ "${GIT_MENU_REPORT_GUI:-0}" == 1 ]] && return 0
  local option=$1 rc=$2 log=${3:-} path
  local report_module="$(dirname -- "${BASH_SOURCE[0]}")/git_menu_reports.py"
  if path=$(builtin printf '%s\n' "$GITHUB_TOKEN" | python3 "$report_module" menu-log "$option" "$rc" "$log" "$GITHUB_USER"); then
    builtin printf '\nRelatórios: %s\n' "$path"
  else
    builtin printf '\nAviso: não foi possível salvar os relatórios.\n' >&2
  fi
}
upload_multiple_attachments() { ACTIVE_TASK=20; builtin printf "\n=== ENVIO DE MÚLTIPLOS ANEXOS ===\n"; upload_selected_attachments; }
run_task() {
  local option="$1" fn="" rc=0
  GUI_LAST_PROMPT=""
  GUI_CANCELLED=0
  ACTIVE_TASK="$option"
  case "$option" in
    1) fn=list_repositories;;
    2) fn=search_file;;
    3) fn=list_local_files;;
    4) fn=list_main_repository_files;;
    5) fn=list_secondary_branch_files;;
    6) fn=repository_details;;
    7) fn=list_repository_branches;;
    8) fn=list_recent_commits;;
    9) fn=repository_status;;
    10) fn=compare_local_remote_file;;
    11) fn=move_main_repository_files;;
    12) fn=move_secondary_branch_files;;
    13) fn=move_all_main_branch_files;;
    14) fn=move_all_secondary_branch_files;;
    15) fn=copy_local_file;;
    16) fn=transfer_all_files;;
    17) fn=download_file;;
    18) fn=upload_local_file_to_github;;
    19) fn=clone_third_party_repository;;
    20) fn=upload_multiple_attachments;;
    21) fn=download_repository_readme;;
    22) fn=create_repository_main;;
    23) fn=create_secondary_branch;;
    24) fn=create_folder_main;;
    25) fn=create_folder_secondary_branch;;
    26) fn=create_local_folder;;
    27) fn=rename_repository;;
    28) fn=rename_secondary_branch;;
    29) fn=rename_folder_secondary_branch;;
    30) fn=rename_local_file;;
    31) fn=delete_repository;;
    32) fn=delete_secondary_branch;;
    33) fn=delete_folder_main;;
    34) fn=delete_folder_secondary_branch;;
    35) fn=delete_remote_file;;
    36) fn=trash_local_file;;
    37) fn=change_current_directory;;
    38) save_core_report 38 0; logout_github; GITHUB_USER=""; GITHUB_TOKEN=""; return 2;;
    0) save_core_report 0 0; return 1;;
    *) zenity --error --title="$APP_TITLE" --text="Opção inválida." 2>/dev/null || :; return 0;;
  esac
  if [[ "${GUI_EMBEDDED:-0}" == 1 ]]; then
    if [[ "${GIT_MENU_REPORT_GUI:-0}" == 1 ]]; then
      if "$fn"; then rc=0; else rc=$?; fi
    else
      "$fn" 2>&1 | tee "$GUI_LOG"
      rc=${PIPESTATUS[0]}
      save_core_report "$option" "$rc" "$GUI_LOG"
    fi
    builtin printf '__GUI_DONE__%s\n' "$rc"
    return "$rc"
  fi
  : > "$GUI_LOG"
  if "$fn" >"$GUI_LOG" 2>&1; then rc=0; else rc=$?; fi
  if [[ ! -s "$GUI_LOG" ]]; then
    if [[ $rc -eq 0 ]]; then echo "Tarefa concluída." > "$GUI_LOG"; else echo "A tarefa terminou com código $rc." > "$GUI_LOG"; fi
  fi
  save_core_report "$option" "$rc" "$GUI_LOG" >> "$GUI_LOG"
  if [[ $rc -eq 0 ]]; then
    zenity --text-info --title="$APP_TITLE | Resultado" --filename="$GUI_LOG" --width=850 --height=600 --ok-label="Voltar ao menu" 2>/dev/null || :
  else
    zenity --text-info --title="$APP_TITLE | Resultado / aviso" --filename="$GUI_LOG" --width=850 --height=600 --ok-label="Voltar ao menu" 2>/dev/null || :
  fi
  return 0
}
main_gui() {
  local choice rc local_files
  if ! show_login; then exit 0; fi
  while :; do
    choice=$(show_menu) || break
    [[ -n "$choice" ]] || continue
    [[ "$choice" =~ ^([0-9]|[12][0-9]|3[0-8])$ ]] || { zenity --error --title="$APP_TITLE" --text="Informe um número entre 0 e 38." 2>/dev/null || :; continue; }
    if [[ "$choice" == 0 ]]; then save_core_report 0 0; break; fi
    rc=0
    run_task "$choice" || rc=$?
    unset GITHUB_ATTACHMENTS_JSON
    if [[ $rc -eq 2 ]]; then
      if ! show_login; then break; fi
    elif [[ $rc -eq 1 ]]; then
      break
    fi
  done
  GITHUB_TOKEN=""
  GITHUB_USER=""
  zenity --info --title="$APP_TITLE" --text="Sessão encerrada." 2>/dev/null || :
}
if [[ "${1:-}" == "--task" ]]; then
  GUI_EMBEDDED=1
  run_task "${2:-0}"
else
  main_gui
fi
GITHUB_MANAGER_APP_EOF_9A71C2
chmod 700 "$APP_TMP" || fail 'Não foi possível proteger o núcleo Bash temporário.'
mv -f -- "$APP_TMP" "$APP" || fail 'Não foi possível instalar atomicamente o núcleo Bash.'
ui_progress "Núcleo Bash instalado"
REPORTER_TMP="$(mktemp "$BASE/.git-menu-reports.XXXXXXXX")" || fail 'Não foi possível preparar o gerador de relatórios.'
cat > "$REPORTER_TMP" <<'GIT_MENU_REPORTS_EOF'
#!/usr/bin/env python3
# GIT-MENU Desktop | Gerador único de relatórios | Everaldo Costa Silva
# MIT License
#
# Copyright (c) 2026 Everaldo Costa Silva
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
import configparser
import csv
import datetime
import html
import io
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import textwrap
import threading
import time

KEYS = ("data_hora", "painel", "tipo", "campo", "valor", "status", "marco")
MENU = {
  0:('sair', 'Encerrar programa'),
  1:('listar-repositorios', 'Listar repositórios e pastas'),
  2:('pesquisar-arquivo', 'Pesquisar arquivo / caminho'),
  3:('listar-arquivos-locais', 'Listar arquivos locais'),
  4:('listar-main', 'Listar arquivos da MAIN'),
  5:('listar-branch', 'Listar arquivos da BRANCH'),
  6:('detalhes-repositorio', 'Consultar informações do repositório'),
  7:('listar-branches', 'Listar branches do repositório'),
  8:('listar-commits', 'Listar commits recentes'),
  9:('status-repositorio', 'Consultar status do repositório'),
  10:('comparar-arquivo', 'Comparar arquivo local/remoto'),
  11:('mover-main', 'Mover arquivo da MAIN'),
  12:('mover-branch', 'Mover arquivo da BRANCH'),
  13:('mover-todos-main', 'MOVER TODOS arquivos da BRANCH main para pasta'),
  14:('mover-todos-branch', 'MOVER TODOS arquivos da BRANCH secundária para pasta'),
  15:('copiar-arquivo-local', 'Copiar arquivo local'),
  16:('enviar-todos-arquivos', 'Enviar TODOS arquivos de qualquer pasta para...'),
  17:('baixar-arquivo', 'Baixar arquivo remoto'),
  18:('enviar-arquivo', 'Enviar arquivo ao GitHub'),
  19:('clonar-repositorio', 'Clonar repositório de terceiros'),
  20:('enviar-anexos', 'Enviar diversos anexos'),
  21:('baixar-readme', 'Baixar README do repositório'),
  22:('criar-repositorio', 'Criar REPOSITÓRIO'),
  23:('criar-branch', 'Criar BRANCH secundária'),
  24:('criar-pasta-repositorio', 'Criar PASTA no REPOSITÓRIO'),
  25:('criar-pasta-branch', 'Criar pasta na BRANCH'),
  26:('criar-pasta-local', 'Criar pasta local'),
  27:('renomear-repositorio', 'Renomear repositório'),
  28:('renomear-branch', 'Renomear BRANCH secundária'),
  29:('renomear-pasta-branch', 'Renomear pasta (MAIN ou BRANCH)'),
  30:('renomear-arquivo-local', 'Renomear arquivo local'),
  31:('excluir-repositorio', 'Excluir REPOSITÓRIO'),
  32:('excluir-branch', 'Excluir BRANCH secundária'),
  33:('excluir-pasta-repositorio', 'Excluir pasta do REPOSITÓRIO'),
  34:('excluir-pasta-branch', 'Excluir pasta da BRANCH secundária'),
  35:('excluir-arquivo', 'Excluir arquivo remoto'),
  36:('lixeira-arquivo-local', 'Mover arquivo local para lixeira'),
  37:('mudar-diretorio', 'Mudar diretório local'),
  38:('trocar-usuario', 'Trocar usuário GitHub'),
}
MENU_IDENTIFIERS = {
  1:"LISTA-REPOS",
  2:"PESQ-ARQ",
  3:"ARQ-LOCAL",
  4:"ARQ-MAIN",
  5:"ARQ-BRANCH",
  6:"DET-REPO",
  7:"LISTA-BRANCHES",
  8:"COMMITS",
  9:"STATUS-REPO",
  10:"COMP-ARQ",
  11:"MOVER-MAIN",
  12:"MOVER-BRANCH",
  13:"MOVER-TODOS-MAIN",
  14:"MOVER-TODOS-BRANCH",
  15:"COPIA-LOCAL",
  16:"ENVIO-LOTE",
  17:"BAIXA-REMOTO",
  18:"ENVIO-GITHUB",
  19:"CLONAR-REPO",
  20:"ENVIO-ANEXOS",
  21:"BAIXA-README",
  22:"CRIAR-REPO",
  23:"CRIAR-BRANCH",
  24:"CRIAR-PASTA-MAIN",
  25:"CRIAR-PASTA-BRANCH",
  26:"CRIAR-PASTA-LOCAL",
  27:"RENOMEAR-REPO",
  28:"RENOMEAR-BRANCH",
  29:"RENOMEAR-PASTA",
  30:"RENOMEAR-ARQ-LOCAL",
  31:"EXCLUIR-REPO",
  32:"EXCLUIR-BRANCH",
  33:"EXCLUIR-PASTA-MAIN",
  34:"EXCLUIR-PASTA-BRANCH",
  35:"EXCLUIR-ARQ-REMOTO",
  36:"LIXEIRA-ARQ-LOCAL",
  37:"MUDAR-DIRETORIO",
  38:"TROCAR-USUARIO",
}

TASK_PROFILES = {
    1: ('REPOSITÓRIOS E SUBPASTAS', 'Repositório / pasta', 'Caminho / propriedade'),
    2: ('RESULTADOS DA PESQUISA', 'Local / correspondência', 'Repositório, branch e caminho'),
    3: ('ARQUIVOS DO DIRETÓRIO LOCAL', 'Arquivo / atributo', 'Nome / metadados'),
    4: ('ARQUIVOS DA MAIN', 'Arquivo / pasta', 'Caminho na branch principal'),
    5: ('ARQUIVOS DA BRANCH SECUNDÁRIA', 'Arquivo / pasta', 'Caminho na branch'),
    6: ('DETALHES DO REPOSITÓRIO', 'Propriedade', 'Valor'),
    7: ('BRANCHES DO REPOSITÓRIO', 'Branch / propriedade', 'Nome / SHA'),
    8: ('HISTÓRICO DE COMMITS', 'Commit / atributo', 'SHA / autor / data / mensagem'),
    9: ('STATUS DO REPOSITÓRIO NO GITHUB', 'Informação', 'Estado / valor'),
    10: ('COMPARAÇÃO LOCAL E REMOTA', 'Arquivo / comparação', 'Origem / diferença'),
    11: ('MOVER ARQUIVO DA MAIN', 'Origem / destino', 'Caminho / retorno'),
    12: ('MOVER ARQUIVO DA BRANCH', 'Origem / destino', 'Caminho / retorno'),
    13: ('MOVIMENTAÇÃO EM LOTE NA MAIN', 'Arquivo / etapa', 'Origem / destino'),
    14: ('MOVIMENTAÇÃO EM LOTE NA BRANCH', 'Arquivo / etapa', 'Origem / destino'),
    15: ('CÓPIA DE ARQUIVO LOCAL', 'Origem / cópia', 'Caminho / resultado'),
    16: ('TRANSFERÊNCIA DE ARQUIVOS EM LOTE', 'Arquivo / ação', 'Origem / destino'),
    17: ('DOWNLOAD DE ARQUIVO REMOTO', 'Arquivo / destino', 'Caminho / retorno'),
    18: ('ENVIO DE ARQUIVO AO GITHUB', 'Arquivo / destino', 'Caminho / retorno'),
    19: ('CLONAGEM DE REPOSITÓRIO', 'Repositório / etapa', 'Origem / destino'),
    20: ('ENVIO DE MÚLTIPLOS ANEXOS', 'Anexo / destino', 'Caminho / retorno'),
    21: ('DOWNLOAD DO README', 'Repositório / arquivo', 'Caminho local / retorno'),
    22: ('CRIAÇÃO DE REPOSITÓRIO', 'Propriedade / ação', 'Nome / retorno'),
    23: ('CRIAÇÃO DE BRANCH', 'Branch / referência', 'Nome / SHA'),
    24: ('CRIAÇÃO DE PASTA NA MAIN', 'Pasta / etapa', 'Caminho / retorno'),
    25: ('CRIAÇÃO DE PASTA NA BRANCH', 'Pasta / etapa', 'Caminho / retorno'),
    26: ('CRIAÇÃO DE PASTA LOCAL', 'Diretório / pasta', 'Caminho'),
    27: ('RENOMEAÇÃO DE REPOSITÓRIO', 'Nome / etapa', 'Anterior / novo'),
    28: ('RENOMEAÇÃO DE BRANCH', 'Branch / etapa', 'Anterior / nova'),
    29: ('RENOMEAÇÃO DE PASTA REMOTA', 'Pasta / etapa', 'Origem / destino'),
    30: ('RENOMEAÇÃO DE ARQUIVO LOCAL', 'Arquivo / nome', 'Anterior / novo'),
    31: ('EXCLUSÃO DE REPOSITÓRIO', 'Repositório / confirmação', 'Nome / retorno'),
    32: ('EXCLUSÃO DE BRANCH', 'Branch / confirmação', 'Nome / retorno'),
    33: ('EXCLUSÃO DE PASTA NA MAIN', 'Pasta / arquivo', 'Caminho / retorno'),
    34: ('EXCLUSÃO DE PASTA NA BRANCH', 'Pasta / arquivo', 'Caminho / retorno'),
    35: ('EXCLUSÃO DE ARQUIVO REMOTO', 'Arquivo / confirmação', 'Caminho / retorno'),
    36: ('ARQUIVO LOCAL PARA LIXEIRA', 'Arquivo / confirmação', 'Caminho / retorno'),
    37: ('ALTERAÇÃO DO DIRETÓRIO LOCAL', 'Diretório / configuração', 'Anterior / novo'),
    38: ('TROCA DE USUÁRIO GITHUB', 'Sessão', 'Usuário / retorno'),
}

def now():
    return datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")

def desktop_directory():
    home = pathlib.Path.home().resolve()
    tool = shutil.which("xdg-user-dir")
    if tool:
        try:
            path = pathlib.Path(subprocess.check_output([tool,"DESKTOP"], text=True, timeout=5).rstrip("\n"))
            resolved = path.resolve()
            try:
                resolved.relative_to(home)
                inside_home = True
            except ValueError:
                inside_home = False
            if path.is_absolute() and resolved != home and inside_home and resolved.name in ("Desktop", "Área de trabalho", "Área de Trabalho"):
                return resolved
        except (OSError, subprocess.SubprocessError, ValueError):
            pass
    for name in ("Área de trabalho", "Área de Trabalho", "Desktop"):
        path = home / name
        if path.is_dir() and not path.is_symlink():
            return path.resolve()
    return home / "Desktop"

def reserve_run(prefix, desktop=None):
    if prefix == "prep":
        label = "PREP"
    else:
        match = re.fullmatch(r"menu-([0-9]{2})-([a-z0-9-]+)", prefix)
        if not match:
            raise ValueError("Prefixo inválido")
        number, slug = match.groups()
        menu_number = int(number)
        menu_entry = MENU.get(menu_number)
        identifier = MENU_IDENTIFIERS.get(menu_number)
        if menu_number == 0 or menu_entry is None or menu_entry[0] != slug:
            raise ValueError("Menu e identificação não correspondem")
        if identifier is None:
            raise ValueError("Identificação de menu inválida")
        label = identifier
    home = pathlib.Path.home().resolve()
    desktop = pathlib.Path(desktop) if desktop is not None else desktop_directory()
    if not desktop.is_absolute() or desktop == pathlib.Path("/") or desktop.is_symlink():
        raise OSError("Área de trabalho inválida")
    desktop = desktop.resolve()
    if desktop.name not in ("Desktop", "Área de trabalho", "Área de Trabalho"):
        raise OSError("Relatórios devem ficar na Área de trabalho")
    try:
        desktop.relative_to(home)
    except ValueError:
        raise OSError("Área de trabalho fora de HOME")
    desktop.mkdir(parents=True, exist_ok=True)
    if not desktop.is_dir() or desktop.stat().st_uid != os.getuid():
        raise OSError("Área de trabalho sem propriedade do usuário")
    root = desktop / "GIT-LOGS"
    try:
        root.mkdir(mode=0o750)
        root.chmod(0o750)
    except FileExistsError:
        pass
    if root.is_symlink() or not root.is_dir() or root.stat().st_uid != os.getuid():
        raise OSError("GIT-LOGS inválida ou sem propriedade do usuário")
    stamp = datetime.datetime.now().strftime("%d-%m-%Y-%H-%M")
    stem = label + "-" + stamp
    for seq in range(1, 10000):
        folder = root / (stem if seq == 1 else stem+"-"+str(seq))
        try:
            folder.mkdir(mode=0o750)
            folder.chmod(0o750)
            return folder
        except FileExistsError:
            continue
    raise OSError("Limite de execuções no minuto atingido")

def file_stem(directory):
    match = re.fullmatch(r"(?:PREP|[A-Z0-9]+(?:-[A-Z0-9]+)*)-[0-9]{2}-[0-9]{2}-[0-9]{4}-[0-9]{2}-[0-9]{2}(?:-(?:[2-9]|[1-9][0-9]+))?", pathlib.Path(directory).name)
    if not match: raise ValueError("Pasta de relatório inválida")
    return pathlib.Path(directory).name

def application_directories():
    data_home = pathlib.Path(os.environ.get("XDG_DATA_HOME",str(pathlib.Path.home()/".local/share")))
    data_dirs = os.environ.get("XDG_DATA_DIRS","/usr/local/share:/usr/share").split(os.pathsep)
    result = []
    for base in (data_home,*[pathlib.Path(item) for item in data_dirs if item]):
        directory = base/"applications"
        if directory.is_dir() and directory not in result: result.append(directory)
    return result

def desktop_application(path):
    path = pathlib.Path(path)
    if path.is_symlink() or not path.is_file(): return None
    parser = configparser.ConfigParser(interpolation=None,strict=False)
    parser.optionxform = str.lower
    try:
        parser.read(path,encoding="utf-8")
        entry = parser["Desktop Entry"]
        if entry.get("type","").casefold() != "application": return None
        if entry.get("hidden","false").casefold()=="true" or entry.get("nodisplay","false").casefold()=="true": return None
        name = entry.get("name",path.stem)
        categories = {item for item in entry.get("categories","").split(";") if item}
        mime_types = {item for item in entry.get("mimetype","").split(";") if item}
        return {"path":path,"name":name,"categories":categories,"mime_types":mime_types}
    except (KeyError,configparser.Error,OSError,UnicodeError):
        return None

def desktop_file_by_id(identifier):
    if not identifier or pathlib.Path(identifier).name != identifier or not identifier.endswith(".desktop"): return None
    for directory in application_directories():
        candidate = directory/identifier
        info = desktop_application(candidate)
        if info: return info
    return None

def default_desktop_application(mime_type):
    query = shutil.which("xdg-mime")
    if query:
        try:
            result = subprocess.run([query,"query","default",mime_type],capture_output=True,text=True,timeout=5,check=False)
            info = desktop_file_by_id(result.stdout.strip()) if result.returncode==0 else None
            if info: return info
        except (OSError,subprocess.SubprocessError): pass
    return None

def browser_desktop_applications():
    result=[]; seen=set()
    for mime_type in ("text/html","x-scheme-handler/http","x-scheme-handler/https"):
        info=default_desktop_application(mime_type)
        if info and "WebBrowser" in info["categories"] and str(info["path"]) not in seen:
            result.append(info); seen.add(str(info["path"]))
    for directory in application_directories():
        try: entries=sorted(directory.rglob("*.desktop"),key=lambda item:str(item).casefold())
        except OSError: continue
        for path in entries:
            info=desktop_application(path)
            if info and "WebBrowser" in info["categories"] and str(info["path"]) not in seen:
                result.append(info); seen.add(str(info["path"]))
    return result

def report_viewer_name(fmt):
    fmt=fmt.casefold()
    if fmt=="html":
        apps=browser_desktop_applications()
        return apps[0]["name"] if apps else ""
    mime={"txt":"text/plain","json":"application/json","csv":"text/csv"}.get(fmt)
    if mime:
        info=default_desktop_application(mime)
        if info: return info["name"]
    return "Aplicativo padrão do sistema" if shutil.which("gio") or shutil.which("xdg-open") else ""

def open_report_file(path,fmt):
    path=pathlib.Path(path)
    if path.is_symlink() or not path.is_file(): raise OSError("Arquivo de relatório inválido")
    fmt=fmt.casefold()
    gio=shutil.which("gio")
    mime={"txt":"text/plain","json":"application/json","csv":"text/csv","html":"text/html"}.get(fmt)
    if not mime: raise ValueError("Formato de relatório inválido")
    candidates=[]
    if gio and fmt=="html":
        candidates.extend(([gio,"launch",str(info["path"]),str(path)],info["name"]) for info in browser_desktop_applications())
    if gio:
        candidates.append(([gio,"open",str(path)],"Aplicativo padrão do sistema"))
    opener=shutil.which("xdg-open")
    if opener: candidates.append(([opener,str(path)],"Aplicativo padrão do sistema"))
    if not candidates: raise OSError("Não há lançador de arquivos disponível")
    errors=[]
    for command,name in candidates:
        try:
            subprocess.run(command,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=8,check=True,start_new_session=True)
            return name
        except (OSError,subprocess.SubprocessError) as exc:
            errors.append(str(exc))
    raise OSError("O sistema não conseguiu abrir o relatório: "+("; ".join(errors[-2:]) or "lançador indisponível"))

def redact(value, secret=""):
    text = str(value)
    if secret: text = text.replace(secret, "[CREDENCIAL OCULTA]")
    text = re.sub(r"(?i)\b(?:github_pat_[A-Za-z0-9_]+|gh[pousr]_[A-Za-z0-9_]+)\b", "[CREDENCIAL OCULTA]", text)
    text = re.sub(r"(?i)(authorization\s*:\s*bearer\s+)\S+", r"\1[CREDENCIAL OCULTA]", text)
    text = re.sub(r"(?i)(https?://)[^\s/@]+:[^\s/@]+@",r"\1[CREDENCIAL OCULTA]@",text)
    return "".join(ch if ch in "\t" or ord(ch)>=32 and ord(ch)!=127 else "?" for ch in text)

def classify_output(raw):
    line=str(raw).rstrip("\r\n")
    stripped=line.strip()
    upper=stripped.upper()
    if re.fullmatch(r"={3,}\s*.+?\s*={3,}",stripped):
        return "painel","Título",stripped.strip("= ").strip(),"—"
    if not stripped:
        return "mensagem","Saída",line,"—"
    if re.fullmatch(r"[=─━-]{3,}",stripped):
        return "mensagem","Separador",line,"—"
    status="ERRO" if upper.startswith(("ERRO","FALHA","[FALHA]")) else "ALERTA" if upper.startswith(("AVISO","ATENÇÃO","[IGNORADO]")) else "OK" if upper.startswith(("OK","SUCESSO","[OK]")) else "CANCELADO" if upper.startswith("CANCELADO") else "—"
    match=re.match(r"^\s*\[(\d+)\]\s+(.*)$",line)
    if match: return "campo","Opção "+match.group(1),match.group(2),status
    match=re.match(r"^\s*([^:]{1,45}):\s?(.*)$",line)
    if match and not match.group(1).startswith(("http","https")):
        return "campo",match.group(1).strip(),match.group(2),status
    return "mensagem","Saída",line,status

def output_records(raw,task=None):
    line=str(raw).rstrip("\r\n")
    if line=="__GUI_NAV_BEGIN__": return [("nav_begin","","","—")]
    if line.startswith("__GUI_NAV_ITEM__"):
        match=re.fullmatch(r"__GUI_NAV_ITEM__([0-9]+|[AP])\t(.*)",line)
        if match: return [("nav_item",match.group(1),match.group(2),"—")]
    if re.fullmatch(r"__GUI_NAV_CHOICES__(?:[0-9]+ )*0",line): return [("nav_choices","",line[len("__GUI_NAV_CHOICES__"):],"—")]
    kind,field,value,status=classify_output(line)
    if not line.strip() or field=="Separador": return []
    if field in ("Opções de navegação","Arquivo","Arquivo selecionado","Pasta selecionada","Pasta de origem","Pasta atual","Diretório","Caminho"): return [(kind,field,value,status)]
    if task==1 and line.strip().startswith("📁 "):
        return [("campo","Pasta",line.strip()[2:].strip(),"—")]
    if task==1 and line.strip().startswith("📄 "):
        return [("campo","Arquivo",line.strip()[2:].strip(),"—")]
    if task==1 and kind=="campo" and field.upper()=="REPOSITÓRIO":
        return [("painel","Título","REPOSITÓRIO: "+value,"—")]
    if kind=="campo" and not field.startswith("Opção "):
        parts=re.split(r" \| (?=[^:|]{1,35}: )",value)
        result=[(kind,field,parts[0],status)]
        for part in parts[1:]:
            key,val=part.split(":",1)
            result.append(("campo",key.strip(),val.lstrip(),status))
        if task==2 and field.casefold()=="repositório" and len(result)>1:
            return [("painel","Título","REPOSITÓRIO: "+parts[0],"—")]+result[1:]
        if not value and field.upper() in ("DIRETÓRIOS E SUBPASTAS","ARQUIVOS","SUBPASTAS"):
            return [("painel","Título",field,"—")]
        return result
    if kind=="mensagem" and line.strip().startswith("ARQUIVOS LOCAIS | "):
        return [("painel","Título","ARQUIVOS LOCAIS","—"),("campo","Diretório",line.strip().split(" | ",1)[1],"—")]
    return [(kind,field,value,status)]

class OutputLayout:
    """Consolida títulos de etapas e só abre quadros quando há conteúdo."""
    def __init__(self,task):
        self.task=int(task)
        self.title=TASK_PROFILES.get(self.task,(MENU.get(self.task,("","SESSÃO"))[1],))[0]
        self.panel=None
        self.pending_panel=None
        self.pending_section=None
        self.section=None
        self.context={}
        self.last=None

    def feed(self,record):
        kind,field,value,status=record
        if kind=="nav_begin": self.section=None; return []
        if kind in ("nav_choices","nav_item"): return []
        if kind=="painel":
            title=str(value).strip()
            upper=title.upper()
            if not title: return []
            if upper.startswith("REPOSITÓRIO: "):
                if title!=self.panel:
                    self.pending_panel=title
                    self.pending_section=None
                return []
            if upper=="RESULTADO DA EXECUÇÃO":
                if self.task in (1,2) and self.panel and self.panel.startswith("REPOSITÓRIO: "):
                    self.pending_panel=title
                    self.pending_section=None
                else: self.pending_section=title
                return []
            if any(word in upper for word in ("NAVEGAÇÃO","DISPONÍVEIS","CORRESPONDÊNCIAS","ARQUIVOS LOCAIS","TIPO DE DESTINO","PASTA PAI","DIRETÓRIOS E SUBPASTAS","BRANCH PRINCIPAL")):
                if upper!=self.title.upper(): self.pending_section=title
            return []
        if not str(value).strip() and status=="—" and str(field).strip().casefold()!="opções de navegação": return []
        result=[]
        if self.pending_panel is not None:
            self.panel=self.pending_panel; self.pending_panel=None
            self.section=None; self.context={}; self.last=None
            result.append(("painel","Título",self.panel,"—"))
        elif self.panel is None:
            self.panel=self.title
            result.append(("painel","Título",self.panel,"—"))
        key=str(field).strip().casefold()
        if key in ("repositório","branch","branch principal","diretório local configurado"):
            if self.context.get(key)==value: return result
            self.context[key]=value
        if self.pending_section:
            if self.pending_section!=self.section:
                self.section=self.pending_section
                result.append(("subsecao","Título",self.section,"—"))
            self.pending_section=None
        self.last=record
        result.append(record)
        return result

def write_reports(directory, rows, title, result="", elapsed="", user=""):
    directory = pathlib.Path(directory)
    if directory.is_symlink() or not directory.is_dir() or directory.stat().st_uid != os.getuid():
        raise OSError("Pasta de relatórios inválida")
    stem = file_stem(directory)
    keys = KEYS
    if not rows: raise ValueError("Relatório sem registros")
    def field_value(name, default=""):
        return next((r["valor"] for r in reversed(rows) if r["tipo"] == "campo" and r["campo"] == name), default)

    meta = {"programa": "GIT-MENU Desktop", "versao": "1.0.0",
            "autor": "Everaldo Costa Silva", "licenca": "MIT",
            "relatorio": title, "identificador": directory.name, "usuario":user,
            "resultado": result or field_value("Status"), "tempo_total": elapsed or field_value("Tempo total"),
            "inicio": rows[0]["data_hora"], "fim": rows[-1]["data_hora"],
            "registros": rows}
    json_body = json.dumps(meta, indent=2, ensure_ascii=False) + "\n"

    def csv_safe(value):
        text = str(value)
        return "'" + text if text.lstrip().startswith(("=", "+", "-", "@")) else text
    csv_buffer = io.StringIO(newline="")
    writer = csv.DictWriter(csv_buffer, fieldnames=keys, delimiter=";")
    writer.writeheader()
    for row in rows: writer.writerow({k: csv_safe(v) for k, v in row.items()})
    csv_body = csv_buffer.getvalue()

    width = 132
    widths = (19, 27, 61, 12)
    def split_cell(value, limit):
        return textwrap.wrap(str(value), width=limit, replace_whitespace=False,
                             drop_whitespace=False, break_long_words=True, break_on_hyphens=False) or [""]
    def table_line(values):
        return "| " + " | ".join(str(value).ljust(w) for value,w in zip(values,widths)) + " |"
    def text_row(values):
        cells = [split_cell(value, w) for value,w in zip(values,widths)]
        for i in range(max(map(len,cells))):
            yield table_line([cell[i] if i<len(cell) else "" for cell in cells])

    lines = ["="*width, ("GIT-MENU Desktop V1.0.0 | "+title).center(width),
             (meta["autor"]+" | "+meta["licenca"]).center(width), "="*width,
             "Relatório: " + directory.name, "Início: "+meta["inicio"]+" | Fim: "+meta["fim"]]
    for row in rows:
        if row["tipo"] == "painel":
            lines += ["", "="*width, (row["valor"]+" | "+row["data_hora"]).center(width), "-"*width,
                      table_line(["DATA / HORA","CAMPO / ETAPA","INFORMAÇÃO","SITUAÇÃO"]), "-"*width]
            continue
        if row["tipo"]=="subsecao":
            lines += ["-"*width, ("  "+row["valor"]).ljust(width), "-"*width]
            continue
        lines.extend(text_row([row["data_hora"],row["campo"],row["valor"],row["status"]]))
    lines += ["="*width, "RESULTADO: "+meta["resultado"]+" | Tempo: "+meta["tempo_total"],
              "GIT-MENU Desktop | "+meta["autor"]+" | "+meta["licenca"], "="*width]
    txt_body = "\n".join(lines) + "\n"

    def esc(v): return html.escape(str(v), quote=True)
    sections = []
    active = False
    for row in rows:
        if row["tipo"] == "painel":
            if active: sections.append("</tbody></table></section>")
            sections.append("<section><h2>"+esc(row["valor"])+" | <time>"+esc(row["data_hora"])+"</time></h2><table><thead><tr><th>Data / hora</th><th>Campo / etapa</th><th>Informação</th><th>Situação</th></tr></thead><tbody>")
            active = True
            continue
        if not active: continue
        if row["tipo"]=="subsecao":
            sections.append('<tr class="subsection"><th colspan="4">'+esc(row["valor"])+'</th></tr>')
            continue
        status = row["status"]
        cls = "good" if status in ("OK","SUCESSO") or row["tipo"] == "progresso" else "bad" if status == "ERRO" else "warn" if status in ("ALERTA","EM CURSO","CANCELADO") else ""
        value = esc(row["valor"])
        status_html = esc(status)
        if row["tipo"] == "progresso":
            match = re.fullmatch(r"E:(\d+)% G:(\d+)%", status)
            if match:
                local, overall = (min(100,max(0,int(x))) for x in match.groups())
                status_html = str(overall)+'%'
            else:
                pct = min(100, max(0, row["marco"]*5))
                status_html += '<div class="progress" aria-hidden="true"><span style="width:'+str(pct)+'%"></span></div>'
        sections.append('<tr class="'+("repository-row" if row["campo"].casefold() in ("repositório","repo","repositório de destino") or (row["campo"].startswith("Opção ") and row["valor"].startswith("Repositório: ")) else "question-row" if row["campo"]=="Pergunta" else "response-row" if row["campo"]=="Resposta" else "")+'"><td>'+esc(row["data_hora"])+'</td><th scope="row">'+esc(row["campo"])+'</th><td>'+value+'</td><td class="'+cls+'">'+status_html+'</td></tr>')
    if active: sections.append("</tbody></table></section>")
    report_links=[]
    for ext,label,desc in (("txt","TXT","Texto"),("json","JSON","Dados"),("csv","CSV","Planilha"),("html","HTML","Abrir página")):
        filename=stem+"."+ext
        attr=' download' if ext!="html" else ' aria-current="page"'
        report_links.append('<a class="format-card" href="'+esc(filename)+'"'+attr+'><strong>'+label+'</strong><span>'+desc+'</span></a>')
    report_links_html="".join(report_links)
    result_class="good" if meta["resultado"]=="SUCESSO" else "warn" if meta["resultado"]=="CANCELADO" else "bad"
    header_cards="".join(
        '<div class="info-card"><span>'+label+'</span><strong>'+value+'</strong></div>'
        for label,value in (("IDENTIFICADOR",esc(directory.name)),("USUÁRIO",esc(user or "—")),("INÍCIO",esc(meta["inicio"])),("FIM",esc(meta["fim"])))
    )
    html_body = """<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>GIT-MENU Desktop | """+esc(title)+"""</title><style>
:root{color-scheme:dark;--bg:#0b1118;--panel:#121d2a;--panel2:#172538;--line:#30445b;--text:#edf3fa;--muted:#a9b9ca;--blue:#60a5fa;--gold:#f2b33d;--green:#68d391;--red:#fb7185}*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at top,#162337 0,#0b1118 56%);color:var(--text);font:15px 'DejaVu Sans',sans-serif;line-height:1.5}.shell{width:min(100% - 36px,1360px);margin:24px auto}.masthead{padding:30px 24px 22px;text-align:center;background:linear-gradient(135deg,#172b43,#101a27);border:1px solid var(--line);border-bottom:3px solid var(--blue);border-radius:14px 14px 0 0}.eyebrow{color:var(--blue);font-size:11px;font-weight:800;letter-spacing:1.5px;text-transform:uppercase}.masthead h1{margin:7px 0 2px;font-size:clamp(27px,4vw,42px);letter-spacing:-.5px}.report-name{margin:0;color:#d5e2f0;font-size:17px;font-weight:700;overflow-wrap:anywhere}.meta-grid{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:1px;margin-top:22px;background:var(--line);border:1px solid var(--line);border-radius:10px;overflow:hidden;text-align:left}.info-card{min-width:0;padding:13px 15px;background:var(--panel)}.info-card span{display:block;color:var(--muted);font-size:10px;font-weight:800;letter-spacing:.7px}.info-card strong{display:block;margin-top:5px;overflow-wrap:anywhere;font-size:13px}.summary-grid{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin:14px auto 0;max-width:760px;text-align:left}.summary-card{padding:14px 18px;background:var(--panel);border:1px solid var(--line);border-left:4px solid var(--blue);border-radius:9px}.summary-card span{display:block;color:var(--muted);font-size:10px;font-weight:800;letter-spacing:.7px}.summary-card strong{display:block;margin-top:4px;font-size:21px}.summary-card .good{color:var(--green)}.summary-card .bad{color:var(--red)}.summary-card .warn{color:var(--gold)}main{padding:18px 0}section{background:var(--panel);border:1px solid var(--line);border-radius:9px;margin:0 0 14px;overflow:auto}.subsection th{background:#192b40!important;color:#8fc4ff!important;padding:7px 12px;border-top:1px solid var(--line);font-weight:700}section h2{font-size:15px;margin:0;padding:13px 17px;background:linear-gradient(90deg,#20344c,#172538);color:var(--blue);border-left:5px solid var(--gold);text-align:left}section h2 time{font-size:12px;color:var(--muted);font-weight:400}table{border-collapse:collapse;width:100%;table-layout:fixed}th,td{text-align:left;vertical-align:top;padding:9px 12px;border-bottom:1px solid #27394e;border-right:1px solid #27394e;overflow-wrap:anywhere;white-space:pre-wrap}th:last-child,td:last-child{border-right:0}thead th{background:#17283c;color:#dbe8f5;font-weight:700;font-size:11px;text-transform:uppercase}thead th:nth-child(1){width:17%}thead th:nth-child(2){width:25%}thead th:nth-child(3){width:46%}thead th:nth-child(4){width:12%}tbody th{font-weight:700;color:#9bcaff;background:#142235}tbody td:nth-child(3){font-weight:600;color:#f3f6fa;background:#111a25}tbody tr:nth-child(even){background:#101923}.repository-row td:nth-child(3){background:#203751!important;color:#b8d9ff!important;font-weight:800}.question-row th,.question-row td:nth-child(3){color:#8fc4ff;background:#172338}.response-row th,.response-row td:nth-child(3){color:#a5d6ff;background:#152332}.good{background:#163528;color:#a5f3c1;font-weight:700}.bad{background:#40201c;color:#ffb5a5;font-weight:700}.warn{background:#44320e;color:#ffe28b;font-weight:700}.progress{height:7px;border-radius:4px;background:#303b47;overflow:hidden;margin:4px 0 0}.progress span{display:block;height:100%;background:linear-gradient(90deg,#60a5fa,#68d391)}footer{padding:18px;background:var(--panel);border:1px solid var(--line);border-top:3px solid var(--gold);border-radius:10px;display:grid;gap:14px}.footer-copy{text-align:center;color:var(--muted);font-size:12px}.footer-copy strong{color:var(--text)}.report-links{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px}.format-card{display:block;text-decoration:none;text-align:center;background:var(--panel2);border:1px solid var(--line);border-radius:8px;padding:12px;color:var(--text);transition:background .15s,border-color .15s,transform .15s}.format-card:hover,.format-card:focus-visible{border-color:var(--blue);background:#20344c;transform:translateY(-1px)}.format-card[aria-current]{border-color:var(--gold);background:#263044}.format-card strong{display:block;color:var(--blue);font-size:16px}.format-card span{color:var(--muted);font-size:11px}@media(max-width:760px){.meta-grid{grid-template-columns:repeat(2,minmax(0,1fr))}.report-links{grid-template-columns:repeat(2,minmax(0,1fr))}}@media(max-width:480px){.shell{width:calc(100% - 20px);margin:10px auto}.masthead{padding:22px 12px 16px}.meta-grid,.summary-grid,.report-links{grid-template-columns:1fr}th,td{padding:7px 6px;font-size:12px}}
</style></head><body><div class="shell"><header class="masthead"><div class="eyebrow">GIT-MENU Desktop · Relatório de execução</div><h1>"""+esc(title)+"""</h1><p class="report-name">"""+esc(meta["programa"])+"""</p><div class="meta-grid">"""+header_cards+"""</div><div class="summary-grid"><div class="summary-card"><span>RESULTADO</span><strong class="""+result_class+""">"""+esc(meta["resultado"])+"""</strong></div><div class="summary-card"><span>TEMPO TOTAL</span><strong>"""+esc(meta["tempo_total"])+"""</strong></div></div></header><main>"""+"".join(sections)+"""</main><footer><div class="footer-copy"><strong>"""+esc(meta["autor"])+"""</strong> · Licença """+esc(meta["licenca"])+""" · """+esc(directory.name)+"""</div><nav class="report-links" aria-label="Abrir relatórios desta execução">"""+report_links_html+"""</nav></footer></div></body></html>"""


    if title == "Preparação do ambiente":
        stage_data = {}
        overall = 0
        for row in rows:
            if row["tipo"] != "progresso": continue
            match = re.fullmatch(r"E:(\d+)% G:(\d+)%", row["status"])
            stage = re.match(r"ETAPA ([1-4])/4", row["painel"])
            if match:
                local, overall = map(int, match.groups())
                if stage: stage_data[int(stage.group(1))] = local
        stage_names = ("Diagnóstico e dependências","Backup e rollback","Instalação do aplicativo","Validação final")
        cards = []
        for index, name in enumerate(stage_names,1):
            pct = min(100,max(0,stage_data.get(index,0)))
            cards.append('<article class="stage-card"><div class="stage-id">ETAPA '+str(index)+'/4</div><h3>'+esc(name)+'</h3><div class="stage-percent">'+str(pct)+'%</div><p>'+("Concluída" if pct==100 else "Em andamento" if pct else "Não iniciada")+'</p></article>')
        result_class = "success" if meta["resultado"]=="SUCESSO" else "warning"
        html_body = """<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>GIT-MENU Desktop | Preparação</title><style>
:root{color-scheme:dark;--bg:#090d12;--panel:#141b24;--panel2:#10161e;--line:#303b47;--text:#e9eef5;--muted:#a9b7c7;--gold:#ffd34e;--orange:#ff8c29;--green:#62d991}*{box-sizing:border-box}html{scroll-behavior:smooth}body{margin:0;background:var(--bg);color:var(--text);font:15px 'DejaVu Sans',sans-serif;line-height:1.45}.shell{width:min(100% - 40px,1660px);margin:0 auto}.brand{margin-top:22px;background:linear-gradient(110deg,#111f31,#17283c);color:#e7eef7;border:1px solid #2e435c;border-bottom:3px solid #ff9900;border-radius:12px 12px 0 0;padding:25px 30px;display:flex;flex-direction:column;justify-content:center;align-items:center;text-align:center;gap:10px}.brand h1{font-size:clamp(24px,4vw,41px);margin:0;font-weight:800;letter-spacing:-.8px}.brand p{font-size:15px;font-weight:650;margin:4px 0 0}.version{background:#ff9900;color:#0b1726;border-radius:5px;padding:7px 13px;font-size:15px;font-weight:800;white-space:nowrap}.identity{display:grid;grid-template-columns:1.1fr 1fr 1fr;gap:1px;background:var(--line);border:1px solid var(--line);border-top:0;border-radius:0 0 12px 12px;overflow:hidden}.identity div{padding:14px 18px;background:var(--panel)}.identity small,.metric small,.stage-id{display:block;color:var(--muted);font-size:11px;font-weight:700;letter-spacing:.7px;text-transform:uppercase}.identity strong{display:block;overflow-wrap:anywhere;margin-top:4px;color:var(--text)}.dashboard{margin:20px 0;display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:12px}.metric{background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:17px 20px}.metric strong{display:block;font-size:clamp(19px,2.5vw,28px);margin:5px 0;color:var(--gold);overflow-wrap:anywhere}.metric strong.success{color:var(--green)}.metric strong.warning{color:#ff9f8f}.meter{height:9px;background:#303b47;border-radius:3px;overflow:hidden;margin:10px 0 4px}.meter span{display:block;height:100%;background:linear-gradient(90deg,#f5b516,#ff8c29)}.stages{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px;margin:0 0 20px}.stage-card{background:var(--panel);border:1px solid var(--line);border-top:3px solid var(--gold);border-radius:8px;padding:14px 17px;min-width:0}.stage-card h3{font-size:14px;margin:5px 0;min-height:42px}.stage-card p{margin:4px 0;color:var(--muted);font-size:12px}.stage-percent{font-size:25px;font-weight:800;color:var(--green)}section{background:var(--panel);border:1px solid var(--line);border-radius:8px;margin:0 0 15px;overflow:auto}section h2{font-size:15px;margin:0;padding:12px 18px;background:linear-gradient(90deg,#272d34,#19212b);color:var(--gold);border-left:5px solid var(--orange);display:flex;justify-content:space-between;gap:10px;align-items:center}section h2 time{font-size:12px;color:var(--muted);font-weight:400;white-space:nowrap}table{border-collapse:collapse;width:100%;table-layout:fixed}th,td{text-align:left;vertical-align:top;padding:9px 13px;border-bottom:1px solid #273340;border-right:1px solid #273340;overflow-wrap:anywhere;white-space:pre-wrap}th:last-child,td:last-child{border-right:0}thead th{background:#0f1720;color:#a9b7c7;font-size:11px;letter-spacing:.5px;text-transform:uppercase}thead th:nth-child(1){width:16%}thead th:nth-child(2){width:23%}thead th:nth-child(3){width:43%}thead th:nth-child(4){width:18%}tbody th{font-weight:600;color:var(--gold)}tbody tr:nth-child(even){background:var(--panel2)}tbody tr:hover{background:#1d2935}.good{color:var(--green);font-weight:700}.bad{color:#ff9a91;font-weight:700}.warn{color:var(--gold);font-weight:700}.progress{height:5px;background:#344251;overflow:hidden;margin:5px 0 0;border-radius:2px}.progress span{display:block;height:100%;background:var(--green)}.stage-progress span{background:linear-gradient(90deg,#eab308,#ff8c29)}.overall-progress span{background:linear-gradient(90deg,#39ad70,#62d991)}.downloads{border:1px solid var(--line);background:var(--panel);padding:17px 20px;border-radius:9px;margin:20px 0}.downloads h2{font-size:16px;margin:0 0 12px;color:var(--gold)}.formats,.report-links{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px}.format-card{display:block;text-decoration:none;background:#101820;border:1px solid #3a4a58;border-radius:6px;padding:13px 14px;color:var(--text)}.format-card strong{display:block;font-size:19px;color:var(--gold)}.format-card span{font-size:12px;color:var(--muted)}.format-card:hover,.format-card:focus-visible{border-color:var(--orange);background:#202b35}.format-card[aria-current]{border-color:var(--green)}footer{border:1px solid var(--line);border-top:3px solid var(--orange);border-radius:9px;margin:20px 0;padding:17px;background:var(--panel);color:var(--muted);display:grid;justify-items:center;gap:14px;text-align:center;overflow-wrap:anywhere}footer strong{color:var(--gold)}@media(max-width:850px){.shell{width:calc(100% - 22px)}.identity,.dashboard{grid-template-columns:1fr}.stages,.formats,.report-links{grid-template-columns:repeat(2,minmax(0,1fr))}.brand{padding:18px}.stage-card h3{min-height:0}th,td{padding:7px 6px;font-size:12px}section h2{flex-wrap:wrap}}@media(max-width:440px){.stages,.formats,.report-links{grid-template-columns:1fr}.brand{align-items:center;flex-direction:column}}
</style></head><body><div class="shell"><header><div class="brand"><div><h1>GIT-MENU Desktop</h1><p>Relatório de preparação do ambiente Linux</p></div><div class="version">V1.0.0</div></div><div class="identity"><div><small>Execução</small><strong>"""+esc(directory.name)+"""</strong></div><div><small>Início / fim</small><strong>"""+esc(meta["inicio"])+"<br>"+esc(meta["fim"])+"""</strong></div><div><small>Desenvolvedor / licença</small><strong>"""+esc(meta["autor"])+" | "+esc(meta["licenca"])+"""</strong></div></div></header><main><div class="dashboard"><div class="metric"><small>Resultado</small><strong class='"""+result_class+"""'>"""+esc(meta["resultado"])+"""</strong></div><div class="metric"><small>Tempo total</small><strong>"""+esc(meta["tempo_total"])+"""</strong></div><div class="metric"><small>Progresso geral</small><strong>"""+str(overall)+"""%</strong><div class="meter"><span style="width:"""+str(overall)+"""%"></span></div></div></div><div class="stages">"""+ "".join(cards)+"""</div>"""+ "".join(sections)+"""</main><footer><div><strong>GIT-MENU Desktop V1.0.0</strong> | Everaldo Costa Silva | MIT | """+esc(directory.name)+"""</div><nav class="report-links" aria-label="Abrir relatórios desta execução">"""+report_links_html+"""</nav></footer></div></body></html>"""
    payloads = {"json":json_body, "csv":csv_body, "txt":txt_body, "html":html_body}
    created = []
    dirfd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | getattr(os, "O_NOFOLLOW", 0))
    try:
        for ext, body in payloads.items():
            name = stem + "." + ext
            fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_NOFOLLOW", 0),
                         0o640, dir_fd=dirfd)
            created.append(name)
            os.fchmod(fd, 0o640)
            with os.fdopen(fd, "w", encoding="utf-8", newline="") as stream: stream.write(body)
    except BaseException:
        for name in created:
            try: os.unlink(name, dir_fd=dirfd)
            except OSError: pass
        raise
    finally:
        os.close(dirfd)

class RunReport:
    def __init__(self, number, secret="", user=""):
        self.number = int(number)
        slug, name = MENU[self.number]
        self.title = f"MENU {self.number:02d} | {name}"
        self.secret = secret
        self.user=redact(user,secret)
        self.layout=OutputLayout(self.number)
        self.rows = []
        self.lock = threading.RLock()
        self.finished = False
        self.start = time.monotonic()
        self.directory = reserve_run(f"menu-{self.number:02d}-{slug}")

    def add(self, kind, field, value, status="—"):
        with self.lock:
            if self.finished: return
            for kind,field,value,status in self.layout.feed((kind,redact(field,self.secret),redact(value,self.secret),status)):
                if kind=="painel": self.current_panel=value
                self.rows.append(dict(zip(KEYS,(now(),getattr(self,"current_panel",self.title),kind,field,value,status,0))))
    def finish(self, rc, result=None):
        with self.lock:
            if self.finished: return self.directory
            outcome = result or ("SUCESSO" if rc==0 else "CANCELADO" if rc==130 else "ERRO")
            if getattr(self,"current_panel","")!="RESULTADO DA EXECUÇÃO": self.add("painel","Título","RESULTADO DA EXECUÇÃO")
            elapsed = str(int(time.monotonic()-self.start))+" s"
            self.add("campo","Código de saída",str(rc),outcome)
            self.add("campo","Status",outcome,outcome)
            self.add("campo","Tempo total",elapsed,"—")
            write_reports(self.directory,self.rows,self.title,outcome,elapsed,self.user)
            self.finished=True; self.secret=""
            return self.directory

def main():
    mode = sys.argv[1]
    if mode == "reserve":
        print(reserve_run(sys.argv[2],sys.argv[3]))
    elif mode == "prep":
        directory = pathlib.Path(sys.argv[2])
        raw = os.fdopen(3,"rb").read().split(b"\0")
        if raw[-1] == b"": raw.pop()
        if len(raw)%7: raise ValueError("Registros incompletos")
        rows = []
        for i in range(0,len(raw),7):
            row=dict(zip(KEYS,(v.decode("utf-8","replace") for v in raw[i:i+7])))
            row["marco"]=int(row["marco"]); rows.append(row)
        write_reports(directory,rows,"Preparação do ambiente")
    elif mode == "menu-log":
        number,rc,log,user = sys.argv[2:]
        secret=sys.stdin.readline().rstrip("\n")
        report=RunReport(int(number),secret,user)
        if log:
            with open(log,encoding="utf-8",errors="replace") as stream:
                pending=None
                def emit(raw):
                    for record in output_records(raw,int(number)): report.add(*record)
                for line in stream:
                    line=line.rstrip("\r\n")
                    if line.startswith("__GUI_PROMPT__"):
                        prompt=line[len("__GUI_PROMPT__"):]
                        if pending is not None and pending.rstrip()!=prompt.rstrip(): emit(pending)
                        pending=None
                        report.add("campo","Pergunta",prompt,"EM CURSO")
                    elif line.startswith("__GUI_DONE__"):
                        if pending is not None: emit(pending); pending=None
                    else:
                        if pending is not None: emit(pending)
                        pending=line
                if pending is not None: emit(pending)
        else:
            report.add("mensagem","Saída","Sessão encerrada." if int(number)==0 else "Troca de usuário solicitada.")
        print(report.finish(int(rc)))
    elif mode == "viewer":
        print(report_viewer_name(sys.argv[2]))
    elif mode == "open-report":
        print(open_report_file(sys.argv[2],sys.argv[3]))
    else: raise ValueError("Operação inválida")

if __name__ == "__main__":
    try: main()
    except Exception as exc:
        print("Falha nos relatórios: "+str(exc),file=sys.stderr)
        sys.exit(1)
GIT_MENU_REPORTS_EOF
chmod 700 "$REPORTER_TMP" || fail 'Não foi possível proteger o gerador de relatórios.'
mv -f -- "$REPORTER_TMP" "$REPORTER" || fail 'Não foi possível instalar o gerador de relatórios.'
python3 -m py_compile "$REPORTER" || fail 'Falha na validação do gerador de relatórios.'
BRAND_DIR="$BASE/branding"
mkdir -p -- "$BRAND_DIR" && chmod 700 "$BRAND_DIR" || fail 'Não foi possível preparar os recursos de marca.'
if curl -q -fsSL --proto '=https' --connect-timeout 8 --max-time 30 --max-filesize 10485760 'https://git-scm.com/images/logos/downloads/Git-Icon-White.png' -o "$BRAND_DIR/git-mark.png.tmp"; then
  mv -f -- "$BRAND_DIR/git-mark.png.tmp" "$BRAND_DIR/git-mark.png"
else
  rm -f -- "$BRAND_DIR/git-mark.png.tmp"
fi
if curl -q -fsSL --proto '=https' --connect-timeout 8 --max-time 30 --max-filesize 20971520 'https://brand.github.com/GitHub_Logos.zip' -o "$BRAND_DIR/github-logos.zip.tmp"; then
  if python3 - "$BRAND_DIR/github-logos.zip.tmp" "$BRAND_DIR/github-mark.png" "$BRAND_DIR/github-mark-light.png" <<'PY_GITHUB_MARK'
import pathlib,sys,zipfile
with zipfile.ZipFile(sys.argv[1]) as archive:
    names=[info.filename for info in archive.infolist() if info.file_size <= 10485760 and info.filename.casefold().endswith('.png') and 'invertocat' in info.filename.casefold() and 'deprecated' not in info.filename.casefold()]
    names.sort(key=lambda name:(0 if 'white' in name.casefold() else 1 if 'light' in name.casefold() else 2 if 'black' in name.casefold() else 3,len(name),name.casefold()))
    if not names: raise SystemExit(1)
    pathlib.Path(sys.argv[2]).write_bytes(archive.read(names[0]))
    dark=[name for name in names if 'black' in name.casefold() or 'dark' in name.casefold()]
    if not dark: dark=[name for name in names if 'white' not in name.casefold() and 'light' not in name.casefold()]
    if dark: pathlib.Path(sys.argv[3]).write_bytes(archive.read(dark[0]))
PY_GITHUB_MARK
  then :; else rm -f -- "$BRAND_DIR/github-mark.png"; fi
  rm -f -- "$BRAND_DIR/github-logos.zip.tmp"
else
  rm -f -- "$BRAND_DIR/github-logos.zip.tmp"
fi
GUI_TMP="$(mktemp "$BASE/.github-manager-gui.py.XXXXXXXX")" || fail 'Não foi possível preparar a interface Python temporária.'
cat > "$GUI_TMP" <<'GITHUB_MANAGER_GUI_PY_EOF_3B82D1'
#!/usr/bin/env python3
# MIT License
#
# Copyright (c) 2026 Everaldo Costa Silva
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
import tkinter as tk
from tkinter import ttk, filedialog, messagebox
import os, subprocess, threading, urllib.request, urllib.parse, json, queue, webbrowser, colorsys, signal, re, shutil, math
from pathlib import Path
from git_menu_reports import RunReport, redact, classify_output, output_records, TASK_PROFILES, OutputLayout, open_report_file

PRIVATE_TMP = Path.home()/".local/state/github-manager/session-data"
for protected in (Path.home()/".local",Path.home()/".local/state",Path.home()/".local/state/github-manager",PRIVATE_TMP):
    if protected.is_symlink():
        raise SystemExit("Diretório temporário privado inválido.")
if PRIVATE_TMP.exists() and PRIVATE_TMP.stat().st_uid != os.getuid():
    raise SystemExit("Diretório temporário privado inválido.")
PRIVATE_TMP.mkdir(parents=True,exist_ok=True,mode=0o700)
PRIVATE_TMP.chmod(0o700)
os.environ["TMPDIR"] = str(PRIVATE_TMP)

TITLE = "GIT-MENU Desktop"
APP = Path.home() / ".local/share/github-manager/github-manager.sh"
BG = "#0d1117"
INK = "#172033"
M = 4
DARK = "#0d1117"
PANEL = "#161b22"
TEXT = "#e6edf3"
GOLD = "#f2b33d"
THEMES = {
 "ModoClaro": dict(base="#d8e0e8",panel="#eef2f6",tile="#d9e1ea",border="#8496aa",text="#202c3a",muted="#586b7f",accent="#24558f",gold="#b64045",field="#f4f6f8",value="#f4f6f8",alt="#e7ecf1",repo="#d4deea",good="#dcebe2",bad="#f1dddd",warn="#f2eadb",info="#dce5ef"),
 "ModoDark": dict(base="#111315",panel="#191c1f",tile="#25292c",border="#3a3f42",text="#e7e9e8",muted="#a0a5a3",accent="#c5a86a",gold="#c5a86a",field="#171a1c",value="#171a1c",alt="#202427",repo="#302d24",good="#1b3429",bad="#3a2726",warn="#39321f",info="#292a25"),
 "ModoSombreado": dict(base="#191919",panel="#242424",tile="#303030",border="#555555",text="#f2f2f2",muted="#b8b8b8",accent="#d0d0d0",gold="#bdbdbd",field="#202020",value="#202020",alt="#2a2a2a",repo="#3a3a3a",good="#353535",bad="#3d3d3d",warn="#454545",info="#383838"),
}
THEME_BG = {
 "#d8e0e8":"base","#eef2f6":"panel","#d9e1ea":"tile","#8496aa":"border","#202c3a":"text","#586b7f":"muted","#24558f":"accent","#b64045":"gold","#f4f6f8":"field","#e7ecf1":"alt","#d4deea":"repo","#dcebe2":"good","#f1dddd":"bad","#f2eadb":"warn","#dce5ef":"info",
 "#f3f7fc":"base","#ffffff":"panel","#e8f0fb":"tile","#c5d4e6":"border","#172b4d":"text","#60738a":"muted","#1d4ed8":"accent","#2563eb":"gold","#f1f5fb":"alt","#e0eaff":"repo","#e4f3ec":"good","#fee2e2":"bad","#fff1f2":"warn","#e7f0ff":"info",
 "#f5f5f2":"base","#fffefa":"panel","#f0ede3":"tile","#d8cfb7":"border","#29271f":"text","#6b6557":"muted","#946300":"accent","#e2aa19":"gold","#f8f5eb":"alt","#f2e7c8":"repo","#f7edcf":"info",
 "#11130f":"base","#1b1d18":"panel","#34352d":"tile","#4a4b40":"border","#eeeede":"text","#aaa995":"muted","#171912":"field","#20221b":"alt","#393421":"repo","#302b1d":"info","#f2b33d":"gold",
 "#111315":"base","#191c1f":"panel","#25292c":"tile","#3a3f42":"border","#e7e9e8":"text","#a0a5a3":"muted","#c5a86a":"gold","#171a1c":"field","#202427":"alt","#302d24":"repo","#1b3429":"good","#3a2726":"bad","#39321f":"warn","#292a25":"info",
 "#191919":"base","#242424":"panel","#303030":"tile","#555555":"border","#f2f2f2":"text","#b8b8b8":"muted","#d0d0d0":"accent","#bdbdbd":"gold","#202020":"field","#2a2a2a":"alt","#3a3a3a":"repo","#383838":"info",
 "#0d1117":"base","#0b1220":"base","#0f1928":"base","#0d1117":"base","#161b22":"panel","#111b2b":"panel","#161b22":"panel","#161b22":"panel",
 "#1c2330":"field","#1c2330":"field","#142033":"tile","#152338":"tile","#161b22":"panel","#21262d":"tile","#21262d":"tile",
 "#161b22":"panel","#30363d":"border","#1c2330":"field","#18191b":"value","#24262a":"alt",
 "#1c2330":"field","#12304d":"repo","#18191b":"value","#1c2330":"field","#21262d":"tile",
 "#f2b33d":"gold","#f2b33d":"gold","#f2b33d":"gold","#f2b33d":"gold","#f2b33d":"gold","#f2b33d":"gold",
 "#3d1f20":"bad","#3b2f12":"warn","#14301f":"good","#17304a":"info","#3d1f20":"bad",
 "#30363d":"border","#e2e8f0":"alt","#58a6ff":"gold","#d2a8ff":"gold","#39c5bb":"gold","#56d364":"gold","#ff7b72":"gold","#9da7b3":"gold",
 "#d6a51e":"gold","#bd8d22":"gold","#e5a72b":"gold","#c89b24":"gold","#d28a16":"gold","#b96520":"gold","#8d762e":"gold",
 "#c49a00":"gold","#aa7d28":"gold","#df9b24":"gold","#9eaa46":"gold","#c97520":"gold","#b85b3a":"gold","#79735d":"gold",
 "#101720":"base","#18212b":"panel","#222d39":"tile","#3b4a59":"border","#151e27":"value","#1b2630":"alt","#202c37":"info","#1d2832":"field","#223142":"repo",
 "#f3f5f7":"base","#fafbfc":"panel","#e8edf3":"tile","#b9c5d1":"border","#f4f6f8":"field","#fcfcfd":"value","#f0f3f6":"alt","#e5edf5":"info",
 "#eaedef":"base","#f4f5f6":"panel","#e1e4e6":"tile","#b9bec3":"border","#eff1f2":"field","#fafbfb":"value","#f0f1f2":"alt","#e7e9eb":"info",
 "#f1f3f6":"base","#e3e9f0":"tile","#8795a5":"border","#526274":"muted","#315f91":"accent","#f4f7fa":"alt","#dce8f4":"repo",
 "#e9e9e9":"base","#f7f7f7":"panel","#a0a0a0":"border","#eeeeee":"field","#fafafa":"value","#e3e3e3":"repo","#e5e5e5":"info",
 "#171717":"base","#222222":"panel","#2e2e2e":"tile","#303030":"tile","#626262":"border","#1d1d1d":"value","#252525":"alt","#2b2b2b":"info","#3b3b3b":"info","#292929":"field",
 "#f3f6fa":"base","#e8eef5":"tile","#c6d2df":"border","#f7f9fb":"alt","#e8f1fb":"repo","#eaf1f8":"info","#ec7211":"gold",
 "#0b1726":"base","#111f31":"panel","#192b40":"tile","#2e435c":"border","#0f1b2b":"field","#17283c":"alt","#1f354e":"repo","#16293f":"info","#123b2b":"good","#4a2324":"bad","#443311":"warn","#ff9900":"gold",
 "#d3e3f5":"info","#f5f9fd":"info","#dce3eb":"info","#202a36":"text","#4e6073":"muted","#d89a22":"gold","#2768a5":"accent","#7057a6":"accent","#187c72":"accent","#397b49":"accent","#946313":"accent","#ad4747":"accent","#586b7d":"accent","#c3a85e":"gold","#d5b968":"gold","#a5aaae":"gold","#b8b8b8":"gold","#a0a0a0":"gold",
}


LICENSE_NAME = "MIT"
LICENSE_DETAIL = "Copyright (c) 2026 Everaldo Costa Silva"
THIRD_PARTY = ("Python/Tkinter (PSF), curl (licença curl), jq (MIT), Git (GPL-2.0), Zenity (LGPL-2.1+). "
               "Logo Git por Jason Long (CC BY 3.0). Cada componente segue a sua licença original; a API do GitHub segue os Termos do GitHub.")

CATEGORY_COLORS = {"CONSULTAR":"#c49a00","COMPARAR / MOVER":"#aa7d28","ENVIAR ARQUIVOS":"#df9b24","CRIAR":"#9eaa46","RENOMEAR":"#c97520","EXCLUIR":"#b85b3a","MUDAR pasta / LOGOFF":"#79735d"}
CATEGORY_COLORS_GRAY = {"CONSULTAR":"#bdbdbd","COMPARAR / MOVER":"#a8a8a8","ENVIAR ARQUIVOS":"#d2d2d2","CRIAR":"#969696","RENOMEAR":"#c2c2c2","EXCLUIR":"#858585","MUDAR pasta / LOGOFF":"#ababab"}
TASKS = {
'CONSULTAR': ('#0a0a0a', [(1, 'Listar repositórios e pastas'), (2, 'Pesquisar arquivo / caminho'), (3, 'Listar arquivos locais'), (4, 'Listar arquivos da MAIN'), (5, 'Listar arquivos da BRANCH'), (6, 'Consultar informações do repositório'), (7, 'Listar branches do repositório'), (8, 'Listar commits recentes'), (9, 'Consultar status do repositório')]),
'COMPARAR / MOVER': ('#f2b33d', [(10, 'Comparar arquivo local/remoto'), (11, 'Mover arquivo da MAIN'), (12, 'Mover arquivo da BRANCH'), (13, 'MOVER TODOS arquivos da BRANCH main para pasta'), (14, 'MOVER TODOS arquivos da BRANCH secundária para pasta'), (15, 'Copiar arquivo local')]),
'ENVIAR ARQUIVOS': ('#171717', [(16, 'Enviar TODOS arquivos de qualquer pasta para...'), (17, 'Baixar arquivo remoto'), (18, 'Enviar arquivo ao GitHub'), (19, 'Clonar repositório de terceiros'), (20, 'Enviar diversos anexos'), (21, 'Baixar README do repositório')]),
'CRIAR': ('#fde047', [(22, 'Criar REPOSITÓRIO'), (23, 'Criar BRANCH secundária'), (24, 'Criar PASTA no REPOSITÓRIO'), (25, 'Criar pasta na BRANCH'), (26, 'Criar pasta local')]),
'RENOMEAR': ('#0f0f0f', [(27, 'Renomear repositório'), (28, 'Renomear BRANCH secundária'), (29, 'Renomear pasta (MAIN ou BRANCH)'), (30, 'Renomear arquivo local')]),
'EXCLUIR': ('#eab308', [(31, 'Excluir REPOSITÓRIO'), (32, 'Excluir BRANCH secundária'), (33, 'Excluir pasta do REPOSITÓRIO'), (34, 'Excluir pasta da BRANCH secundária'), (35, 'Excluir arquivo remoto'), (36, 'Mover arquivo local para lixeira')]),
'MUDAR pasta / LOGOFF': ('#ca8a04', [(37, 'Mudar diretório local'), (38, 'Trocar usuário GitHub')]),
}
assert sorted(n for _c, items in TASKS.values() for n, _l in items) == list(range(1, 39)), "Numeração dos menus deve ser 1..38"

TASK_FLOWS = {1: 'sem perguntas', 2: 'arquivo local ou texto', 3: 'sem perguntas', 4: 'repositório → pasta', 5: 'repositório → branch → pasta', 6: 'repositório', 7: 'repositório', 8: 'repositório → branch', 9: 'repositório', 10: 'arquivo local → repositório → branch → arquivo', 11: 'origem: repositório → pasta → arquivos · destino · confirmar', 12: 'origem: repositório → branch → pasta → arquivos · destino · confirmar', 13: 'origem: repositório → pasta · destino · confirmar', 14: 'origem: repositório → branch → pasta · destino · confirmar', 15: 'arquivo → pasta de destino → nome → confirmar', 16: 'enviar local ou mover remoto → origem → destino → confirmar', 17: 'repositório → branch → arquivo → pasta local', 18: 'arquivo local → repositório → branch → pasta → confirmar', 19: 'URL → pasta local → nome', 20: 'pasta → arquivos → repositório → branch → destino → confirmar', 21: 'repositório → branch → pasta local', 22: 'nome → descrição → visibilidade → confirmar', 23: 'repositório → nome → confirmar', 24: 'repositório → pasta → nome', 25: 'repositório → branch → pasta → nome', 26: 'pasta local → nome → confirmar', 27: 'repositório → novo nome → confirmar', 28: 'repositório → branch → novo nome → confirmar', 29: 'repositório → branch → pasta → novo local → confirmar', 30: 'arquivo → novo nome', 31: 'repositório → confirmar', 32: 'repositório → branch → confirmar', 33: 'repositório → pasta → confirmar', 34: 'repositório → branch → pasta → confirmar', 35: 'repositório → branch → arquivo → confirmar', 36: 'arquivo → confirmar', 37: 'pasta local', 38: 'volta ao login', 'documentation': 'abre no navegador'}

class RoundedButton(tk.Canvas):
  def __init__(self, master, text, command, bg="#ffffff", fg=INK, accent="#d6a51e", height=28, **kwargs):
    kwargs.setdefault("width",150)
    super().__init__(master,height=height,highlightthickness=0,bd=0,bg=master.cget("bg"),cursor="hand2",**kwargs)
    self.text,self.command,self.fill,self.fg,self.accent=text,command,bg,fg,accent
    self.original_fill=bg; self.original_fg=fg; self.base_fill=bg; self.base_fg=fg; self.height_px=height; self.enabled=True; self.hovering=False
    self.bind("<Configure>",self.draw); self.bind("<Button-1>",self.click); self.bind("<Enter>",self.hover); self.bind("<Leave>",self.leave)
    self.draw()
  def rounded(self,x1,y1,x2,y2,r,**kw):
    pts=[x1+r,y1,x2-r,y1,x2,y1,x2,y1+r,x2,y2-r,x2,y2,x2-r,y2,x1+r,y2,x1,y2,x1,y2-r,x1,y1+r,x1,y1]
    return self.create_polygon(pts,smooth=True,splinesteps=18,**kw)
  def draw(self,event=None):
    self.delete("all"); w=max(self.winfo_width(),40); h=max(self.winfo_height(),self.height_px)
    try:
      rgb=tuple(int(self.accent[i:i+2],16) for i in (1,3,5))
      shadow="#"+"".join(f"{round(c*.55):02x}" for c in rgb)
    except Exception: shadow="#343a40"
    self.rounded(2,4,w-2,h-1,12,fill=shadow,outline="")
    self.rounded(2,1,w-2,h-4,12,fill=self.fill,outline=self.accent,width=1.5 if self.hovering else 1.1)
    self.create_line(12,2,w-12,2,fill=self.fg,width=1)
    self.create_text(w/2,(h-2)/2,text=self.text,fill=self.fg,font=("DejaVu Sans",9,"bold"),width=max(40,w-16),justify="center")
  def click(self,event=None):
    if self.enabled and callable(self.command): self.command()
  def set_enabled(self,value):
    self.enabled=bool(value); self.hovering=False
    self.itemconfigure("all",state=("normal" if self.enabled else "disabled"))
    if not self.enabled:
      self.base_fill="#e2e8f0"; self.base_fg="#64748b"
    else:
      self.base_fill=self.original_fill; self.base_fg=self.original_fg
    self.fill=self.base_fill; self.fg=self.base_fg; self.draw()
  def hover(self,event=None):
    if not self.enabled: return
    self.hovering=True
    try:
      rgb=tuple(int(self.base_fill[i:i+2],16) for i in (1,3,5))
      self.fill="#"+"".join(f"{round(c+(255-c)*0.10):02x}" for c in rgb)
    except Exception: self.fill="#dbeafe"
    self.draw()
  def leave(self,event=None):
    self.hovering=False; self.fill=self.base_fill; self.fg=self.base_fg; self.draw()

class RoundedScrollbar(tk.Canvas):
  def __init__(self,master,orient,command,bg,trough,thumb,active):
    self.orient=orient; self.command=command; self.trough=trough; self.thumb=thumb; self.active_color=active
    self.first=0.0; self.last=1.0; self.drag_offset=None; self.hovering=False
    size=(14,80) if orient=="vertical" else (80,14)
    super().__init__(master,width=size[0],height=size[1],bg=bg,highlightthickness=0,bd=0,cursor="hand2")
    self.bind("<Configure>",self.draw); self.bind("<Button-1>",self.press); self.bind("<B1-Motion>",self.drag); self.bind("<ButtonRelease-1>",self.release)
    self.bind("<Enter>",self.enter); self.bind("<Leave>",self.leave)
    self.bind("<MouseWheel>",self.wheel); self.bind("<Button-4>",self.wheel); self.bind("<Button-5>",self.wheel)
  def set(self,first,last):
    self.first=max(0.0,min(1.0,float(first))); self.last=max(self.first,min(1.0,float(last))); self.draw()
  def _round(self,x1,y1,x2,y2,r,fill):
    points=(x1+r,y1,x2-r,y1,x2,y1,x2,y1+r,x2,y2-r,x2,y2,x2-r,y2,x1+r,y2,x1,y2,x1,y2-r,x1,y1+r,x1,y1)
    self.create_polygon(points,smooth=True,splinesteps=12,fill=fill,outline="")
  def draw(self,event=None):
    self.delete("all")
    w=max(1,self.winfo_width()); h=max(1,self.winfo_height()); pad=2
    if self.orient=="vertical":
      length=max(1,h-2*pad); track_x=w/2
      self._round(track_x-2,pad,track_x+2,h-pad,2,self.trough)
      start=pad+length*self.first; end=pad+length*self.last
      size=max(24,end-start); start=min(start,h-pad-size); end=min(h-pad,start+size)
      left,right=3,w-3; self._round(left,start,right,max(start+8,end),min((right-left)/2,max(4,(end-start)/2)),self.active_color if self.hovering else self.thumb)
    else:
      length=max(1,w-2*pad); track_y=h/2
      self._round(pad,track_y-2,w-pad,track_y+2,2,self.trough)
      start=pad+length*self.first; end=pad+length*self.last
      size=max(24,end-start); start=min(start,w-pad-size); end=min(w-pad,start+size)
      top,bottom=3,h-3; self._round(start,top,max(start+8,end),bottom,min((bottom-top)/2,max(4,(end-start)/2)),self.active_color if self.hovering else self.thumb)
  def _thumb_bounds(self):
    if self.orient=="vertical":
      length=max(1,self.winfo_height()-4); start=2+length*self.first; end=2+length*self.last; size=max(24,end-start); start=min(start,self.winfo_height()-2-size); return start,start+size
    length=max(1,self.winfo_width()-4); start=2+length*self.first; end=2+length*self.last; size=max(24,end-start); start=min(start,self.winfo_width()-2-size); return start,start+size
  def press(self,event):
    coordinate=event.y if self.orient=="vertical" else event.x
    start,end=self._thumb_bounds()
    if start<=coordinate<=end:
      self.drag_offset=coordinate-start
    else:
      self.command("scroll",-1 if coordinate<start else 1,"pages")
  def drag(self,event):
    if self.drag_offset is None: return
    coordinate=event.y if self.orient=="vertical" else event.x
    dimension=self.winfo_height() if self.orient=="vertical" else self.winfo_width()
    start,end=self._thumb_bounds(); size=end-start; usable=max(1,dimension-4-size)
    fraction=max(0.0,min(1.0,(coordinate-2-self.drag_offset)/usable))
    self.command("moveto",fraction)
  def release(self,event=None): self.drag_offset=None
  def enter(self,event=None): self.hovering=True; self.draw()
  def leave(self,event=None): self.hovering=False; self.draw()
  def wheel(self,event):
    delta=getattr(event,"delta",0); number=getattr(event,"num",0)
    amount=-1 if number==4 or delta>0 else 1
    self.command("scroll",amount,"units")
    return "break"

class HeaderCard(tk.Canvas):
  """Cartão arredondado de tamanho uniforme para o cabeçalho."""
  def __init__(self,master,fill,bg,border,height=84,padding=10,radius=13):
    self.fill=fill; self.border=border; self.height_px=height; self.padding=padding; self.radius=radius
    super().__init__(master,bg=bg,height=height,highlightthickness=0,bd=0)
    self.content=tk.Frame(self,bg=fill,highlightthickness=0,bd=0)
    self.window=self.create_window(padding,padding,window=self.content,anchor="nw")
    self.bind("<Configure>",self.redraw)
  def redraw(self,event=None):
    w=max(1,self.winfo_width()); h=max(self.height_px,self.winfo_height()); r=min(self.radius,w/2,h/2)
    points=[]
    for cx,cy,start in ((r+1,r+1,180),(w-r-1,r+1,270),(w-r-1,h-r-1,0),(r+1,h-r-1,90)):
      for step in range(7):
        angle=math.radians(start+step*15)
        points.extend((cx+r*math.cos(angle),cy+r*math.sin(angle)))
    self.delete("header_card")
    self.create_polygon(points,smooth=False,fill=self.fill,outline=self.border,width=2,tags="header_card")
    self.tag_lower("header_card")
    self.coords(self.window,self.padding,self.padding)
    self.itemconfigure(self.window,width=max(1,w-2*self.padding),height=max(1,h-2*self.padding))

class ModernThemePicker(tk.Canvas):
  def __init__(self,parent,variable,values,palette,command):
    self.variable=variable; self.values=tuple(values); self.palette=palette; self.command=command
    super().__init__(parent,height=38,bg=palette["panel"],highlightthickness=0,bd=0,takefocus=1,cursor="hand2")
    self.bind("<Configure>",self.draw); self.bind("<Button-1>",self.open_menu)
    self.bind("<Return>",self.open_menu); self.bind("<space>",self.open_menu)
    self.bind("<Enter>",self.enter); self.bind("<Leave>",self.leave)
    self.hovering=False
  def set_palette(self,palette):
    self.palette=palette; self.configure(bg=palette["panel"]); self.draw()
  def rounded(self,x1,y1,x2,y2,r,fill,outline,width=1):
    points=[]
    for cx,cy,start in ((x1+r,y1+r,180),(x2-r,y1+r,270),(x2-r,y2-r,0),(x1+r,y2-r,90)):
      for step in range(7):
        angle=math.radians(start+step*15)
        points.extend((cx+r*math.cos(angle),cy+r*math.sin(angle)))
    self.create_polygon(points,smooth=False,fill=fill,outline=outline,width=width)
  def draw(self,event=None):
    if not self.winfo_exists(): return
    p=self.palette; w=max(1,self.winfo_width()); h=max(1,self.winfo_height())
    fill=p["tile"] if self.hovering else p["field"]
    self.delete("all"); self.rounded(1,1,w-1,h-1,10,fill,p["accent"] if self.focus_get() is self else p["border"],1)
    cy=h/2
    self.create_text(14,cy,text=self.variable.get(),fill=p["text"],font=("DejaVu Sans",9,"bold"),anchor="w")
    self.create_text(w-15,cy,text="▾",fill=p["accent"],font=("DejaVu Sans",13,"bold"),anchor="center")
  def enter(self,event=None):
    self.hovering=True; self.draw()
  def leave(self,event=None):
    self.hovering=False; self.draw()
  def open_menu(self,event=None):
    p=self.palette
    menu=tk.Menu(self,tearoff=0,bg=p["panel"],fg=p["text"],activebackground=p["accent"],activeforeground=p["panel"],disabledforeground=p["muted"],relief="flat",borderwidth=1,font=("DejaVu Sans",9,"bold"))
    for name in self.values:
      label=("✓  " if name==self.variable.get() else "    ")+name
      menu.add_command(label=label,command=lambda selected=name:self.select(selected))
    try: menu.tk_popup(self.winfo_rootx(),self.winfo_rooty()+self.winfo_height())
    finally: menu.grab_release()
    return "break"
  def select(self,name):
    self.variable.set(name); self.draw(); self.command()

class FolderTab(RoundedButton):
  """Aba compacta em formato de ficha, com seleção preenchida e evidente."""
  def hover(self,event=None):
    return
  def leave(self,event=None):
    return
  def draw(self,event=None):
    self.delete("all")
    w=max(self.winfo_width(),40); h=max(self.winfo_height(),self.height_px)
    self.configure(bg=self.fill)
    self.create_rectangle(0,0,w,h,fill=self.fill,outline="")
    self.rounded(1,1,w-1,h-1,min(10,h/2,w/2),fill=self.fill,outline=self.accent,width=1)
    self.create_text(w/2,h*.52,text=self.text,fill=self.fg,font=("DejaVu Sans",10,"bold"),width=max(40,w-18),justify="center")

class BrandBanner(tk.Canvas):
  """Faixa gráfica responsiva, sem dependências adicionais."""
  def __init__(self, parent, height=58, version=None, github_style=False):
    self.version = version
    self.github_style = github_style
    super().__init__(parent, height=height, bg="#0d1117", highlightthickness=0)
    self.bind("<Configure>", self.draw)
  def draw_git_mark(self,cx,cy,size,bg,mark_color="#f05032",line_color="#ffffff"):
    half=size*.48
    self.create_polygon(cx,cy-half,cx+half,cy,cx,cy+half,cx-half,cy,fill=mark_color,outline="")
    color=line_color; width=max(2,int(size*.075)); radius=size*.085
    self.create_line(cx-size*.12,cy-size*.22,cx-size*.12,cy+size*.19,fill=color,width=width)
    self.create_line(cx-size*.12,cy-size*.04,cx+size*.20,cy-size*.20,fill=color,width=width)
    for x,y in ((cx-size*.12,cy-size*.22),(cx-size*.12,cy+size*.19),(cx+size*.20,cy-size*.20)):
      self.create_oval(x-radius,y-radius,x+radius,y+radius,fill=color,outline="")
  def draw_github_mark(self,cx,cy,size,bg,mark_color="#f0f6fc"):
    self.create_oval(cx-size/2,cy-size/2,cx+size/2,cy+size/2,fill=mark_color,outline="")
    cut=bg
    points=(cx-size*.30,cy-size*.05,cx-size*.36,cy-size*.36,cx-size*.12,cy-size*.25,
            cx,cy-size*.30,cx+size*.12,cy-size*.25,cx+size*.36,cy-size*.36,
            cx+size*.30,cy-size*.05,cx+size*.30,cy+size*.12,cx+size*.22,cy+size*.25,
            cx+size*.12,cy+size*.29,cx-size*.12,cy+size*.29,cx-size*.22,cy+size*.25,
            cx-size*.30,cy+size*.12)
    self.create_polygon(points,fill=cut,outline="",smooth=True,splinesteps=12)
    self.create_polygon(cx-size*.23,cy+size*.15,cx-size*.34,cy+size*.25,cx-size*.28,cy+size*.37,
                        cx-size*.15,cy+size*.28,fill=cut,outline="",smooth=True,splinesteps=8)
    self.create_polygon(cx+size*.23,cy+size*.15,cx+size*.34,cy+size*.25,cx+size*.28,cy+size*.37,
                        cx+size*.15,cy+size*.28,fill=cut,outline="",smooth=True,splinesteps=8)
  def draw_brand_image(self,name,cx,cy,size):
    try:
      path=Path(__file__).resolve().parent/"branding"/name
      image=tk.PhotoImage(master=self,file=str(path))
      factor=max(1,math.ceil(max(image.width(),image.height())/size))
      if factor>1: image=image.subsample(factor,factor)
      setattr(self,"brand_"+name.replace("-","_").replace(".","_"),image)
      self.create_image(cx,cy,image=image,anchor="center")
      return True
    except (tk.TclError,OSError): return False
  def draw(self, event):
    self.delete("all")
    w, h = max(1, event.width), max(1, event.height)
    if self.github_style:
      theme_name=getattr(self,"theme_name","ModoDark")
      palette=THEMES.get(theme_name)
      if palette is None:
        banner_bg="#0d1117"; banner_fg="#f0f6fc"; subtitle_fg="#9da7b3"; stripe="#f2b33d"; accent2="#58a6ff"
      else:
        banner_bg=palette["base"] if theme_name=="ModoClaro" else palette["panel"]; banner_fg=palette["text"]; subtitle_fg=palette["muted"]
        stripe=palette["gold"]
      self.configure(bg=banner_bg)
      self.create_rectangle(0,0,w,h,fill=banner_bg,outline="")
      compact=getattr(self,"compact",False)
      logo_size=max(30,min(34,int(h*.30))) if compact else max(42,min(56,int(h*.40)))
      title_size=22 if compact else max(38,min(56,int(h*.42)))
      title_font=("DejaVu Sans",title_size,"bold")
      if theme_name=="ModoClaro":
        self.draw_git_mark(max(logo_size*.72,38),h*.43,logo_size,banner_bg)
      elif theme_name=="ModoSombreado":
        if not self.draw_brand_image("git-mark.png",max(logo_size*.72,38),h*.43,logo_size):
          self.draw_git_mark(max(logo_size*.72,38),h*.43,logo_size,banner_bg,"#bdbdbd","#292929")
      elif not self.draw_brand_image("git-mark.png",max(logo_size*.72,38),h*.43,logo_size):
        self.draw_git_mark(max(logo_size*.72,38),h*.43,logo_size,banner_bg)
      github_x=w-max(logo_size*.72,38)
      if theme_name=="ModoClaro":
        if not self.draw_brand_image("github-mark-light.png",github_x,h*.43,logo_size):
          self.draw_github_mark(github_x,h*.43,logo_size,banner_bg,"#24292f")
      elif not self.draw_brand_image("github-mark.png",github_x,h*.43,logo_size):
        self.draw_github_mark(github_x,h*.43,logo_size,banner_bg)
      self.create_line(w*.30,h*.13,w*.70,h*.13,fill=stripe,width=2)
      if compact:
        self.create_text(w/2,h*.43,text="GIT-MENU Desktop",font=title_font,fill=banner_fg,anchor="center",justify="center")
      else:
        self.create_text(w/2,h*.43,text="GIT-MENU Desktop",font=title_font,fill=banner_fg,anchor="center",justify="center",width=max(120,w-80))
      self.create_line(w*.30,h*.73,w*.70,h*.73,fill=stripe,width=2)
      self.create_text(w/2,h*.90,text="GERENCIADOR DE REPOSITÓRIOS GIT / GITHUB",font=("DejaVu Sans",10,"bold"),fill=subtitle_fg,anchor="center")
      return
    mono=getattr(self,"monochrome",False)
    colors = ((224,224,224),(190,190,190),(150,150,150)) if mono else ((255, 217, 75), (255, 154, 38), (240, 80, 50))
    for i in range(100):
      t = i / 99
      a, b, f = (colors[0], colors[1], t*2) if t <= .5 else (colors[1], colors[2], (t-.5)*2)
      color = "#%02x%02x%02x" % tuple(round(x+(y-x)*f) for x,y in zip(a,b))
      self.create_rectangle(i*w/100, 0, (i+1)*w/100+1, h, fill=color, outline="")
    if w >= 320:
      x, y = 28, h/2
      self.create_polygon(x,y-17,x+17,y,x,y+17,x-17,y,fill="#242424" if mono else "#24292f",outline="")
      self.create_line(x-7,y-7,x+7,y+7,x+7,y-5,fill="#e6e6e6" if mono else "#f2b33d",width=2)
      for dx,dy in ((-7,-7),(7,7),(7,-5)):
        self.create_oval(x+dx-3,y+dy-3,x+dx+3,y+dy+3,fill="#e6e6e6" if mono else "#f2b33d",outline="")
    size = min(30 if self.version else 24, max(12, int(w/19)))
    title="GIT-MENU Desktop"
    title_size=size
    try:
      import tkinter.font as tkfont
      title_font=tkfont.Font(root=self,font=("DejaVu Sans",title_size,"bold"))
      while title_font.measure(title)>w-96 and title_size>11:
        title_size-=1; title_font.configure(size=title_size)
    except Exception:
      pass
    title_y=h*.39 if self.version else h/2
    self.create_text(w/2,title_y,text=title,font=("DejaVu Sans",title_size,"bold"),fill="#161616" if mono else "#161b22",anchor="center")
    if self.version:
      subtitle="GERENCIADOR DE REPOSITÓRIOS GITHUB"
      self.create_text(w/2,h*.76,text=subtitle,font=("DejaVu Sans",8,"bold"),fill="#33251c" if not mono else "#222222",anchor="center")
      badge_font=max(9,min(12,int(h/6)))
      badge_width=max(54,len(self.version)*7+18)
      bx=w-badge_width-14; by=(h-26)/2
      self.create_rectangle(bx,by,bx+badge_width,by+26,fill="#242424" if mono else "#24292f",outline="")
      self.create_text(bx+badge_width/2,h/2,text=self.version,font=("DejaVu Sans",badge_font,"bold"),fill="#ffffff" if mono else "#fff1b8")

import sys, time
SESSION_TTL=900

class App:
  def __init__(self,root):
    self.root=root; root.title(TITLE)
    self.theme_name="ModoDark"
    root.configure(bg=BG,highlightthickness=2,highlightbackground=THEMES[self.theme_name]["border"],highlightcolor=THEMES[self.theme_name]["border"])
    sw=root.winfo_screenwidth(); sh=root.winfo_screenheight()
    width=max(1,sw); height=max(1,sh-48)
    x=0; y=max(0,(sh-height)//2)
    root.geometry(f"{width}x{height}+{x}+{y}")
    root.minsize(min(980,sw),min(560,sh))
    self.user=""; self.token=""; self.busy=False; self.proc=None; self.input_queue=None; self.refresh_job=None; self.active_report=None; self.closing=False; self.task_window=None; self.active_task=None; self.next_task=None; self.cancel_event=None; self.session_expiry_job=None; self.multi_select_mode=False; self.multi_select_values=set(); self.multi_marker_widgets=[]
    import tkinter.font as tkfont
    for font_name in ("TkDefaultFont","TkTextFont","TkMenuFont","TkHeadingFont","TkCaptionFont","TkSmallCaptionFont","TkIconFont","TkTooltipFont"):
      try: tkfont.nametofont(font_name).configure(family="DejaVu Sans")
      except tk.TclError: pass
    self.style=ttk.Style(); self.style.configure("TEntry",padding=4)
    self.login_screen()
  def theme_color(self,color,role="background"):
    palette=THEMES[self.theme_name]
    if palette is None: return color
    key=str(color).lower()
    if role=="background": return palette.get(THEME_BG.get(key,"panel"),palette["panel"])
    if role=="border": return palette["border"]
    if role=="text":
      if key in ("#111827","#202a36","#4e6073"):
        return palette["text"] if self.theme_name=="ModoSombreado" else color
      if key=="#315f91": return palette["text"] if self.theme_name=="ModoSombreado" else color
      if key in ("#0972d3","#539fe5","#a78bfa","#2dd4bf","#4ade80","#fbbf24","#fb7185","#94a3b8","#6b5fb5","#007f8b","#1b7f4b","#986400","#c23934","#52657a","#d6a51e","#bd8d22","#e5a72b","#c89b24","#d28a16","#b96520","#8d762e","#c49a00","#aa7d28","#df9b24","#9eaa46","#c97520","#b85b3a","#79735d"):
        return palette["accent"]
      if key=="#ec7211": return palette["gold"]
      if key=="#ff9900": return palette["accent"]
      if key in ("#ff8b85","#ff8b85","#ff8b85"): return "#992e29" if self.theme_name not in ("ModoDark","ModoSombreado") else palette["text"]
      if key in ("#56d364","#56d364"): return "#17643b" if self.theme_name not in ("ModoDark","ModoSombreado") else palette["text"]
      if key in ("#f2b33d","#f2b33d","#f2b33d","#f2b33d","#f2b33d","#f2b33d","#f2b33d"): return palette["gold"]
      if key in ("#9da7b3","#9da7b3","#9da7b3","#8b949e"): return palette["muted"]
      return palette["text"]
    return color
  def apply_theme(self,widget):
    if not widget.winfo_exists(): return
    if isinstance(widget,ttk.Widget):
      for child in widget.winfo_children(): self.apply_theme(child)
      return
    if not hasattr(widget,"_theme_original"):
      config=widget.keys()
      widget._theme_original={k:widget.cget(k) for k in ("background","foreground","highlightbackground","highlightcolor","insertbackground","disabledbackground","disabledforeground") if k in config}
    for key,original in widget._theme_original.items():
      role="border" if key.startswith("highlight") else "text" if key in ("foreground","disabledforeground","insertbackground") else "background"
      themed=self.theme_color(original,role)
      if role=="text" and THEME_BG.get(str(widget._theme_original.get("background","")).lower())=="gold":
        palette=THEMES[self.theme_name]
        if palette is not None: themed="#ffffff" if self.theme_name=="ModoClaro" else palette["base"] if self.theme_name in ("ModoDark","ModoSombreado") else palette["text"]
      widget.configure(**{key:themed})
    if isinstance(widget,HeaderCard):
      widget.fill=self.theme_color(widget.fill)
      widget.border=THEMES[self.theme_name]["border"] if self.theme_name=="ModoClaro" else "#ffffff"
      widget.content.configure(bg=widget.fill)
      widget.redraw()
    if isinstance(widget,RoundedButton):
      if not hasattr(widget,"_theme_button"): widget._theme_button=(widget.original_fill,widget.original_fg,widget.accent)
      fill,fg,accent=widget._theme_button
      widget.original_fill=self.theme_color(fill); widget.original_fg=self.theme_color(fg,"text"); widget.accent=self.theme_color(accent,"border")
      if THEME_BG.get(fill.lower())=="gold":
        palette=THEMES[self.theme_name]
        if palette is not None:
          widget.original_fg="#ffffff" if self.theme_name=="ModoClaro" else palette["base"] if self.theme_name=="ModoSombreado" else "#111827"
      widget.set_enabled(widget.enabled)
    if isinstance(widget,BrandBanner):
      widget.theme_name=self.theme_name
      widget.monochrome=self.theme_name=="ModoDark" or self.theme_name.startswith("Monocromático") or self.theme_name.casefold().startswith("monocromático")
      if widget.winfo_width()>1: widget.draw(type("Size",(),{"width":widget.winfo_width(),"height":widget.winfo_height()})())
    for child in widget.winfo_children(): self.apply_theme(child)
  def set_theme_foreground(self,widget,color):
    if hasattr(widget,"_theme_original"): widget._theme_original["foreground"]=color
    widget.configure(fg=self.theme_color(color,"text"))
  def build_output_palette(self):
    palette=THEMES[self.theme_name]
    if palette is None:
      return {"canvas":"#0d1117","surface":"#111b2b","heading":"#172a3f","heading_text":"#ffffff","row_a":"#111b2b","row_b":"#182638","section":"#1b2c40","text":"#ffd866","muted":"#f2b33d","placeholder":"#172033","placeholder_text":"#ffd866","badge":"#f2b33d","badge_text":"#10151c"}
    edge="#8294a8" if self.theme_name=="ModoClaro" else "#666666" if self.theme_name=="ModoSombreado" else "#7188a0"
    repo_bg=palette["tile"]
    repo_fg=palette["text"]
    heading=palette["info"]
    badge_fg=palette["base"] if self.theme_name in ("ModoDark","ModoSombreado") else "#ffffff"
    return {"canvas":palette["base"],"surface":palette["panel"],"heading":heading,"heading_text":palette["text"],"row_a":palette["panel"],"row_b":palette["alt"],"section":palette["tile"],"text":palette["text"],"muted":palette["muted"],"placeholder":palette["field"],"placeholder_text":palette["text"],"badge":palette["gold"],"badge_text":badge_fg,"border":edge,"accent":palette["gold"],"good":palette["good"],"bad":palette["bad"],"warn":palette["warn"],"repo":palette["gold"],"repo_badge":repo_bg,"repo_badge_text":repo_fg}
  def change_theme(self,event=None):
    name=self.theme_var.get()
    if name not in THEMES: return
    self.theme_name=name
    self.output_palette=self.build_output_palette()
    self.apply_theme(self.root)
    self.refresh_output_card_edges()
    self.style_folder_tabs()
    if getattr(self,"active_task",None) in getattr(self,"action_rows",{}): self.style_action_row(self.active_task,False)
    palette=THEMES[self.theme_name]
    if palette is not None:
      self.style.configure("TEntry",fieldbackground=palette["field"],foreground=palette["text"],background=palette["panel"])
    picker=getattr(self,"theme_picker",None)
    if isinstance(picker,ModernThemePicker): picker.set_palette(palette)
    if getattr(self,"active_task",None) is None and getattr(self,"menu_shell_ready",False):
      self.menu_shell_ready=False
      self.menu_screen()
      return
    if picker is not None and picker.winfo_exists(): self.root.focus_set()
  def refresh_output_card_edges(self):
    body=getattr(self,"output_body",None)
    if body is None or not body.winfo_exists(): return
    edge=self.output_palette.get("border",THEMES[self.theme_name]["border"])
    def visit(parent):
      for child in parent.winfo_children():
        if getattr(child,"_output_card",False): child.configure(bg=edge)
        visit(child)
    visit(body)
  def clear(self):
    if self.refresh_job:
      try: self.root.after_cancel(self.refresh_job)
      except Exception: pass
      self.refresh_job=None
    for w in self.root.winfo_children(): w.destroy()
    self.root.grid_columnconfigure(0,weight=1)
    for r in range(6): self.root.grid_rowconfigure(r,weight=0,minsize=0)
  def set_login_status(self,text,color="#b91c1c"):
    if hasattr(self,"login_status") and self.login_status.winfo_exists(): self.login_status.config(text=text,fg=color)
  def login_screen(self):
    login_bg="#11130f"; login_panel="#1b1d18"; login_surface="#262820"; login_accent="#f2b33d"
    self.clear(); self.root.configure(bg=login_bg); outer=tk.Frame(self.root,bg=login_bg,padx=12,pady=10); outer.pack(fill="both",expand=True)
    self.style.configure("TEntry",fieldbackground="#171912",foreground="#eeeede",background=login_panel,padding=7)
    outer.grid_columnconfigure(0,weight=1); outer.grid_rowconfigure(0,weight=1); outer.grid_rowconfigure(2,weight=1)
    panel_width=min(900,max(650,self.root.winfo_screenwidth()-72))
    panel=tk.Frame(outer,bg=login_panel,highlightbackground=login_accent,highlightthickness=1,padx=32,pady=22,width=panel_width); panel.grid(row=1,column=0)
    login_banner=BrandBanner(panel,height=96,github_style=True); login_banner.theme_name="ModoDark"; login_banner.compact=True; login_banner.pack(fill="x",pady=(0,8))
    left_art=tk.Canvas(outer,bg=login_bg,highlightthickness=0)
    right_art=tk.Canvas(outer,bg=login_bg,highlightthickness=0)
    def draw_sides(event=None):
      if not outer.winfo_exists(): return
      gap=min(panel.winfo_x(),outer.winfo_width()-panel.winfo_x()-panel.winfo_width())
      if gap < 60:
        left_art.place_forget(); right_art.place_forget(); return
      w=min(170,gap-12); h=min(180,panel.winfo_height())
      y=panel.winfo_y()+(panel.winfo_height()-h)//2
      for art,x in ((left_art,(gap-w)//2),(right_art,panel.winfo_x()+panel.winfo_width()+(gap-w)//2)):
        art.place(x=x,y=y,width=w,height=h); art.delete("all")
      r=min(w*.34,h*.26); cx,cy=w/2,h*.39
      left_art.create_polygon(cx,cy-r,cx+r,cy,cx,cy+r,cx-r,cy,fill=login_accent,outline="")
      left_art.create_line(cx-r*.42,cy-r*.42,cx+r*.4,cy+r*.4,cx+r*.4,cy-r*.3,fill="#111827",width=3)
      for dx,dy in ((-.42,-.42),(.4,.4),(.4,-.3)):
        x0,y0=cx+dx*r,cy+dy*r
        left_art.create_oval(x0-4,y0-4,x0+4,y0+4,fill="#111827",outline="")
      left_art.create_text(cx,cy+r+22,text="Git",font=("DejaVu Sans",max(9,int(r*.43)),"bold"),fill=login_accent)
      right_art.create_oval(cx-r,cy-r,cx+r,cy+r,fill="#e7eef7",outline="")
      right_art.create_oval(cx-r*.56,cy-r*.44,cx+r*.56,cy+r*.46,fill=login_bg,outline="")
      for dx in (-1,1):
        right_art.create_polygon(cx+dx*r*.53,cy-r*.12,cx+dx*r*.48,cy-r*.66,cx+dx*r*.08,cy-r*.39,fill=login_bg,outline="")
      right_art.create_text(cx,cy+r+22,text="GitHub",font=("DejaVu Sans",max(9,int(r*.35)),"bold"),fill="#e7eef7")
    outer.bind("<Configure>",lambda e:outer.after_idle(draw_sides))
    panel.bind("<Configure>",lambda e:outer.after_idle(draw_sides))

    tk.Label(panel,text="GERENCIADOR DE REPOSITÓRIOS GITHUB",font=("DejaVu Sans",9,"bold"),bg=login_panel,fg="#e7eef7").pack(pady=(0,12))
    form=tk.Frame(panel,bg=login_panel); form.pack(anchor="center")
    tk.Label(form,text="Usuário GitHub",bg=login_panel,fg="#e7eef7").grid(row=0,column=0,sticky="w",pady=5)
    self.user_var=tk.StringVar(); self.user_entry=ttk.Entry(form,textvariable=self.user_var,width=34); self.user_entry.grid(row=0,column=1,padx=(12,0),pady=5)
    tk.Label(form,text="Personal Access Token (PAT)",bg=login_panel,fg="#e7eef7").grid(row=1,column=0,sticky="w",pady=5)
    self.token_var=tk.StringVar(); self.token_entry=ttk.Entry(form,textvariable=self.token_var,show="•",width=34); self.token_entry.grid(row=1,column=1,padx=(12,0),pady=5)
    self.user_entry.bind("<Return>",lambda e:self.token_entry.focus_set())
    self.token_entry.bind("<Return>",lambda e:self.login())
    self.user_entry.bind("<FocusIn>",lambda e:self.user_entry.icursor(tk.END),add="+")
    self.token_entry.bind("<FocusIn>",lambda e:self.token_entry.icursor(tk.END),add="+")
    self.user_entry.bind("<Tab>",lambda e:(self.token_entry.focus_set(),self.token_entry.icursor(tk.END),"break")[2])
    self.token_entry.bind("<Shift-Tab>",lambda e:(self.user_entry.focus_set(),self.user_entry.icursor(tk.END),"break")[2])
    guide=tk.Frame(panel,bg=login_surface,highlightbackground="#2e435c",highlightthickness=1,padx=12,pady=9)
    guide.pack(fill="x",pady=(8,6))
    tk.Label(guide,text="COMO OBTER SUA CHAVE PAT (PASSO A PASSO)",bg=login_surface,fg=login_accent,font=("DejaVu Sans",9,"bold"),anchor="w").pack(fill="x",pady=(0,4))
    steps=(
      "1. Acesse github.com e entre na sua conta.",
      "2. Clique na foto do perfil (canto superior direito) > Settings.",
      "3. No menu lateral, abra Developer settings > Personal access tokens > Fine-grained tokens.",
      "4. Clique em Generate new token; informe um nome e uma validade.",
      "5. Em Resource owner, selecione sua conta. Em Repository access, escolha Only select repositories e marque os repositórios que o programa usará (ou All repositories, se realmente necessário).",
      "6. Em Repository permissions, configure Contents = Read and write e Metadata = Read-only. Para criar repositórios, o PAT precisa de Repository creation = Write ou Administration = Read and write, conforme disponível. Excluir ou administrar exige permissões próprias.",
      "7. Clique em Generate token e copie o valor imediatamente. O GitHub não o exibirá novamente.",
      "8. Cole o PAT no campo acima e clique em ENTRAR. O token permanece somente em memória. A sessão expira após 15 minutos; SAIR encerra-a imediatamente.",
    )
    for step in steps:
      row=tk.Frame(guide,bg=login_surface,highlightbackground="#354239",highlightthickness=1,padx=8,pady=4); row.pack(fill="x",anchor="w",pady=2)
      tk.Label(row,text=step,bg=login_surface,fg="#e7eef7",font=("DejaVu Sans",8),justify="left",anchor="w",wraplength=710).pack(fill="x",expand=True)
    pat_url="https://github.com/settings/tokens"
    link=tk.Label(guide,text="CRIAR TOKEN PAT NO GITHUB:  "+pat_url,bg=login_surface,fg=login_accent,font=("DejaVu Sans",8,"underline"),cursor="hand2",anchor="w")
    link.pack(fill="x",pady=(5,0)); link.bind("<Button-1>",lambda e: webbrowser.open(pat_url))
    tk.Label(panel,text="O PAT é uma credencial sensível. Nunca o compartilhe nem o envie em mensagens.",bg=login_panel,fg="#ff8b85",font=("DejaVu Sans",8,"bold"),wraplength=560).pack(pady=5)
    RoundedButton(panel,"ENTRAR",self.login,bg=login_accent,fg="#171912",accent=login_accent,height=38,width=190).pack(pady=5)
    self.login_status=tk.Label(panel,text="",bg=login_panel,fg="#ff8b85",wraplength=460,justify="center"); self.login_status.pack(pady=(5,0))
    self.user_entry.focus_set()
  def login(self):
    user=self.user_var.get().strip(); token=self.token_var.get().strip()
    if not user or not token: self.set_login_status("Informe o usuário e o token PAT."); return
    self.set_login_status("Validando credenciais…","#e2e8f0"); self.root.update_idletasks()
    req=urllib.request.Request("https://api.github.com/user",headers={"Accept":"application/vnd.github+json","Authorization":"Bearer "+token,"X-GitHub-Api-Version":"2022-11-28"})
    try:
      class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, headers, newurl):
          return None
      with urllib.request.build_opener(NoRedirect()).open(req,timeout=20) as r: data=json.loads(r.read().decode())
      if data.get("login","").lower()!=user.lower(): raise ValueError("O usuário informado não corresponde ao usuário autenticado pelo token.")
    except Exception as e:
      self.set_login_status("Falha no login/token: "+redact(str(e),token)); return
    self.user=data["login"]; self.token=token; self.token_var.set("")
    if self.session_expiry_job:
      try: self.root.after_cancel(self.session_expiry_job)
      except tk.TclError: pass
    self.session_expiry_job=self.root.after(SESSION_TTL*1000,self.close)
    self.menu_screen()
  def bind_row_hover(self,row,*widgets):
    def enter(event=None):
      row.configure(highlightthickness=2,highlightbackground=self.theme_color("#f2b33d","border"),highlightcolor=self.theme_color("#f2b33d","border"))
    def leave(event=None):
      row.configure(highlightthickness=0)
    for widget in (row,)+widgets:
      widget.bind("<Enter>",enter,add="+")
      widget.bind("<Leave>",leave,add="+")
  def make_card(self,parent,name,color,items):
    rgb=tuple(int(color[i:i+2],16)/255 for i in (1,3,5))
    _h,_s,v=colorsys.rgb_to_hsv(*rgb)
    accent=CATEGORY_COLORS.get(name,"#f2b33d")
    surface="#161b22"
    tile="#21262d"
    heading_bg=accent
    heading_fg="#10151c"
    box=tk.Frame(parent,bg=surface,highlightbackground=accent,highlightthickness=1,padx=4,pady=5)
    title=tk.Frame(box,bg=heading_bg,highlightbackground=accent,highlightthickness=1,height=44)
    title.pack(fill="x",pady=(0,5)); title.pack_propagate(False)
    tl=tk.Label(title,text=name,bg=heading_bg,fg=heading_fg,font=("DejaVu Sans",10,"bold"),padx=3,pady=2,anchor="center",justify="center",wraplength=100)
    tl.pack(fill="both",expand=True)
    for local_number,(n,label) in enumerate(items,1):
      line=tk.Frame(box,bg=surface,highlightthickness=0); line.pack(fill="both",expand=True,pady=1)
      number=tk.Label(line,text=f"{local_number:02d}",bg=accent,fg="#10151c",font=("DejaVu Sans",11,"bold"),width=3,pady=3)
      number.pack(side="left",fill="y",padx=(0,3))
      button=RoundedButton(line,text=label,command=lambda c=name,i=local_number:self.dispatch_category_task(c,i),bg=tile,fg="#e6edf3",accent="#30363d",height=30,width=20)
      button.pack(side="left",fill="both",expand=True)
      number.bind("<Button-1>",lambda e,c=name,i=local_number:self.dispatch_category_task(c,i)); self.bind_row_hover(line,number,button)
    box.bind("<Configure>",lambda e,t=tl:t.config(wraplength=max(60,e.width-24)))
    return box
  def current_local_directory(self):
    config_root=Path.home()/".config"
    config_file=config_root/"github-manager"/"current-directory"
    try:
      candidate=Path(config_file.read_text(encoding="utf-8").strip()).expanduser()
      if candidate.is_dir(): return str(candidate.resolve())
    except Exception:
      pass
    return str(Path.cwd())
  def make_info_card(self,parent):
    dark="#172033"
    box=tk.Frame(parent,bg="#e8eef7",highlightbackground="#64748b",highlightthickness=2,padx=6,pady=5)
    title=tk.Frame(box,bg=dark,highlightbackground="#ffffff",highlightthickness=1,height=44)
    title.pack(fill="x",pady=(0,5)); title.pack_propagate(False)
    tl=tk.Label(title,text="CENTRAL DE INFORMAÇÕES",bg=dark,fg="#ffffff",font=("DejaVu Sans",9,"bold"),padx=3,pady=2,anchor="center",justify="center",wraplength=100)
    tl.pack(fill="both",expand=True)
    details=[
      ("FLUXO", "Escolha uma tarefa; perguntas e resultados aparecem nesta janela."),
      ("SEGURANÇA", "O PAT fica em memória por até 15 minutos após o fechamento. Não o compartilhe."),
      ("DIRETÓRIO LOCAL ATUAL", self.current_local_directory()),
      ("LICENÇA APLICADA", LICENSE_NAME+". "+LICENSE_DETAIL),
      ("COMPONENTES DE TERCEIROS", THIRD_PARTY),
    ]
    wrap_labels=[tl]
    for heading,content in details:
      tk.Label(box,text=heading,bg="#e8eef7",fg="#173b75",font=("DejaVu Sans",8,"bold"),anchor="w").pack(fill="x",pady=(4,0))
      value=tk.Label(box,text=content,bg="#e8eef7",fg="#24344d",font=("DejaVu Sans",8),anchor="w",justify="left",wraplength=110)
      value.pack(fill="x",anchor="w"); wrap_labels.append(value)
      if heading=="DIRETÓRIO LOCAL ATUAL": self.directory_value=value
    box.bind("<Configure>",lambda e,ls=wrap_labels:[l.config(wraplength=max(60,e.width-24)) for l in ls])
    return box
  def refresh_local_directory(self):
    self.refresh_job=None
    if hasattr(self,"directory_value") and self.directory_value.winfo_exists():
      self.directory_value.config(text=self.current_local_directory())
      self.refresh_job=self.root.after(1500,self.refresh_local_directory)
  def category_label(self,name):
    return {"CONSULTAR":"CONSULTAR","COMPARAR / MOVER":"COMPARAR · MOVER","ENVIAR ARQUIVOS":"ENVIAR","CRIAR":"CRIAR","RENOMEAR":"RENOMEAR","EXCLUIR":"EXCLUIR","MUDAR pasta / LOGOFF":"PREFERÊNCIAS"}[name]
  def local_task_number(self,n,category=None):
    category=category or self.selected_category
    return next((index for index,(backend,_) in enumerate(TASKS[category][1],1) if backend==n),n)
  def category_accent(self,name=None):
    if self.theme_name=="ModoDark": return THEMES[self.theme_name]["gold"]
    if self.theme_name=="ModoSombreado": return CATEGORY_COLORS_GRAY.get(name,"#bdbdbd")
    return CATEGORY_COLORS.get(name,THEMES[self.theme_name]["gold"])
  def badge_text_color(self):
    color=THEMES[self.theme_name]["gold"]
    try:
      red,green,blue=(int(color[i:i+2],16) for i in (1,3,5))
      return "#202a36" if (red*299+green*587+blue*114)/1000>145 else "#ffffff"
    except (TypeError,ValueError): return "#202a36"
  def category_accent_text(self,name=None):
    color=self.category_accent(name)
    try:
      red,green,blue=(int(color[i:i+2],16) for i in (1,3,5))
      return "#202a36" if (red*299+green*587+blue*114)/1000>145 else "#ffffff"
    except (TypeError,ValueError): return "#ffffff"
  def tab_summary(self):
    count=len(TASKS[self.selected_category][1])
    if self.selected_category=="MUDAR pasta / LOGOFF": return f"{count+1} opções ({count} menus + documentação)"
    return f"{count} opções"
  def show_category_intro(self,parent):
    palette=THEMES[self.theme_name]
    name=self.selected_category
    guides={
      "CONSULTAR":"Veja repositórios, branches, arquivos, commits e informações da conta.",
      "COMPARAR / MOVER":"Compare arquivo local com remoto, copie arquivos locais e mova arquivos entre repositórios, branches e pastas.",
      "ENVIAR ARQUIVOS":"Envie ou mova arquivos em lote, baixe arquivos e README ou clone repositórios.",
      "CRIAR":"Crie repositórios, branches e pastas locais ou remotas.",
      "RENOMEAR":"Renomeie repositórios, branches, pastas e arquivos locais.",
      "EXCLUIR":"Exclua itens remotos ou mova arquivos locais para a lixeira.",
      "MUDAR pasta / LOGOFF":"Escolha a pasta local, troque o usuário GitHub ou abra a documentação.",
    }
    description=guides.get(name,"Escolha uma ação para ver os detalhes.")
    accent=self.category_accent(name)
    card=tk.Frame(parent,bg=palette["panel"],highlightbackground=palette["border"],highlightthickness=1,padx=16,pady=6)
    card.grid(row=0,column=0,sticky="nsew",padx=0,pady=5)
    card.grid_columnconfigure(0,weight=1)
    tk.Frame(card,bg=palette["gold"],height=4).grid(row=0,column=0,sticky="ew",pady=(0,10))
    tk.Label(card,text=self.category_label(name),bg=palette["panel"],fg=palette["text"],font=("DejaVu Sans",20,"bold"),anchor="w").grid(row=1,column=0,sticky="ew")
    description_label=tk.Label(card,text=description,bg=palette["panel"],fg=palette["muted"],font=("DejaVu Sans",11),anchor="w",justify="left",wraplength=1200)
    description_label.grid(row=2,column=0,sticky="ew",pady=(2,6))
    actions=list(TASKS[name][1])
    if name=="MUDAR pasta / LOGOFF": actions.append(("documentation","Abrir documentação do programa"))
    action_count=len(actions)
    tk.Label(card,text=self.tab_summary().upper(),bg=palette["panel"],fg=palette["accent"],font=("DejaVu Sans",9,"bold"),anchor="w").grid(row=3,column=0,sticky="ew",pady=(0,7))
    action_grid=tk.Frame(card,bg=palette["panel"])
    action_grid.grid(row=4,column=0,sticky="ew")
    for column in (0,1): action_grid.grid_columnconfigure(column,weight=1,uniform="actions")
    rows=(action_count+1)//2
    for index,(task,action_text) in enumerate(actions):
      action_line=tk.Frame(action_grid,bg=palette["tile"],highlightbackground=palette["border"],highlightthickness=1,padx=6,pady=2)
      action_line.grid(row=index%rows,column=index//rows,sticky="nsew",padx=3,pady=2); action_line.grid_columnconfigure(1,weight=1)
      badge=tk.Label(action_line,text=f"{index+1}",bg=palette["gold"],fg="#111827",font=("DejaVu Sans",9,"bold"),width=3,pady=3); badge.grid(row=0,column=0,rowspan=2,sticky="n",padx=(0,8))
      action_label=tk.Label(action_line,text=action_text,bg=palette["tile"],fg=palette["text"],font=("DejaVu Sans",10,"bold"),anchor="w",justify="left"); action_label.grid(row=0,column=1,sticky="ew")
      flow_label=tk.Label(action_line,text=TASK_FLOWS[task],bg=palette["tile"],fg=palette["muted"],font=("DejaVu Sans",9),anchor="w",justify="left"); flow_label.grid(row=1,column=1,sticky="ew")
      action_line.bind("<Configure>",lambda e,labels=(action_label,flow_label):[label.configure(wraplength=max(120,e.width-70)) for label in labels])
      for widget in (action_line,badge,action_label,flow_label):
        widget.configure(cursor="hand2"); widget.bind("<Button-1>",lambda e,t=task:self.dispatch_menu_task(t))
    card.bind("<Configure>",lambda e,labels=(description_label,):[label.configure(wraplength=max(160,e.width-12)) for label in labels])
  def style_folder_tabs(self):
    palette=THEMES[self.theme_name]
    buttons=getattr(self,"tab_buttons",{})
    if buttons:
      next(iter(buttons.values())).master.configure(bg=palette["base"])
    for name,button in buttons.items():
      active=name==self.selected_category
      button.active=active
      button.selected_fill=self.category_accent(name)
      button.original_fill=palette["gold"] if active else palette["panel"]
      button.original_fg=self.badge_text_color() if active else palette["text"]
      button.accent=palette["gold"] if active else palette["border"]
      button.set_enabled(True)
  def draw_tabs(self,parent):
    palette=THEMES[self.theme_name]
    bar=tk.Frame(parent,bg=palette["base"],padx=0,pady=0)
    self.tab_buttons={}
    for i,name in enumerate(TASKS):
      bar.grid_columnconfigure(i,weight=1,uniform="tabs")
      active=name==self.selected_category
      button=FolderTab(bar,self.category_label(name),lambda c=name:self.select_category(c),bg=palette["panel"],fg=palette["text"],accent=palette["border"],height=42,width=100)
      button.active=active; button.selected_fill=self.category_accent(name)
      button.original_fill=palette["gold"] if active else palette["panel"]
      button.original_fg=self.badge_text_color() if active else palette["text"]
      button.grid(row=0,column=i,sticky="nsew",padx=0,pady=0)
      self.tab_buttons[name]=button
    return bar
  def menu_screen(self):
    self.task_window=None; self.active_task=None
    self.selected_category=getattr(self,"selected_category","CONSULTAR")
    action_count=sum(len(actions) for _color,actions in TASKS.values())
    reusable=bool(getattr(self,"menu_shell_ready",False) and getattr(self,"menu_header",None) is not None and self.menu_header.winfo_exists())
    previous_body=getattr(self,"menu_body",None) if reusable else None
    if reusable:
      self.style_folder_tabs()
    else:
      self.menu_shell_ready=False
      self.clear(); palette=THEMES[self.theme_name]; self.root.configure(bg=palette["gold"],highlightthickness=0)
      self.root.grid_columnconfigure(0,weight=1); self.root.grid_rowconfigure(0,weight=1)
      face=tk.Frame(self.root,bg=palette["gold"],padx=3,pady=3,bd=0,highlightthickness=0)
      face.grid(row=0,column=0,sticky="nsew"); face.grid_columnconfigure(0,weight=1); face.grid_rowconfigure(1,weight=1)
      self.menu_face=face
      header=tk.Frame(face,bg=palette["base"],padx=0,pady=0,bd=0,highlightthickness=0)
      header.grid(row=0,column=0,sticky="ew",padx=0,pady=(0,4)); header.grid_columnconfigure(0,weight=1)
      self.menu_header=header
      banner=BrandBanner(header,height=132,github_style=True)
      banner.theme_name=self.theme_name
      banner.monochrome=self.theme_name=="ModoDark" or self.theme_name.startswith("Monocromático") or self.theme_name.casefold().startswith("monocromático")
      banner.grid(row=0,column=0,sticky="ew")
      info=tk.Frame(header,bg=palette["base"],padx=10,pady=8)
      info.grid(row=1,column=0,sticky="ew",pady=(0,0))
      for i in range(4): info.grid_columnconfigure(i,weight=1,uniform="header_info")
      info.grid_rowconfigure(0,minsize=88)
      identity=HeaderCard(info,fill=palette["panel"],bg=palette["base"],border="#ffffff",height=88,padding=12,radius=12)
      identity.grid(row=0,column=0,sticky="nsew",padx=5)
      tk.Frame(identity.content,bg=palette["gold"],height=3,width=30).pack(anchor="center",pady=(0,6))
      tk.Label(identity.content,text="GITHUB WORKSPACE",bg=palette["panel"],fg=palette["accent"],font=("DejaVu Sans",9,"bold"),anchor="center",justify="center").pack(fill="x")
      self.header_count=tk.Label(identity.content,text="",bg=palette["panel"],fg=palette["text"],font=("DejaVu Sans",10,"bold"),anchor="w",padx=3); self.header_count.pack(fill="x",pady=(3,0))
      theme_box=HeaderCard(info,fill=palette["panel"],bg=palette["base"],border="#ffffff",height=88,padding=12,radius=12)
      theme_box.grid(row=0,column=1,sticky="nsew",padx=5)
      tk.Frame(theme_box.content,bg=palette["gold"],height=3,width=30).pack(anchor="center",pady=(0,4))
      tk.Label(theme_box.content,text="PREFERÊNCIAS DE EXIBIÇÃO",bg=palette["panel"],fg=palette["accent"],font=("DejaVu Sans",9,"bold"),anchor="center",justify="center").pack(fill="x",pady=(0,3))
      self.theme_var=tk.StringVar(value=self.theme_name)
      theme_actions=tk.Frame(theme_box.content,bg=palette["panel"]); theme_actions.pack(fill="x",expand=True)
      self.theme_picker=ModernThemePicker(theme_actions,self.theme_var,tuple(THEMES),palette,self.change_theme)
      self.theme_picker.pack(fill="x",expand=True)
      suggestions=HeaderCard(info,fill=palette["panel"],bg=palette["base"],border="#ffffff",height=88,padding=12,radius=12)
      suggestions.grid(row=0,column=2,sticky="nsew",padx=5)
      tk.Frame(suggestions.content,bg=palette["gold"],height=3,width=30).pack(anchor="center",pady=(0,4))
      tk.Label(suggestions.content,text="CONTATO E SUGESTÕES",bg=palette["panel"],fg=palette["accent"],font=("DejaVu Sans",9,"bold"),anchor="center",justify="center").pack(fill="x",pady=(0,3))
      RoundedButton(suggestions.content,"ENVIAR SUGESTÕES",self.open_suggestions,bg=palette["gold"],fg="#111827",accent=palette["gold"],height=28,width=170).pack(anchor="center")
      account=HeaderCard(info,fill=palette["panel"],bg=palette["base"],border="#ffffff",height=88,padding=12,radius=12)
      account.grid(row=0,column=3,sticky="nsew",padx=5)
      tk.Frame(account.content,bg=palette["gold"],height=3,width=30).pack(anchor="center",pady=(0,4))
      account_row=tk.Frame(account.content,bg=palette["panel"]); account_row.pack(fill="both",expand=True)
      tk.Label(account_row,text=f"CONECTADO  {self.user}",bg=palette["panel"],fg=palette["text"],font=("DejaVu Sans",9,"bold"),anchor="e",justify="right",wraplength=180,padx=3).pack(side="left",fill="both",expand=True,padx=(0,8))
      RoundedButton(account_row,"SAIR",self.close,bg=palette["gold"],fg="#111827",accent=palette["gold"],height=34,width=82).pack(side="right",pady=4)
      lower=tk.Frame(face,bg=palette["base"],padx=0,pady=0,bd=0,highlightthickness=0)
      lower.grid(row=1,column=0,sticky="nsew",padx=0,pady=0); lower.grid_columnconfigure(0,weight=1); lower.grid_rowconfigure(0,weight=1)
      content=tk.Frame(lower,bg=palette["base"],bd=0,highlightthickness=0); content.grid(row=0,column=0,sticky="nsew"); content.grid_columnconfigure(0,weight=1); content.grid_rowconfigure(1,weight=1)
      self.menu_content=content
      self.draw_tabs(content).grid(row=0,column=0,sticky="ew",padx=0,pady=0)
      footer=tk.Frame(content,bg=palette["tile"],highlightbackground=palette["border"],highlightthickness=1,padx=10,pady=5)
      footer.grid(row=2,column=0,sticky="ew",padx=0,pady=(2,4)); footer.grid_columnconfigure(0,weight=1,uniform="footer_info"); footer.grid_columnconfigure(1,weight=2,uniform="footer_info"); footer.grid_columnconfigure(2,weight=2,uniform="footer_info")
      tk.Label(footer,text="GIT-MENU DESKTOP  ·  LICENÇA MIT",bg=palette["tile"],fg=palette["accent"],font=("DejaVu Sans",8,"bold"),anchor="w").grid(row=0,column=0,sticky="ew",padx=(2,8))
      tk.Label(footer,text="© 2026 Everaldo Costa Silva  ·  Gerenciador de repositórios Git e GitHub",bg=palette["tile"],fg=palette["text"],font=("DejaVu Sans",8),anchor="center").grid(row=0,column=1,sticky="ew",padx=8)
      self.footer_count=tk.Label(footer,text="",bg=palette["tile"],fg=palette["muted"],font=("DejaVu Sans",8),anchor="e"); self.footer_count.grid(row=0,column=2,sticky="ew",padx=(8,2))
      tk.Frame(footer,bg=palette["gold"],height=2).grid(row=1,column=0,columnspan=3,sticky="ew",pady=(5,0))
      self.menu_shell_ready=True
    palette=THEMES[self.theme_name]
    self.header_count.configure(text=f"{self.category_label(self.selected_category)}: {self.tab_summary().split(' (')[0]}")
    self.footer_count.configure(text=f"{action_count} menus no total  ·  nesta aba: {self.tab_summary()}")
    items=TASKS[self.selected_category][1]
    if self.selected_category=="MUDAR pasta / LOGOFF": items=[*items,("documentation","Abrir documentação do programa")]
    import tkinter.font as tkfont
    menu_font=tkfont.Font(root=self.root,font=("DejaVu Sans",9,"bold"))
    sidebar_width=max(218,max(menu_font.measure(text) for _,text in items)+58)
    body=tk.Frame(self.menu_content,bg=palette["base"],bd=0,highlightthickness=0); body.grid(row=1,column=0,sticky="nsew",padx=0,pady=0); body.grid_columnconfigure(0,weight=0,minsize=sidebar_width); body.grid_columnconfigure(1,weight=1); body.grid_rowconfigure(0,weight=1)
    self.menu_body=body
    rail=tk.Frame(body,bg=palette["panel"],highlightthickness=0,padx=0,pady=5); rail.grid(row=0,column=0,sticky="nsew",padx=0); rail.grid_columnconfigure(0,weight=1)
    rail.grid_rowconfigure(0,weight=1)
    action_list=tk.Frame(rail,bg=palette["panel"]); action_list.grid(row=0,column=0,sticky="nsew"); action_list.grid_columnconfigure(0,weight=1)
    def fit_action_list(event=None,container=action_list):
      for _,(_,_,label) in getattr(self,"action_rows",{}).items(): label.configure(wraplength=0)
    action_list.bind("<Configure>",fit_action_list)
    self.action_rows={}
    for local,(backend,text) in enumerate(items,1):
      row=tk.Frame(action_list,bg=palette["tile"],highlightbackground=palette["border"],highlightthickness=0,padx=2,pady=5)
      row.grid(row=local-1,column=0,sticky="ew",pady=1); row.grid_columnconfigure(1,weight=1)
      badge=tk.Label(row,text=f"{local}",bg=palette["gold"],fg=self.badge_text_color(),font=("DejaVu Sans",9,"bold"),width=3,padx=1,pady=3,anchor="center"); badge.grid(row=0,column=0,sticky="nw",padx=(0,5))
      name=tk.Label(row,text=text,bg=palette["tile"],fg=palette["text"],font=("DejaVu Sans",9,"bold"),anchor="w",justify="left",wraplength=0,padx=3,pady=2); name.grid(row=0,column=1,sticky="ew")
      self.action_rows[backend]=(row,badge,name)
      for widget in (row,badge,name):
        widget.bind("<Button-1>",lambda e,task=backend:self.dispatch_menu_task(task))
        widget.bind("<Enter>",lambda e,task=backend:self.style_action_row(task,True))
        widget.bind("<Leave>",lambda e,task=backend:self.style_action_row(task,False))
    visual=tk.Frame(body,bg=palette["base"],highlightthickness=0); visual.grid(row=0,column=1,sticky="nsew"); visual.grid_columnconfigure(0,weight=1); visual.grid_rowconfigure(0,weight=1)
    self.visual_panel=visual
    self.show_category_intro(visual)
    if getattr(self,"last_report_directory",None):
      statusbar=tk.Frame(visual,bg=palette["tile"],padx=7,pady=4); statusbar.grid(row=2,column=0,sticky="ew",padx=0,pady=(3,4))
      self.status=tk.Label(statusbar,text="",bg=palette["tile"],fg=palette["muted"],font=("DejaVu Sans",8,"bold"),anchor="w"); self.status.pack(side="left",fill="x",expand=True)
      report_group=tk.Frame(statusbar,bg=palette["tile"]); report_group.pack(side="right")
      tk.Label(report_group,text="Abrir:",bg=palette["tile"],fg=palette["muted"],font=("DejaVu Sans",8,"bold")).pack(side="left",padx=(0,4))
      RoundedButton(report_group,"LOG",lambda:self.open_log_viewer(self.last_report_directory),bg=palette["gold"],fg="#111827",accent=palette["gold"],height=25,width=56).pack(side="left",padx=2)
      for ext in ("HTML","CSV","JSON","TXT"):
        RoundedButton(report_group,ext,lambda e=ext.lower():self.open_report_from(self.last_report_directory,e),bg=palette["tile"],fg=palette["text"],accent=palette["border"],height=25,width=48).pack(side="left",padx=2)
    self.root.bind("<Escape>",lambda e:self.close()); self.root.bind("<Control-q>",lambda e:self.close())
    if reusable: self.apply_theme(body)
    else: self.apply_theme(self.root)
    self.style_folder_tabs()
    for backend in self.action_rows: self.style_action_row(backend,False)
    if previous_body is not None and previous_body.winfo_exists(): previous_body.destroy()
  def style_action_row(self,task,hover=False):
    if task not in getattr(self,"action_rows",{}): return
    row,badge,name=self.action_rows[task]
    palette=THEMES[self.theme_name]
    active=getattr(self,"active_task",None)==task
    base=palette["tile"] if palette else "#111b2b"
    category_color=palette["gold"]
    badge_text=self.badge_text_color()
    if active:
      row_bg=palette["info"] if palette else "#263544"
      border=palette["gold"] if palette else "#ff9900"
      name_fg=palette["text"] if palette else "#e1e6eb"
      badge_bg=category_color if palette else "#c3a85e"
      badge_fg=badge_text
      font=("DejaVu Sans",9,"bold")
    elif hover:
      row_bg=palette["tile"] if palette else "#1a2738"
      border=palette["border"] if palette else "#34465e"
      name_fg=palette["accent"] if palette else "#e1e6eb"
      badge_bg=category_color if palette else "#c3a85e"
      badge_fg=badge_text
      font=("DejaVu Sans",9,"bold")
    else:
      row_bg=base; border=base; name_fg=palette["text"] if palette else "#c9d3df"
      badge_bg=category_color if palette else "#c3a85e"
      badge_fg=badge_text
      font=("DejaVu Sans",9)
    row.configure(bg=row_bg,highlightbackground=border,highlightthickness=2 if active else 1 if hover else 0)
    name.configure(bg=row_bg,fg=name_fg,font=font)
    badge.configure(bg=badge_bg,fg=badge_fg)
  def open_suggestions(self):
    address="ecs.infomail@gmail.com"
    subject="SUGESTÕES para o PROGRAMA"
    try:
      mailto=f"mailto:{address}?subject={urllib.parse.quote(subject)}"
      email_client=shutil.which("xdg-email")
      opener=shutil.which("gio")
      launched=False
      if email_client:
        result=subprocess.run([email_client,"--subject",subject,address],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=8,check=False)
        launched=result.returncode==0
      if not launched and opener:
        result=subprocess.run([opener,"open",mailto],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=8,check=False)
        launched=result.returncode==0
      if not launched: launched=webbrowser.open(mailto,new=1)
      if not launched:
        self.status.config(text="Não foi possível abrir o cliente de e-mail configurado.",fg=THEMES[self.theme_name]["bad"]); return
      self.status.config(text="Mensagem aberta no cliente de e-mail para revisão e envio.",fg=THEMES[self.theme_name]["good"])
    except Exception as exc:
      self.status.config(text=f"Falha ao abrir o cliente de e-mail: {exc}",fg=THEMES[self.theme_name]["bad"])
  def select_category(self,category):
    if category not in TASKS: return
    self.last_report_directory=None
    if self.busy:
      if category==self.selected_category: return
      self.pending_category=category; self.status.config(text="ENCERRANDO AÇÃO ATUAL…",fg="#fbbf24"); self.cancel_current_task(); return
    self.selected_category=category; self.menu_screen()
  def dispatch_menu_task(self,n):
    self.last_report_directory=None
    if n=="documentation":
      webbrowser.open("https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/GIT-MENU-Desktop-Manual.pdf",new=2)
      return
    self.run_task(n)
  def dispatch_category_task(self,category,local_number):
    actions=TASKS.get(category,("",[]))[1]
    if not isinstance(local_number,int) or local_number<1 or local_number>len(actions):
      if hasattr(self,"status") and self.status.winfo_exists():
        self.status.config(text="Opção inválida.",fg=self.theme_color("#ff8b85","text"))
      return
    backend_task=actions[local_number-1][0]
    self.dispatch_menu_task(backend_task)
  def task_screen(self,n):
    self.task_window=self.root; self.task_profile=TASK_PROFILES[n]; self.active_task=n; self.output_layout=OutputLayout(n); self.output_palette=self.build_output_palette()
    if not hasattr(self,"visual_panel") or not self.visual_panel.winfo_exists(): self.menu_screen()
    previous_panel=self.visual_panel
    panel_options={"row":0,"column":1,"sticky":"nsew"}
    staged_panel=tk.Frame(previous_panel.master,bg=previous_panel.cget("bg"),highlightbackground=previous_panel.cget("highlightbackground"),highlightthickness=previous_panel.cget("highlightthickness"))
    staged_panel.grid(**panel_options)
    self.visual_panel=staged_panel
    staged_panel.grid_columnconfigure(0,weight=1); staged_panel.grid_rowconfigure(1,weight=1)
    if hasattr(self,"action_rows"):
      for backend in self.action_rows: self.style_action_row(backend,False)
    label=next((text for _,actions in TASKS.values() for number,text in actions if number==n),f"Ação {n}")
    palette=THEMES[self.theme_name]
    title_bg=palette["tile"]; title_fg=palette["text"]
    title=tk.Frame(self.visual_panel,bg=title_bg,highlightthickness=0,padx=10,pady=6); title.grid(row=0,column=0,sticky="ew",padx=0,pady=(1,3))
    local_number=self.local_task_number(n)
    tk.Label(title,text=f"OPÇÃO {local_number}  ·  {self.category_label(self.selected_category)}",bg=title_bg,fg=palette["accent"],font=("DejaVu Sans",9,"bold"),anchor="w",padx=3).pack(fill="x")
    tk.Label(title,text=label,bg=title_bg,fg=title_fg,font=("DejaVu Sans",13,"bold"),anchor="w",justify="left",wraplength=1000).pack(fill="x",pady=(3,0))
    view=tk.Frame(self.visual_panel,bg=palette["base"]); view.grid(row=1,column=0,sticky="nsew",padx=0); view.grid_columnconfigure(0,weight=1); view.grid_rowconfigure(0,weight=1); self.task_view=view
    output_bg=self.output_palette["canvas"]
    out=tk.Frame(view,bg=output_bg); out.grid(row=0,column=0,sticky="nsew"); out.grid_columnconfigure(0,weight=1); out.grid_rowconfigure(0,weight=1)
    self.output_canvas=tk.Canvas(out,bg=output_bg,highlightthickness=0,bd=0); self.output_canvas.grid(row=0,column=0,sticky="nsew")
    self.output_vscroll=RoundedScrollbar(out,"vertical",self.output_canvas.yview,bg=output_bg,trough=self.output_palette["surface"],thumb=self.output_palette["border"],active=self.output_palette["accent"]); self.output_vscroll.grid(row=0,column=1,sticky="ns")
    self.output_canvas.configure(yscrollcommand=self.output_vscroll.set)
    self.output_body=tk.Frame(self.output_canvas,bg=output_bg,bd=0,highlightthickness=0); self.output_item=self.output_canvas.create_window((0,0),window=self.output_body,anchor="nw")
    self.output_placeholder=tk.Label(self.output_body,text="Preparando execução…",bg=self.output_palette["placeholder"],fg=self.output_palette["placeholder_text"],font=("DejaVu Sans",10,"bold"),anchor="center",justify="center",pady=12)
    self.output_placeholder.pack(fill="x",expand=True,padx=5,pady=6)
    self.output_wrap_width=0
    def sync(event=None):
      try:
        width=max(1,self.output_canvas.winfo_width()); height=max(1,self.output_canvas.winfo_height())
        def fit_labels(parent):
          for child in parent.winfo_children():
            if isinstance(child,tk.Label):
              info=child.grid_info() if child.winfo_manager()=="grid" else {}
              column=int(info.get("column",0)); span=int(info.get("columnspan",1))
              if span>1: wrap=max(180,width-48)
              elif column==0: wrap=max(180,min(260,width//3))
              else: wrap=max(180,width-min(260,width//3)-48)
              if int(child.cget("wraplength"))!=wrap: child.configure(wraplength=wrap)
            fit_labels(child)
        fit_labels(self.output_body)
        self.output_body.update_idletasks(); content_h=self.output_body.winfo_reqheight(); self.output_canvas.itemconfigure(self.output_item,width=width); self.output_canvas.configure(scrollregion=(0,0,width,max(height,content_h+12)))
      except tk.TclError: pass
    self.sync_output_canvas=sync
    self.output_body.bind("<Configure>",sync); self.output_canvas.bind("<Configure>",sync); self.output_canvas.configure(yscrollincrement=22,takefocus=True)
    def wheel(event):
      self.output_canvas.yview_scroll(-3 if getattr(event,"num",0)==4 or getattr(event,"delta",0)>0 else 3,"units"); return "break"
    for seq in ("<MouseWheel>","<Button-4>","<Button-5>"): self.root.bind(seq,wheel)
    self.root.bind("<Up>",lambda e:(self.output_canvas.yview_scroll(-1,"units"),"break")[1]); self.root.bind("<Down>",lambda e:(self.output_canvas.yview_scroll(1,"units"),"break")[1])
    self.output_canvas.bind("<Up>",lambda e:(self.output_canvas.yview_scroll(-1,"units"),"break")[1]); self.output_canvas.bind("<Down>",lambda e:(self.output_canvas.yview_scroll(1,"units"),"break")[1])
    self.root.bind("<Prior>",lambda e:(self.output_canvas.yview_scroll(-1,"pages"),"break")[1]); self.root.bind("<Next>",lambda e:(self.output_canvas.yview_scroll(1,"pages"),"break")[1])
    self.current_output_panel=None; self.output_row=0; self.output_last_field=None; self.pending_prompt=None; self.section_title=""; self.last_selected=""
    self.nav_active=False; self.nav_widgets=[]; self.nav_commands=set(); self.nav_numbers=[]; self.nav_items=[]; self.option_widgets=[]; self.choice_generation=0; self.choice_enabled=False
    prompt_bg=self.output_palette.get("section",palette["tile"])
    prompt=tk.Frame(view,bg=prompt_bg,highlightbackground=palette["border"],highlightthickness=1,padx=12,pady=9); prompt.grid(row=1,column=0,sticky="ew",pady=(8,0)); prompt.grid_columnconfigure(0,weight=1); self.prompt_panel=prompt; prompt.grid_remove()
    self.prompt_label=tk.Label(prompt,text="Aguardando entrada…",bg=prompt_bg,fg=self.output_palette["text"],font=("DejaVu Sans",11,"bold"),anchor="w",justify="left",wraplength=1000); self.prompt_label.grid(row=0,column=0,columnspan=2,sticky="ew",pady=(0,6)); prompt.bind("<Configure>",lambda e:self.prompt_label.config(wraplength=max(150,e.width-28)))
    self.prompt_choice_row=tk.Frame(prompt,bg=prompt_bg); self.prompt_choice_row.grid(row=1,column=0,columnspan=2,sticky="ew",pady=(0,6))
    self.prompt_var=tk.StringVar(); self.prompt_entry=tk.Entry(prompt,textvariable=self.prompt_var,bg=self.output_palette["surface"],fg=self.output_palette["text"],insertbackground=self.output_palette["text"],disabledbackground=self.output_palette["surface"],disabledforeground=self.output_palette["muted"],relief="flat",highlightthickness=1,highlightbackground=self.output_palette["border"],highlightcolor=self.output_palette["accent"]); self.prompt_entry.grid(row=2,column=0,sticky="ew",padx=(0,7),ipady=7); self.prompt_entry.bind("<Return>",lambda e:self.submit_input()); self.prompt_entry.bind("<Up>",lambda e:(self.output_canvas.yview_scroll(-1,"units"),"break")[1]); self.prompt_entry.bind("<Down>",lambda e:(self.output_canvas.yview_scroll(1,"units"),"break")[1])
    self.send_button=RoundedButton(prompt,"CONTINUAR",self.submit_input,bg="#ec7211",fg="white",accent="#ff9900",height=36,width=124); self.send_button.grid(row=2,column=1)
    self.prompt_entry.configure(state="disabled"); self.send_button.set_enabled(False); self.send_button.grid_remove()
    footer=tk.Frame(view,bg=self.output_palette["surface"],highlightthickness=0,padx=6,pady=4); footer.grid(row=2,column=0,sticky="ew",pady=(3,2)); footer.grid_remove()
    self.task_footer=footer
    self.task_status=tk.Label(footer,text="",bg=self.output_palette["surface"],fg=self.output_palette["muted"],font=("DejaVu Sans",9,"bold"),anchor="w")
    self.task_status.pack(side="left",fill="x",expand=True,padx=(7,8))
    self.report_actions=tk.Frame(footer,bg=self.output_palette["surface"]); self.report_actions.pack(side="right"); self.report_buttons={}; self.report_directory=None
    self.back_button=RoundedButton(self.report_actions,"VOLTAR AO MENU",self.close_task_window,bg=palette["tile"],fg=palette["text"],accent=palette["border"],height=29,width=148)
    self.back_button.pack(side="left",padx=(0,7))
    self.status=self.task_status; self.root.bind("<Escape>",lambda e:self.close_task_window())
    self.apply_theme(self.menu_body)
    for backend in self.action_rows: self.style_action_row(backend,False)
    if previous_panel.winfo_exists(): previous_panel.destroy()
    self.root.update_idletasks()
  def open_log_viewer(self,directory):
    directory=Path(directory)
    match=re.fullmatch(r"(.+-[0-9]{2}-[0-9]{2}-[0-9]{4}-[0-9]{2}-[0-9]{2})(?:-[0-9]+)?",directory.name)
    stem=match.group(1) if match else directory.name
    path=directory/(stem+".txt")
    if not path.is_file() and directory.is_dir():
      candidates=sorted(directory.glob("*.txt"))
      if len(candidates)==1: path=candidates[0]
    self.open_text_report(path,"LOG DA EXECUÇÃO")
  def open_text_report(self,path,title):
    path=Path(path)
    if not path.is_file():
      content=f"Arquivo {title} indisponível.\n\nCaminho procurado:\n{path}"
    else:
      try:
        content=path.read_text(encoding="utf-8",errors="replace")
      except OSError as exc:
        content=f"Não foi possível abrir {title}.\n\n{exc}"
    old_viewer=getattr(self,"log_viewer",None)
    if old_viewer is not None and old_viewer.winfo_exists():
      old_viewer.destroy()
      for child in getattr(self,"log_view_previous",[]):
        try:
          if child.winfo_exists(): child.grid()
        except tk.TclError: pass
      self.log_view_previous=[]
      self.log_viewer=None
    task_view=getattr(self,"task_view",None)
    in_task_view=task_view is not None and task_view.winfo_exists()
    parent=task_view if in_task_view else self.visual_panel
    previous=[]
    for child in parent.winfo_children():
      if in_task_view and child is getattr(self,"task_footer",None): continue
      if child.winfo_manager()=="grid":
        child.grid_remove(); previous.append(child)
    self.log_view_previous=previous
    palette=self.output_palette if hasattr(self,"output_palette") else self.build_output_palette()
    viewer=tk.Frame(parent,bg=palette["canvas"])
    viewer.place(relx=0,rely=0,relwidth=1,relheight=1)
    viewer.grid_columnconfigure(0,weight=1); viewer.grid_rowconfigure(1,weight=1)
    top=tk.Frame(viewer,bg=palette["heading"],padx=10,pady=6); top.grid(row=0,column=0,sticky="ew")
    tk.Label(top,text=title,bg=palette["heading"],fg=palette["text"],font=("DejaVu Sans",11,"bold"),anchor="w").pack(side="left",fill="x",expand=True)
    tk.Label(top,text=f"{len(content.splitlines())} linhas",bg=palette["heading"],fg=palette["muted"],font=("DejaVu Sans",8,"bold")).pack(side="left",padx=10)
    text=tk.Text(viewer,wrap="none",font=("DejaVu Sans",10),bg=palette["surface"],fg=palette["text"],insertbackground=palette["text"],selectbackground="#365b7d",relief="flat",bd=0,padx=10,pady=8,spacing1=1,spacing3=1,width=1,height=1)
    ybar=RoundedScrollbar(viewer,"vertical",text.yview,bg=palette["canvas"],trough=palette["surface"],thumb=palette["border"],active=palette["accent"]); xbar=RoundedScrollbar(viewer,"horizontal",text.xview,bg=palette["canvas"],trough=palette["surface"],thumb=palette["border"],active=palette["accent"])
    text.configure(yscrollcommand=ybar.set,xscrollcommand=xbar.set)
    text.grid(row=1,column=0,sticky="nsew",pady=(2,0)); ybar.grid(row=1,column=1,sticky="ns",pady=(2,0)); xbar.grid(row=2,column=0,sticky="ew")
    text.insert("1.0",content); text.tag_configure("log",justify="left"); text.tag_add("log","1.0","end"); text.configure(state="disabled"); text.yview_moveto(0)
    text.bind("<Up>",lambda e:(text.yview_scroll(-1,"units"),"break")[1])
    text.bind("<Down>",lambda e:(text.yview_scroll(1,"units"),"break")[1])
    text.bind("<Prior>",lambda e:(text.yview_scroll(-1,"pages"),"break")[1])
    text.bind("<Next>",lambda e:(text.yview_scroll(1,"pages"),"break")[1])
    self.log_viewer=viewer; viewer.lift(); self.root.update_idletasks(); text.yview_moveto(0); text.focus_set()
  def open_html_report(self,path):
    try:
      viewer=open_report_file(path,"html")
      self.status.config(text=f"Relatório HTML aberto no navegador {viewer}.",fg=THEMES[self.theme_name]["good"])
    except (OSError,ValueError) as exc:
      self.status.config(text=f"Não foi possível abrir o HTML: {exc}",fg="#fb7185")
  def open_report_from(self,directory,ext):
    directory=Path(directory); match=re.fullmatch(r"(.+-[0-9]{2}-[0-9]{2}-[0-9]{4}-[0-9]{2}-[0-9]{2})(?:-[0-9]+)?",directory.name); stem=match.group(1) if match else directory.name; path=directory/(stem+"."+ext)
    if not path.is_file(): self.status.config(text=f"Relatório {ext.upper()} indisponível",fg="#fb7185"); return
    try:
      if ext=="txt":
        self.open_text_report(path,"RELATÓRIO TXT")
      elif ext=="json":
        self.open_text_report(path,"RELATÓRIO JSON")
      elif ext=="csv":
        viewer=open_report_file(path,"csv")
        self.status.config(text=f"Relatório CSV aberto com {viewer}.",fg=THEMES[self.theme_name]["good"])
      elif ext=="html":
        self.open_html_report(path)
      else:
        self.status.config(text=f"Formato de relatório não suportado: {ext}",fg="#fb7185")
    except OSError as exc: self.status.config(text=f"Falha ao abrir relatório: {exc}",fg="#fb7185")
  def open_report(self,ext):
    if getattr(self,"report_directory",None): self.open_report_from(self.report_directory,ext)
  def open_task_window(self): self.root.lift(); self.root.focus_force()
  def close_task_window(self):
    if self.busy:
      self.pending_category=self.selected_category; self.cancel_current_task(); return
    if hasattr(self,"visual_panel") and self.visual_panel.winfo_exists():
      for child in self.visual_panel.winfo_children(): child.destroy()
      self.visual_panel.grid_columnconfigure(0,weight=1); self.visual_panel.grid_rowconfigure(0,weight=1)
      self.show_category_intro(self.visual_panel)
      palette=THEMES[self.theme_name]
      if getattr(self,"last_report_directory",None):
        statusbar=tk.Frame(self.visual_panel,bg=palette["tile"],padx=9,pady=6); statusbar.grid(row=2,column=0,sticky="ew",padx=0,pady=(3,4))
        self.status=tk.Label(statusbar,text="",bg=palette["tile"],fg=palette["muted"],font=("DejaVu Sans",8,"bold"),anchor="w"); self.status.pack(side="left",fill="x",expand=True)
        report_group=tk.Frame(statusbar,bg=palette["tile"]); report_group.pack(side="right")
        tk.Label(report_group,text="Abrir:",bg=palette["tile"],fg=palette["muted"],font=("DejaVu Sans",8,"bold")).pack(side="left",padx=(0,4))
        RoundedButton(report_group,"LOG",lambda:self.open_log_viewer(self.last_report_directory),bg=palette["gold"],fg="#111827",accent=palette["gold"],height=25,width=56).pack(side="left",padx=2)
        for ext in ("HTML","CSV","JSON","TXT"):
          RoundedButton(report_group,ext,lambda e=ext.lower():self.open_report_from(self.last_report_directory,e),bg=palette["panel"],fg=palette["text"],accent=palette["border"],height=25,width=48).pack(side="left",padx=2)
      self.apply_theme(self.visual_panel)
  def new_output_panel(self,title):
    placeholder=getattr(self,"output_placeholder",None)
    if placeholder is not None:
      try:
        if placeholder.winfo_exists(): placeholder.destroy()
      except tk.TclError: pass
      self.output_placeholder=None
    palette=getattr(self,"output_palette",{})
    surface=palette.get("surface","#f7f9fc"); heading_bg=palette.get("heading","#285f94")
    parent=self.output_body
    if getattr(self,"current_output_panel",None) is not None: panel_gap=16
    else: panel_gap=0
    heading=tk.Frame(parent,bg=heading_bg,highlightbackground=palette.get("border","#38516b"),highlightthickness=2,padx=9,pady=5)
    heading.pack(fill="x",expand=True,padx=0,pady=(panel_gap,0))
    tk.Frame(heading,bg=palette.get("accent","#ff9900"),height=3).pack(fill="x",pady=(0,5))
    heading_content=tk.Frame(heading,bg=heading_bg); heading_content.pack(fill="x")
    if title.upper().startswith("REPOSITÓRIO:"):
      _,repo_name=title.split(":",1)
      tk.Label(heading_content,text="REPOSITÓRIO",bg=heading_bg,fg=palette.get("muted","#9da7b3"),font=("DejaVu Sans",9,"bold"),anchor="w",padx=3,pady=5).pack(side="left")
      title_label=tk.Label(heading_content,text=repo_name.strip(),bg=palette.get("repo_badge",palette.get("tile",heading_bg)),fg=palette.get("repo_badge_text",palette.get("text","#ffffff")),font=("DejaVu Sans",12,"bold"),anchor="w",justify="left",padx=4,pady=5,wraplength=0)
      title_label.pack(side="left",fill="x",expand=True,padx=(0,3),pady=4)
    else:
      title_label=tk.Label(heading_content,text=title,bg=heading_bg,fg=palette.get("heading_text","#ffffff"),font=("DejaVu Sans",11,"bold"),anchor="w",justify="left",padx=3,pady=5,wraplength=0)
      title_label.pack(side="left",fill="x",expand=True)
    heading.bind("<Configure>",lambda e,w=title_label:w.configure(wraplength=0))
    table=tk.Frame(parent,bg=palette.get("canvas",surface),padx=0,pady=3); table.pack(fill="x",expand=True,padx=0,pady=(0,0))
    table.grid_columnconfigure(0,weight=0,minsize=0); table.grid_columnconfigure(1,weight=1)
    self.current_output_panel=table; self.output_panel_title=str(title); self.output_row=0; self.output_last_field=None
  def report_gui_error(self,exc,record=None):
    import traceback
    try:
      log=Path.home()/".local/share/github-manager/gui-error.log"
      log.parent.mkdir(parents=True,exist_ok=True)
      with open(log,"a",encoding="utf-8") as fh: fh.write(traceback.format_exc()+"\n")
    except Exception: pass
    try:
      if record is not None and self.task_window is not None and self.task_window.winfo_exists():
        kind,field,value,status=record
        text=(str(field)+": " if field else "")+str(value)
        palette=self.output_palette
        card=tk.Frame(self.output_body,bg=palette.get("row_a",palette.get("surface","#f7f9fc")),highlightbackground=palette.get("border","#40556b"),highlightthickness=1,padx=9,pady=6); card.pack(fill="x",pady=(0,24))
        tk.Label(card,text=" ".join(redact(text,self.token).splitlines()),bg=palette.get("row_a",palette.get("surface","#f7f9fc")),fg=palette.get("text","#26323e"),anchor="w",justify="left",wraplength=0,padx=2,pady=5,font=("DejaVu Sans",10,"bold")).pack(fill="x")
      self.status.config(text="Aviso de exibição (detalhes em ~/.local/share/github-manager/gui-error.log): "+str(exc)[:120])
    except Exception: pass
  def append_record(self,record):
    try: self._append_record(record)
    except Exception as exc: self.report_gui_error(exc,record)
    canvas=getattr(self,"output_canvas",None); sync=getattr(self,"sync_output_canvas",None)
    if canvas is not None and sync is not None and canvas.winfo_exists(): canvas.after_idle(sync)
  def render_record(self,record):
    try: self._render_record(record)
    except Exception as exc: self.report_gui_error(exc,record)
  def _append_record(self,record):
    if self.task_window is None or not self.task_window.winfo_exists(): return
    kind,field,value,status=record
    if kind=="nav_begin":
      for widget in self.nav_widgets:
        if widget.winfo_exists(): widget.destroy()
      self.nav_widgets=[]; self.nav_commands=set(); self.nav_numbers=[]; self.nav_items=[]; self.option_widgets=[]; self.multi_marker_widgets=[]; self.multi_select_mode=False; self.multi_select_values=set(); self.choice_enabled=False; self.choice_generation+=1; self.nav_active=True
      self.output_layout.feed(record); self.output_last_field=None
      return
    if kind=="nav_item":
      if value.startswith(("Informar","Voltar")): self.nav_commands.add(field)
      self.nav_items.append((field,redact(value,self.token))); return
    if kind=="nav_choices":
      self.nav_numbers=value.split()
      if self.nav_items:
        for normalized in self.output_layout.feed(("campo","Opções de navegação","","—")):
          self.render_record(normalized)
      return
    if field.casefold()=="opções de navegação" and not self.nav_items:
      return
    if field.casefold() in ("selecionado","arquivo selecionado","pasta selecionada","arquivos selecionados","termo de pesquisa") and self.nav_active:
      self.nav_active=False; self.nav_numbers=[]
    for normalized in self.output_layout.feed((kind,redact(field,self.token),redact(value,self.token),status)): self.render_record(normalized)
  def hidden_field(self,field,value,status):
    key=str(field).strip().casefold()
    if key in ("consultando repositórios da conta","pergunta","resposta","usando main","limite","branch principal","tipo","estado","campo","informação","status","código de saída","tempo total"): return True
    if key=="código de saída" and str(status)=="SUCESSO": return True
    if key in ("repositório","branch") and str(value)==getattr(self,"last_selected",None): return True
    if key in ("arquivo selecionado","pasta selecionada","arquivos selecionados"):
      last=getattr(self,"last_selected","")
      if last and str(value).rstrip("/").split("/")[-1]==last.rstrip("/").split("/")[-1]: return True
    return False
  def row_kind(self,field,value,number):
    key=str(field).strip().casefold(); section=getattr(self,"section_title","")
    if number:
      if str(value).startswith("Repositório: "): return "repo"
      if "BRANCHES" in section: return "branch"
      if str(value).startswith(("Selecionar pasta","↑","Informar")): return None
      if str(value).startswith("↓ ") or str(value).endswith("/"): return "folder"
      if "REPOSITÓRIOS" in section: return "repo"
      if "PASTAS LOCAIS" in section or "NAVEGAÇÃO" in section or "ARQUIVOS" in section or "DIRETÓRIO" in section: return "file"
      return None
    if key in ("repositório","repo","repositório de destino","repositório de origem"): return "repo"
    if key.startswith("branch"): return "branch"
    if key in ("pasta","pasta atual","pasta de origem","pasta de destino","pasta selecionada","diretório","diretório local configurado"): return "folder"
    if key in ("arquivo","arquivo selecionado"): return "file"
    if key=="selecionado":
      v=str(value)
      return "folder" if v.endswith("/") or "PASTA" in section else "repo" if "REPOSITÓRIOS" in section else "branch" if "BRANCHES" in section else "file" if "ARQUIVO" in section else None
    return None
  def _render_record(self,record):
    if self.task_window is None or not self.task_window.winfo_exists(): return
    kind,field,value,status=record; field=" ".join(redact(field,self.token).splitlines()); value=" ".join(redact(value,self.token).splitlines())
    if kind not in ("painel","subsecao") and not field.strip() and not value.strip(): return
    if kind in ("campo","mensagem") and not value.strip() and not (field.casefold()=="opções de navegação" and self.nav_items): return
    if str(value).strip().casefold() in ("false","none") or str(field).strip().casefold() in ("false","none"): return
    selected_action=next((label for _,actions in TASKS.values() for number,label in actions if number==getattr(self,"active_task",None)),"")
    action_key=" ".join(selected_action.split()).casefold()
    if selected_action and kind!="painel" and action_key in (" ".join(str(value).split()).casefold()," ".join(str(field).split()).casefold()): return
    if kind=="painel": self.new_output_panel(value); return
    if self.current_output_panel is None: self.new_output_panel("RESULTADO")
    final_panel=(getattr(self,"output_panel_title","").strip().casefold()=="resultado da execução" or getattr(self,"section_title","").strip().casefold()=="resultado da execução")
    if kind=="campo" and self.hidden_field(field,value,status) and not final_panel: return
    if kind=="mensagem" and str(value).strip().upper().startswith("AUDITORIA | "): return
    table=self.current_output_panel
    if kind=="subsecao":
      self.section_title=str(value).upper(); self.output_row+=1
      section_bg=self.output_palette.get("section","#e2ebf4")
      border=self.output_palette.get("border","#aab2bb")
      card=tk.Frame(table,bg=section_bg,highlightbackground=self.output_palette.get("border","#40556b"),highlightthickness=2,padx=7,pady=4); card.grid(row=self.output_row,column=0,columnspan=2,sticky="ew",pady=(6,6))
      row=card
      tk.Label(row,text=value,bg=section_bg,fg=self.output_palette.get("text","#245988"),font=("DejaVu Sans",9,"bold"),anchor="w",justify="left",wraplength=0,padx=2,pady=3).pack(fill="x")
      if self.nav_active: self.nav_widgets.extend((card,row))
      self.output_last_field=None; return
    number=field.startswith("Opção ")
    if number and field=="Opção 1" and not self.nav_active: self.choice_generation+=1; self.option_widgets=[]
    entity=self.row_kind(field,value,number); shown=value
    if number and shown.startswith("Repositório: "): shown=shown[len("Repositório: "):]
    if number and shown.startswith(("↓ ","↑ ")): shown=shown[2:]
    if self.section_title.strip().upper()=="DIRETÓRIOS E SUBPASTAS" and shown:
      shown="  "+shown
    if field=="Opções de navegação" and self.nav_items:
      items=self.nav_items; self.nav_items=[]
      for number_text,label_text in items:
        self.output_row+=1; bg=self.output_palette.get("row_a" if self.output_row%2 else "row_b","#ffffff" if self.output_row%2 else "#edf3f8")
        border=self.output_palette.get("border","#aab2bb")
        card=tk.Frame(table,bg=bg,highlightbackground=self.output_palette.get("border","#40556b"),highlightthickness=1,padx=8,pady=4); card.grid(row=self.output_row,column=0,columnspan=2,sticky="ew",pady=(0,5))
        row=card
        row.grid_columnconfigure(1,weight=1)
        badge_bg=self.output_palette.get("badge","#d9e9f7")
        badge_fg=self.output_palette.get("badge_text","#1d5c91")
        item_fg=self.output_palette.get("text","#182b40")
        badge=tk.Label(row,text=number_text,bg=badge_bg,fg=badge_fg,font=("DejaVu Sans",9,"bold"),width=4,pady=3); badge.grid(row=0,column=0,sticky="nsw",padx=(2,5))
        content=tk.Label(row,text=" ".join(label_text.splitlines()),bg=bg,fg=item_fg,font=("DejaVu Sans",10,"bold"),anchor="w",justify="left",wraplength=0,padx=2,pady=5); content.grid(row=0,column=1,sticky="ew")
        self._bind_option(row,badge,content,number_text,self.choice_generation,True)
        self.multi_marker_widgets.append((badge,number_text))
        self.option_widgets.extend((row,badge,content))
        if self.nav_active: self.nav_widgets.extend((card,row,badge,content))
      return
    self.output_row+=1; bg=self.output_palette.get("row_a" if self.output_row%2 else "row_b","#ffffff" if self.output_row%2 else "#edf3f8")
    border=self.output_palette.get("border","#aab2bb")
    card=tk.Frame(table,bg=bg,highlightbackground=self.output_palette.get("border","#40556b"),highlightthickness=1,padx=8,pady=4); card.grid(row=self.output_row,column=0,columnspan=2,sticky="ew",pady=(0,5))
    row=card
    if number:
      row.grid_columnconfigure(0,weight=0); row.grid_columnconfigure(1,weight=1)
      badge_bg=self.output_palette.get("badge","#d9e9f7")
      badge_fg=self.output_palette.get("badge_text","#1d5c91")
      badge=tk.Label(row,text=field[len("Opção "):],bg=badge_bg,fg=badge_fg,font=("DejaVu Sans",9,"bold"),width=4,pady=3); badge.grid(row=0,column=0,sticky="nsw",padx=(2,5))
      tint=self.output_palette.get("text","#182b40")
      content=tk.Label(row,text=shown,bg=bg,fg=tint,font=("DejaVu Sans",10,"bold"),anchor="w",justify="left",wraplength=0,padx=2,pady=5); content.grid(row=0,column=1,sticky="ew")
      option=field[len("Opção "):]
      if option.isdigit(): self._bind_option(row,badge,content,option,self.choice_generation,False); self.option_widgets.extend((row,badge,content))
    else:
      value_color=self.output_palette.get("text","#1a2c3f")
      if kind=="mensagem" or field.casefold()=="saída":
        row.grid_columnconfigure(0,weight=1); row.grid_columnconfigure(1,weight=0)
        content=tk.Label(row,text=shown,bg=bg,fg=value_color,font=("DejaVu Sans",10),anchor="w",justify="left",wraplength=0,padx=2,pady=5); content.grid(row=0,column=0,columnspan=2,sticky="ew")
      else:
        row.grid_columnconfigure(0,weight=0,minsize=170); row.grid_columnconfigure(1,weight=1)
        label_fg=self.output_palette.get("muted","#465b70")
        label=tk.Label(row,text=field,bg=self.output_palette.get("section",bg),fg=label_fg,font=("DejaVu Sans",9,"bold"),anchor="nw",justify="left",padx=5,pady=5,width=20,wraplength=0); label.grid(row=0,column=0,sticky="nsew")
        content=tk.Label(row,text=shown,bg=bg,fg=value_color,font=("DejaVu Sans",10),anchor="w",justify="left",wraplength=0,padx=2,pady=5); content.grid(row=0,column=1,sticky="ew")
    if self.nav_active: self.nav_widgets.extend((card,row))
    if field.casefold()=="selecionado": self.last_selected=str(value)
    if self.output_canvas.yview()[1]>=0.96: self.output_canvas.after_idle(lambda:self.output_canvas.yview_moveto(1.0) if self.task_window is not None and self.task_window.winfo_exists() else None)
  def _bind_option(self,row,badge,content,value,generation,navigation):
    for widget in (row,badge,content):
      widget.configure(cursor="hand2"); widget.bind("<Button-1>",lambda e,v=value,g=generation,n=navigation,m=badge:self.click_output_choice(v,g,n,m))
  def append_output(self,text,tag=None):
    if tag:
      field,status={"question":("Pergunta","EM CURSO"),"response":("Resposta","OK"),"error":("Erro","ERRO"),"warning":("Aviso","ALERTA"),"success":("Resultado","OK")}.get(tag,("Saída","—"))
      self.append_record(("campo",field,text.strip(),status)); return
    for line in text.splitlines():
      for record in output_records(line,self.active_task): self.append_record(record)
  def click_output_choice(self,value,generation,navigation=False,marker=None):
    if generation!=self.choice_generation or not self.choice_enabled or not self.send_button.enabled: return
    if self.nav_numbers and value.isdigit() and value not in self.nav_numbers: return
    if self.multi_select_mode:
      if not value.isdigit() or value in self.nav_commands:
        self.submit_choice(value); return
      if value in self.multi_select_values: self.multi_select_values.remove(value)
      else: self.multi_select_values.add(value)
      ordered=sorted(self.multi_select_values,key=lambda item:int(item))
      self.prompt_var.set(",".join(ordered))
      if marker is not None and marker.winfo_exists():
        selected=value in self.multi_select_values
        marker.configure(text=("✓ "+value if selected else value),bg=self.output_palette.get("accent","#ff9900") if selected else self.output_palette.get("badge","#d9e9f7"),fg=self.output_palette.get("badge_text","#1d5c91"))
      return
    self.submit_choice(value)
  def submit_choice(self,value):
    if not self.send_button.enabled: return
    self.prompt_var.set(value)
    self.submit_input()
  def show_inline_prompt(self,prompt):
    if self.task_window is None or not self.task_window.winfo_exists(): return
    self.prompt_panel.grid()
    if prompt.startswith(("Caminho da pasta","Nome ou trecho")): self.nav_numbers=[]
    self.prompt_label.config(text=redact(prompt,self.token),fg=self.theme_color(GOLD,"text"))
    self.pending_prompt=prompt
    for child in self.prompt_choice_row.winfo_children(): child.destroy()
    static_choices=re.findall(r"\[([0-9]+|[A-Za-z])\]\s*([^|]+)",prompt)
    static_choices=[(code.strip(),label.strip().rstrip(":.")) for code,label in static_choices if label.strip()]
    for code,label in static_choices:
      choice_label=(code+"  "+label)[:52]
      button=RoundedButton(self.prompt_choice_row,choice_label,lambda selected=code:self.submit_choice(selected),bg=self.output_palette.get("surface","#111b2b"),fg=self.output_palette.get("text","#ffffff"),accent=self.output_palette.get("border","#7188a0"),height=31,width=max(100,min(270,42+len(choice_label)*7)))
      button.pack(side="left",padx=(0,6),pady=1)
    self.multi_select_mode=prompt.startswith("Arquivos por número") or "marcar/desmarcar" in prompt.casefold()
    if self.multi_select_mode:
      self.multi_select_values=set(); self.prompt_var.set("")
      for marker,value in self.multi_marker_widgets:
        if marker.winfo_exists(): marker.configure(text=value,bg=self.output_palette.get("badge","#d9e9f7"),fg=self.output_palette.get("badge_text","#1d5c91"))
    self.choice_enabled=bool(self.nav_numbers or static_choices) or any(x in prompt.casefold() for x in ("escolha","selecion","opção","opções","clique"))
    if prompt.startswith(("Caminho da pasta","Nome ou trecho","Pasta pai:")) and not static_choices: self.choice_enabled=False
    for widget in self.option_widgets:
      if widget.winfo_exists(): widget.configure(cursor="hand2" if self.choice_enabled else "arrow")
    self.prompt_entry.configure(state="normal"); self.send_button.set_enabled(True); self.send_button.grid()
    if self.task_window.state()!="withdrawn": self.prompt_entry.focus_set()
  def submit_input(self):
    if self.input_queue is None or not self.send_button.enabled: return
    value=self.prompt_var.get(); self.prompt_var.set("")
    self.choice_enabled=False; self.multi_select_mode=False
    for widget in self.option_widgets:
      if widget.winfo_exists(): widget.configure(cursor="arrow")
    self.prompt_panel.grid_remove()
    self.prompt_entry.configure(state="disabled"); self.send_button.set_enabled(False); self.send_button.grid_remove()
    self.prompt_label.config(text="Processando…",fg=self.theme_color("#79c0ff","text"))
    if self.pending_prompt is not None: self.append_record(("campo","Pergunta",self.pending_prompt,"EM CURSO")); self.pending_prompt=None
    self.append_record(("campo","Resposta",value,"OK"))
    self.input_queue.put(value)
  def record_menu_event(self,n,message,rc=0,result=None):
    try:
      report=RunReport(n,self.token,self.user)
      report.add("mensagem","Saída",message)
      report.finish(rc,result)
    except Exception as exc:
      if hasattr(self,"status") and self.status.winfo_exists():
        self.status.config(text="Falha ao salvar relatório: "+str(exc),fg=self.theme_color("#ff8b85","text"))
  def cancel_current_task(self):
    if self.cancel_event is not None: self.cancel_event.set()
    if self.input_queue is not None: self.input_queue.put(None)
    proc=self.proc
    if proc is not None and proc.poll() is None:
      try: os.killpg(proc.pid,signal.SIGTERM)
      except ProcessLookupError: pass
      except OSError: proc.terminate()
      def ensure_stopped():
        if proc.poll() is None:
          try: os.killpg(proc.pid,signal.SIGKILL)
          except OSError: pass
      self.root.after(1500,ensure_stopped)
    if self.task_window is not None and self.task_window.winfo_exists():
      self.prompt_entry.configure(state="disabled"); self.send_button.set_enabled(False)
      self.task_status.config(text="INTERROMPENDO",fg=self.theme_color(GOLD,"text"))
  def run_task(self,n,attachments=None):
    if self.busy:
      if n==self.active_task:
        self.open_task_window(); return
      if self.next_task is not None: return
      previous=self.active_task
      if messagebox.askyesno("Trocar tarefa",f"Menu {self.local_task_number(previous)} ainda está em execução. Interromper e abrir o menu {self.local_task_number(n)}?\n\nAlterações já confirmadas no GitHub não serão desfeitas.",parent=self.root,default="no"):
        if not self.busy:
          self.run_task(n,attachments); return
        self.next_task=(n,attachments)
        self.cancel_current_task()
      return
    if n not in range(1,39):
      if hasattr(self,"status") and self.status.winfo_exists():
        self.status.config(text="Opção inválida.",fg=self.theme_color("#ff8b85","text"))
      return
    if n==38:
      if self.task_window is not None and self.task_window is not self.root and self.task_window.winfo_exists(): self.task_window.destroy()
      self.task_window=None
      self.record_menu_event(38,"Troca de usuário solicitada."); self.user=""; self.token=""; self.login_screen(); return
    self.busy=True; self.input_queue=queue.Queue(); self.cancel_event=threading.Event(); self.task_screen(n)
    cancel=self.cancel_event; inputs=self.input_queue
    report=None
    try:
      report=RunReport(n,self.token,self.user)

    except Exception as exc:
      self.append_output("\nAviso: não foi possível preparar os relatórios: "+str(exc)+"\n")
    self.active_report=report
    env=os.environ.copy(); env["GITHUB_USER"]=self.user; env.pop("GITHUB_TOKEN",None); env.pop("GITHUB_ATTACHMENTS_JSON",None); env["GITHUB_TOKEN_STDIN"]="1"; env["GIT_MENU_REPORT_GUI"]="1"; env["PYTHONUNBUFFERED"]="1"
    task_token=self.token
    if attachments is not None: env["GITHUB_ATTACHMENTS_JSON"]=json.dumps(attachments,ensure_ascii=False)
    def worker():
      try:
        if self.closing: return
        if cancel.is_set(): raise InterruptedError("Tarefa interrompida antes de iniciar.")
        proc=subprocess.Popen(["/usr/bin/env","bash",str(APP),"--task",str(n)],env=env,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,bufsize=1,start_new_session=True)
        self.proc=proc
        if self.closing or cancel.is_set():
          try: os.killpg(proc.pid,signal.SIGTERM)
          except OSError: pass
          proc.wait(); raise InterruptedError("Tarefa interrompida.")
        proc.stdin.write(task_token+"\n"); proc.stdin.flush()
        pending=None
        def emit(line):
          for record in output_records(line,n):
            if report: report.add(*record)
            self.root.after(0,self.append_record,record)
        for line in proc.stdout:
          if cancel.is_set(): break
          if line.startswith("__GUI_PROMPT__"):
            prompt=line[len("__GUI_PROMPT__"):].rstrip("\r\n")
            if pending is not None:
              raw=pending.rstrip("\r\n")
              if raw.rstrip()!=prompt.rstrip():
                suffix=prompt.rstrip()
                if suffix and raw.rstrip().endswith(suffix):
                  prefix=raw.rstrip()[:-len(suffix)].rstrip()
                  if prefix: emit(prefix)
                else: emit(pending)
              pending=None
            if report: report.add("campo","Pergunta",prompt,"EM CURSO")
            self.root.after(0,self.show_inline_prompt,prompt)
            value=inputs.get()
            if value is None or cancel.is_set(): break
            if report: report.add("campo","Resposta",value,"OK")
            try: proc.stdin.write(value+"\n"); proc.stdin.flush()
            except (OSError,ValueError): break
          elif line.startswith("__GUI_DONE__"):
            if pending is not None: emit(pending); pending=None
          else:
            if pending is not None: emit(pending)
            pending=line
        if pending is not None: emit(pending)
        rc=proc.wait()
        if cancel.is_set(): rc=130
        error=None
      except Exception as e:
        rc=130 if cancel.is_set() else 1; error=None if cancel.is_set() else str(e)
        if report and error: report.add("mensagem","Erro",error,"ERRO")
      report_path=None; report_error=None; elapsed=None
      if report:
        try:
          if cancel.is_set(): report.add("campo","Interrupção","Tarefa interrompida pelo usuário; alterações já realizadas não são revertidas.","CANCELADO")
          path=report.finish(rc,"CANCELADO" if rc==130 else None)
          report_path=str(path)
          elapsed=next((r["valor"] for r in reversed(report.rows) if r["campo"]=="Tempo total"),None)
        except Exception as exc: report_error=str(exc)
      self.root.after(0,self.task_finished,n,rc,error,report_path,report_error,elapsed)
    threading.Thread(target=worker,daemon=True).start()
  def task_finished(self,n,rc,error,report_path=None,report_error=None,elapsed=None):
    self.busy=False; self.proc=None; self.active_report=None
    self.nav_active=False; self.nav_numbers=[]; self.nav_widgets=[]
    status="SUCESSO" if rc==0 else "CANCELADO" if rc==130 else "ERRO"
    if error: self.append_record(("campo","Erro",error,"ERRO"))
    self.append_record(("painel","Título","RESULTADO DA EXECUÇÃO","—"))
    summary={"SUCESSO":"A operação foi concluída com sucesso.","CANCELADO":"A operação foi interrompida.","ERRO":"A operação terminou com erro. Consulte os detalhes e o LOG."}[status]
    self.append_record(("campo","Resumo",summary,status))
    if rc==130: self.append_record(("campo","Interrupção","Alterações já realizadas não são revertidas.","CANCELADO"))
    self.append_record(("campo","Código de saída",str(rc),status))
    self.append_record(("campo","Status",status,status))
    if elapsed is not None: self.append_record(("campo","Tempo total",elapsed,"—"))
    if report_error: self.append_record(("campo","Relatórios",report_error,"ERRO"))
    if report_path:
      self.report_directory=Path(report_path); self.last_report_directory=self.report_directory
      tk.Label(self.report_actions,text="Abrir:",bg="#111b2b",fg="#9da7b3",font=("DejaVu Sans",8,"bold")).pack(side="left",padx=(0,4))
      RoundedButton(self.report_actions,"LOG",lambda:self.open_log_viewer(self.report_directory),bg=THEMES[self.theme_name]["gold"],fg="#111827",accent=THEMES[self.theme_name]["gold"],height=27,width=64).pack(side="left",padx=2)
      for ext,label in (("html","HTML"),("csv","CSV"),("json","JSON"),("txt","TXT")):
        RoundedButton(self.report_actions,label,lambda e=ext:self.open_report(e),bg=THEMES[self.theme_name]["tile"],fg=THEMES[self.theme_name]["text"],accent=THEMES[self.theme_name]["border"],height=27,width=56).pack(side="left",padx=2)
      self.apply_theme(self.report_actions)
      self.task_footer.grid()
    if getattr(self,"prompt_panel",None) is not None and self.prompt_panel.winfo_exists(): self.prompt_panel.grid_remove()
    self.prompt_entry.configure(state="disabled"); self.send_button.set_enabled(False); self.send_button.grid_remove()
    color="#56d364" if rc==0 else GOLD if rc==130 else "#ff8b85"
    self.task_status.config(text=status,fg=self.theme_color(color,"text"))
    self.status.config(text=f"Menu {self.local_task_number(n)}: {status} — clique para ver a saída",fg=self.theme_color("#f2b33d","text"),cursor="hand2")
    output_canvas=getattr(self,"output_canvas",None)
    if output_canvas is not None and output_canvas.winfo_exists() and not getattr(self,"pending_category",None) and self.next_task is None:
      def reveal_result(canvas=output_canvas,task=n):
        try:
          if canvas.winfo_exists() and self.active_task==task and not getattr(self,"pending_category",None) and self.next_task is None:
            self.sync_output_canvas(); canvas.update_idletasks(); canvas.yview_moveto(1.0)
            canvas.after(80,lambda c=canvas,t=task:c.yview_moveto(1.0) if c.winfo_exists() and self.active_task==t else None)
        except tk.TclError: pass
      output_canvas.after(80,reveal_result)
    if getattr(self,"pending_category",None):
      self.selected_category=self.pending_category; self.pending_category=None; self.next_task=None
      self.root.after_idle(self.menu_screen)
    elif self.next_task is not None:
      next_n,attachments=self.next_task; self.next_task=None
      self.root.after_idle(lambda:self.run_task(next_n,attachments))

  def close(self):
    self.closing=True
    if self.session_expiry_job:
      try: self.root.after_cancel(self.session_expiry_job)
      except tk.TclError: pass
      self.session_expiry_job=None
    if self.busy: self.cancel_current_task()
    if self.busy and self.active_report:
      try:
        self.active_report.add("mensagem","Saída","Execução interrompida pelo fechamento da janela.","CANCELADO")
        self.active_report.finish(130,"CANCELADO")
      except Exception: pass
    self.user=""
    self.token=""
    self.root.destroy()

def show_install_notice(desktop_entry,app_entry):
  palette=THEMES["ModoDark"]
  root=tk.Tk(); root.title("GIT-MENU Desktop | Instalação concluída"); root.configure(bg=palette["base"]); root.resizable(False,False)
  screen_width,screen_height=root.winfo_screenwidth(),root.winfo_screenheight()
  width=min(860,max(640,screen_width-80)); height=min(680,max(520,screen_height-80)); x=max(0,(screen_width-width)//2); y=max(0,(screen_height-height)//2)
  root.geometry(f"{width}x{height}+{x}+{y}"); root.attributes("-topmost",True)
  confirmed={"ok":False}
  shell=tk.Frame(root,bg=palette["base"],highlightbackground=palette["gold"],highlightthickness=2,padx=22,pady=18)
  shell.pack(fill="both",expand=True,padx=10,pady=10); shell.grid_columnconfigure(0,weight=1); shell.grid_rowconfigure(2,weight=1)
  banner=BrandBanner(shell,height=104,github_style=True); banner.theme_name="ModoDark"; banner.compact=True; banner.grid(row=0,column=0,sticky="ew",pady=(0,12))
  summary=tk.Frame(shell,bg=palette["panel"],highlightbackground=palette["border"],highlightthickness=1,padx=14,pady=11)
  summary.grid(row=1,column=0,sticky="ew",pady=(0,8)); summary.grid_columnconfigure(1,weight=1)
  tk.Label(summary,text="✓",bg=palette["good"],fg="#ffffff",font=("Lato",20,"bold"),width=2,height=1).grid(row=0,column=0,rowspan=2,sticky="ns",padx=(0,13))
  tk.Label(summary,text="INSTALAÇÃO CONCLUÍDA",bg=palette["panel"],fg=palette["gold"],font=("DejaVu Sans",18,"bold"),anchor="w").grid(row=0,column=1,sticky="ew")
  tk.Label(summary,text="GIT-MENU Desktop está instalado e pronto para iniciar.",bg=palette["panel"],fg=palette["text"],font=("DejaVu Sans",11),anchor="w").grid(row=1,column=1,sticky="ew",pady=(4,0))
  cards=tk.Frame(shell,bg=palette["base"]); cards.grid(row=2,column=0,sticky="ew"); cards.grid_columnconfigure(0,weight=1)
  def info_card(row,number,title,value,detail,accent):
    card=tk.Frame(cards,bg=palette["panel"],highlightbackground=palette["border"],highlightthickness=1,padx=12,pady=9)
    card.grid(row=row,column=0,sticky="ew",pady=4); card.grid_columnconfigure(1,weight=1)
    tk.Label(card,text=number,bg=accent,fg=palette["base"],font=("Lato",10,"bold"),width=3,pady=4).grid(row=0,column=0,rowspan=3,sticky="ns",padx=(0,12))
    tk.Label(card,text=title.upper(),bg=palette["panel"],fg=accent,font=("DejaVu Sans",9,"bold"),anchor="w").grid(row=0,column=1,sticky="ew")
    value_label=tk.Label(card,text=value,bg=palette["panel"],fg=palette["text"],font=("DejaVu Sans",10,"bold"),anchor="w",justify="left",wraplength=620)
    value_label.grid(row=1,column=1,sticky="ew",pady=(2,0))
    if detail:
      detail_label=tk.Label(card,text=detail,bg=palette["panel"],fg=palette["muted"],font=("DejaVu Sans",9),anchor="w",justify="left",wraplength=620)
      detail_label.grid(row=2,column=1,sticky="ew",pady=(2,0))
      card.bind("<Configure>",lambda event,labels=(value_label,detail_label):[label.configure(wraplength=max(240,event.width-90)) for label in labels])
  info_card(0,"01","Ícone na Área de Trabalho","Atalho do GIT-MENU Desktop",str(desktop_entry),palette["gold"])
  info_card(1,"02","Menu Iniciar / aplicativos","Desenvolvimento  →  GIT-MENU Desktop",str(app_entry),palette["accent"])
  note=tk.Frame(shell,bg=palette["tile"],highlightbackground=palette["border"],highlightthickness=1,padx=12,pady=8)
  note.grid(row=3,column=0,sticky="ew",pady=(7,0)); note.grid_columnconfigure(1,weight=1)
  tk.Frame(note,bg=palette["gold"],width=4).grid(row=0,column=0,rowspan=2,sticky="ns",padx=(0,10))
  tk.Label(note,text="INICIALIZAÇÃO",bg=palette["tile"],fg=palette["gold"],font=("Noto Sans",8,"bold"),anchor="w").grid(row=0,column=1,sticky="ew")
  tk.Label(note,text="Use um dos atalhos acima para abrir o programa. Não é necessário executar novamente o Ajuste.sh.",bg=palette["tile"],fg=palette["text"],font=("Noto Sans",9),anchor="w",justify="left",wraplength=620).grid(row=1,column=1,sticky="ew",pady=(3,0))
  actions=tk.Frame(shell,bg=palette["base"]); actions.grid(row=4,column=0,pady=(12,0))
  def accept():
    confirmed["ok"]=True; root.destroy()
  RoundedButton(actions,"OK",accept,bg=palette["gold"],fg=palette["base"],accent=palette["gold"],height=40,width=138).pack()
  root.protocol("WM_DELETE_WINDOW",root.destroy); root.mainloop()
  if not confirmed["ok"]: raise SystemExit(1)

if __name__=="__main__":
  if len(sys.argv)==4 and sys.argv[1]=="--install-notice": show_install_notice(sys.argv[2],sys.argv[3])
  else:
    root=tk.Tk(); app=App(root)
    if sys.argv[1:]==["--maximize"]:
      try: root.state("zoomed")
      except tk.TclError:
        try: root.attributes("-zoomed",True)
        except tk.TclError:
          sw=root.winfo_screenwidth(); sh=root.winfo_screenheight(); root.geometry(f"{sw}x{max(1,sh-48)}+0+24")
    root.protocol("WM_DELETE_WINDOW",app.close); root.mainloop()
GITHUB_MANAGER_GUI_PY_EOF_3B82D1
chmod 700 "$GUI_TMP" || fail 'Não foi possível proteger a interface Python temporária.'
mv -f -- "$GUI_TMP" "$GUI" || fail 'Não foi possível instalar atomicamente a interface Python.'
ui_progress "Interface Python instalada"
chmod 700 "$APP" "$GUI"
bash -n "$APP" || { printf 'Erro de sintaxe no núcleo Bash.\n' >&2; exit 1; }
python3 -m py_compile "$GUI" || { printf 'Erro de sintaxe na interface gráfica.\n' >&2; exit 1; }
ui_progress "Validação preliminar Bash/Python"
DESKTOP_ENTRY_TMP="$(mktemp "$DESKTOP_DIR/.GitHub-Manager.desktop.XXXXXXXX")" || fail 'Não foi possível preparar o atalho da Área de Trabalho.'
cat > "$DESKTOP_ENTRY_TMP" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=GIT-MENU Desktop
Comment=Gerenciador gráfico de repositórios GitHub
Exec=python3 "$GUI"
Icon=applications-development
Terminal=false
Categories=Development;Network;
StartupNotify=true
EOF
chmod 755 "$DESKTOP_ENTRY_TMP" || fail 'Não foi possível proteger o atalho temporário.'
mv -f -- "$DESKTOP_ENTRY_TMP" "$DESKTOP_ENTRY" || fail 'Não foi possível instalar atomicamente o atalho da Área de Trabalho.'
chmod 755 "$DESKTOP_ENTRY"
ui_progress "Atalho da área de trabalho criado"
[[ ! -L "$APP_ENTRY" ]] || fail 'O atalho do menu tornou-se um link simbólico; cópia bloqueada.'
APP_ENTRY_TMP="$(mktemp "$HOME/.local/share/applications/.GitHub-Manager.desktop.XXXXXXXX")" || fail 'Não foi possível preparar o atalho do menu.'
if ! cp -- "$DESKTOP_ENTRY" "$APP_ENTRY_TMP" || ! chmod 755 "$APP_ENTRY_TMP" || ! mv -f -- "$APP_ENTRY_TMP" "$APP_ENTRY"; then
  rm -f -- "$APP_ENTRY_TMP"
  fail 'Falha ao instalar atomicamente o atalho do menu.'
fi
command -v gio >/dev/null 2>&1 && gio set "$DESKTOP_ENTRY" metadata::trusted true 2>/dev/null || :
ui_progress 'Atalho do menu criado'
ui_panel 'ETAPA 4/4 | VALIDAÇÃO FINAL'
bash -n "$APP" || fail 'O núcleo Bash criado falhou na validação final.'
ui_field 'Sintaxe Bash' 'OK' "$UI_GREEN"
ui_progress 'Núcleo Bash validado'
python3 -m py_compile "$GUI" || fail 'A interface Python criada falhou na validação final.'
ui_field 'Sintaxe Python' 'OK' "$UI_GREEN"
created_files=("$APP" "$GUI" "$REPORTER" "$DESKTOP_ENTRY" "$APP_ENTRY" "$BACKUP/rollback.sh" "$BACKUP/ambiente.txt")
[[ ! -e "$BACKUP/pacotes-instalados.txt" ]] || created_files+=("$BACKUP/pacotes-instalados.txt")
for created_file in "${created_files[@]}"; do
  [[ -f "$created_file" && ! -L "$created_file" && -O "$created_file" && -r "$created_file" ]] || fail "Arquivo sem acesso do usuário: $created_file"
done
ui_progress 'Interface Python validada'
trap - EXIT
ui_field 'Atalho' 'CRIADO' "$UI_GREEN"
ui_progress 'Arquivos de instalação validados'
REPORT_DIR="$(python3 "$REPORTER" reserve prep "$DESKTOP_DIR")" || REPORT_DIR=''
REPORT_STEM="${REPORT_DIR##*/}"
ui_progress 'Instalação finalizada'
ui_panel 'RESUMO | INSTALAÇÃO CONCLUÍDA'
ui_field 'Status' 'SUCESSO' "$UI_GREEN"
ui_field 'Tempo total' "$((SECONDS-UI_START)) s"
ui_field 'Atalho' "$DESKTOP_ENTRY"
ui_field 'Núcleo' "$APP"
ui_field 'Interface' "$GUI"
ui_field 'Backup' "$BACKUP"
ui_field 'Rollback' "$BACKUP/rollback.sh"
ui_field 'Relatórios' "$REPORT_DIR"
ui_field 'Prefixo' "$REPORT_STEM"
ui_close
PREP_EVENTS=("${UI_EVENTS[@]}")

write_preparation_reports() {
  [[ -n "$REPORT_DIR" && -d "$REPORT_DIR" && ! -L "$REPORT_DIR" ]] || return 1
  python3 "$REPORTER" prep "$REPORT_DIR" 3< <(printf '%s\0' "${PREP_EVENTS[@]}")
}

find_report_viewer() {
  local format=$1 viewer
  VIEWER=()
  viewer="$(python3 "$REPORTER" viewer "$format")" || return 1
  [[ -n "$viewer" ]] || return 1
  VIEWER=("$viewer")
}
open_preparation_report() {
  local format=$1 path viewer
  path="$REPORT_DIR/$REPORT_STEM.$format"
  [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] || { ui_field 'Aviso' 'Sessão gráfica indisponível'; return 1; }
  [[ -f "$path" && ! -L "$path" ]] || { ui_field 'Aviso' 'Relatório indisponível'; return 1; }
  viewer="$(python3 "$REPORTER" open-report "$path" "$format")" || {
    ui_field 'Aviso' "Não foi possível abrir o relatório $(printf %s "$format" | tr "[:lower:]" "[:upper:]")." "$UI_RED"
    return 1
  }
  ui_field 'Visualizador' "$viewer | $(printf %s "$format" | tr "[:lower:]" "[:upper:]")" "$UI_GREEN"
}
reports_ok=0
ui_panel 'RELATÓRIOS DA PREPARAÇÃO'
for ext in txt json csv html; do
  if find_report_viewer "$ext"; then ui_field "$(printf %s "$ext" | tr "[:lower:]" "[:upper:]")" "${VIEWER[0]}" "$UI_GREEN"
  else ui_field "$(printf %s "$ext" | tr "[:lower:]" "[:upper:]")" 'Visualizador não instalado' "$UI_YELLOW"; fi
done
ui_field 'Formatos' 'TXT | JSON | CSV | HTML'
if write_preparation_reports; then
  reports_ok=1; verified_reports=0
  for ext in txt json csv html; do
    report_path="$REPORT_DIR/$REPORT_STEM.$ext"
    if [[ ! -f "$report_path" || -L "$report_path" || ! -O "$report_path" || ! -r "$report_path" ]]; then
      reports_ok=0
      ui_field 'Aviso' "Relatório sem acesso: $ext" "$UI_RED"
    else
      verified_reports=$((verified_reports+1))
      ui_field "Arquivo $(printf %s "$ext" | tr "[:lower:]" "[:upper:]")" "Validado | $verified_reports/4" "$UI_GREEN"

    fi
  done
  if (( reports_ok )); then ui_field 'Relatórios' '4 arquivos gerados e legíveis' "$UI_GREEN"; fi
  if (( ! reports_ok )); then ui_field "Verificação" "$verified_reports/4 arquivos legíveis" "$UI_RED"; fi
else
  ui_field 'Aviso' 'Não foi possível gerar os relatórios.' "$UI_RED"
fi
ui_close
if (( reports_ok )) && [[ -t 0 ]]; then
  while :; do
    ui_panel 'RELATÓRIOS DA PREPARAÇÃO | ABERTURA'
    if (( UI_WIDTH >= 140 )); then
      tile=$(((UI_WIDTH-4-12)/5)); rem=$((UI_WIDTH-4-12-tile*5))
      ui_edge; printf ' '; ui_cell '[1] TXT - Texto' "$tile" "$UI_WHITE"; ui_divider
      ui_cell '[2] JSON - Dados' "$tile" "$UI_WHITE"; ui_divider
      ui_cell '[3] CSV - Planilha' "$tile" "$UI_WHITE"; ui_divider
      ui_cell '[4] HTML - Web' "$tile" "$UI_WHITE"; ui_divider
      ui_cell '[ENTER] Abrir programa' "$((tile+rem))" "$UI_GREEN"; printf ' '; ui_edge; printf '\n'
    elif (( UI_WIDTH >= 58 )); then
      ui_line '[1] TXT | [2] JSON | [3] CSV | [4] HTML | ENTER: Abrir' "$UI_WHITE"
    elif (( UI_WIDTH >= 36 )); then
      ui_line '1:TXT 2:JSON 3:CSV 4:HTML ENTER' "$UI_WHITE"
    else
      ui_line '1 2 3 4 ENTER' "$UI_WHITE"
    fi
    ui_border
    if (( UI_WIDTH >= 45 )); then
      choice_prompt='Escolha: 1, 2, 3, 4 ou ENTER: '
    else
      choice_prompt='ENTER: '
    fi
    ui_line "$choice_prompt" "$UI_YELLOW"
    ui_close
    if (( UI_TTY )); then printf '\033[2A\r\033[%dC' "$((2+${#choice_prompt}))"; else printf '\n'; fi
    if [[ -r /dev/tty && -w /dev/tty ]]; then
      IFS= read -r choice </dev/tty || break
    else
      IFS= read -r choice || break
    fi
    if (( UI_TTY )); then printf '\n'; fi
    case "$choice" in
      1) ui_panel 'ABRIR TXT'; open_preparation_report txt || :; ui_close;;
      2) ui_panel 'ABRIR JSON'; open_preparation_report json || :; ui_close;;
      3) ui_panel 'ABRIR CSV'; open_preparation_report csv || :; ui_close;;
      4) ui_panel 'ABRIR HTML'; open_preparation_report html || :; ui_close;;
      '') break;;
      *) ui_panel 'OPÇÃO INVÁLIDA'; ui_line 'Escolha 1 a 4 ou pressione ENTER.' "$UI_YELLOW"; ui_close;;
    esac
  done
fi
ui_panel 'GIT-MENU Desktop | INICIALIZAÇÃO'
if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]; then
  if ! python3 "$GUI" --install-notice "$DESKTOP_ENTRY" "$APP_ENTRY"; then
    ui_field 'Aplicativo' 'A inicialização foi cancelada antes da confirmação.' "$UI_YELLOW"
    ui_close
    exit 0
  fi
  GUI_LAUNCH_LOG="$BASE/gui-launch.log"
  : > "$GUI_LAUNCH_LOG"; chmod 600 "$GUI_LAUNCH_LOG"
  nohup python3 "$GUI" --maximize </dev/null >"$GUI_LAUNCH_LOG" 2>&1 &
  app_pid=$!
  sleep 0.8
  if kill -0 "$app_pid" 2>/dev/null; then
    ui_field 'Aplicativo' 'Inicialização solicitada' "$UI_GREEN"
  elif wait "$app_pid"; then
    ui_field 'Aplicativo' 'Inicialização concluída' "$UI_GREEN"
  else
    ui_field 'Aviso' "A interface encerrou durante a inicialização. Detalhes: $GUI_LAUNCH_LOG" "$UI_RED"
  fi
else
  ui_field 'Aplicativo' 'Sessão gráfica X11 indisponível; use o atalho.'
fi
ui_close
