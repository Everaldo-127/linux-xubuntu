#!/usr/bin/env bash
# RDP-VM Manager
# Autor: Everaldo Costa Silva
# Licença: MIT
# SPDX-License-Identifier: MIT
# Finalidade: preparar máquinas Linux locais e remotas para acesso RDP.
# Instala e configura XRDP e XorgXRDP, verifica serviços, portas e firewall
# quando disponível, e instala separadamente Remmina, FreeRDP e RDesktop.
# Detecta a distribuição e o gerenciador de pacotes, preserva pacotes existentes,
# mantém backup de configuração e rollback, gera LOG e relatórios TXT, HTML,
# CSV e JSON, e oferece manual interativo de configuração e conexão RDP.
umask 077
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
# Preserve UTF-8 where available; use ASCII rendering on legacy terminals.
export LC_ALL=C.UTF-8
ASCII_MODE=0
if [[ ${TERM:-dumb} == dumb || ${RDP_ASCII:-0} == 1 ]]; then ASCII_MODE=1; fi
if command -v locale >/dev/null 2>&1; then
    if [[ $(locale charmap 2>/dev/null) != UTF-8 ]]; then export LC_ALL=C; ASCII_MODE=1; fi
fi
W=76; if [[ -t 1 ]] && command -v tput >/dev/null; then COLUMNS=$(tput cols 2>/dev/null) || COLUMNS=76; fi; if [[ -t 1 && ${COLUMNS:-76} =~ ^[0-9]+$ ]]; then W=$((${COLUMNS:-76}-1)); ((W>120)) && W=120; ((W<20)) && W=20; fi; C=; R=; B=; V=; T=
COLORS=0
if [[ $ASCII_MODE == 0 && -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR+x} ]] && command -v tput >/dev/null; then
    COLORS=$(tput colors 2>/dev/null) || COLORS=0
fi
if [[ $COLORS =~ ^[0-9]+$ ]] && ((COLORS>=8)); then
    T=$'\033[33m'; C=$'\033[33m'; R=$'\033[0m'; B=$'\033[43;37m'; V=$'\033[94m'
    if ((COLORS>=16)); then T=$'\033[93m'; C=$'\033[93m'; B=$'\033[103;30m'; V=$'\033[94m'; fi
fi
ui_printf(){
    if ((ASCII_MODE==0)); then builtin printf "$@"; return; fi
    local out arg
    builtin printf -v out "$@" || return
    out=${out//█/#}; out=${out//░/.}; out=${out//—/-}; out=${out//→/>}
    local from='áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ' to='aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC' i
    for ((i=0;i<${#from};i++)); do out=${out//${from:i:1}/${to:i:1}}; done
    builtin printf '%s' "$out"
}
repeat(){ local s; printf -v s '%*s' "$2" ''; ui_printf '%s' "${s// /$1}"; }
edge(){ local i shade; if [[ -n $C && ${COLORS:-0} -ge 256 ]]; then for ((i=0;i<W;i++)); do case $((i*5/W)) in 0) shade=136;; 1) shade=178;; 2) shade=226;; 3) shade=178;; *) shade=136;; esac; ui_printf '\033[38;5;%sm█' "$shade"; done; ui_printf '%s\n' "$R"; else ui_printf '%s' "$C"; repeat '█' "$W"; ui_printf '%s\n' "$R"; fi; }
# Normalizar dados externos para evitar controles, tabulações e caracteres de largura ambígua.
clean(){ local s="$1" c i; CLEAN=; for ((i=0;i<${#s};i++)); do c=${s:i:1}; case "$c" in [a-zA-Z0-9]|[àáâãäèéêëìíîïòóôõöùúûüçÀÁÂÃÄÈÉÊËÌÍÎÏÒÓÔÕÖÙÚÛÜÇ]|[[:blank:]]|[[:punct:]]|█|░|—) if [[ $c == $'\t' ]]; then CLEAN+=' '; else CLEAN+="$c"; fi;; *) CLEAN+='?';; esac; done; }
row(){ local s; clean "$1"; s=$CLEAN; while ((${#s}>W-4)); do ui_printf '%s█%s %s %s█%s\n' "$C" "$R" "${s:0:W-4}" "$C" "$R"; s=${s:$((W-4))}; done; ui_printf '%s█%s %s%s %s█%s\n' "$C" "$R" "$s" "$(repeat ' ' "$((W-4-${#s}))")" "$C" "$R"; }
center(){ local s n; clean "$1"; s=$CLEAN; if ((${#s}>W-4)); then row "$s"; return; fi; n=$(((W-4-${#s})/2)); row "$(repeat ' ' "$n")$s"; }
label(){ local k v s; clean "$1"; k=$CLEAN; clean "$2"; v=$CLEAN; if ((${#k}>18 || ${#v}>W-25)); then row "$k | $v"; return; fi; s="$k$(repeat ' ' "$((18-${#k}))")"; ui_printf '%s█%s %s%s%s | %s%s%s%s %s█%s\n' "$C" "$R" "$B" "$s" "$R" "$V" "$v" "$(repeat ' ' "$((W-25-${#v}))")" "$R" "$C" "$R"; }
title(){
    local t n i shade ch
    clean "$1"; t=$CLEAN
    if ((${#t}>W-2)); then row "$t"; return; fi
    n=$(((W-2-${#t})/2)); t="$(repeat ' ' "$n")$t$(repeat ' ' "$((W-2-n-${#t}))")"
    ui_printf '%s█%s' "$C" "$R"
    if [[ -n $C && ${COLORS:-0} -ge 256 ]]; then
        for ((i=0;i<W-2;i++)); do
            case $((i*5/(W-2))) in 0|4) shade=178;; 1|3) shade=220;; *) shade=226;; esac
            ui_printf '\033[1;38;5;16;48;5;%sm%s' "$shade" "${t:i:1}"
        done
    elif [[ -n $C ]]; then ui_printf '\033[1;30;43m%s' "$t"
    else ui_printf '%s' "$t"; fi
    ui_printf '%s%s█%s\n' "$R" "$C" "$R"
}
option(){
    local number text="$1" name="${2:-}" chunk i ch style pos=0 start=-1 end=-1
    clean "$text"; text=$CLEAN; number=${text%% *}
    if [[ -n $name && $text == *"$name"* ]]; then chunk=${text%%"$name"*}; start=${#chunk}; end=$((start+${#name})); fi
    while ((pos<${#text})); do
        chunk=${text:pos:W-4}; ui_printf '%s█%s ' "$C" "$R"
        for ((i=0;i<${#chunk};i++)); do
            ch=${chunk:i:1}; style=${MENU_INK:-}
            if ((pos+i<${#number})); then style=$B; fi
            if ((pos+i>=start && pos+i<end)); then style=$B; fi
            ui_printf '%s%s%s' "$style" "$ch" "$R"
        done
        ui_printf '%s %s█%s\n' "$(repeat ' ' "$((W-4-${#chunk}))")" "$C" "$R"
        pos=$((pos+${#chunk}))
    done
}
banner_line(){
    local text="$1" shade="$2" pad=$(((W-4-${#1})/2))
    local ink="$C"; case $shade in 228|227|226|220) [[ -z $C ]] || ink=$'\033[1;33m';; esac; case $shade in 45) shade=226;; 39) shade=220;; 33) shade=178;; 27) shade=136;; esac
    if [[ -n $C && ${COLORS:-0} -ge 256 ]]; then printf -v ink '\033[1;38;5;%sm' "$shade"; fi
    ui_printf '%s█%s %s%s%s%s %s█%s\n' "$C" "$R" "$(repeat ' ' "$pad")" "$ink" "$text" "$R$(repeat ' ' "$((W-4-pad-${#text}))")" "$C" "$R"
}
header_info(){
    local text="$1" ink="$2" pad right
    clean "$text"; text=$CLEAN
    if ((${#text}>W-4)); then row "$text"; return; fi
    pad=$(((W-4-${#text})/2)); right=$((W-4-pad-${#text}))
    ui_printf '%s█%s %s%s%s%s%s %s█%s\n' "$C" "$R" "$(repeat ' ' "$pad")" "$ink" "$text" "$R" "$(repeat ' ' "$right")" "$C" "$R"
}
menu(){
    edge; row ''
    if ((W>=73 && ASCII_MODE==0)); then
        banner_line '⣿⣿⣿⣆⢰⣿⣿⣿⣦ ⢠⣿⣿⣷⡄  ⢾⡆  ⢰⡷⢸⣇   ⣸⡇   ⣿⡄   ⣾⡆                             ' 228
        banner_line '⣿ ⠈⣿⢸⣿ ⠈⢻⡇⢸⣿ ⠘⣿  ⠸⣷  ⣾⠇⢸⣿⡄ ⢀⣿⡇   ⣿⣷  ⢸⣿⡇ ⣠⣤⣀ ⢀⣄⣤⣄  ⢀⣤⣄  ⢀⣤⣤⡀ ⢀⣤⣤⡀⢀⣄⣠⣄' 227
        banner_line '⣿⣤⣴⡿⢸⣿  ⢸⣿⢸⣿⣀⣰⡿   ⢿⡄⢰⡿ ⢸⣿⣧ ⣸⣿⡇   ⣿⣿⡆ ⣿⣿⡇⢰⡿⠛⢿⡆⢸⣿⠛⢻⣇⢠⣿⠛⢻⣧ ⣾⠟⠻⣷ ⣾⠟⠻⣷⢸⣿⠛⠛' 226
        banner_line '⣿⠛⣿⡅⢸⣿  ⢸⡟⢸⣿⠿⠟⠁⣾⣿⡷⠸⣧⣼⠇ ⢸⡇⢿⣤⡿⢸⡇   ⣿⠘⣿⣸⡇⣿⡇⣿⡇ ⢸⣧⢸⡇ ⢸⣿⢸⡇  ⣿⢸⣿  ⣿ ⣿⣿⣿⡿⢸⣿  ' 220
        banner_line '⣿ ⠸⣿⠘⣿⣤⣴⣿⠃⢸⣿       ⢿⡿  ⢸⡇⠘⣿⠇⢸⡇   ⣿ ⢹⣿ ⣿⡇⢸⣷⣤⣾⣿⢸⡇ ⢸⣿⠘⣿⣤⣼⣿ ⣿⣦⣴⣿⡆⢿⣦⣤⣦⢸⣿  ' 226
        banner_line '⠛  ⠙ ⠛⠛⠋⠁  ⠋       ⠘⠃  ⠘⠃ ⠉ ⠘⠃   ⠛  ⠁ ⠙⠁ ⠙⠛⠉⠃⠈⠃ ⠈⠋ ⠈⠛⠋⠛ ⣬⠛⢋⣿ ⠈⠙⠛⠁⠈⠋  ' 227
        banner_line '                                                        ⠻⣿⣿⠏         ' 228
    else
        title 'RDP-VM Manager'
    fi
    row ''; banner_line "$(repeat '█' "$((W-4))")" 33
    row ''; header_info 'Autor: Everaldo Costa Silva' "$B"; header_info 'Licença: MIT' "$B"
    header_info 'Instalação e gerenciamento de serviços RDP' "$T"; header_info 'XRDP | Remmina | FreeRDP | RDesktop' "$V"
    edge
    title 'MENU PRINCIPAL'; row ''
    local MENU_INK="$V"
    option '1 - Preparar máquina LOCAL (XRDP)' XRDP
    option '2 - Preparar máquina REMOTA / VM (XRDP)' XRDP
    option '3 - Instalar Remmina (Remote Desktop)' Remmina
    option '4 - Instalar FreeRDP (Remote Desktop)' FreeRDP
    option '5 - Instalar RDesktop (Remote Desktop)' RDesktop
    MENU_INK="$T"
    option '6 - Ver LOG na tela'
    option '7 - Ver resumo da preparação'
    option '8 - Como ABRIR o RDP da LOCAL e da REMOTA'
    option '9 - Instalar Chromium'
    option '10 - Instalar Firefox'
    option '11 - Abrir documentação do programa'
    row ''; option '0 - SAIR'; row ''; edge; ui_printf '\n'
    :
}


# Abrir o manual oficial com o aplicativo padrão do ambiente gráfico,
# sem privilégios administrativos e sem bloquear a interface principal.
open_program_documentation(){
    local url='https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/RDP-VM_Manager_Manual.pdf'
    local opener
    if [[ -z ${DISPLAY:-} && -z ${WAYLAND_DISPLAY:-} ]]; then
        printf '%s\n' 'Nenhuma sessão gráfica detectada para abrir a documentação.'
        printf 'Acesse pelo navegador: %s\n' "$url"
        return 1
    fi
    for opener in xdg-open gio kde-open6 kde-open5 sensible-browser; do
        command -v "$opener" >/dev/null 2>&1 || continue
        if [[ $opener == gio ]]; then
            (gio open "$url" </dev/null >/dev/null 2>&1 8<&- 9<&-) &
        else
            ("$opener" "$url" </dev/null >/dev/null 2>&1 8<&- 9<&-) &
        fi
        printf 'Abertura solicitada ao aplicativo padrão: %s\n' "$opener"
        return 0
    done
    printf '%s\n' 'Nenhum aplicativo para abrir links foi encontrado.'
    printf 'Abra manualmente no navegador: %s\n' "$url"
    return 1
}

if [[ ${1:-} == --preview ]]; then menu; title 'RESUMO'; label 'Programa' 'XRDP'; label 'Rótulo longo acima de dezoito' 'Valor'; label 'LOG' '/caminho/muito/longo/para/testar/o/alinhamento/do/painel/sem/quebrar/as/bordas/do/programa'; row $'linha\tcom controle\033 e 漢字'; title 'NAVEGAÇÃO'; label 'Porta' '3389/TCP'; label 'Status' 'Ativo'; label 'Texto' 'áéíóú ç'; row ''; title 'NAVEGAÇÃO'; option '1 - Ver LOG na tela'; option '2 - Abrir LOG em uma nova tela'; option '3 - Reparar instalação e ativação'; option '4 - Restaurar serviço (reinstalar pacotes)'; option '5 - Revisar serviço novamente'; option '6 - Voltar ao MENU'; option '0 - SAIR'; edge; exit; fi
if (( EUID == 0 )); then printf '%s\n' 'Execute como usuário comum; o programa solicitará sudo.'; exit 1; fi
command -v sudo >/dev/null || { printf '%s\n' 'sudo ausente: autorização administrativa necessária.'; exit 1; }
sudo -v || exit 1
# Sem locks adicionais do programa; gerenciadores mantêm seus locks transacionais.
for bootstrap in mkdir mktemp date sleep; do command -v "$bootstrap" >/dev/null || { printf "Ferramenta de inicialização ausente: %s\n" "$bootstrap"; exit 1; }; done
DESK=; if command -v xdg-user-dir >/dev/null; then DESK=$(xdg-user-dir DESKTOP 2>/dev/null); fi; [[ $DESK == "$HOME/"* && $DESK != "$HOME/" ]] || DESK="$HOME/Desktop"
DIR="$DESK/LOG-RDP"; [[ ! -L $DIR ]] || exit 1; mkdir -p -- "$DIR" || exit 1; [[ -O $DIR && ! -L $DIR ]] || exit 1
new_log(){
    local stamp file attempt
    for ((attempt=0;attempt<5;attempt++)); do
        stamp=$(date +%d%m%Y%H%M%S) || return 1
        file="$DIR/logdexecução${stamp}.log"
        if (set -o noclobber; printf 'Tipo: %s\n' "$1" > "$file") 2>/dev/null; then
            printf '%s\n' "$file"; return 0
        fi
        [[ -e $file || -L $file ]] || return 1
        sleep 1
    done
    return 1
}
PREP=$(new_log "Preparação do ambiente") || exit 1
LOG=$PREP; M=; DIST=; INIT=; FAIL=0
# Painel contínuo: a apresentação nunca altera o retorno do comando.
PANEL_ACTIVE=0; PANEL_TOTAL=0; PANEL_STEP=0
panel_line(){
    if ((PANEL_ACTIVE)); then row "$1" >&2; else printf '%s\n' "$1" >&2; fi
}
panel_read(){
    local line rc pending= started=$SECONDS heartbeat=${1:-0}
    while :; do
        line=
        if ((heartbeat && PANEL_ACTIVE)); then
            IFS= read -r -t 5 line; rc=$?
        else
            IFS= read -r line; rc=$?
        fi
        if ((rc==0)); then
            [[ -z $pending$line ]] || panel_line "$pending$line"
            pending=
        elif ((rc>128)); then
            pending=$pending$line
            panel_line "Em execução... $((SECONDS-started))s decorridos"
        else
            [[ -z $pending$line ]] || panel_line "$pending$line"
            break
        fi
    done
    return 0
}
panel_stream(){
    # Gerenciadores usam CR em barras de download: cada atualização ocupa
    # uma linha; a borda nunca é sobrescrita.
    if command -v tr >/dev/null; then
        tr '\r' '\n' | panel_read "${1:-0}"
    else
        panel_read "${1:-0}"
    fi
    return 0
}
panel_begin(){
    PANEL_ACTIVE=1; PANEL_STEP=0; PANEL_TOTAL=$2
    edge >&2; title "$1" >&2; row '' >&2
}
log(){
    printf '%s\n' "$*" >> "$LOG"
    printf '%s\n' "$*" | panel_stream
}
run(){
    local rc=0
    local -a status
    log "Executando: $*"
    if command -v tee >/dev/null; then
        "$@" 2>&1 | tee -a "$LOG" | panel_stream 1
        status=("${PIPESTATUS[@]}")
        rc=${status[0]}
        if ((${status[1]:-0})); then panel_line '[ALERTA] Falha ao gravar LOG.'; fi
    else
        # tee normalmente faz parte do conjunto básico; não bloquear sua instalação.
        "$@" 2>&1 | panel_stream 1
        status=("${PIPESTATUS[@]}"); rc=${status[0]}
        log '[ALERTA] tee indisponível; saída exibida diretamente.'
    fi
    if ((rc)); then log "[ERRO] Comando ${1##*/}: código $rc"; fi
    return "$rc"
}
stage_bar(){
    local p=$1 desc=$2 filled slots=20
    ((W>=60)) || slots=8
    filled=$((p*slots/100))
    if ((ASCII_MODE)); then
        panel_line "$(printf '[%s%s] %3d%% | %s' "$(repeat '#' "$filled")" "$(repeat '-' "$((slots-filled))")" "$p" "$desc")"
    else
        panel_line "$(printf '[%s%s] %3d%% | %s' "$(repeat '█' "$filled")" "$(repeat '░' "$((slots-filled))")" "$p" "$desc")"
    fi
}
stage(){
    local p=$1 description=$2
    if ((PANEL_ACTIVE && PANEL_TOTAL>0)); then
        PANEL_STEP=$((PANEL_STEP+1))
        ((PANEL_STEP<=PANEL_TOTAL)) || PANEL_STEP=$PANEL_TOTAL
        p=$(((PANEL_STEP-1)*100/PANEL_TOTAL))
        stage_bar "$p" "ETAPA $PANEL_STEP/$PANEL_TOTAL - $description"
    else
        stage_bar "$p" "$description"
    fi
}
panel_finish(){
    local rc=$1 description=$2 p=0
    if ((rc==0 && PANEL_STEP==PANEL_TOTAL)); then
        stage_bar 100 "$description - SUCESSO"
    elif ((rc==0)); then
        if ((PANEL_TOTAL>0)); then p=$((PANEL_STEP*100/PANEL_TOTAL)); fi
        stage_bar "$p" "$description - EXECUÇÃO ENCERRADA"
    else
        if ((PANEL_TOTAL>0 && PANEL_STEP>0)); then p=$(((PANEL_STEP-1)*100/PANEL_TOTAL)); fi
        stage_bar "$p" "$description - PENDÊNCIAS (código $rc)"
        panel_line 'Etapas não concluídas não são contabilizadas como sucesso.'
    fi
    if ((PANEL_ACTIVE)); then row '' >&2; edge >&2; fi
    PANEL_ACTIVE=0; PANEL_TOTAL=0; PANEL_STEP=0
}
progress(){ stage "$1" 'Preparando ambiente'; }
live_err(){ if command -v tee >/dev/null; then tee -a "$LOG" | panel_stream; else panel_stream; fi; }
# Pacman: não contornar a proteção de transações nem apagar locks ativos.
pacman_lock_path(){
    local db=/var/lib/pacman
    if command -v pacman-conf >/dev/null; then
        db=$(pacman-conf DBPath) || return 1
    fi
    [[ $db == /* && -n $db ]] || return 1
    printf '%s/db.lck\n' "${db%/}"
}
pacman_idle(){
    local lock=$1 owners rc
    command -v fuser >/dev/null && command -v pgrep >/dev/null || return 2
    sudo -v || return 2
    owners=$(sudo fuser "$lock" 2>&1); rc=$?
    if ((rc==0)); then log "Lock utilizado por: $owners"; return 1; fi
    if ((rc!=1)) || [[ -n $owners ]]; then log "[ALERTA] Não foi possível verificar o lock: $owners"; return 2; fi
    pgrep -x 'pacman|pamac|pamac-daemon|packagekitd|yay|paru|makepkg' >/dev/null
    rc=$?
    case $rc in 0) return 1;; 1) return 0;; *) return 2;; esac
}
pacman_wait(){
    local lock=$1 seconds=0 answer stamp now idle_rc
    while [[ -e $lock || -L $lock ]]; do
        if ((seconds==0)); then log "[ALERTA] Pacman: aguardando liberação de $lock"; fi
        if ((seconds>=10 && seconds%10==0)); then
            pacman_idle "$lock"; idle_rc=$?
            if ((idle_rc==0)) && [[ -f $lock && ! -L $lock ]]; then
                stamp=$(sudo stat -c '%d:%i:%Y:%s' -- "$lock") || return 1
                log "[ALERTA] Possível lock abandonado: nenhum gerenciador ou usuário do arquivo identificado."
                if [[ ${BROWSER_UNATTENDED:-0} == 0 ]] && [[ -t 0 || -t 1 ]] && [[ -r /dev/tty ]]; then
                    panel_line 'Confirma a remoção SOMENTE do lock abandonado? Digite SIM:'
                    IFS= read -r answer </dev/tty || return 1
                    if [[ $answer == SIM ]]; then
                        pacman_idle "$lock" || { log '[ALERTA] Estado mudou; lock preservado.'; return 1; }
                        now=$(sudo stat -c '%d:%i:%Y:%s' -- "$lock") || return 1
                        [[ $now == "$stamp" && -f $lock && ! -L $lock ]] || { log '[ALERTA] Lock mudou; preservado.'; return 1; }
                        run sudo unlink -- "$lock" || return 1
                        log 'Lock abandonado removido; retomando Pacman.'
                        continue
                    fi
                    log '[ALERTA] Lock preservado por decisão do usuário.'
                    return 1
                fi
            fi
        fi
        if ((seconds>=120)); then log "[ERRO] Pacman ainda ocupado após 120 segundos: $lock"; return 1; fi
        log "Aguardando Pacman: ${seconds}s/120s"
        sleep 5
        seconds=$((seconds+5))
    done
    return 0
}
pacman_transaction(){
    local lock rc attempt=0
    lock=$(pacman_lock_path) || { log '[ERRO] DBPath do Pacman não identificado'; return 1; }
    while ((attempt<3)); do
        pacman_wait "$lock" || return 1
        run sudo pacman "$@" && return 0
        rc=$?
        [[ -e $lock || -L $lock ]] || return "$rc"
        attempt=$((attempt+1))
        log "[ALERTA] Nova transação concorrente; tentativa $attempt/3"
    done
    return 1
}
# Catálogo local não comprova origem oficial: registrar esta limitação.
# Referências dos catálogos de pacotes:
# https://archlinux.org/packages/extra/x86_64/remmina/
# https://archlinux.org/packages/extra/x86_64/freerdp/
# https://archlinux.org/packages/extra/x86_64/rdesktop/
# https://wiki.archlinux.org/title/Xrdp (AUR, não repositório binário oficial)
# https://packages.debian.org/search?keywords=rdp&suite=bookworm
# https://github.com/void-linux/void-packages/blob/master/srcpkgs/freerdp/template
# Consulta exata no catálogo local do gerenciador, sem adicionar fontes externas.
# Fedora: repoquery pode retornar código zero mesmo quando não há resultados.
# Validar o nome RPM exato, nunca confundir bibliotecas/subpacotes.
fedora_available(){
    local p=$1 data line rc=0
    data=$(LC_ALL=C sudo "$M" repoquery --available --qf '%{name}\n' "$p" 2> >(live_err)) || rc=$?
    log "$data"
    if ((rc==0)); then
        while IFS= read -r line; do [[ $line != "$p" ]] || return 0; done <<< "$data"
        return 1
    fi
    # DNF antigo sem repoquery: list continua sendo suportado.
    data=$(LC_ALL=C sudo "$M" list --available "$p" 2> >(live_err)) || return 1
    log "$data"
    while IFS= read -r line; do [[ $line != "$p".* ]] || return 0; done <<< "$data"
    return 1
}
# Resolver a ferramenta ausente pelo caminho do executável, não por semelhança
# de nomes. DNF verifica as dependências e assinaturas do RPM.
fedora_tool_provider(){
    local t=$1 path
    [[ $t =~ ^[a-zA-Z0-9_-]+$ ]] || return 1
    for path in "/usr/bin/$t" "/usr/sbin/$t"; do
        log "Fedora: pesquisando provedor oficial/configurado de $path"
        if run sudo "$M" provides "$path"; then
            run sudo "$M" --setopt=gpgcheck=1 --setopt=keepcache=1 -y install "$path" || continue
            hash -r
            command -v "$t" >/dev/null 2>&1 && { log "Ferramenta validada: $t"; return 0; }
        fi
    done
    return 1
}
available(){
    local p=$1 data rc=0 line
    case $M in
        apt-get)
            data=$(LC_ALL=C apt-cache policy "$p" 2> >(live_err)) || return 1
            log "$data"
            while IFS= read -r line; do
                case $line in *Candidate:*) [[ $line != *\(none\)* ]] && return 0;; esac
            done <<< "$data"; return 1;;
        dnf|dnf5|yum)
            if [[ $ID_DIST == fedora ]]; then fedora_available "$p"; else run sudo "$M" list --available "$p"; fi;;
        pacman)
            data=$(LC_ALL=C pacman -Si "$p" 2>&1); rc=$?
            if ((rc==0)); then log "$data"; return 0; fi
            if [[ $data == *"package '$p' was not found"* ]]; then
                log "Pacote ausente no catálogo binário: $p; consultando alternativas."
            else
                log "[ERRO] Consulta Pacman ($p): $data"
            fi
            return "$rc";;
        zypper)
            data=$(sudo zypper --non-interactive search --match-exact --type package "$p" 2> >(live_err)) || return 1
            log "$data"
            while IFS= read -r line; do [[ $line != *"| $p "* ]] || return 0; done <<< "$data"; return 1;;
        apk) data=$(apk search -x "$p" 2> >(live_err)) || return 1; [[ -n $data ]];;
        xbps-install) run xbps-query -R -p pkgver "$p";;
        emerge) run emerge --pretend "$p";;
        slackpkg)
            data=$(sudo slackpkg search "$p" 2> >(live_err)) || return 1
            log "$data"
            while IFS= read -r line; do [[ $line != *" $p-"[0-9]* ]] || return 0; done <<< "$data"; return 1;;
        *) return 1;;
    esac
}

installed(){ case $M in apt-get) [[ $(dpkg-query -W -f='${Status}' "$1" 2>/dev/null) == 'install ok installed' ]];; dnf|dnf5|yum|zypper) rpm -q "$1" >/dev/null 2>&1;; pacman) pacman -Q "$1" >/dev/null 2>&1;; apk) apk info -e "$1" >/dev/null 2>&1;; xbps-install) xbps-query "$1" >/dev/null 2>&1;; emerge) compgen -G "/var/db/pkg/$1-[0-9]*" >/dev/null;; slackpkg) compgen -G "/var/log/packages/$1-[0-9]*" >/dev/null;; esac; }
install(){ if installed "$1"; then log "Preservado: $1"; return 0; fi; case $M in apt-get) run sudo env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 -o APT::Get::AllowUnauthenticated=false -o Binary::apt-get::APT::Keep-Downloaded-Packages=true install -y "$1";; dnf|dnf5|yum) run sudo "$M" --setopt=gpgcheck=1 --setopt=keepcache=1 install -y "$1";; pacman) pacman_transaction -S --needed --noconfirm "$1";; zypper) run sudo zypper --non-interactive install "$1";; apk) run sudo apk add "$1";; xbps-install) run sudo xbps-install -y "$1";; emerge) run sudo emerge --ask=n --noreplace "$1";; slackpkg) run sudo slackpkg -batch=on -default_answer=y install "$1";; *) return 1;; esac; }
# Fallback por gerenciador: nunca desabilitar assinaturas nem executar builds como root.
repo_attempted=0
repo_fallback(){
    ((repo_attempted==0)) || return 1
    repo_attempted=1
    case "$ID_DIST:$M" in
        ubuntu:apt-get)
            if ! command -v add-apt-repository >/dev/null; then
                if ! available software-properties-common; then run sudo apt-get update || return 1; fi
                available software-properties-common && install software-properties-common || return 1
            fi
            log 'Ubuntu: habilitando Universe quando necessário.'
            run sudo add-apt-repository -y -n universe && run sudo apt-get update;;
        rocky:dnf*|almalinux:dnf*|rhel:dnf*|rocky:yum|almalinux:yum|rhel:yum)
            if ! installed epel-release; then
                if available epel-release; then
                    log 'Habilitando EPEL pelo pacote epel-release do catálogo configurado.'
                    install epel-release || return 1
                else
                    log '[ALERTA] EPEL não está disponível nas fontes confiáveis configuradas.'
                    return 1
                fi
            fi
            if [[ $ID_DIST == rocky || $ID_DIST == almalinux ]]; then
                local extra= answer
                case ${VERSION_DIST%%.*} in 8) extra=powertools;; 9) extra=crb;; esac
                if [[ -n $extra ]]; then
                    log "Verificando repositório de dependências $extra"
                    if [[ -n $extra ]]; then
                        if [[ $M == dnf || $M == yum ]]; then
                            if ! run sudo "$M" config-manager --set-enabled "$extra"; then
                                if available dnf-plugins-core; then
                                    install dnf-plugins-core && run sudo "$M" config-manager --set-enabled "$extra" || log "[ALERTA] Não foi possível habilitar $extra"
                                fi
                            fi
                        elif [[ $M == dnf5 ]]; then
                            run sudo "$M" config-manager setopt "$extra.enabled=1" || log "[ALERTA] Não foi possível habilitar $extra"
                        fi
                    fi
                fi
            fi
            run sudo "$M" makecache;;
        alpine:apk)
            local repo branch answer
            branch=$(awk '
              /^[[:space:]]*#/ {next}
              /\/edge\/main([[:space:]]|$)/ {print "edge"; exit}
              /\/v[0-9]+\.[0-9]+\/main([[:space:]]|$)/ {
                n=split($0,a,"/"); for(i=1;i<n;i++) if(a[i] ~ /^v[0-9]+\.[0-9]+$/){print a[i];exit}
              }' /etc/apk/repositories)
            if [[ -z $branch ]]; then
                branch=$(awk -F. 'NR==1 && $1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ {print "v"$1"."$2}' /etc/alpine-release)
            fi
            [[ $branch == edge || $branch =~ ^v[0-9]+\.[0-9]+$ ]] || return 1
            repo="https://dl-cdn.alpinelinux.org/alpine/$branch/community"
            if ! grep -Fxq "$repo" /etc/apk/repositories; then
                log "Habilitando Alpine community: $repo"
                run sudo cp -p /etc/apk/repositories "/etc/apk/repositories.rdp-backup.$(date +%s)" || return 1
                printf '%s\n' "$repo" | sudo tee -a /etc/apk/repositories >>"$LOG" || return 1
            fi
            run sudo apk update;;
        debian:apt-get) run sudo apt-get update;;
        fedora:dnf*|fedora:yum) run sudo "$M" --refresh makecache;;
        opensuse*:zypper) run sudo zypper --non-interactive refresh;;
        void:xbps-install) run sudo xbps-install -S;;
        gentoo:emerge) run sudo emerge --ask=n --sync;;
        slackware:slackpkg) if [[ ${BROWSER_UNATTENDED:-0} == 1 ]]; then run sudo slackpkg -batch=on -default_answer=y update; else run sudo slackpkg update; fi;;
        *) return 1;;
    esac
}
aur_cache_valid(){
    local dir=$1 p=$2 origin changes
    [[ -d $dir && -O $dir && ! -L $dir && -d $dir/.git && ! -L $dir/.git && -f $dir/PKGBUILD && ! -L $dir/PKGBUILD ]] || return 1
    origin=$(git -C "$dir" remote get-url origin) || return 1
    [[ $origin == "https://aur.archlinux.org/$p.git" ]] || return 1
    changes=$(git -C "$dir" status --porcelain --untracked-files=no) || return 1
    [[ -z $changes ]]
}
aur_install(){
    local p=$1 work= candidate pkg lock rc attempt=0 review_rc
    [[ $M == pacman && $EUID != 0 ]] || return 1
    case $p in xrdp|xorgxrdp|remmina|freerdp|rdesktop) ;; *) return 1;; esac
    if ! command -v git >/dev/null || ! command -v makepkg >/dev/null || ! installed base-devel; then
        pacman_transaction -S --needed --noconfirm git base-devel || return 1
    fi
    # Cache persistente por pacote; reutilizar receitas de execuções anteriores.
    for candidate in "$DIR/aur-cache/$p" "$DIR"/aur-"$p".*/src; do
        if aur_cache_valid "$candidate" "$p"; then work=$candidate; break; fi
    done
    if [[ -z $work ]]; then
        [[ ! -L $DIR/aur-cache ]] || return 1
        mkdir -p -- "$DIR/aur-cache" || return 1
        [[ -O $DIR/aur-cache && ! -L $DIR/aur-cache ]] || return 1
        work="$DIR/aur-cache/$p"
        if [[ -e $work || -L $work ]]; then
            log "[ERRO] Cache AUR existente não validado: $work; não será sobrescrito."
            return 1
        fi
        run git clone --depth 1 "https://aur.archlinux.org/$p.git" "$work" || return 1
        aur_cache_valid "$work" "$p" || return 1
    else
        log "Cache AUR reutilizado: $work"
    fi
    aur_build_cached "$p" "$work"
}
# Atualiza apenas a receita Git após falha comprovada de incompatibilidade upstream.
aur_refresh_recipe(){
    local p=$1 work=$2 before after
    aur_cache_valid "$work" "$p" || return 1
    before=$(git -C "$work" rev-parse HEAD) || return 1
    run git -C "$work" fetch origin HEAD || return 1
    after=$(git -C "$work" rev-parse FETCH_HEAD) || return 1
    if [[ $before == "$after" ]]; then
        log "[ALERTA] AUR ainda fornece a mesma receita ($before); verificando correção localizada."
        return 1
    fi
    run git -C "$work" checkout --detach "$after" || return 1
    aur_cache_valid "$work" "$p" || return 1
    log "Receita AUR atualizada: $before -> $after; fontes e artefatos anteriores preservados."
}
# Correção localizada para uma incompatibilidade comprovada do XRDP 0.10.7.
# Não altera a receita original, checksums ou verificações PGP.
aur_fix_ulalaca(){
    local work=$1 version output
    [[ -r $work/.SRCINFO && -f $work/PKGBUILD && ! -L $work/PKGBUILD ]] || return 1
    version=$(awk '$1=="pkgver" && $2=="=" {print $3; exit}' "$work/.SRCINFO")
    [[ $version == 0.10.7 ]] || return 1
    output=$(mktemp "$work/PKGBUILD.rdp.XXXXXXXX") || return 1
    # Remove apenas o argumento literal Ulalaca de comandos simples conhecidos.
    # Preserva todos os outros submódulos e rejeita construções shell complexas.
    if ! awk '
      {
        line=$0
        if (line ~ /^[[:space:]]*git[[:space:]]+submodule[[:space:]]+(init|update)[[:space:]]+[-[:alnum:]_./"\047[:space:]]+$/) {
          count=split(line,parts,/[[:space:]]+/); out=""; hit=0; targets=0
          for(i=1;i<=count;i++){
            token=parts[i]; if(token=="") continue
            if(token=="ulalaca" || token=="\"ulalaca\"" || token=="\047ulalaca\047"){hit=1;continue}
            if(token!="git" && token!="submodule" && token!="init" && token!="update" && token !~ /^-/) targets++
            out=out (out==""?"":" ") token
          }
          if(hit){n++; if(targets) print "    " out; else print "    : # RDP-VM: Ulalaca removido no XRDP 0.10.7"; next}
        }
        print
      }
      END {if(n==0) exit 1}' "$work/PKGBUILD" > "$output"; then
        unlink "$output"; return 1
    fi
    if ! bash -n "$output"; then unlink "$output"; return 1; fi
    log "Receita local alternativa: $output (somente referência obsoleta Ulalaca)"
    printf '%s\n' "${output##*/}"
}
# Chave primária e subchave do mantenedor XRDP/XorgXRDP confirmadas upstream:
# https://github.com/neutrinolabs/xorgxrdp/issues/383
# Não importar chaves desconhecidas a partir apenas de IDs curtos.
aur_xrdp_key_present(){
    local keys
    keys=$(gpg --batch --with-colons --fingerprint --fingerprint --list-keys "$1" 2> >(live_err)) || return 1
    printf '%s\n' "$keys" | awk -F: -v primary="$1" -v subfp="$2" '
        $1=="fpr" && $10==primary {p=1}
        $1=="fpr" && $10==subfp {s=1}
        END {exit !(p&&s)}'
}
aur_xrdp_key_recover(){
    local p=$1 primary=61ECEABBF2BB40E3A35DF30A9F72CDBC01BF10EB
    local sub=18AB838A907167745914871903993B4065E7193B server
    [[ $p == xrdp || $p == xorgxrdp ]] || return 1
    if ! command -v gpg >/dev/null; then ensure gnupg || return 1; fi
    if aur_xrdp_key_present "$primary" "$sub"; then
        log 'Chave e subchave XRDP já presentes no chaveiro do usuário; sem download.'
        return 0
    fi
    for server in hkps://keyserver.ubuntu.com hkps://keys.openpgp.org; do
        log "Recuperando chave pública XRDP $primary via $server"
        if run gpg --batch --keyserver "$server" --recv-keys "$primary" && aur_xrdp_key_present "$primary" "$sub"; then
            log 'Chave primária e impressão digital da subchave XRDP confirmadas.'
            return 0
        fi
    done
    log '[ERRO] Não foi possível obter a chave XRDP autenticada por fingerprint.'
    return 1
}
aur_build_cached(){
    local p=$1 work=$2 lock rc attempt review_rc list pkg refreshed=0 patched=0 key_recovered=0 buildlog recipe=PKGBUILD
    local -a artifacts expected
    log "AUR comunitário autorizado para instalação automática: $p"
    while :; do
        log "Etapa AUR: verificando receita e commit de $p"
        local revision
        revision=$(git -C "$work" rev-parse HEAD 2> >(live_err)) || { log "[ERRO] Não foi possível identificar commit AUR: $p"; return 1; }
        log "Receita AUR: $work/PKGBUILD | commit $revision"
        if [[ -r $work/.SRCINFO ]]; then
            log "Metadados AUR: $(awk '$1=="pkgver" || $1=="pkgrel" {print $1"="$3}' "$work/.SRCINFO" | tr '\n' ' ')"
        fi
        expected=(); artifacts=()
        log "Etapa AUR: verificando artefatos compilados de $p"
        list=$(cd "$work" && PKGDEST="$work" makepkg -p "$recipe" --packagelist 2> >(live_err))
        rc=$?
        if ((rc)); then log "[ERRO] makepkg --packagelist ($p): código $rc"; return "$rc"; fi
        [[ -n $list ]] || { log "[ERRO] makepkg não retornou artefatos para $p"; return 1; }
        while IFS= read -r pkg; do
            [[ $pkg == "$work/"* ]] || { log "[ERRO] Artefato fora do cache: $pkg"; return 1; }
            expected+=("$pkg")
            [[ -f $pkg && ! -L $pkg ]] && artifacts+=("$pkg")
        done <<< "$list"
        ((${#expected[@]})) || return 1
        if ((${#artifacts[@]} == ${#expected[@]})); then
            log "Pacotes AUR compilados reutilizados: $p (sem download ou compilação)"
            break
        fi
        log "Etapa AUR: compilando $p somente porque o artefato está ausente"
        lock=$(pacman_lock_path) || { log '[ERRO] Não foi possível identificar DBPath'; return 1; }
        attempt=0
        buildlog=$(mktemp "$DIR/aur-build-$p.XXXXXXXX") || return 1
        while :; do
            pacman_wait "$lock" || return 1
            log "Executando: makepkg --syncdeps --noconfirm ($p)"
            (cd "$work" && LC_ALL=C PKGDEST="$work" makepkg -p "$recipe" --syncdeps --noconfirm) 2>&1 | tee -a "$LOG" "$buildlog" | panel_stream 1
            rc=${PIPESTATUS[0]}
            ((rc==0)) && break
            [[ -e $lock || -L $lock ]] || break
            attempt=$((attempt+1))
            ((attempt<3)) || break
        done
        if ((rc)); then
            if [[ $p == xrdp || $p == xorgxrdp ]] && ((key_recovered==0)) &&
               grep -Eqi 'unknown public key (03993B4065E7193B|9F72CDBC01BF10EB)' "$buildlog"; then
                key_recovered=1
                log '[ALERTA] Chave pública do mantenedor XRDP ausente; recuperação automática.'
                if aur_xrdp_key_recover "$p"; then
                    log 'Repetindo makepkg com as fontes em cache e validação PGP ativa.'
                    continue
                fi
            fi
            if [[ $p == xrdp ]] && grep -Eq "pathspec ['\"]ulalaca['\"] did not match" "$buildlog"; then
                log '[ALERTA] Receita AUR referencia Ulalaca, removido no XRDP 0.10.7.'
                if ((refreshed==0)); then
                    refreshed=1
                    if aur_refresh_recipe "$p" "$work"; then continue; fi
                fi
                if ((patched==0)); then
                    patched=1
                    local alternate
                    if alternate=$(aur_fix_ulalaca "$work"); then
                        recipe=$alternate
                        log 'Tentando novamente com a receita local compatível; integridade das fontes continua obrigatória.'
                        continue
                    fi
                fi
                log "[ERRO] Receita AUR incompatível com upstream, sem correção localizada segura. Cache preservado em $work."
            fi
            log "[ERRO] Compilação AUR $p: código $rc; saída $buildlog"
            return "$rc"
        fi
        artifacts=()
        for pkg in "${expected[@]}"; do
            [[ -f $pkg && ! -L $pkg ]] || { log "[ERRO] Artefato ausente: $pkg"; return 1; }
            artifacts+=("$pkg")
        done
        break
    done
    log "Etapa AUR: instalando pacote compilado $p"
    if pacman_transaction -U --noconfirm -- "${artifacts[@]}" && installed "$p"; then
        log "Instalado: $p (AUR)"; return 0
    fi
    log "[ERRO] Instalação ou validação AUR falhou: $p"
    return 1
}

fallback_install(){
    local p=$1
    if [[ $M == pacman ]]; then aur_install "$p"; return $?; fi
    repo_fallback || :
    if available "$p"; then install "$p" && installed "$p"; return $?; fi
    case "$M" in
        slackpkg)
            if command -v sbopkg >/dev/null && [[ $VERSION_DIST == 15.0 ]]; then
                log "SlackBuilds.org: instalação automática de $p pelo sbopkg configurado"
                run sudo sbopkg -B -i "$p" && installed "$p"
                return $?
            fi;;
    esac
    log "[ALERTA] Sem fonte compatível e autorizada para $p ($ID_DIST/$M)."
    return 1
}
ensure(){
    local p
    for p in "$@"; do
        if installed "$p"; then log "Preservado: $p"; return 0; fi
    done
    for p in "$@"; do
        if available "$p"; then
            if install "$p" && installed "$p"; then log "Instalado: $p"; return 0; fi
        else
            log "Ausente no catálogo: $p; iniciando recuperação."
            if [[ $ID_DIST == fedora ]]; then run sudo "$M" search "$p" || :; fi
        fi
    done
    for p in "$@"; do
        if installed "$p"; then log "Preservado: $p"; return 0; fi
        if fallback_install "$p" && installed "$p"; then log "Instalado: $p (fallback)"; return 0; fi
    done
    # Consultas de catálogo podem falhar por metadados incompletos. Para gestores
    # nativos, permitir que o resolvedor tente a instalação diretamente.
    if [[ $M != pacman ]]; then
        for p in "$@"; do
            log "Última tentativa pelo resolvedor nativo: $p"
            if install "$p" && installed "$p"; then log "Instalado: $p"; return 0; fi
        done
    fi
    log "[ERRO] Dependência não resolvida após todas as fontes compatíveis: $*"
    return 1
}
# Cada candidato precisa existir no catálogo antes de ser instalado.
# A presença do executável, e não apenas do pacote, determina o sucesso.
require_tool(){
    local t=$1 p; shift
    if command -v "$t" >/dev/null 2>&1; then log "Ferramenta preservada: $t"; return 0; fi
    for p in "$@"; do
        if installed "$p"; then
            log "[ALERTA] Pacote presente, executável ausente: $p ($t); verificar integridade/PATH"
            continue
        fi
        ensure "$p" || :
        hash -r
        if command -v "$t" >/dev/null 2>&1; then log "Ferramenta validada: $t"; return 0; fi
    done
    if [[ $ID_DIST == fedora ]] && fedora_tool_provider "$t"; then return 0; fi
    log "PENDÊNCIA: ferramenta indisponível: $t"
    return 1
}
# Mapeamento explícito por família e distribuição; sem fallback genérico.
tool(){
    local t=$1 p= core= awkpkg= ippkg= findpkg= xdg= dirs= pythonpkg=python3 utilpkg=util-linux
    command -v "$t" >/dev/null 2>&1 && { log "Ferramenta preservada: $t"; return 0; }
    case $ID_DIST in
        debian|ubuntu) core=coreutils; awkpkg=mawk; ippkg=iproute2; findpkg=findutils; xdg=xdg-utils; dirs=xdg-user-dirs;;
        fedora|rhel|rocky|almalinux) core=coreutils; awkpkg=gawk; ippkg=iproute; findpkg=findutils; xdg=xdg-utils; dirs=xdg-user-dirs;;
        arch|manjaro|slackware|void) core=coreutils; awkpkg=gawk; ippkg=iproute2; findpkg=findutils; xdg=xdg-utils; dirs=xdg-user-dirs;;
        opensuse*) core=coreutils; awkpkg=gawk; ippkg=iproute2; findpkg=findutils; xdg=xdg-utils; dirs=xdg-user-dirs;;
        alpine) core=coreutils; awkpkg=gawk; ippkg=iproute2-ss; findpkg=findutils; xdg=xdg-utils; dirs=xdg-user-dirs;;
        gentoo) core=sys-apps/coreutils; awkpkg=sys-apps/gawk; ippkg=sys-apps/iproute2; findpkg=sys-apps/findutils; xdg=x11-misc/xdg-utils; dirs=x11-misc/xdg-user-dirs;;
        *) log "Distribuição sem mapeamento: $ID_DIST"; return 1;;
    esac
    case $ID_DIST in
        arch|manjaro|slackware|void|alpine) pythonpkg=python3; case $ID_DIST in arch|manjaro|void) pythonpkg=python;; esac;;
        gentoo) pythonpkg=dev-lang/python; utilpkg=sys-apps/util-linux;;
    esac
    case $t in
        python3) p=$pythonpkg;;
        flock) p=$utilpkg; if [[ $ID_DIST == alpine ]]; then require_tool "$t" flock util-linux-misc util-linux; return $?; fi;;
        cmp) p=diffutils; [[ $ID_DIST != gentoo ]] || p=sys-apps/diffutils;;
        nft) p=nftables; [[ $ID_DIST != gentoo ]] || p=net-firewall/nftables;;
        iptables|ip6tables|iptables-save|ip6tables-save) p=iptables; [[ $ID_DIST != gentoo ]] || p=net-firewall/iptables;;
        awk) p=$awkpkg;; ss) p=$ippkg;; find) p=$findpkg;; xdg-open) p=$xdg;; xdg-user-dir) p=$dirs;;
        mkdir|mktemp|touch|cat|df|uname|cp|unlink|ln|env|test|date|sleep|stat|head|tail|tr|sort|cut) p=$core;;
        grep|tar|gzip|less|sed) p=$t; if [[ $ID_DIST == gentoo ]]; then case $t in tar|gzip) p=app-arch/$t;; less) p=sys-apps/less;; *) p=sys-apps/$t;; esac; fi;;
        *) log "Ferramenta sem mapeamento: $t"; return 1;;
    esac
    if [[ $ID_DIST == fedora ]]; then
        case $t in
            iptables|ip6tables|iptables-save|ip6tables-save) require_tool "$t" iptables-nft; return $?;;
            flock) require_tool "$t" util-linux-core util-linux; return $?;;
        esac
    fi
    require_tool "$t" "$p"
}
check_tools(){
    local t failed=0
    for t in "$@"; do tool "$t" || failed=1; done
    return "$failed"
}
prepare(){
local t i=0
local tools=(grep awk uname find tar gzip ss less xdg-open xdg-user-dir mkdir mktemp touch cat df cp unlink ln env cmp python3 date sleep stat head tail tr sort cut sed)
panel_begin 'PREPARAÇÃO DO AMBIENTE' "$((5+${#tools[@]}))"
stage 0 'Identificando distribuição e ambiente'; DIST=; ID_DIST=; VERSION_DIST=; ID_LIKE=; M=; DIST_ORIGINAL=;
if [[ -r /etc/os-release ]]; then DIST=$(< /etc/os-release); elif [[ -r /usr/lib/os-release ]]; then DIST=$(< /usr/lib/os-release); fi
log "$DIST"; stage 20 "Detectando gerenciador de pacotes"
while IFS='=' read -r key val; do val=${val#\"}; val=${val%\"}; case $key in ID) ID_DIST=$val;; VERSION_ID) VERSION_DIST=$val;; ID_LIKE) ID_LIKE=$val;; esac; done <<< "$DIST"
DIST_ORIGINAL=$ID_DIST
local family candidates m
for family in "$ID_DIST" $ID_LIKE; do
case $family in debian|ubuntu) candidates="apt-get";; fedora|rhel|rocky|almalinux|centos) candidates="dnf5 dnf yum";; arch|manjaro) candidates="pacman";; opensuse*|suse) candidates="zypper";; slackware) candidates="slackpkg";; alpine) candidates="apk";; void) candidates="xbps-install";; gentoo) candidates="emerge";; *) continue;; esac
for m in $candidates; do if command -v "$m" >/dev/null; then M=$m; break; fi; done
if [[ -n $M ]]; then ID_DIST=$family; case $family in centos) ID_DIST=rhel;; suse) ID_DIST=opensuse;; esac; break; fi
done
SERVER_PKG=xrdp; XORG_PKG=xorgxrdp
if [[ $ID_DIST == gentoo ]]; then SERVER_PKG=net-misc/xrdp; XORG_PKG=x11-drivers/xorgxrdp; fi
log "Distribuição original: ${DIST_ORIGINAL:-desconhecida}; família: ${ID_DIST:-desconhecida}"
if [[ -z $M ]]; then log '[ALERTA] Gerenciador não reconhecido; instalações indisponíveis.'; FAIL=1; panel_finish 1 'Preparação incompleta'; return 1; fi
log "Distribuição: $ID_DIST $VERSION_DIST"; log "Arquitetura: $(uname -m 2>/dev/null)"; log "Gerenciador: ${M:-indisponível}"; log "Origem oficial dos repositórios configurados: não certificada automaticamente; matriz ainda não homologada"; stage 40 "Verificando política de cache e catálogos"
log 'Catálogos e caches locais preservados; atualização somente se faltar pacote.'
stage 65 "Identificando sistema de inicialização"; if [[ -d /run/systemd/system ]] && command -v systemctl >/dev/null; then INIT=systemd; elif command -v rc-service >/dev/null; then INIT=openrc; elif command -v sv >/dev/null; then INIT=runit; else INIT=sysv; fi; log "Serviços: $INIT"
for t in "${tools[@]}"; do
    stage 70 "Verificando ferramenta: $t"
    tool "$t" || FAIL=1
    i=$((i+1))
done
stage 99 "Consolidando informações do ambiente"
if command -v uname >/dev/null; then log "Kernel: $(uname -a)"; fi
log "Preparação concluída; pendências: $FAIL"
log 'Backup de configuração será criado antes de alterações do serviço.'
panel_finish "$FAIL" 'Preparação concluída'; }
view(){ if tool less; then less -- "$1"; elif tool cat; then cat -- "$1"; read -r -p 'ENTER para voltar ' _; fi; }
summary(){ edge; title "$1"; row ''; while IFS= read -r l; do row "$l"; done < "$2"; row ''; edge; }
repair_legacy_rdp(){
    local cmd rules changed=0 savecmd persist= backup rc=0
    check_tools awk mktemp || return 1
    run sudo mkdir -p /var/backups || return 1
    local -a added
    added=()
    # Não disputar o controle de regras com outros gerenciadores.
    if command -v nft >/dev/null; then
        rules=$(sudo nft list ruleset 2> >(live_err)) || return 1
        # iptables-nft e regras nativas podem coexistir; não presumir equivalência.
        [[ -z $rules ]] || { log 'NFTables não vazio: reparo legado não autorizado neste backend.'; return 1; }
    fi
    if [[ $INIT == systemd ]] && command -v netfilter-persistent >/dev/null && systemctl is-enabled --quiet netfilter-persistent; then
        persist=netfilter-persistent
    else
        log 'Persistência nativa não identificada; nenhuma regra alterada.'; return 1
    fi
    backup=$(sudo mktemp -d /var/backups/rdp-firewall.XXXXXXXX) || return 1
    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null || continue
        savecmd=${cmd}-save
        command -v "$savecmd" >/dev/null || return 1
        sudo sh -c '"$1" > "$2"' sh "$(command -v "$savecmd")" "$backup/$cmd.rules" || return 1
    done
    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null || continue
        rules=$(sudo "$cmd" -S INPUT 2> >(live_err)) || { rc=1; break; }
        [[ $rules == '-P INPUT ACCEPT' ]] && continue
        # Inserir exclusivamente uma exceção TCP destinada ao serviço local.
        if sudo "$cmd" -C INPUT -p tcp --dport ${RDP_PORT:-3389} -m comment --comment RDP-Manager -j ACCEPT 2>/dev/null; then
            # Uma regra existente em posição posterior não comprova acesso.
            if [[ $(printf '%s\n' "$rules" | awk '/^-A INPUT /{print;exit}') != *'RDP-Manager'* ]]; then rc=1; break; fi
        else
            run sudo "$cmd" -I INPUT 1 -p tcp --dport ${RDP_PORT:-3389} -m comment --comment RDP-Manager -j ACCEPT || { rc=1; break; }
            added+=("$cmd"); changed=1
        fi
        sudo "$cmd" -C INPUT -p tcp --dport ${RDP_PORT:-3389} -m comment --comment RDP-Manager -j ACCEPT || { rc=1; break; }
    done
    if ((rc==0 && changed)); then run sudo "$persist" save || rc=1; fi
    if ((rc)); then
        for cmd in "${added[@]}"; do
            run sudo "$cmd" -D INPUT -p tcp --dport ${RDP_PORT:-3389} -m comment --comment RDP-Manager -j ACCEPT || log "Rollback falhou: $cmd"
        done
        ((changed==0)) || run sudo "$persist" save || log 'Rollback da persistência falhou.'
        return 1
    fi
    log "Backup das regras: $backup"
    return 0
}
repair_native_rdp(){
    local cfg=/etc/nftables.conf backup plan candidate before after line fam tab chain handle rc=0
    check_tools nft python3 cp cmp cat grep unlink mktemp || return 1
    run python3 -c 'import json,re,sys; assert sys.version_info >= (3, 6)' || return 1
    run sudo mkdir -p /var/backups || return 1
    # Only edit the configuration actually loaded by an enabled native service.
    [[ $INIT == systemd ]] || return 1
    systemctl is-enabled --quiet nftables || return 1
    [[ $(systemctl show -p ExecStart --value nftables) == *' -f /etc/nftables.conf '* ]] || return 1
    sudo test -f "$cfg" && ! sudo test -L "$cfg" || { log "[ERRO] Arquivo XRDP ausente ou link simbólico: $cfg"; return 1; }
    sudo grep -Eq '^[[:space:]]*flush ruleset[[:space:]]*;?[[:space:]]*$' "$cfg" || return 1
    backup=$(sudo mktemp -d /var/backups/rdp-nft.XXXXXXXX) || return 1
    plan=$(mktemp) || return 1
    candidate=$(mktemp) || { unlink "$plan"; return 1; }
    # JSON avoids guessing chain names from human-readable output.
    if ! (set -o pipefail; sudo nft -j list ruleset | RDP_PORT="${RDP_PORT:-3389}" python3 -c '
import json,re,sys,os
port=int(os.environ["RDP_PORT"])
items=json.load(sys.stdin)["nftables"]
chains=[x["chain"] for x in items if "chain" in x and "hook" in x["chain"]]
for c in chains:
    if c["hook"] not in ("input","prerouting","ingress"):
        continue
    if c["hook"] != "input" or c.get("type") != "filter" or c["family"] not in ("ip","ip6","inet"):
        sys.exit(2)
    if not all(re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*",c[k]) for k in ("table","name")):
        sys.exit(2)
    rules=[x["rule"] for x in items if "rule" in x and all(x["rule"].get(k)==c[v] for k,v in (("family","family"),("table","table"),("chain","name")))]
    if rules and rules[0].get("comment")=="RDP-Manager-native":
        expr=rules[0].get("expr",[])
        if any(e.get("match",{}).get("left",{}).get("payload",{})=={"protocol":"tcp","field":"dport"} and e.get("match",{}).get("right")==port for e in expr) and any("accept" in e for e in expr):
            continue
        sys.exit(2)
    print("insert rule {} {} {} tcp dport {} counter accept comment \"RDP-Manager-native\"".format(c["family"],c["table"],c["name"],port))
' > "$plan"); then unlink "$plan"; unlink "$candidate"; return 1; fi
    if [[ ! -s $plan ]]; then
        if sudo grep -q RDP-Manager-native "$cfg" && run sudo nft -c -f "$cfg"; then unlink "$plan"; unlink "$candidate"; log "NFTables: regra existente preservada"; return 0; fi
        unlink "$plan"; unlink "$candidate"; return 1
    fi
    if ! sudo cp -p -- "$cfg" "$backup/original.conf" || ! sudo cat "$cfg" > "$candidate"; then unlink "$plan"; unlink "$candidate"; return 1; fi
    if grep -q 'RDP-Manager-native' "$candidate"; then unlink "$plan"; unlink "$candidate"; return 1; fi
    printf "\n# RDP Manager: TCP ${RDP_PORT:-3389}\n" >> "$candidate"
    cat "$plan" >> "$candidate"
    # Check both the boot configuration and the atomic live transaction.
    if ! run sudo nft -c -f "$candidate" || ! run sudo nft -c -f "$plan"; then unlink "$plan"; unlink "$candidate"; return 1; fi
    # Install configuration first; restore it if the atomic live transaction fails.
    if ! sudo cmp -s "$cfg" "$backup/original.conf"; then rc=1
    elif ! run sudo cp -- "$candidate" "$cfg"; then rc=1; run sudo cp -p -- "$backup/original.conf" "$cfg" || log 'Falha no rollback da configuração NFTables.'
    elif ! run sudo nft -f "$plan"; then rc=1; run sudo cp -p -- "$backup/original.conf" "$cfg" || log 'Falha no rollback da configuração NFTables.'
    fi
    unlink "$plan"; unlink "$candidate"
    ((rc==0)) || return 1
    log "NFTables: transação aplicada; configuração persistente validada; backup $backup"
    return 0
}
open_rdp_port(){
    local zone ok=0 active=0 answer
    check_tools grep awk || return 1
    if command -v firewall-cmd >/dev/null && sudo firewall-cmd --state >/dev/null 2>&1; then
        active=1
        # Abrir nas zonas efetivamente ativas, sem desativar o firewall.
        local zones
        zones=$(sudo firewall-cmd --get-active-zones | awk '/^[^[:space:]]/{print $1}')
        [[ -n $zones ]] || zones=$(sudo firewall-cmd --get-default-zone)
        [[ -n $zones ]] || return 1
        if [[ $(printf "%s\n" "$zones" | awk "NF{n++} END{print n+0}") -gt 1 ]]; then
            log "Múltiplas zonas ativas: não ampliar exposição automaticamente."
            label "Firewall" "Múltiplas zonas; intervenção não realizada"; return 1
        fi
        for zone in $zones; do
            if ! sudo firewall-cmd --zone="$zone" --query-port=${RDP_PORT:-3389}/tcp >/dev/null 2>&1 || ! sudo firewall-cmd --permanent --zone="$zone" --query-port=${RDP_PORT:-3389}/tcp >/dev/null 2>&1; then
                log "Preparação automática: liberar TCP ${RDP_PORT:-3389} na zona $zone."
            fi
            run sudo firewall-cmd --zone="$zone" --query-port=${RDP_PORT:-3389}/tcp || run sudo firewall-cmd --zone="$zone" --add-port=${RDP_PORT:-3389}/tcp || ok=1
            run sudo firewall-cmd --permanent --zone="$zone" --query-port=${RDP_PORT:-3389}/tcp || run sudo firewall-cmd --permanent --zone="$zone" --add-port=${RDP_PORT:-3389}/tcp || ok=1
        done
    fi
    if command -v ufw >/dev/null && sudo env LC_ALL=C ufw status 2> >(live_err) | grep -q '^Status: active'; then
        active=1
        if ! sudo env LC_ALL=C ufw status | grep -Eq "^${RDP_PORT:-3389}/tcp[[:space:]]+ALLOW"; then
            log "Preparação automática: liberar TCP ${RDP_PORT:-3389} no UFW."
            run sudo ufw allow ${RDP_PORT:-3389}/tcp || ok=1
        fi
    fi
    if ((active==0)); then
        # Firewall é opcional: não instalar nem ativar um backend apenas para inspeção.
        if ! command -v nft >/dev/null && ! command -v iptables >/dev/null && ! command -v ip6tables >/dev/null; then
            audit_label 'Firewall' 'Sem ferramenta de inspeção; filtragem não verificada'
            log '[ALERTA] Nenhum backend de firewall disponível para inspeção; XRDP preservado. Teste remoto necessário.'
            return 0
        fi
        local rules inspected=0 uncertain=0 fwcmd
        # Ausência de frontend não implica bloqueio. Somente aceitar
        # automaticamente regras vazias ou políticas ACCEPT sem filtros.
        if command -v nft >/dev/null; then
            if rules=$(sudo nft list ruleset 2> >(live_err)); then
                inspected=1; log "$rules"
                if ! printf '%s\n' "$rules" | awk '
                    /^[[:space:]]*$/ {next}
                    /^[[:space:]]*table [[:alnum:]_]+ [[:alnum:]_]+[[:space:]]*\{[[:space:]]*$/ {next}
                    /^[[:space:]]*chain [[:alnum:]_]+[[:space:]]*\{[[:space:]]*$/ {next}
                    /^[[:space:]]*type [[:alnum:]_]+ hook [[:alnum:]_]+ priority [^;]+; policy accept;[[:space:]]*$/ {next}
                    /^[[:space:]]*\}[[:space:]]*$/ {next}
                    {bad=1} END {exit bad+0}'; then uncertain=1; fi
            else uncertain=1; fi
        fi
        for fwcmd in iptables ip6tables; do
            command -v "$fwcmd" >/dev/null || continue
            if rules=$(sudo "$fwcmd" -S 2> >(live_err)); then
                inspected=1; log "$rules"
                if ! printf '%s\n' "$rules" | awk '
                    /^-P (INPUT|FORWARD|OUTPUT) ACCEPT$/ {next}
                    /^[[:space:]]*$/ {next}
                    {bad=1} END {exit bad+0}'; then uncertain=1; fi
            else uncertain=1; fi
        done
        if ((inspected && !uncertain)); then
            label 'Firewall' 'Sem bloqueio identificado; nenhuma alteração necessária'
            log "Políticas consultadas permissivas; nenhuma regra de filtragem identificada. TCP ${RDP_PORT:-3389}: sem alteração necessária."
            log 'Persistência e conectividade remota não verificadas; nenhuma regra foi criada.'
            return 0
        fi
        if (( ! inspected )); then
            audit_label 'Firewall' 'Inspeção indisponível; teste remoto necessário'
            log '[ALERTA] Não foi possível consultar as regras; XRDP preservado sem alterar firewall.'
            return 0
        fi
        if ((inspected)); then
            log "Preparação automática: validar exceção TCP ${RDP_PORT:-3389} com backup."
        fi
        if ((inspected)) && { repair_legacy_rdp || repair_native_rdp; }; then
            label 'Firewall' "Exceção TCP ${RDP_PORT:-3389} aplicada; teste remoto necessário"
            return 0
        fi
        label 'Firewall' 'Regras não conclusivas; revisão necessária'
        log 'Não foi possível confirmar ausência de bloqueio. Regras existentes preservadas.'
        return 1
    fi
    if ((ok==0)); then label 'Firewall' "TCP ${RDP_PORT:-3389} liberada com persistência"; else label 'Firewall' "Falha ao liberar TCP ${RDP_PORT:-3389}"; fi
    return "$ok"
}
audit_label(){ label "$1" "$2"; log "Auditoria: $1 - $2"; }
# Examina apenas a coluna do endereço local; não confunde porta remota ou PID.
rdp_listener(){
    awk -v p="$1" -v mode="$2" '$4 ~ (":" p "$") {
        owner=($0 ~ /"xrdp",pid=/)
        if ((mode=="owner" && owner) || (mode=="conflict" && !owner)) {print; found=1}
    } END {exit !found}'
}
audit_server(){
    local ok=0 unit port
    check_tools grep ss || { audit_label "Revisão" "Ferramentas indispensáveis indisponíveis"; return 1; }
    if command -v xrdp >/dev/null && installed "${SERVER_PKG:-xrdp}"; then
        audit_label 'XRDP' 'Instalado'; log 'XRDP instalado'
    else audit_label 'XRDP' 'Ausente ou incompleto'; ok=1; fi
    if installed "${XORG_PKG:-xorgxrdp}"; then audit_label 'Backend Xorg' 'Instalado'
    else audit_label 'Backend Xorg' 'Não confirmado'; ok=1; fi
    if [[ -s /etc/xrdp/xrdp.ini && -s /etc/xrdp/sesman.ini ]]; then
        audit_label 'Configuração' 'Arquivos presentes'
    else audit_label 'Configuração' 'Arquivos ausentes ou vazios'; ok=1; fi
    case $INIT in
        systemd)
            for unit in xrdp xrdp-sesman; do
                if systemctl is-active --quiet "$unit"; then audit_label "$unit" 'Ativo'
                else audit_label "$unit" 'Inativo'; ok=1; fi
                if { [[ $unit == xrdp-sesman ]] && systemctl is-active --quiet "$unit"; } || systemctl is-enabled --quiet "$unit"; then audit_label "Boot $unit" 'Gerenciado pelo serviço XRDP'
                else audit_label "Boot $unit" 'Não confirmado'; ok=1; fi
            done;;
        openrc)
            if run rc-service xrdp status; then audit_label 'Serviço' 'Ativo'
            else audit_label 'Serviço' 'Inativo'; ok=1; fi
            if rc-update show default 2>/dev/null | grep -Eq '^[[:space:]]*xrdp[[:space:]]'; then audit_label 'Boot' 'Habilitado'
            else audit_label 'Boot' 'Não confirmado'; ok=1; fi;;
        runit) if [[ -L /var/service/xrdp ]] && sudo sv status xrdp 2> >(live_err) | grep -q '^run:'; then audit_label 'Serviço' 'Ativo e habilitado'; else audit_label 'Serviço' 'Não confirmado'; ok=1; fi;;
        sysv) if [[ -x /etc/init.d/xrdp ]] && run sudo /etc/init.d/xrdp status; then audit_label 'Serviço' 'Ativo'; else ok=1; fi
            if compgen -G '/etc/rc[2345].d/S*xrdp' >/dev/null; then audit_label 'Boot' 'Habilitado'; else audit_label 'Boot' 'Não confirmado'; ok=1; fi;;
    esac
    local attempt listeners matched=0
    for ((attempt=0; attempt<15; attempt++)); do
        if listeners=$(sudo ss -H -ltnp 2> >(live_err)) &&
           printf '%s\n' "$listeners" | rdp_listener "${RDP_PORT:-3389}" owner >>"$LOG"; then
            matched=1; break
        fi
        sleep 1
    done
    if ((matched)); then
        audit_label "Porta TCP ${RDP_PORT:-3389}" 'XRDP em escuta'
    else
        audit_label "Porta TCP ${RDP_PORT:-3389}" 'Escuta XRDP não confirmada após 15 tentativas'; ok=1
        log 'Diagnóstico: sockets TCP em escuta:'
        run sudo ss -ltnp
        if [[ $INIT == systemd ]]; then
            run sudo systemctl status xrdp xrdp-sesman --no-pager
            run sudo journalctl -u xrdp -u xrdp-sesman -n 40 --no-pager
            if command -v getenforce >/dev/null && [[ $(getenforce) == Enforcing ]]; then
                log '[ALERTA] SELinux em modo Enforcing: verifique o contexto da porta configurada sem desativar a política.'
                if command -v semanage >/dev/null; then run sudo semanage port -l; fi
            fi
        fi
    fi
    if [[ -d /usr/share/xsessions ]] && compgen -G '/usr/share/xsessions/*.desktop' >/dev/null; then
        audit_label 'Sessão X11' 'Disponível'
    else audit_label 'Sessão X11' 'Não localizada'; ok=1; fi
    if [[ ${ROLE:-} == VM ]]; then
        audit_label 'NAT da VM' "Porta convidado TCP ${RDP_PORT:-3390}; configure redirecionamento na LOCAL"
    elif [[ ${ROLE:-} == LOCAL ]]; then
        audit_label 'Máquina LOCAL' "Porta TCP ${RDP_PORT:-3389}; validar acesso pelo endereço do hospedeiro"
    fi
    audit_label 'Conexão RDP' 'Teste remoto não realizado'
    log "Auditoria XRDP: código $ok"
    return "$ok"
}
backup_server(){
    local dest
    BACKUP=
    check_tools tar gzip || return 1
    run sudo mkdir -p /var/backups || return 1
    dest=$(sudo mktemp -d /var/backups/rdp-manager.XXXXXXXX) || return 1
    if [[ -d /etc/xrdp ]]; then
        run sudo tar -C /etc -czf "$dest/xrdp.tar.gz" xrdp || return 1
        BACKUP="$dest/xrdp.tar.gz"
        log "Backup: $BACKUP"
        label 'Backup' "$dest/xrdp.tar.gz"
    fi
    return 0
}
# Preservar escuta restrita e evitar gravação quando configuração já correta.
configure_rdp_port(){
    local cfg=/etc/xrdp/xrdp.ini tmp rc
    SERVER_PORT_CHANGED=0
    sudo test -f "$cfg" && ! sudo test -L "$cfg" || { log '[ERRO] xrdp.ini ausente ou link simbólico'; return 1; }
    tmp=$(mktemp) || return 1
    if ! (set -o pipefail; sudo cat "$cfg" | awk -v port="$RDP_PORT" '
        {line=$0; sub(/\r$/, "", line); sub(/^[[:space:]]+/, "", line); sub(/[[:space:]]+$/, "", line)}
        line ~ /^\[/ {g=(tolower(line)=="[globals]")}
        g && tolower(line) ~ /^port[[:space:]]*=/ {
            value=line; sub(/^[^=]*=[[:space:]]*/, "", value)
            if(value ~ /^[0-9]+$/) {if(value==port) print; else print "port=" port; n++; next}
            # Não trocar um endereço restrito por escuta em todas as interfaces.
            if(value ~ ("(^|:)" port "$") && value !~ /[ ,]/ && value !~ /^unix:/) {print; n++; next}
            print; invalid=1; next
        }
        {print} END {if(n!=1 || invalid) exit 1}' > "$tmp"); then
        unlink "$tmp"
        log '[ERRO] Configuração da porta personalizada ou inválida; escuta original preservada.'
        return 1
    fi
    if sudo cmp -s -- "$tmp" "$cfg"; then
        unlink "$tmp"; log "Configuração da porta $RDP_PORT já correta; arquivo preservado."; return 0
    fi
    run sudo cp -- "$tmp" "$cfg"; rc=$?
    unlink "$tmp"
    if ((rc==0)); then SERVER_PORT_CHANGED=1; fi
    return "$rc"
}

server(){
    local ok=0 s repair=${1:-} SERVER_PORT_CHANGED=0
    stage 10 "Verificando ferramentas, espaço e porta"
    check_tools df ss grep awk || return 1
    local free
    free=$(df -Pk /var | awk 'NR==2 {print $4}')
    if [[ ! $free =~ ^[0-9]+$ ]] || ((free<262144)); then log "Espaço insuficiente ou não verificável em /var"; return 1; fi
    local listeners
    listeners=$(sudo ss -H -ltnp 2> >(live_err)) || return 1
    if printf "%s\n" "$listeners" | rdp_listener "${RDP_PORT:-3389}" conflict >/dev/null; then log "Porta ${RDP_PORT:-3389} ocupada por outro processo"; return 1; fi
    stage 20 "Backup de configuração"
    backup_server || { log "[ERRO] Não foi possível preparar backup do XRDP"; return 1; }
    local previous_backup=$BACKUP
    check_tools grep awk tar gzip ss || { log "[ERRO] Ferramentas essenciais ausentes mesmo após preparação"; return 1; }
    stage 30 "Instalando XRDP e backend Xorg"
    # Referências verificadas: Debian/Ubuntu package indexes; Fedora Packages/EPEL;
    # ArchWiki Xrdp; Alpine package index; SlackBuilds 15.0.
    case $ID_DIST in
        debian|ubuntu) ensure xserver-xorg-core || ok=1;;
        fedora|rhel|rocky|almalinux) ensure xorg-x11-server-Xorg || ok=1;;
        arch|manjaro|alpine) ensure xorg-server || ok=1;;
        # Em outros sistemas o catálogo e as dependências do backend são decisivos.
    esac
    case "$ID_DIST" in
        debian|ubuntu|fedora|rhel|rocky|almalinux|arch|manjaro|opensuse*|slackware|alpine|void) ensure xrdp || ok=1; ensure xorgxrdp || ok=1;;
        gentoo) ensure net-misc/xrdp || ok=1; ensure x11-drivers/xorgxrdp || ok=1;;
        *) log 'Servidor: distribuição não mapeada'; return 1;;
    esac
    if ((ok)); then
        case $ID_DIST in
            void) log '[ALERTA] Void: pacote XRDP oficial não confirmado; consulte https://github.com/void-linux/void-packages/issues/29629';;
            gentoo) log '[ALERTA] Gentoo: átomos XRDP dependem de overlay compatível configurado pelo administrador; não confirmado na árvore principal.';;
            opensuse*) log '[ALERTA] openSUSE: verifique o alvo da versão em https://build.opensuse.org/project/show/X11:RemoteDesktop';;
            slackware) log '[ALERTA] Slackware: XRDP e XorgXRDP são SlackBuilds comunitários para 15.0; sbopkg e dependências devem estar disponíveis.';;
        esac
    fi
    case $ID_DIST in
        fedora|rhel|rocky|almalinux)
            if [[ $ID_DIST == fedora && -e /sys/fs/selinux/enforce ]] && ! command -v getenforce >/dev/null; then
                require_tool getenforce libselinux-utils || ok=1
            fi
            if command -v getenforce >/dev/null && [[ $(getenforce) != Disabled ]]; then
                ensure xrdp-selinux || ok=1
            fi;;
        alpine)
            case $INIT in
                openrc) ensure xrdp-openrc || ok=1;;
                systemd) ensure xrdp-systemd || ok=1;;
            esac;;
    esac
    stage 50 "Preparando componentes da sessão X11"
    if ! compgen -G '/usr/share/xsessions/*.desktop' >/dev/null; then
        case $ID_DIST in
            debian|ubuntu) ensure xfce4 || ok=1;;
            fedora|rhel|rocky|almalinux|arch|manjaro|opensuse*|alpine|void)
                local pkg
                for pkg in xfce4-session xfwm4 xfce4-panel xfdesktop xfce4-settings; do
                    ensure "$pkg" || ok=1
                done;;
            gentoo) ensure xfce-base/xfce4-meta || ok=1;;
            slackware) ensure xfce4-session || ok=1;;
        esac
        if ! compgen -G '/usr/share/xsessions/*.desktop' >/dev/null; then log '[ERRO] Sessão X11 indisponível'; ok=1; fi
    fi
    if [[ ${ROLE:-} == LOCAL && -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then
        log 'Sessão gráfica LOCAL em uso: configuração de inicialização do usuário preservada.'
        log 'Para testar RDP, preferir uma conta diferente da sessão gráfica já aberta.'
    elif [[ $M == pacman && ! -e $HOME/.xinitrc && ! -L $HOME/.xinitrc ]] && command -v startxfce4 >/dev/null; then
        (set -o noclobber; printf 'exec startxfce4\n' > "$HOME/.xinitrc") || ok=1
    fi
    if ((ok)); then log '[ERRO] Servidor incompleto após todas as tentativas; ativação não realizada.'; return 1; fi
    stage 65 "Configurando porta RDP"
    if ! configure_rdp_port; then log '[ERRO] Configuração da porta falhou'; ok=1; fi
    if ((ok==0)); then
    stage 75 "Ativando serviços"
    case $INIT in
        systemd)
            run sudo systemctl daemon-reload || ok=1
            run sudo systemctl enable xrdp || ok=1
            run sudo systemctl start xrdp-sesman xrdp || ok=1;;
        openrc) run sudo rc-update add xrdp default && run sudo rc-service xrdp start || ok=1;;
        runit) if [[ -d /etc/sv/xrdp && -d /var/service ]]; then
            [[ -e /var/service/xrdp ]] || run sudo ln -s /etc/sv/xrdp /var/service/xrdp || ok=1
            run sudo sv up xrdp || ok=1
        else log 'Serviço runit não fornecido pelo pacote'; ok=1; fi;;
        sysv) if [[ -x /etc/init.d/xrdp ]]; then
            if command -v update-rc.d >/dev/null; then run sudo update-rc.d xrdp defaults || ok=1
            elif command -v chkconfig >/dev/null; then run sudo chkconfig xrdp on || ok=1
            else ok=1; fi
            run sudo /etc/init.d/xrdp start || ok=1
        else ok=1; fi;;
    esac
    if [[ $ok == 0 ]] && { [[ $repair == repair ]] || ((SERVER_PORT_CHANGED)); }; then
        case $INIT in
            systemd) run sudo systemctl restart xrdp-sesman xrdp || ok=1;;
            openrc) run sudo rc-service xrdp restart || ok=1;;
            runit) run sudo sv restart xrdp || ok=1;;
            sysv) run sudo /etc/init.d/xrdp restart || ok=1;;
        esac
    fi
    fi
    if ((ok==0)); then stage 85 "Auditando serviços e escuta TCP"; audit_server || ok=1; fi
    if ((ok==0)); then stage 95 "Verificando firewall"; open_rdp_port || ok=1; fi
    if ((ok)) && [[ -n $previous_backup ]]; then
        if run sudo tar -C /etc -xzf "$previous_backup"; then
            log "Configuração anterior restaurada"
            case $INIT in systemd) run sudo systemctl try-restart xrdp-sesman xrdp;; openrc) run sudo rc-service xrdp restart;; runit) run sudo sv restart xrdp;; sysv) run sudo /etc/init.d/xrdp restart;; esac || log "Falha ao recarregar configuração restaurada"
        else log "Falha ao restaurar configuração"; fi
    fi
    return "$ok"
}
reinstall_server(){
    local p answer ok=0
    panel_line 'Reinstalação explícita dos pacotes; configurações preservadas quando possível.'
    panel_line 'Digite RESTAURAR para confirmar:'
    read -r answer
    [[ $answer == RESTAURAR ]] || { log "Restauração cancelada"; return 2; }
    stage 0 "Iniciando restauração e backup"
    backup_server || { label 'Resultado' 'Backup falhou; operação cancelada'; return 1; }
    local restore_backup=$BACKUP
    stage 25 "Reinstalando pacotes"
    for p in "${SERVER_PKG:-xrdp}" "${XORG_PKG:-xorgxrdp}"; do
        if ! installed "$p"; then ensure "$p" || ok=1; continue; fi
        case $M in
            apt-get) run sudo apt-get install --reinstall -y "$p" || ok=1;;
            dnf|dnf5|yum) run sudo "$M" --setopt=gpgcheck=1 --setopt=keepcache=1 reinstall -y "$p" || ok=1;;
            pacman) if available "$p"; then pacman_transaction -S --noconfirm "$p" || ok=1; else aur_install "$p" || ok=1; fi;;
            zypper) run sudo zypper --non-interactive install --force "$p" || ok=1;;
            apk) run sudo apk fix --reinstall "$p" || ok=1;;
            xbps-install) run sudo xbps-install -fy "$p" || ok=1;;
            emerge) run sudo emerge --oneshot "${p}::gentoo" || ok=1;;
            slackpkg) run sudo slackpkg -batch=on -default_answer=y reinstall "$p" || ok=1;;
            *) log "Reinstalação explícita não implementada: $M"; ok=1;;
        esac
    done
    if ((ok==0)); then
        case $INIT in
            systemd) run sudo systemctl restart xrdp-sesman xrdp || ok=1;;
            openrc) run sudo rc-service xrdp restart || ok=1;;
            runit) run sudo sv restart xrdp || ok=1;;
            sysv) run sudo /etc/init.d/xrdp restart || ok=1;;
            *) ok=1;;
        esac
    fi
    stage 80 "Auditando restauração"
    audit_server || ok=1
    if ((ok==0)); then open_rdp_port || ok=1; fi
    if ((ok)) && [[ -n $restore_backup ]]; then
        if run sudo tar -C /etc -xzf "$restore_backup"; then
            case $INIT in systemd) run sudo systemctl try-restart xrdp-sesman xrdp;; openrc) run sudo rc-service xrdp restart;; runit) run sudo sv restart xrdp;; sysv) run sudo /etc/init.d/xrdp restart;; esac || log '[ERRO] Reinício após restauração falhou'
        fi
    fi
    if ((ok)); then label 'Resultado' 'Incompleto; consulte o LOG'
    else label 'Resultado' 'Pacotes reinstalados e serviço revisado'; fi
    return "$ok"
}
nav(){
    local n mode=${1:-} rc LAUNCH back
    back=3; [[ $mode != XRDP ]] || back=6
    while :; do
        printf '\n'; edge; title 'NAVEGAÇÃO'; row ''
        option '1 - Ver LOG na tela'
        option '2 - Abrir LOG em uma nova tela'
        if [[ $mode == XRDP ]]; then
            option '3 - Reparar instalação e ativação'
            option '4 - Restaurar serviço (reinstalar pacotes)'
            option '5 - Revisar serviço novamente'
        fi
        option "$back - Voltar ao MENU"
        option "X - Retornar"
        row ''; option '0 - SAIR'; row ''; edge
        printf '\nSelecione: '; read -r n || exit; printf '\n'
        [[ $n != "$back" && $n != x && $n != X ]] || return
        case $n in
            1) log_summary "Consulta na tela";;
            2) if tool xdg-open && [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then xdg-open "$LOG" >/dev/null 2>&1 & else printf '%s\n' 'Interface gráfica indisponível.'; fi; log_summary 'Solicitação de abertura externa';;
            3) if [[ $mode == XRDP ]]; then rc=0; LOG=$(new_log "Reparo do serviço") || return; panel_begin 'REPARO DO SERVIÇO' 9; stage 0 'Iniciando reparo'; server repair || rc=1; panel_finish "$rc" 'Reparo concluído'; LAUNCH='Reparo do serviço'; execution_summary XRDP "$rc"; fi;;
            4) if [[ $mode == XRDP ]]; then rc=0; LOG=$(new_log "Restauração do serviço") || return; panel_begin 'RESTAURAÇÃO DO SERVIÇO' 3; reinstall_server || rc=$?; panel_finish "$rc" 'Restauração concluída'; if ((rc==2)); then LAUNCH='Restauração cancelada'; else LAUNCH='Restauração do serviço'; fi; execution_summary XRDP "$rc"; fi;;
            5) if [[ $mode == XRDP ]]; then LOG=$(new_log "Revisão do serviço") || return; panel_begin 'REVISÃO DO SERVIÇO' 1; rc=0; stage 0 'Auditando serviço e porta'; audit_server || rc=1; panel_finish "$rc" 'Auditoria concluída'; LAUNCH='Auditoria local'; execution_summary XRDP "$rc"; fi;;
            0) exit;;
        esac
    done
}
# Matriz de pacotes dos clientes por distribuição.
# Fontes consultadas para os nomes (catálogos oficiais de cada distribuição):
#   Debian    https://packages.debian.org/ (remmina-plugin-rdp, freerdp2-x11, freerdp3-x11, freerdp-x11, rdesktop)
#   Ubuntu    https://packages.ubuntu.com/ (remmina-plugin-rdp, freerdp3-x11, freerdp-x11, rdesktop; universe)
#   Fedora    https://packages.fedoraproject.org/ (remmina-plugins-rdp, freerdp, rdesktop; EPEL para RHEL e derivados)
#   Arch      https://archlinux.org/packages/ (remmina com freerdp opcional para RDP, freerdp, rdesktop)
#   openSUSE  https://software.opensuse.org/ (remmina-plugin-rdp, freerdp, rdesktop)
#   Alpine    https://pkgs.alpinelinux.org/ (remmina, freerdp, rdesktop; repositório community)
#   Void      https://github.com/void-linux/void-packages (remmina, freerdp)
#   Gentoo    https://packages.gentoo.org/ (net-misc/remmina, net-misc/freerdp, net-misc/rdesktop)
#   Slackware https://www.slackware.com/ (freerdp oficial em xap; remmina no SlackBuilds.org)
# Sintaxe da matriz: grupos separados por espaço; "a|b|c" dentro de um grupo são
# alternativas (usa a primeira presente no catálogo local; se alguma já estiver
# instalada, ela é preservada e nada mais é instalado).
catalog_detail(){
    local p=$1
    log "Detalhe do catálogo ($M, $p):"
    case $M in
        apt-get) run apt-cache policy "$p";;
        dnf|dnf5|yum) run sudo "$M" repolist; run sudo "$M" list --available "$p";;
        pacman) run pacman -Si "$p";;
        zypper) run sudo zypper search "$p";;
        apk) run apk search "$p";;
        xbps-install) run xbps-query -R "$p";;
        emerge) run emerge --pretend "$p";;
        slackpkg) run sudo slackpkg search "$p";;
    esac
}

client_install(){
 local name=$1 packages= ok=0 group a alts found got missing=0
 # O catálogo local decide a disponibilidade; não certifica a origem de espelhos
 # configurados pelo administrador.
 case "$ID_DIST:$name" in
 debian:Remmina|ubuntu:Remmina) packages='remmina remmina-plugin-rdp';;
 debian:FreeRDP|ubuntu:FreeRDP) packages='freerdp3-x11|freerdp2-x11|freerdp-x11';;
 debian:RDesktop|ubuntu:RDesktop) packages=rdesktop;;
 fedora:Remmina|rhel:Remmina|rocky:Remmina|almalinux:Remmina) packages='remmina remmina-plugins-rdp';;
 fedora:FreeRDP) packages=freerdp;;
 rhel:FreeRDP|rocky:FreeRDP|almalinux:FreeRDP) packages='freerdp|freerdp-x11';;
 fedora:RDesktop|rhel:RDesktop|rocky:RDesktop|almalinux:RDesktop) packages=rdesktop;;
 arch:Remmina|manjaro:Remmina) packages='remmina freerdp';;
 arch:FreeRDP|manjaro:FreeRDP) packages=freerdp;;
 arch:RDesktop|manjaro:RDesktop) packages=rdesktop;;
 opensuse*:Remmina) packages='remmina remmina-plugin-rdp|remmina-plugins-rdp';;
 opensuse*:FreeRDP) packages='freerdp|freerdp3|freerdp2';;
 opensuse*:RDesktop) packages=rdesktop;;
 slackware:Remmina) packages=remmina;;
 slackware:FreeRDP) packages=freerdp;;
 slackware:RDesktop) packages=rdesktop;;
 alpine:Remmina) packages=remmina;;
 alpine:FreeRDP) packages=freerdp;;
 alpine:RDesktop) packages=rdesktop;;
 void:Remmina) packages=remmina;;
 void:FreeRDP) packages=freerdp;;
 void:RDesktop) packages=rdesktop;;
 gentoo:Remmina) packages=net-misc/remmina;;
 gentoo:FreeRDP) packages=net-misc/freerdp;;
 gentoo:RDesktop) packages=net-misc/rdesktop;;
 *) log "Distribuição não mapeada: $ID_DIST $VERSION_DIST $name"; return 1;;
 esac
 local total=0 done_groups=0
 for group in $packages; do total=$((total+1)); done
 stage 15 "Mapeando pacotes de $name"
 for group in $packages; do
  stage 20 "Resolvendo $group"
  alts=${group//|/ }
  if ! ensure $alts; then
      ok=1; missing=1
      catalog_detail "${alts%% *}"
  fi
  done_groups=$((done_groups+1))
  log "Grupos de pacotes verificados: $done_groups/$total"
 done
 if ((missing)); then
  case $ID_DIST in
  ubuntu) log 'Dica Ubuntu: freerdp e rdesktop ficam no componente universe; habilite-o se estiver desativado.';;
  rhel|rocky|almalinux) log 'Dica: remmina e rdesktop vêm do EPEL (pacote epel-release); verifique o resultado do fallback de repositório.';;
  fedora) log 'Dica Fedora: confira se o pacote existe na versão instalada; algumas versões recentes podem não incluí-lo.';;
  opensuse*) log 'Dica openSUSE: no Leap o pacote pode estar apenas em Backports ou X11:RemoteDesktop; verifique o resultado do fallback de repositório.';;
  alpine) log 'Dica Alpine: remmina, freerdp e rdesktop ficam no repositório community; habilite-o em /etc/apk/repositories.';;
  slackware) log 'Dica Slackware: remmina e rdesktop podem estar apenas no SlackBuilds.org (compilação do código-fonte); fallback usa sbopkg somente quando disponível e autorizado.';;
  esac
 fi
 stage 85 "Validando executável e componentes"
 case $name in
 Remmina) if command -v remmina >/dev/null; then
     local plugins
     local version_rc=0
     plugins=$(LC_ALL=C remmina --full-version 2> >(live_err)) || version_rc=$?
     if ((version_rc)); then log "[ALERTA] Remmina --full-version retornou $version_rc; verificando plugin separadamente"; fi
     printf "%s\n" "$plugins" >>"$LOG"
     printf "%s\n" "$plugins" | grep -Ei "^[[:space:]]*RDP[[:space:]]+(Protocol|Protocolo)|RDP.*(plugin|protocol)|(^|[[:space:]])RDP[[:space:]]" >/dev/null || { log "Plugin RDP não confirmado"; [[ $ID_DIST != gentoo ]] || log 'Dica Gentoo: o plugin RDP pode exigir USE=rdp em net-misc/remmina e USE=X em net-misc/freerdp; o script não altera /etc/portage.'; ok=1; }
     else ok=1; fi;;
 FreeRDP) command -v xfreerdp >/dev/null || command -v xfreerdp3 >/dev/null || { log "[ERRO] Executável FreeRDP ausente"; ok=1; };;
 RDesktop) command -v rdesktop >/dev/null || { log "[ERRO] Executável RDesktop ausente"; ok=1; };;
 esac
 return "$ok"
}
# A abertura é independente do resultado da instalação e nunca usa sudo.
launch_client(){
    local name=$1 exe= term= pid rc=0
    LAUNCH='Não aplicável'
    [[ $name != XRDP ]] || { LAUNCH='Serviço em segundo plano'; return 0; }
    case $name in
        Remmina) exe=remmina;;
        FreeRDP) if command -v xfreerdp3 >/dev/null; then exe=xfreerdp3; else exe=xfreerdp; fi;;
        RDesktop) exe=rdesktop;;
    esac
    if [[ -z ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]]; then
        LAUNCH='Sem sessão gráfica'; log '[ALERTA] Abertura automática: sessão gráfica indisponível'; return 1
    fi
    if [[ $name == Remmina ]]; then
        "$exe" > >(tee -a "$LOG" | panel_stream) 2>&1 8<&- 9>&- & pid=$!
    else
        # Clientes CLI: abrir uma janela de conexão independente, sem sudo.
        local helper terminal_help
        helper='name=$1; exe=$2
while :; do
    printf "\n%s - Conexão RDP\n\nServidor (ENTER sai): " "$name"
    IFS= read -r host || exit 0
    [[ -n $host ]] || exit 0
    if [[ ! $host =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ && ! $host =~ ^[0-9a-fA-F:]+$ ]]; then printf "Endereço inválido.\n"; continue; fi
    printf "Porta [3389]: "; IFS= read -r port || exit 0; port=${port:-3389}
    if [[ ! $port =~ ^[0-9]{1,5}$ ]] || ((10#$port<1 || 10#$port>65535)); then printf "Porta inválida.\n"; continue; fi
    printf "Usuário: "; IFS= read -r user || exit 0
    target="$host:$port"; [[ $host != *:* ]] || target="[$host]:$port"
    args=()
    if [[ $name == FreeRDP ]]; then
        args+=("/v:$target"); [[ -z $user ]] || args+=("/u:$user")
    else
        [[ -z $user ]] || args+=(-u "$user"); args+=(-p - "$target")
    fi
    "$exe" "${args[@]}"; rc=$?
    printf "\nCliente encerrado (código %s).\n" "$rc"
done'
        if command -v xfce4-terminal >/dev/null; then
            local -a terminal_args
            terminal_args=()
            terminal_help=$(xfce4-terminal --help 2>&1)
            [[ $terminal_help != *--disable-server* ]] || terminal_args+=(--disable-server)
            xfce4-terminal "${terminal_args[@]}" -x bash -c "$helper" rdp "$name" "$exe" > >(tee -a "$LOG" | panel_stream) 2>&1 8<&- 9>&- & pid=$!
        elif command -v x-terminal-emulator >/dev/null; then
            x-terminal-emulator -e bash -c "$helper" rdp "$name" "$exe" > >(tee -a "$LOG" | panel_stream) 2>&1 8<&- 9>&- & pid=$!
        elif command -v xterm >/dev/null; then
            xterm -e bash -c "$helper" rdp "$name" "$exe" > >(tee -a "$LOG" | panel_stream) 2>&1 8<&- 9>&- & pid=$!
        else
            LAUNCH='Conexão no terminal atual'; log "Abertura: $name - $LAUNCH"
            bash -c "$helper" rdp "$name" "$exe" 8<&- 9>&-
            return $?
        fi
    fi
    # Verificar falha imediata, sem bloquear a sessão gráfica.
    if command -v sleep >/dev/null; then sleep 1; fi
    if kill -0 "$pid" 2>/dev/null; then
        LAUNCH='Abertura solicitada'
    else
        wait "$pid" || rc=$?
        if ((rc)); then LAUNCH="Falha na abertura ($rc)"; log "[ERRO] Abertura de $name: código $rc"; return 1; fi
        LAUNCH='Comando de abertura concluído'
    fi
    log "Abertura: $name - $LAUNCH"
}
# Painéis de resumo: colunas fixas, continuação alinhada e modo monocromático.
metric(){
    local k v kw vw kp vp first=1
    clean "$1"; k=$CLEAN; clean "$2"; v=$CLEAN
    if [[ -n ${REPORT_DATA:-} && $1 != INFORMAÇÃO ]]; then printf '%s\0%s\0%s\0' "$REPORT_SECTION" "$k" "$v" >> "$REPORT_DATA"; fi
    kw=22; ((W>=55)) || kw=$(( (W-7)/2 ))
    vw=$((W-7-kw))
    while ((first || ${#k} || ${#v})); do
        kp=${k:0:kw}; vp=${v:0:vw}
        printf '%s█%s %s%s%s%s | %s%s%s%s %s█%s\n' "$C" "$R" "$B" "$kp" "$(repeat ' ' "$((kw-${#kp}))")" "$R" "$V" "$vp" "$(repeat ' ' "$((vw-${#vp}))")" "$R" "$C" "$R"
        k=${k:kw}; v=${v:vw}; first=0
    done
}
summary_panel(){
    REPORT_SECTION=$1
    printf '\n'; edge; title "$1"; edge; row ''
    metric 'INFORMAÇÃO' 'RESULTADO'; edge; row ''
}
summary_counts(){
    local line
    ERRORS=0; WARNINGS=0; ADDED=0; KEPT=0; TOOLS_OK=0; TOOLS_KEPT=0; TOOLS_MISSING=0; LOG_LINES=0
    while IFS= read -r line || [[ -n $line ]]; do
        LOG_LINES=$((LOG_LINES+1))
        case $line in
            '[ERRO]'*|Falha*|Erro:*|Error:*|E:\ *|*'Rollback falhou:'*) ERRORS=$((ERRORS+1));;
            '[ALERTA]'*|Warning:*|WARNING:*|W:\ *|PENDÊNCIA:*|*'não confirmad'*|*'Não foi possível'*|*'não verificadas'*|*'Não localizado no catálogo'*|*'indisponível'*) WARNINGS=$((WARNINGS+1));;
        esac
        case $line in
            'Instalado: '*) ADDED=$((ADDED+1));;
            'Preservado: '*) KEPT=$((KEPT+1));;
            'Ferramenta validada: '*) TOOLS_OK=$((TOOLS_OK+1));;
            'Ferramenta preservada: '*) TOOLS_KEPT=$((TOOLS_KEPT+1));;
            'PENDÊNCIA: ferramenta indisponível: '*) TOOLS_MISSING=$((TOOLS_MISSING+1));;
        esac
    done < "$LOG"
}
log_document(){
    local line seen=0
    edge; title 'DOCUMENTO DE EXECUÇÃO - LOG'; edge; row ''
    while IFS= read -r line || [[ -n $line ]]; do
        seen=1; row "$line"
    done < "$LOG"
    ((seen)) || row 'LOG vazio'
    row ''; edge
}
execution_summary_render(){
    local name=$1 result=$2
    summary_counts
    summary_panel 'RESUMO DA EXECUÇÃO'
    metric 'Programa' "$name"; metric 'Distribuição' "$ID_DIST $VERSION_DIST"; metric 'Gerenciador' "${M:-Indisponível}"
    metric 'Kernel' "$(uname -r 2>/dev/null)"; metric 'Arquitetura' "$(uname -m)"; metric 'Serviços' "$INIT"; metric 'Duração (segundos)' "${ELAPSED:-Não medida}"; row ''; edge
    summary_panel 'INSTALAÇÃO E OCORRÊNCIAS'
    metric 'Pacotes instalados' "$ADDED"; metric 'Pacotes preservados' "$KEPT"
    metric 'Erros no LOG' "$ERRORS"; metric 'Alertas no LOG' "$WARNINGS"; metric 'Linhas registradas' "$LOG_LINES"; row ''; edge
    summary_panel 'DETALHES DA EXECUÇÃO'
    local entry count=0
    while IFS= read -r entry || [[ -n $entry ]]; do
        case $entry in
            'Instalado: '*|'Preservado: '*|'[ERRO]'*|'[ALERTA]'*|Falha*|PENDÊNCIA:*|'Auditoria XRDP:'*|'Auditoria:'*|'Backup:'*|'Abertura:'*|'Não localizado no catálogo:'*|'Dica '*|'Configuração anterior restaurada'*)
                count=$((count+1)); metric "Registro $count" "$entry";;
        esac
    done < "$LOG"
    ((count)) || metric 'Registros específicos' 'Nenhum; consulte o LOG integral'
    row ''; edge
    summary_panel 'RESULTADO FINAL'
    if ((result==2)); then metric 'Operação' 'CANCELADA'; metric 'Validação' 'Não realizada'
    elif ((result)); then metric 'Operação' 'INCOMPLETA - consulte o LOG'; metric 'Validação' 'PENDENTE'
    else metric 'Operação' 'CONCLUÍDA'; metric 'Validação' 'Verificações locais concluídas'; fi
    metric 'Abertura / sessão' "${LAUNCH:-Não aplicável}"
    metric 'Código de retorno' "$result"
    [[ $name != XRDP ]] || metric 'Conexão remota' 'Não testada'
    if [[ $name == XRDP ]]; then metric 'Ambiente' "${ROLE:-}"; metric 'Validação XRDP' "${SERVER_RC:-Não avaliada}"; metric 'Porta XRDP selecionada' "${RDP_PORT:-3389}"; metric 'Acesso NAT' 'Use a porta real do destino; confirme a regra no host'; fi
    metric 'Arquivo LOG' "$LOG"; row ''; edge
}
log_summary_render(){ log_document; }
preparation_summary_render(){
    summary_counts; summary_panel 'RESUMO DA PREPARAÇÃO'
    metric 'Distribuição' "$ID_DIST $VERSION_DIST"; metric 'Kernel' "$(uname -r 2>/dev/null)"
    metric 'Gerenciador' "${M:-Indisponível}"; metric 'Serviços' "$INIT"; row ''; edge
    summary_panel 'FERRAMENTAS E RESULTADO'
    metric 'Ferramentas existentes' "$TOOLS_KEPT"; metric 'Ferramentas validadas' "$TOOLS_OK"
    metric 'Ferramentas pendentes' "$TOOLS_MISSING"; metric 'Erros no LOG' "$ERRORS"; metric 'Alertas no LOG' "$WARNINGS"
    if ((FAIL || ERRORS || TOOLS_MISSING)); then metric 'Resultado' 'Com pendências'; else metric 'Resultado' 'Verificações concluídas'; fi
    metric 'Arquivo LOG' "$LOG"; row ''; edge
}
# Visualizador de resumo: setas, páginas e rodapé fixo; sem dependências novas.
# Relatórios derivados dos mesmos campos apresentados na tela.
report_create(){
    local dest=$1
    command -v python3 >/dev/null || { printf '%s\n' 'Python 3 indisponível: relatórios não gerados.' >&2; return 1; }
    python3 - "$dest" "$LOG" <<'PYREPORT'
import csv, html, json, pathlib, sys
p = pathlib.Path(sys.argv[1])
parts = (p / 'dados').read_bytes().decode('utf-8').split('\0')
if parts[-1] != '' or (len(parts)-1) % 3:
    raise ValueError('Dados de relatório incompletos')
rows = [dict(zip(('painel','informacao','resultado'), parts[i:i+3])) for i in range(0,len(parts)-1,3)]
with (p/'resumo.json').open('x', encoding='utf-8') as f:
    json.dump(rows,f,ensure_ascii=False,indent=2)
with (p/'resumo.csv').open('x',encoding='utf-8',newline='') as f:
    w=csv.writer(f); w.writerow(['Painel','Informação','Resultado'])
    for r in rows:
        w.writerow([("'"+v if v.lstrip().startswith(('=','+','-','@')) else v) for v in r.values()])
with (p/'resumo.txt').open('x',encoding='utf-8') as f:
    import re
    f.write(re.sub(r'\x1b\[[0-9;]*m','',(p/'tela').read_text(encoding='utf-8')))
with (p/'resumo.html').open('x',encoding='utf-8') as f:
    f.write('''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>RDP-VM Manager</title><style>
:root{color-scheme:dark}*{box-sizing:border-box}body{font:16px system-ui,sans-serif;background:#14120e;color:#e5edf8;margin:0;padding:24px}main{max-width:1200px;margin:auto}header{text-align:center;background:linear-gradient(135deg,#382c0b,#665018);border:1px solid #b38a25;border-radius:12px;padding:28px 16px}h1{font-size:clamp(28px,5vw,48px);margin:0 0 12px;color:#ffe36b}header p{margin:6px 0;color:#e0efff}h2{background:linear-gradient(90deg,#c49a24,#ffe36b,#c49a24);color:#171100;padding:18px 16px;border-radius:8px 8px 0 0;margin:24px 0 0;font-size:18px}table{border-collapse:collapse;width:100%;table-layout:fixed;background:#201c13}th,td{border:1px solid #665323;padding:12px;text-align:left;overflow-wrap:anywhere;white-space:pre-wrap}th:first-child,td:first-child{width:32%}th{background:#45370e}tr:nth-child(even){background:#292315}footer{margin-top:28px;padding:16px;background:#201c13;border:1px solid #665323;border-radius:10px}footer h2{margin:0 0 12px}nav{display:flex;flex-wrap:nowrap;gap:8px;overflow-x:auto;white-space:nowrap;padding:8px 0}a{color:#9bd5ff}nav a{flex:none;display:inline-flex;align-items:center;gap:8px;padding:8px 12px;border:1px solid #947221;border-radius:6px;background:#392d10;text-decoration:none}nav a:hover,nav a:focus{background:#5b4612}.badge{background:#806018;color:#fff;font-weight:bold;padding:3px 9px;border-radius:4px}footer p{overflow-wrap:anywhere}.program-info{margin-top:20px;border-top:1px solid #665323;padding-top:16px}.program-info h3{text-align:center;color:#ffe36b;margin:0 0 12px}.program-info p{text-align:center;margin:8px 0;color:#cbdcf0}
.report-banner{overflow-x:auto;max-width:100%;margin:0 auto 12px;text-align:center}.report-banner pre{display:inline-block;text-align:left;white-space:pre;font-family:"DejaVu Sans Mono","Noto Sans Mono",monospace;font-weight:900;font-size:clamp(8px,1.45vw,20px);line-height:1;margin:0;letter-spacing:0;font-variant-ligatures:none}</style></head><body><main><header><div class="report-banner" aria-hidden="true"><pre><span style="color:#ffff87">⣿⣿⣿⣆⢰⣿⣿⣿⣦ ⢠⣿⣿⣷⡄  ⢾⡆  ⢰⡷⢸⣇   ⣸⡇   ⣿⡄   ⣾⡆                             </span>
<span style="color:#ffff5f">⣿ ⠈⣿⢸⣿ ⠈⢻⡇⢸⣿ ⠘⣿  ⠸⣷  ⣾⠇⢸⣿⡄ ⢀⣿⡇   ⣿⣷  ⢸⣿⡇ ⣠⣤⣀ ⢀⣄⣤⣄  ⢀⣤⣄  ⢀⣤⣤⡀ ⢀⣤⣤⡀⢀⣄⣠⣄</span>
<span style="color:#ffff00">⣿⣤⣴⡿⢸⣿  ⢸⣿⢸⣿⣀⣰⡿   ⢿⡄⢰⡿ ⢸⣿⣧ ⣸⣿⡇   ⣿⣿⡆ ⣿⣿⡇⢰⡿⠛⢿⡆⢸⣿⠛⢻⣇⢠⣿⠛⢻⣧ ⣾⠟⠻⣷ ⣾⠟⠻⣷⢸⣿⠛⠛</span>
<span style="color:#ffd700">⣿⠛⣿⡅⢸⣿  ⢸⡟⢸⣿⠿⠟⠁⣾⣿⡷⠸⣧⣼⠇ ⢸⡇⢿⣤⡿⢸⡇   ⣿⠘⣿⣸⡇⣿⡇⣿⡇ ⢸⣧⢸⡇ ⢸⣿⢸⡇  ⣿⢸⣿  ⣿ ⣿⣿⣿⡿⢸⣿  </span>
<span style="color:#ffff00">⣿ ⠸⣿⠘⣿⣤⣴⣿⠃⢸⣿       ⢿⡿  ⢸⡇⠘⣿⠇⢸⡇   ⣿ ⢹⣿ ⣿⡇⢸⣷⣤⣾⣿⢸⡇ ⢸⣿⠘⣿⣤⣼⣿ ⣿⣦⣴⣿⡆⢿⣦⣤⣦⢸⣿  </span>
<span style="color:#ffff5f">⠛  ⠙ ⠛⠛⠋⠁  ⠋       ⠘⠃  ⠘⠃ ⠉ ⠘⠃   ⠛  ⠁ ⠙⠁ ⠙⠛⠉⠃⠈⠃ ⠈⠋ ⠈⠛⠋⠛ ⣬⠛⢋⣿ ⠈⠙⠛⠁⠈⠋  </span>
<span style="color:#ffff87">                                                        ⠻⣿⣿⠏         </span></pre></div><h1>RDP-VM Manager</h1><p>Autor: Everaldo Costa Silva</p><p>Licença: MIT</p><p>Instalação e gerenciamento de serviços RDP</p><p>XRDP | Remmina | FreeRDP | RDesktop</p></header>''')
    section=None
    for r in rows:
        if section != r['painel']:
            if section is not None: f.write('</table>')
            section=r['painel']; f.write('<h2>'+html.escape(section)+'</h2><table><tr><th>Informação</th><th>Resultado</th></tr>')
        f.write('<tr><td>'+html.escape(r['informacao'])+'</td><td>'+html.escape(r['resultado'])+'</td></tr>')
    if section is not None: f.write('</table>')
    log_path = pathlib.Path(sys.argv[2]).absolute()
    f.write('<footer><h2>Relatórios da execução</h2><nav aria-label="Relatórios da execução">')
    for n, ext in enumerate(('html','json','txt','csv'),1):
        f.write('<a href="resumo.'+ext+'"><span class="badge">'+str(n)+'</span>Abrir '+ext.upper()+'</a>')
    f.write('<a href="'+html.escape(log_path.as_uri(),quote=True)+'"><span class="badge">5</span>Ver LOG</a></nav><section style="margin:16px 0;padding:16px;border:1px solid #947221;border-radius:8px;background:#14120e"><h3 style="margin:0 0 8px;color:#ffe36b">Arquivo LOG da execução</h3><p><a href="'+html.escape(log_path.as_uri(),quote=True)+'">'+html.escape(str(log_path))+'</a></p></section><section class="program-info"><h3>Sobre o RDP-VM Manager</h3><p>Gerenciamento de acesso remoto RDP em ambientes Linux e máquinas virtuais.</p><p>XRDP: servidor remoto | Remmina, FreeRDP e RDesktop: clientes RDP.</p><p>Consulte os relatórios e o LOG para identificar erros, alertas e pendências da execução.</p><p>Autor: Everaldo Costa Silva | Licença: MIT</p></section></footer></main></body></html>')
PYREPORT
}
report_open(){
    local file=$1
    [[ -f $file ]] || { printf '\nRelatório indisponível.\n'; return 1; }
    if [[ -n ${DISPLAY:-}${WAYLAND_DISPLAY:-} ]] && command -v xdg-open >/dev/null; then
        case $file in
            *.html) if command -v xdg-open >/dev/null && command -v xdg-settings >/dev/null && command -v gio >/dev/null; then
                local browser; browser=$(xdg-settings get default-web-browser 2>/dev/null)
                if [[ $browser == *.desktop ]] && gio launch "$browser" "$file" >/dev/null 2>&1; then return 0; fi
            fi;;
            *.json|*.txt) local editor; for editor in mousepad gedit kate xed pluma leafpad; do
                if command -v "$editor" >/dev/null; then "$editor" "$file" >/dev/null 2>&1 8<&- 9>&- & return 0; fi
            done;;
            *.csv) if command -v libreoffice >/dev/null; then libreoffice --calc "$file" >/dev/null 2>&1 8<&- 9>&- & return 0; fi;;
        esac
        xdg-open "$file" >/dev/null 2>&1 8<&- 9>&- &
    else
        printf '\n%s\n' "$file"
        if command -v less >/dev/null; then LESSSECURE=1 less -- "$file"; else cat -- "$file"; fi
    fi
}
report_menu_row(){
    local text="$1" chunk pos=0 i ch prev next style
    while ((pos<${#text})); do
        chunk=${text:pos:W-4}; printf '%s█%s ' "$C" "$R"
        for ((i=0;i<${#chunk};i++)); do
            ch=${chunk:i:1}; style=
            next=${text:$((pos+i+1)):3}
            if [[ $ch == [1-5X] && $next == ' - ' ]]; then style=$B; fi
            printf '%s%s%s' "$style" "$ch" "$R"
        done
        printf '%s %s█%s\n' "$(repeat ' ' "$((W-4-${#chunk}))")" "$C" "$R"
        pos=$((pos+${#chunk}))
    done
}
summary_screen(){
    local dest key ext REPORT_DATA= REPORT_SECTION= footer='1 - Abrir HTML  2 - Abrir JSON  3 - Abrir TXT  4 - Abrir CSV  5 - Ver LOG na tela  X - Retornar ao menu'
    dest=$(mktemp -d "$DIR/relatorio.XXXXXXXX") || { "$@"; return; }
    REPORT_DATA=$dest/dados
    : > "$REPORT_DATA" || { "$@"; return; }
    "$@" > "$dest/tela"
    report_create "$dest" || printf '\nFalha na geração dos relatórios: %s\n' "$dest" >&2
    while :; do
        cat -- "$dest/tela"
        [[ -t 0 ]] || return 0
        printf '\n'; edge; title 'RELATÓRIOS E CONSULTA'; row ''; report_menu_row "$footer"; row ''; edge
        printf '\nEscolha: '
        IFS= read -r key || break
        printf '\n'
        case $key in 1) ext=html;; 2) ext=json;; 3) ext=txt;; 4) ext=csv;; 5) log_summary 'Consulta na tela'; continue;; x|X) break;; *) continue;; esac
        report_open "$dest/resumo.$ext"
    done
}
log_footer(){
    edge; title 'NAVEGAÇÃO DO LOG'; row ''
    center 'Setas: subir/descer | Home / End'
    center 'X - Voltar ao menu'; row ''; edge
}
document_screen(){
    local data line key tail top=0 height page total i max footer_text footer_height
    local REPORT_DATA= REPORT_SECTION=
    local -a lines
    lines=()
    data=$("$@")
    if [[ ! -t 0 || ! -t 1 || ${TERM:-dumb} == dumb ]] || ! command -v tput >/dev/null; then
        printf '%s\n' "$data"
        if [[ -t 0 ]]; then log_footer; printf '\nEscolha: '; IFS= read -r key; fi
        return 0
    fi
    while IFS= read -r line; do lines+=("$line"); done <<< "$data"
    total=${#lines[@]}
    footer_text=$(log_footer)
    footer_height=$(printf '%s\n' "$footer_text" | wc -l)
    while :; do
        height=$(tput lines 2>/dev/null) || height=24
        [[ $height =~ ^[0-9]+$ ]] || height=24
        page=$((height-footer_height-1)); if ((page<1)); then printf '%s\n' "$data" "$footer_text"; IFS= read -r key; return 0; fi
        max=$((total-page)); ((max>=0)) || max=0
        ((top<=max)) || top=$max
        tput clear 2>/dev/null || { printf '%s\n' "$data"; return; }
        for ((i=0;i<page;i++)); do
            if ((top+i<total)); then printf '%s\n' "${lines[top+i]}"; else printf '\n'; fi
        done
        printf '%s\n' "$footer_text"
        IFS= read -rsn1 key || break
        case $key in
            x|X) break;;
            $'\033') IFS= read -rsn1 -t 1 tail || continue; [[ $tail == '[' || $tail == O ]] || continue; IFS= read -rsn1 -t 1 tail || continue
                case $tail in A) ((top>0)) && top=$((top-1));; B) ((top<max)) && top=$((top+1));; H) top=0;; F) top=$max;; esac;;
            '') top=$((top+page));;
        esac
    done
    tput clear 2>/dev/null || :
    return 0
}
execution_summary(){ summary_screen execution_summary_render "$@"; }
log_summary(){ document_screen log_summary_render "$@"; }
preparation_summary(){ summary_screen preparation_summary_render "$@"; }
# Navegadores: resolução nativa, sem instalar pacotes de nomes semelhantes.
browser_candidates(){
    if [[ $ID_DIST == fedora ]]; then
        case $1 in Chromium) printf '%s\n' chromium;; Firefox) printf '%s\n' firefox;; *) return 1;; esac
        return
    fi
    case "$M:$1" in
        apt-get:Chromium) printf '%s\n' chromium chromium-browser;;
        apt-get:Firefox) if [[ $ID_DIST == ubuntu ]]; then printf '%s\n' firefox firefox-esr; else printf '%s\n' firefox-esr firefox; fi;;
        zypper:Firefox) printf '%s\n' MozillaFirefox MozillaFirefox-esr firefox;;
        emerge:Firefox) printf '%s\n' www-client/firefox-bin www-client/firefox;;
        emerge:Chromium) printf '%s\n' www-client/chromium;;
        slackpkg:Chromium) printf '%s\n' chromium chromium-browser;;
        slackpkg:Firefox) printf '%s\n' mozilla-firefox;;
        *:Firefox) printf '%s\n' firefox firefox-esr;;
        *:Chromium) printf '%s\n' chromium chromium-browser;;
    esac
}
browser_ready(){
    local name=$1 app p exe
    case $name in Chromium) app=chromium; set -- chromium chromium-browser;; Firefox) app=firefox; set -- firefox firefox-esr;; esac
    if command -v snap >/dev/null && snap list "$app" >/dev/null 2>&1 && [[ -x /snap/bin/$app ]]; then return 0; fi
    if command -v flatpak >/dev/null; then
        case $name in Chromium) p=org.chromium.Chromium;; Firefox) p=org.mozilla.firefox;; esac
        flatpak info "$p" >/dev/null 2>&1 && return 0
    fi
    while IFS= read -r p; do
        installed "$p" || continue
        # Um pacote de transição Ubuntu não comprova a instalação do snap.
        if [[ $M == apt-get ]] && dpkg-query -W -f='${Description}' "$p" 2>/dev/null | grep -qi 'transitional package.*snap'; then continue; fi
        for exe in "$@"; do command -v "$exe" >/dev/null 2>&1 && return 0; done
    done < <(browser_candidates "$name")
    return 1
}
browser_search(){
    local term=$1
    case $M in
        apt-get) run apt-cache search --names-only "$term";;
        dnf|dnf5|yum) run "$M" search "$term";;
        pacman) run pacman -Ss "$term";;
        zypper) run zypper --non-interactive search --type package "$term";;
        apk) run apk search "$term";;
        xbps-install) run xbps-query -Rs "$term";;
        emerge) run emerge --search "$term";;
        slackpkg) run sudo slackpkg -batch=on -default_answer=y search "$term";;
        *) return 1;;
    esac
}
browser_snap(){
    local app=$1
    log "Ubuntu: instalação oficial Snap de $app, sem pacote intermediário."
    if ! command -v snap >/dev/null; then ensure snapd || return 1; fi
    command -v snap >/dev/null || return 1
    if [[ $INIT == systemd ]]; then
        run sudo systemctl enable --now snapd.socket || return 1
        run sudo systemctl start snapd.service || return 1
    fi
    if command -v timeout >/dev/null; then run timeout 180 snap wait system seed.loaded || return 1; else run snap wait system seed.loaded || return 1; fi
    if snap list "$app" >/dev/null 2>&1; then log "Preservado: $app (Snap)"; return 0; fi
    run sudo snap install "$app" && snap list "$app" >/dev/null 2>&1
}
browser_native(){
    local name=$1 p
    while IFS= read -r p; do
        [[ -n $p ]] || continue
        if ! available "$p"; then continue; fi
        if [[ $M == apt-get ]] && apt-cache show "$p" 2>/dev/null | grep -qi 'transitional package.*snap'; then
            if [[ $DIST_ORIGINAL == ubuntu ]]; then browser_snap "$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')" && browser_ready "$name" && return 0; fi
            log "[ALERTA] $p é uma transição Snap; não será confundido com navegador instalado."
            continue
        fi
        if installed "$p"; then
            log "[ALERTA] $p presente, mas navegador não validado."
            continue
        fi
        if install "$p" && browser_ready "$name"; then log "Instalado: $p"; return 0; fi
    done < <(browser_candidates "$name")
    return 1
}
browser_flatpak(){
    local name=$1 app
    case $name in Chromium) app=org.chromium.Chromium;; Firefox) app=org.mozilla.firefox;; esac
    # Flathub: alternativa assinada, explicitamente identificada no LOG.
    if ! command -v flatpak >/dev/null; then
        if [[ $M == emerge ]]; then available sys-apps/flatpak && install sys-apps/flatpak || return 1; else available flatpak && install flatpak || return 1; fi
    fi
    command -v flatpak >/dev/null || return 1
    if ! flatpak --system remotes --columns=name | grep -Fxq flathub; then
        log "[ALERTA] Catálogo nativo insuficiente; adicionando Flathub, fonte alternativa não pertencente à distribuição."
        run sudo flatpak remote-add --system --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo || return 1
    fi
    if flatpak --system remote-info flathub "$app" >/dev/null 2>&1; then
        log "Fonte alternativa configurada: Flathub (não é repositório nativo da distro)."
        run sudo flatpak install --system --noninteractive -y flathub "$app" && browser_ready "$name" && { log "Instalado: $app (Flatpak)"; return 0; }
    fi
    return 1
}
browser_operation(){
    local name=$1 term result=1 started=$SECONDS ELAPSED=0 LAUNCH='Não solicitada' BROWSER_UNATTENDED=1
    case $name in Chromium) term=chromium;; Firefox) term=firefox;; *) return 1;; esac
    LOG=$(new_log 'Instalação / configuração') || return 1
    panel_begin "EXECUÇÃO - $name" 5
    stage 0 'Identificando distribuição, arquitetura e gerenciador'
    log "Operação: $name | $DIST_ORIGINAL $VERSION_DIST | $M | $(uname -m)"
    repo_attempted=0
    # Sudo autenticado antes das instalações; os comandos internos não pedem senha.
    if ! sudo -v; then log '[ERRO] Autenticação administrativa indisponível.'; panel_finish 1 'Resultado da execução'; execution_summary "$name" 1; return 0; fi
    sudo(){ command sudo -n "$@" </dev/null; }
    stage 20 'Verificando instalação existente e dependências'
    if [[ -n $M ]] && browser_ready "$name"; then result=0; log "Preservado: $name"; fi
    stage 40 'Consultando catálogo nativo e instalando pacote'
    if ((result)) && [[ -n $M ]]; then
        if [[ $DIST_ORIGINAL == ubuntu && $M == apt-get ]]; then
            if browser_snap "$term" && browser_ready "$name"; then result=0; log "Instalado: $name (Snap)"; fi
        fi
        if ((result)) && browser_native "$name"; then result=0; fi
    else log 'Instalação dispensada: navegador já presente ou gerenciador indisponível.'; fi
    stage 60 'Resolvendo ausências e consultando fontes alternativas'
    if ((result)) && [[ -n $M ]]; then
        browser_search "$term" || :
        if browser_native "$name"; then result=0; else
            repo_fallback || :
            browser_search "$term" || :
            if browser_native "$name" || browser_flatpak "$name"; then result=0; fi
        fi
    else log 'Nenhum download adicional necessário.'; fi
    stage 80 'Validando instalação e executável'
    if ((result==0)) && browser_ready "$name"; then log "Auditoria: $name instalado e localizado."
    else result=1; log "[ERRO] $name não validado nas fontes compatíveis configuradas; consulte os erros e alertas acima."; fi
    unset -f sudo
    panel_finish "$result" 'Resultado da execução'
    ELAPSED=$((SECONDS-started))
    execution_summary "$name" "$result"
    return 0
}

operation(){
    local name=$1 result=0 SERVER_RC=125 RDP_PORT=3389 ROLE=${2:-} LAUNCH='Não executada' started=$SECONDS ELAPSED=0
    LOG=$(new_log "Instalação / configuração") || { printf '%s\n' 'Falha ao criar LOG'; return; }
    local plan=6
    if [[ $name == XRDP ]]; then plan=10
    elif [[ $name == Remmina ]]; then
        case $ID_DIST in debian|ubuntu|fedora|rhel|rocky|almalinux|arch|manjaro|opensuse*) plan=7;; esac
    fi
    panel_begin "EXECUÇÃO - $name ${ROLE:+($ROLE)}" "$plan"
    stage 0 "Iniciando $name"
    log "Operação: $name ${ROLE:+($ROLE)}"
    repo_attempted=0
    stage 5 "Verificando ambiente e dependências"
    if [[ -z $M ]] || ! check_tools grep; then
        log '[ERRO] Gerenciador ou dependência essencial indisponível após tentativas de preparação'; result=1
    else
        case $name in XRDP)
    local listeners preferred
    case $ROLE in
        LOCAL) RDP_PORT=3389; log 'Preparação LOCAL: não alterar o ambiente gráfico, display manager ou regras NAT do virtualizador.';;
        VM) RDP_PORT=3390;;
        *) log '[ERRO] Perfil XRDP inválido'; result=1;;
    esac
    preferred=$RDP_PORT
    if ! check_tools ss awk || ! listeners=$(sudo ss -H -ltnp 2> >(live_err)); then log "[ERRO] Não foi possível consultar portas TCP"; result=1
    else
        while printf '%s\n' "$listeners" | rdp_listener "$RDP_PORT" conflict >/dev/null; do
            RDP_PORT=$((RDP_PORT+1)); if ((RDP_PORT>3499)); then log "[ERRO] Nenhuma porta livre no intervalo $preferred–3499"; result=1; break; fi
        done
        if ((result==0)); then
            if [[ $RDP_PORT != "$preferred" ]]; then log "[ALERTA] Porta $preferred ocupada; usando TCP $RDP_PORT sem encerrar outros processos."; fi
            log "Auditoria: Ambiente $ROLE; porta TCP $RDP_PORT (preferencial $preferred)"
            SERVER_RC=0; server prepare || SERVER_RC=$?
            log "Auditoria: XRDP retorno $SERVER_RC"
            if ((SERVER_RC)); then result=1; fi
        fi
    fi
    ;; Remmina|FreeRDP|RDesktop) client_install "$name" || result=1; esac
    fi
    if [[ $name == XRDP ]]; then
        if ((result)); then log "[ERRO] Validação incompleta: XRDP=$SERVER_RC; consulte auditoria e preparação"; fi
    elif ((result==0)); then
        stage 95 "Preparando abertura do cliente"
        launch_client "$name" || log '[ALERTA] Abertura gráfica não concluída'
    else log '[ERRO] Validação final da operação incompleta'; fi
    panel_finish "$result" 'Resultado da execução' 
    ELAPSED=$((SECONDS-started))
    execution_summary "$name" "$result"
    return 0
}

manual_screen(){
    if ! command -v python3 >/dev/null; then printf '%s\n' 'Python 3 necessário para o manual interativo.'; return 1; fi
    RDP_ASCII="$ASCII_MODE" python3 - <<'PYMANUAL'
import curses, textwrap, os, re
chapters = [('NAT VirtualBox: VM acessa LOCAL', 'OBJETIVO: acessar a LOCAL a partir da VM, usando NAT convencional do VirtualBox.\n\n1. PREPARAR A LOCAL (hospedeiro)\nNa LOCAL, execute o RDP-VM Manager. Escolha 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta. Porta preferencial: 3389. Anote a porta real indicada no resumo. As opções 1 e 2 não instalam clientes RDP.\n\n2. CONFIGURAR A REDE DA VM (na LOCAL)\nNo VirtualBox, selecione a VM > Configurações > Rede > Adaptador 1. Habilite o adaptador, selecione NAT (não Rede NAT) e marque Cabo conectado. Salve a configuração e inicie a VM. O adaptador NAT é necessário para este procedimento. O redirecionamento de portas será configurado na etapa 4, após confirmar a porta real da VM, para permitir também o acesso no sentido inverso.\n\n3. PREPARAR A VM (dentro da VM)\nEntre no Linux da VM e execute o RDP-VM Manager. Escolha 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta (preferencial 3390). Anote a porta real. Essa preparação deixa a VM pronta também para receber conexões; o XRDP da VM não é requisito técnico para ela atuar apenas como cliente da LOCAL.\n\n4. CONFIGURAR O REDIRECIONAMENTO NAT (na LOCAL)\nNo VirtualBox, abra Configurações > Rede > Adaptador 1 > Avançado > Redirecionamento de portas. Se necessário, desligue a VM antes de editar e ligue-a novamente após salvar.\nNome: RDP (identifica a regra).\nProtocolo: TCP.\nIP do hospedeiro: 127.0.0.1 (restringe a entrada à LOCAL).\nPorta do hospedeiro: 3390, se livre na LOCAL.\nIP do convidado: vazio para DHCP padrão do NAT; se IP estático, informe o IP real da VM, consultado com ip -4 -br addr.\nPorta do convidado: 3390 ou a porta real confirmada na etapa 3.\nClique no botão +, preencha os seis campos e clique em OK. Clique novamente em OK para salvar. Inicie a VM.\n\nEssa regra permite LOCAL acessar VM. Para VM acessar LOCAL, o NAT já permite a saída para 10.0.2.2 no padrão; a regra não é usada nesse sentido. Configure-a aqui para deixar ambos os sentidos preparados.\n\n5. INSTALAR O CLIENTE RDP (dentro da VM)\nSomente após a preparação da VM, retorne ao MENU PRINCIPAL do programa na VM. Escolha 3 - Instalar Remmina (recomendado), 4 - Instalar FreeRDP ou 5 - Instalar RDesktop. Aguarde a conclusão da instalação do cliente escolhido. Não instale o cliente na LOCAL para este sentido de acesso.\n\n6. CONECTAR À LOCAL (dentro da VM)\nRemmina: abra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: LOCAL\nServidor: 10.0.2.2:3389\nUsuário: usuário da LOCAL\nSenha: senha desse usuário na LOCAL\nDomínio: vazio para conta Linux local\nSalve, conecte e confira o certificado apresentado.\nFreeRDP: xfreerdp /v:10.0.2.2:3389 /u:usuario\nEm versões novas: xfreerdp3 /v:10.0.2.2:3389 /u:usuario\nRDesktop: rdesktop -u usuario 10.0.2.2:3389\nSubstitua usuario pelo usuário da LOCAL. Informe a senha quando solicitada. RDesktop é legado e pode ser incompatível com TLS/NLA.\n\n7. ENTENDER OS ENDEREÇOS E AS PORTAS\n10.0.2.2: endereço especial de acesso ao hospedeiro no NAT convencional padrão. Normalmente não é um IP atribuído a uma interface da LOCAL.\n127.0.0.1: aponta sempre para a própria máquina. Dentro da VM, aponta para a VM, não para a LOCAL.\n3389: porta preferencial do XRDP da LOCAL, destino desta conexão.\n3390: porta preferencial do XRDP da VM, usada no sentido inverso.\nA regra da etapa 4 usa 127.0.0.1 no hospedeiro, nunca 10.0.2.2, pois este último normalmente não pertence a uma interface da LOCAL. As portas 3390 podem ser iguais porque LOCAL e VM são ambientes distintos. Consulte o índice 2 para conectar da LOCAL à VM.\n\n8. SE A CONEXÃO FALHAR\nNa LOCAL: ss -lnt\nNa LOCAL com systemd: systemctl status xrdp xrdp-sesman\nConfirme a porta real e a filtragem existente, sem desativar o firewall. Na VM, confirme NAT, cabo conectado e endereço de acesso ao hospedeiro. Configurações NAT diferentes podem usar outros endereços ou restringir o acesso ao host. Se o teste TCP funcionar mas o login falhar, confira credenciais, sessão X11 e LOG do XRDP na LOCAL. Não exponha RDP à internet.\n\nCOMPARAÇÃO DAS PREPARAÇÕES\nLOCAL: execute a opção 1 no hospedeiro; porta preferencial 3389.\nREMOTA / VM: execute a opção 2 dentro do Linux convidado; porta preferencial 3390.\nAmbas preservam pacotes existentes, configuram XRDP e XorgXRDP, verificam serviços, sessão X11, escuta TCP e firewall quando disponível. Nenhuma instala clientes RDP. Use a porta real do resumo. O redirecionamento NAT é configurado no VirtualBox da LOCAL, não dentro da VM.'), ('NAT VirtualBox: LOCAL acessa VM', '1. NA LOCAL: execute a opção 1 - Preparar máquina LOCAL (XRDP). Porta preferencial 3389. Esta preparação permite receber conexões no sentido inverso.\n\n2. NA LOCAL: VirtualBox > Configurações > Rede > Adaptador 1 > NAT (não Rede NAT). Habilite o adaptador e Cabo conectado; salve e inicie a VM.\n\n3. DENTRO DA VM: execute a opção 2 - Preparar máquina REMOTA / VM (XRDP). Confirme serviço ativo e porta real (preferencial 3390). Ambas as preparações configuram o servidor XRDP, sem instalar clientes.\n\n4. CONFIGURAR O REDIRECIONAMENTO NAT (na LOCAL)\nNo VirtualBox, abra Configurações > Rede > Adaptador 1 > Avançado > Redirecionamento de portas. Se necessário, desligue a VM antes de editar e ligue-a novamente após salvar.\nNome: RDP (identifica a regra).\nProtocolo: TCP.\nIP do hospedeiro: 127.0.0.1 (restringe a entrada à LOCAL).\nPorta do hospedeiro: 3390, se livre na LOCAL.\nIP do convidado: vazio para DHCP padrão do NAT; se IP estático, informe o IP real da VM, consultado com ip -4 -br addr.\nPorta do convidado: 3390 ou a porta real confirmada na preparação da VM.\nClique no botão +, preencha os seis campos e clique em OK. Clique novamente em OK para salvar. Inicie a VM.\n\nEssa regra permite LOCAL acessar VM. Para VM acessar LOCAL, o NAT já permite a saída para 10.0.2.2 no padrão; a regra não é usada nesse sentido. Configure-a para permitir o acesso da LOCAL à VM.\n\n5. NA LOCAL: instale o cliente pela opção 3 (Remmina), 4 (FreeRDP) ou 5 (RDesktop).\n\n6. NA LOCAL: conecte com as credenciais da VM.\n\nApós a instalação do serviço de RDP via opção 2 - REMOTA / VM na VM, instale na LOCAL um cliente pelas opções 3, 4 ou 5.\n\nVirtualBox > Configurações > Rede > Adaptador 1 > NAT > Redirecionamento de portas.\nNome: RDP\nProtocolo: TCP\nIP do hospedeiro: 127.0.0.1\nPorta do hospedeiro: 3390 (livre na LOCAL)\nIP do convidado: vazio\nPorta do convidado: 3390 (ou porta real do resumo da VM)\n\nNa LOCAL, Remmina: Servidor: 127.0.0.1:3390. Usuário e senha: da VM. Domínio: vazio.\n\nO redirecionamento encaminha a porta da LOCAL à porta do serviço na VM.\n\nPOR QUE PREENCHER ASSIM?\nNome RDP: identifica a regra; deve ser único na configuração NAT da VM.\nTCP: protocolo de transporte do XRDP.\nIP do hospedeiro 127.0.0.1: vincula a entrada ao loopback da LOCAL, evitando exposição direta à rede física. Não use 10.0.2.2: esse endereço pertence à visão da VM sobre o NAT e normalmente não está atribuído à LOCAL.\nPorta do hospedeiro 3390: entrada usada pelo cliente na LOCAL; precisa estar livre.\nIP do convidado vazio: no NAT convencional com DHCP integrado padrão, o VirtualBox usa o destino padrão do convidado. Se a VM usa IP estático, informe seu IP real. Exemplo: 10.0.2.15 somente se confirmado dentro da VM com ip -4 -br addr.\nPorta do convidado 3390: destino real do XRDP na VM, conforme resumo da opção 2.\n\nAs duas portas podem ser iguais porque pertencem a ambientes de rede distintos. A porta da LOCAL para seu próprio XRDP continua 3389.\n\nDHCP padrão: 127.0.0.1:3390 → IP convidado vazio → TCP 3390.\nIP estático: 127.0.0.1:3390 → IP real da VM (ex.: 10.0.2.15) → TCP 3390.\nNão deixe o IP do hospedeiro vazio se deseja restringir o acesso à LOCAL: isso pode vincular a regra a todas as interfaces. Não exponha RDP à internet.\n\nNa LOCAL, confira ip -4 -br addr e ss -lnt. Na VM, confira ip -4 -br addr e ss -lnt.'), ('Acessar 10 VMs pela LOCAL', 'Após a instalação do serviço de RDP via opção 2 - REMOTA / VM em cada VM e a instalação de um cliente pelas opções 3, 4 ou 5 na LOCAL, configure uma regra NAT por VM. Use TCP, IP hospedeiro 127.0.0.1 e IP convidado vazio.\n\nVM | Porta host | Porta convidado | Servidor Remmina\n01 | 3390 | 3390 | 127.0.0.1:3390\n02 | 3391 | 3390 | 127.0.0.1:3391\n03 | 3392 | 3390 | 127.0.0.1:3392\n04 | 3393 | 3390 | 127.0.0.1:3393\n05 | 3394 | 3390 | 127.0.0.1:3394\n06 | 3395 | 3390 | 127.0.0.1:3395\n07 | 3396 | 3390 | 127.0.0.1:3396\n08 | 3397 | 3390 | 127.0.0.1:3397\n09 | 3398 | 3390 | 127.0.0.1:3398\n10 | 3399 | 3390 | 127.0.0.1:3399\n\nValores de exemplo: confirme portas livres na LOCAL com ss -lnt e as regras NAT existentes. Use a porta real do resumo de cada VM. Cada VM NAT isolada pode ter o mesmo IP interno. Todas podem acessar a LOCAL por 10.0.2.2:3389, se esta for a porta real.\n\nPor que variar apenas a porta host? Todas as regras escutam na mesma LOCAL; cada entrada precisa ser distinta. As VMs em NAT convencional isolado podem repetir a porta interna 3390 e o IP padrão. IP convidado vazio vale para DHCP padrão; para IP estático informe o endereço real de cada VM. Não confunda NAT convencional com Rede NAT compartilhada.'), ('VirtualBox Bridge: ambos os sentidos', 'OBJETIVO: conectar LOCAL e VM diretamente pela rede física.\n\n1. PREPARAR A LOCAL\nNa LOCAL Linux, execute a opção 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo e anote a porta real (preferencial 3389).\n\n2. CONFIGURAR O VIRTUALBOX (na LOCAL)\nDesligue a VM. Selecione Configurações > Rede > Adaptador 1. Marque Habilitar Placa de Rede.\nConectado a: Placa em modo Bridge.\nNome: interface física ativa da LOCAL (Ethernet ou Wi-Fi).\nCabo conectado: marcado.\nClique em OK e inicie a VM.\n\n3. PREPARAR A VM\nDentro da VM Linux, execute a opção 2 - Preparar máquina REMOTA / VM (XRDP). Anote a porta real (preferencial 3390).\n\n4. IDENTIFICAR OS ENDEREÇOS\nExecute ip -4 -br addr em cada máquina. Use o IP da interface ligada à rede física.\nExemplo LOCAL: 192.168.1.10; VM: 192.168.1.20.\nVM → LOCAL: 192.168.1.10:3389\nLOCAL → VM: 192.168.1.20:3390\nBridge coloca ambas na rede física; DHCP pode atribuir os IPs. Não configure redirecionamento NAT. 127.0.0.1 aponta para a própria máquina e 10.0.2.2 não é especial neste modo. A rede física deve permitir comunicação entre dispositivos.\n\nINSTALAR O CLIENTE RDP\nNa LOCAL, para acessar a VM, escolha 3 - Instalar Remmina, 4 - Instalar FreeRDP ou 5 - Instalar RDesktop.\nNa VM, para acessar a LOCAL, escolha uma dessas mesmas opções dentro da VM.\nAs opções 1 e 2 preparam apenas o servidor XRDP.\n\nCONECTAR COM REMMINA\nAbra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: LOCAL ou VM, conforme o destino.\nServidor: IP:PORTA do destino, conforme os exemplos acima.\nUsuário: usuário do destino.\nSenha: senha desse usuário.\nDomínio: vazio para conta Linux local; no Windows, use o domínio quando aplicável.\nSalve e conecte. Confira o certificado apresentado.\nFreeRDP: xfreerdp /v:IP:PORTA /u:usuario\nEm versões novas: xfreerdp3 /v:IP:PORTA /u:usuario\nRDesktop: rdesktop -u usuario IP:PORTA\nSubstitua IP, PORTA e usuario pelos valores do destino. Informe a senha quando solicitada. RDesktop é legado e pode ser incompatível com TLS/NLA.\n\nSEMELHANÇAS E DIFERENÇAS\nEm Linux, a opção 1 prepara a LOCAL (porta preferencial 3389) e a opção 2 prepara a VM (porta preferencial 3390). Ambas preservam pacotes existentes e verificam XRDP, XorgXRDP, X11, serviços e firewall quando disponível. Use as portas reais do resumo. O cliente é instalado na máquina de origem; as credenciais são sempre do destino. Não exponha RDP à internet.'), ('Preparando a VM - VMware Workstation', 'OBJETIVO: preparar a LOCAL e a REMOTA para acesso RDP usando VMware Workstation, com o RDP-VM Manager.\n\n1. PREPARAR A LOCAL (hospedeiro)\nNa LOCAL Linux, execute o RDP-VM Manager e escolha 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta. Anote a porta real (preferencial 3389).\n\n2. CONFIGURAR A REDE DA VM (na LOCAL)\nNa LOCAL, desligue a VM. Abra VM > Settings > Hardware > Network Adapter.\nNAT: selecione NAT (VMnet8). Em Edit > Virtual Network Editor, confirme que VMnet8 possui adaptador virtual do hospedeiro habilitado.\nBridge: selecione Bridged (VMnet0); no Virtual Network Editor, associe VMnet0 à interface física ativa.\nMarque Connect at power on, clique em OK e inicie a VM.\n\n3. PREPARAR A VM (dentro da VM)\nExecute o RDP-VM Manager. Escolha 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta. Anote a porta real (preferencial 3390). As opções 1 e 2 não instalam clientes RDP.\n\n4. IDENTIFICAR OS ENDEREÇOS E CONFIGURAR O ACESSO\nNa LOCAL, execute ip -4 -br addr e localize vmnet8 para NAT. Na VM, execute ip -4 -br addr.\nExemplo NAT: LOCAL 192.168.200.1; VM 192.168.200.128.\nExemplo Bridge: LOCAL 192.168.1.10; VM 192.168.1.20.\nUse os endereços reais. Com VMnet8 habilitado, a LOCAL acessa diretamente o IP da VM; não é necessário redirecionamento NAT para esse acesso.\nEssa configuração permite o acesso nos dois sentidos quando a rede e o firewall permitem. Não copie os endereços do VirtualBox para este virtualizador.\n\n5. INSTALAR O CLIENTE RDP (dentro da VM)\nNo MENU PRINCIPAL do programa, escolha 3 - Instalar Remmina (recomendado), 4 - Instalar FreeRDP ou 5 - Instalar RDesktop. Aguarde a conclusão.\n\n6. CONECTAR À LOCAL (dentro da VM)\nRemmina: abra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: LOCAL\nServidor: 192.168.200.1:3389 (exemplo NAT)\nUsuário: usuário autorizado da LOCAL\nSenha: senha desse usuário\nDomínio: vazio para conta Linux local; no Windows, informe o domínio se aplicável.\nSalve e conecte. Confira o certificado apresentado.\nFreeRDP: xfreerdp /v:192.168.200.1:3389 /u:usuario\nEm versões novas: xfreerdp3 /v:192.168.200.1:3389 /u:usuario\nRDesktop: rdesktop -u usuario 192.168.200.1:3389\nUse o IP real da LOCAL e a porta do servidor. Informe a senha quando solicitada. RDesktop pode ser incompatível com TLS/NLA.\n\n7. INSTALAR O CLIENTE E CONECTAR À VM (na LOCAL)\nNa LOCAL Linux, escolha 3 - Instalar Remmina, 4 - Instalar FreeRDP ou 5 - Instalar RDesktop.\nRemmina: abra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: VM\nServidor: 192.168.200.128:3390 (exemplo NAT)\nUsuário: usuário da VM\nSenha: senha desse usuário\nDomínio: vazio para conta Linux local\nSalve e conecte. Confira o certificado apresentado.\nFreeRDP: xfreerdp /v:192.168.200.128:3390 /u:usuario\nEm versões novas: xfreerdp3 /v:192.168.200.128:3390 /u:usuario\nRDesktop: rdesktop -u usuario 192.168.200.128:3390\n\n8. SEMELHANÇAS E DIFERENÇAS\nA opção 1 prepara a LOCAL e a opção 2 prepara a VM. Ambas preservam pacotes existentes e verificam XRDP, XorgXRDP, serviços, X11 e firewall quando disponível. A porta preferencial da LOCAL é 3389 e a da VM é 3390. Use as portas reais. Em Bridge ou comutador externo, substitua os IPs NAT pelos IPs reais da rede física. O cliente fica na origem e as credenciais pertencem ao destino. Não exponha RDP à internet.'), ('Preparando a VM - Hyper-V', 'OBJETIVO: preparar a LOCAL e a REMOTA para acesso RDP usando Hyper-V, com o RDP-VM Manager.\n\n1. PREPARAR A LOCAL (hospedeiro)\nNa LOCAL Windows, abra Configurações > Sistema > Área de Trabalho Remota e habilite o recurso, se a edição do Windows oferecer servidor RDP. Use uma conta autorizada. A opção 1 do RDP-VM Manager é exclusiva do Linux e não deve ser executada no Windows. Porta padrão: 3389.\n\n2. CONFIGURAR A REDE DA VM (na LOCAL)\nNa LOCAL Windows, abra Gerenciador do Hyper-V > Gerenciador de Comutador Virtual.\nNAT: selecione Default Switch, quando disponível. Nas Configurações da VM > Adaptador de Rede, selecione esse comutador.\nBridge: crie um comutador Externo, selecione a placa física e permita que o sistema operacional de gerenciamento compartilhe o adaptador. Associe a VM ao comutador externo.\nClique em Aplicar e OK; inicie a VM.\n\n3. PREPARAR A VM (dentro da VM)\nExecute o RDP-VM Manager. Escolha 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta. Anote a porta real (preferencial 3390). As opções 1 e 2 não instalam clientes RDP.\n\n4. IDENTIFICAR OS ENDEREÇOS E CONFIGURAR O ACESSO\nNa LOCAL Windows, execute ipconfig e localize o adaptador vEthernet do comutador selecionado. Na VM Linux, execute ip -4 -br addr.\nExemplo NAT: LOCAL 172.20.0.1; VM 172.20.0.10. Os endereços do Default Switch podem mudar.\nExemplo externo: LOCAL 192.168.1.10; VM 192.168.1.20.\nUse os IPs reais. A LOCAL normalmente alcança a VM diretamente pelo comutador interno ou externo; não é necessário redirecionamento para esse acesso.\nEssa configuração permite o acesso nos dois sentidos quando a rede e o firewall permitem. Não copie os endereços do VirtualBox para este virtualizador.\n\n5. INSTALAR O CLIENTE RDP (dentro da VM)\nNo MENU PRINCIPAL do programa, escolha 3 - Instalar Remmina (recomendado), 4 - Instalar FreeRDP ou 5 - Instalar RDesktop. Aguarde a conclusão.\n\n6. CONECTAR À LOCAL (dentro da VM)\nRemmina: abra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: LOCAL\nServidor: 172.20.0.1:3389 (exemplo NAT)\nUsuário: usuário autorizado da LOCAL\nSenha: senha desse usuário\nDomínio: vazio para conta Linux local; no Windows, informe o domínio se aplicável.\nSalve e conecte. Confira o certificado apresentado.\nFreeRDP: xfreerdp /v:172.20.0.1:3389 /u:usuario\nEm versões novas: xfreerdp3 /v:172.20.0.1:3389 /u:usuario\nRDesktop: rdesktop -u usuario 172.20.0.1:3389\nUse o IP real da LOCAL e a porta do servidor. Informe a senha quando solicitada. RDesktop pode ser incompatível com TLS/NLA.\n\n7. INSTALAR O CLIENTE E CONECTAR À VM (na LOCAL)\nNa LOCAL Windows, abra Conexão de Área de Trabalho Remota (mstsc). O programa Linux não instala clientes no Windows.\nComputador: 172.20.0.10:3390 (exemplo NAT). Clique em Conectar e informe o usuário e a senha da VM Linux. Confira o certificado apresentado.\n\n8. SEMELHANÇAS E DIFERENÇAS\nA LOCAL Windows utiliza o servidor RDP nativo; a VM Linux utiliza XRDP preparado pela opção 2. A porta preferencial da LOCAL é 3389 e a da VM é 3390. Use as portas reais. Em Bridge ou comutador externo, substitua os IPs NAT pelos IPs reais da rede física. O cliente fica na origem e as credenciais pertencem ao destino. Não exponha RDP à internet.'), ('Preparando a VM - KVM/QEMU', 'OBJETIVO: preparar a LOCAL e a REMOTA para acesso RDP usando KVM/QEMU, com o RDP-VM Manager.\n\n1. PREPARAR A LOCAL (hospedeiro)\nNa LOCAL Linux, execute o RDP-VM Manager e escolha 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta. Anote a porta real (preferencial 3389).\n\n2. CONFIGURAR A REDE DA VM (na LOCAL)\nNa LOCAL Linux, abra virt-manager, desligue a VM e abra os detalhes do hardware > Interface de rede.\nNAT: selecione Rede virtual default: NAT. Em Editar > Detalhes da conexão > Redes virtuais, confirme que default está ativa.\nBridge: selecione dispositivo bridge e informe uma bridge existente, por exemplo br0, ligada à interface física. Não selecione uma bridge inexistente; a configuração depende da rede da LOCAL.\nMarque o link ativo, clique em Aplicar e inicie a VM.\n\n3. PREPARAR A VM (dentro da VM)\nExecute o RDP-VM Manager. Escolha 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo com XRDP ativo e porta em escuta. Anote a porta real (preferencial 3390). As opções 1 e 2 não instalam clientes RDP.\n\n4. IDENTIFICAR OS ENDEREÇOS E CONFIGURAR O ACESSO\nNa LOCAL e na VM, execute ip -4 -br addr.\nExemplo NAT: LOCAL virbr0 192.168.122.1; VM 192.168.122.100.\nExemplo Bridge: LOCAL br0 192.168.1.10; VM 192.168.1.20.\nUse os IPs reais. Na rede NAT padrão do libvirt, a LOCAL normalmente acessa diretamente a VM pelo IP dela; não é necessário redirecionamento para esse acesso.\nEssa configuração permite o acesso nos dois sentidos quando a rede e o firewall permitem. Não copie os endereços do VirtualBox para este virtualizador.\n\n5. INSTALAR O CLIENTE RDP (dentro da VM)\nNo MENU PRINCIPAL do programa, escolha 3 - Instalar Remmina (recomendado), 4 - Instalar FreeRDP ou 5 - Instalar RDesktop. Aguarde a conclusão.\n\n6. CONECTAR À LOCAL (dentro da VM)\nRemmina: abra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: LOCAL\nServidor: 192.168.122.1:3389 (exemplo NAT)\nUsuário: usuário autorizado da LOCAL\nSenha: senha desse usuário\nDomínio: vazio para conta Linux local; no Windows, informe o domínio se aplicável.\nSalve e conecte. Confira o certificado apresentado.\nFreeRDP: xfreerdp /v:192.168.122.1:3389 /u:usuario\nEm versões novas: xfreerdp3 /v:192.168.122.1:3389 /u:usuario\nRDesktop: rdesktop -u usuario 192.168.122.1:3389\nUse o IP real da LOCAL e a porta do servidor. Informe a senha quando solicitada. RDesktop pode ser incompatível com TLS/NLA.\n\n7. INSTALAR O CLIENTE E CONECTAR À VM (na LOCAL)\nNa LOCAL Linux, escolha 3 - Instalar Remmina, 4 - Instalar FreeRDP ou 5 - Instalar RDesktop.\nRemmina: abra uma nova conexão (+). Preencha:\nProtocolo: RDP\nNome: VM\nServidor: 192.168.122.100:3390 (exemplo NAT)\nUsuário: usuário da VM\nSenha: senha desse usuário\nDomínio: vazio para conta Linux local\nSalve e conecte. Confira o certificado apresentado.\nFreeRDP: xfreerdp /v:192.168.122.100:3390 /u:usuario\nEm versões novas: xfreerdp3 /v:192.168.122.100:3390 /u:usuario\nRDesktop: rdesktop -u usuario 192.168.122.100:3390\n\n8. SEMELHANÇAS E DIFERENÇAS\nA opção 1 prepara a LOCAL e a opção 2 prepara a VM. Ambas preservam pacotes existentes e verificam XRDP, XorgXRDP, serviços, X11 e firewall quando disponível. A porta preferencial da LOCAL é 3389 e a da VM é 3390. Use as portas reais. Em Bridge ou comutador externo, substitua os IPs NAT pelos IPs reais da rede física. O cliente fica na origem e as credenciais pertencem ao destino. Não exponha RDP à internet.'), ('Instalando o cliente Remmina', 'OBJETIVO: utilizar o Remmina como cliente gráfico RDP.\n\n1. PREPARAR A LOCAL\nNa LOCAL Linux, execute a opção 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo e anote a porta real (preferencial 3389).\n\n2. PREPARAR A REMOTA / VM\nConfigure a rede do virtualizador conforme os índices anteriores. Dentro da VM Linux, execute a opção 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo e anote a porta real (preferencial 3390). Para acesso bidirecional, prepare as duas máquinas. Para acesso em apenas um sentido, somente o destino precisa do servidor XRDP.\n\n3. INSTALAR REMMINA\nNa máquina de origem, escolha 3 - Instalar Remmina (Remote Desktop). Aguarde a instalação e abra o Remmina na sessão gráfica, pelo menu de aplicativos ou pelo comando remmina. Não execute como root.\n\n4. CRIAR A CONEXÃO\nClique no botão + para criar um perfil. Na aba Básico, preencha:\nNome: LOCAL ou VM, para identificar o destino.\nProtocolo: RDP - Remote Desktop Protocol.\nServidor: IP:PORTA do destino.\nUsuário: conta existente no destino.\nSenha: senha da conta do destino; prefira informar quando solicitada.\nDomínio: vazio para conta Linux local; para Windows, informe o domínio quando aplicável.\nResolução: utilize a resolução do cliente ou selecione uma adequada.\nSegurança: mantenha a negociação padrão.\nClique em Salvar e conectar. Confira a identidade do certificado antes de aceitá-lo. Se aparecer a tela de login XRDP, selecione Xorg quando disponível e informe as credenciais do destino.\n\n5. CONECTAR NOS DOIS SENTIDOS\nPara acessar a VM, abra o Remmina na LOCAL. Para acessar a LOCAL, abra o Remmina na VM. Crie um perfil separado para cada destino.\n\nENDEREÇOS PARA CONEXÃO\nVirtualBox NAT: LOCAL → VM: 127.0.0.1:3390 (com redirecionamento configurado); VM → LOCAL: 10.0.2.2:3389.\nBridge: use o IP real do destino. Exemplo LOCAL → VM: 192.168.1.20:3390; VM → LOCAL: 192.168.1.10:3389.\nKVM/libvirt NAT: exemplo LOCAL → VM: 192.168.122.20:3390; VM → LOCAL: 192.168.122.1:3389.\nOs endereços e portas são exemplos. Use os valores reais da preparação e do virtualizador. Em múltiplas VMs VirtualBox NAT, use a porta de hospedeiro exclusiva de cada VM.\n\nSEMELHANÇAS E DIFERENÇAS\nO Remmina é gráfico e permite salvar perfis. FreeRDP e RDesktop são clientes de linha de comando. Todos precisam de um servidor RDP no destino. Não exponha RDP à internet.'), ('Instalando o cliente FreeRDP', 'OBJETIVO: utilizar o FreeRDP pela linha de comando em uma sessão gráfica.\n\n1. PREPARAR A LOCAL\nNa LOCAL Linux, execute a opção 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo e anote a porta real (preferencial 3389).\n\n2. PREPARAR A REMOTA / VM\nConfigure a rede do virtualizador conforme os índices anteriores. Dentro da VM Linux, execute a opção 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo e anote a porta real (preferencial 3390). Para acesso bidirecional, prepare as duas máquinas. Para acesso em apenas um sentido, somente o destino precisa do servidor XRDP.\n\n3. INSTALAR FREERDP\nNa máquina de origem, escolha 4 - Instalar FreeRDP (Remote Desktop). Abra um terminal na sessão gráfica. Conforme a versão instalada, utilize xfreerdp ou xfreerdp3. Consulte xfreerdp /help ou xfreerdp3 /help para as opções disponíveis.\n\n4. CONECTAR DA LOCAL PARA A VM\nVirtualBox NAT (com redirecionamento configurado):\nxfreerdp /v:127.0.0.1:3390 /u:usuario\nEm versões novas:\nxfreerdp3 /v:127.0.0.1:3390 /u:usuario\n\n5. CONECTAR DA VM PARA A LOCAL\nDentro da VM, em VirtualBox NAT:\nxfreerdp /v:10.0.2.2:3389 /u:usuario\nEm versões novas:\nxfreerdp3 /v:10.0.2.2:3389 /u:usuario\n\n6. ENTENDER OS PARÂMETROS\n/v: endereço e porta do servidor RDP.\n/u: usuário existente no destino.\n/f: tela cheia (opcional).\nSubstitua usuario pela conta real. Informe a senha quando solicitada, sem incluí-la na linha de comando. Confira o certificado apresentado. Para sair, encerre a sessão remota ou feche a janela do cliente.\n\nENDEREÇOS PARA CONEXÃO\nVirtualBox NAT: LOCAL → VM: 127.0.0.1:3390 (com redirecionamento configurado); VM → LOCAL: 10.0.2.2:3389.\nBridge: use o IP real do destino. Exemplo LOCAL → VM: 192.168.1.20:3390; VM → LOCAL: 192.168.1.10:3389.\nKVM/libvirt NAT: exemplo LOCAL → VM: 192.168.122.20:3390; VM → LOCAL: 192.168.122.1:3389.\nOs endereços e portas são exemplos. Use os valores reais da preparação e do virtualizador. Em múltiplas VMs VirtualBox NAT, use a porta de hospedeiro exclusiva de cada VM.\n\nSEMELHANÇAS E DIFERENÇAS\nFreeRDP é um cliente de terminal que abre uma janela gráfica. Não instala o servidor XRDP. Em comparação com RDesktop, suporta mecanismos modernos de segurança. Não desative a validação do certificado para contornar falhas.'), ('Instalando o cliente RDesktop', 'OBJETIVO: utilizar o RDesktop como cliente RDP legado.\n\n1. PREPARAR A LOCAL\nNa LOCAL Linux, execute a opção 1 - Preparar máquina LOCAL (XRDP). Aguarde o resumo e anote a porta real (preferencial 3389).\n\n2. PREPARAR A REMOTA / VM\nConfigure a rede do virtualizador conforme os índices anteriores. Dentro da VM Linux, execute a opção 2 - Preparar máquina REMOTA / VM (XRDP). Aguarde o resumo e anote a porta real (preferencial 3390). Para acesso bidirecional, prepare as duas máquinas. Para acesso em apenas um sentido, somente o destino precisa do servidor XRDP.\n\n3. INSTALAR RDESKTOP\nNa máquina de origem, escolha 5 - Instalar RDesktop (Remote Desktop). Aguarde o resumo. Se o pacote não estiver disponível na distribuição, utilize Remmina ou FreeRDP. Abra um terminal na sessão gráfica.\n\n4. CONECTAR DA LOCAL PARA A VM\nVirtualBox NAT (com redirecionamento configurado):\nrdesktop -u usuario 127.0.0.1:3390\n\n5. CONECTAR DA VM PARA A LOCAL\nDentro da VM, em VirtualBox NAT:\nrdesktop -u usuario 10.0.2.2:3389\n\n6. ENTENDER OS PARÂMETROS\n-u usuario: conta existente no destino.\nIP:PORTA: endereço do servidor RDP.\n-f: tela cheia (opcional).\n-g 1024x768: exemplo de resolução (opcional).\nSubstitua usuario pela conta real. Informe a senha na tela de login ou quando solicitada. Não coloque a senha no comando. Para sair, encerre a sessão remota ou feche a janela.\n\nENDEREÇOS PARA CONEXÃO\nVirtualBox NAT: LOCAL → VM: 127.0.0.1:3390 (com redirecionamento configurado); VM → LOCAL: 10.0.2.2:3389.\nBridge: use o IP real do destino. Exemplo LOCAL → VM: 192.168.1.20:3390; VM → LOCAL: 192.168.1.10:3389.\nKVM/libvirt NAT: exemplo LOCAL → VM: 192.168.122.20:3390; VM → LOCAL: 192.168.122.1:3389.\nOs endereços e portas são exemplos. Use os valores reais da preparação e do virtualizador. Em múltiplas VMs VirtualBox NAT, use a porta de hospedeiro exclusiva de cada VM.\n\nSEMELHANÇAS E DIFERENÇAS\nRDesktop é um cliente legado. Pode ser incompatível com servidores que exigem TLS/NLA modernos. Se houver incompatibilidade, utilize Remmina ou FreeRDP, sem reduzir a segurança do servidor. O cliente não substitui o XRDP no destino.'), ('Testes e solução de problemas', 'OBJETIVO: identificar a causa de uma falha RDP sem reinstalar pacotes ou alterar configurações desnecessariamente.\n\n1. IDENTIFICAR A ORIGEM E O DESTINO\nLOCAL → VM: o cliente roda na LOCAL; o XRDP roda na VM (porta preferencial 3390).\nVM → LOCAL: o cliente roda na VM; o XRDP roda na LOCAL (porta preferencial 3389).\nUse sempre a porta real informada no resumo da preparação.\n\n2. CONFERIR O SERVIDOR NO DESTINO\nNa LOCAL, consulte a preparação da opção 1. Na VM, consulte a preparação da opção 2.\nEm sistemas com systemd, execute no destino:\nsystemctl status xrdp xrdp-sesman --no-pager\nsudo ss -ltnp\nOs serviços devem estar ativos e o processo xrdp deve aparecer em escuta na porta correta. A ausência de systemd não significa falha: consulte o gerenciador de serviços da distribuição e o LOG do programa.\n\n3. CONFERIR A REDE DO VIRTUALIZADOR\nVirtualBox NAT: para LOCAL → VM, confira o redirecionamento TCP, IP do hospedeiro 127.0.0.1, porta do hospedeiro 3390 e porta do convidado 3390 (ou os valores reais). IP do convidado vazio quando utilizado DHCP padrão.\nPara VM → LOCAL, use 10.0.2.2:3389 no NAT convencional, quando o acesso ao hospedeiro estiver disponível.\nBridge: use o IP real do destino, obtido com ip -4 -br addr.\nOutros virtualizadores: consulte o índice correspondente. Não reutilize automaticamente os endereços do VirtualBox.\n\n4. DIAGNOSTICAR UMA FALHA DE CONEXÃO\nSomente se houver falha, e se nc estiver instalado, execute na origem:\nLOCAL → VM (VirtualBox NAT): nc -vz -w 5 127.0.0.1 3390\nVM → LOCAL (VirtualBox NAT): nc -vz -w 5 10.0.2.2 3389\nConnection refused: confira a escuta do servidor e o redirecionamento.\nTimeout: confira a rede, o endereço, a rota e a filtragem.\nSucceeded: a conexão TCP foi estabelecida; isso não comprova login RDP.\n\n5. CONFERIR O FIREWALL\nNo destino, consulte o firewall existente, quando disponível:\nsudo firewall-cmd --list-all\nsudo ufw status\nUse somente o comando correspondente ao firewall instalado. Ausência de firewall ativo não é erro. Não desative a proteção para resolver uma falha. Confira a porta real do XRDP e a zona/interface utilizada.\n\n6. CORRIGIR FALHAS DE LOGIN OU TELA PRETA\nUse uma conta existente no destino, com senha válida. Na tela XRDP, selecione Xorg quando disponível. Confira se existe uma sessão X11 compatível e se há conflito com uma sessão gráfica já aberta pelo mesmo usuário.\nEm sistemas com systemd, consulte:\nsudo journalctl -u xrdp -u xrdp-sesman -n 80 --no-pager\nSe disponíveis, consulte também /var/log/xrdp.log e /var/log/xrdp-sesman.log.\nNão encerre sessões de outros usuários nem altere permissões indiscriminadamente.\nSe RDesktop apresentar incompatibilidade TLS/NLA, utilize Remmina ou FreeRDP.\n\n7. CONSULTAR O PROGRAMA\nOpção 6 - Verificar LOG: consulte a operação que apresentou falha.\nOpção 7 - Resumo da preparação: consulte os dados do ambiente.\nCódigo 0 indica sucesso da operação auditada, não comprova acesso remoto nem persistência após reboot.\n\nSEMELHANÇAS E DIFERENÇAS\nAs verificações do servidor são iguais na LOCAL e na VM. Mudam a porta real, o endereço de destino e, quando aplicável, o redirecionamento NAT. Corrija apenas a causa identificada.'), ('Conceitos e segurança', 'OBJETIVO: compreender os conceitos de rede e utilizar o RDP com segurança.\n\n1. LOCAL, REMOTA E CLIENTE\nLOCAL: máquina hospedeira, onde o virtualizador é executado.\nREMOTA / VM: máquina virtual convidada.\nXRDP: servidor que recebe conexões RDP no Linux.\nRemmina, FreeRDP e RDesktop: clientes que iniciam a conexão.\nO cliente é instalado na origem e o servidor no destino. Para acesso nos dois sentidos, prepare ambas as máquinas.\n\n2. PORTAS E ENDEREÇOS\nLOCAL: opção 1, porta preferencial TCP 3389.\nREMOTA: opção 2, porta preferencial TCP 3390.\nPortas iguais em máquinas distintas não conflitam. Na LOCAL, cada regra NAT precisa de uma combinação de IP, protocolo e porta disponível.\n127.0.0.1: endereço da própria máquina onde o cliente está executando.\n10.0.2.2: endereço especial do hospedeiro visto pela VM no NAT convencional do VirtualBox, quando permitido.\n10.0.2.15: exemplo de endereço da VM atribuído pelo DHCP padrão do VirtualBox.\n0.0.0.0: todas as interfaces IPv4 para escuta; não é endereço de destino para conexão.\n\n3. NAT E BRIDGE\nNAT: a VM utiliza uma rede virtual e o virtualizador traduz o tráfego. No VirtualBox NAT convencional, LOCAL → VM normalmente requer redirecionamento; VM → LOCAL usa o endereço especial do hospedeiro quando disponível.\nBridge: a VM participa da rede física por meio de uma interface virtual. Use os IPs reais da LOCAL e da VM. O acesso depende das políticas da rede e do firewall. Bridge não significa rede isolada.\nDHCP: atribuição automática de endereços. IP estático: endereço configurado manualmente, sem conflito com outros equipamentos.\n\n4. REDIRECIONAMENTO E MÚLTIPLAS VMs\nVirtualBox NAT: IP do hospedeiro 127.0.0.1 restringe a entrada à interface de loopback. IP do convidado vazio é adequado ao DHCP padrão; para IP estático, informe o endereço real.\nExemplo: VM 1 usa 127.0.0.1:3390; VM 2 usa 127.0.0.1:3391. Ambas podem usar a porta interna 3390.\nA porta externa identifica a regra; a porta interna identifica o serviço XRDP da VM.\n\n5. CONTAS, SENHAS E CERTIFICADOS\nUtilize uma conta comum existente no destino, com senha forte e exclusiva. Evite login root. Não coloque senhas em comandos, LOGs ou relatórios.\nTLS protege a comunicação; confira a identidade do certificado antes de aceitá-lo. NLA é um mecanismo de autenticação anterior à sessão gráfica em servidores compatíveis. Não desative TLS ou NLA para acomodar clientes legados.\n\n6. FIREWALL E EXPOSIÇÃO\nNão exponha RDP diretamente à internet. Prefira redes confiáveis ou VPN para acesso externo autorizado.\nQuando houver firewall ativo, permita somente a porta necessária e restrinja as origens quando possível. Não instale nem ative um firewall apenas para concluir a preparação do programa. Ausência de firewall não garante segurança.\nMantenha sistema, XRDP e clientes atualizados pelos canais confiáveis da distribuição.\n\n7. BACKUP, LOG E ROLLBACK\nConsulte o resumo e o LOG antes de alterar configurações. Preserve os arquivos de backup gerados pelo programa. O rollback de configuração não equivale a uma restauração integral do sistema.\n\nSEMELHANÇAS E DIFERENÇAS\nLOCAL e REMOTA utilizam o mesmo protocolo e os mesmos princípios de segurança. A direção da conexão determina onde instalar o cliente, qual servidor acessar e qual endereço e porta utilizar.')]
def run(s):
    curses.curs_set(0)
    s.keypad(True)
    curses.mousemask(curses.ALL_MOUSE_EVENTS)
    color = curses.has_colors() and 'NO_COLOR' not in os.environ and os.environ.get('RDP_ASCII') != '1'
    if color:
        curses.start_color(); curses.use_default_colors()
        curses.init_pair(1,curses.COLOR_YELLOW,-1); curses.init_pair(2,curses.COLOR_YELLOW,-1); curses.init_pair(3,curses.COLOR_BLACK,curses.COLOR_YELLOW)
        curses.init_pair(9,curses.COLOR_CYAN,-1)
        if curses.COLORS >= 256:
            for i, shade in enumerate((136,178,226,178,136),4): curses.init_pair(i,shade,-1)
            for i, shade in enumerate((178,220,226,220,178),10): curses.init_pair(i,curses.COLOR_BLACK,shade)
    def attr(n): return curses.color_pair(n) if color else 0
    topic=-1; selected=0; top=0
    while True:
        s.erase(); h,w=s.getmaxyx(); width=w-1
        if h<15 or width<24:
            s.addnstr(0,0,'Amplie o terminal ou X para sair',max(1,width)); s.refresh()
            if s.getch() in (ord('x'),ord('X')):
                if topic<0: return
                topic=-1; top=0
            continue
        inner=width-4
        def edge(y):
            for x in range(width): s.addstr(y,x,'█',attr(4+min(4,x*5//width) if color and curses.COLORS>=256 else 1))
        def row(y,t='',a=0,center=False):
            t=t[:inner]; t=t.center(inner) if center else t.ljust(inner)
            s.addstr(y,0,'█',attr(1)); s.addstr(y,1,' '+t+' ',a); s.addstr(y,width-1,'█',attr(2))
            if center and color and curses.COLORS>=256 and a == (attr(3)|curses.A_BOLD):
                for x in range(1,width-1): s.chgat(y,x,1,attr(10+min(4,(x-1)*5//(width-2)))|curses.A_BOLD)
            if topic>=0 and not center and not a:
                pattern=r"(?:\b(?:\d{1,3}\.){3}\d{1,3}(?::\d+)?\b|\b\d+\b|\b(?:NAT|Bridge|TCP|XRDP|Remmina|FreeRDP|RDesktop|LOCAL|VM|IP|PORTA|DHCP|X11|TLS|NLA)\b|(?:ip -4 -br addr|ip -4 addr|ip route|nc -vz|ss -lnt|ss -ltn|grep :3389|systemctl status|journalctl -u|bash rdp-vm-manager-manual.sh|xfreerdp3?|rdesktop|virsh net-dumpxml default|firewall-cmd --list-all|ufw status)|(?:Servidor|Usuário|Senha|Domínio|Protocolo|Nome|Segurança|Resolução|Adaptador de Rede|Cabo conectado|Redirecionamento de portas|Porta do convidado|Porta do hospedeiro|IP do convidado|porta convidado|IP convidado|IP do hospedeiro)(?=[: ,.]|$))"
                for m in re.finditer(pattern,t,re.IGNORECASE): s.chgat(y,2+m.start(),len(m.group()),attr(9)|curses.A_BOLD|curses.A_UNDERLINE)
        back='X - Menu' if topic<0 else 'X - Índice'
        footer='Mouse | Setas | Enter | PgUp/PgDn | Home/End | '+back
        if len(footer)>inner: footer='Mouse | ↑↓ | Enter | PgUp/Dn | '+back
        if len(footer)>inner: footer='↑↓ | Enter | '+back
        if len(footer)>inner: footer=back
        edge(0); row(1,'ÍNDICE INTERATIVO' if topic<0 else chapters[topic][0],attr(3)|curses.A_BOLD,True); edge(2)
        page=h-12; row(3)
        if topic<0:
            lines=[f'{i+1:02d} - {c[0]}' for i,c in enumerate(chapters)]
            top=max(0,min(top,len(lines)-1)); top=min(top,selected); top=max(top,selected-page+1)
        else:
            lines=[]
            for p in chapters[topic][1].splitlines(): lines.extend(textwrap.wrap(p,inner) or ['']); lines.append('')
            top=max(0,min(top,max(0,len(lines)-page)))
        for j in range(page):
            k=top+j; row(4+j,lines[k] if k<len(lines) else '',curses.A_REVERSE if topic<0 and k==selected else 0)
        row(h-8); edge(h-7); row(h-6,'NAVEGAÇÃO DO MANUAL',attr(3)|curses.A_BOLD,True); row(h-5); row(h-4,footer,0,True); row(h-3); edge(h-2)
        s.refresh(); key=s.getch()
        if key in (ord('x'),ord('X')):
            if topic<0: return
            topic=-1; top=0; continue
        if key in (ord('i'),ord('I')): topic=-1; top=0; continue
        if key==curses.KEY_MOUSE:
            try: _,mx,my,_,state=curses.getmouse()
            except curses.error: continue
            if topic<0 and 4<=my<4+page and top+my-4<len(chapters) and state & (curses.BUTTON1_CLICKED|curses.BUTTON1_PRESSED|curses.BUTTON1_RELEASED):
                selected=top+my-4; topic=selected; top=0
            continue
        if topic<0:
            if key in (10,13,curses.KEY_ENTER): topic=selected; top=0; continue
            delta={curses.KEY_UP:-1,curses.KEY_DOWN:1,curses.KEY_PPAGE:-page,curses.KEY_NPAGE:page}.get(key,0)
            selected=max(0,min(len(chapters)-1,selected+delta))
            if key==curses.KEY_HOME: selected=0
            if key==curses.KEY_END: selected=len(chapters)-1
        else:
            top+= {curses.KEY_UP:-1,curses.KEY_DOWN:1,curses.KEY_PPAGE:-page,curses.KEY_NPAGE:page}.get(key,0)
            if key==curses.KEY_HOME: top=0
            if key==curses.KEY_END: top=len(lines)
try:
    # stdin do Python contém o código; curses lê o terminal real.
    fd=os.open('/dev/tty',os.O_RDONLY); os.dup2(fd,0); os.close(fd)
    curses.wrapper(run)
except (OSError,curses.error) as e:
    print('Manual interativo indisponível:',e)
    for title,body in chapters: print('\n'+title+'\n'+body)
PYMANUAL
}

prepare
log_catalog(){
    local file name kind stamp key i notice='' selected
    local -a files
    while :; do
        files=()
        for file in "$DIR"/*.log; do
            [[ -f $file && -r $file && ! -L $file ]] || continue
            files+=("$file")
        done
        if [[ -t 1 && ${TERM:-dumb} != dumb ]]; then tput clear 2>/dev/null || :; fi
        edge; title 'CENTRAL DE LOGS - RDP-VM Manager'; edge; row ''
        metric 'Diretório' "$DIR"
        metric 'Arquivos disponíveis' "${#files[@]}"
        row ''; edge; title 'REGISTROS DE EXECUÇÃO'; row ''
        for ((i=0;i<${#files[@]};i++)); do
            file=${files[i]}; name=${file##*/}
            case $name in
                preparacao.*) kind='Preparação do ambiente';;
                instalacao.*) kind='Instalação / configuração';;
                reparo.*) kind='Reparo do serviço';;
                restauracao.*) kind='Restauração do serviço';;
                revisao.*) kind='Revisão do serviço';;
                logdexecução*)
                    IFS= read -r kind < "$file" || kind=''
                    case $kind in 'Tipo: '*) kind=${kind#Tipo: };; *) kind='Registro de execução';; esac;;
                *) kind='Registro de execução';;
            esac
            stamp=$(stat -c '%y' -- "$file" 2>/dev/null) || stamp='Data indisponível'
            option "$((i+1)) - $kind"
            row "    Arquivo: $name"
            row "    Modificado: ${stamp:0:19}"
            row ''
        done
        ((${#files[@]})) || row 'Nenhum LOG disponível.'
        [[ -z $notice ]] || row "$notice"
        row ''; edge; title 'NAVEGAÇÃO'; row ''
        center 'Número - Abrir LOG | X / 0 - Menu principal'; row ''; edge
        printf '\nEscolha: '; IFS= read -r key || return 0
        case $key in x|X|0) return 0;; esac
        notice='Opção inválida.'
        if [[ $key =~ ^[1-9][0-9]{0,5}$ ]] && ((key<=${#files[@]})); then
            selected=${files[key-1]}
            if [[ -f $selected && -r $selected && ! -L $selected ]]; then
                LOG=$selected; log_summary 'Consulta na tela'; return 0
            fi
            notice='LOG indisponível; selecione outro arquivo.'
        fi
    done
}
while :; do [[ -n $C ]] && printf '\033[2J\033[H'; menu; printf '\nSelecione uma opção [0-11]: '; read -r n || exit; printf '\n'; case $n in 1) operation XRDP LOCAL;; 2) operation XRDP VM;; 3) operation Remmina;; 4) operation FreeRDP;; 5) operation RDesktop;; 6) log_catalog;; 7) LOG=$PREP; preparation_summary;; 8) manual_screen;; 9) browser_operation Chromium;; 10) browser_operation Firefox;; 11) open_program_documentation;; 0) exit;; esac; done
