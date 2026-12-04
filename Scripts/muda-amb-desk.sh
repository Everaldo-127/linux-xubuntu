#!/bin/bash
# MUDA-AMB Desktop — Gerenciador Sênior de Ambientes Linux
# Autor: Everaldo Costa Silva | Licença: MIT (incluída no pacote).
# Objetivo: instalar o projeto Desktop independente, escrito em Python/GTK3.
# Uso: bash muda-amb-desk.sh [--sem-abrir]
# A instalação é por usuário. Sudo somente para dependências da distribuição.
set -euo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/sbin:/usr/local/bin
unset BASH_ENV ENV PYTHONHOME PYTHONPATH
falha(){ printf '\n[ERRO] %s\n' "$*" >&2; exit 1; }
info(){ printf '[INFO] %s\n' "$*"; }
[ "${EUID:-$(id -u)}" -ne 0 ] || falha 'Execute como usuário comum: bash muda-amb-desk.sh. Não use sudo para o instalador inteiro.'
abrir=1
case "${1:-}" in '') ;; --sem-abrir) abrir=0;; --help|-h) printf '%s\n' 'Uso: bash muda-amb-desk.sh [--sem-abrir]'; exit 0;; *) falha 'Opção desconhecida. Use --help.';; esac
[ "$#" -le 1 ] || falha 'Informe no máximo uma opção.'
[ "$(uname -s)" = Linux ] || falha 'Este programa exige Linux.'
printf '\n============================================================\n MUDA-AMB Desktop | Instalação por usuário\n Everaldo Costa Silva | MIT\n============================================================\n'
info "Kernel: $(uname -r); arquitetura: $(uname -m)"
info "Usuário: $(id -un)"
[ -r /etc/os-release ] && grep -m1 '^PRETTY_NAME=' /etc/os-release || true
probe_gui(){
    [ -x /usr/bin/python3 ] || return 1
    /usr/bin/python3 -I -B -c 'import sys; assert sys.version_info >= (3,7); import gi; gi.require_version("Gtk","3.0"); gi.require_version("Vte","2.91"); from gi.repository import Gtk,Vte,Gdk,Gio,Pango; assert (Gtk.get_major_version(),Gtk.get_minor_version()) >= (3,22); assert (Vte.get_major_version(),Vte.get_minor_version()) >= (0,48); assert hasattr(Vte.Terminal,"spawn_async") and hasattr(Vte.Terminal,"set_input_enabled")' >/dev/null 2>&1
}
# Identifica o gerenciador nativo por distro, sem executar o conteúdo de os-release.
detectar(){
    local arquivo=/etc/os-release id probe
    local -a ids=() candidatos=() achados=()
    [ -r "$arquivo" ] || arquivo=/usr/lib/os-release
    if [ -r "$arquivo" ]; then
        read -r -a ids <<< "$(awk -F= '/^ID=/ {id=$2} /^ID_LIKE=/ {like=$2} END {gsub(/"/,"",id);gsub(/"/,"",like);print tolower(id),tolower(like)}' "$arquivo")"
        for id in "${ids[@]}"; do
            case "$id" in
            debian|ubuntu|linuxmint|pop|zorin|elementary|kali|raspbian|neon|mx) candidatos=(apt-get);;
            fedora|rhel|centos|rocky|almalinux|ol|amzn|oracle) candidatos=(dnf5 dnf yum);;
            arch|archlinux|manjaro|endeavouros|garuda|cachyos|artix) candidatos=(pacman);;
            suse|opensuse|opensuse-leap|opensuse-tumbleweed|opensuse-slowroll|sles|sled) candidatos=(zypper);;
            alpine) candidatos=(apk);;
            void) candidatos=(xbps-install);;
            slackware|salix) candidatos=(slackpkg);;
            esac
            if [ "${#candidatos[@]}" -gt 0 ]; then
                for probe in "${candidatos[@]}"; do
                    if command -v "$probe" >/dev/null 2>&1; then printf '%s' "$probe"; return; fi
                done
                return 1
            fi
        done
    fi
    for probe in apt-get dnf5 dnf yum pacman zypper apk xbps-install slackpkg; do
        command -v "$probe" >/dev/null 2>&1 || continue
        case "$probe" in dnf|yum) { command -v dnf5 >/dev/null 2>&1 || { [ "$probe" = yum ] && command -v dnf >/dev/null 2>&1; }; } && continue;; esac
        achados+=("$probe")
    done
    [ "${#achados[@]}" = 1 ] || return 1
    printf '%s' "${achados[0]}"
}
slack_instalado(){
    local f nome
    for f in /var/log/packages/* /var/lib/pkgtools/packages/*; do
        [ -f "$f" ] || continue; nome=${f##*/}; nome=${nome%-*}; nome=${nome%-*}; nome=${nome%-*}
        [ "$nome" != "$1" ] || return 0
    done
    return 1
}
instalado(){
    case "$mgr" in
        apt-get) LC_ALL=C dpkg-query -W -f='${Status}\n' "$1" 2>/dev/null | grep -Eq '^(install|hold) ok installed$';;
        dnf5|dnf|yum|zypper) rpm -q -- "$1" >/dev/null 2>&1;;
        pacman) pacman -Q -- "$1" >/dev/null 2>&1;;
        apk) apk info -e "$1" >/dev/null 2>&1;;
        xbps-install) xbps-query -p pkgver "$1" >/dev/null 2>&1;;
        slackpkg) slack_instalado "$1";;
    esac
}
disponivel(){
    local saida
    case "$mgr" in
        apt-get) LC_ALL=C apt-cache policy "$1" 2>/dev/null | awk '$1=="Candidate:" && $2!="(none)" && $2!="" {ok=1} END{exit !ok}';;
        dnf5) LC_ALL=C dnf5 -q list --available "$1" >/dev/null 2>&1;;
        dnf|yum) LC_ALL=C "$mgr" -q list available "$1" >/dev/null 2>&1;;
        pacman) LC_ALL=C pacman -Si -- "$1" >/dev/null 2>&1;;
        zypper) saida=$(LC_ALL=C zypper --non-interactive --no-refresh --xmlout search --match-exact --type package "$1" 2>/dev/null) || return 1; printf '%s\n' "$saida" | grep -Fq "name=\"$1\"";;
        apk) saida=$(apk search -x -q "$1" 2>/dev/null) || return 1; printf '%s\n' "$saida" | grep -Fxq "$1";;
        xbps-install) xbps-query -R -p pkgver "$1" >/dev/null 2>&1;;
        slackpkg) # Catálogo local oficial mantido pelo slackpkg; não inventar nomes ou instalar por correspondência vaga.
            [ -r /var/lib/slackpkg/pkglist ] || return 1
            awk -v p="$1" '$2==p {ok=1} END{exit !ok}' /var/lib/slackpkg/pkglist;;
    esac
}
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
mgr=$(detectar) || falha 'Gerenciador nativo não identificado.'
info "Gerenciador de pacotes: $mgr"
command -v sudo >/dev/null 2>&1 || falha 'Este sistema não tem sudo. Um administrador precisa instalar o pacote sudo e autorizar sua conta antes de executar o instalador.'
printf '\nAutorizar a instalação do MUDA-AMB Desktop e das dependências detectadas? [s/N]: '
IFS= read -r resposta || falha 'Sem confirmação.'
case "$resposta" in s|S|sim|SIM) ;; *) falha 'Instalação cancelada.';; esac

catalogo_atualizado=0
atualizar_catalogo(){
    [ "$catalogo_atualizado" -eq 0 ] || return 0
    [ "$mgr" != pacman ] || return 0
    info 'Atualizando os índices dos repositórios configurados.'
    case "$mgr" in
        apt-get) sudo -- apt-get update;;
        dnf5|dnf|yum) sudo -- "$mgr" makecache;;
        zypper) sudo -- zypper refresh;;
        apk) sudo -- apk update;;
        xbps-install) sudo -- xbps-install -S;;
        slackpkg) sudo -- slackpkg update;;
    esac
    catalogo_atualizado=1
}
minor_suse(){
    if [ -x /usr/bin/python3 ]; then
        /usr/bin/python3 -I -c 'import sys;print(str(sys.version_info[0])+str(sys.version_info[1]))'
        return
    fi
    local xml
    xml=$(LC_ALL=C zypper --non-interactive --no-refresh --xmlout search --provides --match-exact --type package python3-base 2>/dev/null) || return 0
    printf '%s\n' "$xml" | sed -nE 's/.*name="python([0-9]+)-base".*/\1/p' | sort -u | awk 'NR==1 {candidate=$0} END {if(NR==1) print candidate}'
}
grupos_gui(){
    local minor
    case "$mgr" in
        apt-get) grupos=(python3 python3-gi gir1.2-gtk-3.0 gir1.2-vte-2.91);;
        dnf5|dnf|yum) grupos=(python3 python3-gobject gtk3 vte291);;
        pacman) grupos=(python python-gobject gtk3 vte3);;
        zypper)
            minor=$(minor_suse)
            if [ -n "$minor" ]; then grupos=("python${minor}-base|python${minor}|python3" "python${minor}-gobject|python3-gobject" "python${minor}-gobject-Gdk|python3-gobject-Gdk" typelib-1_0-Gtk-3_0 typelib-1_0-Vte-2_91)
            else grupos=(python3 python3-gobject python3-gobject-Gdk typelib-1_0-Gtk-3_0 typelib-1_0-Vte-2_91); fi;;
        apk) grupos=(python3 py3-gobject3 gtk+3.0 vte3);;
        xbps-install) grupos=(python3 python3-gobject gtk+3 vte3);;
        slackpkg) grupos=(python3 pygobject3 gtk+3 vte gobject-introspection pycairo);;
        *) falha 'Sem perfil de instalação gráfica para esta distribuição.';;
    esac
}
resolver_gui(){
        local grupo achado pacote
        local -a candidatos
        ausentes=(); indisponiveis=()
        for grupo in "${grupos[@]}"; do
            IFS='|' read -r -a candidatos <<< "$grupo"
            achado=''; for pacote in "${candidatos[@]}"; do if instalado "$pacote"; then achado="$pacote"; break; fi; done
            if [ -n "$achado" ]; then info "Preservado: $achado"; continue; fi
            for pacote in "${candidatos[@]}"; do if disponivel "$pacote"; then achado="$pacote"; break; fi; done
            if [ -n "$achado" ]; then ausentes+=("$achado"); else indisponiveis+=("$grupo"); fi
        done
    }
if probe_gui; then
    info 'Python, GTK3, PyGObject e VTE 2.91 já disponíveis.'
else
    grupos_gui
    resolver_gui
    if [ "${#indisponiveis[@]}" -gt 0 ] && [ "$mgr" != pacman ]; then
        atualizar_catalogo
        grupos_gui
        resolver_gui
    fi
    if [ "${#indisponiveis[@]}" -gt 0 ]; then
        printf '[AVISO] Não confirmados no catálogo local: %s\n' "${indisponiveis[*]}"
        case "$mgr" in
            apt-get) info 'Atualize os índices com sudo apt-get update e execute novamente.';;
            pacman) info 'Verifique os repositórios e o estado de atualização do Arch; não execute pacman -Sy isoladamente.';;
            zypper) info 'Verifique os repositórios e atualize o catálogo com sudo zypper refresh.';;
            apk) info 'Confira os repositórios da versão, inclusive community quando necessário.';;
            xbps-install) info 'Confira os índices e o estado de atualização do Void.';;
            slackpkg) info 'Confira os mirrors oficiais, pkglist e dependências de uma instalação completa.';;
            *) info 'Confira os repositórios e a disponibilidade dos pacotes nesta versão.';;
        esac
        falha 'Dependências não confirmadas. A interface não será instalada sem suas bibliotecas obrigatórias.'
    fi
    [ "${#ausentes[@]}" -gt 0 ] || falha 'Os nomes dos pacotes aparecem instalados, mas a API GTK/VTE não está utilizável ou é antiga. Consulte as dependências e versões; não será feita reinstalação automática.'
    printf '\nDependências gráficas ausentes: %s\n' "${ausentes[*]}"
    case "$mgr" in
        apt-get) sudo -- apt-get --no-remove -o APT::Get::AutomaticRemove=false install "${ausentes[@]}";;
        dnf5|dnf|yum) sudo -- "$mgr" install "${ausentes[@]}";;
        pacman) sudo -- pacman -S --needed "${ausentes[@]}";;
        zypper) sudo -- zypper install "${ausentes[@]}";;
        apk) sudo -- apk add "${ausentes[@]}";;
        xbps-install) sudo -- xbps-install "${ausentes[@]}";;
        slackpkg) sudo -- slackpkg install "${ausentes[@]}";;
    esac
    probe_gui || falha 'Após a instalação, a API GTK3/VTE não foi carregada. Verifique os erros de dependência e a versão da distribuição.'
fi
info 'Conferindo ferramentas do motor, backup e instalação...'
probe_tool(){
    command -v "$1" >/dev/null 2>&1 || return 1
    case "$1" in
        tar) LC_ALL=C tar --version | grep -q 'GNU tar' || return 1
            local ajuda; ajuda=$(LC_ALL=C tar --help) || return 1
            [[ "$ajuda" == *--acls* && "$ajuda" == *--xattrs* && "$ajuda" == *--selinux* ]];;
        findmnt) LC_ALL=C findmnt --version | grep -q 'util-linux';;
        zstd) zstd --version >/dev/null 2>&1;;
        *) return 0;;
    esac
}
resolve_tools(){
    faltantes=(); pendentes=(); sem_catalogo=()
    local tool grupo pkg achado
    for tool in tar zstd findmnt pgrep du find; do
        if probe_tool "$tool"; then info "Disponível: $tool"; continue; fi
        faltantes+=("$tool")
        case "$tool:$mgr" in
            tar:*) grupo=tar;; zstd:*) grupo=zstd;;
            findmnt:apk) grupo='findmnt|util-linux-misc|util-linux';;
            findmnt:dnf*|findmnt:yum) grupo='util-linux-core|util-linux';;
            findmnt:*) grupo=util-linux;;
            pgrep:apt-get|pgrep:apk|pgrep:xbps-install) grupo='procps|procps-ng';;
            pgrep:*) grupo='procps-ng|procps';;
            du:*) grupo=coreutils;; find:*) grupo=findutils;;
        esac
        IFS='|' read -r -a candidatos <<< "$grupo"
        achado=''
        for pkg in "${candidatos[@]}"; do
            if instalado "$pkg"; then continue; fi
            if disponivel "$pkg"; then achado=$pkg; break; fi
        done
        if [ -n "$achado" ]; then
            case " ${pendentes[*]} " in *" $achado "*) ;; *) pendentes+=("$achado");; esac
        else sem_catalogo+=("$tool ($grupo)"); fi
    done
}
resolve_tools
if [ "${#sem_catalogo[@]}" -gt 0 ] && [ "$mgr" != pacman ]; then
    atualizar_catalogo
    resolve_tools
fi
[ "${#sem_catalogo[@]}" -eq 0 ] || falha "Ferramentas ausentes ou incompatíveis sem pacote confirmado: ${sem_catalogo[*]}. Nenhum aplicativo será criado."
if [ "${#pendentes[@]}" -gt 0 ]; then
    printf 'Pacotes operacionais ausentes: %s\n' "${pendentes[*]}"
    case "$mgr" in
        apt-get) sudo -- apt-get --no-remove -o APT::Get::AutomaticRemove=false install "${pendentes[@]}";;
        dnf5|dnf|yum) sudo -- "$mgr" install "${pendentes[@]}";;
        pacman) sudo -- pacman -S --needed "${pendentes[@]}";;
        zypper) sudo -- zypper install "${pendentes[@]}";; apk) sudo -- apk add "${pendentes[@]}";;
        xbps-install) sudo -- xbps-install "${pendentes[@]}";; slackpkg) sudo -- slackpkg install "${pendentes[@]}";;
    esac
fi
for tool in tar zstd findmnt pgrep du find; do probe_tool "$tool" || falha "Ferramenta ainda incompatível: $tool"; done
/usr/bin/python3 -I -B -c 'import fcntl,hashlib,tarfile,subprocess,threading,ctypes,pwd,stat,json,csv,html,tempfile; assert hasattr(hashlib,"sha256")' || falha 'Módulos Python obrigatórios indisponíveis.'
probe_gui || falha 'Bibliotecas da interface indisponíveis após preparação.'
info 'Preparação do instalador concluída. Dependências obrigatórias verificadas.'

# Código Python e recursos locais, sem downloads de código executável.
stage=$(mktemp -d /tmp/muda-amb-desktop-inst-XXXXXXXX) || falha 'Não foi possível preparar área temporária.'
cleanup(){ if [ -n "${stage:-}" ] && [ -d "$stage" ] && [ ! -L "$stage" ] && [ -O "$stage" ]; then find "$stage" -depth -delete 2>/dev/null || true; fi; }
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

cat > "$stage/engine.py" <<'__MUDA_NATIVE_PAYLOAD_0_09cdb1370288__'
#!/usr/bin/python3
# MUDA-AMB Desktop | Everaldo Costa Silva | MIT
"""Motor nativo Python. Nenhum script CLI é invocado."""
import argparse, contextlib, datetime, errno, fcntl, hashlib, json, os, platform, pwd, re, shlex, shutil, stat, subprocess, sys, tempfile, time
from pathlib import Path

HERE=Path(__file__).resolve().parent
STATE=Path('/var/lib/muda-amb-desktop'); BASE=Path('/var/backups/muda-amb-desktop')
os.environ['PATH']='/usr/sbin:/usr/bin:/sbin:/bin'
for k in ('PYTHONPATH','PYTHONHOME','BASH_ENV','ENV','TAR_OPTIONS','ZSTD_CLEVEL','ZSTD_NBTHREADS'): os.environ.pop(k,None)
os.environ['LC_ALL']='C'; os.umask(0o077)
NAMES=['LXQt','GNOME','KDE','Cinnamon','XFCE','MATE']
PROFILES = \
{'apk': {'Cinnamon': {'base': ['dbus', 'polkit'],
                      'desktop': ['cinnamon', 'cinnamon-session', 'nemo'],
                      'dm': 'lightdm'},
         'GNOME': {'base': ['dbus', 'polkit'], 'desktop': ['gnome'], 'dm': 'gdm'},
         'KDE': {'base': ['dbus', 'polkit'],
                 'desktop': ['plasma-desktop-meta', 'dolphin', 'konsole'],
                 'dm': 'sddm'},
         'LXQt': {'base': ['dbus', 'polkit'], 'desktop': ['lxqt-desktop', 'qterminal'], 'dm': 'lightdm'},
         'MATE': {'base': ['dbus', 'polkit'],
                  'desktop': ['mate-desktop-environment', 'mate-terminal', 'mate-settings-daemon'],
                  'dm': 'lightdm'},
         'XFCE': {'base': ['dbus', 'polkit'], 'desktop': ['xfce4', 'xfce4-terminal'], 'dm': 'lightdm'}},
 'apt': {'Cinnamon': {'base': ['xserver-xorg',
                               'dbus',
                               'dbus-user-session|dbus-x11',
                               'polkitd|policykit-1',
                               'libgl1-mesa-dri'],
                      'desktop': ['cinnamon-desktop-environment|cinnamon-core|ubuntucinnamon-desktop-minimal',
                                  'cinnamon-session',
                                  'cinnamon',
                                  'nemo',
                                  'cinnamon-control-center',
                                  'cinnamon-settings-daemon'],
                      'dm': 'lightdm'},
         'GNOME': {'base': ['xserver-xorg',
                            'dbus',
                            'dbus-user-session|dbus-x11',
                            'polkitd|policykit-1',
                            'libgl1-mesa-dri'],
                   'desktop': ['gnome-core|ubuntu-desktop-minimal',
                               'gnome-shell',
                               'gnome-session',
                               'nautilus',
                               'gnome-control-center',
                               'gnome-terminal|gnome-console'],
                   'dm': 'gdm3'},
         'KDE': {'base': ['xserver-xorg',
                          'dbus',
                          'dbus-user-session|dbus-x11',
                          'polkitd|policykit-1',
                          'libgl1-mesa-dri'],
                 'desktop': ['kde-standard',
                             'plasma-desktop',
                             'plasma-workspace',
                             'dolphin',
                             'konsole',
                             'systemsettings',
                             'plasma-nm',
                             'plasma-pa',
                             'powerdevil',
                             'kscreen',
                             'polkit-kde-agent-1',
                             'breeze'],
                 'dm': 'sddm'},
         'LXQt': {'base': ['xserver-xorg',
                           'dbus',
                           'dbus-user-session|dbus-x11',
                           'polkitd|policykit-1',
                           'libgl1-mesa-dri'],
                  'desktop': ['lxqt|lxqt-core',
                              'openbox',
                              'qterminal',
                              'lxqt-session',
                              'lxqt-panel',
                              'pcmanfm-qt',
                              'lxqt-config',
                              'lxqt-policykit',
                              'lxqt-powermanagement',
                              'lxqt-notificationd'],
                  'dm': 'lightdm'},
         'MATE': {'base': ['xserver-xorg',
                           'dbus',
                           'dbus-user-session|dbus-x11',
                           'polkitd|policykit-1',
                           'libgl1-mesa-dri'],
                  'desktop': ['mate-desktop-environment|mate-desktop-environment-core',
                              'mate-session-manager',
                              'mate-terminal',
                              'mate-settings-daemon',
                              'mate-panel',
                              'marco',
                              'caja',
                              'mate-polkit'],
                  'dm': 'lightdm'},
         'XFCE': {'base': ['xserver-xorg',
                           'dbus',
                           'dbus-user-session|dbus-x11',
                           'polkitd|policykit-1',
                           'libgl1-mesa-dri'],
                  'desktop': ['xfce4',
                              'xfce4-session',
                              'xfwm4',
                              'xfce4-panel',
                              'xfdesktop4',
                              'thunar',
                              'xfce4-settings',
                              'xfce4-terminal',
                              'xfce4-appfinder',
                              'xfconf'],
                  'dm': 'lightdm'}},
 'pacman': {'Cinnamon': {'base': ['dbus', 'polkit', 'mesa'],
                         'desktop': ['cinnamon', 'nemo', 'cinnamon-control-center'],
                         'dm': 'lightdm'},
            'GNOME': {'base': ['dbus', 'polkit', 'mesa'],
                      'desktop': ['gnome-session', 'gnome-shell', 'nautilus', 'gnome-control-center'],
                      'dm': 'gdm'},
            'KDE': {'base': ['dbus', 'polkit', 'mesa'],
                    'desktop': ['plasma-desktop', 'plasma-workspace', 'kwin', 'dolphin', 'konsole'],
                    'dm': 'sddm'},
            'LXQt': {'base': ['dbus', 'polkit', 'mesa'],
                     'desktop': ['lxqt-session',
                                 'lxqt-panel',
                                 'pcmanfm-qt',
                                 'openbox',
                                 'lxqt-config',
                                 'lxqt-policykit',
                                 'lxqt-powermanagement',
                                 'lxqt-notificationd',
                                 'qterminal'],
                     'dm': 'lightdm'},
            'MATE': {'base': ['dbus', 'polkit', 'mesa'],
                     'desktop': ['mate-session-manager',
                                 'mate-settings-daemon',
                                 'mate-panel',
                                 'marco',
                                 'caja',
                                 'mate-control-center',
                                 'mate-terminal',
                                 'mate-polkit'],
                     'dm': 'lightdm'},
            'XFCE': {'base': ['dbus', 'polkit', 'mesa'],
                     'desktop': ['xfce4-session',
                                 'xfwm4',
                                 'xfce4-panel',
                                 'xfdesktop',
                                 'thunar',
                                 'xfce4-settings',
                                 'xfce4-terminal'],
                     'dm': 'lightdm'}},
 'rpm': {'Cinnamon': {'base': ['dbus', 'polkit', 'mesa-dri-drivers'],
                      'desktop': ['cinnamon', 'cinnamon-session', 'nemo', 'cinnamon-control-center'],
                      'dm': 'lightdm'},
         'GNOME': {'base': ['dbus', 'polkit', 'mesa-dri-drivers'],
                   'desktop': ['gnome-session', 'gnome-shell', 'nautilus', 'gnome-control-center'],
                   'dm': 'gdm'},
         'KDE': {'base': ['dbus', 'polkit', 'mesa-dri-drivers'],
                 'desktop': ['plasma-desktop', 'plasma-workspace', 'dolphin', 'konsole'],
                 'dm': 'sddm'},
         'LXQt': {'base': ['dbus', 'polkit', 'mesa-dri-drivers'],
                  'desktop': ['lxqt-session',
                              'lxqt-panel',
                              'pcmanfm-qt',
                              'openbox',
                              'lxqt-config',
                              'lxqt-policykit',
                              'lxqt-powermanagement',
                              'lxqt-notificationd',
                              'qterminal'],
                  'dm': 'lightdm'},
         'MATE': {'base': ['dbus', 'polkit', 'mesa-dri-drivers'],
                  'desktop': ['mate-session-manager',
                              'mate-settings-daemon',
                              'mate-panel',
                              'marco',
                              'caja',
                              'mate-control-center',
                              'mate-terminal',
                              'mate-polkit'],
                  'dm': 'lightdm'},
         'XFCE': {'base': ['dbus', 'polkit', 'mesa-dri-drivers'],
                  'desktop': ['xfce4-session',
                              'xfwm4',
                              'xfce4-panel',
                              'xfdesktop',
                              'Thunar',
                              'xfce4-settings',
                              'xfce4-terminal'],
                  'dm': 'lightdm'}},
 'slackware': {'KDE': {'base': ['xorg-server', 'mesa', 'dbus', 'polkit'],
                       'desktop': ['plasma-desktop', 'plasma-workspace', 'dolphin', 'konsole'],
                       'dm': 'sddm'},
               'XFCE': {'base': ['xorg-server', 'mesa', 'dbus', 'polkit'],
                        'desktop': ['xfce4-session',
                                    'xfwm4',
                                    'xfce4-panel',
                                    'xfdesktop',
                                    'thunar',
                                    'xfce4-settings',
                                    'xfce4-terminal'],
                        'dm': 'xdm'}},
 'xbps': {'Cinnamon': {'base': ['dbus', 'polkit', 'elogind'], 'desktop': ['cinnamon'], 'dm': 'lightdm'},
          'GNOME': {'base': ['dbus', 'polkit', 'elogind'], 'desktop': ['gnome'], 'dm': 'gdm'},
          'KDE': {'base': ['dbus', 'polkit', 'elogind'],
                  'desktop': ['kde-plasma|kde5', 'dolphin', 'konsole'],
                  'dm': 'sddm'},
          'LXQt': {'base': ['dbus', 'polkit', 'elogind'],
                   'desktop': ['lxqt', 'openbox', 'qterminal'],
                   'dm': 'lightdm'},
          'MATE': {'base': ['dbus', 'polkit', 'elogind'],
                   'desktop': ['mate', 'mate-terminal', 'mate-settings-daemon'],
                   'dm': 'lightdm'},
          'XFCE': {'base': ['dbus', 'polkit', 'elogind'],
                   'desktop': ['xfce4', 'xfce4-terminal'],
                   'dm': 'lightdm'}},
 'zypper': {'Cinnamon': {'base': ['dbus', 'polkit'],
                         'desktop': ['cinnamon', 'cinnamon-session', 'nemo', 'cinnamon-control-center'],
                         'dm': 'lightdm'},
            'GNOME': {'base': ['dbus', 'polkit'],
                      'desktop': ['gnome-session', 'gnome-shell', 'nautilus', 'gnome-control-center'],
                      'dm': 'gdm'},
            'KDE': {'base': ['dbus', 'polkit'],
                    'desktop': ['plasma6-desktop|plasma5-desktop',
                                'plasma6-session|plasma5-session',
                                'dolphin',
                                'konsole'],
                    'dm': 'sddm'},
            'LXQt': {'base': ['dbus', 'polkit'],
                     'desktop': ['lxqt-session',
                                 'lxqt-panel',
                                 'pcmanfm-qt',
                                 'openbox',
                                 'lxqt-config',
                                 'lxqt-policykit',
                                 'lxqt-powermanagement',
                                 'lxqt-notificationd',
                                 'qterminal'],
                     'dm': 'lightdm'},
            'MATE': {'base': ['dbus', 'polkit'],
                     'desktop': ['mate-session-manager',
                                 'mate-settings-daemon',
                                 'mate-panel',
                                 'marco',
                                 'caja',
                                 'mate-control-center',
                                 'mate-terminal',
                                 'mate-polkit'],
                     'dm': 'lightdm'},
            'XFCE': {'base': ['dbus', 'polkit'],
                     'desktop': ['xfce4-session',
                                 'xfwm4',
                                 'xfce4-panel',
                                 'xfdesktop',
                                 'thunar',
                                 'xfce4-settings',
                                 'xfce4-terminal'],
                     'dm': 'lightdm'}}}
TOOLS={'tar':'tar','zstd':'zstd','findmnt':'util-linux','pgrep':'procps-ng|procps','du':'coreutils'}
ROOTS='''/etc /usr /bin /sbin /lib /lib32 /lib64 /libx32 /boot /opt /var/lib/dpkg /var/lib/apt /var/lib/rpm /var/lib/dnf /var/lib/dnf5 /var/lib/yum /var/lib/pacman /var/lib/PackageKit /var/lib/zypp /var/lib/xbps /var/db/xbps /var/lib/apk /var/cache/ldconfig /var/lib/systemd /var/lib/NetworkManager /var/lib/iwd /var/lib/dhcpcd /var/lib/connman /var/lib/wpa_supplicant /var/lib/AccountsService /var/lib/dbus /var/lib/polkit-1 /var/lib/lightdm /var/lib/gdm /var/lib/gdm3 /var/lib/sddm /var/lib/lxdm /var/lib/xdm /var/lib/alternatives /var/lib/xkb /var/lib/alsa /var/lib/upower /var/lib/bluetooth /var/lib/rtkit /var/lib/initramfs-tools /var/lib/ucf /var/cache/debconf /var/lib/dkms /var/lib/plymouth /var/lib/pam /var/lib/authselect /var/lib/usb_modeswitch /var/lib/nss /var/log/packages /var/log/scripts /var/log/removed_packages /var/log/removed_scripts /var/lib/pkgtools /var/lib/slackpkg'''.split()
USERITEMS='.config .dmrc .xsession .xinitrc .profile .local/share/keyrings .local/share/kscreen .local/share/xfce4 .local/share/cinnamon .local/share/gnome-shell .local/share/plasma .local/share/mate'.split()
EXCLUDES='boot/efi var/lib/dpkg/lock var/lib/dpkg/lock-frontend var/lib/apt/lists/lock var/cache/apt/archives/lock var/lib/systemd/coredump var/lib/apt/lists/partial'.split()
META=['sistema.tar.zst','caminhos.lista','identidade.txt','arquitetura.txt','origem-root.txt','origem-backup.txt','.snapshot-v3']
DMS=('lightdm','gdm','gdm3','sddm','xdm','lxdm')
MARKERS=('rollback-em-andamento','reboot-bloqueado','aguarda-validacao-grafica')
class Failure(RuntimeError): pass

def say(s): print(s,flush=True)
def read(p,default=''):
    try: return Path(p).read_text(encoding='utf-8',errors='replace').strip()
    except OSError: return default

def run(args,check=True,capture=False,data=None,timeout=None,trace=True,env=None):
    args=[str(x) for x in args]
    if trace: say('[COMANDO] '+ ' '.join(shlex.quote(a) for a in args))
    kw={'check':False,'env':env or os.environ.copy(),'timeout':timeout}
    if capture: kw.update(stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    if data is not None: kw['input']=data.encode()
    p=subprocess.run(args,**kw)
    text=p.stdout.decode('utf-8','replace') if capture else ''
    if check and p.returncode:
        if text: say(text.rstrip())
        raise Failure('Comando retornou '+str(p.returncode)+': '+args[0])
    return p.returncode,text

def query(args):
    try: return run(args,check=False,capture=True,timeout=90,trace=False)
    except (OSError,subprocess.SubprocessError): return 127,''

def exists(p): return os.path.lexists(str(p))
def rootdir(p,create=False,private=False):
    p=Path(p)
    if not p.is_absolute(): raise Failure('Caminho não absoluto')
    for x in [*reversed(p.parents),p]:
        if not exists(x):
            if not create: raise Failure('Diretório ausente: '+str(x))
            mode=0o700 if private and x==p else 0o755
            x.mkdir(mode=mode);x.chmod(mode)
        s=x.lstat()
        if not stat.S_ISDIR(s.st_mode) or s.st_uid!=0 or s.st_mode&0o022: raise Failure('Diretório administrativo inseguro: '+str(x))
        if private and x==p and stat.S_IMODE(s.st_mode)!=0o700: raise Failure('Diretório privado exige 0700: '+str(x))
    return p

def securefile(p):
    try:
        s=Path(p).lstat(); return stat.S_ISREG(s.st_mode) and s.st_uid==0 and s.st_nlink==1 and not s.st_mode&0o022
    except OSError: return False

def atomic(p,text,mode=0o600):
    p=Path(p); rootdir(p.parent)
    if exists(p) and not securefile(p): raise Failure('Arquivo administrativo inseguro: '+str(p))
    fd,tmp=tempfile.mkstemp(prefix='.muda-',dir=str(p.parent))
    try:
        with os.fdopen(fd,'w',encoding='utf-8') as f: f.write(text);f.flush();os.fchmod(f.fileno(),mode);os.fsync(f.fileno())
        os.replace(tmp,p)
    finally:
        if exists(tmp): os.unlink(tmp)

def clear(p):
    if exists(p):
        if not securefile(p): raise Failure('Marcador inseguro: '+str(p))
        p.unlink()

def flag(n): atomic(STATE/n,datetime.datetime.now().isoformat()+'\n')
def blocked(): return any(exists(STATE/n) for n in MARKERS[:2])
def prevent_pending():
    if blocked(): raise Failure('Operação anterior incompleta/rollback pendente. Consulte a recuperação antes de alterar o sistema.')

@contextlib.contextmanager
def state_lock():
    if os.geteuid()!=0: raise Failure('Operação exige autorização administrativa.')
    rootdir(STATE,True)
    fd=os.open(STATE,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
    try:
        try:
            fcntl.flock(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
        except BlockingIOError as e:
            raise Failure('Já existe uma operação administrativa do Desktop em andamento.') from e
        for n in MARKERS:
            if exists(STATE/n) and not securefile(STATE/n): raise Failure('Marcador administrativo inseguro: '+n)
        yield
    finally:
        os.close(fd)

def distro():
    aliases={tag:family for family,tags in {'apt': 'debian ubuntu linuxmint pop zorin elementary kali raspbian neon mx', 'rpm': 'fedora rhel centos rocky almalinux ol amzn oracle', 'pacman': 'arch archlinux manjaro endeavouros garuda cachyos artix', 'zypper': 'suse opensuse opensuse-leap opensuse-tumbleweed opensuse-slowroll sles sled', 'apk': 'alpine', 'xbps': 'void', 'slackware': 'slackware salix'}.items() for tag in tags.split()}
    commands={'apt': ['apt-get'], 'rpm': ['dnf5', 'dnf', 'yum'], 'pacman': ['pacman'], 'zypper': ['zypper'], 'apk': ['apk'], 'xbps': ['xbps-install'], 'slackware': ['slackpkg']}
    d={}
    for line in read('/etc/os-release',read('/usr/lib/os-release')).splitlines():
        if '=' in line:
            key,value=line.split('=',1)
            d[key]=value.strip().strip('"\'').strip()
    tags=(d.get('ID','')+' '+d.get('ID_LIKE','')).lower().split()
    family=next((aliases[tag] for tag in tags if tag in aliases),'')
    found={}
    for name,options in commands.items():
        if family and name!=family:continue
        manager=next((option for option in options if shutil.which(option)),None)
        if manager:found[name]=manager
    if family:return d,family,found.get(family)
    if len(found)==1:
        name,manager=next(iter(found.items()))
        return d,name,manager
    return d,'',None

def init_system():
    pid=read('/proc/1/comm'); cmd=read('/proc/1/cmdline').replace('\0',' ')
    if pid=='systemd' and Path('/run/systemd/system').is_dir(): return 'systemd'
    if Path('/run/openrc/softlevel').exists() and shutil.which('rc-update'): return 'openrc'
    if 'runit' in pid or 'runit' in cmd: return 'runit'
    if 'dinit' in pid: return 'dinit'
    if 's6' in pid or 's6' in cmd: return 's6'
    if shutil.which('initctl') and query(['initctl','version'])[0]==0: return 'upstart'
    if pid=='init' and Path('/etc/rc.d/rc.4').is_file(): return 'sysv'
    return 'desconhecido'

def recovery():
    if init_system()=='systemd':
        if any(query(['systemctl','is-active','--quiet',x])[0]==0 for x in ('graphical.target','display-manager.service')): return False
        return any(query(['systemctl','is-active','--quiet',x])[0]==0 for x in ('rescue.target','emergency.target'))
    return bool(set(read('/proc/cmdline').split())&{'single','recovery','1','systemd.unit=rescue.target','systemd.unit=emergency.target'}) and not any(query(['pgrep','-x',x])[0]==0 for x in ('Xorg','Xwayland','lightdm','gdm','gdm3','sddm','xdm'))

class Packages:
    def __init__(self,allow_missing=False):
        self.d,self.f,self.m=distro();self.refreshed=False
        if not self.m and not allow_missing: raise Failure('Família/gerenciador nativo não confirmado.')
        if allow_missing and not self.f and Path('/var/lib/dpkg/status').is_file():self.f='apt'
    def installed(self,p):
        f=self.f
        if f=='apt': return query(['dpkg-query','-W','-f=${Status}',p])[1].strip() in ('install ok installed','hold ok installed')
        if f in ('rpm','zypper'): return query(['rpm','-q','--',p])[0]==0
        if f=='pacman': return query(['pacman','-Q','--',p])[0]==0
        if f=='apk': return query(['apk','info','-e',p])[0]==0
        if f=='xbps': return query(['xbps-query','-p','pkgver',p])[0]==0
        return any(x.is_file() and x.name.rsplit('-',3)[0]==p for d in ('/var/log/packages','/var/lib/pkgtools/packages') for x in Path(d).glob(p+'-*'))
    def available(self,p):
        f=self.f
        if f=='apt': return bool(re.search(r'^\s*Candidate:\s+(?!\(none\))\S+',query(['apt-cache','policy',p])[1],re.M))
        if f=='rpm': return query([self.m,'-q','list',*(['--available'] if self.m=='dnf5' else ['available']),p])[0]==0
        if f=='zypper': return 'name="'+p+'"' in query(['zypper','--non-interactive','--no-refresh','--xmlout','search','--match-exact','--type','package',p])[1]
        if f=='pacman': return query(['pacman','-Si','--',p])[0]==0
        if f=='apk': return p in query(['apk','search','-x','-q',p])[1].splitlines()
        if f=='xbps': return query(['xbps-query','-R','-p','pkgver',p])[0]==0
        return any(len(l.split())>1 and l.split()[1]==p for l in read('/var/lib/slackpkg/pkglist').splitlines())
    def resolve(self,groups):
        todo=[];bad=[]
        for group in dict.fromkeys(groups):
            choices=group.split('|')
            have=next((p for p in choices if self.installed(p)),None)
            if have: say('[OK] Preservado: '+have);continue
            p=next((p for p in choices if self.available(p)),None)
            if p: todo.append(p);say('[INFO] Confirmado no catálogo: '+p)
            else: bad.append(group);say('[AVISO] Não localizado: '+group)
        return list(dict.fromkeys(todo)),bad
    def refresh(self):
        if self.refreshed: return
        self.refreshed=True
        if self.f=='pacman': say('[AVISO] Arch: não será executado pacman -Sy isoladamente. Atualização integral deve ser administrada pelo usuário.');return
        c={'apt':['apt-get','-o','DPkg::Lock::Timeout=600','update'],'rpm':[self.m,'makecache'],'zypper':['zypper','--non-interactive','refresh'],'apk':['apk','update'],'xbps':['xbps-install','-S'],'slackware':['slackpkg','-batch=on','update']}[self.f]
        run(c)
    def consistency(self):
        if self.f=='apt':
            run(['apt-get','-o','DPkg::Lock::Timeout=600','check'])
            if run(['dpkg','--audit'],capture=True)[1].strip(): raise Failure('DPKG apresenta pendências. Repare conscientemente antes de prosseguir.')
    def apt_args(self,recommends=True): return ['apt-get','--no-remove','-o','APT::Get::AutomaticRemove=false','-o','APT::Install-Recommends='+str(recommends).lower()]
    def simulate(self,pkgs,recommends):
        if not pkgs or self.f!='apt': return True
        rc,out=run(self.apt_args(recommends)+['-s','install']+pkgs,check=False,capture=True);say(out.rstrip())
        return rc==0 and not re.search(r'^(Remv|Purg) ',out,re.M)
    def install(self,pkgs,recommends=True):
        if not pkgs: say('[OK] Nenhum pacote a instalar.');return
        self.consistency()
        if self.f=='apt':
            if not self.simulate(pkgs,recommends): raise Failure('Simulação APT recusada: nenhuma instalação iniciada.')
            env=dict(os.environ,DEBIAN_FRONTEND='noninteractive')
            with policy_guard(): run(self.apt_args(recommends)+['-o','DPkg::Lock::Timeout=600','-y','install']+pkgs,env=env)
            self.consistency()
        else:
            c={'rpm':[self.m,'install'],'zypper':['zypper','install'],'pacman':['pacman','-S','--needed'],'apk':['apk','add'],'xbps':['xbps-install'],'slackware':['slackpkg','install']}[self.f]
            run(c+pkgs)
        missing=[p for p in pkgs if not self.installed(p)]
        if missing: raise Failure('Instalação não confirmada: '+', '.join(missing))
        say('[OK] Pacotes instalados e consultados: '+', '.join(pkgs))
    def requirements(self,groups):
        p,bad=self.resolve(groups)
        if bad: self.refresh();p,bad=self.resolve(groups)
        if bad: raise Failure('Dependências indisponíveis: '+', '.join(bad))
        self.install(p)

@contextlib.contextmanager
def policy_guard():
    p=Path('/usr/sbin/policy-rc.d'); created=None
    # Não altera política administrativa existente. Hook temporário nativo Python.
    if not exists(p):
        rootdir(p.parent); fd=os.open(p,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o755)
        with os.fdopen(fd,'w') as f:
            f.write('#!/usr/bin/python3\nimport os,sys\ntry: os.kill('+str(os.getpid())+',0)\nexcept OSError: sys.exit(0)\nsys.exit(101 if len(sys.argv)>1 and sys.argv[1].removesuffix(".service") in '+repr(DMS+('display-manager',))+' else 0)\n'.replace('.removesuffix(".service")','.split(".service")[0]'))
            f.flush();os.fchmod(f.fileno(),0o755);created=os.fstat(f.fileno())
        say('[OK] Proteção temporária de serviços de login (policy-rc.d).')
    else: say('[INFO] Política administrativa existente preservada.')
    try: yield
    finally:
        if created and securefile(p) and os.path.samestat(created,p.lstat()): p.unlink()

def tool_ok(t):
    if not shutil.which(t): return False
    if t=='tar':
        _,v=query(['tar','--version']);_,h=query(['tar','--help']);return 'GNU tar' in v and all(x in h for x in ('--acls','--xattrs','--selinux'))
    if t in ('findmnt','flock'): return 'util-linux' in query([t,'--version'])[1]
    return True

def tools(pm):
    groups=[]
    for t,p in TOOLS.items():
        if tool_ok(t): say('[OK] Ferramenta: '+t);continue
        if t=='pgrep' and pm.f=='apt': p='procps'
        if t in ('findmnt','flock') and pm.f=='apk': p=t+'|util-linux-misc|util-linux'
        if t in ('findmnt','flock') and pm.f=='rpm': p='util-linux-core|util-linux'
        groups.append(p);say('[AVISO] Ferramenta ausente ou incompatível: '+t)
    pm.requirements(groups)
    bad=[t for t in TOOLS if not tool_ok(t)]
    if bad: raise Failure('Ferramentas incompatíveis após preparação: '+', '.join(bad))

def inventory():
    d,f,m=distro();say('[INFO] Sistema: '+d.get('PRETTY_NAME',platform.system()));say('[INFO] Kernel: '+platform.release()+' | Arquitetura: '+platform.machine());say('[INFO] Pacotes: '+str(m or 'Não identificado')+' | Init: '+init_system())
    for t in list(TOOLS)+['nmcli','ip','iw','rfkill','systemctl','rc-status','rc-update','sv','service','initctl','s6-rc','dinitctl']:
        say(('[OK] ' if shutil.which(t) else '[AVISO] ')+t+': '+str(shutil.which(t) or 'Não encontrado'))
    for args in (['nmcli','-w','5','-t','-f','DEVICE,TYPE,STATE','device','status'],['ip','-brief','link']):
        if shutil.which(args[0]): rc,out=run(args,check=False,capture=True,timeout=15);say(out.rstrip())
    if init_system()=='systemd':
        for s in ('NetworkManager','systemd-networkd','wpa_supplicant','display-manager'):
            say('[INFO] '+s+': '+query(['systemctl','is-active',s])[1].strip()+' / '+query(['systemctl','is-enabled',s])[1].strip())
    for d in ('xsessions','wayland-sessions'):
        for p in sorted((Path('/usr/share')/d).glob('*.desktop')): say('[INFO] Sessão '+d+': '+p.name)

@contextlib.contextmanager
def pkg_guard(pm):
    fds=[]
    try:
        if pm.f=='apt':
            deadline=time.monotonic()+600
            while True:
                try:
                    for p in ('/var/lib/dpkg/lock-frontend','/var/lib/dpkg/lock','/var/lib/apt/lists/lock','/var/cache/apt/archives/lock'):
                        if not Path(p).parent.is_dir():
                            if 'dpkg' in p: raise Failure('Banco DPKG ausente.')
                            continue
                        rootdir(Path(p).parent); fd=os.open(p,os.O_RDWR|os.O_CREAT|os.O_NOFOLLOW|os.O_CLOEXEC,0o640);fds.append(fd)
                        if not securefile(p): raise Failure('Lock APT inseguro: '+p)
                        fcntl.lockf(fd,fcntl.LOCK_EX|fcntl.LOCK_NB)
                    break
                except OSError as e:
                    if e.errno not in (errno.EACCES,errno.EAGAIN): raise
                    for fd in fds: os.close(fd)
                    fds=[]
                    if time.monotonic()>deadline: raise Failure('APT/DPKG ocupado.')
                    say('[INFO] Aguardando locks APT/DPKG.');time.sleep(3)
        else:
            if not shutil.which('pgrep'): raise Failure('pgrep necessário para investigação de processos.')
            for c in ('dnf','dnf5','yum','rpm','pacman','zypper','apk','xbps-install','slackpkg','installpkg'):
                if query(['pgrep','-x',c])[0]==0: raise Failure('Gerenciador ativo: '+c)
            say('[AVISO] Fora do APT, proteção por investigação de processos; não equivale a lock transacional de terceiros.')
        yield
    finally:
        for fd in fds: os.close(fd)

def mountpoints():
    return [re.sub(r'\\([0-7]{3})',lambda m:chr(int(m.group(1),8)),l.split()[4]) for l in read('/proc/self/mountinfo').splitlines() if len(l.split())>4]
def check_mounts(roots):
    for m in mountpoints():
        if m=='/boot/efi' or m.startswith('/boot/efi/'): continue
        if any(m.startswith(r+'/') for r in roots): raise Failure('Montagem interna fora da topologia suportada: '+m)
def identity(): return read('/etc/machine-id') or platform.node()
def root_source(): return run(['findmnt','-n','-o','SOURCE','--target','/'],capture=True)[1].strip()
def hashfile(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
    return h.hexdigest()
def manifest(d): return ''.join(hashfile(d/n)+'  '+n+'\n' for n in META)
def same_source(a,b):
    if a==b and a:return True
    try:
        x,_,xs=a.partition('[');y,_,ys=b.partition('[')
        sa,sb=os.stat(x),os.stat(y);return xs==ys and stat.S_ISBLK(sa.st_mode) and stat.S_ISBLK(sb.st_mode) and sa.st_rdev==sb.st_rdev
    except OSError:return False

def valid(d):
    try:
        if d.parent!=BASE or not re.fullmatch(r'completo-[0-9A-Za-z-]+',d.name): return False
        rootdir(d,private=True)
        return all(securefile(d/n) for n in META+['.completo','integridade.sha256']) and (d/'sistema.tar.zst').stat().st_size>0 and read(d/'.snapshot-v3')=='MUDA-SNAPSHOT-3' and read(d/'origem-backup.txt')=='Preparação inicial' and read(d/'identidade.txt')==identity() and read(d/'arquitetura.txt')==platform.machine() and same_source(read(d/'origem-root.txt'),root_source())
    except (Failure,OSError):return False

def points():
    if not exists(BASE):return []
    rootdir(BASE,private=True)
    return sorted((p for p in BASE.iterdir() if valid(p)),key=lambda p:(p/'.completo').stat().st_mtime,reverse=True)
def current():
    p=STATE/'ultimo-backup.txt'
    if not securefile(p):return None
    d=BASE/read(p)
    return d if valid(d) else None

def catalog():
    ps=points(); cur=current(); data=[]
    for p in ps:
        data.append({'id':p.name,'data':datetime.datetime.fromtimestamp((p/'.completo').stat().st_mtime).isoformat(sep=' ',timespec='seconds'),'bytes':(p/'sistema.tar.zst').stat().st_size,'atual':p==cur})
        say('[INFO] '+p.name+' | '+str(data[-1]['bytes'])+' bytes'+(' | Atual' if p==cur else ''))
    atomic(STATE/'catalog.json',json.dumps(data,ensure_ascii=False),0o644)
    if not ps:say('[INFO] Nenhum backup Desktop compatível registrado.')
    return ps

def verify(d):
    if not valid(d):raise Failure('Ponto incompleto, inseguro ou incompatível.')
    say('[ETAPA] Verificando a integridade do backup')
    say('[INFO] Verificando SHA-256 do arquivo e dos metadados...')
    if manifest(d)!=read(d/'integridade.sha256')+'\n':raise Failure('SHA-256 divergente. Operação recusada.')
    run(['/usr/bin/python3','-I','-B',HERE/'archive.py','conferir',d,'/'])
    say('[OK] Integridade e escopo confirmados.')

def backup(pm):
    prevent_pending(); rootdir(BASE,True,True)
    pm.consistency()
    roots=list(ROOTS); uid=int(os.environ.get('SUDO_UID','0'))
    if uid>0:
        home=Path(pwd.getpwuid(uid).pw_dir)
        if home.parent==Path('/home') and home.resolve()==home:
            for n in USERITEMS:
                p=home/n
                if exists(p) and not p.is_symlink() and p.parent.resolve()==p.parent:roots.append(str(p))
    roots=[p for p in roots if exists(p)]
    if not all(Path(p).parent.resolve()==Path(p).parent for p in roots): raise Failure('Diretório intermediário simbólico no escopo.')
    check_mounts(roots)
    v=os.statvfs(BASE);reserve=max(1024*1024,v.f_blocks*v.f_frsize//20//1024)
    if v.f_bavail*v.f_frsize<=reserve*1024: raise Failure('Espaço insuficiente para reserva mínima (5% ou 1 GiB).')
    with pkg_guard(pm):
        if pm.f=='apt' and run(['dpkg','--audit'],capture=True)[1].strip():raise Failure('DPKG com pendências.')
        d=Path(tempfile.mkdtemp(prefix='completo-'+datetime.datetime.now().strftime('%Y%m%d-%H%M%S')+'-',dir=BASE));say('[INFO] Backup: '+str(d))
        try:
            for n,val in [('caminhos.lista','\n'.join(roots)),('identidade.txt',identity()),('arquitetura.txt',platform.machine()),('origem-root.txt',root_source()),('origem-backup.txt','Preparação inicial'),('.snapshot-v3','MUDA-SNAPSHOT-3')]:atomic(d/n,val+'\n')
            rc,out=run(['du','-sbx','--']+roots,check=False,capture=True)
            scale=1
            if rc:_,out=run(['du','-skx','--']+roots,capture=True);scale=1024
            estimate=sum(int(l.split()[0])*scale for l in out.splitlines() if l.split() and l.split()[0].isdigit())
            for r in roots:say('[INFO] Escopo: '+r)
            say('[ETAPA] Compactando arquivos do backup')
            run(['/usr/bin/python3','-I','-B',HERE/'compress.py',d/'sistema.tar.zst',str(reserve),str(max(1,estimate)),'--anchored','--no-wildcards']+['--exclude='+x for x in EXCLUDES]+['--']+[p.lstrip('/') for p in roots])
            say('[ETAPA] Conferindo o backup gravado')
            run(['/usr/bin/python3','-I','-B',HERE/'archive.py','conferir',d,'/'])
            atomic(d/'integridade.sha256',manifest(d));atomic(d/'.integridade-obrigatoria','SHA256\n');atomic(d/'.completo','OK\n');os.sync()
            atomic(STATE/'ultimo-backup.txt',d.name+'\n');say('[OK] Backup completo e registrado.')
        except BaseException:
            say('[AVISO] Backup incompleto não será utilizado. Diretório preservado para diagnóstico: '+str(d));raise
    catalog()

def choose(point=None):
    ps=points()
    if not ps:raise Failure('Nenhum ponto Desktop compatível.')
    if point:
        if not re.fullmatch(r'completo-[0-9A-Za-z-]+',point):raise Failure('Identificador de ponto inválido.')
        d=BASE/point
        if d not in ps:raise Failure('Ponto não elegível.')
        return d
    for i,p in enumerate(ps,1):say(str(i)+' — '+p.name+(' (atual)' if p==current() else ''))
    value=input('Escolha o número do backup ou 0 para cancelar: ').strip()
    if not value.isdigit() or not 1<=int(value)<=len(ps):raise Failure('Seleção cancelada/inválida.')
    return ps[int(value)-1]

def restore(pm,point=None):
    if not recovery():
        say('[INFO] Reinicie em modo recovery/rescue para restaurar o sistema, com a raiz gravável.')
        say('[INFO] Comando no console administrativo:')
        suffix=(' '+point) if point and re.fullmatch(r'completo-[0-9A-Za-z-]+',point) else ''
        say('/usr/bin/python3 -I -B /usr/local/libexec/muda-amb-desktop/current/engine.py restore'+suffix)
        raise Failure('A restauração integral requer modo recovery/rescue, sem login gráfico ativo.')
    if 'rw' not in run(['findmnt','-n','-o','OPTIONS','--target','/'],capture=True)[1].strip().split(','):raise Failure('Raiz não está montada para escrita.')
    d=choose(point)
    with pkg_guard(pm):
        verify(d);check_mounts(read(d/'caminhos.lista').splitlines())
        say('[ATENÇÃO] Reverte árvores do sistema e remove arquivos novos dentro do escopo salvo. Não é imagem do disco.')
        say('[ETAPA] Aguardando confirmação no console')
        if input('Digite RESTAURAR para confirmar: ').strip()!='RESTAURAR':raise Failure('Cancelado.')
        flag('rollback-em-andamento');flag('reboot-bloqueado');os.sync()
        say('[ETAPA] Restaurando os arquivos do sistema')
        run(['/usr/bin/python3','-I','-B',HERE/'archive.py','restaurar',d,'/'])
        if pm.f=='apt' and shutil.which('dpkg') and run(['dpkg','--audit'],capture=True)[1].strip():raise Failure('DPKG apresenta pendências após recuperação.')
        if init_system()=='systemd':run(['systemctl','daemon-reload'])
        atomic(STATE/'ultimo-backup.txt',d.name+'\n');os.sync()
        for n in MARKERS:clear(STATE/n)
        os.sync();catalog();say('[OK] Recuperação concluída. Confirme login, rede e desktop após reiniciar manualmente.')

def prune():
    prevent_pending();cur=current()
    if not cur:raise Failure('Ponto atual não confirmado; exclusão recusada.')
    verify(cur);ts=(cur/'.completo').stat().st_mtime
    ps=[p for p in points() if p!=cur and (p/'.completo').stat().st_mtime<ts]
    if not ps:say('[OK] Nenhum backup anterior elegível.');return
    for p in ps:say('[INFO] Elegível: '+p.name)
    say('[INFO] Preservado: '+cur.name)
    if input('Digite APAGAR para excluir os pontos listados: ').strip()!='APAGAR':raise Failure('Cancelado.')
    for p in ps:
        if p not in points() or p==current():raise Failure('Catálogo alterado; exclusão interrompida.')
        if any(m==str(p) or m.startswith(str(p)+'/') for m in mountpoints()):raise Failure('Montagem presente no backup: '+str(p))
        # O formato Desktop tem somente arquivos regulares conhecidos; nunca apaga árvores arbitrárias.
        allowed=set(META+['.completo','integridade.sha256','.integridade-obrigatoria'])
        files=list(p.iterdir())
        if any(x.name not in allowed or not securefile(x) for x in files):raise Failure('Conteúdo inesperado; exclusão recusada: '+str(p))
        for x in files:x.unlink()
        p.rmdir();say('[OK] Removido: '+p.name)
    catalog()

SESSION_PATTERNS={'LXQt':r'lxqt(?:-.*)?','GNOME':r'(?:gnome|ubuntu)(?:-xorg|-wayland)?','KDE':r'plasma(?:wayland|x11|-x11|-wayland)?','Cinnamon':r'cinnamon(?:2d|-wayland)?','XFCE':r'xfce4?','MATE':r'mate'}
COMPONENTS={'LXQt':'startlxqt lxqt-panel pcmanfm-qt lxqt-config qterminal','GNOME':'gnome-session gnome-shell nautilus gnome-control-center','KDE':'plasmashell dolphin konsole systemsettings','Cinnamon':'cinnamon-session cinnamon nemo cinnamon-settings','XFCE':'xfce4-session xfwm4 xfce4-panel xfdesktop thunar xfce4-settings-manager','MATE':'mate-session mate-settings-daemon mate-panel marco caja mate-terminal'}
def executable(c):
    found=shutil.which(c)
    if found:return found
    if c=='Xorg':
        for p in (Path('/usr/lib/xorg/Xorg'),Path('/usr/libexec/Xorg')):
            if p.is_file() and os.access(p,os.X_OK):return str(p)
    return next((str(p) for p in [Path('/usr/libexec')/c,Path('/usr/lib')/c/c,Path('/usr/libexec/mate-settings-daemon')/c,Path('/usr/lib64')/c/c] if p.is_file() and os.access(p,os.X_OK)),None)
def session(name,dm,prefer=None,require_xorg=True):
    dirs=['xsessions'] if dm in ('lightdm','xdm') else [prefer or 'wayland-sessions','xsessions' if prefer!='xsessions' else 'wayland-sessions']
    for d in dict.fromkeys(dirs):
        for p in sorted((Path('/usr/share')/d).glob('*.desktop')):
            if not re.fullmatch(SESSION_PATTERNS[name],p.stem):continue
            if not securefile(p.resolve()):continue
            fields={k.strip():v.strip() for k,v in (l.split('=',1) for l in read(p).splitlines() if '=' in l)}
            try:cmd=shlex.split(fields.get('Exec',''))[0]
            except (ValueError,IndexError):continue
            if not executable(cmd) or (fields.get('TryExec') and not executable(fields['TryExec'])):continue
            comps=COMPONENTS[name].split()
            if name=='KDE':comps+=['startplasma-x11','kwin_x11'] if d=='xsessions' else ['startplasma-wayland','kwin_wayland']
            missing=[]
            for c in comps:
                if executable(c) or (c=='systemsettings' and executable('systemsettings5')):continue
                if c=='mate-settings-daemon' and shutil.which('dpkg-query'):
                    _,paths=query(['dpkg-query','-L','mate-settings-daemon'])
                    if any(x.startswith(('/usr/lib/','/usr/libexec/')) and x.endswith('/mate-settings-daemon') and os.path.isfile(x) and os.access(x,os.X_OK) for x in paths.splitlines()):continue
                missing.append(c)
            if require_xorg and d=='xsessions' and not executable('Xorg'):missing.append('Xorg')
            if missing:say('[AVISO] Sessão '+p.name+': faltam '+', '.join(missing));continue
            say('[OK] Sessão validada: '+str(p));return p.stem,d
    raise Failure('Nenhuma sessão com componentes essenciais confirmados para '+name)

def profile_choices(pm,name):
    p=PROFILES.get(pm.f,{}).get(name)
    if not p:raise Failure('Perfil não oferecido nos repositórios oficiais desta família.')
    base=list(p['base']);desk=list(p['desktop']);dm=p['dm'];extra=[]
    if pm.f=='zypper':
        base=['dbus-1|dbus' if package=='dbus' else package for package in base]
    if dm=='lightdm':
        base+= {'rpm':['xorg-x11-server-Xorg','xorg-x11-drv-libinput'],'pacman':['xorg-server','xf86-input-libinput'],'apk':['xorg-server','xf86-input-libinput'],'zypper':['xorg-x11-server'],'xbps':['xorg']}.get(pm.f,[])
    login=[dm,'lightdm-gtk-greeter|lightdm-gtk'] if dm=='lightdm' else [dm]
    if pm.f=='apk':login += [dm+'-openrc','dbus-openrc']
    if pm.f=='xbps' and dm=='sddm':base+=['xorg-minimal|xorg']
    if pm.f=='rpm':
        opt={'LXQt':['lxqt-x11-session'],'GNOME':['gnome-session-wayland-session'],'KDE':['plasma-workspace-wayland']}.get(name,[])
        extra=[x for x in opt if pm.installed(x) or pm.available(x)]
    choices=[(base+desk+login+extra,None)]
    if pm.f=='apt':
        if name=='KDE':
            order=['xsessions','wayland-sessions'] if pm.d.get('VERSION_ID','').startswith(('24.04','22.04','12')) else ['wayland-sessions','xsessions']
            choices=[]
            for meta in (['kde-standard'],['kde-plasma-desktop'],[]):
                for kind in order:
                    kw=['kwin-x11'] if kind=='xsessions' else ['kwin-wayland']
                    opts=['plasma-workspace-x11','plasma-x11-session'] if kind=='xsessions' else ['plasma-workspace-wayland']
                    optional=next((x for x in opts if pm.installed(x) or pm.available(x)),None)
                    choices.append((base+[x for x in desk if x!='kde-standard']+meta+kw+([optional] if optional else [])+login,kind))
        elif name=='GNOME':choices.append((base+'gnome-shell gnome-session|ubuntu-session gnome-settings-daemon nautilus gnome-control-center gnome-terminal|gnome-console gnome-keyring libpam-gnome-keyring gvfs gvfs-backends gsettings-desktop-schemas adwaita-icon-theme fonts-cantarell xdg-desktop-portal-gnome'.split()+login,None))
        else:
            core={'LXQt':'lxqt-core','Cinnamon':'cinnamon-core','MATE':'mate-desktop-environment-core'}.get(name)
            if core:choices.append((base+[core]+desk[1:]+login,None))
            choices.append((base+desk[1:]+login,None))
    return dm,choices

def lightdm_config(sess):
    if not re.fullmatch('[A-Za-z0-9_-]+',sess):raise Failure('Nome de sessão inválido.')
    greeter=next((p.stem for p in (Path('/usr/share/xgreeters/lightdm-gtk-greeter.desktop'),Path('/usr/share/xgreeters/lightdm-gtk.desktop')) if p.is_file()),None)
    if not greeter:raise Failure('Greeter GTK não confirmado.')
    d=rootdir('/etc/lightdm/lightdm.conf.d',True);atomic(d/'90-muda-amb-desktop.conf','[Seat:*]\ngreeter-session='+greeter+'\nuser-session='+sess+'\nallow-guest=false\n',0o644)

def dm_unit(dm):
    names=[dm+'.service']+(['gdm.service'] if dm=='gdm3' else ['gdm3.service'] if dm=='gdm' else [])
    for name in names:
        for folder in ('/etc/systemd/system.control','/run/systemd/system.control','/run/systemd/transient','/run/systemd/generator.early','/etc/systemd/system','/run/systemd/system','/usr/local/lib/systemd/system','/usr/lib/systemd/system','/lib/systemd/system'):
            p=Path(folder)/name
            if not exists(p):continue
            r=p.resolve();allowed=('/usr/lib/systemd/system/','/lib/systemd/system/','/usr/local/lib/systemd/system/','/etc/systemd/system/')
            if not str(r).startswith(allowed) or not securefile(r) or r.stat().st_size==0 or folder.startswith('/run') or folder.endswith('.control'):raise Failure('Unidade temporária, mascarada ou insegura: '+str(p))
            if r.name not in names:raise Failure('Unidade incompatível: '+str(r))
            return r
    return None

def activate(pm,dm,sess,init):
    if init=='systemd':
        run(['systemctl','daemon-reload']);target=dm_unit(dm)
        if target is None:
            alt=Path('/usr/lib/X11/displaymanagers')/dm
            if pm.f=='zypper' and alt.is_file() and os.access(alt,os.X_OK):
                if dm=='lightdm':lightdm_config(sess)
                run(['update-alternatives','--set','default-displaymanager',alt]);run(['systemctl','daemon-reload']);run(['systemctl','enable','display-manager.service']);run(['systemctl','set-default','graphical.target']);return
            raise Failure('Unidade de login persistente não localizada: '+dm)
        d=rootdir('/etc/systemd/system');alias=d/'display-manager.service'
        if exists(alias) and (not alias.is_symlink() or alias.resolve()==Path('/dev/null')):raise Failure('Alias de login administrado/mascarado; alteração recusada.')
        for folder in ('/etc/systemd/system.control','/run/systemd/system.control','/run/systemd/transient','/run/systemd/generator.early'):
            if exists(Path(folder)/alias.name):raise Failure('Alias com precedência superior: '+folder)
        for folder in ('/etc/systemd/system','/run/systemd/system','/usr/lib/systemd/system','/lib/systemd/system'):
            for group in ('graphical.target.wants','graphical.target.requires','multi-user.target.wants','multi-user.target.requires'):
                for other in DMS:
                    p=Path(folder)/group/(other+'.service')
                    if exists(p) and p.resolve()!=target:raise Failure('Outro gerenciador habilitado diretamente: '+str(p))
        if 'LoadState=loaded' not in query(['systemctl','show','-p','LoadState',target.name])[1]:raise Failure('Unidade não carregável.')
        if dm=='lightdm':lightdm_config(sess)
        if pm.f=='apt':
            b=next((p for p in (Path('/usr/sbin')/dm,Path('/usr/bin')/dm) if p.is_file() and os.access(p,os.X_OK)),None)
            if not b:raise Failure('Executável de login ausente: '+dm)
            if shutil.which('debconf-set-selections'):run(['debconf-set-selections'],data=dm+' shared/default-x-display-manager select '+dm+'\n')
            rootdir('/etc/X11');atomic(Path('/etc/X11/default-display-manager'),str(b)+'\n',0o644)
        with tempfile.TemporaryDirectory(prefix='.muda-dm-',dir=d) as temp:
            link=Path(temp)/'link';link.symlink_to(target);os.replace(link,alias)
        run(['systemctl','daemon-reload']);run(['systemctl','set-default','graphical.target'])
        if alias.resolve()!=target or query(['systemctl','get-default'])[1].strip()!='graphical.target':raise Failure('Boot gráfico não confirmado.')
    elif init=='openrc':
        if not all(os.access('/etc/init.d/'+x,os.X_OK) for x in (dm,'dbus')):raise Failure('Serviços OpenRC ausentes.')
        if dm=='lightdm':lightdm_config(sess)
        for x in DMS:
            if x!=dm and exists(Path('/etc/runlevels/default')/x):run(['rc-update','del',x,'default'])
        for x in ['dbus']+(['elogind'] if os.access('/etc/init.d/elogind',os.X_OK) else [])+[dm]:run(['rc-update','add',x,'default'])
    elif init=='runit':
        d=rootdir('/etc/runit/runsvdir/default')
        for x in DMS:
            if x!=dm and exists(d/x):raise Failure('Runit: '+x+' já está habilitado. A ativação de '+dm+' não foi confirmada.')
        if dm=='lightdm':lightdm_config(sess)
        for x in ('dbus',dm):
            target=rootdir(Path('/etc/sv')/x)
            if not exists(d/x):(d/x).symlink_to(target)
            if (d/x).resolve()!=target:raise Failure('Serviço runit não confirmado.')
    elif init=='sysv' and pm.f=='slackware':
        if not os.access('/etc/rc.d/rc.4',os.X_OK) or dm not in read('/etc/rc.d/rc.4'):raise Failure('rc.4 incompatível.')
        p=Path('/etc/inittab');old=read(p);new,n=re.subn(r'^id:[0-6]:initdefault:', 'id:4:initdefault:',old,flags=re.M)
        if n!=1:raise Failure('inittab sem entrada única de runlevel.')
        atomic(p,new+'\n',0o644)
    else:raise Failure('Init não implementado para alteração do boot.')
    say('[OK] Configuração do próximo login concluída; não foi solicitado restart do serviço.')

def swap(pm,num):
    prevent_pending()
    if recovery():raise Failure('Modo recovery: instalação recusada.')
    init=init_system()
    if not (init=='systemd' or (init,pm.f) in [('openrc','apk'),('runit','xbps'),('sysv','slackware')]):raise Failure('Combinação de init sem implementação de boot.')
    if pm.f=='apt':
        owners=apt_owners()
        if owners:raise Failure('APT/DPKG ocupado por PID(s): '+', '.join(map(str,sorted(owners)))+'. Aguarde o gerenciador de pacotes terminar e tente novamente.')
    else:
        active=package_processes()
        blockers=[str(pid) for pid,info in active.items() if info[3]!='packagekitd']
        if blockers:raise Failure('Processos de pacotes ativos: '+', '.join(blockers)+'. Aguarde o gerenciador de pacotes terminar e tente novamente.')
    name=NAMES[num-1]
    say('[INFO] Ambiente: '+name+' | Gerenciador: '+pm.m)
    tools(pm);pm.consistency()
    selected=None
    for turn in range(2):
        dm,choices=profile_choices(pm,name)
        for groups,prefer in choices:
            pending,bad=pm.resolve(groups)
            if bad:continue
            for rec in (True,False) if pm.f=='apt' else (True,):
                if pm.simulate(pending,rec):selected=(pending,rec,prefer);break
            if selected:break
        if selected:break
        if turn==0:pm.refresh()
    if selected is None:
        raise Failure('Perfil de '+name+' indisponível para '+pm.m+'. Consulte acima os pacotes ausentes ou os conflitos da simulação.')
    say('[OK] Perfil de '+name+' selecionado. '+str(len(selected[0]))+' pacote(s) direto(s) a instalar.')
    if pm.f=='apt' and shutil.which('debconf-set-selections'):
        old=Path(read('/etc/X11/default-display-manager')).name
        if old in DMS:run(['debconf-set-selections'],data=old+' shared/default-x-display-manager select '+old+'\n')
    flag('reboot-bloqueado');os.sync()
    if selected[0]:say('[ETAPA] Instalando pacotes do ambiente')
    pm.install(selected[0],selected[1])
    if pm.f=='rpm' and name=='LXQt' and not Path('/usr/share/xsessions/lxqt.desktop').is_file() and pm.available('lxqt-x11-session') and not pm.installed('lxqt-x11-session'):pm.requirements(['lxqt-x11-session'])
    if pm.f=='rpm' and name=='KDE' and not executable('startplasma-wayland') and not executable('startplasma-x11'):
        extra=next((x for x in ('plasma-workspace-wayland','plasma-workspace-x11') if pm.available(x) or pm.installed(x)),None)
        if extra:pm.requirements([extra])
    say('[ETAPA] Conferindo a sessão gráfica')
    sess,kind=session(name,dm,selected[2],require_xorg=False)
    if kind=='xsessions' and not executable('Xorg'):
        pm.requirements({'apt':['xserver-xorg'],'rpm':['xorg-x11-server-Xorg','xorg-x11-drv-libinput'],'pacman':['xorg-server','xf86-input-libinput'],'apk':['xorg-server','xf86-input-libinput'],'zypper':['xorg-x11-server'],'xbps':['xorg'],'slackware':['xorg-server']}[pm.f])
    sess,kind=session(name,dm,selected[2])
    say('[ETAPA] Configurando o próximo login')
    activate(pm,dm,sess,init)
    atomic(STATE/'proxima-sessao.txt',sess+'\n',0o644);atomic(STATE/'proximo-dm.txt',dm+'\n',0o644);clear(STATE/'aguarda-validacao-grafica');clear(STATE/'reboot-bloqueado');say('[OK] '+name+' preparado para o próximo login.')

def duplicates():
    prevent_pending();count=0
    for folder in ('/usr/share/xsessions','/usr/share/wayland-sessions'):
        d=Path(folder)
        if not d.is_dir():continue
        rootdir(d)
        for p in sorted(d.glob('*.desktop')):
            if not p.is_symlink():continue
            r=p.resolve()
            if r.parent==d and r.suffix=='.desktop' and securefile(r) and r!=p:
                if p.lstat().st_uid!=0:raise Failure('Link de sessão não pertence a root: '+str(p))
                p.unlink();count+=1;say('[OK] Link duplicado removido: '+str(p))
    say('[INFO] Duplicatas simbólicas removidas: '+str(count))


APT_LOCKS=('/var/lib/dpkg/lock-frontend','/var/lib/dpkg/lock','/var/lib/apt/lists/lock','/var/cache/apt/archives/lock')
PKG_NAMES={'apt','apt-get','aptitude','dpkg','unattended-upgr','unattended-upgrade','packagekitd','dnf','dnf5','yum','rpm','pacman','zypper','apk','xbps-install','slackpkg','installpkg','upgradepkg','removepkg'}

def process_info(pid):
    try:
        raw=Path('/proc/%d/stat'%pid).read_text(); fields=raw.rsplit(')',1)[1].split()
        return (int(fields[1]),fields[19],os.readlink('/proc/%d/exe'%pid),Path('/proc/%d/comm'%pid).read_text().strip())
    except (OSError,ValueError,IndexError):return None

def apt_owners():
    keys={}
    for path in APT_LOCKS:
        try:
            st=os.stat(path,follow_symlinks=False)
            if stat.S_ISREG(st.st_mode):keys[(os.major(st.st_dev),os.minor(st.st_dev),st.st_ino)]=path
        except FileNotFoundError:continue
    owners={}
    for line in Path('/proc/locks').read_text().splitlines():
        a=line.split()
        if len(a)<8 or a[1]!='POSIX' or a[3]!='WRITE':continue
        try:
            maj,minor,ino=a[5].split(':');key=(int(maj,16),int(minor,16),int(ino));pid=int(a[4])
        except ValueError:continue
        if key in keys and pid>0:owners.setdefault(pid,[]).append(keys[key])
    return owners

def package_processes():
    found={}
    for p in Path('/proc').iterdir():
        if not p.name.isdigit():continue
        info=process_info(int(p.name))
        if info and (info[3] in PKG_NAMES or Path(info[2]).name in PKG_NAMES):found[int(p.name)]=info
    return found

def main():
    parser=argparse.ArgumentParser(description='Motor nativo MUDA-AMB Desktop')
    parser.add_argument('operation',choices=['inventory','prepare','prepare-skip','swap','duplicates','catalog','verify','restore','prune','reboot','scan','check-tools']);parser.add_argument('argument',nargs='?')
    a=parser.parse_args();op=a.operation
    stages={
        'inventory':'Lendo o inventário','prepare':'Conferindo o sistema','prepare-skip':'Conferindo o sistema',
        'swap':'Verificando ambiente e dependências','duplicates':'Conferindo entradas de sessão',
        'catalog':'Listando backups','verify':'Selecionando backup','restore':'Conferindo modo de recuperação',
        'prune':'Verificando backups anteriores','reboot':'Verificando reinicialização','scan':'Varrendo o sistema',
    }
    if op in stages:say('[ETAPA] '+stages[op])
    if op=='inventory':inventory();return
    if op=='check-tools':
        if not all(tool_ok(t) for t in TOOLS):raise Failure('Ferramentas a preparar.')
        return
    if op in ('prepare-skip','scan') and os.geteuid()!=0:
        if not all(tool_ok(t) for t in TOOLS):raise Failure('Dependências ausentes; autorização administrativa necessária.')
        inventory();say('[OK] Ferramentas presentes. Nenhum novo backup criado.');return
    with state_lock():
        if op=='catalog':catalog();return
        if op=='verify':verify(choose(a.argument));return
        if op=='prune':prune();return
        if op=='duplicates':duplicates();return
        if op=='reboot':
            prevent_pending()
            if init_system() not in ('systemd','openrc','runit','sysv'):raise Failure('Init não confirmado para reboot.')
            say('[INFO] Reinicialização autorizada; salve seus trabalhos.');os.sync();run(['systemctl','reboot'] if init_system()=='systemd' else ['reboot']);return
        if op=='restore':restore(Packages(allow_missing=True),a.argument);return
        pm=Packages()
        prevent_pending()
        if recovery():raise Failure('Modo recovery: somente consulta e restauração são permitidas.')
        if op in ('prepare','prepare-skip','scan'):
            inventory();tools(pm)
            if op=='prepare':backup(pm)
            else:say('[OK] Preparação sem novo backup. Pontos anteriores preservados.')
            return
        if op=='swap':
            if a.argument not in ('1','2','3','4','5','6'):raise Failure('Menu inválido.')
            swap(pm,int(a.argument));return

if __name__=='__main__':
    try:main()
    except (Failure,OSError,ValueError,subprocess.SubprocessError,KeyboardInterrupt) as e:
        say('[ERRO] '+str(e or 'Operação interrompida.'));sys.exit(1)
__MUDA_NATIVE_PAYLOAD_0_09cdb1370288__

cat > "$stage/archive.py" <<'__MUDA_NATIVE_PAYLOAD_1_a97ae0fcc747__'
# MUDA-AMB Desktop | Everaldo Costa Silva | MIT
import os, sys, stat, tarfile, subprocess, re
mode, point, target = sys.argv[1:]
archive = os.path.join(point, 'sistema.tar.zst')
roots = open(os.path.join(point,'caminhos.lista'),encoding='utf-8',errors='surrogateescape').read().splitlines()
allowed = set("""/etc /usr /bin /sbin /lib /lib32 /lib64 /libx32 /boot /opt
/var/lib/dpkg /var/lib/apt /var/lib/rpm /var/lib/dnf /var/lib/dnf5 /var/lib/yum /var/lib/pacman /var/lib/PackageKit /var/lib/zypp /var/lib/xbps /var/db/xbps /var/lib/apk /var/cache/ldconfig /var/lib/systemd /var/lib/NetworkManager /var/lib/iwd /var/lib/dhcpcd /var/lib/dhcp /var/lib/connman /var/lib/wpa_supplicant /var/lib/AccountsService /var/lib/dbus /var/lib/polkit-1 /var/lib/lightdm /var/lib/gdm /var/lib/gdm3 /var/lib/sddm /var/lib/lxdm /var/lib/xdm /var/lib/alternatives /var/lib/xkb /var/lib/alsa /var/lib/upower /var/lib/bluetooth /var/lib/initramfs-tools /var/lib/ucf /var/cache/debconf /var/lib/dkms /var/lib/plymouth /var/lib/pam /var/lib/authselect /var/lib/usb_modeswitch /var/lib/nss /var/lib/rtkit /var/log/packages /var/log/scripts /var/log/removed_packages /var/log/removed_scripts /var/lib/pkgtools /var/lib/slackpkg""".split())
useritems = set(""".config .dmrc .xsession .xinitrc .profile .local/share/keyrings .local/share/kscreen .local/share/xfce4 .local/share/cinnamon .local/share/gnome-shell .local/share/plasma .local/share/mate""".split())
excluded = ('boot/efi','var/lib/dpkg/lock','var/lib/dpkg/lock-frontend','var/lib/apt/lists/lock','var/cache/apt/archives/lock','var/lib/systemd/coredump','var/lib/apt/lists/partial')

def safe_name(name):
    if name.startswith('/') or any(p in ('','..','.') for p in name.split('/')) or '\x00' in name:
        raise ValueError('Caminho inválido no arquivo: %r' % name)
    return name

def allowed_root(p):
    if p in allowed: return True
    parts = p.split('/',3)
    return len(parts)==4 and parts[1]=='home' and parts[2] not in ('','.','..') and parts[3] in useritems

def skip(name):
    return any(name == x or name.startswith(x+'/') for x in excluded)

def inventory():
    proc = subprocess.Popen(['zstd','-q','-d','-c','--',archive],stdout=subprocess.PIPE)
    entries = {}; hard = {}; metadata = {}
    try:
        with tarfile.open(fileobj=proc.stdout, mode='r|', bufsize=1024*1024, encoding='utf-8', errors='surrogateescape') as tf:
            for m in tf:
                name = safe_name(m.name.rstrip('/'))
                if skip(name) or not any(name==r or name.startswith(r+'/') for r in rootnames):
                    raise ValueError('Arquivo fora do escopo: %r' % name)
                if name in entries: raise ValueError('Entrada duplicada: %r' % name)
                if m.isdir(): kind='d'
                elif m.issym(): kind='s'
                elif m.islnk(): kind='h'; hard[name]=safe_name(m.linkname)
                elif m.isfile(): kind='f'
                elif m.isfifo(): kind='p'
                elif m.ischr() or m.isblk(): kind='v'
                else: raise ValueError('Tipo não reconhecido: %r' % name)
                entries[name]=kind
                metadata[name]=(m.uid,m.gid,m.mode & 0o7777,m.size,m.linkname if kind=='s' else '',m.mtime)
        while proc.stdout.read(1024*1024): pass
        if proc.wait(): raise ValueError('Zstandard não conseguiu ler todo o arquivo.')
    finally:
        proc.stdout.close()
        if proc.poll() is None: proc.terminate(); proc.wait()
    for r in rootnames:
        if r not in entries: raise ValueError('Raiz ausente no TAR: %r' % r)
    if any(entries.get(r)!='d' for r in ('etc','usr')): raise ValueError('Raízes etc e usr devem ser diretórios físicos.')
    for name,kind in entries.items():
        parent=name.rpartition('/')[0]
        while parent:
            if any(parent==r or parent.startswith(r+'/') for r in rootnames) and entries.get(parent)!='d':
                raise ValueError('Caminho intermediário ausente ou não é diretório: %r' % parent)
            parent=parent.rpartition('/')[0]
    for name, link in hard.items():
        if entries.get(link) not in ('f','h'): raise ValueError('Hardlink inválido: %r' % name)
        visited={name}
        while link in hard:
            if link in visited: raise ValueError('Ciclo de hardlinks')
            visited.add(link); link=hard[link]
    return entries,hard,metadata

def full(name): return os.path.join(target,name)

def physical_parent(name):
    p=os.path.dirname(full(name)); return os.path.realpath(p)==p

def check_mounts():
    with open('/proc/self/mountinfo',encoding='utf-8',errors='surrogateescape') as f:
        for line in f:
            mp=re.sub(r'\\([0-7]{3})',lambda m:chr(int(m.group(1),8)),line.split()[4])
            for r in rootnames:
                if mp.startswith(full(r)+'/'):
                    relative=os.path.relpath(mp,target)
                    if not skip(relative): raise ValueError('Montagem interna: %r' % mp)

def cleanup(name, dev, entries):
    if skip(name): return
    path=full(name)
    st=os.lstat(path)
    if st.st_dev!=dev: raise ValueError('Montagem inesperada: %r' % path)
    if stat.S_ISDIR(st.st_mode):
        with os.scandir(path) as it: children=[e.name for e in it]
        for child in children: cleanup(name+'/'+child,dev,entries)
        if name not in entries: os.rmdir(path)
    elif name not in entries and not stat.S_ISSOCK(st.st_mode): os.unlink(path)

try:
    if target != os.path.realpath(target) or not os.path.isdir(target): raise ValueError('Destino não físico')
    if len(roots)!=len(set(roots)) or not {'/etc','/usr'} <= set(roots): raise ValueError('Lista de raízes incompleta ou duplicada')
    for p in roots:
        if not p.startswith('/') or not allowed_root(p): raise ValueError('Raiz fora do escopo: %r' % p)
        safe_name(p[1:])
    rootnames=[p[1:] for p in roots]
    entries,hard,metadata=inventory()
    print('[OK] Arquivo compactado legível; %d entradas e escopo conferidos.' % len(entries),flush=True)
    if mode=='restaurar':
        check_mounts()
        for r in rootnames:
            if not physical_parent(r): raise ValueError('Diretório intermediário simbólico: %r' % r)
        if target=='/':
            with open('/var/lib/muda-amb-desktop/reboot-bloqueado','a'): pass
        print('[INFO] Extraindo os arquivos do backup...',flush=True)
        subprocess.run(['tar','--extract','--use-compress-program=zstd','--file',archive,'--directory',target,'--numeric-owner','--same-owner','--same-permissions','--acls','--xattrs','--xattrs-include=*','--selinux','--delay-directory-restore'],check=True)
        check_mounts()
        for r in rootnames:
            if not physical_parent(r): raise ValueError('Diretório intermediário alterado: %r' % r)
            print('[INFO] Ajustando /'+r+' ao conteúdo do backup...',flush=True)
            cleanup(r,os.lstat(full(r)).st_dev,entries)
        for n in sorted((n for n,k in entries.items() if k=='d'),key=lambda n:n.count('/'),reverse=True):
            stamp=metadata[n][5]
            st=os.stat(full(n),follow_symlinks=False)
            os.utime(full(n),ns=(st.st_atime_ns,int(stamp*1000000000)),follow_symlinks=False)
        print('[INFO] Conferindo a estrutura restaurada...',flush=True)
        for n,kind in entries.items():
            if not physical_parent(n): raise ValueError('Diretório intermediário simbólico após restauração: %r' % n)
            st=os.lstat(full(n))
            checks={'d':stat.S_ISDIR,'s':stat.S_ISLNK,'h':stat.S_ISREG,'f':stat.S_ISREG,'p':stat.S_ISFIFO,'v':lambda x:stat.S_ISCHR(x) or stat.S_ISBLK(x)}
            if not checks[kind](st.st_mode): raise ValueError('Tipo divergente: %r' % n)
            uid,gid,permissions,size,link,stamp=metadata[n]
            if (st.st_uid,st.st_gid)!=(uid,gid) or (kind!='s' and stat.S_IMODE(st.st_mode)!=permissions):
                raise ValueError('Proprietário ou permissão divergente: %r' % n)
            if kind=='f' and st.st_size!=size: raise ValueError('Tamanho divergente: %r' % n)
            if kind=='s' and os.readlink(full(n))!=link: raise ValueError('Link simbólico divergente: %r' % n)
            if kind=='h' and not os.path.samestat(st,os.lstat(full(hard[n]))): raise ValueError('Hardlink divergente: %r' % n)
        print('[OK] Arquivos restaurados e estrutura conferida, sem hashes.',flush=True)
    elif mode!='conferir': raise ValueError('Modo inválido')
except (OSError,ValueError,tarfile.TarError,subprocess.CalledProcessError) as exc:
    print('[ERRO] Recuperação TAR: %s' % exc,file=sys.stderr,flush=True)
    sys.exit(1)
__MUDA_NATIVE_PAYLOAD_1_a97ae0fcc747__

cat > "$stage/compress.py" <<'__MUDA_NATIVE_PAYLOAD_2_9c124f7a9678__'
# MUDA-AMB Desktop | Everaldo Costa Silva | MIT
import os, sys, subprocess, threading, time, signal
path, reserve, estimate = sys.argv[1], int(sys.argv[2])*1024, max(1,int(sys.argv[3]))
args = sys.argv[4:]
chunk = 1024*1024
raw = 0
written = 0
errors = []
source = compressor = worker = reporter = None
done = threading.Event()

def interrupted(signum, frame):
    raise KeyboardInterrupt()

signal.signal(signal.SIGTERM,interrupted)
signal.signal(signal.SIGHUP,interrupted)

def available():
    v = os.statvfs(os.path.dirname(path))
    return v.f_bavail*v.f_frsize

def feed():
    global raw
    try:
        with source.stdout, compressor.stdin:
            while True:
                data = source.stdout.read(chunk)
                if not data: break
                compressor.stdin.write(data)
                raw += len(data)
    except (OSError, ValueError) as exc:
        errors.append(str(exc))

def report():
    previous = None
    while not done.wait(0.5):
        state = (min(99, raw*100//estimate), written//1048576)
        if state != previous:
            print('[INFO] Progresso backup: compactacao %d%% | %.1f MiB gravados.' % (state[0], written/1048576), flush=True)
            previous = state

try:
    with open(path, 'xb', buffering=0) as out:
        source = subprocess.Popen(['tar','--format=pax','--acls','--xattrs','--xattrs-include=*','--selinux','--sparse','--one-file-system','-cf','-','-C','/']+args, stdout=subprocess.PIPE)
        compressor = subprocess.Popen(['zstd','-q','-1','-T1','-c'], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        worker = threading.Thread(target=feed, daemon=True)
        worker.start()
        reporter = threading.Thread(target=report, daemon=True)
        reporter.start()
        with compressor.stdout:
            while True:
                data = compressor.stdout.read(chunk)
                if not data: break
                if available() < reserve + len(data) + 65536:
                    raise OSError('Reserva de espaço atingida; compactação interrompida.')
                view = memoryview(data)
                while view:
                    n = out.write(view)
                    if not n: raise OSError('Gravação incompleta')
                    view = view[n:]; written += n
        worker.join()
        rc_tar, rc_zstd = source.wait(), compressor.wait()
        if errors or rc_tar or rc_zstd or not written:
            raise OSError('TAR/Zstandard incompleto: tar=%s zstd=%s %s' % (rc_tar,rc_zstd,'; '.join(errors)))
        os.fsync(out.fileno())
        if available() < reserve: raise OSError('Reserva de disco atingida.')
        done.set(); reporter.join()
        print('[INFO] Progresso backup: compactacao 100%% | %.1f MiB gravados.' % (written/1048576),flush=True)
except (OSError, ValueError, KeyboardInterrupt) as exc:
    print('[ERRO] Compactação: %s' % exc,file=sys.stderr,flush=True)
    sys.exit(1)
finally:
    done.set()
    if reporter is not None: reporter.join(timeout=2)
    for proc in (source, compressor):
        if proc is not None and proc.poll() is None: proc.terminate()
    for proc in (source, compressor):
        if proc is not None:
            try: proc.wait(timeout=5)
            except subprocess.TimeoutExpired: proc.kill(); proc.wait()
    if worker is not None: worker.join(timeout=5)
__MUDA_NATIVE_PAYLOAD_2_9c124f7a9678__

cat > "$stage/desktop.py" <<'__MUDA_NATIVE_PAYLOAD_3_6cce37788abe__'
#!/usr/bin/python3
# MUDA-AMB Desktop | Everaldo Costa Silva | MIT
"""Interface gráfica independente. Operações: engine.py; relatórios: runner.py."""
import csv, datetime, html, io, json, os, pwd, re, stat, subprocess, sys, tempfile, threading, unicodedata, uuid, shutil
from html.parser import HTMLParser
from pathlib import Path
if os.geteuid()==0:sys.exit('Execute o aplicativo como usuário comum.')
import gi
gi.require_version('Gtk','3.0');gi.require_version('Vte','2.91')
from gi.repository import Gtk,Gdk,GLib,Gio,Pango,Vte
APP=Path(__file__).resolve().parent
HOME=Path(pwd.getpwuid(os.getuid()).pw_dir)
DATA=HOME/'.local/share/muda-amb-native';REPORTS=DATA/'relatorios';PREF=DATA/'aparencia.json'
ENGINE=Path('/usr/local/libexec/muda-amb-desktop/current/engine.py');STATE=Path('/var/lib/muda-amb-desktop')
MENU=[(int(n),s) for n,s in (l.split('\t',1) for l in (APP/'menus.tsv').read_text(encoding='utf-8').splitlines())]
NAMES=['LXQt','GNOME','KDE Plasma','Cinnamon','XFCE','MATE']
MENU_TITLES=dict(MENU)
UI_REVISION='Versão final'
DOCUMENTATION_URL='https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/MUDA-AMB-Desktop-Manual.pdf'
PROGRESS_STAGES={
    'swap':('Verificando ambiente e dependências','Instalando pacotes do ambiente','Conferindo a sessão gráfica','Configurando o próximo login','Gerando relatórios'),
    'prepare':('Conferindo o sistema','Compactando arquivos do backup','Conferindo o backup gravado','Gerando relatórios'),
    'restore':('Conferindo modo de recuperação','Verificando a integridade do backup','Aguardando confirmação no console','Restaurando os arquivos do sistema','Gerando relatórios'),
}
ACCENT=['#11b8c5','#d75bc0','#4f8fff','#f79a44','#4eaf70','#a18bff']
THEMES={
'Normal':dict(bg='#eaf0f8',panel='#ffffff',text='#15243b',muted='#536783',border='#ccd8e8',hover='#e5effe',focus='#175dcc',brand1='#b92e1c',brand2='#f18a28',accent='#145ec3',on='#ffffff',warn='#97460a'),
'Dark Mode':dict(bg='#101722',panel='#1b2738',text='#eef4fb',muted='#aebdd1',border='#344760',hover='#263b54',focus='#75adff',brand1='#a83226',brand2='#de691b',accent='#70aaff',on='#0c1624',warn='#ffb56a'),
'Monocromático':dict(bg='#e5e5e5',panel='#ffffff',text='#171717',muted='#505050',border='#9b9b9b',hover='#d6d6d6',focus='#111111',brand1='#202020',brand2='#555555',accent='#303030',on='#ffffff',warn='#111111')}

THEMES['Dark Monocromático']=dict(bg='#141414',panel='#222222',text='#f5f5f5',muted='#c2c2c2',border='#777777',hover='#383838',focus='#eeeeee',brand1='#171717',brand2='#454545',accent='#dddddd',on='#171717',warn='#eeeeee')

def css(t):
    base = """window, dialog, messagedialog, #shell, .background {background-color:%(bg)s;color:%(text)s;font-family:"Cantarell","Noto Sans","Liberation Sans",sans-serif;font-size:14px;} label {color:%(text)s;} .title {font-size:23px;font-weight:bold;} .section {font-size:16px;font-weight:bold;} .muted {color:%(muted)s;font-size:12px;} .small {font-size:11px;} #brand {background-image:linear-gradient(to right,%(brand1)s,%(brand2)s);padding:15px 22px;} #brand label {color:#ffffff;} #brand .title {font-size:29px;} #brand button label, #brand combobox label {color:%(text)s;} #rail,#footer,#toolbar {background-color:%(panel)s;padding:12px;} #rail {border-right:1px solid %(border)s;} #footer {border-top:2px solid %(accent)s;} .card {background-color:%(panel)s;border:1px solid %(border)s;border-radius:10px;padding:12px;} button {background-image:none;background-color:%(panel)s;border:1px solid %(border)s;border-radius:6px;color:%(text)s;padding:7px 10px;box-shadow:none;} button label {color:%(text)s;} button:hover {background-color:%(hover)s;border-color:%(focus)s;} button:focus {border-color:%(focus)s;} button.primary, button.active-nav {background-color:%(accent)s;border-color:%(accent)s;} button.primary label, button.active-nav label {color:%(on)s;font-weight:bold;} button.menu {padding:9px 10px;} button.menu label {color:%(text)s;} button:disabled {opacity:0.65;} .num {font-size:14px;font-weight:bold;} .warning {color:%(warn)s;font-weight:bold;} entry, searchentry, combobox button, textview, textview text, treeview, list, listbox, menu, menuitem, popover, .view, viewport, dialog box, messagedialog box {background-color:%(panel)s;color:%(text)s;border-color:%(border)s;} dialog label, messagedialog label, menuitem label, popover label {color:%(text)s;} entry selection, textview text selection, treeview:selected, treeview.view:selected {background-color:%(accent)s;color:%(on)s;} menuitem:hover, row:hover {background-color:%(hover)s;color:%(text)s;} menuitem:disabled, label:disabled {color:%(muted)s;} entry placeholder {color:%(muted)s;} .badge {font-size:11px;font-weight:bold;} separator {background-color:%(border)s;} progressbar trough {background-color:%(border)s;} progressbar progress {background-color:%(accent)s;} progressbar text {color:%(text)s;} tooltip, tooltip label {background-color:%(panel)s;color:%(text)s;} headerbar, titlebar {background-image:none;background-color:%(panel)s;color:%(text)s;}"""%t

    mono=t is THEMES['Monocromático'] or t is THEMES['Dark Monocromático']
    dark=t is THEMES['Dark Mode'] or t is THEMES['Dark Monocromático']
    colors=['#16a6ad','#b744a0','#397de1','#d87524','#299b55','#8062d5'] if not mono else ['#555555']*6
    green=('#82efb0' if dark else '#146338') if not mono else t['text']
    warning=t['warn']; extra="""
    #brand {padding:17px 22px;border-bottom:5px solid %(accent)s;}
    #brand .brand-name {font-size:38px;font-weight:900;color:#ffffff;}
    #brand .brand-kicker {font-size:11px;font-weight:bold;color:#ffffff;}
    #brand .brand-sub {font-size:13px;font-weight:bold;color:#ffffff;}
    .section {font-size:17px;color:%(accent)s;font-weight:bold;}
    .card {border-width:2px;border-radius:12px;padding:13px;}
    .steps-panel {border-top:4px solid %(accent)s;}
    .alert-panel {border-left:5px solid %(warn)s;}
    .summary-strip,.state-chip {background-color:%(hover)s;color:%(text)s;border-radius:6px;padding:8px;font-weight:bold;}
    .footer-tag {color:%(accent)s;font-size:11px;font-weight:bold;}
    #rail button.nav {padding:12px 9px;border-left:4px solid %(border)s;}
    #rail button.active-nav {border-left-color:%(focus)s;}
    button.menu {border-width:2px;padding:11px 12px;border-radius:10px;}
    button.menu:hover {background-color:%(hover)s;}
    button.menu .num {font-weight:bold;}
    button.secondary-action {border:2px solid %(accent)s;}
    dialog, messagedialog, dialog .dialog-vbox, dialog .dialog-action-area, messagedialog .message-area {background-color:%(panel)s;color:%(text)s;}
    dialog label, messagedialog label, dialog entry, dialog button label {color:%(text)s;}
    dialog button.primary label {color:%(on)s;}
    treeview header button {background-color:%(hover)s;color:%(text)s;}
    treeview header button label {color:%(text)s;}
    .status-missing {color:%(muted)s;}
    """%t
    extra+=' .status-live {color:'+green+';font-weight:bold;} .status-ready {color:'+t['accent']+';}'
    for i,c in enumerate(colors):extra+=' button.env-%d, .step-%d {border-left:5px solid %s;}'%(i,i,c)
    for n in range(7,17):extra+=' button.action-%d {border-left:4px solid %s;}'%(n,warning if n in (9,14,15) else colors[(n-7)%6])
    extra+="""
    .compact #brand {padding:7px 12px;border-bottom-width:3px;}
    .compact #brand .brand-name {font-size:29px;}
    .compact #brand .brand-sub {font-size:11px;}
    .compact #rail,.compact #footer {padding:6px;}
    .compact #rail button.nav {padding:7px 5px;}
    .compact .card {padding:8px;}
    .compact button.menu {padding:7px 8px;}
    .compact .state-chip,.compact .summary-strip {padding:5px;}
    """
    extra += """
    .page-heading {background-color:%(panel)s;border-radius:10px;border-left:6px solid %(accent)s;padding:10px 14px;color:%(text)s;}
    .panel-heading {background-color:%(hover)s;border-radius:6px;padding:8px 11px;color:%(text)s;font-size:16px;font-weight:bold;}
    .card {border-color:%(border)s;border-top:3px solid %(accent)s;padding:12px;}
    .muted {font-size:13px;}
    .card-detail {color:%(text)s;font-size:12px;}
    .number-chip {background-color:%(accent)s;color:%(on)s;font-weight:bold;border-radius:5px;padding:4px 8px;}
    button.menu .number-chip {color:%(on)s;}
    .menu-title {font-size:15px;font-weight:bold;color:%(text)s;}
    .badge {background-color:%(hover)s;border-radius:5px;padding:4px 8px;}
    .report-tools {border-top:4px solid %(accent)s;}
    .report-frame {border:2px solid %(border)s;border-radius:8px;padding:6px;background-color:%(panel)s;}
    .report-frame textview text {color:%(text)s;background-color:%(panel)s;}
    treeview header button {font-weight:bold;border-bottom:3px solid %(accent)s;}
    progressbar trough {min-height:12px;border-radius:6px;}
    progressbar progress {min-height:12px;border-radius:6px;}
    #footer {border-top:3px solid %(accent)s;}
    #rail .panel-heading {font-size:12px;}
    .compact .page-heading {padding:6px 9px;}
    .compact .panel-heading {padding:5px 8px;}
    .compact .menu-title {font-size:14px;}
    """ % t
    for i,c in enumerate(colors):
        extra += ' button.env-%d {border-top:3px solid %s;border-left:5px solid %s;} button.env-%d .number-chip {background-color:%s;color:#ffffff;}'%(i,c,c,i,(['#076972','#922775','#2258ae','#9c4c0a','#17623a','#5940a0'] if not mono else ['#444444']*6)[i])
    strong = '#424242' if mono else ('#244f85' if dark else '#16477c')
    outline = '#777777' if mono else ('#6487ae' if dark else '#809dbd')
    extra += """
    .page-heading {background-image:none;background-color:%(strong)s;color:#ffffff;border:0;border-radius:7px;padding:10px 14px;font-size:23px;font-weight:bold;}
    .panel-heading {background-image:none;background-color:%(strong)s;color:#ffffff;border-radius:5px;padding:8px 12px;font-size:16px;font-weight:bold;}
    .card,.report-frame {background-color:%(panel)s;border:2px solid %(outline)s;border-top:3px solid %(accent)s;border-radius:9px;padding:10px;}
    .menu-group {background-color:%(panel)s;border:2px solid %(outline)s;border-radius:9px;padding:9px;}
    button.menu {background-color:%(bg)s;border:2px solid %(outline)s;border-radius:7px;padding:8px 9px;}
    button.menu:hover {background-color:%(hover)s;border-color:%(focus)s;}
    button.menu:focus {border-color:%(focus)s;box-shadow:inset 0 0 0 1px %(focus)s;}
    button.menu .menu-title {font-size:15px;font-weight:bold;color:%(text)s;}
    .number-chip {min-width:26px;padding:5px 5px;}
    .choice-bar {background-color:%(panel)s;border:2px solid %(outline)s;border-radius:7px;padding:8px;}
    .choice-bar entry {font-size:16px;font-weight:bold;border:2px solid %(outline)s;}
    .choice-bar entry:focus {border-color:%(focus)s;}
    #rail {border-right:2px solid %(outline)s;}
    #rail .panel-heading {font-size:13px;}
    dialog .panel-heading {color:#ffffff;}
    .compact .card,.compact .report-frame,.compact .menu-group {padding:7px;}
    .compact .panel-heading {padding:6px 9px;}
    .compact button.menu {padding:6px 7px;}
    """ % dict(t,strong=strong,outline=outline)
    for i,c in enumerate(colors):
        extra += ' button.env-%d {border-left:6px solid %s;} '%(i,c)
    for n in range(7,17):
        extra += ' button.action-%d {border-left:5px solid %s;} '%(n,warning if n in (9,14,15) else strong)
    extra += """
    #brand {padding:10px 18px;}
    #brand .brand-name {font-family:"Cantarell","Noto Sans","Liberation Sans",sans-serif;font-size:36px;font-weight:800;}
    #brand .brand-sub {font-size:13px;font-weight:normal;}
    #brand .brand-kicker {font-size:12px;font-weight:bold;}
    #rail {background-color:%(bg)s;padding:10px;}
    #rail button.nav {font-weight:bold;border-radius:7px;border-left:4px solid %(accent)s;}
    #rail button.active-nav {background-color:%(accent)s;color:%(on)s;}
    #rail button.active-nav label {color:%(on)s;}
    .main-menu-heading {background-color:%(strong)s;color:#ffffff;font-size:21px;font-weight:800;padding:12px;border-radius:7px;}
    .menu-group {padding:10px;border-width:2px;}
    .menu-title {font-size:14px;}
    .compact .main-menu-heading {padding:7px;font-size:18px;}
    .compact .menu-group {padding:6px;}
    .compact button.menu {padding:4px 6px;}
    .compact .number-chip {padding:3px 4px;}
    combobox, combobox box, combobox button, combobox button label, combobox cellview, menu, menuitem, menuitem label, menu cellview, popover, popover label {color:%(text)s;background-color:%(panel)s;}
    combobox button {background-image:none;border:2px solid %(outline)s;}
    menuitem:hover, menuitem:hover label, menuitem:hover cellview {color:%(on)s;background-color:%(accent)s;}
    .reading-index {background-color:%(panel)s;border:2px solid %(outline)s;border-radius:7px;padding:8px;}
    .reading-view {font-size:14px;}
    .theme-selector cellview, .theme-selector button cellview {color:%(text)s;background-color:%(panel)s;}
    menuitem:selected, menuitem:selected label, menuitem:selected cellview {color:%(on)s;background-color:%(accent)s;}
    .compact #brand .brand-name {font-size:28px;}
    .compact #brand .brand-sub {font-size:11px;}
    .report-selected {background-color:%(hover)s;color:%(text)s;padding:7px;border-radius:5px;font-weight:bold;}
    """ % dict(t,strong=strong,outline=outline)
    extra += """
    .prep-dialog, .prep-dialog box, .prep-dialog viewport, .prep-dialog .background {background-color:#f4f7fc;color:#142c45;}
    .prep-dialog label {color:#142c45;}
    .prep-dialog .card {background-color:#ffffff;border:2px solid #6691b8;border-radius:12px;padding:12px;}
    .prep-dialog .card box {background-color:#ffffff;}
    .prep-dialog .panel-heading {background-color:#174b80;color:#ffffff;}
    .prep-dialog button.primary {background-color:#087852;border-color:#087852;}
    .prep-dialog button.secondary-action {background-color:#b84b12;border-color:#b84b12;}
    .prep-dialog button.primary label,.prep-dialog button.secondary-action label {color:#ffffff;font-weight:bold;}
    .prep-dialog .warning {color:#9b3510;font-weight:bold;}
    .prep-dialog .dialog-action-area button {background-color:#e3edf7;color:#142c45;}
    .prep-dialog .dialog-action-area button label {color:#142c45;}
    .prep-dialog headerbar,.prep-dialog titlebar {background-color:#174b80;color:#ffffff;}
    .prep-dialog headerbar label,.prep-dialog titlebar label {color:#ffffff;}
    .op-summary {padding:12px;border-radius:9px;border:2px solid %(accent)s;background-color:%(panel)s;}
    .op-good {color:%(text)s;background-color:%(hover)s;font-weight:bold;padding:8px;}
    .op-fail {color:%(warn)s;background-color:%(panel)s;font-weight:bold;padding:8px;}
    """ % t
    strong = ('#343434' if mono else '#223a68' if dark else '#233c70')
    extra += """
    #shell {font-family:"Cantarell","Noto Sans","Liberation Sans",sans-serif;font-size:14px;}
    #shell #brand {background-color:%(strong)s;background-image:none;border-bottom:3px solid %(accent)s;}
    #shell .title,#shell .page-heading {font-weight:800;font-size:22px;}
    #shell .panel-heading {font-size:15px;font-weight:700;padding:5px 8px;}
    #shell .card,#shell .report-frame {border:1px solid %(border)s;border-radius:9px;padding:7px;}
    #shell #brand {padding:15px 18px;}
    #shell #brand .brand-name {font-size:40px;}
    #shell #rail,#shell #footer {padding:6px 8px;}
    #shell #rail button.nav {padding:6px;}
    #shell button.menu {padding:5px 6px;}
    #shell .main-menu-heading {padding:7px;font-size:20px;}
    #shell .menu-group,#shell .choice-bar {padding:6px;}
    #shell.compact #brand {padding:10px 14px;}
    #shell.compact #brand .brand-name {font-size:34px;}
    #shell.compact button.menu {padding:3px 5px;}
    #shell.compact .panel-heading {padding:3px 6px;}
    #shell.compact #brand .brand-kicker {font-size:11px;}
    #shell.compact #footer .state-chip {padding:3px 5px;}
    #shell.compact button,#shell.compact entry {min-height:0;padding:4px 6px;}
    #shell.compact button.menu {min-height:0;padding:3px 5px;}
    #shell.compact .number-chip {padding:2px 4px;}
    #shell.compact .main-menu-heading {padding:4px;font-size:18px;}
    #shell.compact .summary-strip {padding:4px;}
    #shell.compact .title {font-size:20px;}
    #shell .steps-panel,#shell .report-tools {border-top:3px solid %(accent)s;}
    #shell .alert-panel {border-left:4px solid %(warn)s;}
    #shell .card-detail,#shell .muted {font-size:13px;}
    #shell #rail button.nav {border-left-color:%(border)s;}
    #shell #rail button.active-nav {border-left-color:%(accent)s;}
    #shell #rail button.active-nav label {color:%(on)s;}
    #shell .report-selected {font-size:14px;border-left:3px solid %(accent)s;}
    #shell treeview:selected,#shell treeview.view:selected {background-color:%(accent)s;color:%(on)s;}
    #shell #footer progressbar trough,#shell #footer progressbar progress {min-height:7px;border-radius:4px;}
    #shell #footer progressbar text {font-size:12px;font-weight:700;}
    #shell .report-controls {padding:6px 8px;border:1px solid %(border)s;border-radius:7px;background-color:%(panel)s;}
    #shell .report-list treeview header button {border-bottom:1px solid %(border)s;}
    #shell .report-list treeview {font-size:13px;}
    #shell .report-identity {font-size:13px;}
    """ % dict(t,strong=strong)
    return base+extra

def label(s='',style=None,wrap=False):
    l=Gtk.Label(label=s,xalign=0);l.set_selectable(False)
    if style:l.get_style_context().add_class(style)
    if style=='title':l.get_style_context().add_class('page-heading')
    if wrap:l.set_line_wrap(True);l.set_line_wrap_mode(Pango.WrapMode.WORD);l.set_max_width_chars(60)
    return l

def box(vertical=True,spacing=8):return Gtk.Box(orientation=Gtk.Orientation.VERTICAL if vertical else Gtk.Orientation.HORIZONTAL,spacing=spacing)
def btn(s,cb,style=None):
    b=Gtk.Button.new_with_label(s);b.connect('clicked',cb)
    if style:b.get_style_context().add_class(style)
    return b

def scroller(child):
    w=Gtk.ScrolledWindow();w.set_policy(Gtk.PolicyType.AUTOMATIC,Gtk.PolicyType.AUTOMATIC);w.set_propagate_natural_width(False);w.set_propagate_natural_height(False);w.add(child);return w

def card():
    b=box();b.get_style_context().add_class('card');return b

def panel_title(s):
    return label(s,'panel-heading',True)

def framed(child,title=None):
    b=box(spacing=6);b.get_style_context().add_class('report-frame')
    if title:b.pack_start(panel_title(title),False,False,0)
    b.pack_start(child,True,True,0);return b

def safe_user_dir(p):
    p.mkdir(parents=True,exist_ok=True,mode=0o700);s=p.lstat()
    if not stat.S_ISDIR(s.st_mode) or s.st_uid!=os.getuid() or s.st_mode&0o077:raise RuntimeError('Diretório de dados inseguro: '+str(p))

def norm(s):return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if not unicodedata.combining(c))
def safe_report(p):
    try:
        if p.parent.parent!=REPORTS or p.suffix.lower() not in ('.txt','.log','.html','.csv','.json') or p.parent.is_symlink() or REPORTS.is_symlink() or DATA.is_symlink():return False
        s=p.lstat();return stat.S_ISREG(s.st_mode) and s.st_uid==os.getuid() and s.st_nlink==1
    except OSError:return False

def report_files(scope='all',run_id=None):
    if not REPORTS.is_dir() or REPORTS.is_symlink() or DATA.is_symlink():return []
    prefixes={'swaps':('swap-',),'preparation':('prepare-','prepare-skip-')}
    result=[]
    for directory in REPORTS.iterdir():
        if directory.is_symlink() or not directory.is_dir():continue
        if run_id and not directory.name.endswith('-'+run_id):continue
        if scope in prefixes and not directory.name.startswith(prefixes[scope]):continue
        try:
            result.extend(path for path in directory.iterdir() if safe_report(path))
        except PermissionError:
            continue
    return sorted(result,key=lambda path:(path.parent.name,path.suffix=='.log',path.name),reverse=True)

def open_report_source(p):
    if not safe_report(p):raise RuntimeError('O arquivo não é um relatório válido desta conta.')
    try:
        fd=os.open(p,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
    except PermissionError as exc:
        raise RuntimeError('A conta atual não tem acesso de leitura a '+p.name+'. Gere um relatório novo nesta conta ou confira o proprietário do arquivo antigo.') from exc
    try:
        info=os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid!=os.getuid() or info.st_nlink!=1:
            raise RuntimeError('Arquivo de relatório inválido.')
        return os.fdopen(fd,'rb')
    except BaseException:
        os.close(fd)
        raise

def latest_swap():
    if not REPORTS.is_dir() or REPORTS.is_symlink() or DATA.is_symlink():return None
    try:
        directories=sorted(REPORTS.glob('swap-*'),key=lambda path:path.name,reverse=True)
    except OSError:
        return None
    for directory in directories:
        try:
            with open_report_source(directory/'registro.txt') as report:
                fields={}
                for _ in range(16):
                    line=report.readline(512).decode('utf-8','replace').strip()
                    if not line:break
                    key,separator,value=line.partition(': ')
                    if separator:fields[key]=value
                if fields.get('operacao')!='swap':continue
                option=fields.get('argumento','')
                if option not in ('1','2','3','4','5','6'):continue
                finished=datetime.datetime.fromisoformat(fields['fim'])
                result=int(fields['codigo_saida'])
                return NAMES[int(option)-1],finished,result
        except (OSError,RuntimeError,ValueError,KeyError):
            continue
    return None

def report_text(p,limit=2*1024*1024):
    with open_report_source(p) as f:
        if limit is None:return f.read().decode('utf-8','replace')
        b=f.read(limit+1)
    return b[:limit].decode('utf-8','replace')+('\n[Prévia limitada. Use Abrir em nova janela para ler o arquivo inteiro.]' if len(b)>limit else '')


class ReportHTML(HTMLParser):
    # Lê o texto do relatório sem executar marcação, scripts ou recursos externos.
    def __init__(self):super().__init__(convert_charrefs=True);self.parts=[];self.hidden=0
    def handle_starttag(self,tag,attrs):
        if tag in ('head','style','script','title'):self.hidden+=1
        elif not self.hidden and tag=='dd':self.parts.append(': ')
        elif not self.hidden and tag in ('br','p','div','section','pre','h1','h2','h3','footer','tr','li','dt'):self.parts.append('\n')
    def handle_endtag(self,tag):
        if tag in ('head','style','script','title'):self.hidden=max(0,self.hidden-1)
        elif not self.hidden and tag in ('p','div','section','pre','h1','h2','h3','footer','tr','li'):self.parts.append('\n')
    def handle_data(self,data):
        if not self.hidden:self.parts.append(data)

def readable_report(p,limit=2*1024*1024):
    raw=report_text(p,limit)
    if p.suffix.lower()=='.html':
        parser=ReportHTML();parser.feed(raw);parser.close();return ''.join(parser.parts).strip() or raw
    if p.suffix.lower()=='.json':
        try:return json.dumps(json.loads(raw),ensure_ascii=False,indent=2)
        except ValueError:return raw
    if p.suffix.lower()=='.csv':
        try:return '\n'.join('  |  '.join(row) for row in csv.reader(io.StringIO(raw)))
        except csv.Error:return raw
    return raw


def search_reports(files,term):
    q=norm(term);out=[]
    for p in files:
        try:
            if not q:out.append((p,0,''));continue
            if q in norm(p.parent.name+' '+p.name):out.append((p,0,'Nome do arquivo/execução'));continue
            if not safe_report(p):continue
            fd=os.open(p,os.O_RDONLY|os.O_NOFOLLOW)
            with os.fdopen(fd,'r',encoding='utf-8',errors='replace') as f:
                st=os.fstat(f.fileno())
                if not stat.S_ISREG(st.st_mode) or st.st_uid!=os.getuid() or st.st_nlink!=1:continue
                for i,l in enumerate(f,1):
                    if q in norm(l):out.append((p,i,l.strip()[:180]));break
        except (OSError,RuntimeError):continue
    return out

def monitor_area(widget):
    """GTK coordinates are logical pixels; use the current monitor, not a fixed resolution."""
    display=widget.get_display()
    monitor=None
    try:
        if widget.get_window() is not None:monitor=display.get_monitor_at_window(widget.get_window())
        if monitor is None:
            pointer=display.get_default_seat().get_pointer()
            if pointer is not None:
                _,x,y=pointer.get_position();monitor=display.get_monitor_at_point(x,y)
    except (AttributeError,TypeError,GLib.Error):pass
    if monitor is None:monitor=display.get_primary_monitor() or display.get_monitor(0)
    if monitor is not None:
        r=monitor.get_workarea()
        if r.width>0 and r.height>0:return r.width,r.height
    screen=widget.get_screen()
    return max(1,screen.get_width()),max(1,screen.get_height())

def bounded_size(width,height,wanted_w,wanted_h):
    return max(1,min(wanted_w,width-32)),max(1,min(wanted_h,height-64))

def grid_columns(width):
    return 2 if width>=600 else 1

def fit_dialog(d,parent,content,wanted_w=620,wanted_h=440):
    w,h=monitor_area(parent);dw,dh=bounded_size(w,h,wanted_w,wanted_h)
    d.set_default_size(dw,dh);d.set_resizable(True)
    if w<730:
        d.get_action_area().set_orientation(Gtk.Orientation.VERTICAL)
    area=d.get_content_area();area.pack_start(scroller(content),True,True,0)

class Desktop(Gtk.ApplicationWindow):
    def __init__(self,app):
        super().__init__(application=app,title='MUDA-AMB Desktop | '+UI_REVISION);w,h=monitor_area(self);self.set_default_size(*bounded_size(w,h,1120,700));self.set_resizable(True);self._layout_pending=False;self._grid_mode=None;self._compact_mode=None;self._grids=[];self._responsive_rows=[]
        try:self.set_icon_from_file(str(APP/'muda-amb.svg'))
        except GLib.Error:pass
        self.busy=False;self.prepared=False;self.last_op='';self.search_generation=0;self.selected_report=None;self.report_scope='all';self.report_run=None;self.last_run=None;self.report_rows=[];self.prep_success=False
        safe_user_dir(DATA);safe_user_dir(REPORTS)
        self.theme='Dark Mode'
        try:
            if not PREF.is_symlink() and PREF.is_file():
                v=json.loads(PREF.read_text()).get('tema');self.theme=v if v in THEMES else self.theme
        except (OSError,ValueError,TypeError):pass
        self.provider=Gtk.CssProvider();Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(),self.provider,Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        shell=box(spacing=0);shell.set_name('shell');self.shell=shell;self.add(scroller(shell))
        brand=box(False,14);self.brand=brand;brand.set_name('brand');shell.pack_start(brand,False,False,0)
        self.brand_icon=Gtk.Image.new_from_file(str(APP/'muda-amb.svg'));brand.pack_start(self.brand_icon,False,False,0)
        titles=box(spacing=3)
        for title,style in [('MUDA-AMB Desktop','brand-name'),('Gerenciador Sênior de Ambientes Linux • Desktop','brand-sub'),('Everaldo Costa Silva  |  Licença MIT','brand-kicker')]:
            l=label(title,style,True);l.set_xalign(0.5);l.set_justify(Gtk.Justification.CENTER);titles.pack_start(l,False,False,0)
        brand.set_center_widget(titles);self.brand_titles=titles
        self.themes=Gtk.ComboBoxText();self.themes.get_style_context().add_class('theme-selector')
        for t in THEMES:self.themes.append_text(t)
        self.themes.set_active(list(THEMES).index(self.theme));self.themes.connect('changed',self.theme_changed)
        body=box(False,0);shell.pack_start(body,True,True,0)
        self.rail=box(spacing=5);self.rail.set_name('rail');self.rail_scroll=scroller(self.rail);self.rail_scroll.set_policy(Gtk.PolicyType.NEVER,Gtk.PolicyType.AUTOMATIC);self.rail_scroll.set_size_request(210,-1);body.pack_start(self.rail_scroll,False,False,0)
        self.rail.pack_start(panel_title('NAVEGAÇÃO'),False,False,5)
        self.nav={}
        for key,title,callback in [('home','01  TROCAR Ambientes',lambda *_:self.dashboard()),('prep','02  Preparação',lambda *_:self.show('prep')),('operation','03  Execução',lambda *_:self.show('operation')),('reports','04  Relatórios',lambda *_:self.reports_page()),('guide','05  Guia de Consultas',lambda *_:self.show_text('Guia de Consultas',(APP/'guia-login.txt').read_text(encoding='utf-8'))),('manual','06  Documentação',lambda *_:self.open_documentation())]:
            self.nav[key]=btn(title,callback,'nav');self.nav[key].get_child().set_xalign(0);self.nav[key].get_child().set_ellipsize(Pango.EllipsizeMode.END);self.rail.pack_start(self.nav[key],False,False,0)
        self.rail.pack_start(panel_title('APARÊNCIA'),False,False,5)
        self.rail.pack_start(self.themes,False,False,0)
        self.rail.pack_start(panel_title('PESQUISAR'),False,False,5)
        self.search=Gtk.SearchEntry()
        self.search.set_width_chars(8)
        self.search.set_placeholder_text('Buscar relatórios')
        self.search.get_accessible().set_name('Pesquisar relatórios')
        self.search.connect('search-changed',self.report_search_changed)
        self.search.connect('activate',self.activate_report_search)
        self.rail.pack_start(self.search,False,False,0)
        self.rail.pack_start(Gtk.Separator(),False,False,5);self.rail_state=label('01 / Preparação pendente','state-chip',True);self.rail_state.set_no_show_all(True);self.rail.pack_start(self.rail_state,False,False,3)
        self.rail.pack_end(btn('Sair',lambda *_:self.close()),False,False,0)
        self.stack=Gtk.Stack();self.stack.set_hhomogeneous(False);self.stack.set_vhomogeneous(False);self.stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE);body.pack_start(self.stack,True,True,0)
        footer=box(False,10);self.footer=footer;footer.set_name('footer');shell.pack_end(footer,False,False,0)
        self.status=label('Aguardando preparação','state-chip')
        self.status.set_ellipsize(Pango.EllipsizeMode.END)
        self.status.set_max_width_chars(24)
        footer.pack_start(self.status,False,False,0)
        self.progress=Gtk.ProgressBar()
        self.progress.set_show_text(True)
        self.progress.set_text('Sem operação em andamento')
        self.progress.set_ellipsize(Pango.EllipsizeMode.END)
        self.progress.set_valign(Gtk.Align.CENTER)
        self.progress.get_accessible().set_name('Andamento da operação')
        footer.pack_start(self.progress,True,True,0)
        self.footer_author=label('MUDA-AMB  |  Desktop Linux','num')
        self.footer_author.set_ellipsize(Pango.EllipsizeMode.END)
        footer.pack_end(self.footer_author,False,False,0)
        self.footer_tech=label('','footer-tag')
        self.footer_tech.set_no_show_all(True)
        self.build_preparation();self.build_dashboard();self.build_operation();self.build_backups();self.build_reports();self.build_text();self.apply_theme();self.show_all();self.show('prep');self.update_nav();self.connect('delete-event',self.on_close);self.connect('key-press-event',self.menu_keypress);self.connect('size-allocate',self.queue_layout);self.stack.connect('size-allocate',self.queue_layout);self.maximize();self.queue_layout();GLib.idle_add(self.initial_preparation)
    def queue_layout(self,*_):
        if not self._layout_pending:
            self._layout_pending=True;GLib.idle_add(self.adapt_layout)
    def adapt_layout(self):
        self._layout_pending=False
        width,height=self.get_size();page=self.stack.get_allocated_width()
        if page<=1:page=max(1,width-210)
        compact=width<1000 or height<780
        narrow=width<720
        mode=(compact,narrow)
        if mode!=self._compact_mode:
            self._compact_mode=mode
            c=self.shell.get_style_context()
            if compact:c.add_class('compact')
            else:c.remove_class('compact')
            self.rail_scroll.set_size_request(150 if narrow else (200 if compact else 210),-1)
            self.brand_icon.set_visible(not compact);self.footer_tech.hide()
            self.footer_author.set_visible(not narrow)
        columns=grid_columns(page)
        if columns!=self._grid_mode:
            self._grid_mode=columns
            for grid,children in self._grids:
                # Hold Python references while moving GTK children, preserving callbacks and state.
                for child in children:grid.remove(child)
                for i,child in enumerate(children):grid.attach(child,i%columns,i//columns,1,1)
                grid.show_all()
        report_orientation=Gtk.Orientation.VERTICAL if page<740 else Gtk.Orientation.HORIZONTAL
        if self.report_split.get_orientation()!=report_orientation:
            self.report_split.set_orientation(report_orientation)
            self.report_split.set_position(125 if report_orientation==Gtk.Orientation.VERTICAL else min(370,page//2))
        orientation=Gtk.Orientation.VERTICAL if page<610 else Gtk.Orientation.HORIZONTAL
        for row in self._responsive_rows:
            if row.get_orientation()!=orientation:row.set_orientation(orientation)
        return False
    def initial_preparation(self):
        if self.busy or self.prepared:return False
        d=Gtk.Dialog(title='MUDA-AMB | Preparação do ambiente',transient_for=self,modal=True)
        d.get_style_context().add_class('prep-dialog')
        d.add_button('Agora não',Gtk.ResponseType.CANCEL)
        content=box(spacing=12);content.set_border_width(18);fit_dialog(d,self,content,540,460)
        content.pack_start(label('Como deseja iniciar?','title'),False,False,0)
        for title,desc,response,style in [('01  Preparação completa','Investigar o sistema e criar um backup offline.',101,'primary'),('02  Sem novo backup','Investigar o sistema e preservar os pontos existentes.',102,'secondary-action')]:
            c=card();c.pack_start(panel_title(title),False,False,0);c.pack_start(label(desc,'card-detail',True),False,False,0);c.pack_start(btn('Selecionar',lambda _,r=response:d.response(r),style),False,False,0);content.pack_start(c,False,False,0)
        content.pack_start(label('Sem novo backup, o ponto anterior pode estar desatualizado.','warning',True),False,False,0)
        d.show_all();r=d.run();d.destroy()
        if r in (101,102):self.prepare('prepare' if r==101 else 'prepare-skip',confirmed=True)
        return False
    def padded(self):
        b=box(spacing=8);b.set_margin_start(14);b.set_margin_end(14);b.set_margin_top(10);b.set_margin_bottom(10);return b
    def set_theme_pref(self):
        fd,tmp=tempfile.mkstemp(prefix='.tema-',dir=DATA)
        try:
            with os.fdopen(fd,'w') as f:json.dump({'tema':self.theme},f,ensure_ascii=False)
            os.replace(tmp,PREF)
        finally:
            if os.path.lexists(tmp):os.unlink(tmp)
    def theme_changed(self,combo):
        self.theme=combo.get_active_text() or 'Dark Mode';self.apply_theme()
        try:self.set_theme_pref()
        except OSError:self.status.set_text('Tema aplicado, preferência não salva.')
    def apply_theme(self):
        t=THEMES[self.theme];Gtk.Settings.get_default().set_property('gtk-application-prefer-dark-theme',self.theme in ('Dark Mode','Dark Monocromático'));self.provider.load_from_data(css(t).encode('utf-8'))
        if hasattr(self,'terminal'):
            fg,bg=Gdk.RGBA(),Gdk.RGBA();fg.parse(t['text']);bg.parse(t['panel']);palette=[]
            if self.theme in ('Monocromático','Dark Monocromático'):
                shades=('#dddddd','#bbbbbb','#cccccc','#dddddd','#bbbbbb','#cccccc','#dddddd','#eeeeee','#999999','#ffffff','#eeeeee','#ffffff','#eeeeee','#ffffff','#eeeeee','#ffffff') if self.theme=='Dark Monocromático' else ('#222222','#333333','#444444','#333333','#444444','#333333','#444444','#222222','#555555','#444444','#333333','#444444','#333333','#444444','#333333','#222222')
                for g in shades:
                    color=Gdk.RGBA();color.parse(g);palette.append(color)
            self.terminal.set_colors(fg,bg,palette)
        if hasattr(self,'readers'):
            for _,_,view,_ in self.readers.values():
                self.apply_reader_colors(view.get_buffer(),t)
        if hasattr(self,'env_labels'):
            for i,l in enumerate(self.env_labels):
                c=(['#087a87','#a32976','#2459ad','#aa4f07','#227543','#6747a5'][i] if self.theme=='Normal' else ACCENT[i]) if self.theme not in ('Monocromático','Dark Monocromático') else t['text'];prefix=MENU_TITLES[i+1][:-len(NAMES[i])];l.set_markup('<b>'+GLib.markup_escape_text(prefix)+'</b><span foreground="'+c+'" weight="bold">'+GLib.markup_escape_text(NAMES[i])+'</span>')
    def show(self,key):
        self.stack.set_visible_child_name(key)
        for name,b in self.nav.items():
            c=b.get_style_context();c.remove_class('active-nav')
            if name==key:c.add_class('active-nav')
    def update_nav(self):
        self.rail_state.set_text('Operação em andamento' if self.busy else 'Preparação pendente')
        self.rail_state.set_visible(self.busy or not self.prepared)
        self.nav['home'].set_sensitive(self.prepared and not self.busy);self.nav['prep'].set_sensitive(not self.busy);self.nav['operation'].set_sensitive(self.busy or bool(self.last_op))
        for b in getattr(self,'tiles',[]):b.set_sensitive(self.prepared and not self.busy)
        for b in getattr(self,'prepbuttons',[]):b.set_sensitive(not self.busy)
        if hasattr(self,'choice_entry'):
            self.choice_entry.set_sensitive(self.prepared and not self.busy);self.choice_go.set_sensitive(self.prepared and not self.busy)
    def build_preparation(self):
        b=self.padded();b.pack_start(label('Preparar o computador','title'),False,False,0)
        b.pack_start(label('Nenhum desktop será trocado nesta etapa.','muted',True),False,False,0)
        steps=card();steps.get_style_context().add_class('steps-panel');steps.pack_start(panel_title('O que será verificado'),False,False,0)
        grid=Gtk.Grid(column_spacing=10,row_spacing=6);grid.set_column_homogeneous(True);step_cards=[]
        for i,(title,desc) in enumerate([('01  Sistema','Distribuição, kernel e pacotes'),('02  Ferramentas','Dependências e executáveis'),('03  Inventário','Rede, serviços e sessões'),('04  Relatórios','LOG, TXT, HTML, CSV e JSON')]):
            row=card();row.get_style_context().add_class('step-'+str(i));row.pack_start(panel_title(title),False,False,0);row.pack_start(label(desc,'card-detail',True),False,False,0);grid.attach(row,i%2,i//2,1,1);step_cards.append(row)
        self._grids.append((grid,step_cards));steps.pack_start(grid,False,False,0);b.pack_start(steps,False,False,0)
        self.prepbuttons=[]
        for i,(title,desc,op) in enumerate([('1  Preparação completa','Verificar o sistema e criar um backup local para recuperação offline.','prepare'),('2  Preparação sem backup','Verificar o sistema e preservar os backups existentes.','prepare-skip')]):
            c=card();r=box(False,12);self._responsive_rows.append(r);v=box(spacing=4);v.pack_start(panel_title(title),False,False,0);v.pack_start(label(desc,'card-detail',True),False,False,0);r.pack_start(v,True,True,0);button=btn('Iniciar' if i==0 else 'Sem backup',lambda _,o=op:self.prepare(o),'primary' if i==0 else None);r.pack_end(button,False,False,0);c.pack_start(r,False,False,0);b.pack_start(c,False,False,0);self.prepbuttons.append(button)
        warning=card();warning.get_style_context().add_class('alert-panel');warning.pack_start(label('Atenção • recuperação','warning'),False,False,0);warning.pack_start(label('Sem novo backup, o ponto anterior pode estar desatualizado.','muted',True),False,False,0);b.pack_start(warning,False,False,0)
        self.stack.add_named(scroller(b),'prep')
    def build_dashboard(self):
        b=self.padded();self.tiles=[];self.env_labels=[]
        group=box(spacing=7);group.get_style_context().add_class('menu-group')
        heading=label('TROCAR Ambientes','main-menu-heading',True);heading.set_xalign(0.5);heading.set_justify(Gtk.Justification.CENTER);group.pack_start(heading,False,False,0)
        grid=Gtk.Grid(column_spacing=8,row_spacing=4,column_homogeneous=True)
        for n in range(1,17):
            tile=Gtk.Button();context=tile.get_style_context();context.add_class('menu');context.add_class('env-'+str(n-1) if n<=6 else 'action-'+str(n))
            tile.connect('clicked',lambda _,x=n:self.menu(x))
            row=box(False,8);chip=label(str(n).zfill(2),'number-chip');chip.set_xalign(0.5);row.pack_start(chip,False,False,0)
            text=label(MENU_TITLES[n],'menu-title',True)
            if n<=6:self.env_labels.append(text)
            row.pack_start(text,True,True,0);tile.add(row)
            grid.attach(tile,(n-1)//8,(n-1)%8,1,1);self.tiles.append(tile)
        group.pack_start(grid,False,False,0);b.pack_start(group,False,False,0)
        choice=box(False,10);choice.get_style_context().add_class('choice-bar');self._responsive_rows.append(choice)
        choice.pack_start(label('Escolha [0–16]:','section'),False,False,0)
        self.choice_entry=Gtk.Entry();self.choice_entry.set_input_purpose(Gtk.InputPurpose.DIGITS);self.choice_entry.set_max_length(2);self.choice_entry.set_width_chars(4);self.choice_entry.set_placeholder_text('0–16')
        self.choice_entry.connect('activate',self.submit_choice);choice.pack_start(self.choice_entry,True,True,0)
        self.choice_go=btn('Executar',self.submit_choice,'primary');choice.pack_start(self.choice_go,False,False,0)
        choice.pack_start(btn('0 — Sair',lambda *_:self.close()),False,False,0)
        b.pack_start(choice,False,False,0)
        summary=box(spacing=2)
        summary.get_style_context().add_class('choice-bar')
        self.swap_status=label('Última troca: nenhuma registrada','section')
        self.swap_details=label('','muted')
        for line in (self.swap_status,self.swap_details):
            line.set_ellipsize(Pango.EllipsizeMode.END)
            summary.pack_start(line,False,False,0)
        b.pack_start(summary,False,False,0)
        self.stack.add_named(scroller(b),'home')

    def update_swap_summary(self):
        last=latest_swap()
        session=(os.environ.get('XDG_CURRENT_DESKTOP') or os.environ.get('DESKTOP_SESSION') or '').strip()
        session=' / '.join(session.split(':')) or 'não identificada'
        details='Sessão atual: '+session
        if last is None:
            status='Última troca: nenhuma registrada'
        else:
            name,finished,result=last
            status='Última troca: '+name+' · '+('preparado para login' if result==0 else 'falha ou cancelamento')
            details=finished.strftime('%d/%m/%Y às %H:%M')+'  |  '+details
        self.swap_status.set_text(status)
        self.swap_details.set_text(details)
        self.swap_status.set_tooltip_text(status)
        self.swap_details.set_tooltip_text(details)
    def submit_choice(self,*_):
        if self.busy or not self.prepared or self.stack.get_visible_child_name()!='home':return
        value=self.choice_entry.get_text().strip()
        if not re.fullmatch(r'[0-9]{1,2}',value) or not 0<=int(value)<=16:
            self.info('Opção inválida','Digite um número de 0 a 16.');self.choice_entry.grab_focus();self.choice_entry.select_region(0,-1);return
        self.choice_entry.set_text('')
        if int(value)==0:self.close()
        else:self.menu(int(value))
    def menu_keypress(self,widget,event):
        if self.busy or not self.prepared or self.stack.get_visible_child_name()!='home':return False
        if event.state & (Gdk.ModifierType.CONTROL_MASK|Gdk.ModifierType.MOD1_MASK|Gdk.ModifierType.SUPER_MASK):return False
        if self.get_focus() is self.choice_entry:return False
        key=Gdk.keyval_name(event.keyval) or ''
        if key.startswith('KP_'):key=key[3:]
        if len(key)==1 and key in '0123456789':
            self.choice_entry.grab_focus();self.choice_entry.set_text(key);self.choice_entry.set_position(-1);return True
        return False
    def dashboard(self):
        if self.prepared:
            self.update_swap_summary();self.show('home');self.choice_entry.set_text('');self.choice_entry.grab_focus()
        else:self.show('prep')
    def build_operation(self):
        b=self.padded();summary=card();summary.get_style_context().add_class('op-summary');self.op_title=panel_title('Operação');summary.pack_start(self.op_title,False,False,0);self.op_status=label('Aguardando','summary-strip',True);summary.pack_start(self.op_status,False,False,0)
        b.pack_start(summary,False,False,0)
        b.pack_start(label('Autorize na janela de senha. Responda às demais confirmações no console.','muted',True),False,False,0);self.terminal=Vte.Terminal();self.terminal.set_scrollback_lines(15000);self.terminal.set_input_enabled(False);self.terminal.set_font(Pango.FontDescription('Monospace 10'));self.terminal.set_size(40,8);b.pack_start(framed(scroller(self.terminal),'Execução em tempo real'),True,True,0)
        self.terminal.connect('child-exited',self.child_exit);r=box(False);self._responsive_rows.append(r);self.return_btn=btn('Voltar',lambda *_:self.dashboard());self.open_reports=btn('Abrir relatórios desta operação',lambda *_:self.reports_page(run_id=self.last_run));r.pack_start(self.return_btn,False,False,0);r.pack_end(self.open_reports,False,False,0);b.pack_start(r,False,False,0);self.stack.add_named(scroller(b),'operation')
    def confirm(self,title,body,word=None):
        d=Gtk.MessageDialog(transient_for=self,modal=True,message_type=Gtk.MessageType.QUESTION,buttons=Gtk.ButtonsType.NONE,text=title);d.format_secondary_text(body);d.add_button('Cancelar',Gtk.ResponseType.CANCEL);d.add_button('Continuar',Gtk.ResponseType.OK)
        entry=None
        if word:
            entry=Gtk.Entry();entry.set_placeholder_text('Digite '+word);d.get_content_area().pack_start(entry,False,False,8);entry.show()
        result=d.run()==Gtk.ResponseType.OK and (not entry or entry.get_text()==word);d.destroy();return result
    def info(self,title,body):
        d=Gtk.MessageDialog(transient_for=self,modal=True,message_type=Gtk.MessageType.INFO,buttons=Gtk.ButtonsType.CLOSE,text=title);d.format_secondary_text(body);d.run();d.destroy()
    def prepare(self,op,confirmed=False):
        if confirmed or self.confirm('Confirmar preparação','Serão verificadas ferramentas e serviços. Dependências ausentes podem exigir sudo. '+('Será criado um backup local, sujeito a espaço e consistência.' if op=='prepare' else 'Não será criado um novo backup.')):self.launch(op,title='Preparação completa' if op=='prepare' else 'Preparação sem backup')
    def launch(self,op,args=(),title=None):
        if self.busy:return
        if not ENGINE.is_file():self.info('Motor indisponível','Execute novamente o instalador.');return
        self.last_run=uuid.uuid4().hex
        self.progress_stage='Iniciando operação'
        self.last_op=op;self.busy=True;self.op_status.get_style_context().remove_class('op-good');self.op_status.get_style_context().remove_class('op-fail');self.update_nav();self.op_title.set_text(title or op);self.op_status.set_text('Em execução. Não feche a janela durante operações administrativas.');self.status.set_text('Operação em andamento');self.progress.set_fraction(0);self.progress.set_text('Iniciando operação');self.terminal.reset(True,True);self.terminal.set_input_enabled(True);self.return_btn.set_sensitive(False);self.open_reports.set_sensitive(False);self.show('operation');self.terminal.grab_focus()
        self.return_btn.set_label('Voltar ao menu' if op in ('restore','catalog') else 'Voltar')
        self.open_reports.set_visible(True)
        argv=['/usr/bin/python3','-I','-B',str(APP/'runner.py'),op]+list(args);env=dict(os.environ,PATH='/usr/sbin:/usr/bin:/sbin:/bin',TERM='xterm-256color',MUDA_AMB_RUN_ID=self.last_run);env.pop('PYTHONPATH',None);env.pop('PYTHONHOME',None)
        try:self.terminal.spawn_async(Vte.PtyFlags.DEFAULT,str(HOME),argv,[k+'='+v for k,v in env.items()],GLib.SpawnFlags(0),None,None,-1,None,self.spawned,None)
        except (GLib.Error,TypeError) as e:self.end_operation(False,'Não foi possível iniciar: '+str(e))
        GLib.timeout_add(160,self.pulse,self.last_run)
    def spawned(self,terminal,pid,error,*rest):
        if error:self.end_operation(False,'Falha na execução: '+str(error))
    def pulse(self,run_id):
        if not self.busy or run_id!=self.last_run:return False
        path=REPORTS/('.andamento-'+run_id)
        try:
            fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
            with os.fdopen(fd,'rb') as progress:
                info=os.fstat(progress.fileno())
                if stat.S_ISREG(info.st_mode) and info.st_uid==os.getuid() and info.st_nlink==1:
                    stage=progress.read(256).decode('utf-8').strip()
                    if stage and stage.isprintable():
                        self.progress_stage=stage
        except (OSError,UnicodeError):
            pass
        stages=PROGRESS_STAGES.get(self.last_op,())
        if self.progress_stage in stages:
            index=stages.index(self.progress_stage)
            self.progress.set_fraction(index/len(stages))
            self.progress.set_text(f'Etapa {index+1}/{len(stages)} · {self.progress_stage}')
        else:
            self.progress.set_text(self.progress_stage)
            self.progress.pulse()
        return True
    def child_exit(self,terminal,status):
        if self.busy:self.end_operation(os.WIFEXITED(status) and os.WEXITSTATUS(status)==0,'Código de saída: '+str(os.WEXITSTATUS(status) if os.WIFEXITED(status) else status))
    def end_operation(self,ok,text):
        self.busy=False;self.op_status.get_style_context().add_class('op-good' if ok else 'op-fail');self.progress.set_fraction(1 if ok else 0);self.progress.set_text('Concluído' if ok else 'Falha / cancelado');self.op_status.set_text(('RESULTADO: concluído. ' if ok else 'RESULTADO: falha ou cancelamento. Consulte o console e o relatório. ')+text);self.status.set_text('Operação concluída' if ok else 'Consulte o console');self.terminal.set_input_enabled(False);self.return_btn.set_sensitive(True);self.open_reports.set_sensitive(True)
        if self.last_run:
            try:(REPORTS/('.andamento-'+self.last_run)).unlink()
            except OSError:pass
        if self.last_op in ('prepare','prepare-skip') and ok:self.prepared=True;self.return_btn.set_label('Abrir TROCAR Ambientes')
        else:self.return_btn.set_label('Voltar ao menu' if self.last_op in ('restore','catalog') else 'Voltar')
        self.update_nav()
        if ok and self.last_op in ('prepare','prepare-skip'):self.dashboard()
        elif ok and self.last_op=='catalog':self.show_backups()
    def on_close(self,*args):
        if self.busy:self.info('Operação em andamento','Aguarde o processo terminar. Fechar durante instalação ou backup pode deixar o sistema incompleto.');return True
        return False
    def menu(self,n):
        if self.busy or not self.prepared or n not in MENU_TITLES:return
        title=MENU_TITLES[n]
        if n<=6:
            if self.confirm(title,'O motor investigará dependências, instalará pacotes ausentes e preparará o próximo login. Não haverá reinicialização automática. Pode exigir sudo.'):self.launch('swap',(str(n),),title)
        elif n==7:
            if self.confirm(title,'Somente links simbólicos duplicados que apontem para outra sessão válida no mesmo diretório serão removidos.'):self.launch('duplicates',title=title)
        elif n in (8,9):self.launch('catalog',title=MENU_TITLES[8])
        elif n==10:self.launch('scan',title=title)
        elif n==11:self.reports_page(scope='swaps')
        elif n==12:self.open_documentation()
        elif n==13:self.reports_page(scope='preparation')
        elif n==14:
            if self.confirm(title,'O motor verificará o ponto atual e listará pontos anteriores elegíveis. Digite APAGAR também na saída técnica para confirmar. Não serão excluídos backups do CLI.',word='APAGAR'):self.launch('prune',title=title)
        elif n==15:
            if self.confirm(title,'Salve seu trabalho. O motor recusará o reboot se detectar uma instalação incompleta ou rollback pendente.',word='REINICIAR'):self.launch('reboot',title=title)
        elif n==16:self.show_text(title,(APP/'guia-login.txt').read_text(encoding='utf-8'))
    def build_backups(self):
        page=self.padded()
        page.pack_start(label(MENU_TITLES[8],'title',True),False,False,0)
        self.backup_store=Gtk.ListStore(str,str,str,str)
        self.backup_list=Gtk.TreeView(model=self.backup_store)
        for title,index in [('Arquivo',1),('Data',2),('Tamanho',3)]:
            renderer=Gtk.CellRendererText()
            renderer.set_property('ellipsize',Pango.EllipsizeMode.END)
            column=Gtk.TreeViewColumn(title,renderer,text=index)
            column.set_expand(index==1)
            column.set_resizable(True)
            self.backup_list.append_column(column)
        self.backup_list.get_selection().connect('changed',self.backup_selection_changed)
        listing=scroller(self.backup_list)
        listing.set_min_content_height(170)
        page.pack_start(framed(listing,'Arquivos de backup'),True,True,0)
        self.backup_message=label('','muted',True)
        self.backup_message.set_no_show_all(True)
        page.pack_start(self.backup_message,False,False,0)
        footer=box(False,10)
        self._responsive_rows.append(footer)
        self.restore_btn=btn('Restaurar Back-up',self.restore_selected,'primary')
        self.restore_btn.set_sensitive(False)
        footer.pack_start(self.restore_btn,False,False,0)
        footer.pack_end(btn('Voltar ao menu',lambda *_:self.dashboard()),False,False,0)
        page.pack_end(footer,False,False,0)
        self.stack.add_named(scroller(page),'backups')

    def show_backups(self):
        selection=self.backup_list.get_selection()
        model,row=selection.get_selected()
        selected=model[row][0] if row is not None else None
        self.backup_store.clear()
        self.restore_btn.set_sensitive(False)
        try:
            fd=os.open(STATE/'catalog.json',os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
            with os.fdopen(fd,'r',encoding='utf-8') as catalog:
                info=os.fstat(catalog.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_uid!=0 or info.st_nlink!=1 or info.st_mode&0o022:
                    raise RuntimeError('Catálogo de backup com permissões inválidas.')
                entries=json.load(catalog)
            if not isinstance(entries,list):
                raise RuntimeError('Formato inválido do catálogo de backup.')
        except (OSError,ValueError,RuntimeError):
            self.backup_message.set_text('Não foi possível ler o catálogo. Consulte o relatório da consulta.')
            self.backup_message.show()
            self.show('backups')
            return
        previous=None
        current=None
        for entry in entries:
            if not isinstance(entry,dict):continue
            point=entry.get('id')
            size=entry.get('bytes')
            if not isinstance(point,str) or not re.fullmatch(r'completo-[0-9A-Za-z-]+',point):continue
            if type(size) is not int or size<=0:continue
            row=self.backup_store.append((point,point+'/sistema.tar.zst',str(entry.get('data','')),f'{size/1048576:.1f} MiB'))
            if point==selected:previous=row
            if entry.get('atual') is True:current=row
        first=self.backup_store.get_iter_first()
        if first is not None:
            selection.select_iter(previous or current or first)
        else:
            self.backup_message.set_text('Nenhum backup Desktop compatível encontrado.')
        self.backup_message.set_visible(first is None)
        self.show('backups')

    def backup_selection_changed(self,selection):
        _,row=selection.get_selected()
        self.restore_btn.set_sensitive(row is not None and not self.busy)

    def restore_selected(self,*_):
        model,row=self.backup_list.get_selection().get_selected()
        if self.busy or row is None:return
        point=model[row][0]
        if self.confirm('Restaurar Back-up','Ponto selecionado: '+point+'. A restauração integral exige modo recovery/rescue; o motor conferirá a integridade antes de pedir a confirmação final.'):
            self.launch('restore',(point,),'Restaurar Back-up')

    def build_reports(self):
        page=self.padded()
        self.report_title=label('Relatórios','title')
        page.pack_start(self.report_title,False,False,0)
        tools=box(False,8)
        tools.get_style_context().add_class('report-controls')
        self._responsive_rows.append(tools)
        tools.pack_start(label('Formato','section'),False,False,0)
        self.filter=Gtk.ComboBoxText()
        for name in ('Todos os formatos','LOG','TXT','HTML','CSV','JSON'):
            self.filter.append_text(name)
        self.filter.set_active(0)
        self.filter.get_accessible().set_name('Formato do relatório')
        self.filter.connect('changed',self.report_search_changed)
        tools.pack_start(self.filter,False,False,0)
        self.report_count=label('','muted',True)
        tools.pack_start(self.report_count,True,True,0)
        tools.pack_end(btn('Atualizar',lambda *_:self.start_search()),False,False,0)
        page.pack_start(tools,False,False,0)

        split=Gtk.Paned(orientation=Gtk.Orientation.HORIZONTAL)
        self.report_split=split
        split.set_wide_handle(True)
        split.set_position(340)
        split.set_size_request(-1,160)
        self.store=Gtk.ListStore(str,str,str)
        self.tree=Gtk.TreeView(model=self.store)
        self.tree.set_tooltip_column(1)
        for title,index in [('Arquivo',0),('Execução',1)]:
            renderer=Gtk.CellRendererText()
            renderer.set_property('ellipsize',Pango.EllipsizeMode.END)
            column=Gtk.TreeViewColumn(title,renderer,text=index)
            column.set_expand(index==1)
            if index==0:column.set_min_width(110)
            column.set_resizable(True)
            self.tree.append_column(column)
        self.tree.get_selection().connect('changed',self.report_selected)
        self.tree.connect('row-activated',lambda *_:self.preview_report())
        archive_panel=framed(scroller(self.tree),'Arquivos da execução')
        archive_panel.get_style_context().add_class('report-list')
        split.pack1(archive_panel,False,False)

        preview=box(spacing=4)
        self.report_identity=label('Selecione um arquivo na lista.','report-selected',True)
        self.report_identity.get_style_context().add_class('report-identity')
        preview.pack_start(self.report_identity,False,False,0)
        self.viewer=Gtk.TextView()
        self.viewer.set_editable(False)
        self.viewer.set_cursor_visible(False)
        self.viewer.set_monospace(True)
        self.viewer.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.viewer.set_left_margin(8)
        self.viewer.set_right_margin(8)
        preview.pack_start(scroller(self.viewer),True,True,0)
        split.pack2(framed(preview,'Conteúdo'),True,False)
        page.pack_start(split,True,True,0)

        footer=box(False,6)
        self._responsive_rows.append(footer)
        footer.pack_start(btn('Voltar ao menu',lambda *_:self.dashboard()),False,False,0)
        self.external_btn=btn('Salvar cópia…',lambda *_:self.open_report())
        self.preview_btn=btn('Abrir em nova janela',lambda *_:self.preview_report(),'primary')
        self.report_next=btn('Próxima ocorrência',lambda *_:self.find_next())
        for button in (self.preview_btn,self.external_btn,self.report_next):
            button.set_sensitive(False)
            footer.pack_end(button,False,False,0)
        page.pack_start(footer,False,False,0)
        self.stack.add_named(scroller(page),'reports')

    def reports_page(self,scope='all',run_id=None,term=''):
        self.report_run=run_id
        self.report_scope=scope
        titles={'swaps':'Relatórios das trocas','preparation':'Relatórios da preparação'}
        self.report_title.set_text('Relatórios desta execução' if run_id else titles.get(scope,'Relatórios'))
        self.search.set_text(term)
        self.filter.set_active(0)
        self.show('reports')
        self.start_search()

    def activate_report_search(self,entry):
        if self.stack.get_visible_child_name()=='reports':
            self.start_search()
        else:
            self.reports_page(term=entry.get_text())

    def report_search_changed(self,*_):
        if self.stack.get_visible_child_name()=='reports':
            self.start_search()

    def start_search(self):
        self.search_generation+=1;gen=self.search_generation;term=self.search.get_text();scope=self.report_scope;run_id=self.report_run;f=self.filter.get_active_text();self.report_count.set_text('Pesquisando registros…');self.report_identity.set_text('Selecione um arquivo na lista.');self.store.clear();self.selected_report=None;self.external_btn.set_sensitive(False);self.preview_btn.set_sensitive(False);self.viewer.get_buffer().set_text('')
        def worker():
            try:
                files=report_files(scope,run_id);files=[p for p in files if f=='Todos os formatos' or p.suffix[1:].upper()==f];results=search_reports(files,term);GLib.idle_add(self.search_done,gen,results,None)
            except (OSError,RuntimeError) as e:GLib.idle_add(self.search_done,gen,[],str(e))
        threading.Thread(target=worker,daemon=True).start()
    def search_done(self,gen,results,error):
        if gen!=self.search_generation:return False
        operations={
            'swap':'Troca de ambiente','prepare':'Preparação','prepare-skip':'Preparação sem backup',
            'restore':'Restauração','scan':'Varredura','catalog':'Consulta de backups',
            'duplicates':'Limpeza de sessões duplicadas','inventory':'Inventário',
            'verify':'Verificação de backup','prune':'Limpeza de backups','reboot':'Reinicialização',
        }
        for path,_,_ in results:
            match=re.match(r'^(.+?)-(\d{8})-(\d{6})-',path.parent.name)
            run=path.parent.name
            if match:
                op,date,hour=match.groups()
                run=f'{operations.get(op,op)} · {date[6:8]}/{date[4:6]}/{date[:4]} {hour[:2]}:{hour[2:4]}:{hour[4:6]}'
            self.store.append([path.name,run,str(path)])
        count=len(results)
        self.report_count.set_text(error or ('1 arquivo' if count==1 else f'{count} arquivos'))
        if results:self.tree.get_selection().select_path(Gtk.TreePath.new_from_indices([0]))
        else:self.viewer.get_buffer().set_text(error or 'Nenhum relatório encontrado. Execute uma operação ou altere os filtros.')
        return False
    def report_selected(self,sel):
        model,it=sel.get_selected()
        if it is None:
            self.selected_report=None;self.external_btn.set_sensitive(False);self.preview_btn.set_sensitive(False);self.report_next.set_sensitive(False);return
        p=Path(model[it][2]);self.report_identity.set_text(p.name+'  |  '+model[it][1]);self.selected_report=p;self.external_btn.set_sensitive(True);self.preview_btn.set_sensitive(True);self.report_next.set_sensitive(bool(self.search.get_text().strip()))
        try:self.viewer.get_buffer().set_text(readable_report(p));self.find_next(reset=True)
        except (OSError,RuntimeError) as e:self.viewer.get_buffer().set_text(str(e))
    def find_next(self,reset=False):
        q=self.search.get_text();b=self.viewer.get_buffer()
        if not q:return
        start=b.get_start_iter() if reset else b.get_iter_at_mark(b.get_insert());result=start.forward_search(q,Gtk.TextSearchFlags.CASE_INSENSITIVE|Gtk.TextSearchFlags.TEXT_ONLY,None)
        if not result:result=b.get_start_iter().forward_search(q,Gtk.TextSearchFlags.CASE_INSENSITIVE|Gtk.TextSearchFlags.TEXT_ONLY,None)
        if result:
            a,z=result;b.select_range(z,a);self.viewer.scroll_to_iter(a,0.15,False,0,0)
    def preview_report(self):
        path=self.selected_report
        if path is None:
            self.info('Relatório','Selecione um arquivo na lista.')
            return
        try:
            content=readable_report(path,limit=None)
        except (OSError,RuntimeError) as exc:
            self.info('Relatório indisponível',str(exc))
            return
        window=Gtk.Window(title='MUDA-AMB Desktop | '+path.name,transient_for=self,destroy_with_parent=True)
        width,height=monitor_area(self)
        window.set_default_size(*bounded_size(width,height,960,680))
        pane=box(spacing=8)
        pane.set_border_width(12)
        pane.pack_start(panel_title(path.parent.name+' / '+path.name),False,False,0)
        view=Gtk.TextView()
        view.set_editable(False)
        view.set_monospace(True)
        view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        view.set_left_margin(10)
        view.set_right_margin(10)
        view.get_buffer().set_text(content)
        pane.pack_start(scroller(view),True,True,0)
        footer=box(False,8)
        footer.pack_end(btn('Fechar',lambda *_:window.destroy()),False,False,0)
        footer.pack_end(btn('Salvar cópia…',lambda *_:self.open_report(path,window)),False,False,0)
        pane.pack_end(footer,False,False,0)
        window.add(pane)
        window.show_all()
        window.present()

    def open_report(self,path=None,parent=None):
        p=path if path is not None else self.selected_report
        if not p or not safe_report(p):self.info('Relatório','Selecione um arquivo válido.');return
        dialog=Gtk.FileChooserNative.new('Salvar cópia do relatório',parent or self,Gtk.FileChooserAction.SAVE,'Salvar','Cancelar')
        dialog.set_do_overwrite_confirmation(True)
        dialog.set_current_name(p.name)
        response=dialog.run()
        destination=dialog.get_filename() if response==Gtk.ResponseType.ACCEPT else None
        dialog.destroy()
        if not destination:return
        target=Path(destination)
        temporary=None
        try:
            if target==p or target.resolve()==p.resolve():return
            with open_report_source(p) as src, tempfile.NamedTemporaryFile(dir=target.parent,prefix='.muda-relatorio-',delete=False) as copy:
                temporary=Path(copy.name)
                shutil.copyfileobj(src,copy)
            os.replace(temporary,target)
            self.status.set_text('Relatório salvo: '+target.name)
        except (OSError,RuntimeError) as exc:
            self.info('Não foi possível salvar o relatório',str(exc))
        finally:
            if temporary and temporary.exists():temporary.unlink()
    def launch_documentation(self,*_):
        try:
            if Gio.AppInfo.launch_default_for_uri(DOCUMENTATION_URL,None):return
        except GLib.Error:
            pass
        self.info('Documentação on-line indisponível','O navegador padrão não pôde ser aberto. O manual local está disponível nesta guia.')

    def open_documentation(self):
        self.show_text('Documentação do programa',(APP/'MANUAL.txt').read_text(encoding='utf-8'))
        self.launch_documentation()

    def build_text(self):
        self.readers={}
        self.guide_controls=None
        for key,title,filename in [('guide','Guia de Consultas','guia-login.txt'),('manual','DOCUMENTAÇÃO','MANUAL.txt')]:
            b=self.padded();heading=label(title,'title');heading.set_xalign(0.5);b.pack_start(heading,False,False,0)
            toolbar=box(False,6)
            toolbar.get_style_context().add_class('reading-index')
            toolbar.pack_start(label('Assunto:' if key=='guide' else 'Ir para:','section'),False,False,0)
            selector=Gtk.ComboBoxText()
            selector.set_hexpand(True)
            selector.get_accessible().set_name('Assunto da consulta' if key=='guide' else 'Capítulo')
            renderer=selector.get_cells()[0]
            renderer.set_property('ellipsize',Pango.EllipsizeMode.END)
            renderer.set_property('max-width-chars',38)
            toolbar.pack_start(selector,True,True,0)
            if key=='guide':
                previous=btn('Anterior',lambda *_, control=selector:control.set_active(control.get_active()-1))
                following=btn('Próximo',lambda *_, control=selector:control.set_active(control.get_active()+1))
                index_label=label('','muted')
                for widget in (previous,following,index_label):toolbar.pack_start(widget,False,False,0)
                self.guide_controls=(previous,following,index_label)
                self._responsive_rows.append(toolbar)
            if key=='manual':toolbar.pack_end(btn('Abrir no GitHub ↗',self.launch_documentation,'primary'),False,False,0)
            b.pack_start(toolbar,False,False,0)
            view=Gtk.TextView();view.get_style_context().add_class('reading-view');view.set_editable(False);view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR);view.set_left_margin(16);view.set_right_margin(16);view.set_top_margin(10);view.set_bottom_margin(10);view.set_pixels_above_lines(3);view.set_pixels_below_lines(4)
            b.pack_start(framed(scroller(view),'Instruções de consulta' if key=='guide' else 'Manual técnico e operacional'),True,True,0)
            b.pack_start(btn('Voltar ao menu',lambda *_:self.dashboard()),False,False,0)
            self.stack.add_named(scroller(b),key);self.readers[key]=(heading,selector,view,filename)
            selector.connect('changed',self.reader_jump,key)
    def reader_jump(self,selector,key):
        idx=selector.get_active();view=self.readers[key][2];bf=view.get_buffer();mark=bf.get_mark('section-'+str(idx))
        if mark is not None and self.stack.get_visible_child_name()==key:
            view.scroll_to_iter(bf.get_iter_at_mark(mark),0.05,True,0,0)
        if key=='guide':
            total=selector.get_model().iter_n_children(None)
            previous,following,status=self.guide_controls
            previous.set_sensitive(idx>0)
            following.set_sensitive(0<=idx<total-1)
            status.set_text(f'{idx+1} de {total}' if idx>=0 else '')
    def apply_reader_colors(self,buffer,theme):
        table=buffer.get_tag_table()
        if table.lookup('heading') is None:return
        mono=theme in (THEMES['Monocromático'],THEMES['Dark Monocromático'])
        dark=theme in (THEMES['Dark Mode'],THEMES['Dark Monocromático'])
        strong='#444444' if mono else ('#244f85' if dark else '#16477c')
        table.lookup('heading').set_property('paragraph-background',strong)
        for name in ('body','step','command'):
            table.lookup(name).set_property('foreground',theme['text'])
        for name in ('step','command'):
            table.lookup(name).set_property('paragraph-background',theme['hover'])
        table.lookup('notice').set_property('foreground',theme['warn'])

    def fill_reader(self,key,content):
        _,selector,view,_=self.readers[key];t=THEMES[self.theme];bf=Gtk.TextBuffer();view.set_buffer(bf)
        mono=self.theme in ('Monocromático','Dark Monocromático');dark=self.theme in ('Dark Mode','Dark Monocromático')
        strong='#444444' if mono else ('#244f85' if dark else '#16477c')
        bf.create_tag('heading',foreground='#ffffff',paragraph_background=strong,weight=Pango.Weight.BOLD,scale=1.18,pixels_above_lines=12,pixels_below_lines=9)
        bf.create_tag('step',foreground=t['text'],paragraph_background=t['hover'],weight=Pango.Weight.BOLD,pixels_above_lines=7,pixels_below_lines=4)
        bf.create_tag('notice',foreground=t['warn'],weight=Pango.Weight.BOLD,left_margin=12,pixels_above_lines=6)
        bf.create_tag('command',foreground=t['text'],paragraph_background=t['hover'],family='Monospace',left_margin=12,pixels_above_lines=6,pixels_below_lines=6)
        bf.create_tag('body',foreground=t['text'],left_margin=12,pixels_below_lines=6)
        selector.remove_all();index=0
        for line in content.splitlines():
            clean=line.strip();style='body'
            is_heading=clean.startswith('# ') or (key=='manual' and len(clean)>4 and clean.isupper() and any(c.isalpha() for c in clean))
            if is_heading:
                clean=clean[2:] if clean.startswith('# ') else clean
                bf.create_mark('section-'+str(index),bf.get_end_iter(),True);selector.append_text(clean);index+=1;style='heading'
            elif clean.startswith('> '):clean=clean[2:];style='step' if clean.startswith('PASSO') else 'command'
            elif clean.startswith('! '):clean=clean[2:];style='notice' if any(w in clean for w in ('ATENÇÃO','IMPORTANTE','NÃO ENCONTRO')) else 'step'
            elif clean.startswith(('bash ','sudo ','/usr/bin/python3 ','mount ','sha256sum ','systemctl ','journalctl ')):style='command'
            bf.insert_with_tags_by_name(bf.get_end_iter(),clean+'\n',style)
        bf.place_cursor(bf.get_start_iter())
        selector.set_active(0)
    def show_text(self,title,content):
        key='manual' if title in ('Manual Desktop','Documentação do programa') else 'guide'
        heading,_,view,_=self.readers[key]
        heading.set_text('Guia de Consultas' if key=='guide' else title.upper())
        self.show(key)
        if not view.get_buffer().get_char_count():self.fill_reader(key,content)

class App(Gtk.Application):
    def __init__(self):super().__init__(application_id='br.com.mudaamb.NativeDesktop',flags=Gio.ApplicationFlags.FLAGS_NONE)
    def do_activate(self):
        w=self.get_active_window()
        if w is None:w=Desktop(self)
        w.present()
if __name__=='__main__':sys.exit(App().run(sys.argv))
__MUDA_NATIVE_PAYLOAD_3_6cce37788abe__

cat > "$stage/runner.py" <<'__MUDA_NATIVE_PAYLOAD_4_33ff7cdf43df__'
#!/usr/bin/python3
# MUDA-AMB Desktop | Everaldo Costa Silva | MIT
"""Executa o motor nativo e exporta relatórios como usuário comum."""
import codecs,csv,datetime,html,json,os,platform,pwd,re,subprocess,sys,tempfile,stat,shutil
from contextlib import contextmanager
from pathlib import Path
ENGINE='/usr/local/libexec/muda-amb-desktop/current/engine.py'
HOME=Path(pwd.getpwuid(os.getuid()).pw_dir)
ROOT=HOME/'.local/share/muda-amb-native/relatorios'
ANSI=re.compile(r'\x1b(?:\[[0-?]*[ -/]*[@-~]|\][^\x07\x1b]*(?:\x07|\x1b\\))')
ALLOWED={'inventory','prepare','prepare-skip','swap','duplicates','catalog','verify','restore','prune','reboot','scan'}

def private_dir(p):
    p.mkdir(parents=True,exist_ok=True,mode=0o700)
    st=p.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=os.getuid() or st.st_mode&0o077:raise RuntimeError('Diretório de relatório inseguro: '+str(p))
    return p

def clean(s): return ''.join(c for c in ANSI.sub('',s) if c in '\n\r\t' or ord(c)>=32 and ord(c)!=127).replace('\r\n','\n').replace('\r','\n')

@contextmanager
def report_output(destination):
    fd,name=tempfile.mkstemp(prefix='.relatorio-',dir=destination.parent)
    try:
        with os.fdopen(fd,'w',encoding='utf-8',newline='') as output:
            os.fchmod(output.fileno(),0o600)
            yield output
        os.replace(name,destination)
    finally:
        if os.path.exists(name):os.unlink(name)

def export(p,meta,lines):
    for key,fn in [('txt','registro.txt'),('html','registro.html'),('csv','registro.csv'),('json','registro.json')]:
        with report_output(p/fn) as f:
            if key=='txt':
                f.write('\n'.join(str(k)+': '+str(v) for k,v in meta.items())+'\n\n'+'\n'.join(lines)+'\n')
            elif key=='json':json.dump({'execucao':meta,'registros':lines},f,ensure_ascii=False,indent=2)
            elif key=='csv':
                writer=csv.writer(f);writer.writerow(['linha','registro']);writer.writerow([0,json.dumps(meta,ensure_ascii=False)])
                for i,line in enumerate(lines,1):writer.writerow([i,"'"+line if line.lstrip().startswith(('=','+','-','@')) else line])
            else:
                html_report(f,meta,lines)

def html_report(file,meta,lines):
    file.write("""<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>MUDA-AMB Desktop</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#eef2f8;color:#182033;font:16px "Cantarell","Noto Sans",system-ui,sans-serif}
.banner{width:100%;background:#f97316;background:linear-gradient(108deg,#f97316 0%,#fde047 50%,#f43f3f 100%);padding:clamp(2rem,6vw,4.5rem) max(1rem,calc((100% - 65rem)/2));color:#261304}
.banner h1{margin:0;font-size:clamp(2rem,5vw,3.5rem);line-height:1.16}
.banner p{margin:.5rem 0 0;font-weight:700}
main,footer{width:min(65rem,calc(100% - 2rem));margin:1.4rem auto}
section{background:#fff;border:1px solid #d5ddeb;border-radius:.8rem;padding:clamp(.8rem,2.5vw,1.35rem);margin-bottom:1rem}
h2{font-size:1.15rem;margin:0 0 .75rem}
dl{display:grid;grid-template-columns:minmax(7rem,max-content) minmax(0,1fr);gap:.5rem 1rem;margin:0}
dt{font-weight:700}dd{margin:0;overflow-wrap:anywhere}
pre{background:#111827;color:#e7eefb;padding:1rem;border-radius:.55rem;white-space:pre-wrap;overflow-wrap:anywhere;margin:0;font: .88rem/1.55 ui-monospace,monospace}
footer{color:#43516a;font-size:.88rem}
</style></head><body>
<header class="banner"><h1>MUDA-AMB Desktop</h1><p>Relatório de execução</p></header>
<main><section><h2>Dados da operação</h2><dl>""")
    for key,value in meta.items():
        file.write('<dt>'+html.escape(str(key))+'</dt><dd>'+html.escape(str(value))+'</dd>')
    file.write('</dl></section><section><h2>Registro da execução</h2><pre>')
    file.write(html.escape('\n'.join(lines)))
    file.write('</pre></section></main><footer>Everaldo Costa Silva | MIT</footer></body></html>')


def main():
    if os.geteuid()==0:raise RuntimeError('Executor de relatórios não deve executar como root.')
    os.umask(0o077)
    if len(sys.argv)<2 or sys.argv[1] not in ALLOWED:raise RuntimeError('Operação inválida.')
    op=sys.argv[1];args=sys.argv[2:]
    if op=='swap':
        if args not in [[str(i)] for i in range(1,7)]:raise RuntimeError('Menu inválido.')
    elif op=='restore':
        if len(args)!=1 or not re.fullmatch(r'completo-[0-9A-Za-z-]+',args[0]):raise RuntimeError('Ponto de backup inválido.')
    elif op=='verify':
        if len(args)>1 or args and not re.fullmatch(r'completo-[0-9A-Za-z-]+',args[0]):raise RuntimeError('Ponto inválido.')
    elif args:raise RuntimeError('Argumentos não previstos.')
    private_dir(ROOT.parent);private_dir(ROOT)
    prefix=op+'-'+datetime.datetime.now().strftime('%Y%m%d-%H%M%S')+'-'
    run_id=os.environ.get('MUDA_AMB_RUN_ID','')
    progress_file=None
    if re.fullmatch(r'[0-9a-f]{32}',run_id):
        progress_file=ROOT/('.andamento-'+run_id)
        p=ROOT/(prefix+run_id)
        p.mkdir(mode=0o700)
    else:
        p=Path(tempfile.mkdtemp(prefix=prefix,dir=ROOT))
    meta={'programa':'MUDA-AMB Desktop','operacao':op,'argumento':' '.join(args),'inicio':datetime.datetime.now().isoformat(timespec='seconds'),'kernel':platform.release(),'arquitetura':platform.machine(),'usuario':pwd.getpwuid(os.getuid()).pw_name}
    command=['/usr/bin/python3','-I','-B',ENGINE,op]+args
    needs_root=op!='inventory'
    if op in ('prepare-skip','scan'):
        probe=subprocess.run(['/usr/bin/python3','-I','-B',ENGINE,'check-tools'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=False)
        needs_root=probe.returncode!=0
    env=dict(os.environ,PATH='/usr/sbin:/usr/bin:/sbin:/bin')
    for key in ('PYTHONPATH','PYTHONHOME','SUDO_ASKPASS','MUDA_AMB_RUN_ID'):
        env.pop(key,None)
    def set_stage(stage):
        if progress_file is None:return
        try:
            with report_output(progress_file) as status:
                status.write(stage)
        except OSError:
            pass

    lines=[]
    rc=1
    with open(p/'registro.log','x',encoding='utf-8',buffering=1) as log:
        os.fchmod(log.fileno(),0o600)
        pending=''
        decoder=codecs.getincrementaldecoder('utf-8')(errors='replace')
        def record(text):
            text=clean(text)
            log.write(text)
            for line in text.splitlines():
                lines.append(line)
                if line.startswith('[ETAPA] ') and 8<len(line)<=100 and line.isprintable():
                    set_stage(line[8:])
        try:
            if needs_root:
                sudo=shutil.which('sudo',path=env['PATH'])
                if not sudo:raise RuntimeError('sudo não disponível.')
                askpass=Path(__file__).resolve().with_name('askpass.py')
                if not os.access(askpass,os.X_OK):
                    raise RuntimeError('Janela de autenticação indisponível. Reinstale o MUDA-AMB Desktop.')
                env['SUDO_ASKPASS']=str(askpass)
                command=[sudo,'-A','--']+command
            set_stage('Autorização administrativa' if needs_root else 'Iniciando execução')
            with subprocess.Popen(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=env) as child:
                while True:
                    data=child.stdout.read1(65536)
                    if not data:break
                    # Forward prompts as soon as they arrive, even without a newline.
                    sys.stdout.buffer.write(data)
                    sys.stdout.buffer.flush()
                    text=pending+decoder.decode(data)
                    end=text.rfind('\n')+1
                    if end:record(text[:end])
                    pending=text[end:]
                rc=child.wait()
        except (OSError,RuntimeError,KeyboardInterrupt) as exc:
            message='[ERRO] '+str(exc or 'Interrompido')
            print(message,flush=True)
            pending+=('\n' if pending else '')+message+'\n'
        finally:
            tail=pending+decoder.decode(b'',final=True)
            if tail:record(tail)
            meta.update(fim=datetime.datetime.now().isoformat(timespec='seconds'),
                        codigo_saida=rc if rc>=0 else 128-rc,
                        erros=sum('[ERRO]' in x for x in lines),
                        alertas=sum('[AVISO]' in x for x in lines),
                        sucessos=sum('[OK]' in x for x in lines))
            set_stage('Gerando relatórios' if rc==0 else 'Registrando falha ou cancelamento')
            export(p,meta,lines)
    print('\n[INFO] Relatórios: '+str(p),flush=True)
    return rc if rc>=0 else 128-rc
if __name__=='__main__':
    try:sys.exit(main())
    except (OSError,RuntimeError,ValueError) as e:print('[ERRO] '+str(e),flush=True);sys.exit(1)
__MUDA_NATIVE_PAYLOAD_4_33ff7cdf43df__

cat > "$stage/root_setup.py" <<'__MUDA_NATIVE_PAYLOAD_5_27aae0ebe44d__'
# MUDA-AMB Desktop | Everaldo Costa Silva | MIT
import os, sys, stat, tempfile, hashlib, shutil
from pathlib import Path
if os.geteuid()!=0:sys.exit('Instalação do motor exige root.')
os.umask(0o077)
source=Path(sys.argv[1]); dest=Path('/usr/local/libexec/muda-amb-desktop')
for p in [*reversed(dest.parents),dest]:
    if not os.path.lexists(p):p.mkdir(mode=0o755);p.chmod(0o755)
    st=p.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=0 or st.st_mode&0o022:sys.exit('Diretório administrativo inseguro: '+str(p))
# Recusa reinstalação concorrente e arquivos estranhos; o pacote não modifica sudoers.
import fcntl
lock=os.open(dest,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
files=('engine.py','archive.py','compress.py','LICENSE')
for n in files:
    p=dest/n
    if os.path.lexists(p):
        st=p.lstat()
        if not stat.S_ISREG(st.st_mode) or st.st_uid!=0 or st.st_nlink!=1 or st.st_mode&0o022:sys.exit('Arquivo administrativo inseguro: '+str(p))
        if n!='LICENSE' and 'MUDA-AMB Desktop | Everaldo Costa Silva' not in p.read_text(encoding='utf-8',errors='replace')[:512]:sys.exit('Arquivo não pertence ao programa: '+str(p))
# Gravações atômicas por arquivo; não modifica motor enquanto houver uma operação ativa.
state=Path('/var/lib/muda-amb-desktop');statefd=None
for p in [*reversed(state.parents),state]:
    if not os.path.lexists(p):p.mkdir(mode=0o755);p.chmod(0o755)
    st=p.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=0 or st.st_mode&0o022:sys.exit('Diretório de estado inseguro: '+str(p))
if os.path.lexists(state):
    st=state.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=0 or st.st_mode&0o022:sys.exit('Estado administrativo inseguro.')
    statefd=os.open(state,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW);fcntl.flock(statefd,fcntl.LOCK_EX|fcntl.LOCK_NB)
    if any(os.path.lexists(state/n) for n in ('rollback-em-andamento','reboot-bloqueado')):sys.exit('Recuperação pendente; motor anterior preservado.')
payload={n:(source/n).read_bytes() for n in files}
for n,data in payload.items():
    if n.endswith('.py'):compile(data,n,'exec')
version=hashlib.sha256(b''.join(n.encode()+payload[n] for n in files)).hexdigest()[:24]
versions=dest/'versions'
if not os.path.lexists(versions):versions.mkdir(mode=0o755);versions.chmod(0o755)
s=versions.lstat()
if not stat.S_ISDIR(s.st_mode) or s.st_uid!=0 or s.st_mode&0o022:sys.exit('Diretório de versões inseguro.')
ver=versions/version
if os.path.lexists(ver):
    s=ver.lstat()
    if not stat.S_ISDIR(s.st_mode) or s.st_uid!=0 or s.st_mode&0o022:sys.exit('Versão administrativa insegura.')
    for n,data in payload.items():
        p=ver/n;s=p.lstat()
        if not stat.S_ISREG(s.st_mode) or s.st_uid!=0 or s.st_nlink!=1 or s.st_mode&0o022 or p.read_bytes()!=data:sys.exit('Versão administrativa divergente: '+str(p))
else:
    tmp=Path(tempfile.mkdtemp(prefix='.install-',dir=versions))
    try:
        for n,data in payload.items():
            p=tmp/n
            with open(p,'xb') as f:f.write(data);f.flush();os.fchmod(f.fileno(),0o644);os.fsync(f.fileno())
        tmp.chmod(0o755);os.rename(tmp,ver)
    finally:
        if tmp.exists():
            for n in files:
                p=tmp/n
                if p.exists():p.unlink()
            tmp.rmdir()
current=dest/'current'
if os.path.lexists(current):
    if not current.is_symlink() or current.lstat().st_uid!=0 or current.resolve().parent!=versions:sys.exit('Ponteiro de versão administrativa inseguro.')
with tempfile.TemporaryDirectory(prefix='.switch-',dir=dest) as d:
    link=Path(d)/'current';link.symlink_to(ver);os.replace(link,current)
print('[OK] Motor Python administrativo instalado em '+str(current/'engine.py'))
__MUDA_NATIVE_PAYLOAD_5_27aae0ebe44d__

cat > "$stage/askpass.py" <<'__MUDA_ASKPASS_R09_d06566c70b10__'
#!/usr/bin/python3 -I
"""Janela de autenticação chamada pelo sudo com um canal privado de saída."""
import os
import sys

import gi
gi.require_version('Gtk','3.0')
from gi.repository import Gtk

def main():
    if os.geteuid()==0:
        return 1
    ready,_=Gtk.init_check()
    if not ready:
        print('Não foi possível abrir a janela de autenticação do sudo.',file=sys.stderr)
        return 1
    dialog=Gtk.Dialog(title='MUDA-AMB Desktop | Autenticação administrativa',modal=True)
    dialog.set_keep_above(True)
    dialog.set_position(Gtk.WindowPosition.CENTER)
    dialog.set_default_size(440,-1)
    dialog.add_button('Cancelar',Gtk.ResponseType.CANCEL)
    dialog.add_button('Autorizar',Gtk.ResponseType.OK)
    dialog.set_default_response(Gtk.ResponseType.OK)
    content=dialog.get_content_area()
    content.set_border_width(15)
    content.set_spacing(8)
    description=Gtk.Label(label='Digite a senha solicitada pelo sudo para prosseguir.',xalign=0,wrap=True)
    prompt=Gtk.Label(label=sys.argv[1].strip() if len(sys.argv)>1 else 'Senha',xalign=0,wrap=True)
    field=Gtk.Entry(visibility=False,activates_default=True)
    field.set_input_purpose(Gtk.InputPurpose.PASSWORD)
    field.get_accessible().set_name('Senha do sudo')
    for widget in (description,prompt,field):content.pack_start(widget,False,False,0)
    dialog.show_all()
    dialog.present()
    field.grab_focus()
    response=dialog.run()
    secret=field.get_text() if response==Gtk.ResponseType.OK else None
    field.set_text('')
    dialog.destroy()
    if secret is None or '\n' in secret or '\r' in secret:return 1
    sys.stdout.write(secret+'\n')
    sys.stdout.flush()
    return 0

if __name__=='__main__':sys.exit(main())
__MUDA_ASKPASS_R09_d06566c70b10__

cat > "$stage/install.py" <<'__MUDA_NATIVE_PAYLOAD_6_b5171a0996cc__'
# Instalação local: arquivos e atalhos pertencem ao usuário, sem sudo.
import hashlib
import os
import pwd
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

MARKER='X-MUDA-AMB-Desktop=true'
FILES=('desktop.py','runner.py','askpass.py','menus.tsv','guia-login.txt','muda-amb.svg','MANUAL.txt','LICENSE')
if os.geteuid()==0: sys.exit('Instalador local não deve executar como root.')
uid=os.getuid(); home=Path(pwd.getpwuid(uid).pw_dir)
if not home.is_dir(): sys.exit('HOME da conta indisponível.')
stage=Path(sys.argv[1]); open_now=sys.argv[2]=='1'
os.umask(0o077)

def ensure_dir(path):
    path.mkdir(parents=True,exist_ok=True,mode=0o700)
    if not path.is_dir() or path.stat().st_uid!=uid: raise RuntimeError('Diretório de destino não pertence ao usuário: '+str(path))
    return path

def ensure_private(path):
    ensure_dir(path)
    st=path.lstat()
    if not stat.S_ISDIR(st.st_mode) or st.st_uid!=uid or st.st_mode & 0o077:
        raise RuntimeError('Diretório privado inseguro: '+str(path))
    return path

def atomic_write(path,data,mode,marker=None):
    ensure_dir(path.parent)
    if path.exists() or path.is_symlink():
        st=path.lstat()
        if not stat.S_ISREG(st.st_mode) or st.st_uid!=uid or st.st_nlink!=1:
            raise RuntimeError('Destino existente inseguro: '+str(path))
        if marker and marker not in path.read_text(encoding='utf-8',errors='replace'):
            raise RuntimeError('Arquivo existente não pertence ao MUDA-AMB; preservado: '+str(path))
    fd,tmp=tempfile.mkstemp(prefix='.muda-',dir=str(path.parent))
    try:
        with os.fdopen(fd,'wb') as f: f.write(data); f.flush(); os.fsync(f.fileno()); os.fchmod(f.fileno(),mode)
        os.replace(tmp,str(path))
    finally:
        try: os.unlink(tmp)
        except FileNotFoundError: pass

def userdir_desktop():
    if shutil.which('xdg-user-dir'):
        try:
            val=subprocess.check_output(['xdg-user-dir','DESKTOP'],env=dict(os.environ,HOME=str(home)),text=True,timeout=5).strip()
            p=Path(val)
            if p.is_absolute() and p!=home: return p
        except (OSError,subprocess.SubprocessError): pass
    cfg=Path(os.environ.get('XDG_CONFIG_HOME',str(home/'.config')))/'user-dirs.dirs'
    try:
        for line in cfg.read_text(encoding='utf-8').splitlines():
            if line.startswith('XDG_DESKTOP_DIR='):
                vals=shlex.split(line.split('=',1)[1],posix=True)
                if len(vals)==1:
                    val=vals[0].replace('${HOME}',str(home)).replace('$HOME',str(home))
                    p=Path(val)
                    if p.is_absolute() and p!=home: return p
    except (OSError,ValueError): pass
    for name in ('Área de trabalho','Desktop'):
        if (home/name).is_dir(): return home/name
    return home/('Área de trabalho' if os.environ.get('LANG','').lower().startswith('pt') else 'Desktop')

def desktop_string(s):
    if any(ord(c)<32 for c in s): raise ValueError('Caminho com caractere de controle')
    return s.replace('\\','\\\\')

def exec_arg(s):
    # Especificação Desktop Entry: primeiro escape da sintaxe do argumento,
    # depois escape do valor do campo. '%' literal é representado por '%%'.
    if any(ord(c)<32 for c in s): raise ValueError('Caminho com caractere de controle')
    s=s.replace('%','%%')
    s='"'+''.join(('\\'+c if c in '\\"$`' else c) for c in s)+'"'
    return desktop_string(s)

def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()

def main():
    dataenv=os.environ.get('XDG_DATA_HOME','')
    datadir=Path(dataenv) if dataenv and Path(dataenv).is_absolute() else home/'.local/share'
    ensure_dir(datadir)
    base=ensure_private(datadir/'muda-amb-native')
    versions=ensure_private(base/'versions')
    h=hashlib.sha256()
    for name in FILES: h.update(name.encode()); h.update((stage/name).read_bytes())
    ver=versions/h.hexdigest()[:20]
    if ver.exists() or ver.is_symlink():
        ensure_private(ver)
        for name in FILES:
            file=ver/name
            if not file.is_file() or file.is_symlink() or digest(file)!=digest(stage/name):
                raise RuntimeError('Versão já existente alterada; preservada: '+str(file))
    else:
        temp=Path(tempfile.mkdtemp(prefix='.install-',dir=str(versions)))
        try:
            for name in FILES:
                path=temp/name; path.write_bytes((stage/name).read_bytes()); path.chmod(0o700 if name=='askpass.py' else 0o600)
            os.rename(str(temp),str(ver))
        finally:
            if temp.exists():
                for name in FILES:
                    try: (temp/name).unlink()
                    except FileNotFoundError: pass
                temp.rmdir()
    # Launch directly with an isolated system Python. No shell interpolation in desktop entry.
    launcher=home/'.local/bin/muda-amb-desktop'
    content='#!/usr/bin/python3 -I\n# '+MARKER+'\nimport os\nimport sys\nif os.geteuid()==0: sys.exit("Execute como usuário comum.")\nos.environ.pop("PYTHONPATH",None)\nos.environ.pop("PYTHONHOME",None)\nos.execv("/usr/bin/python3",["/usr/bin/python3","-I","-B",'+repr(str(ver/'desktop.py'))+'])\n'
    atomic_write(launcher,content.encode(),0o700,MARKER)
    deskentry='[Desktop Entry]\nType=Application\nVersion=1.0\nName=MUDA-AMB Desktop\nComment=Gerenciador Sênior de Ambientes Linux\nExec='+exec_arg(str(launcher))+'\nIcon='+desktop_string(str(ver/'muda-amb.svg'))+'\nTerminal=false\nCategories=System;Settings;\nStartupNotify=true\n'+MARKER+'\n'
    applications=datadir/'applications'/'br.com.mudaamb.Desktop.desktop'
    desktop=userdir_desktop()/'MUDA-AMB.desktop'
    atomic_write(applications,deskentry.encode('utf-8'),0o644,MARKER)
    atomic_write(desktop,deskentry.encode('utf-8'),0o755,MARKER)
    if shutil.which('update-desktop-database'):
        subprocess.run(['update-desktop-database',str(applications.parent)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=False)
    print('\n[OK] MUDA-AMB Desktop instalado para '+pwd.getpwuid(uid).pw_name)
    print('[OK] Atalho na área de trabalho: '+str(desktop))
    print('[OK] Menu de aplicativos: '+str(applications))
    print('[OK] Executável: '+str(launcher))
    print('[OK] Projeto independente: '+str(ver/'desktop.py'))
    print('[OK] Motor administrativo: /usr/local/libexec/muda-amb-desktop/current/engine.py')
    print('Se o desktop exigir autorização, escolha Permitir lançamento. Alguns ambientes ocultam ícones na área de trabalho; utilize o menu de aplicativos nesses casos.')
    print('A preparação, instalação de desktops e backup só começam após a sua escolha dentro do programa.')
    if open_now and (os.environ.get('DISPLAY') or os.environ.get('WAYLAND_DISPLAY')):
        # A interface é executada diretamente pelo Python, sem Bash.
        subprocess.Popen([str(launcher)],stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,start_new_session=True,close_fds=True)
        print('[INFO] Abertura da interface solicitada. Se não aparecer, abra o atalho ou execute: '+shlex.quote(str(launcher)))
    else:
        print('Abra o atalho na área de trabalho ou execute: '+shlex.quote(str(launcher)))

try: main()
except (OSError,RuntimeError,ValueError) as exc: sys.exit('[ERRO] '+str(exc))
__MUDA_NATIVE_PAYLOAD_6_b5171a0996cc__

cat > "$stage/menus.tsv" <<'__MUDA_NATIVE_PAYLOAD_7_a1e98b0db604__'
1	TROCAR para LXQt
2	TROCAR para GNOME
3	TROCAR para KDE Plasma
4	TROCAR para Cinnamon
5	TROCAR para XFCE
6	TROCAR para MATE
7	Arrumar duplicatas no menu de LOGIN
8	Consultar backup da PREPARAÇÃO
9	Rollback usando o BKP da preparação
10	Varredura do sistema pré- execução
11	Abrir relatórios das TROCAS
12	Documentação do programa
13	Verificar LOG da preparação
14	Deletar backup anterior
15	Reboot do Sistema
16	COMO ENTRAR NO NOVO AMBIENTE
__MUDA_NATIVE_PAYLOAD_7_a1e98b0db604__

cat > "$stage/guia-login.txt" <<'__MUDA_NATIVE_PAYLOAD_8_30b9173e7776__'
# 01 | PREPARAÇÃO — ANTES DE TROCAR
! OBJETIVO: entrar em outro desktop sem reinstalar o Linux.
Este guia considera os seis ambientes já instalados e disponíveis para login. O gerenciador de login (LightDM, GDM ou SDDM) apresenta a lista de sessões; ele não é o ambiente gráfico.
> PASSO 1 — Salve os arquivos e feche os programas.
> PASSO 2 — No desktop atual, encerre a sessão conforme a seção 03.
> PASSO 3 — Aguarde a tela de login. Se o MUDA-AMB solicitar reinicialização após instalação bem-sucedida, siga essa orientação primeiro.
> PASSO 4 — ESCOLHA O AMBIENTE GRÁFICO NA TELA DE LOGIN.
O seletor de sessão é um botão ou menu que permite escolher qual desktop será iniciado após a autenticação. Não é o campo de senha, o seletor de idioma nem o botão de desligamento.
! LIGHTDM GTK: selecione seu usuário e procure na barra superior o ícone de sessão, que pode mostrar o símbolo do desktop atual. Clique nele para abrir a lista de ambientes.
! LIGHTDM SLICK GREETER: procure o ícone de sessão próximo ao nome do usuário. Clique nele e escolha o desktop na lista apresentada.
! GDM / GDM3: clique no seu usuário. Quando aparecer o campo da senha, procure a engrenagem, normalmente no canto inferior direito. Clique na engrenagem para abrir a lista de sessões, antes de confirmar a senha.
! SDDM: no tema Breeze, procure Desktop Session ou Session, normalmente na parte inferior esquerda. Clique no seletor para expandir a lista. Em outros temas, procure um menu equivalente.
! QUAL AMBIENTE ESCOLHER?
LXQt: selecione LXQt ou LXQt X11, se disponível.
GNOME: selecione GNOME ou Ubuntu, conforme a sessão instalada.
KDE Plasma: selecione Plasma, Plasma (X11) ou Plasma (Wayland), conforme as opções disponíveis.
Cinnamon: selecione Cinnamon.
XFCE: selecione Xfce Session, Sessão Xfce, XFCE ou Xubuntu.
MATE: selecione MATE ou Sessão MATE.
> PASSO 5 — Clique no nome do ambiente desejado. Confira a escolha indicada pelo seletor, quando houver indicação visível. Digite a senha habitual e pressione Enter ou o botão de entrada. Aguarde o carregamento do desktop.
! NÃO ENCONTRO O SELETOR: confirme que encerrou a sessão, em vez de apenas bloquear a tela. Selecione primeiro seu usuário. Procure pelos ícones e menus descritos acima. O tema pode mudar a posição do seletor, e alguns gerenciadores o ocultam quando há somente uma sessão disponível. Não confunda a seleção de sessão com a escolha de usuário.
! NÃO ENCONTRO O DESKTOP: não escolha outro ambiente supondo que seja equivalente. Consulte as sessões registradas e as orientações da seção 11. Se o login automático impedir a escolha, encerre a sessão para retornar à tela de login.
! ATENÇÃO: bloquear a tela não encerra a sessão. Não é necessário desligar o computador para uma troca normal de desktop.
Use sua conta e senha habituais. Os arquivos pessoais permanecem no mesmo diretório; as preferências visuais podem variar entre desktops.

# 02 | ONDE ESCOLHER O NOVO AMBIENTE
! LIGHTDM — Tela de login comum em XFCE, LXQt, MATE e Cinnamon.
No GTK Greeter, procure o ícone de sessão na barra superior. No Slick Greeter, procure o ícone associado ao usuário. Abra a lista e selecione o ambiente desejado antes de autenticar.
! GDM / GDM3 — Tela de login típica do GNOME.
Selecione seu usuário. Na tela de senha, procure a engrenagem, geralmente no canto inferior direito. Abra a lista, escolha a sessão e só então confirme a senha.
! SDDM — Tela de login típica do KDE Plasma.
No tema Breeze, procure Desktop Session / Session, geralmente na região inferior esquerda. Selecione o ambiente e autentique-se.
! IMPORTANTE: o seletor depende do gerenciador ATIVO, não do desktop que você deseja iniciar. A posição varia com o tema. O seletor pode não aparecer se houver apenas uma sessão compatível.

# 03 | COMO SAIR DO AMBIENTE ATUAL
! LXQt
Menu de aplicativos → Sair / Leave → Encerrar sessão (Logout).
! GNOME
Menu do sistema, no canto superior direito → Desligar / Encerrar sessão → Encerrar sessão. Confirme se solicitado.
! KDE PLASMA
Lançador de aplicativos → Sair / Leave → Encerrar sessão (Log Out).
! CINNAMON
Menu principal → Encerrar sessão (Log Out). Confirme a saída.
! XFCE
Menu de aplicativos → Encerrar sessão (Log Out). Na janela de saída, escolha Encerrar sessão.
! MATE
Menu Sistema → Encerrar sessão (Log Out), ou Menu principal → Sair, dependendo do layout.
Os nomes e posições podem variar conforme a tradução, a versão e a configuração dos menus.

# 04 | ACESSAR O LXQt
> PASSO 1 — Salve seu trabalho e encerre a sessão do desktop em uso. No menu de saída, escolha Encerrar sessão / Log Out, e não Bloquear tela, Suspender ou Desligar.
> PASSO 2 — Aguarde a tela de login. Selecione sua conta de usuário, quando solicitado. Ainda não confirme a senha.
> PASSO 3 — IDENTIFIQUE A TELA DE LOGIN E ABRA O SELETOR.
! LIGHTDM GTK: procure o ícone de sessão na barra superior, normalmente próximo ao canto direito. Clique nele. Pode mostrar um símbolo de desktop ou o nome da sessão atual.
! LIGHTDM SLICK GREETER: procure o pequeno ícone de sessão junto ao nome do usuário. Clique para expandir a lista.
! GDM / GDM3: clique no nome do usuário para mostrar o campo de senha. Procure a engrenagem na tela de autenticação, geralmente no canto inferior direito, e clique nela antes de entrar.
! SDDM: procure Desktop Session / Session na tela de login, geralmente no canto inferior esquerdo do tema Breeze. Clique no nome da sessão atual ou na seta do seletor.
A posição dos controles depende do tema. Use as instruções do gerenciador realmente ativo, mesmo se estiver entrando em um desktop diferente daquele normalmente associado a ele.
> PASSO 4 — ESCOLHA O DESKTOP NA LISTA ABERTA.
! SELECIONE: LXQt ou LXQt X11, se listado.
Clique no nome correspondente. O menu pode fechar automaticamente; confira o nome ou ícone selecionado, se exibido. Se o nome não estiver na lista, não prossiga supondo que outra sessão seja equivalente.
> PASSO 5 — Digite a senha da sua conta Linux e pressione Enter ou clique em Entrar / Log In. Aguarde o carregamento completo. Não reinicie o computador durante o carregamento normal.
> PASSO 6 — CONFIRME O AMBIENTE.
Confira painel LXQt, menu de aplicativos e PCManFM-Qt. Abra um terminal e execute:
! echo "$XDG_CURRENT_DESKTOP"
! echo "$DESKTOP_SESSION"
Os identificadores podem variar conforme a distribuição. Se houver LXQt Wayland, use essa variante somente quando instalada e configurada.
! SE O SELETOR NÃO APARECER: confira se está na tela de login após encerrar a sessão, e não na tela bloqueada. Selecione o usuário primeiro. Se houver apenas uma sessão compatível, o seletor pode ficar oculto. Consulte as sessões registradas conforme a seção 11.

# 05 | ACESSAR O GNOME
> PASSO 1 — Salve seu trabalho e encerre a sessão do desktop em uso. No menu de saída, escolha Encerrar sessão / Log Out, e não Bloquear tela, Suspender ou Desligar.
> PASSO 2 — Aguarde a tela de login. Selecione sua conta de usuário, quando solicitado. Ainda não confirme a senha.
> PASSO 3 — IDENTIFIQUE A TELA DE LOGIN E ABRA O SELETOR.
! LIGHTDM GTK: procure o ícone de sessão na barra superior, normalmente próximo ao canto direito. Clique nele. Pode mostrar um símbolo de desktop ou o nome da sessão atual.
! LIGHTDM SLICK GREETER: procure o pequeno ícone de sessão junto ao nome do usuário. Clique para expandir a lista.
! GDM / GDM3: clique no nome do usuário para mostrar o campo de senha. Procure a engrenagem na tela de autenticação, geralmente no canto inferior direito, e clique nela antes de entrar.
! SDDM: procure Desktop Session / Session na tela de login, geralmente no canto inferior esquerdo do tema Breeze. Clique no nome da sessão atual ou na seta do seletor.
A posição dos controles depende do tema. Use as instruções do gerenciador realmente ativo, mesmo se estiver entrando em um desktop diferente daquele normalmente associado a ele.
> PASSO 4 — ESCOLHA O DESKTOP NA LISTA ABERTA.
! SELECIONE: GNOME ou Ubuntu (sessão personalizada do GNOME).
Clique no nome correspondente. O menu pode fechar automaticamente; confira o nome ou ícone selecionado, se exibido. Se o nome não estiver na lista, não prossiga supondo que outra sessão seja equivalente.
> PASSO 5 — Digite a senha da sua conta Linux e pressione Enter ou clique em Entrar / Log In. Aguarde o carregamento completo. Não reinicie o computador durante o carregamento normal.
> PASSO 6 — CONFIRME O AMBIENTE.
Confira barra superior e visão de atividades. Abra um terminal e execute:
! echo "$XDG_CURRENT_DESKTOP"
! echo "$DESKTOP_SESSION"
Os identificadores podem variar conforme a distribuição. GNOME on Xorg ou Ubuntu on Xorg são variantes X11, quando oferecidas. Não confunda GNOME Classic com a sessão GNOME padrão.
! SE O SELETOR NÃO APARECER: confira se está na tela de login após encerrar a sessão, e não na tela bloqueada. Selecione o usuário primeiro. Se houver apenas uma sessão compatível, o seletor pode ficar oculto. Consulte as sessões registradas conforme a seção 11.

# 06 | ACESSAR O KDE PLASMA
> PASSO 1 — Salve seu trabalho e encerre a sessão do desktop em uso. No menu de saída, escolha Encerrar sessão / Log Out, e não Bloquear tela, Suspender ou Desligar.
> PASSO 2 — Aguarde a tela de login. Selecione sua conta de usuário, quando solicitado. Ainda não confirme a senha.
> PASSO 3 — IDENTIFIQUE A TELA DE LOGIN E ABRA O SELETOR.
! LIGHTDM GTK: procure o ícone de sessão na barra superior, normalmente próximo ao canto direito. Clique nele. Pode mostrar um símbolo de desktop ou o nome da sessão atual.
! LIGHTDM SLICK GREETER: procure o pequeno ícone de sessão junto ao nome do usuário. Clique para expandir a lista.
! GDM / GDM3: clique no nome do usuário para mostrar o campo de senha. Procure a engrenagem na tela de autenticação, geralmente no canto inferior direito, e clique nela antes de entrar.
! SDDM: procure Desktop Session / Session na tela de login, geralmente no canto inferior esquerdo do tema Breeze. Clique no nome da sessão atual ou na seta do seletor.
A posição dos controles depende do tema. Use as instruções do gerenciador realmente ativo, mesmo se estiver entrando em um desktop diferente daquele normalmente associado a ele.
> PASSO 4 — ESCOLHA O DESKTOP NA LISTA ABERTA.
! SELECIONE: Plasma, Plasma (X11) ou Plasma (Wayland).
Clique no nome correspondente. O menu pode fechar automaticamente; confira o nome ou ícone selecionado, se exibido. Se o nome não estiver na lista, não prossiga supondo que outra sessão seja equivalente.
> PASSO 5 — Digite a senha da sua conta Linux e pressione Enter ou clique em Entrar / Log In. Aguarde o carregamento completo. Não reinicie o computador durante o carregamento normal.
> PASSO 6 — CONFIRME O AMBIENTE.
Confira painel Plasma, lançador de aplicativos e Dolphin. Abra um terminal e execute:
! echo "$XDG_CURRENT_DESKTOP"
! echo "$DESKTOP_SESSION"
Os identificadores podem variar conforme a distribuição. Escolha uma variante efetivamente disponível. Se houver falha gráfica, teste a outra variante registrada.
! SE O SELETOR NÃO APARECER: confira se está na tela de login após encerrar a sessão, e não na tela bloqueada. Selecione o usuário primeiro. Se houver apenas uma sessão compatível, o seletor pode ficar oculto. Consulte as sessões registradas conforme a seção 11.

# 07 | ACESSAR O CINNAMON
> PASSO 1 — Salve seu trabalho e encerre a sessão do desktop em uso. No menu de saída, escolha Encerrar sessão / Log Out, e não Bloquear tela, Suspender ou Desligar.
> PASSO 2 — Aguarde a tela de login. Selecione sua conta de usuário, quando solicitado. Ainda não confirme a senha.
> PASSO 3 — IDENTIFIQUE A TELA DE LOGIN E ABRA O SELETOR.
! LIGHTDM GTK: procure o ícone de sessão na barra superior, normalmente próximo ao canto direito. Clique nele. Pode mostrar um símbolo de desktop ou o nome da sessão atual.
! LIGHTDM SLICK GREETER: procure o pequeno ícone de sessão junto ao nome do usuário. Clique para expandir a lista.
! GDM / GDM3: clique no nome do usuário para mostrar o campo de senha. Procure a engrenagem na tela de autenticação, geralmente no canto inferior direito, e clique nela antes de entrar.
! SDDM: procure Desktop Session / Session na tela de login, geralmente no canto inferior esquerdo do tema Breeze. Clique no nome da sessão atual ou na seta do seletor.
A posição dos controles depende do tema. Use as instruções do gerenciador realmente ativo, mesmo se estiver entrando em um desktop diferente daquele normalmente associado a ele.
> PASSO 4 — ESCOLHA O DESKTOP NA LISTA ABERTA.
! SELECIONE: Cinnamon.
Clique no nome correspondente. O menu pode fechar automaticamente; confira o nome ou ícone selecionado, se exibido. Se o nome não estiver na lista, não prossiga supondo que outra sessão seja equivalente.
> PASSO 5 — Digite a senha da sua conta Linux e pressione Enter ou clique em Entrar / Log In. Aguarde o carregamento completo. Não reinicie o computador durante o carregamento normal.
> PASSO 6 — CONFIRME O AMBIENTE.
Confira menu Cinnamon, painel e Nemo. Abra um terminal e execute:
! echo "$XDG_CURRENT_DESKTOP"
! echo "$DESKTOP_SESSION"
Os identificadores podem variar conforme a distribuição. Cinnamon (Software Rendering), quando oferecido, é uma alternativa para diagnóstico de aceleração gráfica.
! SE O SELETOR NÃO APARECER: confira se está na tela de login após encerrar a sessão, e não na tela bloqueada. Selecione o usuário primeiro. Se houver apenas uma sessão compatível, o seletor pode ficar oculto. Consulte as sessões registradas conforme a seção 11.

# 08 | ACESSAR O XFCE
> PASSO 1 — Salve seu trabalho e encerre a sessão do desktop em uso. No menu de saída, escolha Encerrar sessão / Log Out, e não Bloquear tela, Suspender ou Desligar.
> PASSO 2 — Aguarde a tela de login. Selecione sua conta de usuário, quando solicitado. Ainda não confirme a senha.
> PASSO 3 — IDENTIFIQUE A TELA DE LOGIN E ABRA O SELETOR.
! LIGHTDM GTK: procure o ícone de sessão na barra superior, normalmente próximo ao canto direito. Clique nele. Pode mostrar um símbolo de desktop ou o nome da sessão atual.
! LIGHTDM SLICK GREETER: procure o pequeno ícone de sessão junto ao nome do usuário. Clique para expandir a lista.
! GDM / GDM3: clique no nome do usuário para mostrar o campo de senha. Procure a engrenagem na tela de autenticação, geralmente no canto inferior direito, e clique nela antes de entrar.
! SDDM: procure Desktop Session / Session na tela de login, geralmente no canto inferior esquerdo do tema Breeze. Clique no nome da sessão atual ou na seta do seletor.
A posição dos controles depende do tema. Use as instruções do gerenciador realmente ativo, mesmo se estiver entrando em um desktop diferente daquele normalmente associado a ele.
> PASSO 4 — ESCOLHA O DESKTOP NA LISTA ABERTA.
! SELECIONE: Xfce Session, Sessão Xfce, XFCE ou Xubuntu.
Clique no nome correspondente. O menu pode fechar automaticamente; confira o nome ou ícone selecionado, se exibido. Se o nome não estiver na lista, não prossiga supondo que outra sessão seja equivalente.
> PASSO 5 — Digite a senha da sua conta Linux e pressione Enter ou clique em Entrar / Log In. Aguarde o carregamento completo. Não reinicie o computador durante o carregamento normal.
> PASSO 6 — CONFIRME O AMBIENTE.
Confira painel XFCE, menu de aplicativos e Thunar. Abra um terminal e execute:
! echo "$XDG_CURRENT_DESKTOP"
! echo "$DESKTOP_SESSION"
Os identificadores podem variar conforme a distribuição. Xubuntu é uma sessão XFCE personalizada pela distribuição.
! SE O SELETOR NÃO APARECER: confira se está na tela de login após encerrar a sessão, e não na tela bloqueada. Selecione o usuário primeiro. Se houver apenas uma sessão compatível, o seletor pode ficar oculto. Consulte as sessões registradas conforme a seção 11.

# 09 | ACESSAR O MATE
> PASSO 1 — Salve seu trabalho e encerre a sessão do desktop em uso. No menu de saída, escolha Encerrar sessão / Log Out, e não Bloquear tela, Suspender ou Desligar.
> PASSO 2 — Aguarde a tela de login. Selecione sua conta de usuário, quando solicitado. Ainda não confirme a senha.
> PASSO 3 — IDENTIFIQUE A TELA DE LOGIN E ABRA O SELETOR.
! LIGHTDM GTK: procure o ícone de sessão na barra superior, normalmente próximo ao canto direito. Clique nele. Pode mostrar um símbolo de desktop ou o nome da sessão atual.
! LIGHTDM SLICK GREETER: procure o pequeno ícone de sessão junto ao nome do usuário. Clique para expandir a lista.
! GDM / GDM3: clique no nome do usuário para mostrar o campo de senha. Procure a engrenagem na tela de autenticação, geralmente no canto inferior direito, e clique nela antes de entrar.
! SDDM: procure Desktop Session / Session na tela de login, geralmente no canto inferior esquerdo do tema Breeze. Clique no nome da sessão atual ou na seta do seletor.
A posição dos controles depende do tema. Use as instruções do gerenciador realmente ativo, mesmo se estiver entrando em um desktop diferente daquele normalmente associado a ele.
> PASSO 4 — ESCOLHA O DESKTOP NA LISTA ABERTA.
! SELECIONE: MATE ou Sessão MATE.
Clique no nome correspondente. O menu pode fechar automaticamente; confira o nome ou ícone selecionado, se exibido. Se o nome não estiver na lista, não prossiga supondo que outra sessão seja equivalente.
> PASSO 5 — Digite a senha da sua conta Linux e pressione Enter ou clique em Entrar / Log In. Aguarde o carregamento completo. Não reinicie o computador durante o carregamento normal.
> PASSO 6 — CONFIRME O AMBIENTE.
Confira painéis MATE, menu de aplicativos e Caja. Abra um terminal e execute:
! echo "$XDG_CURRENT_DESKTOP"
! echo "$DESKTOP_SESSION"
Os identificadores podem variar conforme a distribuição. O layout dos painéis pode variar conforme a distribuição.
! SE O SELETOR NÃO APARECER: confira se está na tela de login após encerrar a sessão, e não na tela bloqueada. Selecione o usuário primeiro. Se houver apenas uma sessão compatível, o seletor pode ficar oculto. Consulte as sessões registradas conforme a seção 11.

# 10 | CONFIRMAR O AMBIENTE E TROCAR NOVAMENTE
Abra um terminal no desktop recém-iniciado. Execute sem sudo:
! echo "$XDG_CURRENT_DESKTOP"
Mostra o ambiente gráfico atual.
! echo "$DESKTOP_SESSION"
Mostra o identificador da sessão, quando definido.
! echo "$XDG_SESSION_TYPE"
Mostra o tipo de sessão, normalmente x11 ou wayland.
Os nomes podem variar. Teste também os aplicativos e a conectividade antes de confirmar o funcionamento.
Para trocar novamente, encerre a sessão, escolha outro desktop no seletor e autentique-se. O gerenciador pode memorizar a última sessão utilizada. Se houver login automático, encerre a sessão para tentar acessar o seletor.

# 11 | QUANDO A SESSÃO NÃO APARECE OU NÃO ABRE
! CASO 1 — O ambiente não aparece na lista.
Confira as sessões registradas, sem alterar o sistema:
! ls /usr/share/xsessions
! ls /usr/share/wayland-sessions
Um diretório pode não existir. Arquivos de sessão registrados não garantem que o desktop esteja funcional ou seja compatível com o gerenciador ativo.
! CASO 2 — O login retorna à tela inicial ou apresenta tela preta.
Tente uma sessão alternativa já disponível. Se necessário, tente Ctrl+Alt+F3 para acessar um terminal virtual e autentique-se.
Em sistemas systemd, consulte o serviço e os registros:
! systemctl status display-manager --no-pager
! journalctl -b -u display-manager --no-pager
A tecla para retornar à interface gráfica varia conforme o sistema. Não reinicie à força se o MUDA-AMB informar instalação incompleta ou reboot bloqueado. Consulte o LOG e os relatórios.

# FIM DA LEITURA
! RESUMO: encerrar sessão → escolher desktop → autenticar → conferir.
Use 0 para voltar ao menu principal do MUDA-AMB.
__MUDA_NATIVE_PAYLOAD_8_30b9173e7776__

cat > "$stage/muda-amb.svg" <<'__MUDA_NATIVE_PAYLOAD_9_fc021bdf994a__'
<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">
  <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop stop-color="#a72620"/><stop offset="1" stop-color="#ff9a27"/></linearGradient></defs>
  <rect x="1" y="1" width="46" height="46" rx="10" fill="url(#g)"/>
  <rect x="8" y="10" width="32" height="24" rx="3" fill="#18243a" stroke="#fff" stroke-width="1.5"/>
  <path d="M13 17l5 5-5 5M22 27h10" fill="none" stroke="#fff" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"/>
  <path d="M24 34v6m-8 0h16" stroke="#fff" stroke-width="2.4" stroke-linecap="round"/>
</svg>
__MUDA_NATIVE_PAYLOAD_9_fc021bdf994a__

cat > "$stage/MANUAL.txt" <<'__MUDA_NATIVE_PAYLOAD_10_4452fd9b264c__'
MUDA-AMB Desktop
Gerenciador Sênior de Ambientes Linux
Everaldo Costa Silva | Licença MIT

PROJETO INDEPENDENTE
Aplicação gráfica GTK3/Python. O instalador muda-amb-desk.sh só instala; não existe dependência do muda-amb.sh, nem um motor Bash oculto. O terminal VTE é utilizado exclusivamente para detalhes das operações, autenticação sudo e confirmações nativas de pacotes. O código administrativo é Python, instalado sob propriedade root, e os botões não executam comandos montados por interpretação de shell.

INSTALAÇÃO E USO
Execute como usuário comum: bash muda-amb-desk.sh
O instalador detecta a família de pacotes, verifica bibliotecas e ferramentas e pede autorização para instalar os componentes ausentes e registrar o motor administrativo. A resolução usa os repositórios da distribuição, e o gerenciador nativo pode solicitar confirmação da transação. Em instalações mínimas, Bash e sudo autorizado precisam estar disponíveis. A interface abre quando há uma sessão gráfica. Não execute a interface ou o instalador inteiro como root. Após a instalação, abra o atalho MUDA-AMB.desktop na Área de trabalho ou no menu de aplicativos; também pode executar ~/.local/bin/muda-amb-desktop. GNOME e outros desktops podem ocultar ícones na área de trabalho; o arquivo de atalho e o registro no menu são criados independentemente desse comportamento.

APARÊNCIA E NAVEGAÇÃO
Na barra lateral, escolha Normal, Dark Mode, Monocromático ou Dark Monocromático. A preferência é gravada por usuário. Após a preparação, TROCAR Ambientes reúne 16 opções em duas colunas (1–8 e 9–16). Abaixo de Escolha, o painel mostra o resultado da última troca registrada e a sessão gráfica atual. Clique na opção ou digite seu número e pressione Enter. Use 0 para sair. A Guia de Consultas e a documentação possuem um seletor de assuntos. Use PESQUISAR, abaixo de APARÊNCIA, para localizar relatórios por nome ou conteúdo. Pressione Enter para abrir os resultados a partir de outra tela.

PREPARAÇÃO
Completa: investiga o sistema, confirma ferramentas, instala dependências ausentes confirmadas no catálogo e cria backup. Pular backup: investiga e prepara ferramentas sem criar novo ponto; não substitui o backup existente. A preparação sem backup dispensa sudo quando todas as ferramentas obrigatórias estão presentes. A instalação de bibliotecas gráficas pelo instalador precede o primeiro backup da edição Desktop.

OPÇÕES 1–6 | TROCAR AMBIENTES
LXQt, GNOME, KDE Plasma, Cinnamon, XFCE e MATE. O motor resolve perfis de pacotes, verifica instalação, componentes e sessão, configura o próximo login nos mecanismos de boot suportados, sem solicitar restart imediato. Os pacotes presentes são preservados. No APT, simulações e --no-remove impedem remoções autorizadas pelo próprio comando; em outros gerenciadores, confira a transação exibida antes de confirmar. Scripts internos dos pacotes podem ter efeitos próprios. Depois da operação, reinicie se necessário e selecione a sessão no login. As opções 1–6 são independentes da consulta de backups. Uma falha crítica bloqueia o reboot pelo programa.

OPÇÕES 7–10 | MANUTENÇÃO
7 Arrumar duplicatas no menu de LOGIN: remove somente links simbólicos para outra sessão válida no mesmo diretório, nunca apaga o arquivo alvo. 8 Consultar backup da PREPARAÇÃO: lista somente os arquivos de backup existentes e oferece Restaurar Back-up e Voltar ao menu. 9 Rollback: abre a mesma lista para seleção. Restaurar Back-up abre o painel de execução e inicia a verificação quando o sistema estiver em modo recovery/rescue. Em sessão normal, o painel informa o comando para usar no console de recuperação. 10 Varredura: investigação de ferramentas e serviços, com preparação de dependências se necessário.

OPÇÕES 11–16 | RELATÓRIOS E ADMINISTRAÇÃO
11 Relatórios das trocas de ambiente. O painel lateral Relatórios reúne todas as operações. 12 Documentação: abre o manual PDF no navegador padrão e mantém o manual local disponível na guia. 13 Relatórios das preparações completa e sem backup. 14 Exclusão controlada de backups anteriores, preservando ponto atual após verificação de integridade e confirmação APAGAR. 15 Reinicialização: solicita confirmação REINICIAR e verifica os bloqueios. 16 Guia de acesso aos seis desktops, incluindo LightDM, GDM e SDDM. 0 Sair: botão lateral ou fechamento da janela; bloqueado enquanto uma operação estiver ativa.

RELATÓRIOS E PESQUISA
Os arquivos são criados em ~/.local/share/muda-amb-native/relatorios, separados por execução. São gerados LOG, TXT, HTML, CSV e JSON, incluindo saída efetiva, horário e código de retorno. Pesquise palavras, datas, nomes de pacotes, alertas ou erros; a busca examina conteúdo dos cinco formatos e oferece leitura no próprio aplicativo em nova janela e exportação de cópia para a pasta escolhida. O atalho da tela de execução abre os relatórios da operação correspondente, inclusive restauração. O LOG acompanha a saída da execução. Quando necessária, a senha é solicitada em janela separada e entregue diretamente ao sudo, fora dos relatórios. Os relatórios podem conter informações da máquina, trate-os como dados privados.

BACKUP E RECUPERAÇÃO
Base independente: /var/backups/muda-amb-desktop (root, 0700). Estado: /var/lib/muda-amb-desktop. O backup utiliza GNU tar, ACLs, xattrs, Zstandard e SHA-256, com espaço mínimo reservado (5% do sistema de arquivos ou 1 GiB). Preserva /etc, /usr, componentes do boot, bancos de pacotes e configurações de rede/login selecionadas, inclusive configurações gráficas elegíveis do usuário. Não é imagem integral do disco; documentos, VMs, bancos de aplicações e EFI não são cobertos. Montagens internas não suportadas bloqueiam a cópia. O programa não utiliza nem exclui os backups antigos da edição CLI. Pontos Desktop completos e compatíveis podem ser selecionados sem limite de idade.

Para restaurar: entre no modo recovery/rescue do sistema, sem login gráfico ativo. A raiz precisa estar montada em leitura e escrita. Em um prompt root, execute:
/usr/bin/python3 -I -B /usr/local/libexec/muda-amb-desktop/current/engine.py restore
Escolha o ponto, confira o resumo e digite RESTAURAR. O procedimento valida máquina, arquitetura, origem do filesystem, manifesto e estrutura. Reverte as árvores registradas e pode remover arquivos criados depois do backup dentro delas. Não desligue/reinicie enquanto estiver em andamento. Se falhar, os bloqueios permanecem. Não se trata de uma operação atômica; perda de energia pode interromper a restauração. Os bloqueios do programa não impedem desligamento externo.

SEGURANÇA E COMPATIBILIDADE
Privilégios separados, PATH controlado, argumentos fixos, sem shell=True, diretórios administrativos protegidos, verificação de links e proprietários, bloqueio flock e locks POSIX de APT/DPKG durante backup/restore, manifesto SHA-256, confirmação de operações destrutivas e verificação pós-restauração. Fora do APT, a investigação de processos não equivale ao lock transacional dos gerenciadores. Não execute operações de pacotes concorrentes; não use simultaneamente a edição CLI e Desktop. O programa não cria exceções em sudoers nem armazena senhas.

Famílias de pacotes: APT (Debian, Ubuntu e derivados), DNF5/DNF/YUM (Fedora e família RHEL), Pacman (Arch e derivados), Zypper (openSUSE), APK (Alpine), XBPS (Void) e Slackpkg (Slackware).
Inicialização suportada: systemd, OpenRC no Alpine, runit no Void e SysVinit no Slackware. Upstart, s6 e dinit são identificados no inventário. O aplicativo exige Python 3.7+, GTK 3.22+, PyGObject e VTE GTK3 0.48+ no Python do sistema.
A disponibilidade varia por versão, arquitetura e repositórios habilitados. Os catálogos Alpine 3.20 e 3.23 consultados não oferecem Cinnamon. O Slackware tem perfis para KDE e XFCE. Os repositórios base do Rocky Linux 9 não oferecem todos os desktops. O programa não adiciona repositórios externos. O Pacman utiliza os índices locais e não executa atualização parcial do catálogo.

ESTADO DA HOMOLOGAÇÃO
A edição Desktop funciona de forma independente. A instalação, o primeiro login e a restauração dependem do ambiente local e da compatibilidade dos pacotes. O programa CLI original permanece separado.
__MUDA_NATIVE_PAYLOAD_10_4452fd9b264c__

cat > "$stage/LICENSE" <<'__MUDA_NATIVE_PAYLOAD_11_98598b433de1__'
MIT License

Copyright (c) 2026 Everaldo Costa Silva

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
__MUDA_NATIVE_PAYLOAD_11_98598b433de1__

/usr/bin/python3 -I -B -c 'import ast,sys; [ast.parse(open(p,encoding="utf-8").read(),filename=p) for p in sys.argv[1:]]' "$stage/engine.py" "$stage/archive.py" "$stage/compress.py" "$stage/desktop.py" "$stage/runner.py" "$stage/askpass.py" "$stage/root_setup.py" "$stage/install.py"
info 'Instalando o motor administrativo e registrando a interface para o usuário.'
sudo -- /usr/bin/python3 -I -B "$stage/root_setup.py" "$stage"
/usr/bin/python3 -I -B "$stage/install.py" "$stage" "$abrir"
