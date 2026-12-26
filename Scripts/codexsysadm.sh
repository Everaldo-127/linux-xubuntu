#!/usr/bin/env bash
# ============================================================================
# CODEX SYSADMIN
# Versao: 8.7.0
#
# Objetivo:
# Preparar ambiente Codex para atividades de SysAdmin.
#
# Plataformas:
# Linux e macOS.
# BSD: deteccao e operacoes locais limitadas.
# Windows: nao suportado por este instalador Bash.
#
# Caracteristicas:
# - Execucao sem argumentos.
# - Backup seletivo.
# - Backup na raiz da HOME.
# - Idempotencia.
# - Preservacao de instalacoes existentes.
# - Node.js 22.19 ou superior.
# - npm.
# - Codex CLI.
# - Playwright CLI.
# - Deteccao de navegadores.
# - Skills SysAdmin gerais e de provedores cloud.
# - Plugins Codex.
# - Logs.
# - Relatorios TXT, JSON, CSV e HTML por execucao, na Area de Trabalho detectada.
# - Resumo final com menu para abrir os relatorios.
# - Painéis coloridos com campos alinhados e quebra interna sem perda de texto.
# - Molduras responsivas de 32 a 100 caracteres.
# - Protecao contra erros comuns de permissao.
#
# Nao faz:
# - Backup integral do sistema.
# - Copia de documentos pessoais.
# - Copia de credenciais, tokens ou sessoes.
# - Importacao/exportacao de configuracoes pessoais.
# - Remocao de componentes preexistentes.
# - Atualizacao automatica de componentes funcionais.
# ============================================================================

if ((BASH_VERSINFO[0] < 4)); then
    # Bash 3.x treats an empty array as unset under nounset; keep strict error
    # and pipeline handling without aborting on optional empty result lists.
    set -Ee -o pipefail
else
    set -Eeuo pipefail
fi
IFS=$'\n\t'
umask 077

VERSION="8.7.0"
FRAME_WIDTH=100
COLOR_ENABLED=0
if [[ -t 1 && -z "${NO_COLOR+x}" && "${TERM:-dumb}" != "dumb" ]]; then
    COLOR_ENABLED=1
fi

HOME_DIR="${HOME:?HOME nao definido}"
if [[ "$(id -u)" -eq 0 ]]; then
    printf 'Execute como usuario normal, sem sudo. O script usa sudo somente nas instalacoes de sistema.\n' >&2
    exit 1
fi
if [[ "$HOME_DIR" != /* || "$HOME_DIR" == "/" ]]; then
    printf 'HOME precisa apontar para o diretorio pessoal do usuario.\n' >&2
    exit 1
fi
BACKUP_ROOT="$HOME_DIR/backup"
TIMESTAMP="$(date '+%Y%m%d-%H%M%S')"
BACKUP_DIR="$BACKUP_ROOT/codex-sysadmin-$TIMESTAMP"

LOG_FILE=""
REPORT_FILE=""
REPORT_DIR=""
REPORT_ROOT=""
REPORT_TIMESTAMP="$(date '+%Y-%m-%d_%H-%M-%S')"
BACKUP_REPORT_FILE=""
ERRORS=0
WARNINGS=0
CHANGES=0
FINALIZED=0
WARNINGS_LIST=()
ERRORS_LIST=()
ACTIONS_LIST=()
SKILL_COUNT=0
PLUGIN_COUNT=0
PLUGIN_INVENTORY_JSON=""
PLUGIN_INVENTORY_LOADED=0
MARKETPLACE_INVENTORY_JSON=""
MARKETPLACE_INVENTORY_LOADED=0
CURRENT_STAGE=""
CURRENT_STAGE_PROGRESS=0
CURRENT_STAGE_ACTIVE=0

OS="nao detectado"
DISTRO="nao detectada"
DISTRO_VERSION="nao detectada"
KERNEL="nao detectado"
ARCH="nao detectada"

LOCAL_ROOT="$HOME_DIR/.local"
NODE_ROOT="$LOCAL_ROOT/opt"
NPM_PREFIX="$LOCAL_ROOT"
NODE_BIN_DIR=""
NODE_TEMP_DIR=""

BACKUP_MANIFEST=""

# ============================================================================
# INTERFACE
# ============================================================================

repeat_symbol() {
    local count="$1"
    local symbol="$2"
    local result=""

    while ((count > 0)); do
        result+="$symbol"
        count=$((count - 1))
    done
    printf '%s' "$result"
}

configure_frame_width() {
    local available="${COLUMNS:-}"
    if [[ ! "$available" =~ ^[0-9]+$ ]] || ((available < 32)); then
        if [[ -t 1 ]] && command_exists tput; then
            available="$(tput cols 2>/dev/null || printf 100)"
        else
            available=100
        fi
    fi
    ((available > 100)) && available=100
    ((available < 32)) && available=32
    FRAME_WIDTH="$available"
}

line() {
    printf '%s\n' "$(repeat_symbol "$FRAME_WIDTH" '━')"
}

panel() {
    box_output "ETAPA" "$1"
}

stage_panel() {
    CURRENT_STAGE="$1"
    CURRENT_STAGE_PROGRESS=0
    CURRENT_STAGE_ACTIVE=1
    render_stage_panel
}

stage_progress_text() {
    local percent="$1"
    local bar_width=$((FRAME_WIDTH - 24))
    local filled
    local empty

    ((bar_width < 8)) && bar_width=8
    filled=$((bar_width * percent / 100))
    empty=$((bar_width - filled))
    printf 'Progresso [%s%s] %s%%' \
        "$(repeat_symbol "$filled" '#')" "$(repeat_symbol "$empty" '-')" "$percent"
}

render_stage_panel() {
    box_output "ETAPA" "$CURRENT_STAGE"$'\n'"$(stage_progress_text "$CURRENT_STAGE_PROGRESS")"
}

show_final_progress() {
    local bar_width=$((FRAME_WIDTH - 24))
    local bar

    ((bar_width < 8)) && bar_width=8
    bar="$(repeat_symbol "$bar_width" '#')"
    box_output "PROGRESSO FINAL" "Progresso [$bar] 100%"
}

stage_progress() {
    local requested="$1"
    ((requested > CURRENT_STAGE_PROGRESS)) || return 0
    ((requested > 100)) && requested=100
    CURRENT_STAGE_PROGRESS="$requested"
    render_stage_panel
}

stage_complete() {
    CURRENT_STAGE_PROGRESS=100
    render_stage_panel
    CURRENT_STAGE_ACTIVE=0
}

box_output() {
    local label="$1"
    local content="$2"

    if ((CURRENT_STAGE_ACTIVE)) && [[ "$label" != "ETAPA" && "$label" != "PROGRESSO FINAL" ]]; then
        content+=$'\n'"$(stage_progress_text "$CURRENT_STAGE_PROGRESS")"
    fi
    box_render "$label" "$content"
}

box_render() {
    local label="$1"
    local content="$2"
    local inner_width=$((FRAME_WIDTH - 2))
    local border_width=$((FRAME_WIDTH - 2))
    local row
    local field
    local value
    local part
    local title_row
    local marker
    local field_width
    local value_width
    local content_width=$((FRAME_WIDTH - 6))
    local title_left
    local title_right
    local row_field
    local field_parts=()
    local value_parts=()
    local field_count
    local value_count
    local line_count
    local line_index
    local border_color=""
    local title_background=""
    local field_color=""
    local value_color=""
    local reset_color=""
    local max_field=0

    if ((COLOR_ENABLED)); then
        reset_color=$'\033[0m'
        field_color=$'\033[1;96m'
        case "$label" in
            OK*) border_color=$'\033[1;92m'; title_background=$'\033[1;30;102m'; value_color=$'\033[1;92m' ;;
            AVISO*) border_color=$'\033[1;93m'; title_background=$'\033[1;30;103m'; value_color=$'\033[1;93m' ;;
            ERRO*) border_color=$'\033[1;91m'; title_background=$'\033[1;97;101m'; value_color=$'\033[1;91m' ;;
            INFO*) border_color=$'\033[1;94m'; title_background=$'\033[1;97;104m'; value_color=$'\033[1;97m' ;;
            ETAPA*) border_color=$'\033[1;95m'; title_background=$'\033[1;97;105m'; value_color=$'\033[1;97m' ;;
            *) border_color=$'\033[1;96m'; title_background=$'\033[1;30;106m'; value_color=$'\033[1;97m' ;;
        esac
    fi

    while IFS= read -r row; do
        if [[ "$row" == *:* ]]; then
            row_field="${row%%:*}"
            row_field="${row_field#${row_field%%[![:space:]]*}}"
            row_field="${row_field%${row_field##*[![:space:]]}}"
            if ((${#row_field} > max_field)); then max_field=${#row_field}; fi
        fi
    done < <(printf '%s\n' "$content")

    field_width=$max_field
    ((field_width > content_width / 3)) && field_width=$((content_width / 3))
    value_width=$((content_width - field_width - 3))

    printf '%s┏%s┓%s\n' "$border_color" "$(repeat_symbol "$border_width" '━')" "$reset_color"
    while IFS= read -r title_row; do
        title_left=$(((inner_width - ${#title_row}) / 2))
        title_right=$((inner_width - ${#title_row} - title_left))
        printf '%s┃%s%*s%s%s%*s%s%s┃%s\n' "$border_color" "$title_background" \
            "$title_left" '' "$title_row" "$title_background" "$title_right" '' "$reset_color" "$border_color" "$reset_color"
    done < <(printf '◆ %s ◆\n' "$label" | fold -s -w "$inner_width")
    printf '%s┣%s┫%s\n' "$border_color" "$(repeat_symbol "$border_width" '━')" "$reset_color"

    while IFS= read -r row; do
        if [[ "$row" == *:* && $field_width -gt 0 ]]; then
            field="${row%%:*}"
            field="${field#${field%%[![:space:]]*}}"
            field="${field%${field##*[![:space:]]}}"
            value="${row#*:}"
            value="${value# }"
            field_parts=()
            value_parts=()
            while IFS= read -r part; do field_parts+=("$part"); done < <(printf '%s\n' "$field" | fold -s -w "$field_width")
            while IFS= read -r part; do value_parts+=("$part"); done < <(printf '%s\n' "$value" | fold -s -w "$value_width")
            field_count=${#field_parts[@]}
            value_count=${#value_parts[@]}
            line_count=$field_count
            ((value_count > line_count)) && line_count=$value_count
            for ((line_index = 0; line_index < line_count; line_index++)); do
                field=""
                value=""
                marker="·"
                if ((line_index == 0)); then marker="◆"; fi
                if ((line_index < field_count)); then field="${field_parts[$line_index]}"; fi
                if ((line_index < value_count)); then value="${value_parts[$line_index]}"; fi
                printf '%s┃ %s%s%s %s%-*s%s %s│%s %s%-*s%s %s┃%s\n' \
                    "$border_color" "$border_color" "$marker" "$reset_color" "$field_color" "$field_width" "$field" \
                    "$reset_color" "$border_color" "$reset_color" "$value_color" "$value_width" "$value" \
                    "$reset_color" "$border_color" "$reset_color"
            done
        else
            value_parts=()
            while IFS= read -r part; do value_parts+=("$part"); done < <(printf '%s\n' "$row" | fold -s -w "$content_width")
            line_index=0
            for part in "${value_parts[@]}"; do
                marker="·"
                if ((line_index == 0)); then marker="◆"; fi
                printf '%s┃ %s%s%s %s%-*s%s %s┃%s\n' "$border_color" "$border_color" "$marker" "$reset_color" \
                    "$value_color" "$content_width" "$part" "$reset_color" "$border_color" "$reset_color"
                line_index=$((line_index + 1))
            done
        fi
    done < <(printf '%s\n' "$content")

    printf '%s┗%s┛%s\n' "$border_color" "$(repeat_symbol "$border_width" '━')" "$reset_color"
}

message() {
    box_output "INFO" "$*"
}

run_boxed_command() {
    local label="$1"
    shift
    local output
    local status

    message "Executando: $label"
    if output="$("$@" 2>&1)"; then
        if [[ -z "$output" ]]; then output="Concluido."; fi
        [[ -n "$LOG_FILE" && -f "$LOG_FILE" ]] && printf '\n[%s]\n%s\n' "$label" "$output" >> "$LOG_FILE"
        box_output "$label" "$output"
    else
        status=$?
        if [[ -z "$output" ]]; then output="Comando terminou com codigo $status."; fi
        [[ -n "$LOG_FILE" && -f "$LOG_FILE" ]] && printf '\n[ERRO: %s]\n%s\n' "$label" "$output" >> "$LOG_FILE"
        box_output "ERRO: $label" "$output" >&2
        return "$status"
    fi
}

success() {
    ACTIONS_LIST+=("$*")
    box_output "OK" "$*"
}

warning() {
    WARNINGS=$((WARNINGS + 1))
    WARNINGS_LIST+=("$*")
    box_output "AVISO" "$*"
}

failure() {
    ERRORS=$((ERRORS + 1))
    ERRORS_LIST+=("$*")
    box_output "ERRO" "$*" >&2
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

run_codex_control_plane() (
    # Plugin catalog/install operations do not need cloud-provider secrets.
    # Keep the user's Codex authentication intact, but do not forward service keys.
    unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
    unset AZURE_CLIENT_SECRET AZURE_ACCESS_TOKEN
    unset DEVELOPERKNOWLEDGE_API_KEY GOOGLE_API_KEY GOOGLE_APPLICATION_CREDENTIALS
    unset GOOGLE_OAUTH_ACCESS_TOKEN CLOUDSDK_AUTH_ACCESS_TOKEN
    unset DD_API_KEY DD_APP_KEY CLOUDFLARE_API_KEY CLOUDFLARE_API_TOKEN
    unset GITHUB_TOKEN GH_TOKEN SENTRY_AUTH_TOKEN SLACK_BOT_TOKEN ATLASSIAN_API_TOKEN
    unset FALCON_CLIENT_ID FALCON_CLIENT_SECRET CROWDSTRIKE_CLIENT_ID CROWDSTRIKE_CLIENT_SECRET
    unset NPM_TOKEN NODE_AUTH_TOKEN
    if command_exists timeout; then
        timeout --signal=TERM --kill-after=10 120 codex "$@"
    elif command_exists gtimeout; then
        gtimeout --signal=TERM --kill-after=10 120 codex "$@"
    else
        codex "$@"
    fi
)

run_codex_google_plugin() (
    # Google plugin setup may need this one variable; never pass other cloud keys.
    unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN
    unset AZURE_CLIENT_SECRET AZURE_ACCESS_TOKEN GOOGLE_API_KEY GOOGLE_APPLICATION_CREDENTIALS
    unset GOOGLE_OAUTH_ACCESS_TOKEN CLOUDSDK_AUTH_ACCESS_TOKEN
    unset DD_API_KEY DD_APP_KEY CLOUDFLARE_API_KEY CLOUDFLARE_API_TOKEN
    unset GITHUB_TOKEN GH_TOKEN SENTRY_AUTH_TOKEN SLACK_BOT_TOKEN ATLASSIAN_API_TOKEN
    unset FALCON_CLIENT_ID FALCON_CLIENT_SECRET CROWDSTRIKE_CLIENT_ID CROWDSTRIKE_CLIENT_SECRET
    unset NPM_TOKEN NODE_AUTH_TOKEN
    if command_exists timeout; then
        timeout --signal=TERM --kill-after=10 180 codex "$@"
    elif command_exists gtimeout; then
        gtimeout --signal=TERM --kill-after=10 180 codex "$@"
    else
        codex "$@"
    fi
)

# ============================================================================
# TRATAMENTO DE ERROS
# ============================================================================

on_error() {
    local code=$?
    local line_number="${1:-desconhecida}"

    trap - ERR

    failure "Falha na linha $line_number."
    failure "Codigo de saida: $code"

    message "A execucao foi interrompida."
    message "Nenhum componente preexistente sera removido."

    if [[ -n "$BACKUP_DIR" && -d "$BACKUP_DIR" ]]; then
        message "Backup: $BACKUP_DIR"
        message "Log: $LOG_FILE"
    fi

    exit "$code"
}

trap 'on_error "$LINENO"' ERR
trap 'failure "Execucao interrompida pelo usuario."; exit 130' INT
trap 'failure "Execucao interrompida por sinal do sistema."; exit 143' TERM

cleanup_node_temp() {
    if [[ -n "${NODE_TEMP_DIR:-}" && -d "$NODE_TEMP_DIR" ]]; then
        rm -rf -- "$NODE_TEMP_DIR"
    fi
    NODE_TEMP_DIR=""
}

on_exit() {
    local status=$?
    trap - EXIT
    cleanup_node_temp
    if [[ "$FINALIZED" -eq 0 && -n "$REPORT_DIR" && -d "$REPORT_DIR" ]]; then
        final_report || true
    fi
    if [[ "$FINALIZED" -eq 1 ]]; then
        show_final_progress
    fi
    exit "$status"
}

trap 'on_exit' EXIT

# ============================================================================
# DETECCAO DO SISTEMA
# ============================================================================

detect_system() {
    stage_panel "ETAPA 01/12 - DETECCAO DO SISTEMA"
    stage_progress 15

    OS="$(uname -s)"
    KERNEL="$(uname -r)"
    ARCH="$(uname -m)"

    stage_progress 35
    DISTRO="desconhecida"
    DISTRO_VERSION="desconhecida"

    case "$OS" in
        Linux)
            if [[ -r /etc/os-release ]]; then
                # shellcheck disable=SC1091
                . /etc/os-release

                DISTRO="${PRETTY_NAME:-${NAME:-Linux}}"
                DISTRO_VERSION="${VERSION_ID:-desconhecida}"
            fi
            ;;
        Darwin)
            DISTRO="macOS"
            DISTRO_VERSION="$(sw_vers -productVersion 2>/dev/null || printf desconhecida)"
            ;;
        FreeBSD)
            DISTRO="FreeBSD"
            ;;
        OpenBSD)
            DISTRO="OpenBSD"
            ;;
        NetBSD)
            DISTRO="NetBSD"
            ;;
        DragonFly)
            DISTRO="DragonFly BSD"
            ;;
        *)
            failure "Sistema operacional nao suportado."
            exit 1
            ;;
    esac

    message "Sistema operacional : $OS"
    message "Distribuicao        : $DISTRO"
    message "Versao              : $DISTRO_VERSION"
    message "Kernel              : $KERNEL"
    message "Arquitetura         : $ARCH"
    message "Usuario             : $(id -un)"
    message "UID                 : $(id -u)"
    message "HOME                : $HOME_DIR"
    message "Shell               : ${SHELL:-desconhecido}"

    success "Deteccao concluida."
    stage_complete
}

# ============================================================================
# GERENCIADOR DE PACOTES
# ============================================================================

detect_package_manager() {
    stage_panel "ETAPA 02/12 - GERENCIADOR DE PACOTES"
    stage_progress 25
    PACKAGE_MANAGER=""

    if command_exists apt-get; then
        PACKAGE_MANAGER="apt-get"
    elif command_exists dnf; then
        PACKAGE_MANAGER="dnf"
    elif command_exists yum; then
        PACKAGE_MANAGER="yum"
    elif command_exists pacman; then
        PACKAGE_MANAGER="pacman"
    elif command_exists zypper; then
        PACKAGE_MANAGER="zypper"
    elif command_exists apk; then
        PACKAGE_MANAGER="apk"
    elif command_exists brew; then
        PACKAGE_MANAGER="brew"
    elif command_exists pkg; then
        PACKAGE_MANAGER="pkg"
    elif command_exists pkgin; then
        PACKAGE_MANAGER="pkgin"
    fi

    stage_progress 70
    message "Gerenciador de pacotes: ${PACKAGE_MANAGER:-nao identificado}"
    stage_complete
}

# ============================================================================
# BACKUP SELETIVO
# ============================================================================

backup_npmrc() {
    local source="$1"
    local relative="${source#"$HOME_DIR"/}"
    local destination="$BACKUP_DIR/files/$relative"

    if [[ "$source" != "$HOME_DIR/"* ]]; then
        failure "Tentativa de backup fora da HOME: $source"
        return 1
    fi

    if [[ -L "$source" ]]; then
        warning "Arquivo npmrc simbolico nao foi copiado: $relative"
        printf 'NAO_COPIADO\t%s\n' "$relative" >> "$BACKUP_MANIFEST"
        return 0
    fi

    if [[ ! -f "$source" ]]; then
        printf 'AUSENTE\t%s\n' "$relative" >> "$BACKUP_MANIFEST"
        return 0
    fi

    mkdir -p "$(dirname "$destination")"
    awk '
        {
            if ($0 ~ /^[[:space:]]*prefix[[:space:]]*=/) {
                print
                found = 1
            }
        }
        END { if (!found) print "# PREFIX_NOT_SET" }
    ' "$source" > "$destination"
    chmod 600 "$destination"
    printf 'BACKUP_REDACTED\t%s\n' "$relative" >> "$BACKUP_MANIFEST"
    success "Backup npmrc sanitizado: $relative"
}

create_backup() {
    stage_panel "ETAPA 03/12 - BACKUP SELETIVO"
    stage_progress 15

    mkdir -p "$BACKUP_ROOT"

    if [[ ! -d "$BACKUP_ROOT" || ! -w "$BACKUP_ROOT" ]]; then
        failure "Nao foi possivel gravar em $BACKUP_ROOT"
        exit 1
    fi

    if [[ -L "$BACKUP_ROOT" ]]; then
        failure "O diretorio de backup e um link simbolico: $BACKUP_ROOT"
        exit 1
    fi

    if [[ -e "$BACKUP_DIR" ]]; then
        failure "O diretorio de backup ja existe."
        exit 1
    fi

    mkdir -m 700 "$BACKUP_DIR"
    mkdir -m 700 "$BACKUP_DIR/files"

    LOG_FILE="$BACKUP_DIR/execucao.log"
    BACKUP_REPORT_FILE="$BACKUP_DIR/relatorio-backup.txt"
    BACKUP_MANIFEST="$BACKUP_DIR/manifesto.tsv"

    touch "$LOG_FILE" "$BACKUP_REPORT_FILE" "$BACKUP_MANIFEST"
    chmod 600 "$LOG_FILE" "$BACKUP_REPORT_FILE" "$BACKUP_MANIFEST"

    # Duplica stdout/stderr para o log e preserva a exibicao no terminal.
    exec > >(tee -a "$LOG_FILE") 2>&1

    {
        printf 'BACKUP CODEX SYSADMIN\n'
        printf 'Versao: %s\n' "$VERSION"
        printf 'Data: %s\n' "$TIMESTAMP"
        printf 'Sistema: %s\n' "$OS"
        printf 'Distribuicao: %s\n' "$DISTRO"
        printf 'Arquitetura: %s\n' "$ARCH"
        printf '\n'
        printf 'O backup contem somente arquivos de configuracao selecionados.\n'
        printf 'Nao contem o sistema operacional ou arquivos pessoais.\n'
        printf '\n'
    } > "$BACKUP_REPORT_FILE"

    stage_progress 45
    # O npmrc pode conter tokens. Salva apenas configuracoes sem credenciais.
    backup_npmrc "$HOME_DIR/.npmrc"

    # O PATH e revertido removendo o bloco criado por este instalador.
    case "${SHELL:-}" in
        */bash) SHELL_PROFILE_RELATIVE=".bashrc" ;;
        */zsh) SHELL_PROFILE_RELATIVE=".zshrc" ;;
        *) SHELL_PROFILE_RELATIVE=".profile" ;;
    esac
    printf 'REVERSAO_MANUAL\t%s\n' "$SHELL_PROFILE_RELATIVE" >> "$BACKUP_MANIFEST"

    cat > "$BACKUP_DIR/COMO-RESTAURAR.txt" <<EOF
COMO RESTAURAR O BACKUP SELETIVO DO CODEX SYSADMIN

Este backup contem somente os arquivos listados em manifesto.tsv. Ele nao e
uma imagem completa do sistema e nao restaura pacotes, aplicativos, browsers,
skills, plugins, credenciais ou arquivos pessoais.

Local do backup: $BACKUP_DIR

Confira manifesto.tsv. Restaure entradas BACKUP ou BACKUP_REDACTED. Entradas
AUSENTE nao possuem copia. Os exemplos abaixo mostram os caminhos:

O arquivo files/.npmrc contem somente a configuracao prefix= anterior, ou o
marcador PREFIX_NOT_SET. Nao copie esse arquivo por cima do .npmrc atual. Para
restaurar, edite o .npmrc atual e recoloque a linha prefix= salva; se houver o
marcador, remova somente a linha prefix= adicionada pelo instalador. Isso
preserva tokens e outras configuracoes npm ja existentes.

Execute somente os comandos para arquivos marcados BACKUP ou BACKUP_REDACTED
no manifesto.
Antes de substituir um arquivo atual, faca uma copia dele em local seguro.
Para desfazer a alteracao de PATH, edite o perfil indicado por SHELL e remova
somente o bloco '# PATH Codex SysAdmin Setup' e a linha export PATH adjacente.
Depois, abra um novo terminal para recarregar o perfil do shell.

Este backup nao e uma imagem completa do sistema. Para reinstalar pacotes,
Codex, Playwright, browsers, Skills ou plugins, execute novamente o instalador.
EOF
    chmod 600 "$BACKUP_DIR/COMO-RESTAURAR.txt"
    stage_progress 75

    if [[ -s "$BACKUP_MANIFEST" ]]; then
        success "Manifesto de backup criado."
    fi

    success "Backup seletivo validado."
    message "Destino: $BACKUP_DIR"
    stage_complete
}

# ============================================================================
# DEPENDENCIAS
# ============================================================================

install_basic_dependencies() {
    stage_panel "ETAPA 04/12 - DEPENDENCIAS BASICAS"
    stage_progress 15

    local missing=()
    local tool

    for tool in curl git tar awk grep sed; do
        if ! command_exists "$tool" && ! { [[ "$tool" == "tar" ]] && command_exists gtar; }; then
            missing+=("$tool")
        else
            success "$tool disponivel."
        fi
    done

    if ((${#missing[@]} == 0)); then
        success "Dependencias basicas presentes."
        stage_complete
        return
    fi

    stage_progress 35
    warning "Dependencias ausentes: ${missing[*]}"

    if [[ "$PACKAGE_MANAGER" != "brew" ]] && ! command_exists sudo; then
        failure "sudo e necessario para instalar dependencias do sistema."
        exit 1
    fi

    case "$PACKAGE_MANAGER" in
        apt-get)
            run_boxed_command "APT / DEPENDENCIAS" sudo apt-get install -y curl git tar gawk grep sed
            ;;
        dnf)
            run_boxed_command "DNF / DEPENDENCIAS" sudo dnf install -y curl git tar gawk grep sed
            ;;
        yum)
            run_boxed_command "YUM / DEPENDENCIAS" sudo yum install -y curl git tar gawk grep sed
            ;;
        pacman)
            run_boxed_command "PACMAN / DEPENDENCIAS" sudo pacman -S --needed curl git tar gawk grep sed
            ;;
        zypper)
            run_boxed_command "ZYPPER / DEPENDENCIAS" sudo zypper --non-interactive install curl git tar gawk grep sed
            ;;
        apk)
            run_boxed_command "APK / DEPENDENCIAS" sudo apk add curl git tar gawk grep sed
            ;;
        brew)
            run_boxed_command "BREW / DEPENDENCIAS" brew install curl git gawk gnu-tar gnu-sed
            ;;
        pkg)
            run_boxed_command "PKG / DEPENDENCIAS" sudo pkg install -y curl git gtar gawk grep
            ;;
        pkgin)
            run_boxed_command "PKGIN / DEPENDENCIAS" sudo pkgin -y install curl git gtar gawk grep
            ;;
        *)
            failure "Gerenciador nao identificado para instalar dependencias."
            exit 1
            ;;
    esac

    stage_progress 80
    for tool in curl git tar awk grep sed; do
        if ! command_exists "$tool" && ! { [[ "$tool" == "tar" ]] && command_exists gtar; }; then
            failure "Dependencia continua ausente: $tool"
            exit 1
        fi
    done

    success "Dependencias verificadas."
    CHANGES=$((CHANGES + 1))
    stage_complete
}

# ============================================================================
# NODE.JS OFICIAL
# ============================================================================

node_version_compatible() {
    node -e '
        const [major, minor] = process.versions.node.split(".").map(Number);
        process.exit(major > 22 || (major === 22 && minor >= 19) ? 0 : 1);
    ' >/dev/null 2>&1
}

local_node_compatible() {
    local node_binary="$1"
    "$node_binary" -e '
        const [major, minor] = process.versions.node.split(".").map(Number);
        process.exit(major > 22 || (major === 22 && minor >= 19) ? 0 : 1);
    ' >/dev/null 2>&1
}

node_platform() {
    case "$OS" in
        Linux)
            printf 'linux'
            ;;
        Darwin)
            printf 'darwin'
            ;;
        *)
            return 1
            ;;
    esac
}

node_architecture() {
    case "$ARCH" in
        x86_64|amd64)
            printf 'x64'
            ;;
        aarch64|arm64)
            printf 'arm64'
            ;;
        *)
            return 1
            ;;
    esac
}

use_existing_local_node() {
    local platform="$1"
    local architecture="$2"
    local candidate

    for candidate in "$NODE_ROOT"/node-v*-"$platform"-"$architecture"; do
        [[ -d "$candidate" && ! -L "$candidate" ]] || continue
        [[ -x "$candidate/bin/node" && -x "$candidate/bin/npm" ]] || continue

        if local_node_compatible "$candidate/bin/node"; then
            NODE_BIN_DIR="$candidate/bin"
            export PATH="$NODE_BIN_DIR:$PATH"
            success "Node.js local compativel reutilizado."
            message "Versao: $("$NODE_BIN_DIR/node" --version)"
            return 0
        fi
    done

    return 1
}

install_node_official() {
    stage_panel "ETAPA 05/12 - NODE.JS E NPM"
    stage_progress 15

    local platform=""
    local architecture=""

    if [[ "$OS" == "Linux" || "$OS" == "Darwin" ]]; then
        platform="$(node_platform)"
        architecture="$(node_architecture)" || {
            failure "Arquitetura nao suportada para o binario oficial do Node.js."
            exit 1
        }
    fi

    stage_progress 30
    if command_exists node && command_exists npm; then
        message "Node.js encontrado: $(node --version)"
        message "npm encontrado: $(npm --version)"

        if node_version_compatible; then
            success "Node.js compativel. Nenhuma atualizacao sera feita."
            stage_complete
            return
        fi

        warning "Node.js existente abaixo de 22.19."
        message "A instalacao nova sera paralela, sem substituir a existente."
    else
        warning "Node.js ou npm ausente."
    fi

    if [[ "$OS" == "Linux" || "$OS" == "Darwin" ]] && use_existing_local_node "$platform" "$architecture"; then
        stage_complete
        return
    fi

    if [[ "$OS" != "Linux" && "$OS" != "Darwin" ]]; then
        failure "Binario oficial Node.js nao configurado para este sistema."
        exit 1
    fi

    local index_file
    local version
    local archive
    local checksum_file
    local expected_hash
    local actual_hash
    local temporary

    mkdir -p "$NODE_ROOT"

    NODE_TEMP_DIR="$(mktemp -d)"
    temporary="$NODE_TEMP_DIR"

    stage_progress 45
    index_file="$temporary/index.tab"

    run_boxed_command "NODE / INDICE LTS" curl -fsSL --retry 3 \
        https://nodejs.org/dist/index.tab \
        -o "$index_file"

    version="$(
        awk -F '\t' '
            NR == 1 {
                for (i = 1; i <= NF; i++) {
                    if ($i == "lts") column = i
                }
                next
            }
            column && $column != "" && $column != "-" {
                print $1
                exit
            }
        ' "$index_file"
    )"

    if [[ -z "$version" ]]; then
        failure "Nao foi possivel identificar a versao LTS oficial."
        exit 1
    fi

    archive="node-${version}-${platform}-${architecture}.tar.xz"

    run_boxed_command "NODE / ARQUIVO" curl -fsSL --retry 3 \
        "https://nodejs.org/dist/${version}/${archive}" \
        -o "$temporary/$archive"

    checksum_file="$temporary/SHASUMS256.txt"

    run_boxed_command "NODE / CHECKSUMS" curl -fsSL --retry 3 \
        "https://nodejs.org/dist/${version}/SHASUMS256.txt" \
        -o "$checksum_file"

    expected_hash="$(
        awk -v name="$archive" '$2 == name {print $1}' "$checksum_file"
    )"

    if [[ -z "$expected_hash" ]]; then
        failure "Checksum oficial nao encontrado."
        exit 1
    fi

    if command_exists sha256sum; then
        actual_hash="$(sha256sum "$temporary/$archive" | awk '{print $1}')"
    elif command_exists shasum; then
        actual_hash="$(shasum -a 256 "$temporary/$archive" | awk '{print $1}')"
    else
        failure "Ferramenta SHA-256 indisponivel."
        exit 1
    fi

    stage_progress 80
    if [[ "$expected_hash" != "$actual_hash" ]]; then
        failure "Falha na verificacao SHA-256 do Node.js."
        exit 1
    fi

    local destination="$NODE_ROOT/node-$version-$platform-$architecture"

    if [[ -e "$destination" ]]; then
        if [[ ! -L "$destination" && -x "$destination/bin/node" && -x "$destination/bin/npm" ]] &&
            "$destination/bin/node" -e 'process.exit(process.version === process.argv[1] ? 0 : 1)' "$version" >/dev/null 2>&1; then
            NODE_BIN_DIR="$destination/bin"
            export PATH="$NODE_BIN_DIR:$PATH"
            success "Node.js ja extraido e compativel foi reutilizado: $version"
            cleanup_node_temp
            stage_complete
            return
        fi

        failure "O destino Node.js existe mas nao foi validado: $destination. Nenhuma sobrescrita foi feita."
        exit 1
    fi

    local tar_command="tar"
    if ! command_exists "$tar_command" && command_exists gtar; then
        tar_command="gtar"
    fi
    "$tar_command" -xJf "$temporary/$archive" -C "$NODE_ROOT"

    NODE_BIN_DIR="$destination/bin"

    if [[ ! -x "$NODE_BIN_DIR/node" || ! -x "$NODE_BIN_DIR/npm" ]]; then
        failure "Binarios Node.js/npm nao encontrados apos extracao."
        exit 1
    fi

    export PATH="$NODE_BIN_DIR:$PATH"

    cleanup_node_temp

    success "Node.js oficial instalado: $version"
    success "Checksum SHA-256 validado."
    CHANGES=$((CHANGES + 1))
    stage_complete
}

# ============================================================================
# CONFIGURACAO NPM
# ============================================================================

configure_npm() {
    stage_panel "ETAPA 06/12 - CONFIGURACAO SEGURA DO NPM"
    stage_progress 15

    if ! command_exists node || ! command_exists npm; then
        failure "Node.js/npm indisponiveis."
        exit 1
    fi

    if [[ ! -d "$NPM_PREFIX" ]]; then
        mkdir -p "$NPM_PREFIX"
        CHANGES=$((CHANGES + 1))
    fi

    if [[ ! -d "$NPM_PREFIX" || ! -w "$NPM_PREFIX" ]]; then
        failure "Diretorio npm sem permissao de escrita."
        message "Nenhum chmod 777 ou chown recursivo sera executado."
        exit 1
    fi

    stage_progress 45
    local current_prefix
    current_prefix="$(npm config get prefix)"
    if [[ "$current_prefix" != "$NPM_PREFIX" ]]; then
        npm config set prefix "$NPM_PREFIX"
        CHANGES=$((CHANGES + 1))
    fi

    export PATH="$NPM_PREFIX/bin:$PATH"

    success "Prefixo npm: $NPM_PREFIX"
    success "PATH npm configurado para esta execucao."
    stage_complete
}

# ============================================================================
# CODEX CLI
# ============================================================================

install_codex() {
    stage_panel "ETAPA 07/12 - CODEX CLI"
    stage_progress 15

    if command_exists codex; then
        success "Codex CLI ja instalado."
        message "Versao: $(codex --version 2>&1 | head -n 1)"
        message "Nenhuma reinstalacao sera realizada."
        stage_complete
        return
    fi

    if npm list -g @openai/codex --depth=0 >/dev/null 2>&1; then
        warning "Pacote Codex consta no npm, mas comando nao foi localizado."
    fi

    stage_progress 55
    run_boxed_command "NPM / CODEX CLI" npm install -g @openai/codex@latest

    export PATH="$NPM_PREFIX/bin:$PATH"

    if ! command_exists codex; then
        failure "Codex CLI nao ficou disponivel."
        exit 1
    fi

    success "Codex CLI instalado."
    CHANGES=$((CHANGES + 1))
    stage_complete
}

# ============================================================================
# DETECCAO DE NAVEGADORES
# ============================================================================

browser_playwright_detected() {
    local browser="$1"
    local cache="$HOME_DIR/.cache/ms-playwright"

    if [[ "$OS" == "Darwin" ]]; then
        cache="$HOME_DIR/Library/Caches/ms-playwright"
    fi

    [[ -d "$cache" ]] || return 1

    case "$browser" in
        chromium)
            find "$cache" -maxdepth 1 -type d \
                \( -name 'chromium-*' -o -name 'chrome-*' \) \
                -print -quit 2>/dev/null | grep -q .
            ;;
        firefox)
            find "$cache" -maxdepth 1 -type d \
                -name 'firefox-*' \
                -print -quit 2>/dev/null | grep -q .
            ;;
        webkit)
            find "$cache" -maxdepth 1 -type d \
                -name 'webkit-*' \
                -print -quit 2>/dev/null | grep -q .
            ;;
    esac
}

# ============================================================================
# PLAYWRIGHT
# ============================================================================

install_playwright_browser() {
    local browser="$1"

    if browser_playwright_detected "$browser"; then
        success "$browser: navegador Playwright ja presente."
        message "Nenhuma reinstalacao sera realizada."
        return 0
    fi

    warning "$browser: navegador ausente."
    if run_boxed_command "PLAYWRIGHT / $browser" playwright-cli install-browser "$browser"; then
        success "$browser instalado."
        CHANGES=$((CHANGES + 1))
    else
        warning "Falha ao instalar $browser. Consulte o log para detalhes."
    fi
}

install_playwright() {
    stage_panel "ETAPA 08/12 - PLAYWRIGHT CLI"
    stage_progress 15

    if command_exists playwright-cli; then
        success "Playwright CLI ja instalado."
    else
        if npm list -g @playwright/cli --depth=0 >/dev/null 2>&1; then
            warning "Pacote Playwright consta no npm, mas comando nao esta no PATH."
        fi

        run_boxed_command "NPM / PLAYWRIGHT CLI" npm install -g @playwright/cli@latest

        export PATH="$NPM_PREFIX/bin:$PATH"

        if ! command_exists playwright-cli; then
            failure "Playwright CLI nao ficou disponivel."
            exit 1
        fi

        success "Playwright CLI instalado."
        CHANGES=$((CHANGES + 1))
    fi

    stage_progress 40
    if run_boxed_command "PLAYWRIGHT / SKILL" playwright-cli install --skills=agents --global; then
        success "Skill oficial Playwright instalada/verificada."
    else
        warning "Nao foi possivel instalar a Skill Playwright."
    fi

    stage_progress 60
    panel "DETECCAO INDIVIDUAL DE NAVEGADORES"

    stage_progress 65
    install_playwright_browser chromium
    stage_progress 75
    install_playwright_browser firefox
    stage_progress 85
    install_playwright_browser webkit
    stage_progress 95
    stage_complete
}

# ============================================================================
# CRIACAO DAS SKILLS SYSADMIN
# ============================================================================

create_skill() {
    local name="$1"
    local title="$2"
    local description="$3"

    local directory="$HOME_DIR/.agents/skills/$name"
    local file="$directory/SKILL.md"

    if [[ -L "$directory" || -L "$file" ]]; then
        warning "Caminho simbolico detectado. Skill preservada: $name"
        return
    fi

    if [[ -s "$file" ]]; then
        success "Skill existente preservada: $name"
        return
    fi

    mkdir -p "$directory"

    if [[ ! -w "$directory" ]]; then
        warning "Sem permissao para criar Skill: $name"
        return
    fi

    local temporary="$directory/.SKILL.md.$$"

    cat > "$temporary" <<EOF
---
name: $name
description: $description
---

# $title

## Objetivo

Atuar como especialista tecnico em $title.

## Procedimento obrigatorio

1. Identificar sistema operacional, versao e arquitetura.
2. Identificar distribuicao e gerenciador de pacotes.
3. Consultar documentacao oficial atualizada.
4. Inspecionar o estado existente antes de alterar.
5. Identificar dependencias e impactos.
6. Fazer backup seletivo antes de modificacoes.
7. Solicitar autorizacao para mudancas relevantes.
8. Aplicar privilegio minimo.
9. Executar a menor alteracao necessaria.
10. Validar o resultado.
11. Registrar erros e limitacoes.

## Regras de seguranca

- Nao apagar dados sem autorizacao.
- Nao substituir configuracoes existentes sem backup.
- Nao executar comandos destrutivos por suposicao.
- Nao usar chmod 777.
- Nao usar sudo npm.
- Nao executar chown recursivo indiscriminado.
- Nao desativar controles de seguranca para contornar erros.
- Nao expor senhas, tokens ou credenciais.
- Nao atualizar componentes funcionais sem autorizacao.
- Preferir procedimentos idempotentes.

## Diagnostico

- Coletar informacoes do ambiente.
- Examinar logs.
- Identificar causa raiz.
- Separar fatos de hipoteses.
- Apresentar plano de correcao.
- Validar o estado final.

## Documentacao

Priorizar documentacao oficial do fabricante, projeto ou distribuicao.
EOF

    chmod 600 "$temporary"
    mv "$temporary" "$file"

    success "Skill criada: $name"
    CHANGES=$((CHANGES + 1))
}

install_skills() {
    stage_panel "ETAPA 09/12 - SKILLS SYSADMIN E CLOUD"
    stage_progress 15

    local skills_root="$HOME_DIR/.agents/skills"

    stage_progress 25
    mkdir -p "$skills_root"

    create_skill "linux-system-administration" \
        "Administracao Linux" \
        "Linux, kernel, servicos, systemd, distribuicoes e pacotes."

    create_skill "unix-bsd-administration" \
        "Administracao Unix e BSD" \
        "FreeBSD, OpenBSD, NetBSD, DragonFly e Unix."

    create_skill "windows-server-administration" \
        "Administracao Windows Server" \
        "Windows Server, servicos, politicas e infraestrutura."

    create_skill "powershell-automation" \
        "Automacao PowerShell" \
        "PowerShell, automacao e administracao Windows."

    create_skill "network-engineering" \
        "Engenharia de Redes" \
        "DNS, DHCP, TCP IP, VLAN, roteamento e firewall."

    create_skill "security-hardening-auditing" \
        "Seguranca e Auditoria" \
        "Hardening, auditoria, vulnerabilidades e controles."

    create_skill "infrastructure-automation-iac" \
        "Infraestrutura como Codigo" \
        "Ansible, Terraform, automacao e IaC."

    create_skill "virtualization-hypervisors" \
        "Virtualizacao" \
        "Hypervisors, maquinas virtuais e provisionamento."

    create_skill "containers-kubernetes" \
        "Containers e Kubernetes" \
        "Docker, Podman, Kubernetes e orquestracao."

    create_skill "monitoring-observability" \
        "Monitoramento e Observabilidade" \
        "Metricas, logs, traces e alertas."

    create_skill "backup-disaster-recovery" \
        "Backup e Recuperacao" \
        "Backup, restauracao e recuperacao de desastres."

    create_skill "storage-filesystems" \
        "Armazenamento e Sistemas de Arquivos" \
        "Discos, RAID, ZFS, LVM e filesystems."

    create_skill "database-operations" \
        "Operacoes de Banco de Dados" \
        "Administracao, manutencao e backup de bancos."

    create_skill "devops-git-ci-cd" \
        "DevOps e CI CD" \
        "Git, pipelines, integracao e entrega continua."

    create_skill "sysadmin-troubleshooting-performance" \
        "Troubleshooting e Desempenho" \
        "Diagnostico, desempenho e analise de capacidade."

    create_skill "identity-access-management" \
        "Identidade e Controle de Acesso" \
        "IAM, usuarios, grupos, autenticacao e autorizacao."

    create_skill "certificates-pki-tls" \
        "Certificados, PKI e TLS" \
        "Certificados digitais, PKI e seguranca TLS."

    create_skill "aws-cloud-administration" \
        "Administracao AWS" \
        "AWS IAM, redes, EC2, S3, RDS, EKS, CloudWatch, custos e Well-Architected."

    create_skill "azure-cloud-administration" \
        "Administracao Azure" \
        "Azure Entra, RBAC, redes, VMs, Storage, AKS, Monitor, custos e governanca."

    create_skill "google-cloud-administration" \
        "Administracao Google Cloud" \
        "GCP IAM, VPC, Compute Engine, GKE, Cloud Storage, Cloud Logging e custos."

    create_skill "cloud-security-posture-management" \
        "Postura de Seguranca Cloud" \
        "CSPM, configuracoes cloud, IAM, guardrails, exposicao e remediacao segura."

    create_skill "secrets-management" \
        "Gestao de Segredos" \
        "Vault, secret managers cloud, rotacao, escopo, deteccao e resposta a vazamento."

    create_skill "incident-response-forensics" \
        "Resposta a Incidentes e Forense" \
        "Triagem, preservacao de evidencias, containment, erradicacao e pos-mortem."

    create_skill "patch-vulnerability-compliance" \
        "Patching, Vulnerabilidades e Conformidade" \
        "CVE, priorizacao, janelas de manutencao, baselines, auditoria e evidencias."

    create_skill "directory-services-ad-entra" \
        "Active Directory e Entra ID" \
        "AD DS, DNS integrado, GPO, Entra ID, sincronizacao, MFA e delegacao."

    create_skill "web-server-load-balancer" \
        "Servidores Web e Balanceadores" \
        "Nginx, Apache, HAProxy, TLS, reverse proxy, health checks e balanceamento."

    create_skill "service-reliability-engineering" \
        "SRE e Confiabilidade" \
        "SLI, SLO, error budgets, capacidade, toil, postmortems e resiliencia."

    create_skill "endpoint-fleet-management" \
        "Gestao de Endpoints" \
        "Inventario, MDM, EDR, baselines, atualizacoes e resposta a endpoints."

    create_skill "network-services-dns-vpn" \
        "Servicos de Rede" \
        "DNS, DHCP, VPN, proxy, NAC, segmentacao e diagnostico de conectividade."

    stage_progress 85
    success "Verificacao das Skills SysAdmin concluida."
    stage_complete
}

# ============================================================================
# PLUGINS CODEX
# ============================================================================

extract_json_object() {
    node -e '
        let input = "";
        process.stdin.on("data", chunk => input += chunk);
        process.stdin.on("end", () => {
            for (let start = 0; start < input.length; start++) {
                if (input[start] !== "{") continue;
                let depth = 0, quoted = false, escaped = false;
                for (let i = start; i < input.length; i++) {
                    const ch = input[i];
                    if (quoted) {
                        if (escaped) escaped = false;
                        else if (ch === "\\") escaped = true;
                        else if (ch === "\"") quoted = false;
                    } else if (ch === "\"") quoted = true;
                    else if (ch === "{") depth++;
                    else if (ch === "}") {
                        depth--;
                        if (depth === 0) {
                            const candidate = input.slice(start, i + 1);
                            try {
                                JSON.parse(candidate);
                                process.stdout.write(candidate);
                                return;
                            } catch (_) {
                                break;
                            }
                        }
                    }
                }
            }
            process.exitCode = 2;
        });
    '
}

codex_plugin_inventory_json() {
    local output
    output="$(run_codex_control_plane plugin list --json 2>&1)" || return 1
    printf '%s\n' "$output" | extract_json_object
}

codex_marketplace_inventory_json() {
    local output
    output="$(run_codex_control_plane plugin marketplace list --json 2>&1)" || return 1
    printf '%s\n' "$output" | extract_json_object
}

installed_plugin_summary() {
    local json
    json="$(codex_plugin_inventory_json)" || return 1
    [[ -n "$json" ]] || return 1
    node -e '
        const obj = JSON.parse(require("fs").readFileSync(0, "utf8"));
        const entries = (obj.installed || []).filter(p => p.installed === true);
        console.log(entries.length);
        for (const p of entries) {
            const id = p.pluginId || p.name || "plugin desconhecido";
            const version = p.version || "versao nao informada";
            const state = p.enabled ? "habilitado" : "desabilitado";
            console.log(`${id} | ${version} | ${state}`);
        }
    ' <<< "$json"
}

ensure_plugin_inventory() {
    if ((PLUGIN_INVENTORY_LOADED)); then
        [[ -n "$PLUGIN_INVENTORY_JSON" ]] && return 0
        return 2
    fi
    if PLUGIN_INVENTORY_JSON="$(codex_plugin_inventory_json)"; then
        PLUGIN_INVENTORY_LOADED=1
        return 0
    fi
    PLUGIN_INVENTORY_JSON=""
    PLUGIN_INVENTORY_LOADED=1
    return 2
}

ensure_marketplace_inventory() {
    if ((MARKETPLACE_INVENTORY_LOADED)); then
        [[ -n "$MARKETPLACE_INVENTORY_JSON" ]] && return 0
        return 2
    fi
    if MARKETPLACE_INVENTORY_JSON="$(codex_marketplace_inventory_json)"; then
        MARKETPLACE_INVENTORY_LOADED=1
        return 0
    fi
    MARKETPLACE_INVENTORY_JSON=""
    MARKETPLACE_INVENTORY_LOADED=1
    return 2
}

plugin_is_installed() {
    local plugin="$1"
    local marketplace="$2"

    ensure_plugin_inventory || return 2

    node -e '
        const obj = JSON.parse(require("fs").readFileSync(0, "utf8"));
        const entries = obj.installed || [];
        const name = process.argv[1];
        const marketplace = process.argv[2];
        process.exit(entries.some(p => p.installed !== false &&
            p.name === name &&
            (p.marketplaceName === marketplace || p.pluginId === name + "@" + marketplace)
        ) ? 0 : 1);
    ' "$plugin" "$marketplace" <<< "$PLUGIN_INVENTORY_JSON"
}

marketplace_is_configured() {
    local wanted="$1"
    ensure_marketplace_inventory || return 2

    node -e '
        const obj = JSON.parse(require("fs").readFileSync(0, "utf8"));
        const entries = obj.marketplaces || [];
        process.exit(entries.some(x => x.name === process.argv[1]) ? 0 : 1);
    ' "$wanted" <<< "$MARKETPLACE_INVENTORY_JSON"
}

add_marketplace() {
    local name="$1"
    shift

    if marketplace_is_configured "$name"; then
        success "Marketplace existente preservado: $name"
        return 0
    fi

    message "Adicionando marketplace: $name"
    if run_boxed_command "CODEX / MARKETPLACE $name" run_codex_control_plane plugin marketplace add "$@"; then
        success "Marketplace adicionado: $name"
        CHANGES=$((CHANGES + 1))
        return 0
    fi

    warning "Nao foi possivel adicionar o marketplace: $name"
    return 1
}

install_marketplace_plugin() {
    local plugin="$1"
    local marketplace="$2"
    local credential_profile="${3:-clean}"

    if plugin_is_installed "$plugin" "$marketplace"; then
        PLUGIN_COUNT=$((PLUGIN_COUNT + 1))
        success "Plugin existente preservado: $plugin"
        return 0
    fi

    if [[ "$credential_profile" == "google" ]]; then
        if run_boxed_command "CODEX / PLUGIN $plugin" run_codex_google_plugin plugin add "$plugin@$marketplace"; then
            CHANGES=$((CHANGES + 1))
            PLUGIN_COUNT=$((PLUGIN_COUNT + 1))
            ACTIONS_LIST+=("Plugin instalado: $plugin@$marketplace")
        else
            warning "Plugin $plugin nao instalado; verifique a autenticacao e a saida acima."
        fi
    elif run_boxed_command "CODEX / PLUGIN $plugin" run_codex_control_plane plugin add "$plugin@$marketplace"; then
        CHANGES=$((CHANGES + 1))
        PLUGIN_COUNT=$((PLUGIN_COUNT + 1))
        ACTIONS_LIST+=("Plugin instalado: $plugin@$marketplace")
    else
        warning "Plugin $plugin nao instalado; verifique a autenticacao e a saida acima."
    fi
}

write_plugin_security_guide() {
    local destination="$BACKUP_DIR/PERMISSOES-PLUGINS.txt"

    cat > "$destination" <<'EOF'
PERMISSOES E CREDENCIAIS DOS PLUGINS

O instalador nao grava chaves, tokens, senhas ou sessoes neste backup, no
script ou no perfil do shell. A autenticacao de cada fornecedor continua sob
controle do Codex e do respectivo CLI. Revise as permissoes da conta antes de
conectar ou executar operacoes de escrita.

AWS Core: usa permissoes AWS disponiveis para o usuario/role local. Restrinja
IAM ao menor escopo necessario. O plugin pode apoiar operacoes de infraestrutura.

Azure: usa Azure MCP e Azure CLI; o acesso efetivo depende da conta selecionada
por az login e dos papeis RBAC dessa conta. Este instalador nao executa az login.

Google Cloud Developer: requer DEVELOPERKNOWLEDGE_API_KEY para o servidor de
documentacao. A chave nao deve ser escrita em .bashrc, .zshrc, .npmrc ou logs.
O plugin Cloud Operator fica fora da instalacao automatica por estar em preview
privado e exigir autorizacao organizacional.

Grafana Observability: pode ler dados Grafana autorizados e gravar somente
arquivos locais de evidencia do proprio plugin; nao deve alterar dashboards,
datasources ou servicos. Verifique o manifesto atual antes de atualizar.

GitHub: pode acessar repositorios e operacoes de desenvolvimento autorizadas.
Use uma conta/organizacao adequada e restrinja repositorios quando possivel.

Cloudflare: pode acessar configuracoes da conta, zonas e servicos. Prefira um
token limitado a zonas e operacoes necessarias; nunca use a Global API Key.

Datadog e Sentry: podem ler telemetria e, conforme as ferramentas conectadas,
iniciar operacoes de remediacao. Prefira papeis somente leitura para diagnostico.

Atlassian e Slack: podem acessar conteudo corporativo e comunicacao de incidentes.
Instale apenas quando as contas e os escopos forem os pretendidos.

CrowdStrike: pode acessar telemetria e operacoes de seguranca de endpoints. Use
permissoes dedicadas e limitadas; nao conceda controle global sem necessidade.
Plugins podem usar OAuth. `codex plugin add` pode abrir um fluxo gerido pelo
Codex, mas o script nao executa comandos como az login ou aws configure, nem
le ou grava os valores digitados durante uma autenticacao.

Codex Security: os resultados Daybreak dependem do acesso da conta/workspace.
O instalador nao habilita Daybreak nem contorna controles de acesso.

Plugins e seus manifestos mudam com o tempo. Revise a origem, autenticacao,
capabilities e instrucoes antes de confiar em uma nova versao.
EOF
    chmod 600 "$destination"
    message "Guia de permissoes e credenciais: $destination"
}

install_plugins() {
    stage_panel "ETAPA 10/12 - PLUGINS SYSADMIN E CLOUD"
    stage_progress 15

    if ! command_exists codex; then
        message "Codex CLI nao localizado; repetindo a instalacao antes dos plugins."
        install_codex
        stage_panel "ETAPA 10/12 - PLUGINS SYSADMIN E CLOUD"
        stage_progress 25
    fi
    if ! command_exists codex; then
        failure "Codex CLI continua indisponivel apos a tentativa de instalacao; nao e possivel instalar os plugins planejados."
        return 1
    fi

    stage_progress 30
    write_plugin_security_guide

    message "Consultando o inventario de plugins instalados; esta verificacao pode levar ate 2 minutos."
    if ! ensure_plugin_inventory; then
        warning "Inventario de plugins indisponivel; todas as instalacoes planejadas serao tentadas."
    fi
    stage_progress 35
    if ! ensure_marketplace_inventory; then
        warning "Inventario de marketplaces indisponivel; os registros necessarios serao tentados."
    fi
    stage_progress 40

    add_marketplace "openai-curated" openai/plugins || true
    stage_progress 45
    add_marketplace "agent-toolkit-for-aws" aws/agent-toolkit-for-aws --ref main --sparse .agents/plugins --sparse plugins/aws-core || true
    stage_progress 48
    add_marketplace "community-plugins" openai/community-plugins --ref main --sparse .agents/plugins --sparse plugins/grafana-observability || true
    stage_progress 51
    add_marketplace "azure-skills" microsoft/azure-skills || true
    stage_progress 54
    add_marketplace "google-plugins" google/skills --ref main --sparse .agents/plugins --sparse plugins/cloud/google-cloud-developer || true
    stage_progress 58

    install_marketplace_plugin "github" "openai-curated"
    stage_progress 60
    install_marketplace_plugin "cloudflare" "openai-curated"
    stage_progress 62
    install_marketplace_plugin "datadog" "openai-curated"
    stage_progress 64
    install_marketplace_plugin "sentry" "openai-curated"
    stage_progress 66
    install_marketplace_plugin "codex-security" "openai-curated"
    stage_progress 68
    install_marketplace_plugin "atlassian-rovo" "openai-curated"
    stage_progress 70
    install_marketplace_plugin "slack" "openai-curated"
    stage_progress 72
    install_marketplace_plugin "crowdstrike-falcon-foundry" "openai-curated"
    stage_progress 74
    install_marketplace_plugin "crowdstrike-falcon-fusion" "openai-curated"
    stage_progress 76

    install_marketplace_plugin "aws-core" "agent-toolkit-for-aws"
    stage_progress 79
    install_marketplace_plugin "grafana-observability" "community-plugins"
    stage_progress 82
    install_marketplace_plugin "azure" "azure-skills"
    stage_progress 85

    if [[ -n "${DEVELOPERKNOWLEDGE_API_KEY:-}" ]]; then
        message "Chave Google detectada sem exibicao; instalando Google Cloud Developer."
    else
        message "Instalando Google Cloud Developer; configure DEVELOPERKNOWLEDGE_API_KEY para usar o MCP de documentacao."
    fi
    install_marketplace_plugin "google-cloud-developer" "google-plugins" "google"
    stage_progress 90

    if command_exists gcloud; then
        message "gcloud detectado; instalando Google SRE."
    else
        message "Instalando Google SRE; gcloud e credenciais precisam estar configurados para usar o plugin."
    fi
    install_marketplace_plugin "sre" "google-plugins"
    stage_progress 95
    stage_complete
}

# ============================================================================
# CONFIGURACAO DO PATH
# ============================================================================

configure_path() {
    stage_panel "ETAPA 11/12 - PATH DO USUARIO"
    stage_progress 15

    local profile=""
    local path_line

    case "${SHELL:-}" in
        */bash)
            profile="$HOME_DIR/.bashrc"
            ;;
        */zsh)
            profile="$HOME_DIR/.zshrc"
            ;;
        *)
            profile="$HOME_DIR/.profile"
            ;;
    esac

    path_line='export PATH="$HOME/.local/bin:$PATH"'

    if [[ -n "$NODE_BIN_DIR" ]]; then
        path_line="export PATH=\"$NODE_BIN_DIR:\$HOME/.local/bin:\$PATH\""
    fi

    stage_progress 40
    if [[ -L "$profile" ]]; then
        warning "Perfil simbolico preservado: $profile"
        stage_complete
        return
    fi

    if [[ ! -e "$profile" ]]; then
        touch "$profile"
    fi

    stage_progress 65
    if ! grep -Fq "$path_line" "$profile"; then
        printf '\n# PATH Codex SysAdmin Setup\n%s\n' "$path_line" >> "$profile"
        success "PATH registrado em $profile"
        CHANGES=$((CHANGES + 1))
    else
        success "PATH ja configurado."
    fi

    export PATH="$NPM_PREFIX/bin:$PATH"

    if [[ -n "$NODE_BIN_DIR" ]]; then
        export PATH="$NODE_BIN_DIR:$PATH"
    fi
    stage_complete
}

# ============================================================================
# VALIDACAO
# ============================================================================

validate_environment() {
    stage_panel "ETAPA 12/12 - VALIDACAO"
    stage_progress 15

    local tools=(
        node
        npm
        curl
        git
        codex
        playwright-cli
    )

    local tool

    for tool in "${tools[@]}"; do
        if command_exists "$tool"; then
            success "$tool: disponivel."
        else
            warning "$tool: indisponivel."
        fi
    done

    stage_progress 55
    if command_exists node; then
        message "Node.js: $(node --version)"
    fi

    if command_exists npm; then
        message "npm: $(npm --version)"
    fi

    if command_exists codex; then
        message "Codex: $(codex --version 2>&1 | head -n 1)"
    fi

    if command_exists playwright-cli; then
        message "Playwright: $(playwright-cli --version 2>&1 | head -n 1)"
    fi

    SKILL_COUNT="$(
        find "$HOME_DIR/.agents/skills" \
            -mindepth 2 -maxdepth 2 -type f \
            -name SKILL.md 2>/dev/null |
            wc -l | tr -d ' '
    )"

    message "Skills encontradas: $SKILL_COUNT"

    stage_progress 80
    message "Plugins confirmados na etapa de instalacao: $PLUGIN_COUNT"
    stage_complete
}

# ============================================================================
# RELATORIO
# ============================================================================

init_report_workspace() {
    local desktop=""
    local candidate
    local suffix=1

    if command_exists xdg-user-dir; then
        desktop="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
    fi

    if [[ -z "$desktop" || "$desktop" != /* ]]; then
        for candidate in "$HOME_DIR/Desktop" "$HOME_DIR/Área de trabalho" \
            "$HOME_DIR/Área_de_Trabalho" "$HOME_DIR/Schreibtisch"; do
            if [[ -d "$candidate" ]]; then
                desktop="$candidate"
                break
            fi
        done
    fi
    [[ -n "$desktop" ]] || desktop="$HOME_DIR/Desktop"

    REPORT_ROOT="$desktop/CODEX-SYS"
    if [[ -L "$REPORT_ROOT" ]]; then
        failure "A pasta de relatórios e um link simbolico: $REPORT_ROOT"
        exit 1
    fi
    if [[ ! -d "$REPORT_ROOT" ]]; then
        mkdir -m 700 -p "$REPORT_ROOT"
    fi

    REPORT_DIR="$REPORT_ROOT/$REPORT_TIMESTAMP"
    while [[ -e "$REPORT_DIR" ]]; do
        REPORT_DIR="$REPORT_ROOT/${REPORT_TIMESTAMP}_$suffix"
        suffix=$((suffix + 1))
    done
    mkdir -m 700 "$REPORT_DIR"
    chmod 700 "$REPORT_DIR"

    REPORT_FILE="$REPORT_DIR/relatorio.txt"
    printf 'Relatorios desta execucao: %s\n' "$REPORT_DIR"
}

json_string() {
    local value="$1"
    value=${value//\\/\\\\}
    value=${value//\"/\\\"}
    value=${value//$'\r'/\\r}
    value=${value//$'\n'/\\n}
    value=${value//$'\t'/\\t}
    printf '"%s"' "$value"
}

csv_field() {
    local value="$1"
    value=${value//\"/\"\"}
    printf '"%s"' "$value"
}

html_escape() {
    local value="$1"
    value=${value//&/\&amp;}
    value=${value//</\&lt;}
    value=${value//>/\&gt;}
    value=${value//\"/\&quot;}
    value=${value//\'/\&#39;}
    printf '%s' "$value"
}

version_or_missing() {
    local tool="$1"
    if command_exists "$tool"; then
        "$tool" --version 2>&1 | head -n 1 || true
    else
        printf 'indisponivel'
    fi
}

report_status() {
    if ((ERRORS > 0)); then
        printf 'com_erros'
    elif ((WARNINGS > 0)); then
        printf 'com_avisos'
    else
        printf 'sucesso'
    fi
}

write_json_report() {
    local index
    {
        printf '{\n'
        printf '  "programa": "CODEX-SYSADM",\n'
        printf '  "versao": %s,\n' "$(json_string "$VERSION")"
        printf '  "execucao": %s,\n' "$(json_string "$REPORT_TIMESTAMP")"
        printf '  "status": %s,\n' "$(json_string "$(report_status)")"
        printf '  "sistema": {"os": %s, "distribuicao": %s, "versao": %s, "kernel": %s, "arquitetura": %s},\n' \
            "$(json_string "$OS")" "$(json_string "$DISTRO")" "$(json_string "$DISTRO_VERSION")" \
            "$(json_string "$KERNEL")" "$(json_string "$ARCH")"
        printf '  "resultado": {"alteracoes": %s, "skills_encontradas": %s, "plugins_confirmados": %s, "avisos": %s, "erros": %s},\n' "$CHANGES" "$SKILL_COUNT" "$PLUGIN_COUNT" "$WARNINGS" "$ERRORS"
        printf '  "versoes": {"node": %s, "npm": %s, "codex": %s, "playwright_cli": %s},\n' \
            "$(json_string "$(version_or_missing node)")" "$(json_string "$(version_or_missing npm)")" \
            "$(json_string "$(version_or_missing codex)")" "$(json_string "$(version_or_missing playwright-cli)")"
        printf '  "caminhos": {"relatorios": %s, "backup_seletivo": %s, "manifesto": %s, "guia_recuperacao": %s, "guia_permissoes": %s, "log": %s},\n' \
            "$(json_string "$REPORT_DIR")" "$(json_string "$BACKUP_DIR")" "$(json_string "${BACKUP_MANIFEST:-}")" \
            "$(json_string "$BACKUP_DIR/COMO-RESTAURAR.txt")" "$(json_string "$BACKUP_DIR/PERMISSOES-PLUGINS.txt")" \
            "$(json_string "$LOG_FILE")"
        printf '  "acoes_concluidas": ['
        for index in "${!ACTIONS_LIST[@]}"; do
            ((index > 0)) && printf ', '
            json_string "${ACTIONS_LIST[$index]}"
        done
        printf '],\n'
        printf '  "avisos_detalhados": ['
        for index in "${!WARNINGS_LIST[@]}"; do
            ((index > 0)) && printf ', '
            json_string "${WARNINGS_LIST[$index]}"
        done
        printf '],\n  "erros_detalhados": ['
        for index in "${!ERRORS_LIST[@]}"; do
            ((index > 0)) && printf ', '
            json_string "${ERRORS_LIST[$index]}"
        done
        printf ']\n}\n'
    } > "$REPORT_DIR/relatorio.json"
}

write_csv_report() {
    local index
    {
        printf 'categoria,campo,valor\n'
        for field in programa versao execucao status; do
            case "$field" in
                programa) value="CODEX-SYSADM" ;;
                versao) value="$VERSION" ;;
                execucao) value="$REPORT_TIMESTAMP" ;;
                status) value="$(report_status)" ;;
            esac
            printf 'geral,%s,' "$field"; csv_field "$value"; printf '\n'
        done
        for field in os distribuicao versao_distribuicao kernel arquitetura; do
            case "$field" in
                os) value="$OS" ;;
                distribuicao) value="$DISTRO" ;;
                versao_distribuicao) value="$DISTRO_VERSION" ;;
                kernel) value="$KERNEL" ;;
                arquitetura) value="$ARCH" ;;
            esac
            printf 'sistema,%s,' "$field"; csv_field "$value"; printf '\n'
        done
        printf 'resultado,alteracoes,%s\nresultado,skills_encontradas,%s\nresultado,plugins_confirmados,%s\nresultado,avisos,%s\nresultado,erros,%s\n' "$CHANGES" "$SKILL_COUNT" "$PLUGIN_COUNT" "$WARNINGS" "$ERRORS"
        for field in node npm codex playwright_cli; do
            case "$field" in
                node) value="$(version_or_missing node)" ;;
                npm) value="$(version_or_missing npm)" ;;
                codex) value="$(version_or_missing codex)" ;;
                playwright_cli) value="$(version_or_missing playwright-cli)" ;;
            esac
            printf 'versao,%s,' "$field"; csv_field "$value"; printf '\n'
        done
        for field in relatorios backup_seletivo manifesto guia_recuperacao guia_permissoes log; do
            case "$field" in
                relatorios) value="$REPORT_DIR" ;;
                backup_seletivo) value="$BACKUP_DIR" ;;
                manifesto) value="${BACKUP_MANIFEST:-}" ;;
                guia_recuperacao) value="$BACKUP_DIR/COMO-RESTAURAR.txt" ;;
                guia_permissoes) value="$BACKUP_DIR/PERMISSOES-PLUGINS.txt" ;;
                log) value="$LOG_FILE" ;;
            esac
            printf 'caminho,%s,' "$field"; csv_field "$value"; printf '\n'
        done
        for index in "${!WARNINGS_LIST[@]}"; do
            printf 'aviso,%s,' "$((index + 1))"; csv_field "${WARNINGS_LIST[$index]}"; printf '\n'
        done
        for index in "${!ERRORS_LIST[@]}"; do
            printf 'erro,%s,' "$((index + 1))"; csv_field "${ERRORS_LIST[$index]}"; printf '\n'
        done
        for index in "${!ACTIONS_LIST[@]}"; do
            printf 'acao_concluida,%s,' "$((index + 1))"; csv_field "${ACTIONS_LIST[$index]}"; printf '\n'
        done
    } > "$REPORT_DIR/relatorio.csv"
}

write_txt_report() {
    local index
    {
        printf 'RELATORIO CODEX-SYSADM\nVersao: %s\nExecucao: %s\nStatus: %s\n\n' "$VERSION" "$REPORT_TIMESTAMP" "$(report_status)"
        printf 'SISTEMA\nOS: %s\nDistribuicao: %s (%s)\nKernel: %s\nArquitetura: %s\n\n' "$OS" "$DISTRO" "$DISTRO_VERSION" "$KERNEL" "$ARCH"
        printf 'RESULTADO\nAlteracoes: %s\nSkills encontradas: %s\nPlugins confirmados: %s\nAvisos: %s\nErros: %s\n\n' "$CHANGES" "$SKILL_COUNT" "$PLUGIN_COUNT" "$WARNINGS" "$ERRORS"
        printf 'VERSOES\nNode.js: %s\nnpm: %s\nCodex CLI: %s\nPlaywright CLI: %s\n\n' \
            "$(version_or_missing node)" "$(version_or_missing npm)" "$(version_or_missing codex)" "$(version_or_missing playwright-cli)"
        printf 'BACKUP E ARQUIVOS\nBackup seletivo: %s\nManifesto: %s\nGuia de recuperacao: %s/COMO-RESTAURAR.txt\nGuia de permissoes: %s/PERMISSOES-PLUGINS.txt\nLog: %s\nRelatorios: %s\n\n' \
            "$BACKUP_DIR" "${BACKUP_MANIFEST:-nao criado}" "$BACKUP_DIR" "$BACKUP_DIR" "$LOG_FILE" "$REPORT_DIR"
        printf 'ACOES CONCLUIDAS (%s)\n' "${#ACTIONS_LIST[@]}"
        if ((${#ACTIONS_LIST[@]} == 0)); then printf 'Nenhuma acao confirmada.\n'; else for index in "${!ACTIONS_LIST[@]}"; do printf '%s. %s\n' "$((index + 1))" "${ACTIONS_LIST[$index]}"; done; fi
        printf '\n'
        printf 'AVISOS DETALHADOS\n'
        if ((${#WARNINGS_LIST[@]} == 0)); then printf 'Nenhum.\n'; else for index in "${!WARNINGS_LIST[@]}"; do printf '%s. %s\n' "$((index + 1))" "${WARNINGS_LIST[$index]}"; done; fi
        printf '\nERROS DETALHADOS\n'
        if ((${#ERRORS_LIST[@]} == 0)); then printf 'Nenhum.\n'; else for index in "${!ERRORS_LIST[@]}"; do printf '%s. %s\n' "$((index + 1))" "${ERRORS_LIST[$index]}"; done; fi
    } > "$REPORT_DIR/relatorio.txt"
}

html_detail_row() {
    local field="$1"
    local value="$2"
    printf '<tr><th scope="row">%s</th><td>%s</td></tr>\n' "$(html_escape "$field")" "$(html_escape "$value")"
}

write_html_report() {
    local index value
    {
        cat <<'HTML_HEAD'
<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Relatorio CODEX-SYSADM</title>
<style>
:root{color-scheme:dark;font-family:system-ui,-apple-system,"Segoe UI",sans-serif;background:#081522;color:#f4f8fc}body{margin:0;background:radial-gradient(ellipse at top,#123b55 0,#081522 58%);line-height:1.55}main{max-width:1000px;margin:2rem auto;padding:0 1.2rem}header,section,footer{background:#10283a;border:2px solid #26d9e8;border-radius:12px;padding:1.2rem;margin:1rem 0;box-shadow:0 0 18px #00bcd455}header{text-align:center;padding:2rem 1rem;border-color:#23e0c2}h1{display:inline-block;font-size:clamp(2.2rem,7vw,4rem);margin:.1rem 0;padding:.2em .5em;color:#071522;background:linear-gradient(100deg,#39f5c5,#48c9ff);border-radius:12px;letter-spacing:.06em;box-shadow:0 0 24px #39f5c588}h2{margin-top:0;color:#65f1de;border-bottom:1px solid #267d8a;padding-bottom:.5rem}.details{width:100%;border-collapse:collapse;table-layout:fixed}.details th,.details td{padding:.55rem .7rem;text-align:left;vertical-align:top;border-bottom:1px solid #28546a;overflow-wrap:anywhere;word-break:normal}.details th{width:27%;color:#70e8ff;border-right:2px solid #26d9e8}.details td{color:#f7fbff}.details tr:last-child th,.details tr:last-child td{border-bottom:0}.list-table th{width:5rem}.ok{color:#74f5a2}.warn{color:#ffd166}.err{color:#ff7b89}.report-menu{display:flex;justify-content:center;gap:.8rem;flex-wrap:wrap}.report-menu a{color:#071522;background:linear-gradient(120deg,#39f5c5,#48c9ff);border:1px solid #b7fff4;border-radius:8px;padding:.6rem 1rem;font-weight:800;text-decoration:none;box-shadow:0 0 12px #26d9e855}.muted{color:#c7dbe8}footer{text-align:center}@media(max-width:600px){.details th{width:36%;padding:.5rem .35rem}.details td{padding:.5rem .45rem}main{padding:0 .55rem}}
</style></head><body><main>
HTML_HEAD
        printf '<header><h1>CODEX-SYSADM</h1><p>Relatório completo da execução do instalador</p><p class="muted">Autoria não informada · Licença não especificada · Preparação de ambiente Codex para atividades de SysAdmin</p></header>\n'
        printf '<section><h2>Resumo da execução</h2><table class="details">\n'
        html_detail_row "Versão" "$VERSION"
        html_detail_row "Data e hora" "$REPORT_TIMESTAMP"
        html_detail_row "Resultado" "$(report_status)"
        html_detail_row "Alterações" "$CHANGES"
        html_detail_row "Ações confirmadas" "${#ACTIONS_LIST[@]}"
        html_detail_row "Skills encontradas" "$SKILL_COUNT"
        html_detail_row "Plugins confirmados" "$PLUGIN_COUNT"
        html_detail_row "Avisos" "$WARNINGS"
        html_detail_row "Erros" "$ERRORS"
        printf '</table></section>\n'
        printf '<section><h2>Ambiente</h2><table class="details">\n'
        html_detail_row "Sistema operacional" "$OS"
        html_detail_row "Distribuição" "$DISTRO"
        html_detail_row "Versão da distribuição" "$DISTRO_VERSION"
        html_detail_row "Kernel" "$KERNEL"
        html_detail_row "Arquitetura" "$ARCH"
        html_detail_row "Usuário" "$(id -un)"
        html_detail_row "Shell" "${SHELL:-desconhecido}"
        html_detail_row "HOME" "$HOME_DIR"
        html_detail_row "Gerenciador de pacotes" "${PACKAGE_MANAGER:-nao identificado}"
        printf '</table></section>\n'
        printf '<section><h2>Ferramentas</h2><table class="details">\n'
        html_detail_row "Node.js" "$(version_or_missing node)"
        html_detail_row "npm" "$(version_or_missing npm)"
        html_detail_row "Codex CLI" "$(version_or_missing codex)"
        html_detail_row "Playwright CLI" "$(version_or_missing playwright-cli)"
        printf '</table></section>\n'
        printf '<section><h2>Backup e arquivos</h2><table class="details">\n'
        html_detail_row "Backup seletivo" "$BACKUP_DIR"
        html_detail_row "Manifesto" "${BACKUP_MANIFEST:-nao criado}"
        html_detail_row "Guia de recuperação" "$BACKUP_DIR/COMO-RESTAURAR.txt"
        html_detail_row "Guia de permissões" "$BACKUP_DIR/PERMISSOES-PLUGINS.txt"
        html_detail_row "Log completo" "${LOG_FILE:-nao criado}"
        html_detail_row "Pasta dos relatórios" "$REPORT_DIR"
        printf '</table></section>\n'
        printf '<section><h2>Ações concluídas (%s)</h2>' "${#ACTIONS_LIST[@]}"
        if ((${#ACTIONS_LIST[@]} == 0)); then printf '<p>Nenhuma ação confirmada.</p>'; else printf '<table class="details list-table">'; for index in "${!ACTIONS_LIST[@]}"; do value="$(html_escape "${ACTIONS_LIST[$index]}")"; printf '<tr><th scope="row">%s</th><td>%s</td></tr>' "$((index + 1))" "$value"; done; printf '</table>'; fi
        printf '</section><section><h2>Avisos (%s)</h2>' "$WARNINGS"
        if ((${#WARNINGS_LIST[@]} == 0)); then printf '<p class="ok">Nenhum aviso.</p>'; else printf '<table class="details list-table">'; for index in "${!WARNINGS_LIST[@]}"; do value="$(html_escape "${WARNINGS_LIST[$index]}")"; printf '<tr><th scope="row">%s</th><td class="warn">%s</td></tr>' "$((index + 1))" "$value"; done; printf '</table>'; fi
        printf '</section><section><h2>Erros (%s)</h2>' "$ERRORS"
        if ((${#ERRORS_LIST[@]} == 0)); then printf '<p class="ok">Nenhum erro.</p>'; else printf '<table class="details list-table">'; for index in "${!ERRORS_LIST[@]}"; do value="$(html_escape "${ERRORS_LIST[$index]}")"; printf '<tr><th scope="row">%s</th><td class="err">%s</td></tr>' "$((index + 1))" "$value"; done; printf '</table>'; fi
        printf '</section><footer><p>CODEX-SYSADM prepara ferramentas e configurações para atividades de SysAdmin. O backup indicado é seletivo; consulte o guia de recuperação antes de restaurar arquivos.</p><p>Após uma execução sem erros, escolha <strong>5 · CODEX</strong> no menu final do terminal para abrir a interface.</p><nav class="report-menu"><a href="relatorio.json" target="_blank" rel="noopener">JSON</a><a href="relatorio.csv" target="_blank" rel="noopener">CSV</a><a href="relatorio.html" target="_blank" rel="noopener">HTML</a><a href="relatorio.txt" target="_blank" rel="noopener">TXT</a></nav></footer></main></body></html>\n'
    } > "$REPORT_DIR/relatorio.html"
}

generate_reports() {
    write_json_report
    write_csv_report
    write_txt_report
    write_html_report
    chmod 600 "$REPORT_DIR/relatorio.json" "$REPORT_DIR/relatorio.csv" "$REPORT_DIR/relatorio.txt" "$REPORT_DIR/relatorio.html"
}

open_report_file() {
    local kind="$1"
    local file="$REPORT_DIR/relatorio.$kind"
    local browser

    [[ -f "$file" ]] || { box_output "ABRIR" "Relatorio ainda nao existe: $file"; return 1; }
    if [[ "$kind" == html ]]; then
        for browser in firefox chromium chromium-browser google-chrome google-chrome-stable brave-browser; do
            if command_exists "$browser"; then
                ("$browser" --new-tab "$file" >/dev/null 2>&1 </dev/null &)
                box_output "ABRIR" "HTML aberto no navegador $browser."
                return 0
            fi
        done
        if [[ "$OS" == Darwin ]] && command_exists open; then
            for browser in Safari "Google Chrome" Firefox; do
                if [[ -d "/Applications/$browser.app" || -d "$HOME_DIR/Applications/$browser.app" ]]; then
                    open -a "$browser" "$file" >/dev/null 2>&1
                    box_output "ABRIR" "HTML aberto no navegador $browser."
                    return 0
                fi
            done
        fi
        box_output "ABRIR" "Nenhum navegador compativel foi encontrado. Arquivo: $file"
        return 1
    fi

    if [[ "$OS" == Darwin ]] && command_exists open; then
        if open "$file" >/dev/null 2>&1; then :; else box_output "ABRIR" "Falha ao abrir o arquivo: $file"; return 1; fi
    elif command_exists gio; then
        if gio open "$file" >/dev/null 2>&1; then :; else box_output "ABRIR" "Falha ao abrir o arquivo: $file"; return 1; fi
    elif command_exists xdg-open; then
        if xdg-open "$file" >/dev/null 2>&1; then :; else box_output "ABRIR" "Falha ao abrir o arquivo: $file"; return 1; fi
    elif command_exists open; then
        if open "$file" >/dev/null 2>&1; then :; else box_output "ABRIR" "Falha ao abrir o arquivo: $file"; return 1; fi
    else
        box_output "ABRIR" "Nenhum abridor grafico compativel foi encontrado. Arquivo: $file"
        return 1
    fi
    box_output "ABRIR" "Relatorio .$kind enviado ao aplicativo padrao."
}

open_reports_menu() {
    local choice
    box_output "RELATORIOS" "Arquivos desta execucao: $REPORT_DIR"
    if ((ERRORS == 0)) && command_exists codex; then
        box_output "ABRIR" "1 JSON | 2 CSV | 3 HTML | 4 TXT | 5 CODEX | 0 Sair"
    else
        box_output "ABRIR" "1 JSON | 2 CSV | 3 HTML | 4 TXT | 0 Sair"
    fi
    [[ -t 0 ]] || return 0
    while true; do
        printf 'ABRIR: '
        if ! IFS= read -r choice; then break; fi
        case "$choice" in
            1|json|JSON) open_report_file json || true ;;
            2|csv|CSV) open_report_file csv || true ;;
            3|html|HTML) open_report_file html || true ;;
            4|txt|TXT) open_report_file txt || true ;;
            5|codex|CODEX)
                if ((ERRORS == 0)) && command_exists codex; then
                    box_output "CODEX" "Abrindo a interface interativa do Codex neste terminal."
                    if [[ -r /dev/tty && -w /dev/tty ]]; then
                        codex </dev/tty >/dev/tty 2>&1 || box_output "CODEX" "A interface do Codex foi encerrada com codigo diferente de zero."
                    else
                        box_output "CODEX" "Terminal interativo indisponivel; execute codex manualmente."
                    fi
                else
                    box_output "CODEX" "A opcao fica disponivel quando a instalacao termina sem erros e o Codex esta instalado."
                fi
                ;;
            0|sair|Sair) break ;;
            *) box_output "MENU" "Escolha 1, 2, 3, 4, 5 ou 0." ;;
        esac
    done
}

show_native_final_popup() {
    local popup_text="$1"

    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command_exists zenity; then
        if printf '%s\n' "$popup_text" | zenity --text-info \
            --title="CODEX-SYSADM | Informações finais" \
            --width=960 --height=760 >/dev/null 2>&1; then
            return 0
        fi
    fi
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command_exists yad; then
        if printf '%s\n' "$popup_text" | yad --text-info \
            --title="CODEX-SYSADM | Informações finais" \
            --width=960 --height=760 --button="Fechar:0" \
            --fontname="Monospace 10" >/dev/null 2>&1; then
            return 0
        fi
    fi
    if [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command_exists kdialog; then
        if kdialog --title "CODEX-SYSADM | Informações finais" \
            --msgbox "$popup_text" >/dev/null 2>&1; then
            return 0
        fi
    fi
    return 1
}

show_final_information() {
    local popup_text
    local dialog_text
    local index
    local status_text

    if [[ ! -t 0 || ! -r /dev/tty || ! -w /dev/tty ]]; then
        [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] || return 0
    fi

    status_text="$(report_status)"
    popup_text="CODEX-SYSADM | PAINEL OPERACIONAL FINAL"$'\n'
    popup_text+="Resultado: $status_text | Versao: $VERSION | Execucao: $REPORT_TIMESTAMP"$'\n'
    popup_text+="Alteracoes: $CHANGES | Acoes confirmadas: ${#ACTIONS_LIST[@]} | Skills: $SKILL_COUNT | Plugins: $PLUGIN_COUNT"$'\n'
    popup_text+="Avisos: $WARNINGS | Erros: $ERRORS"$'\n\n'

    popup_text+="AMBIENTE"$'\n'
    popup_text+="$(uname -s) | $DISTRO $DISTRO_VERSION | $ARCH | Kernel $KERNEL"$'\n'
    popup_text+="Usuario: $(id -un) | HOME: $HOME_DIR | Shell: ${SHELL:-desconhecido}"$'\n\n'

    popup_text+="FERRAMENTAS"$'\n'
    popup_text+="Node.js $(version_or_missing node) | npm $(version_or_missing npm)"$'\n'
    popup_text+="Codex CLI $(version_or_missing codex) | Playwright CLI $(version_or_missing playwright-cli)"$'\n\n'

    popup_text+="O QUE FOI FEITO"$'\n'
    if ((${#ACTIONS_LIST[@]} == 0)); then
        popup_text+="Nenhuma acao foi confirmada."$'\n'
    else
        for index in "${!ACTIONS_LIST[@]}"; do
            popup_text+="• ${ACTIONS_LIST[$index]}"$'\n'
        done
    fi
    popup_text+=$'\n'

    popup_text+="RELATORIOS DESTA EXECUCAO"$'\n'
    popup_text+="Pasta: $REPORT_DIR"$'\n'
    popup_text+="JSON: $REPORT_DIR/relatorio.json"$'\n'
    popup_text+="CSV: $REPORT_DIR/relatorio.csv"$'\n'
    popup_text+="HTML: $REPORT_DIR/relatorio.html"$'\n'
    popup_text+="TXT: $REPORT_DIR/relatorio.txt"$'\n'
    popup_text+="Menu: 1 JSON | 2 CSV | 3 HTML | 4 TXT"$'\n'
    popup_text+="Os arquivos abrem pelos aplicativos associados no sistema."$'\n\n'

    popup_text+="BACKUP E RECUPERACAO"$'\n'
    popup_text+="Backup: $BACKUP_DIR"$'\n'
    popup_text+="Guia: $BACKUP_DIR/COMO-RESTAURAR.txt"$'\n'
    popup_text+="Log completo: ${LOG_FILE:-nao criado}"$'\n\n'

    popup_text+="AVISOS"$'\n'
    if ((${#WARNINGS_LIST[@]} == 0)); then
        popup_text+="Nenhum aviso registrado."$'\n'
    else
        for index in "${!WARNINGS_LIST[@]}"; do popup_text+="• ${WARNINGS_LIST[$index]}"$'\n'; done
    fi
    popup_text+=$'\n'
    popup_text+="ERROS"$'\n'
    if ((${#ERRORS_LIST[@]} == 0)); then
        popup_text+="Nenhum erro registrado."$'\n'
    else
        for index in "${!ERRORS_LIST[@]}"; do popup_text+="• ${ERRORS_LIST[$index]}"$'\n'; done
    fi
    popup_text+=$'\n'

    if ((ERRORS == 0)) && command_exists codex; then
        popup_text+="5  CODEX - inicia a interface interativa neste terminal."$'\n'
    else
        popup_text+="CODEX - opcao indisponivel: exige instalacao sem erros e comando codex disponivel."$'\n'
    fi
    popup_text+=$'\n'
    popup_text+="Use as setas para percorrer o conteudo quando necessario. Feche pelo botao OK (Enter); o menu ABRIR sera mostrado em seguida."

    if show_native_final_popup "$popup_text"; then
        return 0
    fi

    [[ -t 0 && -r /dev/tty && -w /dev/tty ]] || return 0

    if command_exists dialog; then
        dialog_text="$(printf '%s\n' "$popup_text" | sed \
            -e 's/^CODEX-SYSADM | PAINEL OPERACIONAL FINAL$/\\Zb\\Z6&\\Zn/' \
            -e 's/^AMBIENTE$/\\Zb\\Z6&\\Zn/' \
            -e 's/^FERRAMENTAS$/\\Zb\\Z6&\\Zn/' \
            -e 's/^O QUE FOI FEITO$/\\Zb\\Z2&\\Zn/' \
            -e 's/^RELATORIOS DESTA EXECUCAO$/\\Zb\\Z6&\\Zn/' \
            -e 's/^BACKUP E RECUPERACAO$/\\Zb\\Z6&\\Zn/' \
            -e 's/^AVISOS$/\\Zb\\Z3&\\Zn/' \
            -e 's/^ERROS$/\\Zb\\Z1&\\Zn/')"
        dialog --colors --title "CODEX-SYSADM | INFORMACOES FINAIS" --ok-label "OK" --msgbox "$dialog_text" 0 0 </dev/tty >/dev/tty 2>&1 || true
    elif command_exists whiptail; then
        whiptail --title "CODEX-SYSADM | INFORMACOES FINAIS" --msgbox "$popup_text" 0 0 </dev/tty >/dev/tty 2>&1 || true
    else
        printf '\033[2J\033[H' >/dev/tty
        box_output "CODEX-SYSADM | INFORMACOES FINAIS" "$popup_text"
        printf '\nPressione Enter para fechar e voltar ao menu ABRIR: ' >/dev/tty
        IFS= read -r _ < /dev/tty || true
    fi
    printf '\033[2J\033[H' >/dev/tty
}

final_report() {
    local index
    local summary
    local system_details
    local tool_details
    local backup_details
    local action_details=""
    local warning_details=""
    local error_details=""

    ((FINALIZED == 0)) || return 0
    FINALIZED=1
    if ((CURRENT_STAGE_ACTIVE)); then
        stage_complete
    fi
    panel "RESUMO FINAL"
    generate_reports

    summary="Resultado: $(report_status)"$'\n'
    summary+="Versao do instalador: $VERSION"$'\n'
    summary+="Execucao: $REPORT_TIMESTAMP"$'\n'
    summary+="Alteracoes: $CHANGES"$'\n'
    summary+="Acoes confirmadas: ${#ACTIONS_LIST[@]}"$'\n'
    summary+="Skills encontradas: $SKILL_COUNT"$'\n'
    summary+="Plugins confirmados: $PLUGIN_COUNT"$'\n'
    summary+="Avisos: $WARNINGS | Erros: $ERRORS"
    box_output "RESUMO EXECUTIVO" "$summary"

    system_details="Sistema operacional: $OS"$'\n'
    system_details+="Distribuicao: $DISTRO"$'\n'
    system_details+="Versao: $DISTRO_VERSION"$'\n'
    system_details+="Kernel: $KERNEL"$'\n'
    system_details+="Arquitetura: $ARCH"$'\n'
    system_details+="Usuario: $(id -un)"$'\n'
    system_details+="Shell: ${SHELL:-desconhecido}"$'\n'
    system_details+="HOME: $HOME_DIR"$'\n'
    system_details+="Gerenciador de pacotes: ${PACKAGE_MANAGER:-nao identificado}"
    box_output "AMBIENTE" "$system_details"

    tool_details="Node.js: $(version_or_missing node)"$'\n'
    tool_details+="npm: $(version_or_missing npm)"$'\n'
    tool_details+="Codex CLI: $(version_or_missing codex)"$'\n'
    tool_details+="Playwright CLI: $(version_or_missing playwright-cli)"
    box_output "FERRAMENTAS" "$tool_details"

    backup_details="Backup seletivo: $BACKUP_DIR"$'\n'
    backup_details+="Manifesto: ${BACKUP_MANIFEST:-nao criado}"$'\n'
    backup_details+="Recuperacao: $BACKUP_DIR/COMO-RESTAURAR.txt"$'\n'
    backup_details+="Permissoes: $BACKUP_DIR/PERMISSOES-PLUGINS.txt"$'\n'
    backup_details+="Relatorios: $REPORT_DIR"$'\n'
    backup_details+="Log completo: ${LOG_FILE:-nao criado}"
    box_output "BACKUP E ARQUIVOS" "$backup_details"
    box_output "FORMATOS" "TXT: $REPORT_DIR/relatorio.txt"$'\n'"JSON: $REPORT_DIR/relatorio.json"$'\n'"CSV: $REPORT_DIR/relatorio.csv"$'\n'"HTML: $REPORT_DIR/relatorio.html"

    for index in "${!ACTIONS_LIST[@]}"; do
        action_details+="$((index + 1)): ${ACTIONS_LIST[$index]}"$'\n'
    done
    for index in "${!WARNINGS_LIST[@]}"; do
        warning_details+="$((index + 1)): ${WARNINGS_LIST[$index]}"$'\n'
    done
    for index in "${!ERRORS_LIST[@]}"; do
        error_details+="$((index + 1)): ${ERRORS_LIST[$index]}"$'\n'
    done
    action_details="${action_details%$'\n'}"
    warning_details="${warning_details%$'\n'}"
    error_details="${error_details%$'\n'}"
    [[ -n "$action_details" ]] || action_details="Nenhuma acao confirmada."
    [[ -n "$warning_details" ]] || warning_details="Nenhum aviso registrado."
    [[ -n "$error_details" ]] || error_details="Nenhum erro registrado."
    box_output "ACOES CONCLUIDAS" "$action_details"
    box_output "AVISOS REGISTRADOS" "$warning_details"
    box_output "ERROS REGISTRADOS" "$error_details"

    if ((ERRORS == 0 && WARNINGS == 0)); then
        box_output "CONCLUSAO" "Execucao concluida sem avisos ou erros registrados."
    elif ((ERRORS == 0)); then
        box_output "CONCLUSAO" "Execucao concluida com avisos; consulte a lista e os relatorios."
    else
        box_output "ERRO" "Execucao encerrada com erros; consulte a lista e os relatorios."
    fi
    show_final_information
    open_reports_menu
}

# ============================================================================
# EXECUCAO PRINCIPAL
# ============================================================================

main() {
    if (($# > 0)); then
        printf 'Uso: %s (sem argumentos)\n' "${0##*/}" >&2
        exit 2
    fi

    configure_frame_width
    clear 2>/dev/null || true

    box_output "CODEX SYSADMIN" "Versao $VERSION | Preparacao de ambiente SysAdmin | Backup seletivo | Idempotencia | Seguranca"

    init_report_workspace
    detect_system
    detect_package_manager
    create_backup
    install_basic_dependencies
    install_node_official
    configure_npm
    install_codex
    install_playwright
    install_skills
    install_plugins
    configure_path
    validate_environment
    final_report
    if ((ERRORS > 0)); then
        exit 1
    fi
}

main "$@"
