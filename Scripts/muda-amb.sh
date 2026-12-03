#!/bin/bash
# MUDA-AMB — Gerenciador Sênior de Ambientes Linux
# Autor: Everaldo Costa Silva
# Licença: MIT | SPDX-License-Identifier: MIT
# Objetivo: instalar, configurar e alternar ambientes gráficos sem substituir a distribuição.
# Funcionamento: investiga o sistema, prepara dependências, oferece backup local,
# troca de ambiente, relatórios e recuperação offline pelo menu interativo.
# Uso: bash muda-amb.sh (usuário comum; sudo quando necessário).
# Recuperação: bash muda-amb.sh --restaurar (prompt root em recovery/rescue).
# O backup não é uma imagem de disco. Compatibilidade depende da distribuição,
# dos repositórios e do mecanismo de inicialização disponíveis.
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
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.



export PATH=/usr/sbin:/usr/bin:/sbin:/bin:/usr/local/sbin:/usr/local/bin:/snap/bin
unset BASH_ENV ENV
hash -r
if [ "${1:-}" != --restaurar ]; then
    case "${TERM:-}" in
        ''|dumb) ;;
        *) if [ -t 1 ]; then
               printf '\033[0m\033[2J\033[H'
           elif [ -t 0 ]; then
               { printf '\033[0m\033[2J\033[H' >/dev/tty; } 2>/dev/null || true
           fi ;;
    esac
fi
if [ "$EUID" -eq 0 ]; then export PATH=/usr/sbin:/usr/bin:/sbin:/bin; fi
prep_comando() {
    [ "${PREP_RASTREAR:-0}" = 1 ] || return 0
    local arg linha='' LC_ALL="${UI_UTF8_LOCALE:-C.UTF-8}"
    for arg in "$@"; do
        arg=${arg//[[:cntrl:]]/ }
        linha="${linha}${linha:+ }${arg}"
    done
    printf '[COMANDO] %s\n' "$linha" >&2
}
muda_motor_recuperacao() {
    local modo="$1" usuario="${2:-root}"
    case "$modo" in initial|restore|prune) ;; *) echo '[ERRO] Operação de recuperação inválida.'; return 1;; esac
    shift 2 2>/dev/null || true
    local -a executor=(/bin/bash -s -- "$modo" "$usuario")
    local guarda_apt
    guarda_apt=$(cat <<'MUDA_APT_GUARD'
import errno, fcntl, os, signal, stat, subprocess, sys, time

LOCKS = ("/var/lib/dpkg/lock-frontend", "/var/lib/dpkg/lock",
         "/var/lib/apt/lists/lock", "/var/cache/apt/archives/lock")
TIMEOUT = 600

def log(text):
    print(text, flush=True)

def close_all(fds):
    for fd in reversed(fds):
        os.close(fd)

def acquire(paths, timeout):
    deadline = time.monotonic() + timeout
    last_notice = -15.0
    while True:
        fds = []
        busy = None
        try:
            for path in paths:
                if not os.path.isdir(os.path.dirname(path)):
                    if path in LOCKS[:2]:
                        raise OSError(errno.ENOENT, "Diretório DPKG ausente", path)
                    continue
                fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_CLOEXEC, 0o640)
                fds.append(fd)
                st = os.fstat(fd)
                if not stat.S_ISREG(st.st_mode) or st.st_uid != 0 or st.st_mode & 0o022 or st.st_nlink != 1:
                    raise OSError(errno.EPERM, "Arquivo de lock inseguro", path)
                try:
                    fcntl.lockf(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except OSError as exc:
                    if exc.errno not in (errno.EACCES, errno.EAGAIN):
                        raise
                    busy = path
                    break
            if busy is None:
                return fds
        except BaseException:
            close_all(fds)
            raise
        close_all(fds)
        now = time.monotonic()
        if now >= deadline:
            raise TimeoutError("APT/DPKG ocupado após %s s: %s" % (timeout, busy))
        if now - last_notice >= 15:
            log("[INFO] Aguardando atualização de pacotes liberar: %s" % busy)
            last_notice = now
        time.sleep(min(2, max(0, deadline - now)))

def main():
    fds = []
    child = None
    def forward(signum, frame):
        if child is not None and child.poll() is None:
            child.send_signal(signum)
        elif child is None:
            raise SystemExit(128 + signum)
    signal.signal(signal.SIGINT, forward)
    signal.signal(signal.SIGTERM, forward)
    try:
        if sys.argv[1] == "initial":
            log("[COMANDO] python3 -I -B -c (guarda APT/DPKG)")
        fds = acquire(LOCKS, TIMEOUT)
        log("[OK] APT/DPKG livre; bloqueios de segurança mantidos durante o backup/restauração.")
        if sys.argv[1] == "initial":
            log("[COMANDO] /bin/bash -s -- (motor de recuperação)")
        child = subprocess.Popen(["/bin/bash", "-s", "--"] + sys.argv[1:], close_fds=True)
        rc = child.wait()
        return rc if rc >= 0 else 128 - rc
    except (OSError, TimeoutError) as exc:
        log("[ERRO] Não foi possível proteger a operação APT/DPKG: %s" % exc)
        return 1
    finally:
        close_all(fds)

if __name__ == "__main__":
    sys.exit(main())
MUDA_APT_GUARD
)
    executor=(/bin/bash -c '
        export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
        if [ "$2" != prune ] && [ -f /var/lib/dpkg/status ] && command -v apt-get >/dev/null 2>&1; then
            command -v python3 >/dev/null 2>&1 || { echo "[ERRO] python3 ausente; ferramenta necessária à proteção APT/DPKG." >&2; exit 1; }
            exec python3 -I -B -c "$1" "$2" "$3"
        fi
        exec /bin/bash -s -- "$2" "$3"
    ' muda-guard "$guarda_apt" "$modo" "$usuario")
    if [ "$EUID" -ne 0 ]; then
        if [ "${PREP_SEM_PROMPT:-0}" = 1 ]; then executor=(sudo -n -- "${executor[@]}")
        else executor=(sudo -- "${executor[@]}"); fi
    fi
    prep_comando 'bash -c (motor de recuperação)'
    "${executor[@]}" 9<&- <<'MUDA_RECOVERY_ROOT' 
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
unset TAR_OPTIONS ZSTD_CLEVEL ZSTD_NBTHREADS
umask 077
modo=$1; usuario=$2
rastrear_motor=0
[ "$modo" != initial ] || rastrear_motor=1
origem_backup='Preparação inicial'
[ "$modo" != initial ] || modo=save
base=/var/backups/muda-ambientes
estado=/var/lib/muda-ambientes
falha(){ printf '[ERRO] %s\n' "$*" >&2; exit 1; }
comando_motor(){
    [ "$rastrear_motor" = 1 ] || return 0
    printf '[COMANDO] %s\n' "$*" >&2
}
comando_motor_argv(){
    [ "$rastrear_motor" = 1 ] || return 0
    local arg
    printf '[COMANDO]' >&2
    for arg in "$@"; do printf ' %q' "$arg" >&2; done
    printf '\n' >&2
}
[ "$(id -u)" = 0 ] || falha 'Recuperação exige root.'
for cmd in rsync flock findmnt find sort xargs stat readlink getent mktemp pgrep du df awk; do
    command -v "$cmd" >/dev/null || falha "Ferramenta de recuperação ausente: $cmd"
done
ferramentas_compactacao(){
    command -v python3 >/dev/null && command -v zstd >/dev/null && command -v tar >/dev/null &&
        tar --version 2>/dev/null | grep -q 'GNU tar'
}
case "$modo" in save) ferramentas_compactacao || falha 'GNU tar, zstd e python3 são necessários para criar o backup compactado.';; esac
for p in /var /var/backups /var/lib "$estado"; do
    [ ! -L "$p" ] || falha "Caminho simbólico não permitido: $p"
    if [ ! -e "$p" ]; then
        case "$p" in "$estado"|/var/backups) mkdir -m 755 -- "$p";; *) falha "Caminho ausente: $p";; esac
    fi
    [ -d "$p" ] && [ "$(stat -c %u "$p")" = 0 ] && [ -z "$(find "$p" -maxdepth 0 -perm /022 -print)" ] || falha "Diretório administrativo inseguro: $p"
done
exec 7<"$estado"
comando_motor "flock -n 7"
flock -n 7 || falha 'Outra operação de backup/restauração está ativa.'
[ ! -L "$base" ] || falha "Caminho simbólico não permitido: $base (nenhum dado modificado)."
base_lock=0
if [ ! -e "$base" ]; then
    mkdir -m 700 -- "$base" || falha "Não foi possível criar a base protegida: $base"
else
    [ -d "$base" ] || falha "A base não é um diretório: $base (nenhum dado modificado)."
    exec 8<"$base"
    flock -n 8 || falha 'Outra operação de backup/restauração está ativa.'
    base_lock=1
    dono_base=$(stat -c %u -- "$base") || falha 'Não foi possível identificar o proprietário da base.'
    modo_base=$(stat -c %a -- "$base") || falha 'Não foi possível identificar as permissões da base.'
    escrita_base=$(find "$base" -maxdepth 0 -perm /022 -print) || falha 'Não foi possível validar as permissões da base.'
    if [ "$dono_base" != 0 ] || [ -n "$escrita_base" ]; then
        echo "[AVISO] Base legada insegura: $base (UID=$dono_base, permissões=$modo_base)."
        case "$modo" in save) ;; *) falha 'Base insegura: nenhuma recuperação ou exclusão automática será executada.';; esac
        if [ -e "$estado/aguarda-validacao-grafica" ] || [ -L "$estado/aguarda-validacao-grafica" ] ||
           [ -e "$estado/reboot-bloqueado" ] || [ -L "$estado/reboot-bloqueado" ]; then
            falha 'Existe uma operação gráfica pendente. Base anterior preservada; não será substituída automaticamente.'
        fi
        montagens_base=$(findmnt -rn -o TARGET) || falha 'Não foi possível verificar montagens na base legada.'
        while IFS= read -r montagem_base; do
            case "$montagem_base" in "$base"|"$base"/*) falha "Montagem na base legada: $montagem_base. Nenhum dado movido.";; esac
        done <<< "$montagens_base"
        [ "$(stat -c %d -- "$base")" = "$(stat -c %d -- "${base%/*}")" ] || falha 'Base legada em outro filesystem. Nenhum dado movido.'
        quarentena=$(mktemp -d "${base%/*}/muda-ambientes-legado-$(date +%Y%m%d-%H%M%S)-XXXXXXXX") || falha 'Não foi possível criar a área de preservação.'
        [ "$(stat -c %u:%a -- "$quarentena")" = 0:700 ] || falha 'Área de preservação não é privada.'
        if ! mv -T -- "$base" "$quarentena/muda-ambientes"; then
            rmdir -- "$quarentena" 2>/dev/null || true
            falha 'Não foi possível preservar a base anterior; nenhum backup será iniciado.'
        fi
        if ! mkdir -m 700 -- "$base"; then
            if [ ! -e "$base" ] && [ ! -L "$base" ] && mv -T -- "$quarentena/muda-ambientes" "$base"; then
                rmdir -- "$quarentena" 2>/dev/null || true
                falha 'Não foi possível criar a nova base; base anterior devolvida ao local original.'
            fi
            falha "Não foi possível criar a nova base. Dados anteriores preservados em $quarentena/muda-ambientes."
        fi
        exec 8<&-
        base_lock=0
        echo "[AVISO] Base anterior preservada em: $quarentena/muda-ambientes"
        echo '[INFO] Nenhum backup anterior foi apagado. A base legada não será usada automaticamente como fonte de recuperação.'
        echo '[INFO] Será necessário gerar um novo backup completo; a reserva de espaço continua obrigatória.'
    else
        chmod 700 -- "$base" || falha 'Não foi possível proteger a base de backup.'
    fi
fi
[ ! -L "$base" ] && [ -d "$base" ] && [ "$(stat -c %u:%a -- "$base")" = 0:700 ] || falha "Base de backup não protegida: $base"
if [ "$base_lock" = 0 ]; then
    exec 8<"$base"
    flock -n 8 || falha 'Outra operação de backup/restauração está ativa.'
fi
echo "[OK] Diretório de backup protegido: $base (root, 0700)."
arquivo_privado(){
    local escrita
    [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %u:%h -- "$1")" = 0:1 ] || return 1
    escrita=$(find "$1" -maxdepth 0 -perm /022 -print) || return 1
    [ -z "$escrita" ]
}
compactado(){ [ -f "$1/.snapshot-v3" ] && [ ! -L "$1/.snapshot-v3" ]; }
valido(){
    local ponto="$1" campo nome
    nome=${ponto##*/}
    [ "${ponto%/*}" = "$base" ] && [ -n "$nome" ] && [ "$nome" != . ] && [ "$nome" != .. ] || return 1
    case "$nome" in *[[:cntrl:]]*) return 1;; esac
    [ -d "$ponto" ] && [ ! -L "$ponto" ] && [ "$(stat -c %u:%a -- "$ponto")" = 0:700 ] || return 1
    for campo in .completo caminhos.lista identidade.txt arquitetura.txt origem-root.txt; do
        arquivo_privado "$ponto/$campo" || return 1
    done
    [ -s "$ponto/caminhos.lista" ] && [ -s "$ponto/identidade.txt" ] && [ -s "$ponto/arquitetura.txt" ] && [ -s "$ponto/origem-root.txt" ] || return 1
    if compactado "$ponto"; then
        arquivo_privado "$ponto/.snapshot-v3" && [ "$(cat "$ponto/.snapshot-v3")" = MUDA-SNAPSHOT-3 ] &&
            arquivo_privado "$ponto/sistema.tar.zst" && [ -s "$ponto/sistema.tar.zst" ]
    else
        arquivo_privado "$ponto/.snapshot-v2" && [ "$(cat "$ponto/.snapshot-v2")" = MUDA-SNAPSHOT-2 ] &&
            [ -d "$ponto/etc" ] && [ ! -L "$ponto/etc" ] && [ -d "$ponto/usr" ] && [ ! -L "$ponto/usr" ]
    fi
}
mesma_raiz(){
    local a="$1" b="$2" sub_a='' sub_b='' dev_a dev_b
    [ -n "$a" ] && [ -n "$b" ] || return 1
    [ "$a" != "$b" ] || return 0
    case "$a" in *\[*) sub_a="[${a#*[}"; a=${a%%\[*};; esac
    case "$b" in *\[*) sub_b="[${b#*[}"; b=${b%%\[*};; esac
    [ "$sub_a" = "$sub_b" ] || return 1
    [ -b "$a" ] && [ -b "$b" ] || return 1
    dev_a=$(stat -Lc '%t:%T' -- "$a") || return 1
    dev_b=$(stat -Lc '%t:%T' -- "$b") || return 1
    [ "$dev_a" = "$dev_b" ]
}
compatibilidade_recuperacao(){
    local ponto="$1"
    valido "$ponto" || return 1
    [ "$(cat "$ponto/arquitetura.txt")" = "$arquitetura_atual" ] || return 1
    [ "$(cat "$ponto/identidade.txt")" = "$identidade_atual" ] || return 1
    mesma_raiz "$(cat "$ponto/origem-root.txt")" "$raiz_atual"
}
origem_preparacao_valida(){
    arquivo_privado "$1/origem-backup.txt" && [ "$(cat "$1/origem-backup.txt")" = 'Preparação inicial' ]
}
manifesto_recuperacao(){
    local ponto="$1" campo
    local -a campos=(sistema.tar.zst caminhos.lista identidade.txt arquitetura.txt origem-root.txt origem-backup.txt .snapshot-v3)
    for campo in var/lib/muda-ambientes/proxima-sessao.txt var/lib/muda-ambientes/proximo-dm.txt; do
        if [ -e "$ponto/$campo" ] || [ -L "$ponto/$campo" ]; then campos+=("$campo"); fi
    done
    for campo in "${campos[@]}"; do
        arquivo_privado "$ponto/$campo" && pai_real "$ponto/$campo" || return 1
    done
    (cd -- "$ponto" && sha256sum -- "${campos[@]}")
}
verificar_manifesto_recuperacao(){
    local ponto="$1" calculado
    if [ -e "$ponto/integridade.sha256" ] || [ -L "$ponto/integridade.sha256" ]; then
        arquivo_privado "$ponto/integridade.sha256" || return 1
        command -v sha256sum >/dev/null || return 1
        calculado=$(manifesto_recuperacao "$ponto") || return 1
        [ "$calculado" = "$(cat "$ponto/integridade.sha256")" ] || return 1
        echo '[OK] SHA-256 do arquivo e dos metadados de recuperação conferido.'
    else
        [ ! -e "$ponto/.integridade-obrigatoria" ] && [ ! -L "$ponto/.integridade-obrigatoria" ] || return 1
        echo '[AVISO] Backup anterior sem manifesto SHA-256 original; somente integridade estrutural verificável.'
    fi
}
verificar_integridade_recuperacao(){
    local ponto="$1"
    valido "$ponto" || return 1
    if compactado "$ponto"; then
        ferramentas_compactacao || return 1
        verificar_manifesto_recuperacao "$ponto" || return 1
        arquivo_tar_operacao conferir "$ponto" /
    else
        echo '[AVISO] Ponto Rsync legado: conferência estrutural, sem comparação criptográfica.'
        verificar_lista_legada "$ponto"
    fi
}
verificar_lista_legada(){
    local ponto="$1" p
    while IFS= read -r p || [ -n "$p" ]; do
        case "$p" in /*) ;; *) return 1;; esac
        case "$p" in *'/../'*|*'/./'*|*'//'*|*/..|*/.|*[[:cntrl:]]*) return 1;; esac
        [ -e "$ponto$p" ] || [ -L "$ponto$p" ] || return 1
        pai_real "$ponto$p" || return 1
    done < "$ponto/caminhos.lista"
}
ultimo=''
if [ -f "$base/ultimo-backup.txt" ] && [ ! -L "$base/ultimo-backup.txt" ]; then IFS= read -r ultimo < "$base/ultimo-backup.txt" || true; fi
sem_pacotes_ativos(){
    local c
    if [ -f /var/lib/dpkg/status ] && command -v apt-get >/dev/null 2>&1; then return 0; fi
    if command -v pgrep >/dev/null; then
        for c in dnf dnf5 yum rpm pacman zypper apk xbps-install slackpkg; do
            if pgrep -x "$c" >/dev/null 2>&1; then falha "Gerenciador de pacotes ativo: $c. Aguarde sua conclusão."; fi
        done
    fi
}
verificar_montagens(){
    local m p
    while IFS= read -r m; do
        case "$m" in /boot/efi|/boot/efi/*) continue;; esac
        for p in "$@"; do
            case "$m" in "$p"/*) falha "Montagem interna em $m: backup/restauração automática não cobre esta topologia.";; esac
        done
    done < <(findmnt -rn -o TARGET)
}
pai_real(){ [ "$(readlink -f -- "${1%/*}/." 2>/dev/null)" = "${1%/*}" ] || { [ "${1%/*}" = '' ] && return 0; }; }
paths=(/etc /usr /bin /sbin /lib /lib32 /lib64 /libx32 /boot /opt
       /var/lib/dpkg /var/lib/apt /var/lib/rpm /var/lib/dnf /var/lib/dnf5
       /var/lib/yum /var/lib/pacman /var/lib/PackageKit /var/lib/zypp
       /var/lib/xbps /var/db/xbps /var/lib/apk /var/cache/ldconfig
       /var/lib/systemd /var/lib/NetworkManager /var/lib/iwd /var/lib/dhcpcd
       /var/lib/dhcp /var/lib/connman /var/lib/wpa_supplicant /var/lib/AccountsService
       /var/lib/dbus /var/lib/polkit-1 /var/lib/lightdm /var/lib/gdm /var/lib/gdm3
       /var/lib/sddm /var/lib/lxdm /var/lib/xdm /var/lib/alternatives /var/lib/xkb
       /var/lib/alsa /var/lib/upower /var/lib/bluetooth /var/lib/initramfs-tools
       /var/lib/ucf /var/cache/debconf /var/lib/dkms /var/lib/plymouth
       /var/lib/pam /var/lib/authselect /var/lib/usb_modeswitch /var/lib/nss /var/lib/rtkit
       /var/log/packages /var/log/scripts /var/log/removed_packages /var/log/removed_scripts
       /var/lib/pkgtools /var/lib/slackpkg)
backup_kib(){ du -sk -- "$1" | awk 'NR==1 {print $1}'; }
backup_livre(){ df -Pk -- "$base" | awk 'END {print $4}'; }
backup_capacidade(){ df -Pk -- "$base" | awk 'END {print $2}'; }
backup_humano(){ awk -v k="$1" 'BEGIN {printf "%.2f GiB (%s KiB)",k/1048576,k}'; }
backup_numero(){ case "$1" in ''|*[!0-9]*) return 1;; esac; }
backup_medicao(){
    local snap="$1" antes="$2" livre_antes="$3" depois livre tamanho delta variacao n
    depois=$(backup_kib "$base") || return 1
    livre=$(backup_livre) || return 1
    tamanho=$(backup_kib "$snap") || return 1
    for n in "$antes" "$livre_antes" "$depois" "$livre" "$tamanho"; do backup_numero "$n" || return 1; done
    delta=$((depois-antes)); variacao=$((livre_antes-livre))
    printf '[INFO] Backup: tamanho do ponto (inclui arquivos compartilhados): %s\n' "$(backup_humano "$tamanho")"
    printf '[INFO] Backup: ocupação adicional nesta operação: %s\n' "$(backup_humano "$delta")"
    printf '[INFO] Backup: ocupação total da base: %s\n' "$(backup_humano "$depois")"
    printf '[INFO] Backup: espaço livre antes: %s\n' "$(backup_humano "$livre_antes")"
    printf '[INFO] Backup: espaço livre depois: %s\n' "$(backup_humano "$livre")"
    printf '[INFO] Backup: variação do espaço livre do filesystem: %s (inclui outras atividades)\n' "$(backup_humano "$variacao")"
}
tar_exclusoes=(--anchored --no-wildcards --exclude=boot/efi --exclude=var/lib/dpkg/lock --exclude=var/lib/dpkg/lock-frontend --exclude=var/lib/apt/lists/lock --exclude=var/cache/apt/archives/lock --exclude=var/lib/systemd/coredump --exclude=var/lib/apt/lists/partial)
compactar_snapshot(){
    local destino="$1" reserva_kib="$2" estimativa="$3"; shift 3
    comando_motor_argv tar --format=pax --acls --xattrs --xattrs-include='*' --selinux --sparse --one-file-system -cf - -C / "${tar_exclusoes[@]}" -- "$@"
    comando_motor 'tar ... | zstd -1 -T1 -c (gravação com reserva de disco)'
    python3 -I -B - "$destino" "$reserva_kib" "$estimativa" "${tar_exclusoes[@]}" -- "$@" <<'MUDA_COMPRESS'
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
MUDA_COMPRESS
}
login_snapshot(){
    local d="$1" p dm
    local -a itens=(/etc/X11/default-display-manager /etc/lightdm/lightdm.conf.d/90-muda-ambientes.conf /etc/systemd/system/display-manager.service /etc/systemd/system/default.target /etc/inittab /etc/alternatives/default-displaymanager /var/lib/muda-ambientes/proxima-sessao.txt /var/lib/muda-ambientes/proximo-dm.txt)
    for dm in lightdm gdm gdm3 sddm lxdm xdm; do
        itens+=("/etc/systemd/system/graphical.target.wants/$dm.service" "/etc/systemd/system/multi-user.target.wants/$dm.service" "/etc/runlevels/default/$dm" "/etc/runit/runsvdir/default/$dm")
    done
    for p in "${itens[@]}"; do
        if [ -e "$p" ] || [ -L "$p" ]; then
            pai_real "$p" || return 1
            mkdir -p -- "$d${p%/*}" || return 1
            cp -a -- "$p" "$d$p" || return 1
        fi
    done
}
arquivo_tar_operacao(){
    python3 -I -B - "$1" "$2" "$3" <<'MUDA_TAR_RESTORE'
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
            with open('/var/lib/muda-ambientes/reboot-bloqueado','a'): pass
        subprocess.run(['tar','--extract','--use-compress-program=zstd','--file',archive,'--directory',target,'--numeric-owner','--same-owner','--same-permissions','--acls','--xattrs','--xattrs-include=*','--selinux','--delay-directory-restore'],check=True)
        check_mounts()
        for r in rootnames:
            if not physical_parent(r): raise ValueError('Diretório intermediário alterado: %r' % r)
            cleanup(r,os.lstat(full(r)).st_dev,entries)
        for n in sorted((n for n,k in entries.items() if k=='d'),key=lambda n:n.count('/'),reverse=True):
            stamp=metadata[n][5]
            st=os.stat(full(n),follow_symlinks=False)
            os.utime(full(n),ns=(st.st_atime_ns,int(stamp*1000000000)),follow_symlinks=False)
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
MUDA_TAR_RESTORE
}

case "$modo" in
prune)
    [ ! -e "$estado/rollback-em-andamento" ] && [ ! -L "$estado/rollback-em-andamento" ] || falha 'Rollback pendente; exclusão de backups bloqueada.'
    valido "$ultimo" || falha 'Ponto de recuperação atual ausente ou inválido; nenhum backup será apagado.'
    arquitetura_atual=$(uname -m)
    raiz_atual=$(findmnt -n -o SOURCE --target /)
    identidade_atual=$(cat /etc/machine-id 2>/dev/null || hostname)
    compatibilidade_recuperacao "$ultimo" || falha 'Ponto atual incompatível com esta máquina; nenhum backup será apagado.'
    [ -f "$estado/ultimo-backup.txt" ] && [ ! -L "$estado/ultimo-backup.txt" ] &&
        [ "$(cat "$estado/ultimo-backup.txt")" = "$ultimo" ] || falha 'Referências de recuperação divergentes; nenhum backup será apagado.'
    antigos=()
    while IFS= read -r -d '' p; do
        [ "$p" != "$ultimo" ] && compatibilidade_recuperacao "$p" || continue
        [[ "$p/.completo" -ot "$ultimo/.completo" ]] || continue
        antigos+=("$p")
    done < <(find "$base" -mindepth 1 -maxdepth 1 -type d -print0 | sort -z)
    echo "[INFO] Ponto de recuperação preservado: $ultimo"
    if [ "${#antigos[@]}" -eq 0 ]; then
        echo '[INFO] Nenhum backup anterior elegível para exclusão.'
        exit 0
    fi
    montagens=$(findmnt -rn -o TARGET) || falha 'Não foi possível verificar montagens.'
    for p in "${antigos[@]}"; do
        while IFS= read -r m; do
            m=$(printf '%b' "$m")
            case "$m" in "$p"|"$p"/*) falha "Montagem presente em $p; exclusão cancelada.";; esac
        done <<< "$montagens"
    done
    antes=$(backup_kib "$base") || falha 'Não foi possível medir a ocupação anterior.'
    livre_antes=$(backup_livre) || falha 'Não foi possível medir espaço livre.'
    backup_numero "$antes" && backup_numero "$livre_antes" || falha 'Medição inválida.'
    echo "[INFO] Backups anteriores elegíveis: ${#antigos[@]}"
    printf '\nBACKUPS ANTERIORES A EXCLUIR (%s)\n' "${#antigos[@]}" >/dev/tty
    printf '%-19s | %-12s | %s\n' 'DATA / HORA' 'FORMATO' 'PONTO' >/dev/tty
    for p in "${antigos[@]}"; do
        data_ponto=$(date -r "$p/.completo" '+%d/%m/%Y %H:%M:%S') || data_ponto='Não registrada'
        if compactado "$p"; then formato='TAR/Zstd'; else formato='Rsync'; fi
        printf '%-19s | %-12s | %s\n' "$data_ponto" "$formato" "${p##*/}" >/dev/tty
        printf '[INFO] Candidato à exclusão: %s | %s | %s\n' "$data_ponto" "$formato" "$p"
    done
    printf 'Preservado: %s\nDigite APAGAR para confirmar: ' "$ultimo" >/dev/tty
    IFS= read -r resposta </dev/tty || falha 'Confirmação indisponível.'
    [ "$resposta" = APAGAR ] || { echo '[AVISO] Exclusão cancelada; nenhum backup apagado.'; exit 1; }
    echo '[INFO] Conferindo leitura, estrutura e manifesto do ponto que será preservado, quando disponível.'
    verificar_integridade_recuperacao "$ultimo" || falha 'Ponto atual ilegível ou incompleto; nenhum backup anterior será apagado.'
    echo '[OK] Leitura e estrutura do ponto preservado confirmadas.'
    montagens=$(findmnt -rn -o TARGET) || falha 'Não foi possível reconferir montagens.'
    for p in "${antigos[@]}"; do
        while IFS= read -r m; do
            m=$(printf '%b' "$m")
            case "$m" in "$p"|"$p"/*) falha "Montagem presente em $p; exclusão cancelada.";; esac
        done <<< "$montagens"
    done
    removidos=0; erros=0
    for p in "${antigos[@]}"; do
        if compatibilidade_recuperacao "$p" && [ "$p" != "$ultimo" ] && [[ "$p/.completo" -ot "$ultimo/.completo" ]] && find "$p" -xdev -depth -delete; then
            echo "[OK] Backup anterior excluído: $p"
            removidos=$((removidos+1))
        else
            echo "[ERRO] Exclusão incompleta ou não autorizada: $p"
            erros=$((erros+1))
        fi
    done
    depois=$(backup_kib "$base") || falha 'Não foi possível medir a ocupação final.'
    livre_depois=$(backup_livre) || falha 'Não foi possível medir espaço livre final.'
    backup_numero "$depois" && backup_numero "$livre_depois" || falha 'Medição final inválida.'
    echo "[INFO] Backups anteriores excluídos: $removidos"
    echo "[INFO] Espaço liberado na base: $(backup_humano "$((antes-depois))")"
    echo "[INFO] Espaço livre antes: $(backup_humano "$livre_antes")"
    echo "[INFO] Espaço livre depois: $(backup_humano "$livre_depois")"
    [ "$erros" -eq 0 ] || falha 'Um ou mais backups anteriores não foram excluídos completamente.'
    ;;
save)
    [ ! -e "$estado/rollback-em-andamento" ] && [ ! -L "$estado/rollback-em-andamento" ] || falha 'Rollback pendente; conclua a recuperação antes de criar backup.'
    if [ -e "$estado/aguarda-validacao-grafica" ]; then
        valido "$ultimo" || falha 'Ponto de recuperação anterior inválido; não será substituído automaticamente.'
        if ! compactado "$ultimo"; then verificar_lista_legada "$ultimo" || falha 'Ponto anterior incompleto; preparação do backup não concluída.'; fi
        echo "[BACKUP] Ponto anterior preservado até validação gráfica: $ultimo"
        base_antes=$(backup_kib "$base"); livre_antes=$(backup_livre)
        backup_medicao "$ultimo" "$base_antes" "$livre_antes" || falha 'Medição de espaço indisponível.'
        exit 0
    fi
    sem_pacotes_ativos
    if [ -f /var/lib/dpkg/status ] && command -v apt-get >/dev/null 2>&1; then
        auditoria=$(dpkg --audit) || falha 'Auditoria dpkg falhou.'
        [ -z "$auditoria" ] || falha "DPKG apresenta pendências: $auditoria"
    fi
    home_real=$(getent passwd "$usuario" | cut -d: -f6)
    case "$home_real" in /home/*)
        [ "$(readlink -f "$home_real")" = "$home_real" ] || falha 'HOME não é um diretório físico convencional.'
        for p in .config .dmrc .xsession .xinitrc .profile .local/share/keyrings .local/share/kscreen .local/share/xfce4 .local/share/cinnamon .local/share/gnome-shell .local/share/plasma .local/share/mate; do
            caminho="$home_real/$p"
            [ ! -L "$caminho" ] || continue
            if [ -e "$caminho" ]; then pai_real "$caminho" || falha "Caminho de configuração não físico: $caminho"; paths+=("$caminho"); fi
        done;;
        *) echo '[AVISO] HOME fora de /home: apenas configuração global será preservada.';;
    esac
    comando_motor "du -sk ... ; df -Pk ..."
    base_antes=$(backup_kib "$base") || falha 'Não foi possível medir a base de backups.'
    livre_antes=$(backup_livre) || falha 'Não foi possível medir o espaço livre.'
    capacidade=$(backup_capacidade) || falha 'Não foi possível medir a capacidade.'
    for n in "$base_antes" "$livre_antes" "$capacidade"; do backup_numero "$n" || falha 'Medição inválida.'; done
    reserva=$((capacidade/20)); [ "$reserva" -ge 1048576 ] || reserva=1048576
    echo "[INFO] Backup: espaço livre antes: $(backup_humano "$livre_antes")"
    echo "[INFO] Backup: reserva mínima de segurança: $(backup_humano "$reserva")"
    if [ "$livre_antes" -le "$reserva" ]; then
        echo "[INFO] Backup: ocupação adicional nesta operação: $(backup_humano 0)"
        echo "[INFO] Backup: ocupação total da base: $(backup_humano "$base_antes")"
        echo "[INFO] Backup: espaço livre depois: $(backup_humano "$livre_antes")"
        falha 'Espaço insuficiente para preservar a reserva mínima. Nenhuma cópia iniciada.'
    fi
    d=$(mktemp -d "$base/completo-$(date +%Y%m%d-%H%M%S)-XXXXXXXX")
    limpar_copia_incompleta(){
        local rc=$? restante depois
        if [ "$rc" -ne 0 ] && [ -n "${d:-}" ] && [ "${d%/*}" = "$base" ] && [[ "${d##*/}" = completo-* ]] && [ -d "$d" ] && [ ! -L "$d" ] && [ ! -e "$d/.completo" ]; then
            if find "$d" -xdev -depth -delete; then
                echo '[INFO] Backup incompleto desta execução removido; pontos anteriores preservados.'
            else echo "[AVISO] Não foi possível limpar integralmente a cópia incompleta: $d"; fi
        fi
        if [ "$rc" -ne 0 ]; then
            restante=$(backup_livre 2>/dev/null) || restante=''
            if backup_numero "$restante"; then echo "[INFO] Backup: espaço livre depois: $(backup_humano "$restante")"; fi
            depois=$(backup_kib "$base" 2>/dev/null) || depois=''
            if backup_numero "$depois" && backup_numero "$base_antes"; then
                echo "[INFO] Backup: ocupação adicional nesta operação: $(backup_humano "$((depois-base_antes))")"
                echo "[INFO] Backup: ocupação total da base: $(backup_humano "$depois")"
            fi
        fi
        return "$rc"
    }
    trap limpar_copia_incompleta EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM HUP
    src=(); existentes=()
    for p in "${paths[@]}"; do
        [ -e "$p" ] || [ -L "$p" ] || continue
        pai_real "$p" || falha "Caminho intermediário simbólico: $p"
        src+=("/.$p"); existentes+=("$p")
        printf '%s\n' "$p" >> "$d/caminhos.lista"
    done
    verificar_montagens "${existentes[@]}"
    echo '[INFO] Escopo: sistema, bancos de pacotes, rede/Wi-Fi, login e configurações gráficas selecionadas. Não é imagem do disco nem backup de documentos, VMs ou bancos de aplicações.'
    for p in "${existentes[@]}"; do printf '[INFO] Caminho incluído no backup: %s\n' "$p"; done
    [ -d /usr ] && [ -d /etc ] || falha 'Árvore de sistema incompleta.'
    printf '%s\n' "$(cat /etc/machine-id 2>/dev/null || hostname)" > "$d/identidade.txt"
    printf '%s\n' "$(uname -m)" > "$d/arquitetura.txt"
    printf '%s\n' "$(findmnt -n -o SOURCE --target /)" > "$d/origem-root.txt"
    echo '[INFO] Backup TAR + Zstandard: sem cópia descompactada intermediária.'
    echo '[INFO] Backup: estimando espaço necessário antes de copiar.'
    comando_motor 'du -sbx (estimativa de bytes da origem)'
    if ! bytes=$(du -sbx -- "${existentes[@]}" 2>/dev/null | awk '{s+=$1} END {printf "%.0f\n",s}'); then
        comando_motor 'du -skx (estimativa de blocos da origem)'
        bytes=$(du -skx -- "${existentes[@]}" | awk '{s+=$1} END {printf "%.0f\n",s*1024}') || falha 'Não foi possível estimar a origem.'
    fi
    backup_numero "$bytes" || falha 'Estimativa de tamanho inválida.'
    echo "[INFO] Backup: tamanho bruto estimado: $(backup_humano "$(( (bytes+1023)/1024 ))")"
    membros=()
    for p in "${existentes[@]}"; do membros+=("${p#/}"); done
    printf '[BACKUP] Copiando arquivos de sistema, pacotes instalados, rede e login para %s\n' "$d"
    compactar_snapshot "$d/sistema.tar.zst" "$reserva" "$bytes" "${membros[@]}" || falha 'Backup compactado não concluído; ponto anterior preservado.'
    echo '[INFO] Progresso backup: copia concluida.'
    login_snapshot "$d" || falha 'Não foi possível preservar configuração seletiva de login.'
    if command -v dpkg-query >/dev/null; then dpkg-query -W -f='${binary:Package}\t${Version}\t${Status}\n' > "$d/pacotes-instalados.txt"
    elif command -v rpm >/dev/null; then rpm -qa > "$d/pacotes-instalados.txt"
    elif command -v pacman >/dev/null; then pacman -Q > "$d/pacotes-instalados.txt"
    elif command -v apk >/dev/null; then apk info -v > "$d/pacotes-instalados.txt"
    elif command -v xbps-query >/dev/null; then xbps-query -l > "$d/pacotes-instalados.txt"
    elif [ -d /var/log/packages ] || [ -d /var/lib/pkgtools/packages ]; then
        for p in /var/log/packages/* /var/lib/pkgtools/packages/*; do [ ! -f "$p" ] || printf '%s\n' "${p##*/}"; done | sort -u > "$d/pacotes-instalados.txt"
    fi
    if [ -d /run/systemd/system ]; then systemctl get-default > "$d/default-target.txt" || true; fi
    printf '%s\n' "$origem_backup" > "$d/origem-backup.txt"
    printf 'MUDA-SNAPSHOT-3\n' > "$d/.snapshot-v3"
    command -v sha256sum >/dev/null || falha 'sha256sum ausente; não será registrado backup sem manifesto.'
    manifesto_recuperacao "$d" > "$d/integridade.sha256" || falha 'Falha ao gerar manifesto SHA-256.'
    touch "$d/.integridade-obrigatoria"
    echo '[INFO] Backup TAR/Zstandard concluído; manifesto SHA-256 registrado.' 
    livre_atual=$(backup_livre); backup_numero "$livre_atual" && [ "$livre_atual" -ge "$reserva" ] || falha 'Reserva de espaço atingida durante a verificação.'
    touch "$d/.completo"; sync
    for p in "$base/ultimo-backup.txt" "$estado/ultimo-backup.txt"; do
        tmp=$(mktemp "${p%/*}/.ultimo-backup.XXXXXXXX"); printf '%s\n' "$d" > "$tmp"; chmod 644 "$tmp"; mv -fT -- "$tmp" "$p"
    done
    echo "[OK] Backup local registrado: $d"
    comando_motor "du -sk ... ; df -Pk ..."
    backup_medicao "$d" "$base_antes" "$livre_antes" || falha 'Backup válido, mas a medição final de espaço falhou.' 
    echo '[INFO] Recuperação offline: bash muda-amb.sh --restaurar (prompt root de recuperação).'
    ;;
restore)
    manutencao=0
    if [ -d /run/systemd/system ]; then
        if systemctl is-active --quiet rescue.target || systemctl is-active --quiet emergency.target; then manutencao=1; fi
        if systemctl is-active --quiet graphical.target || systemctl is-active --quiet display-manager.service; then falha 'Ambiente gráfico ativo. Reinicie em modo de recuperação.'; fi
    fi
    case " $(cat /proc/cmdline 2>/dev/null) " in *' recovery '*|*' single '*|*' systemd.unit=rescue.target '*|*' systemd.unit=emergency.target '*|*' 1 '*) manutencao=1;; esac
    [ "$manutencao" = 1 ] || falha 'Use o prompt root do modo de recuperação (recovery/rescue), não uma sessão normal.'
    case ",$(findmnt -n -o OPTIONS --target /)," in *,rw,*) ;; *) falha 'Raiz somente leitura. Execute mount -o remount,rw / antes de restaurar.';; esac
    arquitetura_atual=$(uname -m)
    raiz_atual=$(findmnt -n -o SOURCE --target /)
    identidade_atual=$(cat /etc/machine-id 2>/dev/null || hostname)
    pontos=()
    while IFS= read -r -d '' p; do
        if compatibilidade_recuperacao "$p" && origem_preparacao_valida "$p"; then
            pontos+=("$p")
        elif [ -e "$p/.completo" ] || [ -e "$p/.snapshot-v2" ] || [ -e "$p/.snapshot-v3" ]; then
            printf '[AVISO] Ponto não elegível (estrutura, segurança ou origem incompatível): %q\n' "$p"
        fi
    done < <(find "$base" -mindepth 1 -maxdepth 1 -type d -print0 | sort -zr)
    [ "${#pontos[@]}" -gt 0 ] || falha 'Nenhum ponto de recuperação completo e compatível encontrado na base protegida. Verifique os avisos; backups isolados por insegurança não são restaurados automaticamente.'
    printf '\nPONTOS DE RECUPERAÇÃO OFFLINE — SEM LIMITE DE DATA\n' >/dev/tty
    printf '%-5s %-19s %-26s %s\n' 'No.' 'DATA / HORA' 'ORIGEM' 'PONTO / ESTADO' >/dev/tty
    printf '%s\n' '--------------------------------------------------------------------------' >/dev/tty
    padrao=0
    for ((i=0;i<${#pontos[@]};i++)); do
        p=${pontos[i]}; nome=${p##*/}; origem='Nao registrada'; marca=''
        if [ -f "$p/origem-backup.txt" ] && [ ! -L "$p/origem-backup.txt" ]; then
            IFS= read -r origem < "$p/origem-backup.txt" || true
        fi
        case "$origem" in
            'Preparação inicial') origem='Preparacao inicial';;
            'Menu 8 — Espelhamento') origem='Menu 8 - Espelhamento';;
            'Pré-operação') origem='Pre-operacao';;
            *) origem='Nao registrada';;
        esac
        data_ponto=$(date -r "$p/.completo" '+%d/%m/%Y %H:%M:%S' 2>/dev/null) || data_ponto='Nao registrada'
        if [ "$p" = "$ultimo" ]; then padrao=$((i+1)); marca=' (atual)'; fi
        printf '%-5s %-19s %-26s %s%s\n' "$((i+1))" "$data_ponto" "$origem" "$nome" "$marca" >/dev/tty
    done
    printf '[0] Cancelar\n' >/dev/tty
    while :; do
        if [ "$padrao" -gt 0 ]; then printf 'Escolha o backup [Enter = atual (%s)]: ' "$padrao" >/dev/tty
        else printf 'Escolha o backup: ' >/dev/tty; fi
        IFS= read -r escolha </dev/tty || falha 'Seleção indisponível.'
        if [ -z "$escolha" ]; then
            [ "$padrao" -gt 0 ] || continue
            escolha=$padrao
        fi
        case "$escolha" in ''|*[!0-9]*) continue;; esac
        [ "${#escolha}" -le 7 ] || continue
        escolha=$((10#$escolha))
        [ "$escolha" -ne 0 ] || { echo '[AVISO] Restauração cancelada.'; exit 1; }
        if [ "$escolha" -ge 1 ] && [ "$escolha" -le "${#pontos[@]}" ]; then d=${pontos[escolha-1]}; break; fi
        printf 'Opção inválida.\n' >/dev/tty
    done
    compatibilidade_recuperacao "$d" && origem_preparacao_valida "$d" || falha 'Ponto selecionado incompatível ou sem origem de preparação comprovada.' 
    sem_pacotes_ativos
    echo "[ROLLBACK] Verificando integridade de $d"
    verificar_integridade_recuperacao "$d" || falha 'Integridade não confirmada ou ferramenta ausente. Nenhum arquivo restaurado.'
    if [ ! -f "$d/integridade.sha256" ]; then
        printf '\nBackup antigo sem hash original. Digite LEGADO para aceitar a verificação apenas estrutural: ' >/dev/tty
        IFS= read -r resposta </dev/tty || falha 'Confirmação indisponível.'
        [ "$resposta" = LEGADO ] || falha 'Restauração cancelada.'
    fi
    src=(); existentes=(); tem_etc=0; tem_usr=0
    while IFS= read -r p || [ -n "$p" ]; do
        permitido=0
        for caminho in "${paths[@]}"; do
            if [ "$p" = "$caminho" ]; then permitido=1; break; fi
        done
        if [ "$permitido" = 0 ]; then
            case "$p" in
                /home/*/*)
                    resto=${p#/home/}; resto=${resto#*/}
                    case "$resto" in .config|.dmrc|.xsession|.xinitrc|.profile|.local/share/keyrings|.local/share/kscreen|.local/share/xfce4|.local/share/cinnamon|.local/share/gnome-shell|.local/share/plasma|.local/share/mate) permitido=1;; esac;;
            esac
        fi
        [ "$permitido" = 1 ] || falha "Caminho fora do escopo: $p"
        case "$p" in *'/../'*|*'/./'*|*'//'*|*/..|*/.|*[[:cntrl:]]*) falha "Caminho inválido: $p";; esac
        for caminho in "${existentes[@]}"; do [ "$caminho" != "$p" ] || falha "Caminho duplicado: $p"; done
        if ! compactado "$d"; then
            [ -e "$d$p" ] || [ -L "$d$p" ] || falha "Arquivo de backup ausente: $p"
            pai_real "$d$p" || falha "Diretório intermediário simbólico no backup: $p"
        fi
        pai_real "$p" || falha "Diretório intermediário alterado: $p"
        case "$p" in /etc) tem_etc=1;; /usr) tem_usr=1;; esac
        src+=("$d/.$p"); existentes+=("$p")
    done < "$d/caminhos.lista"
    [ "$tem_etc" = 1 ] && [ "$tem_usr" = 1 ] || falha 'Snapshot incompleto: /etc e /usr devem constar da lista de recuperação.'
    verificar_montagens "${existentes[@]}"
    printf '\nPonto de recuperação: %s\nSerão revertidos arquivos do sistema, bancos de pacotes e configurações gráficas/rede salvas. Arquivos novos dentro dessas árvores poderão ser removidos. Documentos, VMs e bancos de aplicação não fazem parte da restauração.\nDigite RESTAURAR para confirmar: ' "$d" >/dev/tty
    IFS= read -r resposta </dev/tty || exit 1
    [ "$resposta" = RESTAURAR ] || falha 'Restauração cancelada.'
    for p in rollback-em-andamento reboot-bloqueado; do
        [ ! -L "$estado/$p" ] || falha 'Marcador administrativo simbólico.'
        if [ -e "$estado/$p" ]; then arquivo_privado "$estado/$p" || falha 'Marcador administrativo inseguro.'; fi
    done
    touch -- "$estado/rollback-em-andamento" "$estado/reboot-bloqueado" || falha 'Não foi possível registrar o bloqueio de recuperação.'
    sync
    trap 'printf "[ERRO] Rollback interrompido. Não reinicie; execute novamente a recuperação offline.\n" >&2; exit 130' INT
    trap 'printf "[ERRO] Rollback interrompido. Não reinicie; execute novamente a recuperação offline.\n" >&2; exit 143' TERM HUP
    echo '[ROLLBACK] Restaurando arquivos locais, sem acesso a repositórios.' 
    if compactado "$d"; then
        arquivo_tar_operacao restaurar "$d" / || falha 'Restauração interrompida. Não reinicie; mantenha o modo de recuperação.'
    else
        touch "$estado/reboot-bloqueado"
        rsync -aHAXx --numeric-ids --relative --no-implied-dirs --ignore-times --delete-delay --exclude=/boot/efi/*** --exclude=/var/lib/dpkg/lock --exclude=/var/lib/dpkg/lock-frontend --exclude=/var/lib/apt/lists/lock --exclude=/var/cache/apt/archives/lock -- "${src[@]}" / || falha 'Restauração interrompida. Não reinicie; mantenha o modo de recuperação.'
    fi
    for p in proxima-sessao.txt proximo-dm.txt; do
        if [ -f "$d/var/lib/muda-ambientes/$p" ]; then cp -a -- "$d/var/lib/muda-ambientes/$p" "$estado/$p"; else rm -f -- "$estado/$p"; fi
    done
    echo '[INFO] Conferindo arquivos restaurados contra o snapshot.'
    if ! compactado "$d"; then
        diferencas=$(rsync -ncaHAXx --numeric-ids --relative --no-implied-dirs --delete-delay --itemize-changes --exclude=/boot/efi/*** --exclude=/var/lib/dpkg/lock --exclude=/var/lib/dpkg/lock-frontend --exclude=/var/lib/apt/lists/lock --exclude=/var/cache/apt/archives/lock -- "${src[@]}" /) || falha 'Falha na verificação pós-restauração.'
        if [ -n "$diferencas" ]; then printf '%s\n' "$diferencas"; falha 'Ainda existem diferenças na árvore restaurada. Verifique antes de reiniciar.'; fi
    fi
    if command -v dpkg >/dev/null; then auditoria=$(dpkg --audit) || falha 'Auditoria dpkg falhou'; [ -z "$auditoria" ] || falha "dpkg apresenta pendências: $auditoria"; fi
    if [ -d /run/systemd/system ]; then systemctl daemon-reload || falha 'Falha ao recarregar unidades systemd'; fi
    for p in "$base/ultimo-backup.txt" "$estado/ultimo-backup.txt"; do
        tmp=$(mktemp "${p%/*}/.ultimo-backup.XXXXXXXX"); printf '%s\n' "$d" > "$tmp"; chmod 644 "$tmp"; mv -fT -- "$tmp" "$p"
    done
    sync
    rm -f -- "$estado/aguarda-validacao-grafica" "$estado/reboot-bloqueado" "$estado/rollback-em-andamento"
    sync
    trap - INT TERM HUP
    echo '[OK] Restauração local concluída. Reinicie manualmente; confirme login, sessão gráfica, Wi-Fi e rede.'
    ;;
*) falha 'Modo inválido.';;
esac
MUDA_RECOVERY_ROOT
}
if [ "${1:-}" = --restaurar ]; then
    if [ "$EUID" -ne 0 ]; then printf '[ERRO] Execute no prompt root de recuperação.\n' >&2; exit 1; fi
    muda_motor_recuperacao restore root
    exit $?
fi

USUARIO_REAL=""
PREP_LOG=""
PREP_PASTA=""
PREP_REL_OK=0
PREP_MODO=COMPLETA
PREPARACAO_OK=0
HOME_REAL=""
DIR_LOGS=""
DIR_RELATORIOS=""
DIR_BACKUP=""
SESSAO_DISPLAY=""
SESSAO_WAYLAND=""
SESSAO_XAUTHORITY=""
SESSAO_RUNTIME=""
SESSAO_DBUS=""
rel_usuario() {
    if [ "$EUID" -eq 0 ] && [ "$USUARIO_REAL" != root ]; then
        runuser -u "$USUARIO_REAL" -- "$@"
    else
        "$@"
    fi
}
preparar_area_relatorios() {
    local desktop='' candidato
    if command -v xdg-user-dir >/dev/null 2>&1; then
        desktop=$(rel_usuario env HOME="$HOME_REAL" xdg-user-dir DESKTOP 2>/dev/null) || desktop=''
    fi
    for candidato in "$HOME_REAL/Área de trabalho" "$HOME_REAL/Desktop" "$desktop"; do
        [ -n "$candidato" ] && [ "$candidato" != "$HOME_REAL" ] && [ "${candidato#/}" != "$candidato" ] || continue
        if rel_usuario test -d "$candidato" && rel_usuario test -w "$candidato"; then desktop=$candidato; break; fi
    done
    if [ -z "$desktop" ] || [ "$desktop" = "$HOME_REAL" ] || ! rel_usuario test -d "$desktop" || ! rel_usuario test -w "$desktop"; then
        desktop="$HOME_REAL/Desktop"
        rel_usuario mkdir -p -- "$desktop" || return 1
    fi
    DIR_LOGS="$desktop/LOG-MUDA"; DIR_RELATORIOS="$DIR_LOGS"
    rel_usuario bash -c 'umask 077; p=$1; [ ! -L "$p" ] && mkdir -p -- "$p" && [ -d "$p" ] && [ -O "$p" ] && [ -w "$p" ] && [ ! -L "$p" ]' _ "$DIR_LOGS" || return 1
    LOG_FILE=$(rel_usuario mktemp "$DIR_LOGS/muda-geral-$(date +%Y%m%d-%H%M%S)-XXXXXXXX.log") || return 1
    PREP_PASTA=$(rel_usuario mktemp -d "$DIR_LOGS/preparacao-$(date +%Y%m%d-%H%M%S)-XXXXXXXX") || return 1
    PREP_LOG="$PREP_PASTA/${PREP_PASTA##*/}.log"
    rel_usuario bash -c 'umask 077; : > "$1"' _ "$PREP_LOG" || return 1
}
investigar_ambiente() {
    if [ "$EUID" -eq 0 ]; then USUARIO_REAL="${SUDO_USER:-root}"
    else USUARIO_REAL=$(id -un) || return 1; fi
    [ -n "$USUARIO_REAL" ] || USUARIO_REAL="$(whoami 2>/dev/null)"
    HOME_REAL="$(getent passwd "$USUARIO_REAL" 2>/dev/null | cut -d: -f6)"
    [ -n "$HOME_REAL" ] || HOME_REAL=$(LC_ALL=C awk -F: -v u="$USUARIO_REAL" '$1==u {print $6;exit}' /etc/passwd 2>/dev/null)
    [ -n "$HOME_REAL" ] && [ "${HOME_REAL#/}" != "$HOME_REAL" ] || return 1
    if [ "$EUID" -eq 0 ] && [ "$USUARIO_REAL" != root ] && ! command -v runuser >/dev/null; then return 1; fi
    preparar_area_relatorios || { printf '[ERRO] Não foi possível preparar LOG-MUDA na Área de trabalho/Desktop.\n' >&2; return 1; }
    if [ -d /var/backups ] && [ -w /var/backups ]; then DIR_BACKUP="/var/backups/muda-ambientes"; else DIR_BACKUP="$HOME_REAL/.local/share/muda-ambientes"; fi
    DIR_RELATORIOS_LEGADO="$DIR_BACKUP/relatorios"
    SESSAO_DISPLAY="${DISPLAY:-}"; SESSAO_WAYLAND="${WAYLAND_DISPLAY:-}"; SESSAO_XAUTHORITY="${XAUTHORITY:-}"; SESSAO_RUNTIME="${XDG_RUNTIME_DIR:-}"; SESSAO_DBUS="${DBUS_SESSION_BUS_ADDRESS:-}"
    local _pid="" _env="" _val="" _owner="" _uid_sessao=""
    if [ -z "$SESSAO_DISPLAY" ] && [ -z "$SESSAO_WAYLAND" ]; then
        _uid_sessao="$(id -u "$USUARIO_REAL" 2>/dev/null)" || _uid_sessao=""
        if [ -n "$_uid_sessao" ]; then
            for _pid in /proc/[0-9]*; do
                [ -r "$_pid/environ" ] || continue
                _owner="$(stat -c %u "$_pid" 2>/dev/null)" || continue
                [ "$_owner" = "$_uid_sessao" ] || continue
                _env="$(rel_usuario cat "$_pid/environ" 2>/dev/null | tr '\0' '\n')" || continue
                [ -z "$SESSAO_DISPLAY" ] && SESSAO_DISPLAY="$(printf '%s' "$_env" | grep '^DISPLAY=' | cut -d= -f2- | head -1)"
                [ -z "$SESSAO_WAYLAND" ] && SESSAO_WAYLAND="$(printf '%s' "$_env" | grep '^WAYLAND_DISPLAY=' | cut -d= -f2- | head -1)"
                [ -n "$SESSAO_DISPLAY" ] || [ -n "$SESSAO_WAYLAND" ] || continue
                [ -z "$SESSAO_XAUTHORITY" ] && SESSAO_XAUTHORITY="$(printf '%s' "$_env" | grep '^XAUTHORITY=' | cut -d= -f2- | head -1)"
                [ -z "$SESSAO_RUNTIME" ] && SESSAO_RUNTIME="$(printf '%s' "$_env" | grep '^XDG_RUNTIME_DIR=' | cut -d= -f2- | head -1)"
                [ -z "$SESSAO_DBUS" ] && SESSAO_DBUS="$(printf '%s' "$_env" | grep '^DBUS_SESSION_BUS_ADDRESS=' | cut -d= -f2- | head -1)"
                break
            done
        fi
    fi
    if [ -z "$SESSAO_XAUTHORITY" ] || [ ! -f "$SESSAO_XAUTHORITY" ]; then
        local _uid=""; _uid="$(id -u "$USUARIO_REAL" 2>/dev/null || echo "")"
        for _val in "$HOME_REAL/.Xauthority" "/run/user/$_uid/Xauthority" "/run/user/$_uid/gdm/Xauthority" "/var/run/gdm3/auth-for-$USUARIO_REAL/database"; do
            [ -f "$_val" ] && { SESSAO_XAUTHORITY="$_val"; break; }
        done
        [ -f "$SESSAO_XAUTHORITY" ] || SESSAO_XAUTHORITY=""
    fi
    if [ -z "$SESSAO_RUNTIME" ] || [ ! -d "$SESSAO_RUNTIME" ]; then
        local _uid2=""; _uid2="$(id -u "$USUARIO_REAL" 2>/dev/null || echo "")"
        if [ -n "$_uid2" ] && [ -d "/run/user/$_uid2" ]; then SESSAO_RUNTIME="/run/user/$_uid2"; else SESSAO_RUNTIME=""; fi
    fi
    if [ -z "$SESSAO_DBUS" ]; then
        if [ -n "$SESSAO_RUNTIME" ] && [ -S "$SESSAO_RUNTIME/bus" ]; then SESSAO_DBUS="unix:path=$SESSAO_RUNTIME/bus"; else SESSAO_DBUS=""; fi
    fi
    return 0
}

SUDO_CMD=""
if [ "$EUID" -ne 0 ] && command -v sudo >/dev/null 2>&1; then SUDO_CMD="sudo"; fi
rodar_root() {
    local rc
    case "$1" in
        /bin/bash|bash|/bin/sh|sh) prep_comando "$1" '-c (rotina administrativa)' ;;
        *) prep_comando "$@" ;;
    esac
    if [ "$EUID" -eq 0 ]; then
        "$@" 9<&-; rc=$?
    elif [ -n "$SUDO_CMD" ]; then
        printf '[SUDO] Etapa administrativa: %s\n' "$1" >&2
        if [ "${PREP_SEM_PROMPT:-0}" = 1 ]; then
            "$SUDO_CMD" -n -- "$@" 9<&-; rc=$?
        else
            "$SUDO_CMD" -- "$@" 9<&-; rc=$?
        fi
    else
        echo "[ERRO] Esta operação exige root ou sudo instalado." >&2
        return 1
    fi
    if [ "$rc" -ne 0 ]; then
        printf '[ERRO] Etapa administrativa %s retornou código %s.\n' "$1" "$rc" >&2
    fi
    return "$rc"
}
autenticar_instalacao() {
    [ "$EUID" -ne 0 ] || return 0
    [ -n "$SUDO_CMD" ] || return 1
    "$SUDO_CMD" -n -v >/dev/null 2>&1 && return 0
    if ( : </dev/tty ) 2>/dev/null; then
        ui_mensagem_painel "$(printf '[SUDO] Autenticação para operações administrativas.\n')"
        "$SUDO_CMD" -v </dev/tty >&3 2>&4
    else
        "$SUDO_CMD" -n -v >&3 2>&4
    fi
}
falha_autenticacao_instalacao() {
    echo '[ERRO] Autenticação administrativa indisponível, cancelada ou recusada. Operação não iniciada.'
    return 1
}

LOCK_DIR="/tmp/muda-ambientes-lock-${EUID}"
adquirir_bloqueio() {
    local rc identidade
    if ! command -v flock >/dev/null 2>&1; then
        printf '[ERRO CRITICO] flock indisponivel. Instale util-linux.\n' >&2
        return 1
    fi
    if [ ! -d /tmp ] || [ ! -k /tmp ] || [ "$(stat -Lc %u /tmp 2>/dev/null)" != 0 ]; then
        printf '[ERRO CRITICO] /tmp nao oferece uma base segura para o bloqueio.\n' >&2
        return 1
    fi
    (umask 077; mkdir -m 700 -- "$LOCK_DIR") 2>/dev/null || true
    if [ -L "$LOCK_DIR" ] || [ ! -d "$LOCK_DIR" ] || [ ! -O "$LOCK_DIR" ] ||
       [ "$(stat -c %a -- "$LOCK_DIR" 2>/dev/null)" != 700 ]; then
        printf '[ERRO CRITICO] Diretorio de bloqueio privado indisponivel: %s\n' "$LOCK_DIR" >&2
        return 1
    fi
    identidade="$(stat -c '%d:%i' -- "$LOCK_DIR" 2>/dev/null)" || return 1
    if ! { exec 9<"$LOCK_DIR"; } 2>/dev/null; then
        printf '[ERRO CRITICO] Nao foi possivel abrir o bloqueio privado: %s\n' "$LOCK_DIR" >&2
        return 1
    fi
    if [ "$(stat -Lc '%d:%i' /proc/self/fd/9 2>/dev/null)" != "$identidade" ] ||
       [ "$(stat -Lc '%u:%a' /proc/self/fd/9 2>/dev/null)" != "${EUID}:700" ]; then
        exec 9<&-
        printf '[ERRO CRITICO] Bloqueio privado alterado ou inseguro.\n' >&2
        return 1
    fi
    flock -n -E 75 9 2>/dev/null; rc=$?
    case "$rc" in
        0) return 0 ;;
        75) printf '[ERRO CRITICO] Ja existe uma instancia deste script em execucao para este usuario.\n' >&2 ;;
        *) printf '[ERRO CRITICO] Falha ao obter bloqueio privado (codigo %s).\n' "$rc" >&2 ;;
    esac
    exec 9<&-
    return 1
}
cleanup_trap() {
    ui_mensagem_painel "[AVISO] Operação cancelada pelo usuário ou falha capturada."
    exit 1
}
cleanup_normal() {
    if declare -F prep_parar_animacao >/dev/null; then prep_parar_animacao; fi
    { exec 9<&-; } 2>/dev/null || true
}
exec 3>&1 4>&2

UI_UTF8_LOCALE=""
UI_COLOR_MODE=0
UI_COLOR_256=0

detectar_cores_interface() {
    local quantidade_cores candidata
    for candidata in "${LC_ALL:-${LC_CTYPE:-${LANG:-C}}}" C.UTF-8 C.utf8 en_US.UTF-8; do
        if [ "$(LC_ALL="$candidata" locale charmap 2>/dev/null)" = UTF-8 ]; then UI_UTF8_LOCALE="$candidata"; break; fi
    done
    UI_COLOR_MODE=0
    UI_COLOR_256=0
    if [ -n "${NO_COLOR:-}" ]; then return 0; fi
    if [ -z "${TERM:-}" ] || [ "${TERM:-}" = "dumb" ]; then return 0; fi
    if [ -t 3 ] && command -v tput >/dev/null 2>&1; then
        quantidade_cores=$(tput colors 2>/dev/null)
        case "$quantidade_cores" in
            ''|*[!0-9]*) UI_COLOR_MODE=0 ;;
            *) [ "$quantidade_cores" -gt 0 ] && UI_COLOR_MODE=1
               [ "$quantidade_cores" -ge 256 ] && UI_COLOR_256=1 ;;
        esac
    fi
}
ui_cor() {
    local cor="$1"
    if [ "$UI_COLOR_MODE" -eq 1 ]; then
        if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[38;5;%sm' "$cor" >&3
        else case "$cor" in 226|214) printf '\033[93m' >&3 ;; *) printf '\033[33m' >&3 ;; esac; fi
    fi
}
ui_reset_cor() { if [ "$UI_COLOR_MODE" -eq 1 ]; then printf '\033[0m' >&3; fi; }
ui_linha_cheia() { local rel_largura; rel_largura=$(ui_rel_largura); ui_rel_borda; }
ui_linha() { local rel_largura; rel_largura=$(ui_rel_largura); ui_rel_linha "$1" normal; }
ui_linha_centralizada() { local rel_largura; rel_largura=$(ui_rel_largura); ui_rel_linha "$1" centro; }
ui_cor_azul() {
    if [ "$UI_COLOR_MODE" -eq 1 ]; then
        if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[38;5;39m' >&3
        else printf '\033[34m' >&3; fi
    fi
}
ui_linha_centralizada_azul() { local rel_largura; rel_largura=$(ui_rel_largura); ui_rel_linha "$1" centro_azul; }
ui_divisoria() {
    local rel_largura; rel_largura=$(ui_rel_largura)
    ui_cor 226; printf '█' >&3; ui_reset_cor
    ui_cor 214; printf '%s' "$(ui_exec_repetir '═' "$((rel_largura-2))")" >&3
    ui_cor 226; printf '█\n' >&3; ui_reset_cor
}
ui_titulo_bloco_simples() { local rel_largura; rel_largura=$(ui_rel_largura); ui_rel_linha "$1" titulo; }
ui_titulo_bloco() {
    local rel_largura; rel_largura=$(ui_rel_largura)
    ui_rel_borda; ui_rel_linha "$1" titulo; ui_rel_borda
}
ui_banner() {
    local LC_ALL="${UI_UTF8_LOCALE:-${LC_ALL:-${LC_CTYPE:-${LANG:-C}}}}"
    local rel_largura linha cor i=0 esquerda direita
    rel_largura=$(ui_rel_largura)
    local -a letras cores
    if [ -z "$UI_UTF8_LOCALE" ]; then ui_rel_linha 'MUDA-AMB' titulo; return; fi
    if [ "$rel_largura" -ge 98 ]; then
        letras=(
            "⢰⣿⣦      ⣰⣿⣧  ⢰⣿⣆    ⢰⣿⣷  ⢰⣿⣿⣿⣿⣷⣶⣄        ⣾⣿⡄                 ⢰⣿⣧      ⢰⣿⣦      ⣰⣿⣧  ⢰⣿⣿⣿⣿⣿⣶⡄ "
            "⢸⣿⣿⣧    ⣰⣿⣿⣿  ⢸⣿⣿    ⢸⣿⣿  ⢸⣿⣯ ⠉⠙⢻⣿⣷      ⣼⣿⣿⣿⡀               ⢠⣿⣿⣿⣇     ⢸⣿⣿⣧    ⣰⣿⣿⣿  ⢸⣿⡏ ⠈⠙⣿⣿ "
            "⢸⣿⣿⣿⣧  ⢰⣿⣿⣿⣿  ⢸⣿⣿    ⢸⣿⣿  ⢸⣿⣿    ⢿⣿⡇    ⣰⣿⡿⠹⣿⣷    ⢠⣶⣶⣶⣶⣶⡄   ⢀⣾⣿⠏⢿⣿⡆    ⢸⣿⣿⣿⣧  ⢰⣿⣿⣿⣿  ⢸⣿⣷⣤⣤⣾⣿⡟ "
            "⢸⣿⣿⢻⣿⣇⢠⣿⡿⢹⣿⣿  ⢸⣿⣿    ⢸⣿⣿  ⢸⣿⣿    ⣾⣿⡇   ⢠⣿⣿⣁⣀⣿⣿⣧   ⠈⠛⠛⠛⠛⠛⠁   ⣼⣿⣏⣀⣸⣿⣿⡄   ⢸⣿⣿⢻⣿⣇⢠⣿⡿⢹⣿⣿  ⢸⣿⡿⠛⠛⠛⢿⣿⣆"
            "⢸⣿⣿ ⢻⣿⣿⡿⠁⢸⣿⣿  ⠸⣿⣿⣄⣀⣀⣀⣼⣿⡟  ⢸⣿⣟ ⣀⣠⣼⣿⡿   ⢀⣿⣿⠿⠿⠿⠿⢿⣿⣆           ⣸⣿⡿⠿⠿⠿⠿⣿⣷⡀  ⢸⣿⣿ ⢻⣿⣿⡿⠁⢸⣿⣿  ⢸⣿⣇  ⣀⣼⣿⡟"
            "⠸⣿⠟  ⠻⠿⠁ ⠸⣿⡟   ⠘⠻⢿⣿⣿⣿⠿⠋   ⠸⣿⣿⣿⣿⡿⠿⠋    ⢸⣿⠏    ⠘⢿⡿           ⣿⡿⠁    ⠻⣿⠇  ⠸⣿⠟  ⠻⠿⠁ ⠸⣿⡟  ⠸⣿⣿⣿⣿⣿⡿⠟⠁"
        )
        cores=(160 196 202 208 208 214)
    elif [ "$rel_largura" -ge 71 ]; then
        letras=(
            "⢸⣿⡄  ⢀⣾⣷  ⢸⣿⡄  ⣾⣷  ⣿⣿⣿⣿⣦⡄    ⣰⣿⣦           ⢀⣾⣷⡄    ⣿⣧   ⣰⣿⡆  ⣿⣿⣿⣿⣦⡀"
            "⢸⣿⣿⡄⢀⣾⣿⣿  ⢸⣿⡇  ⣿⣿  ⣿⣯ ⠈⢿⣿   ⢰⣿⣿⣿⣆   ⣠⣤⣤⣄   ⣾⣿⣿⣷⡀   ⣿⣿⣧ ⣰⣿⣿⡇  ⣿⣿⣤⣼⣿⠇"
            "⢸⣿⢿⣿⣾⣿⣿⣿  ⢸⣿⡅ ⢀⣿⣿  ⣿⣟ ⢀⣾⣿  ⢀⣿⣿⣶⣿⣿⡄  ⠙⠛⠛⠋  ⣸⣿⣷⣾⣿⣧   ⣿⡿⣿⣷⣿⣿⣿⡇  ⣿⣿⠛⠻⣿⣧"
            "⢸⣿ ⠻⠿⠃⢿⡿  ⠈⠻⢿⣿⣿⠿⠃  ⣿⣿⣿⣿⠟⠃  ⢾⡿⠋⠉⠉⢿⡿       ⠰⣿⠟⠉⠉⠹⣿⠇  ⣿⡇⠘⠿⠟⠸⣿⠇  ⣿⣿⣿⣿⡿⠃"
        )
        cores=(160 196 202 208)
    else
        ui_rel_linha 'MUDA-AMB' titulo; return
    fi
    local margem_esq=0 margem_dir=0 preenchimento
    for linha in "${letras[@]}"; do
        esquerda=$(((rel_largura-2-${#linha})/2)); direita=$((rel_largura-2-${#linha}-esquerda))
        cor=${cores[i]}
        ui_cor 226; printf '█%*s' "$margem_esq" '' >&3; ui_reset_cor
        if [ "$UI_COLOR_MODE" = 1 ]; then
            if [ "$UI_COLOR_256" = 1 ]; then printf '\033[48;5;%s;38;5;231m' "$cor" >&3
            else
                case "$cor" in 160|196) printf '\033[41;97m' >&3;; *) printf '\033[43;97m' >&3;; esac
            fi
        fi
        preenchimento=$((esquerda-margem_esq)); printf '%*s' "$preenchimento" '' >&3
        ui_negrito; printf '%s' "$linha" >&3
        preenchimento=$((direita-margem_dir)); printf '%*s' "$preenchimento" '' >&3; ui_reset_cor
        ui_cor 226; printf '%*s█\n' "$margem_dir" '' >&3; ui_reset_cor
        i=$((i+1))
    done
}
ui_menu_colunas() {
    a=2
    b=$(((rel_largura-14-a)*40/100))
    [ "$b" -le 29 ] || b=29
    c=$((rel_largura-14-a-b))
}
ui_linha_tabela() {
    local rel_largura a b c i resto parte texto estilo=normal ui_parte ui_resto ui_padding
    local -a v cols
    rel_largura=$(ui_rel_largura)
    if [ "$rel_largura" -lt 50 ]; then
        [ "$1" != 'Nº' ] || { ui_rel_linha 'Nº / OPÇÃO / AMBIENTE' titulo; return; }
        ui_rel_linha "[$1] $2" titulo; ui_rel_linha "$3$4"; return
    fi
    ui_menu_colunas; cols=($a $b $c); v=("$1" "$2" "$3$4")
    [ "$1" != 'Nº' ] || estilo=titulo
    while :; do
        resto=''; ui_exec_margem_inicio
        for ((i=0;i<3;i++)); do
            ui_cor 214; printf '│' >&3; ui_reset_cor
            ui_dividir_texto "${v[i]}" "${cols[i]}"; parte=$ui_parte; v[i]=$ui_resto; resto="$resto${v[i]}"
            if [ "$estilo" = titulo ] || [ "$i" -eq 0 ]; then ui_fundo_inicio; elif [ "$i" -eq 1 ]; then ui_rotulo; else ui_exec_cor_valor 39; fi
            printf ' %s%*s ' "$parte" "$ui_padding" '' >&3; ui_reset_cor
        done
        ui_cor 214; printf '│' >&3; ui_exec_margem_fim
        [ -n "$resto" ] || break
    done
}
ui_separador_tabela() {
    local rel_largura a b c
    rel_largura=$(ui_rel_largura)
    if [ "$rel_largura" -lt 50 ]; then ui_rel_borda; return; fi
    ui_menu_colunas
    ui_exec_margem_inicio; ui_cor 214
    printf '├%s┼%s┼%s┤' "$(ui_exec_repetir '─' "$((a+2))")" "$(ui_exec_repetir '─' "$((b+2))")" "$(ui_exec_repetir '─' "$((c+2))")" >&3
    ui_exec_margem_fim
}
ui_topo_tabela() {
    local rel_largura a b c
    rel_largura=$(ui_rel_largura)
    if [ "$rel_largura" -lt 50 ]; then ui_rel_borda; return; fi
    ui_menu_colunas
    ui_exec_margem_inicio; ui_cor 214
    printf '┌%s┬%s┬%s┐' "$(ui_exec_repetir '─' "$((a+2))")" "$(ui_exec_repetir '─' "$((b+2))")" "$(ui_exec_repetir '─' "$((c+2))")" >&3
    ui_exec_margem_fim
}
ui_base_tabela() {
    local rel_largura a b c
    rel_largura=$(ui_rel_largura)
    if [ "$rel_largura" -lt 50 ]; then ui_rel_borda; return; fi
    ui_menu_colunas
    ui_exec_margem_inicio; ui_cor 214
    printf '└%s┴%s┴%s┘' "$(ui_exec_repetir '─' "$((a+2))")" "$(ui_exec_repetir '─' "$((b+2))")" "$(ui_exec_repetir '─' "$((c+2))")" >&3
    ui_exec_margem_fim
}
ui_fundo_preto_inicio() {
    if [ "$UI_COLOR_MODE" -eq 1 ]; then
        if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[48;5;0m\033[38;5;226m' >&3
        else printf '\033[40m\033[33m' >&3; fi
    fi
}
ui_linha_centralizada_destaque() { local rel_largura; rel_largura=$(ui_rel_largura); ui_rel_linha "$1" titulo; }
ui_cabecalho() {
    ui_linha_cheia
    ui_linha ""
    ui_banner
    ui_linha ""
    ui_linha_centralizada_azul "Programa feito para troca de ambiente gráfico sem mudar a DISTRO."
    ui_linha_centralizada_azul "Autor: Everaldo Costa Silva / Licença: MIT"
    ui_linha_centralizada_azul "Distros: Ubuntu | Debian | Fedora | Arch | openSUSE | Alpine | Void | Slackware"
    ui_linha ""
}
limpar_ansi() {
    LC_ALL=C sed -E $'s/\033\\[[0-?]*[ -\\/]*[@-~]//g'
}
ui_encerrar_mensagem() {
    local mensagem='[ENCERRANDO] Até logo!'
    if [ -n "${LOG_FILE:-}" ]; then
        printf '%s\n' "$mensagem" | rel_usuario tee -a "$LOG_FILE" >/dev/null 2>&1 || true
    fi
    ui_mensagem_painel "$mensagem"
}
ui_saida_painel() {
    local titulo="$1" linha estado mensagem cor rel_largura titulo_painel='ACOMPANHAMENTO DA EXECUÇÃO'
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    rel_largura=$(ui_rel_largura); ui_exec_dimensionar 12
    case "${menu:-}" in 7) titulo_painel='VERIFICAÇÃO DE SESSÕES';; 8) titulo_painel='CONSULTA DO BACKUP LOCAL';; 9) titulo_painel='RESTAURAÇÃO OFFLINE';; 14) titulo_painel='LIMPEZA DE BACKUPS';; esac
    ui_rel_borda; ui_rel_linha "$titulo_painel" titulo
    ui_exec_divisoria topo; ui_exec_span "$titulo" centro; ui_exec_divisoria abrir
    ui_exec_campo 'STATUS' 'INFORMAÇÃO' 226; ui_exec_divisoria meio
    while IFS= read -r linha || [ -n "$linha" ]; do
        [ -n "$linha" ] || continue
        local limpa
        if limpa=$(printf '%s' "$linha" | limpar_ansi); then linha=$limpa; fi
        estado=INFO; mensagem=$linha; cor=39
        case "$linha" in
            '[ERRO'*|'E: '*) estado=ERRO; cor=196;;
            '[AVISO]'*|'W: '*) estado=AVISO; cor=226;;
            '[OK]'*) estado=OK; cor=82;;
            '[SUCESSO]'*) estado=SUCESSO; cor=82;;
            '[BACKUP]'*|'[ROLLBACK]'*|'[SUDO]'*|'[DETECÇÃO]'*|'[DETECCAO]'*|'[CONFIGURAÇÃO]'*|'[CONFIGURACAO]'*|'[DM OFICIAL]'*) estado=${linha#\[}; estado=${estado%%\]*};;
        esac
        case "${menu:-}" in
            7|8|9|14) case "$mensagem" in \[*\]\ *) mensagem=${mensagem#*\] }; esac;;
        esac
        ui_exec_campo "$estado" "$mensagem" "$cor"
    done
    ui_exec_divisoria base_colunas; ui_rel_borda
}
ui_saida_borda() {
    local n="$1" i=0 cor
    while [ "$i" -lt "$n" ]; do
        case $((i * 6 / n)) in 0) cor=226;; 1|5) cor=220;; 2|4) cor=214;; *) cor=208;; esac
        ui_cor "$cor"; printf '█' >&3; i=$((i + 1))
    done
    ui_reset_cor; printf '\n' >&3
}
ui_saida_vazia() {
    ui_cor 226; printf '█' >&3; ui_reset_cor
    printf '%*s' "$(( $1 - 2 ))" '' >&3
    ui_cor 226; printf '█\n' >&3; ui_reset_cor
}
ui_saida_linha() {
    local estado="$1" texto="$2" limite="$3" parte tipo="${4:-}"
    texto=$(printf '%s' "$texto" | tr '[:cntrl:]' ' ')
    while :; do
        parte=${texto:0:limite}
        ui_cor 226; printf '█' >&3; ui_reset_cor
        printf ' ' >&3
        if [ -n "$estado" ]; then ui_fundo_inicio; fi
        printf '%s%*s' "$estado" "$((12 - ${#estado}))" '' >&3
        ui_fundo_fim
        printf ' │ ' >&3
        if [ "$tipo" = cabecalho ]; then ui_fundo_inicio; else ui_cor_azul; fi
        printf '%s' "$parte" >&3
        if [ "$tipo" = cabecalho ]; then printf '%*s' "$((limite - ${#parte}))" '' >&3; ui_fundo_fim
        else ui_reset_cor; printf '%*s' "$((limite - ${#parte}))" '' >&3; fi
        printf ' ' >&3
        ui_cor 226; printf '█\n' >&3; ui_reset_cor
        texto=${texto:limite}; estado=''
        [ -n "$texto" ] || break
    done
}
ui_executar_painel() {
    local titulo="$1" rc
    shift
    local painel_pid
    if [ -n "${REL_EXEC_REGISTRO:-}" ]; then
        exec 5> >(set -o pipefail; rel_usuario tee -a "$LOG_FILE" "$REL_EXEC_REGISTRO" 9<&- | ui_saida_painel "$titulo")
    else
        exec 5> >(rel_usuario tee -a "$LOG_FILE" 9<&- | ui_saida_painel "$titulo")
    fi
    painel_pid=$!
    "$@" >&5 2>&1
    rc=$?
    if [ "$rc" -eq 0 ]; then printf '[OK] Operação concluída.\n' >&5
    else printf '[ERRO] Operação retornou código %s.\n' "$rc" >&5; fi
    exec 5>&-
    if wait "$painel_pid" 2>/dev/null; then
        if [ -n "${REL_EXEC_REGISTRO:-}" ]; then REL_EXEC_CAPTURA_OK=1; fi
    fi
    return "$rc"
}
ui_resumo_conteudo() {
    local data_hora="" distro_txt="" ultimo_backup="" total_linhas=0 total_ok=0 total_erro=0 total_aviso=0 tamanho_log=""
    data_hora=$(date '+%d/%m/%Y %H:%M:%S' 2>/dev/null)
    if [ -r /etc/os-release ]; then distro_txt=$(grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"'); fi
    [ -z "$distro_txt" ] && distro_txt="${DISTRO_ID:-} ${DISTRO_VERSION:-}"
    [ -z "$distro_txt" ] && distro_txt="Nao identificada"
    case "${menu:-}" in
        1|2|3|4|5|6) ;;
        *) ultimo_backup=$(cat /var/lib/muda-ambientes/ultimo-backup.txt 2>/dev/null || cat "$DIR_BACKUP/ultimo-backup.txt" 2>/dev/null || true)
           [ -n "$ultimo_backup" ] || ultimo_backup='Nenhum backup encontrado na preparação';;
    esac
    if rel_usuario test -f "$LOG_FILE"; then total_linhas=$(rel_usuario cat "$LOG_FILE" 2>/dev/null | wc -l | tr -d ' '); tamanho_log=$(rel_usuario du -h "$LOG_FILE" 2>/dev/null | cut -f1); total_ok=$(rel_usuario grep -c '\[OK\]' "$LOG_FILE" 2>/dev/null || true); total_erro=$(rel_usuario grep -c '\[ERRO' "$LOG_FILE" 2>/dev/null || true); total_aviso=$(rel_usuario grep -c '\[AVISO\]' "$LOG_FILE" 2>/dev/null || true); fi
    [ -z "$total_linhas" ] && total_linhas=0
    [ -z "$tamanho_log" ] && tamanho_log="0"
    ui_exec_secao 'SISTEMA E EXECUÇÃO'
    ui_exec_campo 'Data e hora' "$data_hora"
    ui_exec_campo 'Distribuição' "$distro_txt"
    ui_exec_campo 'Gerenciador de pacotes' "${PKG_MGR:-Não detectado ainda}"
    case "${menu:-}" in
        1|2|3|4|5|6) ui_exec_secao 'CONFIGURAÇÃO REGISTRADA';;
        *) ui_exec_secao 'CONFIGURAÇÃO E BACKUP REGISTRADOS'; ui_exec_campo 'Último backup' "$ultimo_backup";;
    esac
    ui_exec_campo 'Próxima sessão' "$(cat /var/lib/muda-ambientes/proxima-sessao.txt 2>/dev/null || printf 'Não definida')"
    ui_exec_campo 'Próximo DM' "$(cat /var/lib/muda-ambientes/proximo-dm.txt 2>/dev/null || printf 'Não definido')"
    ui_exec_secao 'LOG GERAL — CONTADORES ACUMULADOS'
    ui_exec_campo 'Linhas / Tamanho' "$total_linhas | $tamanho_log"
    ui_exec_campo 'OK' "$total_ok" 82
    ui_exec_campo 'Erros' "$total_erro" 196
    ui_exec_campo 'Avisos' "$total_aviso" 226
    ui_exec_campo 'LOG geral da sessão' "$LOG_FILE"
    ui_exec_campo 'LOG de preparação' "$PREP_LOG"
}
ui_prep_medidas() {
    local linha ponto='' tamanho='' adicional='' total='' antes='' depois='' reserva='' estimativa='' presentes=0 instaladas=0 faltantes=0 erros=0 alertas=0
    while IFS= read -r linha || [ -n "$linha" ]; do
        case "$linha" in
            '[OK] Ferramenta presente: '*) presentes=$((presentes+1));;
            '[OK] Ferramenta instalada e confirmada: '*) instaladas=$((instaladas+1));;
            '[ERRO] Ferramenta não disponível'*|'[ERRO] Ferramenta indisponível'*|'[ERRO] Sem perfil de pacote'*) faltantes=$((faltantes+1));;
        esac
        case "$linha" in '[ERRO'*|'E: '*) erros=$((erros+1));; '[AVISO]'*|'W: '*) alertas=$((alertas+1));; esac
        case "$linha" in
            '[OK] Backup local registrado: '*|'[OK] Backup local verificado: '*|'[BACKUP] Ponto anterior preservado até validação gráfica: '*) ponto=${linha#*: };;
            '[INFO] Backup: tamanho do ponto (inclui arquivos compartilhados): '*) tamanho=${linha##*: };;
            '[INFO] Backup: ocupação adicional nesta operação: '*) adicional=${linha##*: };;
            '[INFO] Backup: ocupação total da base: '*) total=${linha##*: };;
            '[INFO] Backup: espaço livre antes: '*) antes=${linha##*: };;
            '[INFO] Backup: espaço livre depois: '*) depois=${linha##*: };;
            '[INFO] Backup: reserva mínima de segurança: '*) reserva=${linha##*: };;
            '[INFO] Backup: estimativa adicional com margem: '*) estimativa=${linha##*: };;
        esac
    done < <(rel_usuario cat "$PREP_LOG" 2>/dev/null | limpar_ansi)
    ui_exec_secao 'RESULTADO DAS VERIFICAÇÕES'
    if [ "$PREP_MODO" != RECOVERY ]; then
        ui_exec_campo 'Ferramentas já presentes' "$presentes" 82
        ui_exec_campo 'Ferramentas instaladas' "$instaladas" 82
        ui_exec_campo 'Ferramentas indisponíveis' "$faltantes" 196
    fi
    ui_exec_campo 'Erros / Alertas no LOG' "$erros / $alertas" "$([ "$erros" -gt 0 ] && printf 196 || printf 226)"
    ui_exec_secao 'PREPARAÇÃO E BACKUP OFFLINE' 
    case "$PREP_MODO" in
        SEM_BACKUP) ui_exec_campo 'Modo' 'Pular Preparação — somente ferramentas e inventário'; ui_exec_campo 'Backup' 'Não executado por escolha do usuário' 226; ui_exec_campo 'Espaço adicional de backup' '0 (nenhuma nova cópia)'; return 0;;
        RECOVERY) ui_exec_campo 'Modo' 'Recovery — nenhuma nova cópia'; return 0;;
        *) ui_exec_campo 'Modo' 'Preparação completa';;
    esac
    ui_exec_campo 'Ponto de recuperação' "${ponto:-Não confirmado nesta preparação}"
    ui_exec_campo 'Tamanho do ponto' "${tamanho:-Não medido}"
    ui_exec_campo 'Espaço adicional ocupado' "${adicional:-Não medido}"
    ui_exec_campo 'Ocupação total dos backups' "${total:-Não medido}"
    ui_exec_campo 'Espaço livre antes' "${antes:-Não medido}"
    ui_exec_campo 'Espaço livre depois' "${depois:-Não medido}"
    [ -z "$reserva" ] || ui_exec_campo 'Reserva mínima' "$reserva"
    [ -z "$estimativa" ] || ui_exec_campo 'Estimativa prévia' "$estimativa"
}
ui_prep_resumo() {
    local rel_largura exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    rel_largura=$(ui_rel_largura); ui_exec_dimensionar 32
    ui_rel_borda; ui_titulo_faixa 'RESUMO DA PREPARAÇÃO'
    ui_prep_medidas
    ui_exec_campo 'Resultado' "$1" "$2"
    ui_exec_campo 'LOG exclusivo — opção 13' "$PREP_LOG"
    if [ "$PREP_REL_OK" = 1 ]; then ui_exec_campo 'Relatórios — opção 13' 'TXT | HTML | CSV | JSON' 82
    else ui_exec_campo 'Relatórios' 'Indisponíveis ou incompletos' 226; fi
    ui_exec_divisoria base_colunas; ui_rel_borda
}
verificar_log_tela() {
    local rel_largura linha estado cor cont=0
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    rel_largura=$(ui_rel_largura); ui_exec_dimensionar 32
    ui_rel_borda; ui_rel_linha 'LOG DA PREPARAÇÃO DO AMBIENTE' titulo
    ui_prep_medidas
    ui_exec_campo 'Arquivo exclusivo' "$PREP_LOG"
    ui_exec_secao 'REGISTROS DA PREPARAÇÃO' 9
    ui_exec_campo 'STATUS' 'INFORMAÇÃO' 226; ui_exec_divisoria meio
    while IFS= read -r linha || [ -n "$linha" ]; do
        [ -n "$linha" ] || continue
        estado=INFO; cor=39
        case "$linha" in '[ERRO'*|'E: '*) estado=ERRO; cor=196;; '[AVISO]'*|'W: '*) estado=AVISO; cor=226;; '[OK]'*|'[SUCESSO]'*) estado=OK; cor=82;; esac
        ui_exec_campo "$estado" "$linha" "$cor"; cont=$((cont+1))
    done < <(rel_usuario cat "$PREP_LOG" 2>/dev/null | limpar_ansi)
    ui_exec_divisoria fechar; ui_exec_span "Registros exibidos: $cont" centro
    ui_rel_opcoes_secao "$PREP_REL_OK" preparacao mesclado
    local ext mensagem rodape_pronto=1
    while :; do
        ui_escolher "$(ui_texto_escolha_formatos "$PREP_REL_OK")" linha "$rodape_pronto" || return 0
        rodape_pronto=0
        case "$linha" in 0|x|X) return 0;; 1) ext=txt;; 2) ext=html;; 3) ext=csv;; 4) ext=json;; *) continue;; esac
        [ "$PREP_REL_OK" = 1 ] || { ui_mensagem_painel "$(printf '[AVISO] Relatório indisponível.\n')"; continue; }
        abrir_relatorio_log "$(rel_arquivo "$PREP_PASTA" "$ext")" || true
    done
}

gerar_relatorios_execucao() (
    local pasta="$1" registro="$2" menu="$3" ambiente="$4" inicio="$5" fim="$6" rc="$7"
    local distro kernel arquitetura host sessao dm backup
    distro=$(grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '"')
    [ -n "$distro" ] || distro="${DISTRO_ID:-Não detectada} ${DISTRO_VERSION:-}"
    kernel=$(uname -r 2>/dev/null || printf 'Não identificado')
    arquitetura=$(uname -m 2>/dev/null || printf 'Não identificada')
    host=$(hostname 2>/dev/null || uname -n 2>/dev/null || printf 'Não identificado')
    sessao=$(cat /var/lib/muda-ambientes/proxima-sessao.txt 2>/dev/null || printf 'Não definida')
    dm=$(cat /var/lib/muda-ambientes/proximo-dm.txt 2>/dev/null || printf 'Não definido')
    case "$menu" in
        0) backup=$(rel_usuario env LC_ALL=C awk '/^\[INFO\] Backup nesta preparação: / {sub(/^\[INFO\] Backup nesta preparação: /, ""); b=$0} /^\[OK\] Backup local registrado: / {b="Novo ponto registrado: " substr($0,index($0,": ")+2)} /^\[BACKUP\] Ponto anterior preservado até validação gráfica: / {b="Ponto anterior preservado: " substr($0,index($0,": ")+2)} END {print b}' "$registro")
           [ -n "$backup" ] || backup='Não confirmado nesta preparação';;
        1|2|3|4|5|6) backup='Não se aplica';;
        8) backup=$(rel_usuario env LC_ALL=C awk '/^\[INFO\] Ponto de recuperação registrado: / {sub(/^.*: /, ""); p=$0} /^\[INFO\] Nenhum ponto completo registrado foi identificado\./ {p="Nenhum backup registrado"} END {print p}' "$registro"); [ -n "$backup" ] || backup='Não confirmado nesta consulta';;
        *) backup=$(cat /var/lib/muda-ambientes/ultimo-backup.txt 2>/dev/null || cat "$DIR_BACKUP/ultimo-backup.txt" 2>/dev/null || printf 'Não encontrado');;
    esac
    umask 077
    rel_usuario env M_PASTA="$pasta" M_MENU="$menu" M_AMBIENTE="$ambiente" M_INICIO="$inicio" M_FIM="$fim" M_RC="$rc" M_DISTRO="$distro" M_KERNEL="$kernel" M_ARQ="$arquitetura" M_HOST="$host" M_USUARIO="$USUARIO_REAL" M_PKG="${PKG_MGR:-Não detectado}" M_SESSAO="$sessao" M_DM="$dm" M_BACKUP="$backup" M_LOG="$LOG_FILE" M_PREP_MODO="${PREP_MODO:-}" LC_ALL=C awk '
    function json(s,    i,c,o) {
        o="\""; for(i=1;i<=length(s);i++){ c=substr(s,i,1); if(c=="\"") o=o "\\\""; else if(c=="\\") o=o "\\\\"; else if(c in ctl) o=o ctl[c]; else o=o c }; return o "\""
    }
    function html(s) { gsub(/&/,"\\&amp;",s); gsub(/</,"\\&lt;",s); gsub(/>/,"\\&gt;",s); gsub(/"/,"\\&quot;",s); gsub(/[\001-\010\013-\037]/," ",s); return s }
    function csv(s) { if(s ~ /^[[:space:]]*[=+@-]/ || s ~ /^[\t\r]/) s="\047" s; gsub(/"/,"\"\"",s); return "\"" s "\"" }
    function campo(k,l,v) { chaves[++m]=k; rotulos[m]=l; valores[m]=v }
    function card(l,v,    cls) { cls="valor"; if(l=="Resultado" || l=="Código de saída") cls=cls " " status; print "<div class=\"campo\"><span class=\"rotulo\">" html(l) "</span><strong class=\"" cls "\">" html(v) "</strong></div>" > h }
    function csvrow(a,b,c,d,e,f) { print csv(a) ";" csv(b) ";" csv(c) ";" csv(d) ";" csv(e) ";" csv(f) > cfile }
    function repetir(c,n,    r,i) { r=""; for(i=0;i<n;i++) r=r c; return r }
    function ulen(s,    q) { q=s; gsub(/[\200-\277]/,"",q); return length(q) }
    function alinhar(s,w) { return s repetir(" ",w-ulen(s)) }
    function titulo_txt(s) { print "\n" repetir("=",100) "\n" repetir(" ",int((100-ulen(s))/2)) s "\n" repetir("-",100) > t }
    function campo_txt(l,v) { print alinhar(l,34) " | " v > t }
    function grupo(i) { if(ENVIRON["M_MENU"]=="0") return i<=6?"execucao":(i<=12?"sistema":(chaves[i] ~ /^(modo_preparacao|backup_|ferramentas_)/?"preparacao":"arquivos")); return i<=6?"execucao":(i<=12?"sistema":(i<=(ENVIRON["M_MENU"]+0>=1 && ENVIRON["M_MENU"]+0<=6?14:15)?"configuracao":"arquivos")) }
    function grupo_titulo(i) { if(grupo(i)=="preparacao") return "Preparação e recuperação"; return grupo(i)=="execucao"?"Dados da execução":(grupo(i)=="sistema"?"Ambiente e sistema":(grupo(i)=="configuracao"?(ENVIRON["M_MENU"]+0>=1 && ENVIRON["M_MENU"]+0<=6?"Configuração registrada":"Configuração e recuperação registradas"):"Localização dos arquivos")) }
    function classe(s) { return s=="ERRO"?"ERRO":(s=="AVISO"?"AVISO":(s=="OK"||s=="SUCESSO"?"OK":(s=="BACKUP"||s=="ROLLBACK"?"BACKUP":"INFO"))) }
    function linha_html(i) { print "<tr><td>" i "</td><td><span class=\"badge " classe(tipos[i]) "\">" html(tipos[i]) "</span></td><td>" html(mensagens[i]) "</td></tr>" > h }
    function tabela_inicio() { print "<div class=\"tabela\"><table><thead><tr><th>Nº</th><th>Status</th><th>Informação</th></tr></thead><tbody>" > h }
    function kpi(l,v,c) { print "<div class=\"kpi " c "\"><span>" html(l) "</span><strong>" v "</strong></div>" > h }
    function json_campo(i) { return (chaves[i]=="menu"||chaves[i]=="codigo_saida"||chaves[i] ~ /^ferramentas_/)?sprintf("%d",valores[i]):json(valores[i]) }
    BEGIN {
        for(i=0;i<32;i++) ctl[sprintf("%c",i)]=sprintf("\\u%04x",i)
        p=ENVIRON["M_PASTA"]; nome=p; sub(/^.*\//,"",nome); t=p "/" nome ".txt"; cfile=p "/" nome ".csv"; j=p "/" nome ".json"; h=p "/" nome ".html"; resumo=p "/resumo.info"
        campo("menu",ENVIRON["M_MENU"]=="0"?"Identificador interno (preparação)":"Opção",ENVIRON["M_MENU"]); campo("ambiente","Ação / ambiente solicitado",ENVIRON["M_AMBIENTE"])
        campo("inicio","Início",ENVIRON["M_INICIO"]); campo("fim","Término",ENVIRON["M_FIM"])
        campo("resultado","Resultado",ENVIRON["M_RC"]=="0"?(ENVIRON["M_MENU"]=="15"?"Preparação do reboot concluída; reinicialização não confirmada":"Concluída (código 0)"):"Falha na execução")
        campo("codigo_saida","Código de saída",ENVIRON["M_RC"])
        campo("host","Máquina",ENVIRON["M_HOST"]); campo("usuario","Usuário",ENVIRON["M_USUARIO"])
        campo("distribuicao","Distribuição",ENVIRON["M_DISTRO"]); campo("kernel","Kernel",ENVIRON["M_KERNEL"])
        campo("arquitetura","Arquitetura",ENVIRON["M_ARQ"]); campo("gerenciador","Gerenciador de pacotes",ENVIRON["M_PKG"])
        if(ENVIRON["M_MENU"]=="0") {
            campo("modo_preparacao","Modo selecionado",ENVIRON["M_PREP_MODO"]=="SEM_BACKUP"?"Sem backup — ferramentas e inventário":(ENVIRON["M_PREP_MODO"]=="RECOVERY"?"Modo de recuperação":"Preparação completa")); campo("backup_preparacao","Backup nesta preparação",ENVIRON["M_BACKUP"])
        } else {
            campo("sessao_registrada","Sessão registrada no sistema",ENVIRON["M_SESSAO"]); campo("dm_registrado","Gerenciador de tela registrado",ENVIRON["M_DM"])
            if(ENVIRON["M_MENU"]+0>6) campo("ultimo_backup","Último backup registrado",ENVIRON["M_BACKUP"])
            campo("log_geral","LOG da sessão",ENVIRON["M_LOG"])
        }
        if(ENVIRON["M_MENU"]!="0") { campo("diretorio","Pasta dos relatórios",p); campo("log_individual","LOG individual",p "/" nome ".log") }
    }
    {
        s=$0; gsub(/\033\[[0-?]*[ -\/]*[@-~]/,"",s); sub(/\r$/,"",s); gsub(/[\001-\010\013-\037]/," ",s); if(s=="") next
        tipo="INFO"; msg=s
        if(s ~ /^E: /) tipo="ERRO"; else if(s ~ /^W: /) tipo="AVISO";
        if(s ~ /^\[[^]]+\]/){ k=s; sub(/^\[/,"",k); sub(/\].*$/,"",k); msg=s; sub(/^\[[^]]+\][ ]?/,"",msg)
            if(k ~ /^ERRO/) tipo="ERRO"; else if(k=="OK" || k=="SUCESSO") tipo=k; else if(k=="AVISO" || k=="BACKUP" || k=="ROLLBACK" || k=="COMANDO" || k=="SUDO" || k=="INFO" || k=="DETECÇÃO" || k=="DETECCAO" || k=="CONFIGURAÇÃO" || k=="CONFIGURACAO" || k=="DM OFICIAL") tipo=k; else { tipo="INFO"; msg=s }
        }
        if(ENVIRON["M_MENU"]=="0") {
            if(s ~ /^\[OK\] Ferramenta presente: /) presentes++
            if(s ~ /^\[OK\] Ferramenta instalada e confirmada: /) instaladas++
            if(s ~ /^\[ERRO\] (Ferramenta (não disponível|indisponível)|Sem perfil de pacote)/) indisponiveis++
            if(s ~ /^\[INFO\] Backup: ocupação adicional nesta operação: /) adicional=substr(s,index(s,"operação: ")+length("operação: "))
            if(s ~ /^\[INFO\] Backup: tamanho do ponto /) { tamanho=s; sub(/^.*\): /,"",tamanho) }
        }
        tipos[++n]=tipo; mensagens[n]=s; if(tipo=="OK" || tipo=="SUCESSO") ok++; else if(tipo=="ERRO") erros++; else if(tipo=="AVISO") avisos++
    }
    END {
        if(ENVIRON["M_MENU"]=="0") {
            if(ENVIRON["M_PREP_MODO"]!="RECOVERY") {
                campo("ferramentas_presentes","Ferramentas já presentes",presentes+0); campo("ferramentas_instaladas","Ferramentas instaladas e confirmadas",instaladas+0); campo("ferramentas_indisponiveis","Ferramentas indisponíveis",indisponiveis+0)
            }
            if(ENVIRON["M_PREP_MODO"]=="SEM_BACKUP") adicional="0 — nenhuma nova cópia"
            if(adicional!="") campo("backup_espaco_adicional","Espaço adicional de backup",adicional)
            if(tamanho!="") campo("backup_tamanho","Tamanho do ponto",tamanho)
            campo("diretorio","Pasta dos relatórios",p); campo("log_individual","LOG individual",p "/" nome ".log")
        }
        print repetir("=",100) "\n" repetir(" ",int((100-ulen("MUDA-AMB | RELATÓRIO INDIVIDUAL"))/2)) "MUDA-AMB | RELATÓRIO INDIVIDUAL" "\nGerenciador de ambientes Linux | Everaldo Costa Silva | Licença MIT\n" repetir("=",100) > t
        print "\"bloco\";\"campo\";\"tipo\";\"valor\";\"chave\";\"numero\"" > cfile
        csvrow("identificacao","Programa","","MUDA-AMB","programa",""); csvrow("identificacao","Autor","","Everaldo Costa Silva","autor",""); csvrow("identificacao","Licença","","MIT","licenca","")
        csvrow("identificacao","Versão do formato","","3","versao_relatorio","")
        print "{\n  \"programa\": \"MUDA-AMB\",\n  \"autor\": \"Everaldo Costa Silva\",\n  \"licenca\": \"MIT\",\n  \"versao_relatorio\": 3,\n  \"execucao\": {" > j
        print "<!doctype html><html lang=\"pt-BR\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta http-equiv=\"Content-Security-Policy\" content=\"default-src none; style-src \047unsafe-inline\047; base-uri none; form-action none\"><title>MUDA-AMB | Relatório de execução</title>" > h
        print "<style>*{box-sizing:border-box}html{color-scheme:dark;scroll-behavior:smooth}body{margin:0;background:radial-gradient(ellipse at 8% 0,#192d4b 0,transparent 42%),radial-gradient(ellipse at 100% 0,#371a32 0,transparent 36%),#080b15;color:#eef4ff;font:15px/1.5 system-ui,sans-serif}main{max-width:1500px;margin:auto;padding:clamp(12px,2.3vw,32px)}header,section,footer{border:1px solid #334362;border-radius:14px;margin:0 0 16px;background:#111a2a;box-shadow:0 8px 26px #0005}header{padding:14px 20px 12px;border-top:4px solid #ffb000;background:linear-gradient(110deg,#251c28,#121e35 52%,#132d37)}.hero-top{display:grid;grid-template-columns:minmax(0,1fr) minmax(200px,auto);align-items:center;gap:12px 24px}.eyebrow{font-size:11px;font-weight:900;letter-spacing:.16em;color:#42f5ff}h1{font-size:clamp(30px,4vw,48px);line-height:1.08;letter-spacing:.055em;margin:4px 0;color:#ffdc38;background:linear-gradient(95deg,#fff37b,#ffb000 52%,#ff536a);background-clip:text;-webkit-background-clip:text;-webkit-text-fill-color:transparent;font-weight:950}.hero-sub{font-weight:700;color:#f4f7ff;margin:3px 0}.hero-meta{text-align:right;min-width:0}.hero-meta p{overflow-wrap:anywhere}.sub{font-size:12px;color:#c0cde2}.hero-status{display:inline-block;border:1px solid currentColor;border-radius:6px;padding:5px 12px;font-size:13px;font-weight:900;margin-bottom:5px;overflow-wrap:anywhere;max-width:100%}.hero-status.OK{background:#073b2d}.hero-status.ERRO{background:#4b1229}.hero-status.AVISO{background:#453200}p{margin:4px 0}nav{display:flex;flex-wrap:wrap;gap:7px;align-items:center}header nav{margin-top:10px;padding-top:9px;border-top:1px solid #40506a}nav a{display:inline-block;color:#57f1ff;font-size:13px;font-weight:800;text-decoration:none;background:#142c40;border:1px solid #35617b;border-radius:7px;padding:6px 12px}nav a:hover,nav a:focus-visible{color:#ffeb46;border-color:#ffeb46;outline:2px solid #ffeb46;outline-offset:2px;background:#263147}section{padding:clamp(12px,2vw,24px)}h2{margin:0 0 14px;padding:9px 14px;border-radius:7px;color:#0a1120;font-size:16px;font-weight:900;letter-spacing:.04em;text-transform:uppercase;background:linear-gradient(100deg,#ffdf29,#ff8a31)}#sistema h2{background:linear-gradient(100deg,#28e0ff,#729cff)}#configuracao h2{background:linear-gradient(100deg,#c48aff,#8c9cff)}#preparacao h2{background:linear-gradient(100deg,#2effa6,#22d8ff)}#arquivos h2{background:linear-gradient(100deg,#ffc34d,#ff8cc5)}#alertas h2{background:linear-gradient(100deg,#ff658a,#ffac47)}#registros h2{background:linear-gradient(100deg,#21efdc,#69a8ff)}#formatos h2{background:linear-gradient(100deg,#53ffaf,#26e5ff)}.kpis{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:12px;margin-bottom:16px}.kpi{border:1px solid currentColor;border-top:4px solid currentColor;border-radius:10px;padding:12px 16px;text-align:left;box-shadow:0 6px 18px #0004}.kpi.INFO{background:linear-gradient(145deg,#10394b,#101c31)}.kpi.OK{background:linear-gradient(145deg,#0b4934,#10251e)}.kpi.ERRO{background:linear-gradient(145deg,#52172f,#291322)}.kpi.AVISO{background:linear-gradient(145deg,#51400b,#2b2115)}.kpi span{display:block;font-size:12px;font-weight:900;letter-spacing:.06em;text-transform:uppercase}.kpi strong{display:block;font-size:clamp(28px,4vw,44px);line-height:1.1;margin-top:5px;font-variant-numeric:tabular-nums}.INFO{color:#44efff}.OK{color:#4dffa2}.ERRO{color:#ff729d}.AVISO{color:#ffdd38}.BACKUP{color:#d5a8ff}.grade,.tabela{border:1px solid #354762;border-radius:9px;overflow:hidden}.campo{display:grid;grid-template-columns:minmax(140px,30%) minmax(0,1fr);background:#101b2e;border-bottom:1px solid #2d405a;min-width:0}.campo:nth-child(even){background:#17253a}.campo:last-child{border-bottom:0}.rotulo{color:#ffdb55;font-size:13px;font-weight:850;padding:10px 14px;overflow-wrap:anywhere;background:#ffbe0007}.valor{color:#75efff;border-left:1px solid #354762;font-weight:700;padding:10px 14px;overflow-wrap:anywhere;white-space:pre-wrap}.valor.ERRO{color:#ff729d}.valor.OK{color:#4dffa2}.valor.AVISO{color:#ffdd38}.tabela{overflow-x:auto}table{width:100%;border-collapse:collapse;table-layout:fixed}th,td{text-align:left;padding:9px 12px;border-bottom:1px solid #2d405a;vertical-align:top;overflow-wrap:anywhere}th{color:#73f0ff;background:#203a53;text-transform:uppercase;font-size:12px;letter-spacing:.06em}th:first-child{width:62px}th:nth-child(2){width:145px}td:first-child{color:#b8c9e2;font-variant-numeric:tabular-nums}td:last-child{white-space:pre-wrap;font:13px/1.55 ui-monospace,monospace}tbody tr:nth-child(even){background:#18263a}tbody tr:hover,.campo:hover{background:#233752}tbody tr:last-child td{border-bottom:0}.badge{display:inline-block;font-size:11px;font-weight:900;border:1px solid currentColor;border-radius:5px;padding:3px 7px;background:#122638}.badge.OK{background:#103e2c}.badge.ERRO{background:#4b132e}.badge.AVISO{background:#493707}.badge.BACKUP{background:#372351}.nota{font-size:12px;color:#b9cce5;margin-top:10px}.vazio{padding:12px;background:#12362c;border:1px solid #28ac72;color:#65ffb3;border-radius:7px;text-align:center}#formatos nav{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px}#formatos nav a{padding:12px;text-align:center;border-top:3px solid currentColor}#formatos nav a:nth-child(1){color:#ffdb55}#formatos nav a:nth-child(2){color:#66ffa8}#formatos nav a:nth-child(3){color:#cda3ff}#formatos nav a:nth-child(4){color:#72efff}footer{padding:14px 20px 0;background:linear-gradient(105deg,#231b30,#14263a 60%,#15353a);border-bottom:4px solid #26ebdd;overflow:hidden}.footer-top{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap}.footer-brand{color:#ffcf36;font-size:19px;font-weight:950;letter-spacing:.06em}.footer-caption{font-size:12px;color:#c1cfe6}.footer-bottom{display:flex;justify-content:space-between;flex-wrap:wrap;gap:8px;margin:12px -20px 0;padding:9px 20px;border-top:1px solid #40546c;background:#0b1422;font-size:12px;color:#b9c9e2}.footer-bottom strong{color:#62f0ff}@media(max-width:680px){main{padding:10px}header,footer{padding:12px}.hero-top{grid-template-columns:1fr;gap:8px}.hero-meta{text-align:left}.kpis{grid-template-columns:repeat(2,minmax(0,1fr));gap:8px}.campo{grid-template-columns:1fr}.rotulo{padding-bottom:3px}.valor{border-left:0;padding-top:3px}th:first-child{width:40px}th:nth-child(2){width:94px}th,td{padding:7px 5px}#formatos nav{grid-template-columns:repeat(2,minmax(0,1fr))}.footer-bottom{margin:10px -12px -12px;padding:9px 12px}.kpi{padding:10px}}@media print{html{color-scheme:light}body,header,section,footer,.kpi,.campo,tbody tr:nth-child(even),.footer-bottom{background:#fff!important;color:#111!important;box-shadow:none;border-color:#ccc}h1{-webkit-text-fill-color:#111;color:#111;background:none}h2,th{background:#e5e7eb!important;color:#111!important}.rotulo,.valor,.sub,.nota,.kpi strong,.kpi span,.footer-brand,.footer-caption,.footer-bottom strong,.hero-sub,.eyebrow,td:first-child,.badge,.hero-status{color:#111!important;background:#fff!important}nav{display:none!important}thead{display:table-header-group}tr{break-inside:avoid}}</style></head><body><main>" > h
        status=ENVIRON["M_RC"]!="0"?"ERRO":(ENVIRON["M_MENU"]=="15"?"AVISO":"OK")
        print "<header id=\"topo\"><div class=\"hero-top\"><div><div class=\"eyebrow\">LINUX • RELATÓRIO OPERACIONAL • DARK V5</div><h1>MUDA-AMB</h1><p class=\"hero-sub\">Gerenciador de ambientes Linux</p><p class=\"sub\">Autor: Everaldo Costa Silva | Licença: MIT</p></div><div class=\"hero-meta\"><div class=\"hero-status " status "\">" html(valores[5]) "</div><p>" (ENVIRON["M_MENU"]=="0"?"Preparação inicial":"Opção " html(valores[1])) " — " html(valores[2]) "</p><p class=\"sub\">" html(valores[3]) " → " html(valores[4]) "</p></div></div><nav aria-label=\"Navegação do relatório\"><a href=\"#dados\">Execução</a><a href=\"#sistema\">Sistema</a><a href=\"#alertas\">Erros e alertas</a><a href=\"#registros\">Registros</a><a href=\"#formatos\">Arquivos</a></nav></header>" > h
        print "<div class=\"kpis\" aria-label=\"Resumo da execução\">" > h
        kpi("Registros",n+0,"INFO"); kpi("OK / Sucesso",ok+0,"OK"); kpi("Erros",erros+0,"ERRO"); kpi("Alertas",avisos+0,"AVISO"); print "</div>" > h
        for(i=1;i<=m;i++){
            if(i==1 || grupo(i)!=grupo(i-1)) {
                if(i>1) print "</div></section>" > h
                titulo_txt(grupo_titulo(i)); print "<section id=\"" (i==1?"dados":grupo(i)) "\"><h2>" html(grupo_titulo(i)) "</h2><div class=\"grade\">" > h
            }
            campo_txt(rotulos[i],valores[i]); csvrow(grupo(i),rotulos[i],"",valores[i],chaves[i],""); print "    " json(chaves[i]) ": " json_campo(i) (i<m?",":"") > j; card(rotulos[i],valores[i])
        }
        print "</div>" (ENVIRON["M_MENU"]=="0"?"":"<p class=\"nota\">Os dados registrados no sistema podem ser anteriores à execução atual. Não confirmam a sessão gráfica ativa.</p>") "</section>" > h
        titulo_txt("RESUMO DA EXECUÇÃO"); campo_txt("Registros",n+0); campo_txt("OK / Sucesso",ok+0); campo_txt("Erros",erros+0); campo_txt("Alertas",avisos+0)
        print "Contagem de mensagens por categoria, não de pacotes." > t
        csvrow("resumo","Registros","",n+0,"registros",""); csvrow("resumo","OK/Sucesso","OK",ok+0,"ok",""); csvrow("resumo","Erros","ERRO",erros+0,"erros",""); csvrow("resumo","Avisos","AVISO",avisos+0,"avisos","")
        print "  },\n  \"resumo\": {\n    \"registros\": " n+0 ",\n    \"ok\": " ok+0 ",\n    \"erros\": " erros+0 ",\n    \"avisos\": " avisos+0 "\n  },\n  \"erros_e_alertas\": [" > j
        titulo_txt("ERROS E ALERTAS DA EXECUÇÃO"); print alinhar("Nº",8) " | " alinhar("STATUS",16) " | INFORMAÇÃO" > t; print repetir("-",100) > t
        print "<section id=\"alertas\" class=\"alerta\"><h2>Erros e alertas desta execução</h2>" > h
        if(erros+avisos>0) {
            tabela_inicio(); sep=""
            for(i=1;i<=n;i++) if(tipos[i]=="ERRO" || tipos[i]=="AVISO") {
                print alinhar(i,8) " | " alinhar(tipos[i],16) " | " mensagens[i] > t; linha_html(i)
                printf "%s    {\"linha\": %d, \"tipo\": %s, \"mensagem\": %s}",sep,i,json(tipos[i]),json(mensagens[i]) > j; sep=",\n"
            }
            print "</tbody></table></div>" > h; print "" > j
        } else { print "Nenhum erro ou alerta classificado nos registros." > t; print "<p class=\"vazio\">Nenhum erro ou alerta classificado nos registros.</p>" > h }
        print "  ],\n  \"registros\": [" > j
        titulo_txt("REGISTROS DA EXECUÇÃO"); print alinhar("Nº",8) " | " alinhar("STATUS",16) " | INFORMAÇÃO" > t; print repetir("-",100) > t
        print "<p class=\"nota\">O resultado da operação é indicado pelo código de saída, independentemente dos contadores de mensagens.</p></section><section id=\"registros\"><h2>Registros completos da execução</h2>" > h; tabela_inicio()
        for(i=1;i<=n;i++){
            print alinhar(i,8) " | " alinhar(tipos[i],16) " | " mensagens[i] > t; csvrow("registro",i,tipos[i],mensagens[i],"mensagem",i); print "    {\"linha\": " i ", \"tipo\": " json(tipos[i]) ", \"mensagem\": " json(mensagens[i]) "}" (i<n?",":"") > j
            linha_html(i)
        }
        print "  ]\n}" > j
        titulo_txt("FIM DO RELATÓRIO"); print "MUDA-AMB | Everaldo Costa Silva | MIT | " ENVIRON["M_FIM"] > t
        print "</tbody></table></div><p class=\"nota\">Registros da execução individual, na ordem capturada. Contadores por categoria de mensagem.</p></section><section id=\"formatos\"><h2>Arquivos da mesma execução</h2><nav><a href=\"" html(nome) ".txt\">TXT — texto</a><a href=\"" html(nome) ".csv\">CSV — planilha</a><a href=\"" html(nome) ".json\">JSON — dados</a><a href=\"" html(nome) ".log\">LOG — original</a></nav></section><footer><div class=\"footer-top\"><div><div class=\"footer-brand\">MUDA-AMB</div><div class=\"footer-caption\">Relatório individual de execução</div></div><nav aria-label=\"Navegação do rodapé\"><a href=\"#formatos\">Arquivos da execução</a><a href=\"#registros\">Registros</a><a href=\"#topo\">Voltar ao topo ↑</a></nav></div><div class=\"footer-bottom\"><span><strong>Autor:</strong> Everaldo Costa Silva • <strong>Licença:</strong> MIT</span><span><strong>Término:</strong> " html(ENVIRON["M_FIM"]) "</span></div></footer></main></body></html>" > h
        print n+0 "\n" ok+0 "\n" erros+0 "\n" avisos+0 "\n" ENVIRON["M_DISTRO"] "\n" ENVIRON["M_KERNEL"] "\n" ENVIRON["M_PKG"] "\n" ENVIRON["M_SESSAO"] "\n" ENVIRON["M_DM"] "\n" ENVIRON["M_BACKUP"] "\n" ENVIRON["M_FIM"] > resumo; falha=0; if(close(resumo)!=0) falha=1; if(close(t)!=0) falha=1; if(close(cfile)!=0) falha=1; if(close(j)!=0) falha=1; if(close(h)!=0) falha=1; if(falha) exit 1
    }' "$registro" || return 1
    local ext
    for ext in txt csv json html; do [ -s "$pasta/${pasta##*/}.$ext" ] || return 1; done
    printf '%s\n%s\n%s\n%s\n' "$menu" "$ambiente" "$inicio" "$rc" | rel_usuario bash -c 'umask 077; cat > "$1"' _ "$pasta/execucao.info" || return 1
    rel_usuario bash -c 'umask 077; : > "$1"' _ "$pasta/.completo" || return 1
)

ui_terminal_geometria() {
    local medida linhas colunas
    [ -t 3 ] || return 1
    if command -v stty >/dev/null 2>&1 && medida=$(stty size <&3 2>/dev/null); then
        read -r linhas colunas <<< "$medida"
        case "$linhas:$colunas" in *[!0-9:]*|:*|*:) return 1;; esac
        if [ "$linhas" -gt 0 ] && [ "$colunas" -gt 0 ]; then
            printf '%s %s' "$linhas" "$colunas"; return 0
        fi
    fi
    return 1
}
ui_rel_largura() {
    local colunas medida linhas
    if [ -n "${UI_LARGURA_ATUAL:-}" ]; then
        printf '%s' "$UI_LARGURA_ATUAL"
        return 0
    fi
    if medida=$(ui_terminal_geometria); then
        read -r linhas colunas <<< "$medida"
    elif [ -t 3 ] && command -v tput >/dev/null 2>&1; then
        colunas=$(unset COLUMNS LINES; tput cols 2>/dev/null) || colunas=''
    fi
    colunas=${colunas:-${COLUMNS:-160}}
    case "$colunas" in ''|*[!0-9]*|0) colunas=160;; esac
    colunas=$((10#$colunas))
    colunas=$((colunas * 90 / 100))
    [ "$colunas" -ge 20 ] || colunas=20
    printf '%s' "$colunas"
}
ui_ajustar_largura_reducao() {
    local medida linhas colunas
    medida=$(ui_terminal_geometria) || return 0
    read -r linhas colunas <<< "$medida"
    if [ "$colunas" -lt "$UI_LARGURA_ATUAL" ]; then
        UI_LARGURA_ATUAL=''; UI_LARGURA_ATUAL=$(ui_rel_largura)
    fi
    return 0
}
ui_ampliar_terminal() {
    local medida linhas colunas alvo tentativa
    [ -t 3 ] || return 0
    [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || return 0
    [ -z "${TMUX:-}${STY:-}${SSH_CONNECTION:-}${SSH_TTY:-}" ] || return 0
    case "${TERM:-}" in xterm*|vte*|konsole*|rxvt*|alacritty*|kitty*|foot*) ;; *) return 0;; esac
    medida=$(ui_terminal_geometria) || return 0
    read -r linhas colunas <<< "$medida"
    alvo=$(( ( ((colunas * 60 / 100) * 2 * 120 + 99) / 100 * 110 + 99 ) / 100 ))
    [ "$alvo" -gt "$colunas" ] || return 0
    printf '\033[8;%s;%st' "$linhas" "$alvo" >&3
    for tentativa in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.05
        medida=$(ui_terminal_geometria) || break
        read -r linhas colunas <<< "$medida"
        [ "$colunas" -lt "$alvo" ] || break
    done
    return 0
}
ui_topo_tela() {
    case "${TERM:-}" in ''|dumb) return 0;; esac
    if [ -t 3 ]; then
        printf '\033[0m\033[2J\033[H' >&3
    elif [ -t 0 ]; then
        { printf '\033[0m\033[2J\033[H' >/dev/tty; } 2>/dev/null || true
    fi
    return 0
}
ui_rel_borda() {
    local i cor anterior=-1
    for ((i=0;i<rel_largura;i++)); do
        case $((i*6/rel_largura)) in 0) cor=226;; 1|5) cor=220;; 2|4) cor=214;; *) cor=208;; esac
        if [ "$cor" -ne "$anterior" ]; then ui_cor "$cor"; anterior=$cor; fi
        printf '█' >&3
    done
    ui_reset_cor; printf '\n' >&3
}
ui_medir_texto() {
    local medida
    medida=$(printf '%s' "$1" | LC_ALL="${UI_UTF8_LOCALE:-${LC_ALL:-${LANG:-C}}}" wc -L 2>/dev/null)
    case "$medida" in ''|*[!0-9]*) medida=${#1};; esac
    printf '%s' "$medida"
}
ui_dividir_texto() {
    local LC_ALL="${UI_UTF8_LOCALE:-${LC_ALL:-${LC_CTYPE:-${LANG:-C}}}}"
    local texto="$1" limite="$2" tamanho medida inicio fim meio
    texto=${texto//[[:cntrl:]]/ }
    tamanho=${#texto}; [ "$tamanho" -le "$limite" ] || tamanho=$limite
    ui_parte=${texto:0:tamanho}; medida=$(ui_medir_texto "$ui_parte")
    if [ "$medida" -gt "$limite" ]; then
        inicio=0; fim=$tamanho
        while [ "$inicio" -lt "$fim" ]; do
            meio=$(((inicio+fim+1)/2))
            if [ "$(ui_medir_texto "${texto:0:meio}")" -le "$limite" ]; then inicio=$meio; else fim=$((meio-1)); fi
        done
        tamanho=$inicio; ui_parte=${texto:0:tamanho}; medida=$(ui_medir_texto "$ui_parte")
    fi
    ui_resto=${texto:tamanho}; ui_padding=$((limite-medida))
}
ui_negrito() { [ "$UI_COLOR_MODE" -ne 1 ] || printf '\033[1m' >&3; }
ui_rotulo() { ui_cor 226; ui_negrito; }
ui_rel_linha() {
    local texto="${1:-}" estilo="${2:-normal}" limite=$((rel_largura-4)) esquerda direita
    local ui_parte ui_resto ui_padding
    while :; do
        ui_dividir_texto "$texto" "$limite"; texto=$ui_resto; esquerda=0
        case "$estilo" in titulo|centro|centro_azul|opcoes) esquerda=$((ui_padding/2));; esac
        direita=$((ui_padding-esquerda))
        ui_cor 226; printf '█' >&3; ui_reset_cor
        printf ' %*s' "$esquerda" '' >&3
        case "$estilo" in titulo|opcoes|cabecalho) ui_fundo_inicio;; menu_destaque) ;; valor|centro_azul|centro) ui_exec_cor_valor 39;; esac
        if [ "$estilo" = menu_destaque ]; then ui_menu_texto_colorido "$ui_parte"; else printf '%s' "$ui_parte" >&3; ui_reset_cor; fi
        printf '%*s ' "$direita" '' >&3
        ui_cor 226; printf '█\n' >&3; ui_reset_cor
        [ -n "$texto" ] || break
    done
}
ui_titulo_faixa() {
    local texto="$1" limite=$((rel_largura-2)) esquerda direita
    local ui_parte ui_resto ui_padding
    while :; do
        ui_dividir_texto "$texto" "$((limite-2))"; texto=$ui_resto
        esquerda=$((ui_padding/2)); direita=$((ui_padding-esquerda))
        ui_cor 226; printf '█' >&3; ui_reset_cor
        if [ "$UI_COLOR_MODE" -eq 1 ]; then
            ui_fundo_inicio
            printf ' %*s%s%*s ' "$esquerda" '' "$ui_parte" "$direita" '' >&3
            ui_fundo_fim
        else
            printf '%s %s %s' "$(ui_exec_repetir '█' "$esquerda")" "$ui_parte" "$(ui_exec_repetir '█' "$direita")" >&3
        fi
        ui_cor 226; printf '█\n' >&3; ui_reset_cor
        [ -n "$texto" ] || break
    done
    ui_rel_borda
}
ui_preparacao_bloco() {
    local rotulo="$1" texto="$2" cor="${3:-39}" limite=$((rel_largura-12))
    local ui_parte ui_resto ui_padding parte resto
    [ "$limite" -ge 8 ] || limite=8
    case "$rotulo" in
        Atenção|ATENÇÃO*) ui_exec_span "$rotulo" valor 196;;
        *) ui_exec_span "$rotulo" rotulo;;
    esac
    while [ -n "$texto" ]; do
        ui_dividir_texto "$texto" "$limite"
        parte=$ui_parte; resto=$ui_resto
        if [ -n "$resto" ] && [ "${resto:0:1}" != ' ' ] && [[ "$parte" == *' '* ]]; then
            parte=${parte% *}; resto=${texto:${#parte}}
        fi
        ui_exec_span "    $parte" valor "$cor"
        texto=${resto# }
    done
    ui_exec_span '' normal
}
ui_preparacao_informativa() {
    local rel_largura exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1 escolha
    rel_largura=$(ui_rel_largura)
    ui_rel_borda; ui_titulo_faixa 'O QUE SERÁ PREPARADO'
    ui_exec_secao 'ETAPAS COMUNS AOS DOIS MODOS'
    ui_preparacao_bloco '01 — Sistema' 'Investigar distribuição, kernel, gerenciador de pacotes e diretórios.'
    ui_preparacao_bloco '02 — Ferramentas' 'Conferir os executáveis; instalar apenas dependências ausentes confirmadas no catálogo da distribuição.'
    ui_preparacao_bloco '03 — Inventário' 'Identificar ferramentas, serviços de rede, Wi-Fi e login sem alterar o ambiente gráfico.'
    ui_preparacao_bloco '04 — Relatórios' 'Gerar LOG exclusivo e relatórios TXT, HTML, CSV e JSON da preparação (opção 13).'
    ui_exec_secao 'ESCOLHA A PREPARAÇÃO'
    ui_preparacao_bloco '[1] Completa' 'Executar as etapas comuns e criar o backup offline compactado, quando autorizado.'
    ui_preparacao_bloco '[2] Pular Preparação' 'Executar as etapas comuns SEM criar backup. Pontos de recuperação anteriores permanecem intactos.' 39
    ui_exec_divisoria simples
    ui_exec_span 'ATENÇÃO — RECUPERAÇÃO DO SISTEMA' advertencia
    ui_exec_divisoria simples
    ui_exec_span '    Sem um novo backup:' rotulo
    ui_exec_span '    • Os pontos de recuperação anteriores são preservados.' valor 82
    ui_exec_span '    • Podem não refletir o estado atual do sistema.' valor 226
    ui_exec_span '' normal
    ui_exec_divisoria fechar
    ui_exec_span '[1] Preparação completa | [2] Pular Preparação | [0] Sair' opcoes
    if modo_recuperacao_atual; then
        ui_exec_divisoria base; ui_rel_borda; PREP_MODO=RECOVERY; return 0
    fi
    local rodape_pronto=1
    ui_rodape_interno 'Escolha [1/2/0] / 0 - Sair:' simples
    while :; do
        ui_escolher 'Escolha [1/2/0] / 0 - Sair:' escolha "$rodape_pronto" || return 1
        rodape_pronto=0
        case "$escolha" in
            1) PREP_MODO=COMPLETA; return 0;;
            2) PREP_MODO=SEM_BACKUP; return 0;;
            0) return 1;;
            *) ui_mensagem_painel "$(printf '[AVISO] Escolha 1, 2 ou 0.\n')";;
        esac
    done
}
ui_rel_titulo() {
    ui_rel_borda
    ui_rel_linha "$1" titulo
    ui_rel_linha ''
}
ui_rel_celula() {
    local texto="$1" largura="$2"
    texto=${texto:0:largura}
    printf '%s%*s' "$texto" "$((largura-${#texto}))" ''
}
ui_rel_tabela() {
    local numero="$1" menu="$2" ambiente="$3" data="$4" resultado="$5" estilo="${6:-normal}" linha
    local a=5 b=5 c=12 d=19 e
    if [ "$rel_largura" -ge 90 ]; then a=7; b=7; c=18; d=21; fi
    e=$((rel_largura-4-a-b-c-d-12))
    if [ "$e" -lt 12 ]; then
        if [ "$estilo" = cabecalho ]; then ui_rel_linha 'Nº / Opção / Ambiente / Data / Resultado' cabecalho
        else ui_rel_linha "[$numero] Menu $menu | $ambiente | $data | $resultado"; fi
        return
    fi
    linha="$(ui_rel_celula "$numero" "$a") │ $(ui_rel_celula "$menu" "$b") │ $(ui_rel_celula "$ambiente" "$c") │ $(ui_rel_celula "$data" "$d") │ $(ui_rel_celula "$resultado" "$e")"
    ui_rel_linha "$linha" "$estilo"
}
ui_exec_dimensionar() {
    local maximo="${1:-25}"
    exec_col_rotulo=0; exec_col_valor=0
    if [ "$rel_largura" -ge 32 ]; then
        exec_col_rotulo=$(((rel_largura-11)*38/100))
        [ "$exec_col_rotulo" -le "$maximo" ] || exec_col_rotulo=$maximo
        [ "$exec_col_rotulo" -le 29 ] || exec_col_rotulo=29
        exec_col_valor=$((rel_largura-11-exec_col_rotulo))
    fi
}
ui_exec_repetir() {
    local i texto=''
    for ((i=0;i<$2;i++)); do texto="$texto$1"; done
    printf '%s' "$texto"
}
ui_exec_margem_inicio() {
    ui_cor 226; printf '█' >&3; ui_reset_cor; printf ' ' >&3
}
ui_exec_margem_fim() {
    ui_reset_cor; printf ' ' >&3; ui_cor 226; printf '█\n' >&3; ui_reset_cor
}
ui_exec_divisoria() {
    local tipo="$1" esquerda direita meio=''
    case "$tipo" in
        topo) esquerda='┌'; direita='┐';;
        abrir) esquerda='├'; meio='┬'; direita='┤';;
        fechar) esquerda='├'; meio='┴'; direita='┤';;
        meio) esquerda='├'; meio='┼'; direita='┤';;
        base_colunas) esquerda='└'; meio='┴'; direita='┘';;
        base) esquerda='└'; direita='┘';;
        *) esquerda='├'; direita='┤';;
    esac
    ui_exec_margem_inicio; ui_cor 214
    printf '%s' "$esquerda" >&3
    if [ -n "$meio" ] && [ "$exec_col_rotulo" -gt 0 ]; then
        printf '%s%s%s' "$(ui_exec_repetir '─' "$((exec_col_rotulo+2))")" "$meio" "$(ui_exec_repetir '─' "$((exec_col_valor+2))")" >&3
    else
        printf '%s' "$(ui_exec_repetir '─' "$((rel_largura-6))")" >&3
    fi
    printf '%s' "$direita" >&3; ui_exec_margem_fim
}
ui_exec_cor_valor() {
    local cor="$1"
    if [ "$UI_COLOR_MODE" -eq 1 ] && [ "$UI_COLOR_256" -ne 1 ]; then
        case "$cor" in 82) printf '\033[92m' >&3;; 196) printf '\033[91m' >&3;; 39) printf '\033[96m' >&3;; *) ui_cor "$cor";; esac
    else
        [ "$cor" != 39 ] || cor=51
        ui_cor "$cor"
    fi
    ui_negrito
}
ui_exec_span() {
    local texto="$1" estilo="${2:-normal}" limite=$((rel_largura-8)) esquerda direita
    local ui_parte ui_resto ui_padding
    while :; do
        ui_dividir_texto "$texto" "$limite"; texto=$ui_resto; esquerda=0
        case "$estilo" in titulo|centro|opcoes|advertencia) esquerda=$((ui_padding/2));; esac
        direita=$((ui_padding-esquerda))
        ui_exec_margem_inicio; ui_cor 214; printf '│' >&3; ui_reset_cor
        case "$estilo" in titulo|opcoes) ui_fundo_inicio;; advertencia)
            if [ "$UI_COLOR_MODE" -eq 1 ]; then
                if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[1;48;5;124;38;5;231m' >&3
                else printf '\033[1;41;97m' >&3; fi
            fi;; rotulo) ui_rotulo;; valor) ui_exec_cor_valor "${3:-39}";; *) ui_exec_cor_valor 39;; esac
        printf ' %*s%s%*s ' "$esquerda" '' "$ui_parte" "$direita" '' >&3; ui_reset_cor
        ui_cor 214; printf '│' >&3; ui_exec_margem_fim
        [ -n "$texto" ] || break
    done
}
ui_mensagem_painel() {
    local rel_largura exec_col_rotulo=0 exec_col_valor=0 linha cor
    rel_largura=$(ui_rel_largura)
    ui_rel_borda
    ui_exec_divisoria topo
    while IFS= read -r linha || [ -n "$linha" ]; do
        cor=39
        case "$linha" in '[ERRO]'*) cor=196;; '[AVISO]'*|'[SUDO]'*) cor=226;; '[OK]'*) cor=82;; esac
        ui_exec_span "$linha" valor "$cor"
    done <<< "$1"
    ui_exec_divisoria base
    ui_rel_borda
}
ui_saida_avulsa_painel() {
    local linha rel_largura exec_col_rotulo=0 exec_col_valor=0
    rel_largura=$(ui_rel_largura)
    ui_rel_borda
    ui_exec_divisoria topo
    while IFS= read -r linha || [ -n "$linha" ]; do
        ui_exec_span "$linha" normal
    done
    ui_exec_divisoria base
    ui_rel_borda
}
ui_rodape_rotulo() {
    local texto="$1" limite=$((rel_largura-8)) reserva=10
    local ui_parte ui_resto ui_padding
    [ "$limite" -gt 12 ] || reserva=4
    while :; do
        ui_dividir_texto "$texto" "$((limite-reserva))"
        if [ -n "$ui_resto" ]; then
            ui_exec_span "$ui_parte" rotulo
            texto=$ui_resto
        else
            ui_exec_span "$ui_parte" rotulo
            break
        fi
    done
}
ui_rodape_interno() {
    ui_exec_divisoria "${2:-fechar}"
    ui_rodape_rotulo "$1"
    ui_exec_divisoria base
    ui_rel_borda
}
ui_escolher() {
    local ui_prompt="$1" ui_destino="$2" ui_pronto="${3:-0}" ui_info="${4:-}"
    local rel_largura exec_col_rotulo=0 exec_col_valor=0
    local ui_entrada='' ui_tecla='' ui_rc=0 ui_limite ui_parte ui_resto ui_padding
    local ui_inicio ui_reserva=10 ui_rotulo_restante ui_rotulo_largura
    rel_largura=$(ui_rel_largura)
    if [ "$ui_pronto" != 1 ]; then
        ui_rel_borda
        ui_exec_divisoria topo
        if [ -n "$ui_info" ]; then ui_exec_span "$ui_info"; ui_exec_divisoria simples; fi
        ui_rodape_rotulo "$ui_prompt"
        ui_exec_divisoria base
        ui_rel_borda
    fi
    if [ -t 0 ] && [ -t 3 ] && [ -n "${TERM:-}" ] && [ "$TERM" != dumb ]; then
        ui_limite=$((rel_largura-8))
        [ "$ui_limite" -gt 12 ] || ui_reserva=4
        ui_rotulo_restante=$ui_prompt
        while :; do
            ui_dividir_texto "$ui_rotulo_restante" "$((ui_limite-ui_reserva))"
            [ -n "$ui_resto" ] || break
            ui_rotulo_restante=$ui_resto
        done
        ui_rotulo_largura=$(ui_medir_texto "$ui_parte")
        ui_inicio=$((5+ui_rotulo_largura+1))
        ui_limite=$((ui_limite-ui_rotulo_largura-1))
        printf '\033[3A\033[%sG' "$ui_inicio" >&3
        while :; do
            if ! IFS= read -r -s -n 1 ui_tecla; then ui_rc=1; break; fi
            case "$ui_tecla" in
                '') break;;
                $'\004') [ -n "$ui_entrada" ] || ui_rc=1; break;;
                $'\177'|$'\b') [ -z "$ui_entrada" ] || ui_entrada=${ui_entrada:0:${#ui_entrada}-1};;
                $'\025') ui_entrada='';;
                [[:cntrl:]]) ;;
                *) if [ "$(ui_medir_texto "$ui_entrada$ui_tecla")" -le "$ui_limite" ]; then ui_entrada+="$ui_tecla"; fi;;
            esac
            ui_dividir_texto "$ui_entrada" "$ui_limite"
            printf '\033[%sG%s%*s\033[%sG' "$ui_inicio" "$ui_parte" "$ui_padding" '' "$((ui_inicio+ui_limite-ui_padding))" >&3
        done
        printf '\033[1B\r' >&3
        ui_exec_divisoria base
        ui_rel_borda
    else
        IFS= read -r ui_entrada || ui_rc=1
    fi
    printf -v "$ui_destino" '%s' "$ui_entrada"
    return "$ui_rc"
}
ui_texto_escolha_formatos() {
    if [ "$1" = 1 ]; then printf '%s' 'Escolha o formato / 0 - Voltar ao menu:'
    else printf '%s' 'Escolha / 0 - Voltar ao menu:'; fi
}
ui_exec_campo() {
    local rotulo="$1" valor="$2" cor="${3:-39}" parte_r parte_v pad_r pad_v
    local ui_parte ui_resto ui_padding
    if [ "$exec_col_rotulo" -eq 0 ]; then
        ui_exec_span "$rotulo" rotulo
        ui_exec_span "$valor" valor "$cor"
        return
    fi
    while :; do
        ui_dividir_texto "$rotulo" "$exec_col_rotulo"; parte_r=$ui_parte; rotulo=$ui_resto; pad_r=$ui_padding
        ui_dividir_texto "$valor" "$exec_col_valor"; parte_v=$ui_parte; valor=$ui_resto; pad_v=$ui_padding
        ui_exec_margem_inicio; ui_cor 214; printf '│' >&3; ui_reset_cor
        ui_rotulo; printf ' %s%*s ' "$parte_r" "$pad_r" '' >&3; ui_reset_cor
        ui_cor 214; printf '│' >&3; ui_reset_cor
        ui_exec_cor_valor "$cor"; printf ' %s%*s ' "$parte_v" "$pad_v" '' >&3; ui_reset_cor
        ui_cor 214; printf '│' >&3; ui_exec_margem_fim
        [ -n "$rotulo$valor" ] || break
    done
}
ui_exec_secao() {
    if [ "$exec_primeira_secao" -eq 1 ]; then
        ui_exec_divisoria topo; exec_primeira_secao=0
    else
        ui_exec_divisoria fechar
    fi
    ui_exec_span "$1" titulo
    if [ -n "${2:-}" ]; then ui_exec_dimensionar "$2"; fi
    ui_exec_divisoria abrir
}
ui_manutencao_dados() {
    local menu="$1" registro="$2" rc="$3" linha valor
    local dirs='Não registrado' sessoes='Não registrado' duplicadas='Não registrado' removidas='Não registrado' falhas='Não registrado'
    local copia_sessoes='' ponto='' copia='' integridade='Não confirmada' restauracao='Não confirmada' verificacao='Não registrada'
    if [ -n "$registro" ] && [ -f "$registro" ]; then
        while IFS= read -r linha || [ -n "$linha" ]; do
            case "$linha" in
                '[INFO] Diretórios verificados: '*) dirs=${linha#*: };;
                '[INFO] Sessões verificadas: '*) sessoes=${linha#*: };;
                '[INFO] Duplicidades encontradas: '*) duplicadas=${linha#*: };;
                '[INFO] Duplicidades removidas: '*) removidas=${linha#*: };;
                '[INFO] Falhas de remoção: '*) falhas=${linha#*: };;
                '[INFO] Ponto de recuperação registrado: '*) ponto=${linha#*: }; integridade='Marcador de conclusão localizado';;
                '[OK] Ambiente confirmado. '*) verificacao='Ambiente confirmado pelo usuário';;
                '[INFO] Validação gráfica pendente.'*) verificacao='Pendente — confirmação opcional';;
                '[INFO] Nenhuma validação gráfica pendente.'*) verificacao='Nenhuma pendência';;
                '[AVISO] Instalação incompleta. Validação gráfica não autorizada;'*) verificacao='Não autorizada: instalação incompleta';;
                '[INFO] Nenhum ponto completo registrado foi identificado.'*) ponto='Nenhum backup registrado'; integridade='Não se aplica';;
                '[BACKUP] Ponto anterior preservado até validação gráfica: '*) ponto=${linha#*: }; integridade='Ponto anterior preservado';;
                '[BACKUP] Copiando arquivos de sistema, pacotes instalados, rede e login para '*) copia=${linha#* para };;
                '[OK] Backup local registrado: '*) ponto=${linha#*: }; integridade='Arquivo compactado concluído; leitura antes da restauração';;
                '[OK] Backup local verificado: '*) ponto=${linha#*: }; integridade='Leitura do arquivo confirmada';;
                '[ROLLBACK] Verificando integridade de '*) ponto=${linha#* de }; verificacao='Iniciada';;
                '[ROLLBACK] Restaurando arquivos locais, sem acesso a repositórios.'*) restauracao='Iniciada';;
                '[OK] Arquivo compactado legível;'*) integridade='Estrutura e leitura confirmadas';;
                '[AVISO] Ponto Rsync legado:'*) integridade='Conferência estrutural do ponto legado';;
                '[INFO] Conferindo arquivos restaurados contra o snapshot.'*) verificacao='Comparação iniciada';;
                '[OK] Restauração local concluída.'*) restauracao='Concluída'; verificacao='Comparação concluída';;
            esac
        done < <(rel_usuario cat "$registro" 2>/dev/null | limpar_ansi)
    fi
    case "$menu" in
        7)
            ui_exec_secao 'VERIFICAÇÃO DE SESSÕES DUPLICADAS'
            ui_exec_campo 'Diretórios / Sessões' "$dirs / $sessoes"
            ui_exec_campo 'Encontradas / Removidas' "$duplicadas / $removidas"
            ui_exec_campo 'Falhas de remoção' "$falhas" 196
            ui_exec_campo 'Backup' 'Não criado por esta operação'
            ;;
        8)
            ui_exec_secao 'CONSULTA DO BACKUP DA PREPARAÇÃO'
            ui_exec_campo 'Ponto registrado' "${ponto:-Não identificado nesta consulta}" "$([ "$integridade" = 'Marcador de conclusão localizado' ] && printf 82 || printf 226)"
            ui_exec_campo 'Situação' "$integridade"
            ui_exec_campo 'Validação gráfica' "$verificacao"
            ui_exec_campo 'Nova cópia' 'Somente na preparação inicial'
            ui_exec_campo 'Recuperação' 'Menu 9 ou bash muda-amb.sh --restaurar (prompt root de recuperação)'
            ;;
        9)
            ui_exec_secao 'RESTAURAÇÃO OFFLINE'
            ui_exec_campo 'Ponto utilizado' "${ponto:-Não registrado nesta execução}"
            ui_exec_campo 'Integridade' "$integridade"
            ui_exec_campo 'Restauração' "$restauracao" "$([ "$restauracao" = Concluída ] && printf 82 || printf 226)"
            ui_exec_campo 'Verificação posterior' "$verificacao"
            if [ "$rc" -eq 0 ] && [ "$restauracao" = Concluída ]; then
                ui_exec_campo 'Próximo passo' 'Reinicie manualmente e confirme login, ambiente gráfico, Wi-Fi e rede.'
            else
                ui_exec_campo 'Próximo passo' 'Consulte os erros e alertas; não reinicie se a restauração foi interrompida.' 226
            fi
            ;;
    esac
}
ui_rel_opcoes_secao() {
    local disponiveis="$1" origem="$2" anterior="${3:-colunas}"
    if [ "$anterior" = mesclado ]; then
        ui_exec_divisoria secao
        ui_exec_span 'ABRIR RELATÓRIOS E NAVEGAÇÃO' titulo
        ui_exec_dimensionar 10
        ui_exec_divisoria abrir
    else
        ui_exec_secao 'ABRIR RELATÓRIOS E NAVEGAÇÃO' 10
    fi
    if [ "$disponiveis" = 1 ]; then
        ui_exec_campo '[1] TXT' 'Abrir relatório em texto'
        ui_exec_campo '[2] HTML' 'Abrir relatório no navegador web'
        ui_exec_campo '[3] CSV' 'Abrir relatório em planilha'
        ui_exec_campo '[4] JSON' 'Abrir relatório de dados'
        ui_exec_divisoria meio
    fi
    ui_exec_campo '[0]' 'Voltar ao menu principal'
    if [ "$origem" = catalogo ]; then
        ui_exec_campo '[X]' 'Voltar ao catálogo'
    elif [ "$origem" = execucao ]; then
        ui_exec_campo '[5]' 'Sair do programa'
    fi
    if [ "$disponiveis" = 1 ] && [ "${VALIDACAO_DISPONIVEL:-0}" = 1 ]; then
        ui_exec_divisoria meio; ui_exec_campo '[6]' 'Confirmar funcionamento do ambiente gráfico' 226
    fi
    if [ "$disponiveis" = 1 ] && [ "${REBOOT_DISPONIVEL:-0}" = 1 ]; then
        ui_exec_divisoria meio; ui_exec_campo '[6]' 'Confirmar reinicialização agora' 226
    fi
    ui_rodape_interno "$(ui_texto_escolha_formatos "$disponiveis")" fechar
}
ui_rel_menu_formatos() {
    local disponiveis="$1" origem="$2" rel_largura
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    rel_largura=$(ui_rel_largura); ui_exec_dimensionar 10
    printf '\n' >&3
    ui_rel_borda; ui_titulo_faixa 'ABRIR RELATÓRIOS'
    ui_rel_opcoes_secao "$disponiveis" "$origem"
}
ui_exec_rodape_relatorios() {
    local disponiveis="$1"
    ui_exec_divisoria fechar
    if [ "$disponiveis" = 1 ]; then
        ui_exec_span 'Relatórios disponíveis também na opção 11.' centro
    else
        ui_exec_span 'Relatórios indisponíveis — consulte o LOG individual, se gravado.' centro
    fi
    ui_rel_opcoes_secao "$disponiveis" execucao mesclado
}
ui_exec_resumo() {
    local pasta="$1" menu="$2" ambiente="$3" data="$4" rc="$5" resultado="$6"
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1 cor_resultado=196
    local total=0 ok=0 erros=0 avisos=0 distro_txt kernel pkg sessao dm backup fim registro linha tipo
    [ "$rc" -ne 0 ] || cor_resultado=82
    { IFS= read -r total; IFS= read -r ok; IFS= read -r erros; IFS= read -r avisos; IFS= read -r distro_txt; IFS= read -r kernel; IFS= read -r pkg; IFS= read -r sessao; IFS= read -r dm; IFS= read -r backup; IFS= read -r fim; } < <(rel_usuario cat "$pasta/resumo.info" 2>/dev/null)
    ui_exec_dimensionar 32
    ui_rel_borda; ui_titulo_faixa 'RESUMO E RELATÓRIOS DA EXECUÇÃO'
    ui_exec_secao 'RESULTADO DA EXECUÇÃO'
    ui_exec_campo 'Opção / Ação' "$menu — $ambiente"
    ui_exec_campo 'Início / Término' "$data / ${fim:-${fim_execucao:-Não registrado}}"
    ui_exec_campo 'Resultado' "$resultado" "$cor_resultado"
    if [ "$menu" != 8 ]; then
        ui_exec_campo 'Distribuição / Kernel' "${distro_txt:-Não detectada} / ${kernel:-Não identificado}"
        ui_exec_campo 'Gerenciador de pacotes' "${pkg:-Não detectado}"
    fi
    ui_exec_campo 'Registros / OK' "${total:-0} / ${ok:-0}" 82
    ui_exec_campo 'Erros' "${erros:-0}" 196
    ui_exec_campo 'Alertas' "${avisos:-0}" 226
    case "$menu" in
        7|8|9) ui_manutencao_dados "$menu" "$pasta/${pasta##*/}.log" "$rc";;
        14)
            ui_exec_secao 'LIMPEZA DE BACKUPS ANTERIORES'
            ui_exec_campo 'Ponto preservado' "${backup:-Não encontrado}"
            while IFS= read -r linha || [ -n "$linha" ]; do
                case "$linha" in
                    '[INFO] Backups anteriores elegíveis: '*) ui_exec_campo 'Backups elegíveis' "${linha#*: }";;
                    '[INFO] Backups anteriores excluídos: '*) ui_exec_campo 'Backups excluídos' "${linha#*: }";;
                    '[INFO] Espaço liberado na base: '*) ui_exec_campo 'Espaço liberado' "${linha#*: }" 82;;
                    '[INFO] Espaço livre antes: '*) ui_exec_campo 'Espaço livre antes' "${linha#*: }";;
                    '[INFO] Espaço livre depois: '*) ui_exec_campo 'Espaço livre depois' "${linha#*: }";;
                    '[INFO] Nenhum backup anterior elegível'*) ui_exec_campo 'Situação' 'Nenhum backup anterior para excluir';;
                esac
            done < <(rel_usuario cat "$pasta/${pasta##*/}.log" | limpar_ansi)
            ;;
        15)
            ui_exec_secao 'REINICIALIZAÇÃO DO SISTEMA'
            ui_exec_campo 'Situação' "$([ "$rc" -eq 0 ] && printf 'Preparada; aguarda confirmação' || printf 'Não autorizada ou falhou')" "$([ "$rc" -eq 0 ] && printf 226 || printf 196)"
            ui_exec_campo 'Próxima sessão / DM' "${sessao:-Não definida} / ${dm:-Não definido}"
            ui_exec_campo 'Último backup registrado' "${backup:-Não encontrado}"
            ui_exec_campo 'Ação' 'Abra os relatórios ou volte ao menu; reinicie somente com a opção 6 quando disponível.'
            ;;
        1|2|3|4|5|6)
            ui_exec_campo 'Sessão / DM registrados' "${sessao:-Não definida} / ${dm:-Não definido}"
            ;;
        *)
            ui_exec_campo 'Sessão / DM registrados' "${sessao:-Não definida} / ${dm:-Não definido}"
            ui_exec_campo 'Último backup' "${backup:-Não encontrado}"
            ;;
    esac
    if [ "${erros:-0}" -gt 0 ] || [ "${avisos:-0}" -gt 0 ]; then
        ui_exec_secao 'ERROS E ALERTAS DESTA EXECUÇÃO' 9
        registro="$pasta/${pasta##*/}.log"
        while IFS= read -r linha || [ -n "$linha" ]; do
            case "$linha" in '[ERRO'*|'E: '*) ui_exec_campo 'ERRO' "$linha" 196;; '[AVISO]'*|'W: '*) ui_exec_campo 'ALERTA' "$linha" 226;; esac
        done < <(rel_usuario cat "$registro" | limpar_ansi)
    fi
    ui_exec_secao 'RELATÓRIOS' 5
    ui_exec_campo 'Local' "$pasta"
    ui_exec_rodape_relatorios 1
}
rel_arquivo() {
    local pasta="$1" ext="$2" arquivo="$1/${1##*/}.$2"
    [ -f "$arquivo" ] || arquivo="$pasta/relatorio.$ext"
    printf '%s' "$arquivo"
}
ui_rel_escolher() {
    local pasta="$1" menu="$2" ambiente="$3" data="$4" rc="$5" origem="$6"
    local formato ext resultado mensagem rel_largura REBOOT_DISPONIVEL=0 VALIDACAO_DISPONIVEL=0 resposta rc_validacao fim registro
    if [ "$origem" = execucao ] && [ "$menu" = 15 ] && [ "$rc" -eq 0 ]; then REBOOT_DISPONIVEL=1; fi
    if [ "$origem" = execucao ] && [ "$menu" = 8 ] && [ "$rc" -eq 0 ]; then
        registro="$pasta/${pasta##*/}.log"
        if rel_usuario grep -Fxq '[INFO] Validação gráfica pendente.' "$registro" && ! rel_usuario grep -Fq '[OK] Ambiente confirmado.' "$registro"; then VALIDACAO_DISPONIVEL=1; fi
    fi
    rel_largura=$(ui_rel_largura)
    [ "$rc" -eq 0 ] && resultado='CONCLUÍDA' || resultado="FALHA ($rc)"
    if { [ "$menu" = 15 ] || { [ "$origem" = catalogo ] && { [ "$menu" = 11 ] || [ "$menu" = 14 ]; } && [ "$ambiente" = "Reboot do Sistema" ]; }; } && [ "$rc" -eq 0 ]; then resultado='PREPARADA — reboot não confirmado'; fi
    if [ "$origem" = execucao ]; then
        ui_exec_resumo "$pasta" "$menu" "$ambiente" "$data" "$rc" "$resultado"
    else
        ui_mensagem_painel "$(printf 'Execução selecionada: %s | %s | %s\n' "$ambiente" "$data" "$resultado")"
        ui_rel_menu_formatos 1 "$origem"
    fi
    local rodape_pronto=1
    while :; do
        ui_escolher 'Escolha o formato / 0 - Voltar ao menu:' formato "$rodape_pronto" || return 0
        rodape_pronto=0
        case "$formato" in
            1) ext=txt;; 2) ext=html;; 3) ext=csv;; 4) ext=json;;
            0) if [ "$origem" = catalogo ]; then return 10; fi; return 0;;
            x|X) return 0;;
            6) if [ "$REBOOT_DISPONIVEL" = 1 ]; then return 6; fi
               if [ "$VALIDACAO_DISPONIVEL" = 1 ]; then
                   ui_escolher 'Digite VALIDADO / ENTER - Cancelar / 0 - Voltar ao menu:' resposta 0 'Confirme somente se login, desktop, rede e Wi-Fi foram testados e funcionam.' || return 0
                   [ "$resposta" != 0 ] || return 0
                   if [ "$resposta" != VALIDADO ]; then ui_mensagem_painel "$(printf '[INFO] Validação cancelada; nenhuma alteração.\n')"; continue; fi
                   if ! autenticar_instalacao; then ui_mensagem_painel "$(printf '[AVISO] Autenticação não concluída; nenhuma alteração.\n')"; continue; fi
                   local PREP_SEM_PROMPT=1
                   consultar_backup_preparacao validar 2>&1 | rel_usuario tee -a "$LOG_FILE" "$registro" >/dev/null
                   local -a validacao_rc=("${PIPESTATUS[@]}")
                   rc_validacao=${validacao_rc[0]}; [ "${validacao_rc[1]}" = 0 ] || rc_validacao=1
                   [ "$rc_validacao" = 0 ] || printf '[ERRO] Validação retornou código %s.\n' "$rc_validacao" | rel_usuario tee -a "$LOG_FILE" "$registro" >/dev/null
                   fim=$(date '+%Y-%m-%d %H:%M:%S')
                   rel_usuario rm -f -- "$pasta/.completo" || return 1
                   if ! gerar_relatorios_execucao "$pasta" "$registro" "$menu" "$ambiente" "$data" "$fim" "$rc_validacao"; then
                       ui_manutencao_sem_relatorios "$menu" "$ambiente" "$data" "$fim" "$rc_validacao" "$registro"; return 0
                   fi
                   VALIDACAO_DISPONIVEL=0; rc=$rc_validacao
                   if [ "$rc_validacao" = 0 ]; then resultado='CONCLUÍDA'; else resultado="FALHA ($rc_validacao)"; fi
                   ui_exec_resumo "$pasta" "$menu" "$ambiente" "$data" "$rc_validacao" "$resultado"
                   rodape_pronto=1
                   continue
               fi
               ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')"; continue;;
            5) if [ "$origem" = execucao ]; then ui_encerrar_mensagem; exit 0; fi
               ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')"; continue;;
            *) ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')"; continue;;
        esac
        abrir_relatorio_log "$(rel_arquivo "$pasta" "$ext")" || true
    done
}

ui_manutencao_sem_relatorios() {
    local menu="$1" ambiente="$2" inicio="$3" fim="$4" rc="$5" registro="$6" escolha rel_largura resultado cor
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    rel_largura=$(ui_rel_largura); ui_exec_dimensionar 32
    if [ "$rc" -eq 0 ]; then resultado='CONCLUÍDA'; cor=82; else resultado="FALHA ($rc)"; cor=196; fi
    ui_rel_borda; ui_titulo_faixa 'RESUMO E RELATÓRIOS DA EXECUÇÃO'
    ui_exec_secao 'RESULTADO DA EXECUÇÃO'
    ui_exec_campo 'Opção / Ação' "$menu — $ambiente"
    ui_exec_campo 'Início / Término' "$inicio / $fim"
    ui_exec_campo 'Resultado da operação' "$resultado" "$cor"
    if [ "$menu" = 15 ]; then
        ui_exec_secao 'REINICIALIZAÇÃO DO SISTEMA'
        ui_exec_campo 'Situação' 'Reboot não solicitado: relatórios indisponíveis ou preparação falhou.' 226
    else ui_manutencao_dados "$menu" "$registro" "$rc"; fi
    ui_exec_secao 'RELATÓRIOS'
    ui_exec_campo 'Geração dos formatos' 'Incompleta ou indisponível' 226
    ui_exec_campo 'LOG individual' "${registro:-Não disponível}"
    ui_exec_rodape_relatorios 0
    local rodape_pronto=1
    while :; do
        ui_escolher 'Escolha / 0 - Voltar ao menu:' escolha "$rodape_pronto" || return 0
        rodape_pronto=0
        case "$escolha" in 0|x|X) return 0;; 5) ui_encerrar_mensagem; exit 0;; *) ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')";; esac
    done
}

ui_executar_ambiente_relatorio() {
    local menu="$1" ambiente="$2" titulo="$3" funcao="$4" pasta inicio fim rc
    local REL_EXEC_REGISTRO='' REL_EXEC_CAPTURA_OK=0 fim_execucao=''
    inicio=$(date '+%Y-%m-%d %H:%M:%S')
    if pasta=$(rel_usuario mktemp -d "$DIR_RELATORIOS/execucao-$(date +%Y%m%d-%H%M%S-%N)-op${menu}-XXXXXXXX"); then
        REL_EXEC_REGISTRO="$pasta/${pasta##*/}.log"
        if ! rel_usuario bash -c 'umask 077; : > "$1"' _ "$REL_EXEC_REGISTRO"; then REL_EXEC_REGISTRO=''; fi
    else
        ui_mensagem_painel "$(printf '[AVISO] Não foi possível preparar o diretório do relatório. O LOG geral será mantido.\n')"
    fi
    DISTRO_ID=''; DISTRO_VERSION=''; PKG_MGR=''
    if { [ "$menu" -ge 1 ] && [ "$menu" -le 10 ] || [ "$menu" = 14 ] || [ "$menu" = 15 ]; } && ! autenticar_instalacao; then
        if [ "$menu" = 8 ]; then ui_consulta_backup_capturar falha_autenticacao_instalacao; rc=$?
        else ui_executar_painel "$titulo" falha_autenticacao_instalacao; rc=$?; fi
    elif [ "$menu" = 8 ]; then
        ui_consulta_backup_capturar "$funcao"; rc=$?
    elif [ "$menu" = 15 ]; then
        ui_executar_painel "$titulo" preparar_reboot_relatorio; rc=$?
    else
        ui_executar_painel "$titulo" "$funcao"; rc=$?
    fi
    fim=$(date '+%Y-%m-%d %H:%M:%S'); fim_execucao=$fim
    if [ -n "$REL_EXEC_REGISTRO" ]; then
        if [ "$REL_EXEC_CAPTURA_OK" -eq 1 ] && gerar_relatorios_execucao "$pasta" "$REL_EXEC_REGISTRO" "$menu" "$ambiente" "$inicio" "$fim" "$rc"; then
            if [ "$menu" = 15 ] && [ "$rc" -eq 0 ]; then
                local escolha_reboot=0
                ui_rel_escolher "$pasta" "$menu" "$ambiente" "$inicio" "$rc" execucao || escolha_reboot=$?
                [ "$escolha_reboot" = 6 ] || return 0
                printf '[INFO] Reinicialização confirmada pelo usuário; solicitação ainda não executada.\n' | rel_usuario tee -a "$LOG_FILE" "$REL_EXEC_REGISTRO" >/dev/null || return 1
                rel_usuario rm -f -- "$pasta/.completo" || return 1
                fim=$(date '+%Y-%m-%d %H:%M:%S'); fim_execucao=$fim
                gerar_relatorios_execucao "$pasta" "$REL_EXEC_REGISTRO" "$menu" "$ambiente" "$inicio" "$fim" "$rc" || { ui_mensagem_painel "$(printf '[ERRO] Reboot cancelado: não foi possível atualizar os relatórios.\n')"; return 1; }
                ui_mensagem_painel "$(printf '[INFO] Relatórios gravados. Solicitando reinicialização.\n')"
                local retorno_reboot
                retorno_reboot=$(executar_reboot 2>&1); rc=$?
                if [ "$rc" -ne 0 ]; then
                    printf '%s\n[ERRO] Solicitação de reinicialização falhou (código %s).\n' "$retorno_reboot" "$rc" | rel_usuario tee -a "$LOG_FILE" "$REL_EXEC_REGISTRO" | ui_saida_avulsa_painel
                    rel_usuario rm -f -- "$pasta/.completo"
                    fim=$(date '+%Y-%m-%d %H:%M:%S'); fim_execucao=$fim
                    gerar_relatorios_execucao "$pasta" "$REL_EXEC_REGISTRO" "$menu" "$ambiente" "$inicio" "$fim" "$rc" || { ui_mensagem_painel "$(printf '[ERRO] Falha ao atualizar relatórios do reboot.\n')"; return "$rc"; }
                else
                    return 0
                fi
            fi
            ui_rel_escolher "$pasta" "$menu" "$ambiente" "$inicio" "$rc" execucao
            return "$rc"
        else
            ui_mensagem_painel "$(printf '[ERRO] Relatórios incompletos; não serão exibidos no catálogo. Registros: %s\n' "$pasta")"
        fi
    fi
    if [ "$menu" = 15 ] && [ "$rc" -eq 0 ]; then ui_mensagem_painel "$(printf '[ERRO] Reboot não solicitado: relatórios não gravados.\n')"; rc=1; fi
    case "$menu" in
        7|8|9|14|15) ui_manutencao_sem_relatorios "$menu" "$ambiente" "$inicio" "$fim" "$rc" "$REL_EXEC_REGISTRO";;
        *) ui_voltar_menus;;
    esac
    return "$rc"
}

abrir_relatorio_log() {
    local arquivo="$1" disp way xauth runtime dbus abridor pid navegador id_padrao candidato ext
    local -a ambiente_grafico=() candidatos=() comando=()
    [ -f "$arquivo" ] && [ ! -L "$arquivo" ] && rel_usuario test -r "$arquivo" || { ui_mensagem_painel "$(printf '[ERRO] Arquivo indisponível: %s\n' "$arquivo")"; return 1; }
    disp="${DISPLAY:-$SESSAO_DISPLAY}"; way="${WAYLAND_DISPLAY:-$SESSAO_WAYLAND}"
    xauth="${XAUTHORITY:-$SESSAO_XAUTHORITY}"; runtime="${XDG_RUNTIME_DIR:-$SESSAO_RUNTIME}"; dbus="${DBUS_SESSION_BUS_ADDRESS:-$SESSAO_DBUS}"
    if [ -z "$disp$way" ]; then ui_mensagem_painel "$(printf '[AVISO] Sem sessão gráfica. Arquivo: %s\n' "$arquivo")"; return 1; fi
    if [ "$USUARIO_REAL" = root ]; then ui_mensagem_painel "$(printf '[AVISO] Use uma sessão gráfica de usuário comum.\n')"; return 1; fi
    [ -z "$disp" ] || ambiente_grafico+=("DISPLAY=$disp")
    [ -z "$way" ] || ambiente_grafico+=("WAYLAND_DISPLAY=$way")
    [ -z "$xauth" ] || ambiente_grafico+=("XAUTHORITY=$xauth")
    [ -z "$runtime" ] || ambiente_grafico+=("XDG_RUNTIME_DIR=$runtime")
    [ -z "$dbus" ] || ambiente_grafico+=("DBUS_SESSION_BUS_ADDRESS=$dbus")
    ext=${arquivo##*.}
    if [ "$ext" = html ]; then
        id_padrao=$(rel_usuario env "${ambiente_grafico[@]}" xdg-settings get default-web-browser 2>/dev/null) || id_padrao=''
        case "$id_padrao" in
            *firefox*) candidatos+=(firefox firefox-esr);; *chromium*) candidatos+=(chromium chromium-browser);;
            *chrome*) candidatos+=(google-chrome google-chrome-stable);; *brave*) candidatos+=(brave-browser brave);;
            *vivaldi*) candidatos+=(vivaldi vivaldi-stable);; *edge*) candidatos+=(microsoft-edge microsoft-edge-stable);;
            *opera*) candidatos+=(opera);; *epiphany*) candidatos+=(epiphany);; *falkon*) candidatos+=(falkon);;
        esac
        candidatos+=(firefox firefox-esr chromium chromium-browser google-chrome google-chrome-stable brave-browser brave vivaldi vivaldi-stable microsoft-edge microsoft-edge-stable opera epiphany falkon konqueror midori librewolf floorp waterfox)
    elif [ "$ext" = csv ]; then
        candidatos=(localc gnumeric libreoffice xdg-open gio)
    else
        candidatos=(mousepad xed gedit pluma kate kwrite leafpad geany xdg-open gio)
    fi
    for abridor in "${candidatos[@]}"; do
        command -v "$abridor" >/dev/null 2>&1 || continue
        case "$abridor" in gio) comando=(gio open "$arquivo");; libreoffice) comando=(libreoffice --calc "$arquivo");; *) comando=("$abridor" "$arquivo");; esac
        ( exec 9<&- 3>&- 4>&-; rel_usuario env "${ambiente_grafico[@]}" "${comando[@]}" ) </dev/null >/dev/null 2>&1 &
        pid=$!; sleep 0.3
        if kill -0 "$pid" 2>/dev/null; then disown "$pid" 2>/dev/null || true
        elif ! wait "$pid"; then continue; fi
        return 0
    done
    ui_mensagem_painel "$(printf '[AVISO] Nenhum aplicativo adequado disponível para %s. Arquivo: %s\n' "$ext" "$arquivo")"; return 1
}

ui_catalogo_divisoria() {
    local tipo="$1" i esquerda meio direita
    case "$tipo" in
        abrir) esquerda='├'; meio='┬'; direita='┤';;
        fechar) esquerda='├'; meio='┴'; direita='┤';;
        *) esquerda='├'; meio='┼'; direita='┤';;
    esac
    ui_exec_margem_inicio; ui_cor 214; printf '%s' "$esquerda" >&3
    for ((i=0;i<5;i++)); do
        [ "$i" -eq 0 ] || printf '%s' "$meio" >&3
        printf '%s' "$(ui_exec_repetir '─' "$((cat_cols[i]+2))")" >&3
    done
    printf '%s' "$direita" >&3; ui_exec_margem_fim
}
ui_catalogo_linha() {
    local estilo="$1" i parte restante cor ui_parte ui_resto ui_padding
    shift
    local -a valores=("$@")
    while :; do
        restante=''
        ui_exec_margem_inicio
        for ((i=0;i<5;i++)); do
            ui_cor 214; printf '│' >&3; ui_reset_cor
            ui_dividir_texto "${valores[i]}" "${cat_cols[i]}"; parte=$ui_parte; valores[i]=$ui_resto
            if [ "$estilo" = titulo ]; then ui_fundo_inicio
            elif [ "$i" -eq 4 ]; then
                cor=39
                case "$parte" in CONCLUÍDA*) cor=82;; FALHA*) cor=196;; esac
                ui_exec_cor_valor "$cor"
            elif [ "$i" -le 1 ]; then ui_rotulo; else ui_exec_cor_valor 39; fi
            printf ' %s%*s ' "$parte" "$ui_padding" '' >&3; ui_reset_cor
            restante="$restante${valores[i]}"
        done
        ui_cor 214; printf '│' >&3; ui_exec_margem_fim
        [ -n "$restante" ] || break
    done
}

verificar_log_outra_aba() {
    local pasta ext escolha menu ambiente data rc i n linha valido rel_largura
    local -a pastas=() menus=() ambientes=() datas=() codigos=() resultados=()
    rel_largura=$(ui_rel_largura)
    pastas=(); menus=(); ambientes=(); datas=(); codigos=(); resultados=(); n=0
    local -a encontrados=()
    if [ -n "${DIR_RELATORIOS_LEGADO:-}" ] && [ "$DIR_RELATORIOS_LEGADO" != "$DIR_RELATORIOS" ]; then encontrados=("$DIR_RELATORIOS_LEGADO"/execucao-*); fi
    encontrados+=("$DIR_RELATORIOS"/execucao-*)
    for ((i=${#encontrados[@]}-1; i>=0; i--)); do
        pasta=${encontrados[i]}
        [ -d "$pasta" ] && [ ! -L "$pasta" ] && [ -f "$pasta/.completo" ] && [ ! -L "$pasta/.completo" ] && [ -f "$pasta/execucao.info" ] && [ ! -L "$pasta/execucao.info" ] || continue
        valido=1
        for ext in html json csv txt; do [ -s "$(rel_arquivo "$pasta" "$ext")" ] && [ ! -L "$(rel_arquivo "$pasta" "$ext")" ] || valido=0; done
        [ "$valido" -eq 1 ] && rel_usuario test -r "$pasta/execucao.info" || continue
        { IFS= read -r menu && IFS= read -r ambiente && IFS= read -r data && IFS= read -r rc; } < <(rel_usuario cat "$pasta/execucao.info") || continue
        case "$menu:$ambiente" in 1:LXQt|2:GNOME|3:KDE|4:Cinnamon|5:XFCE|6:MATE|7:*|8:*|9:*|10:*|11:*|12:*|14:*|15:*) ;; *) continue;; esac
        case "$rc" in ''|*[!0-9]*) continue;; esac
        [ "$rc" -eq 0 ] && linha='CONCLUÍDA' || linha="FALHA ($rc)"
        if { [ "$menu" = 15 ] || { { [ "$menu" = 11 ] || [ "$menu" = 14 ]; } && [ "$ambiente" = "Reboot do Sistema" ]; }; } && [ "$rc" -eq 0 ]; then linha='PREPARADA'; fi
        pastas[n]="$pasta"
        menus[n]="$menu"; ambientes[n]="$ambiente"; datas[n]="$data"; codigos[n]="$rc"; resultados[n]="$linha"
        n=$((n+1))
    done
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    local -a cat_cols=()
    ui_exec_dimensionar 32
    ui_rel_borda
    ui_rel_linha 'CATÁLOGO DE RELATÓRIOS — LOG-MUDA' titulo
    ui_exec_divisoria topo
    if [ "$n" -eq 0 ]; then
        ui_exec_span 'Execuções disponíveis: 0' centro
        ui_exec_divisoria simples
        ui_exec_span 'Nenhum relatório encontrado.' centro
        ui_exec_span 'Execute uma das opções 1 a 10, 14 ou 15 para gerar relatórios.' centro
        ui_exec_divisoria simples
        ui_exec_span '[0] Voltar ao menu principal' opcoes
    else
        ui_exec_span "Execuções disponíveis: $n | Mais recentes primeiro" centro
        if [ "$rel_largura" -ge 72 ]; then
            local cat_num=${#n}
            [ "$cat_num" -ge 2 ] || cat_num=2
            cat_cols=("$cat_num" 5 "$((rel_largura-20-cat_num-5-19-12))" 19 12)
            ui_catalogo_divisoria abrir
            ui_catalogo_linha titulo 'Nº' 'OPÇÃO' 'AÇÃO / AMBIENTE' 'DATA E HORA' 'RESULTADO'
            for ((i=0;i<n;i++)); do
                if [ "$rel_largura" -lt 72 ] && [ "$i" -gt 0 ]; then ui_catalogo_divisoria meio; fi
                ui_catalogo_linha normal "$((i+1))" "${menus[i]}" "${ambientes[i]}" "${datas[i]}" "${resultados[i]}"
            done
            ui_catalogo_divisoria fechar
        else
            ui_exec_divisoria simples
            ui_exec_span 'Nº | MENU | AÇÃO | DATA | RESULTADO' titulo
            for ((i=0;i<n;i++)); do
                ui_exec_span "$((i+1)) | ${menus[i]} | ${ambientes[i]} | ${datas[i]} | ${resultados[i]}"
            done
            ui_exec_divisoria simples
        fi
        ui_exec_span '[Nº] Selecionar execução | [0] Voltar ao menu principal' opcoes

    fi
    local rodape_pronto=1 texto_escolha='Escolha a execução / 0 - Voltar ao menu:'
    [ "$n" -ne 0 ] || texto_escolha='Escolha / 0 - Voltar ao menu:'
    ui_rodape_interno "$texto_escolha" simples
    while :; do
        ui_escolher "$texto_escolha" escolha "$rodape_pronto" || return 0
        rodape_pronto=0
        case "$escolha" in 0|x|X) return 0;; ''|*[!0-9]*|0*) ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')"; continue;; esac
        [ "${#escolha}" -le 9 ] && [ "$escolha" -le "$n" ] || { ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')"; continue; }
        i=$((escolha-1))
        local retorno_formato=0
        ui_rel_escolher "${pastas[i]}" "${menus[i]}" "${ambientes[i]}" "${datas[i]}" "${codigos[i]}" catalogo || retorno_formato=$?
        [ "$retorno_formato" -ne 10 ] || return 0
    done
}

ui_voltar_menus() {
    local escolha="" rel_largura
    local exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1
    rel_largura=$(ui_rel_largura)
    ui_exec_dimensionar 32
    ui_rel_borda
    ui_titulo_faixa 'RESUMO DA EXECUÇÃO'
    ui_resumo_conteudo
    ui_exec_divisoria fechar
    ui_exec_span '[0] Voltar ao menu principal' opcoes
    ui_exec_span '[5] Sair do programa' opcoes
    ui_rodape_interno 'Escolha / 0 - Voltar ao menu:' simples
    local rodape_pronto=1
    while :; do
        ui_escolher 'Escolha / 0 - Voltar ao menu:' escolha "$rodape_pronto" || return 0
        rodape_pronto=0
        case "$escolha" in
            5) ui_encerrar_mensagem; exit 0;;
            0|1|x|X) return 0;;
            *) ui_mensagem_painel "$(printf '[AVISO] Opção inválida.\n')";;
        esac
    done
}

ui_fundo_inicio() {
    if [ "$UI_COLOR_MODE" -eq 1 ]; then
        if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[1;48;5;226m\033[30m' >&3
        else printf '\033[1;43m\033[30m' >&3; fi
    fi
}
ui_fundo_fim() { if [ "$UI_COLOR_MODE" -eq 1 ]; then printf '\033[0m' >&3; fi; }
ui_guia_login_conteudo() {
    cat <<'MUDA_GUIA_LOGIN'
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
MUDA_GUIA_LOGIN
}
ui_guia_login_linhas() {
    local texto estilo parte resto limite=$((rel_largura-8))
    local ui_parte ui_resto ui_padding prefixo recuo anterior='' primeira largura
    guia_textos=(); guia_estilos=()
    while IFS= read -r texto || [ -n "$texto" ]; do
        case "$texto" in
            '') continue;;
            '# '*)
                if [ -n "$anterior" ]; then
                    guia_textos+=(''); guia_estilos+=(divisoria)
                fi
                texto=${texto:2}; estilo=titulo; prefixo=''; recuo=''
                ;;
            '! '*)
                texto=${texto:2}; estilo=valor; prefixo='  '; recuo='  '
                ;;
            '> PASSO '*)
                texto=${texto:2}; estilo=rotulo; prefixo='  '; recuo='            '
                ;;
            '> '*)
                texto=${texto:2}; estilo=rotulo; prefixo='  '; recuo='  '
                ;;
            *) estilo=normal; prefixo='  '; recuo='  ';;
        esac
        if [ "$estilo" != titulo ] && { [ "$anterior" = titulo ] || [ "$anterior" != "$estilo" ]; }; then
            guia_textos+=(''); guia_estilos+=(normal)
        fi
        primeira=1
        while :; do
            largura=$((limite-${#prefixo})); [ "$largura" -ge 1 ] || largura=1
            ui_dividir_texto "$texto" "$largura"
            parte=$ui_parte; resto=$ui_resto
            if [ -n "$resto" ] && [ "${resto:0:1}" != ' ' ] && [[ "$parte" == *' '* ]]; then
                parte=${parte% *}; resto=${texto:${#parte}}
            fi
            guia_textos+=("$prefixo$parte")
            if [ "$primeira" = 1 ] || [ "$estilo" = titulo ]; then guia_estilos+=("$estilo"); else guia_estilos+=(normal); fi
            [ -n "$resto" ] || break
            texto=${resto# }; prefixo=$recuo; primeira=0
            [ "${#prefixo}" -lt "$limite" ] || prefixo=''
        done
        anterior=$estilo
    done < <(ui_guia_login_conteudo)
}
ui_guia_login_render_linha() {
    if [ "$2" = divisoria ]; then
        ui_exec_divisoria simples
    elif [ "$2" = valor ]; then
        ui_exec_span "$1" valor 226
    else
        ui_exec_span "$1" "$2"
    fi
}
ui_guia_login() {
    local rel_largura exec_col_rotulo=0 exec_col_valor=0
    local medida linhas colunas largura_anterior=0 pos=0 total capacidade maximo i tecla seq sufixo
    local cabecalho rodape n_cab n_rod fim_texto escolha
    local -a guia_textos guia_estilos
    local LC_ALL="${UI_UTF8_LOCALE:-${LC_ALL:-${LANG:-C}}}"
    if ! medida=$(ui_terminal_geometria) || [ ! -t 0 ] || [ "${TERM:-dumb}" = dumb ]; then
        rel_largura=$(ui_rel_largura); ui_guia_login_linhas
        ui_rel_borda; ui_exec_divisoria topo; ui_exec_span 'COMO ENTRAR NO NOVO AMBIENTE' titulo; ui_exec_divisoria simples
        for ((i=0;i<${#guia_textos[@]};i++)); do ui_guia_login_render_linha "${guia_textos[i]}" "${guia_estilos[i]}"; done
        ui_exec_divisoria simples; ui_exec_span '[0] Voltar ao menu principal' opcoes
        ui_rodape_interno 'Escolha / 0 - Voltar ao menu:' simples
        ui_escolher 'Escolha / 0 - Voltar ao menu:' escolha 1 || true
        return 0
    fi
    while :; do
        medida=$(ui_terminal_geometria) || return 0
        read -r linhas colunas <<< "$medida"
        ui_ajustar_largura_reducao
        rel_largura=$(ui_rel_largura)
        if [ "$rel_largura" != "$largura_anterior" ]; then
            ui_guia_login_linhas; largura_anterior=$rel_largura
        fi
        total=${#guia_textos[@]}
        cabecalho=$(exec 3>&1; ui_rel_borda; ui_exec_divisoria topo; ui_exec_span 'COMO ENTRAR NO NOVO AMBIENTE' titulo; ui_exec_divisoria simples)
        rodape=$(exec 3>&1; ui_exec_divisoria simples; ui_exec_span '↑/↓ Rolar | PgUp/PgDn | Home/End' centro; ui_exec_span '[0] Voltar ao menu principal' opcoes; ui_exec_divisoria base; ui_rel_borda)
        n_cab=$(printf '%s\n' "$cabecalho" | wc -l); n_rod=$(printf '%s\n' "$rodape" | wc -l)
        capacidade=$((linhas-n_cab-n_rod-4)); [ "$capacidade" -ge 1 ] || capacidade=1
        maximo=$((total-capacidade)); [ "$maximo" -ge 0 ] || maximo=0
        [ "$pos" -le "$maximo" ] || pos=$maximo
        [ "$pos" -ge 0 ] || pos=0
        ui_topo_tela
        printf '%s\n' "$cabecalho" >&3
        for ((i=pos;i<pos+capacidade;i++)); do
            if [ "$i" -lt "$total" ]; then ui_guia_login_render_linha "${guia_textos[i]}" "${guia_estilos[i]}"; else ui_exec_span ''; fi
        done
        fim_texto=$((pos+capacidade)); [ "$fim_texto" -le "$total" ] || fim_texto=$total
        ui_exec_divisoria simples; ui_exec_span "Linhas $((pos+1))-$fim_texto/$total" centro
        printf '%s\n' "$rodape" >&3
        IFS= read -r -s -n 1 tecla || return 0
        case "$tecla" in
            0|q|Q|x|X) return 0;;
            '') [ "$pos" -ne "$maximo" ] || return 0; pos=$((pos+capacidade));;
            $'\033')
                IFS= read -r -s -n 1 -t 1 seq || continue
                case "$seq" in '['|'O') ;; *) continue;; esac
                IFS= read -r -s -n 1 -t 1 sufixo || continue
                case "$sufixo" in
                    A) pos=$((pos-1));; B) pos=$((pos+1));; H) pos=0;; F) pos=$maximo;;
                    1|4|5|6|7|8)
                        IFS= read -r -s -n 1 -t 1 seq || continue
                        [ "$seq" = '~' ] || continue
                        case "$sufixo" in 1|7) pos=0;; 4|8) pos=$maximo;; 5) pos=$((pos-capacidade));; 6) pos=$((pos+capacidade));; esac;;
                esac;;
        esac
    done
}

ui_menu_situacao() {
    local alvo="$1" arquivo nome atual registrado=0
    atual=$(printf '%s' "${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-}}" | tr '[:upper:]' '[:lower:]')
    for arquivo in /usr/share/xsessions/*.desktop /usr/share/wayland-sessions/*.desktop; do
        [ -r "$arquivo" ] || continue
        nome=${arquivo##*/}; nome=${nome%.desktop}
        case "$alvo:$nome" in
            lxqt:lxqt*|gnome:gnome*|gnome:ubuntu|gnome:ubuntu-*|kde:plasma*|cinnamon:cinnamon*|xfce:xfce*|xfce:xubuntu*|mate:mate*) registrado=1; break;;
        esac
    done
    case "$alvo:$atual" in
        lxqt:*lxqt*|gnome:*gnome*|gnome:ubuntu*|kde:*kde*|kde:*plasma*|cinnamon:*cinnamon*|xfce:*xfce*|xfce:*xubuntu*|mate:*mate*) printf '%s' 'EM USO'; return;;
    esac
    if [ "$registrado" -eq 1 ]; then printf '%s' 'Sessão registrada'; else printf '%s' 'Sem sessão registrada'; fi
}
ui_menu_grupo() {
    ui_titulo_bloco_simples "$1"
    ui_topo_tabela
    ui_linha_tabela 'Nº' 'OPÇÃO' "$2" ''
    ui_separador_tabela
}
ui_menu_texto_destaque() {
    if [ "$UI_COLOR_MODE" -eq 1 ]; then
        if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[1;38;5;231;48;5;235m' >&3
        else printf '\033[1;37;40m' >&3; fi
    fi
}
ui_menu_texto_colorido() {
    local texto="$1" inicio nome resto cor basica fundo
    ui_menu_texto_destaque
    if [ "$UI_COLOR_MODE" -eq 1 ] && [[ "$texto" =~ ^([[:space:]0-9]*Trocar\ para\ )(LXQt|GNOME|KDE\ Plasma|Cinnamon|XFCE|MATE)(.*)$ ]]; then
        inicio=${BASH_REMATCH[1]}; nome=${BASH_REMATCH[2]}; resto=${BASH_REMATCH[3]}
        case "$nome" in
            LXQt) cor=51; basica=36; fundo=23;;
            GNOME) cor=213; basica=35; fundo=53;;
            'KDE Plasma') cor=81; basica=36; fundo=24;;
            Cinnamon) cor=215; basica=33; fundo=52;;
            XFCE) cor=120; basica=32; fundo=22;;
            MATE) cor=231; basica=37; fundo=240;;
        esac
        printf '%s' "$inicio" >&3
        if [ "$UI_COLOR_256" -eq 1 ]; then printf '\033[1;38;5;%s;48;5;%sm' "$cor" "$fundo" >&3
        else printf '\033[1;30;%sm' "$((basica+10))" >&3; fi
        printf '%s' "$nome" >&3
        ui_menu_texto_destaque; printf '%s' "$resto" >&3
    else
        printf '%s' "$texto" >&3
    fi
    ui_reset_cor
}
ui_menu() {
    local rel_largura largura_e largura_d i j n parte_e parte_d texto_e texto_d
    local ui_parte ui_resto ui_padding pad_e pad_d prefixo_e prefixo_d
    local -a nomes acoes
    local LC_ALL="${UI_UTF8_LOCALE:-${LC_ALL:-${LANG:-C}}}"
    rel_largura=$(ui_rel_largura)
    nomes[1]="Trocar para LXQt"; acoes[1]="$(ui_menu_situacao lxqt)"
    nomes[2]="Trocar para GNOME"; acoes[2]="$(ui_menu_situacao gnome)"
    nomes[3]="Trocar para KDE Plasma"; acoes[3]="$(ui_menu_situacao kde)"
    nomes[4]="Trocar para Cinnamon"; acoes[4]="$(ui_menu_situacao cinnamon)"
    nomes[5]="Trocar para XFCE"; acoes[5]="$(ui_menu_situacao xfce)"
    nomes[6]="Trocar para MATE"; acoes[6]="$(ui_menu_situacao mate)"
    nomes[7]="Arrumar duplicatas no menu de LOGIN"; acoes[7]=""
    nomes[8]="Consultar backup da PREPARAÇÃO"; acoes[8]=""
    nomes[9]="Rollback usando o BKP da preparação"; acoes[9]=""
    nomes[10]="Varredura do sistema pré- execução"; acoes[10]=""
    nomes[11]="Abrir relatórios das TROCAS"; acoes[11]=""
    nomes[12]="Documentação do programa"; acoes[12]=""
    nomes[13]="Verificar LOG da preparação"; acoes[13]=""
    nomes[14]="Deletar backup anterior"; acoes[14]=""
    nomes[15]="Reboot do Sistema"; acoes[15]=""
    nomes[16]="COMO ENTRAR NO NOVO AMBIENTE"; acoes[16]=""
    for ((i=1;i<=6;i++)); do
        case "${acoes[i]}" in
            'Sessão registrada') acoes[i]='[Registrada]';;
            'Sem sessão registrada') acoes[i]='[Sem sessão]';;
            'EM USO') acoes[i]='[EM USO]';;
        esac
    done
    ui_titulo_bloco_simples "MENU - GERENCIADOR SÊNIOR DE AMBIENTES - LINUX"
    if [ "$rel_largura" -lt 91 ]; then
        for ((i=1;i<=16;i++)); do
            texto_e=$(printf '%2d %s' "$i" "${nomes[i]}")
            if [ -n "${acoes[i]}" ]; then texto_e="$texto_e  ${acoes[i]}"; fi
            ui_rel_linha "$texto_e" menu_destaque
        done
        ui_linha_cheia; return
    fi
    largura_e=$(((rel_largura-9)/2)); largura_d=$((rel_largura-9-largura_e))
    ui_exec_margem_inicio; ui_cor 214
    printf '┌%s┐ ┌%s┐' "$(ui_exec_repetir '─' "$largura_e")" "$(ui_exec_repetir '─' "$largura_d")" >&3
    ui_exec_margem_fim
    for ((i=1;i<=8;i++)); do
        j=$((i+8))
        texto_e="${nomes[i]}"; texto_d="${nomes[j]}"
        if [ -n "${acoes[i]}" ]; then
            n=$((largura_e-5-$(ui_medir_texto "$texto_e")-$(ui_medir_texto "${acoes[i]}")))
            [ "$n" -ge 1 ] || n=1
            texto_e="$texto_e$(printf '%*s' "$n" '')${acoes[i]}"
        fi
        prefixo_e=$(printf '%2d' "$i"); prefixo_d=$(printf '%2d' "$j")
        while :; do
            ui_dividir_texto "$texto_e" "$((largura_e-5))"
            parte_e=$ui_parte; texto_e=$ui_resto; pad_e=$ui_padding
            ui_dividir_texto "$texto_d" "$((largura_d-5))"
            parte_d=$ui_parte; texto_d=$ui_resto; pad_d=$ui_padding
            ui_exec_margem_inicio; ui_cor 214; printf '│ ' >&3; ui_reset_cor
            if [ "$prefixo_e" != '  ' ]; then ui_fundo_inicio; fi
            printf '%s' "$prefixo_e" >&3; ui_reset_cor; printf ' ' >&3
            ui_menu_texto_colorido "$parte_e"
            printf '%*s ' "$pad_e" '' >&3
            ui_cor 214; printf '│ │ ' >&3; ui_reset_cor
            if [ "$prefixo_d" != '  ' ]; then ui_fundo_inicio; fi
            printf '%s' "$prefixo_d" >&3; ui_reset_cor; printf ' ' >&3
            ui_menu_texto_colorido "$parte_d"
            printf '%*s ' "$pad_d" '' >&3
            ui_cor 214; printf '│' >&3; ui_exec_margem_fim
            prefixo_e='  '; prefixo_d='  '
            [ -n "$texto_e$texto_d" ] || break
        done
    done
    ui_exec_margem_inicio; ui_cor 214
    printf '└%s┘ └%s┘' "$(ui_exec_repetir '─' "$largura_e")" "$(ui_exec_repetir '─' "$largura_d")" >&3
    ui_exec_margem_fim
    ui_linha_cheia
}

detectar_cores_interface
detectar_gerenciador() {
    local f id='' like='' version='' probe='' expected=''
    DISTRO_ID=''; DISTRO_VERSION=''; PKG_MGR=''
    for f in /etc/os-release /usr/lib/os-release; do
        [ -r "$f" ] || continue
        prep_comando grep -E "^(ID|VERSION_ID|ID_LIKE)=" "$f"
        echo "[DETECÇÃO] $f: $(grep -E '^(ID|VERSION_ID|ID_LIKE)=' "$f" | tr '\n' ' ')"
        if [ -z "$id" ]; then
            id=$(sed -n 's/^ID=//p' "$f" | tr -d '\"' | head -1)
            like=$(sed -n 's/^ID_LIKE=//p' "$f" | tr -d '\"' | head -1)
            version=$(sed -n 's/^VERSION_ID=//p' "$f" | tr -d '\"' | head -1)
        fi
    done
    if command -v lsb_release >/dev/null; then
        prep_comando lsb_release -si
        probe=$(lsb_release -si 2>/dev/null | tr '[:upper:]' '[:lower:]'); echo "[DETECÇÃO] lsb_release: $probe $(lsb_release -sr 2>/dev/null)"
        [ -n "$id" ] || id=$probe
        [ -n "$version" ] || version=$(lsb_release -sr 2>/dev/null)
    fi
    if command -v hostnamectl >/dev/null; then prep_comando hostnamectl; hostnamectl 2>/dev/null | grep -E 'Operating System:|Kernel:|Architecture:' || true; fi
    prep_comando uname -a
    uname -a || return 1
    [ ! -r /proc/version ] || cat /proc/version
    for f in /etc/debian_version /etc/fedora-release /etc/redhat-release /etc/arch-release /etc/slackware-version; do
        [ -r "$f" ] || continue; echo "[DETECÇÃO] $f: $(head -1 "$f")"
        if [ -z "$id" ]; then case "$f" in */debian_version) id=debian;; */fedora-release) id=fedora;; */redhat-release) id=rhel;; */arch-release) id=arch;; */slackware-version) id=slackware;; esac; fi
    done
    case " $id $like " in
        *' opensuse '*|*' opensuse-leap '*|*' opensuse-tumbleweed '*|*' suse '*|*' sles '*) expected=zypper;;
        *' alpine '*) expected=apk;;
        *' void '*) expected=xbps;;
        *' ubuntu '*|*' debian '*) expected=apt;;
        *' arch '*|*' manjaro '*) expected=pacman;;
        *' fedora '*|*' rhel '*|*' centos '*) expected=rpm;;
        *' slackware '*) expected=slackware;;
        *) echo '[ERRO] Família não reconhecida.'; return 1;;
    esac
    case "$expected" in
        apt) command -v apt-get >/dev/null && command -v dpkg-query >/dev/null && [ -f /var/lib/dpkg/status ] || return 1; PKG_MGR=apt;;
        rpm) command -v rpm >/dev/null || { echo '[ERRO] RPM ausente.'; return 1; }; if command -v dnf5 >/dev/null; then PKG_MGR=dnf5; elif command -v dnf >/dev/null; then PKG_MGR=dnf; elif command -v yum >/dev/null; then PKG_MGR=yum; else echo '[ERRO] DNF ou YUM necessário (RPM isolado não resolve dependências).'; return 1; fi;;
        pacman) command -v pacman >/dev/null && pacman -Q pacman >/dev/null 2>&1 || return 1; PKG_MGR=pacman;;
        zypper) command -v zypper >/dev/null && command -v rpm >/dev/null || return 1; PKG_MGR=zypper;;
        apk) command -v apk >/dev/null || return 1; PKG_MGR=apk;;
        xbps) command -v xbps-install >/dev/null && command -v xbps-query >/dev/null || return 1; PKG_MGR=xbps;;
        slackware) command -v slackpkg >/dev/null && { [ -d /var/log/packages ] || [ -d /var/lib/pkgtools/packages ]; } || return 1; PKG_MGR=slackware;;
    esac
    DISTRO_ID=$id; DISTRO_VERSION=${version:-desconhecida}; echo "[OK] $DISTRO_ID $DISTRO_VERSION / $PKG_MGR"
}
pacote_instalado() {
    case "$PKG_MGR" in
        apt) LC_ALL=C dpkg-query -W -f='${Status}\n' "$1" 2>/dev/null | grep -Eq '^(install|hold) ok installed$';;
        dnf|dnf5|yum|zypper|rpm) rpm -q -- "$1" >/dev/null 2>&1;;
        pacman) pacman -Q -- "$1" >/dev/null 2>&1;;
        apk) apk info -e "$1" >/dev/null 2>&1;;
        xbps) xbps-query -p pkgver "$1" >/dev/null 2>&1;;
        slackware) local f; for f in /var/log/packages/"$1"-* /var/lib/pkgtools/packages/"$1"-*; do [ -f "$f" ] || continue; [ "$(basename "$f" | sed -E 's/-[^-]+-[^-]+-[^-]+$//')" = "$1" ] && return 0; done; return 1;;
        *) return 1;;
    esac
}
repositorio_tem() {
    local resposta
    case "$PKG_MGR" in
        apt) LC_ALL=C apt-cache policy "$1" | awk '$1=="Candidate:" && $2!="(none)" && $2!="" {ok=1} END{exit !ok}';;
        dnf5) LC_ALL=C dnf5 -q list --available "$1" >/dev/null 2>&1;;
        dnf|yum) LC_ALL=C "$PKG_MGR" -q list available "$1" >/dev/null 2>&1;;
        zypper) resposta=$(LC_ALL=C zypper --non-interactive --no-refresh --xmlout search --match-exact --type package "$1" 2>/dev/null) || return 1; printf '%s\n' "$resposta" | grep -Fq "name=\"$1\"";;
        pacman) pacman -Si -- "$1" >/dev/null 2>&1;;
        apk) resposta=$(apk search -x -q "$1" 2>/dev/null) || return 1; printf '%s\n' "$resposta" | grep -Fxq "$1";;
        xbps) xbps-query -R -p pkgver "$1" >/dev/null 2>&1;;
        slackware) [ -r /var/lib/slackpkg/pkglist ] && awk -v p="$1" '$2==p {ok=1} END {exit !ok}' /var/lib/slackpkg/pkglist;;
        *) return 1;;
    esac
}
atualizar_indices_apt() {
    local prazo=$((SECONDS + 600)) saida rc
    while :; do
        prep_comando apt-get -o DPkg::Lock::Timeout=600 update
        if saida=$(rodar_root env LC_ALL=C apt-get -o DPkg::Lock::Timeout=600 update 2>&1); then
            printf '%s\n' "$saida"; return 0
        else rc=$?; fi
        if ! printf '%s\n' "$saida" | grep -Eq 'Could not get lock |Unable to lock directory |Unable to acquire the dpkg frontend lock'; then
            printf '%s\n' "$saida"; return "$rc"
        fi
        if [ "$SECONDS" -ge "$prazo" ]; then printf '%s\n' "$saida"; echo '[ERRO] Tempo de espera APT excedido.'; return "$rc"; fi
        echo '[INFO] Índices APT ocupados por outra atualização. Aguardando liberação.'
        sleep 3
    done
}
atualizar_indices() {
    case "$PKG_MGR" in
        apt) atualizar_indices_apt;;
        dnf|dnf5|yum) rodar_root "$PKG_MGR" makecache;;
        zypper) rodar_root zypper --non-interactive refresh;;
        apk) rodar_root apk update;;
        xbps) rodar_root xbps-install -S;;
        pacman) echo '[AVISO] Arch: índices locais preservados para evitar atualização parcial. Se estiverem desatualizados, atualize o sistema com pacman -Syu antes de repetir.'; return 1;;
        slackware) rodar_root slackpkg -batch=on update;;
        *) echo '[ERRO] Gerenciador sem resolvedor de dependências disponível.'; return 1;;
    esac
}
resolver() {
    local requisito p escolhido falhas=0 existente
    local -a candidatos
    PENDENTES=()
    for requisito in "$@"; do
        IFS='|' read -r -a candidatos <<< "$requisito"; escolhido=''
        for p in "${candidatos[@]}"; do
            if pacote_instalado "$p"; then escolhido=$p; echo "[OK] Preservado: $p"; break; fi
        done
        [ -z "$escolhido" ] || continue
        for p in "${candidatos[@]}"; do
            if repositorio_tem "$p"; then escolhido=$p; break; fi
        done
        if [ -z "$escolhido" ]; then echo "[AVISO] Indisponível no catálogo: $requisito"; falhas=$((falhas+1)); continue; fi
        existente=0
        for p in "${PENDENTES[@]}"; do [ "$p" != "$escolhido" ] || existente=1; done
        [ "$existente" -ne 0 ] || PENDENTES+=("$escolhido")
        echo "[INFO] Pacote confirmado no repositório: $escolhido"
    done
    [ "$falhas" -eq 0 ]
}
instalar_requisitos() {
    local p
    if ! resolver "$@"; then
        atualizar_indices || return 1
        resolver "$@" || { echo '[ERRO] Dependências obrigatórias indisponíveis nos repositórios configurados. Nenhuma instalação parcial iniciada.'; return 1; }
    fi
    [ "${#PENDENTES[@]}" -gt 0 ] || { echo '[OK] Dependências já presentes.'; return 0; }
    case "$PKG_MGR" in
        apt) instalar_apt_protegido "${PENDENTES[@]}" || return 1;;
        dnf|dnf5|yum) rodar_root "$PKG_MGR" install -y "${PENDENTES[@]}" || return 1;;
        zypper) rodar_root zypper --non-interactive install "${PENDENTES[@]}" || return 1;;
        pacman) rodar_root pacman -S --needed --noconfirm "${PENDENTES[@]}" || return 1;;
        apk) rodar_root apk add "${PENDENTES[@]}" || return 1;;
        xbps) rodar_root xbps-install -y "${PENDENTES[@]}" || return 1;;
        slackware) rodar_root slackpkg -batch=on -default_answer=y install "${PENDENTES[@]}" || return 1;;
        *) return 1;;
    esac
    for p in "${PENDENTES[@]}"; do pacote_instalado "$p" || { echo "[ERRO] Instalação não confirmada: $p"; return 1; }; echo "[OK] Instalado: $p"; done
}
instalar_apt_protegido() {
    [ "$#" -gt 0 ] || return 0
    local recomenda="${APT_RECOMENDA:-true}"
    case "$recomenda" in true|false) ;; *) return 1;; esac
    if [ "$#" -eq 1 ] && [ "$1" = --recuperar-pendencias ]; then
        prep_comando dpkg --audit
    else prep_comando apt-get -y --no-remove -o "APT::Install-Recommends=$recomenda" install "$@"; fi
    rodar_root /bin/bash -c '
        set -e
        export LC_ALL=C DEBIAN_FRONTEND=noninteractive
        rastrear=$1; recomenda=$2; shift 2
        case "$recomenda" in true|false) ;; *) exit 1;; esac
        reparar=0
        if [ "$#" -eq 1 ] && [ "$1" = --recuperar-pendencias ]; then reparar=1; fi
        if [ "$reparar" = 0 ]; then
            apt-get -o DPkg::Lock::Timeout=600 check || exit 1
            audit=$(dpkg --audit) || exit 1
            [ -z "$audit" ] || { printf "[ERRO] dpkg tem configuração pendente:\n%s\n" "$audit"; exit 1; }
            apt-get -s --no-remove -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "$@" || exit 1
        fi
        p=/usr/sbin/policy-rc.d; criado=0; identidade=""
        limpar() { if [ "$criado" = 1 ] && [ ! -L "$p" ] && [ "$(stat -c %d:%i "$p" 2>/dev/null)" = "$identidade" ]; then rm -f -- "$p"; fi; }
        trap limpar EXIT
        trap "exit 130" INT
        trap "exit 143" TERM
        if [ ! -e "$p" ] && [ ! -L "$p" ]; then
            (umask 022; set -C; printf "#!/bin/sh\n# MUDA-AMB: proteção temporária\nkill -0 %s 2>/dev/null || exit 0\ncase \"\$1\" in lightdm|lightdm.service|gdm|gdm.service|gdm3|gdm3.service|sddm|sddm.service|lxdm|lxdm.service|xdm|xdm.service|display-manager|display-manager.service) exit 101;; esac\nexit 0\n" "$$" > "$p") || exit 1
            identidade=$(stat -c %d:%i "$p"); criado=1; chmod 755 "$p"
            echo "[INFO] Hooks de serviço dos gerenciadores de login protegidos durante APT."
        else
            echo "[INFO] Política policy-rc.d existente preservada."
        fi
        if [ "$reparar" = 1 ]; then
            audit=$(dpkg --audit) || exit 1
            if [ -n "$audit" ]; then
                printf "[INFO] Pendências do DPKG:\n%s\n" "$audit"
                echo "[INFO] Concluindo configurações pendentes: dpkg --configure -a"
                dpkg --configure -a || echo "[AVISO] Configuração ainda pendente; consultando resolvedor APT."
            fi
            audit=$(dpkg --audit) || exit 1
            if ! apt-get -o DPkg::Lock::Timeout=600 check || [ -n "$audit" ]; then
                echo "[INFO] Simulando reparo de dependências sem remover pacotes."
                apt-get -s --no-remove -o APT::Get::AutomaticRemove=false --fix-broken install || exit 1
                apt-get -o DPkg::Lock::Timeout=600 -y --no-remove -o APT::Get::AutomaticRemove=false --fix-broken install || exit 1
            fi
            apt-get -o DPkg::Lock::Timeout=600 check || exit 1
            audit=$(dpkg --audit) || exit 1
            [ -z "$audit" ] || { printf "[ERRO] DPKG permanece incompleto:\n%s\n" "$audit"; exit 1; }
            echo "[OK] DPKG/APT consistente; nenhuma remoção autorizada."
            exit 0
        fi
        if [ "$rastrear" = 1 ]; then
            printf "[COMANDO] apt-get -o DPkg::Lock::Timeout=600 -y --no-remove -o APT::Install-Recommends=%s install" "$recomenda" >&2
            printf " %s" "$@" >&2; printf "\n" >&2
        fi
        apt-get -o DPkg::Lock::Timeout=600 -y --no-remove -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "$@"
        apt-get -o DPkg::Lock::Timeout=600 check
        audit=$(dpkg --audit); [ -z "$audit" ] || { printf "[ERRO] dpkg incompleto:\n%s\n" "$audit"; exit 1; }
    ' muda-apt "${PREP_RASTREAR:-0}" "$recomenda" "$@"
}
configurar_display_manager_limpo() {
    local alvo_sessao="$1" greeter=''
    local f
    for f in /usr/share/xgreeters/lightdm-gtk-greeter.desktop /usr/share/xgreeters/lightdm-gtk.desktop; do
        [ ! -r "$f" ] || { greeter=${f##*/}; greeter=${greeter%.desktop}; break; }
    done
    [ -n "$greeter" ] || { echo '[ERRO] Greeter LightDM não encontrado.'; return 1; }
    case "$alvo_sessao" in ''|*[!a-zA-Z0-9_-]*) return 1;; esac
    echo "[CONFIGURAÇÃO] Preparando LightDM: $alvo_sessao / $greeter (sem reiniciar serviço)"
    rodar_root /bin/bash -c '
        set -e; umask 022; d=/etc/lightdm/lightdm.conf.d
        mkdir -p "$d"; [ ! -L "$d" ] || exit 1
        t=$(mktemp "$d/.muda.XXXXXXXX"); trap "rm -f -- \"$t\"" EXIT
        printf "[Seat:*]\ngreeter-session=%s\nuser-session=%s\nallow-guest=false\n" "$2" "$1" > "$t"
        chmod 644 "$t"; mv -fT -- "$t" "$d/90-muda-ambientes.conf"
    ' muda-lightdm "$alvo_sessao" "$greeter"
}
trocar_dm_oficial() {
    local dm_nativo="$1" bin='' candidato
    echo "[DM OFICIAL] Configurando $dm_nativo via debconf/dpkg."
    for candidato in "/usr/sbin/$dm_nativo" "/usr/bin/$dm_nativo"; do [ -x "$candidato" ] && { bin=$candidato; break; }; done
    [ -n "$bin" ] || { echo "[ERRO] Executável do gerenciador ausente: $dm_nativo"; return 1; }
    if command -v debconf-set-selections >/dev/null 2>&1; then
        printf '%s shared/default-x-display-manager select %s\n' "$dm_nativo" "$dm_nativo" | rodar_root debconf-set-selections || return 1
    fi
    if [ "$(cat /etc/X11/default-display-manager 2>/dev/null)" != "$bin" ]; then
        rodar_root /bin/bash -c '
            set -e; umask 022
            d=/etc/X11; f=$d/default-display-manager
            [ -d "$d" ] && [ ! -L "$d" ] || exit 1
            [ ! -L "$f" ] && { [ ! -e "$f" ] || [ -f "$f" ]; } || exit 1
            t=$(mktemp "$d/.muda-default-dm.XXXXXXXX") || exit 1
            trap '\''rm -f -- "$t"'\'' EXIT
            printf "%s\n" "$1" > "$t"; chmod 644 "$t"
            mv -fT -- "$t" "$f"
        ' muda-default-dm "$bin" || return 1
    fi
    [ "$(cat /etc/X11/default-display-manager 2>/dev/null)" = "$bin" ]
}
limpar_sessoes_duplicadas() {
    local dir f alvo
    local verificadas=0 duplicadas=0 removidas=0 falhas=0 diretorios=0
    for dir in /usr/share/xsessions /usr/share/wayland-sessions; do
        if [ ! -d "$dir" ]; then printf '[INFO] Diretório ausente: %s\n' "$dir"; continue; fi
        diretorios=$((diretorios + 1))
        printf '[INFO] Verificando: %s\n' "$dir"
        for f in "$dir"/*.desktop; do
            [ -e "$f" ] || [ -L "$f" ] || continue
            verificadas=$((verificadas + 1))
            [ -L "$f" ] || continue
            alvo=$(readlink -f "$f") || continue
            case "$alvo" in
                "$dir"/*.desktop)
                    if [ -f "$alvo" ] && [ "$alvo" != "$f" ]; then
                        duplicadas=$((duplicadas + 1))
                        if rm -- "$f"; then
                            removidas=$((removidas + 1))
                            printf '[OK] Duplicata removida: %s -> %s\n' "$f" "$alvo"
                        else
                            falhas=$((falhas + 1))
                            printf '[ERRO] Falha ao remover: %s\n' "$f"
                        fi
                    fi;;
            esac
        done
    done
    printf '[INFO] Diretórios verificados: %s\n' "$diretorios"
    printf '[INFO] Sessões verificadas: %s\n' "$verificadas"
    printf '[INFO] Duplicidades encontradas: %s\n' "$duplicadas"
    printf '[INFO] Duplicidades removidas: %s\n' "$removidas"
    printf '[INFO] Falhas de remoção: %s\n' "$falhas"
    if [ "$diretorios" -eq 0 ]; then echo '[AVISO] Nenhum diretório de sessões encontrado.'
    elif [ "$duplicadas" -eq 0 ]; then echo '[INFO] Nenhuma duplicidade elegível para remoção.'; fi
    [ "$falhas" -eq 0 ]
}
perfil_ambiente() {
    case "$PKG_MGR" in
        apt)
            base=(xserver-xorg dbus 'dbus-user-session|dbus-x11' 'polkitd|policykit-1' libgl1-mesa-dri)
            case "$ambiente" in
                LXQt) desktop=('lxqt|lxqt-core' openbox qterminal lxqt-session lxqt-panel pcmanfm-qt lxqt-config lxqt-policykit lxqt-powermanagement lxqt-notificationd);;
                GNOME) desktop=('gnome-core|ubuntu-desktop-minimal' gnome-shell gnome-session nautilus gnome-control-center 'gnome-terminal|gnome-console'); dm=gdm3;;
                KDE)
                    base=(xserver-xorg dbus 'dbus-user-session|dbus-x11' 'polkitd|policykit-1' libgl1-mesa-dri)
                    desktop=(kde-standard plasma-desktop plasma-workspace dolphin konsole systemsettings
                             plasma-nm plasma-pa powerdevil kscreen polkit-kde-agent-1 breeze)
                    dm=sddm;;
                Cinnamon) desktop=('cinnamon-desktop-environment|cinnamon-core|ubuntucinnamon-desktop-minimal' cinnamon-session cinnamon nemo cinnamon-control-center cinnamon-settings-daemon);;
                XFCE) desktop=(xfce4 xfce4-session xfwm4 xfce4-panel xfdesktop4 thunar xfce4-settings xfce4-terminal xfce4-appfinder xfconf);;
                MATE) desktop=('mate-desktop-environment|mate-desktop-environment-core' mate-session-manager mate-terminal mate-settings-daemon mate-panel marco caja mate-polkit);;
            esac;;
        dnf|dnf5|yum)
            base=(dbus polkit mesa-dri-drivers)
            case "$ambiente" in
                LXQt) desktop=(lxqt-session lxqt-panel pcmanfm-qt openbox lxqt-config lxqt-policykit lxqt-powermanagement lxqt-notificationd qterminal);;
                GNOME) desktop=(gnome-session gnome-shell nautilus gnome-control-center); dm=gdm;;
                KDE) desktop=(plasma-desktop plasma-workspace dolphin konsole); dm=sddm;;
                Cinnamon) desktop=(cinnamon cinnamon-session nemo cinnamon-control-center);;
                XFCE) desktop=(xfce4-session xfwm4 xfce4-panel xfdesktop Thunar xfce4-settings xfce4-terminal);;
                MATE) desktop=(mate-session-manager mate-settings-daemon mate-panel marco caja mate-control-center mate-terminal mate-polkit);;
            esac
            if [ "$dm" = lightdm ]; then base+=(xorg-x11-server-Xorg xorg-x11-drv-libinput); fi;;
        pacman)
            base=(dbus polkit mesa)
            case "$ambiente" in
                LXQt) desktop=(lxqt-session lxqt-panel pcmanfm-qt openbox lxqt-config lxqt-policykit lxqt-powermanagement lxqt-notificationd qterminal);;
                GNOME) desktop=(gnome-session gnome-shell nautilus gnome-control-center); dm=gdm;;
                KDE) desktop=(plasma-desktop plasma-workspace kwin dolphin konsole); dm=sddm;;
                Cinnamon) desktop=(cinnamon nemo cinnamon-control-center);;
                XFCE) desktop=(xfce4-session xfwm4 xfce4-panel xfdesktop thunar xfce4-settings xfce4-terminal);;
                MATE) desktop=(mate-session-manager mate-settings-daemon mate-panel marco caja mate-control-center mate-terminal mate-polkit);;
            esac
            if [ "$dm" = lightdm ]; then base+=(xorg-server xf86-input-libinput); fi;;
        zypper)
            base=(dbus polkit)
            case "$ambiente" in
                LXQt) desktop=(lxqt-session lxqt-panel pcmanfm-qt openbox lxqt-config lxqt-policykit lxqt-powermanagement lxqt-notificationd qterminal);;
                GNOME) desktop=(gnome-session gnome-shell nautilus gnome-control-center); dm=gdm;;
                KDE) desktop=('plasma6-desktop|plasma5-desktop' 'plasma6-session|plasma5-session' dolphin konsole); dm=sddm;;
                Cinnamon) desktop=(cinnamon cinnamon-session nemo cinnamon-control-center);;
                XFCE) desktop=(xfce4-session xfwm4 xfce4-panel xfdesktop thunar xfce4-settings xfce4-terminal);;
                MATE) desktop=(mate-session-manager mate-settings-daemon mate-panel marco caja mate-control-center mate-terminal mate-polkit);;
            esac
            if [ "$dm" = lightdm ]; then base+=(xorg-x11-server); fi;;
        apk)
            base=(dbus polkit)
            case "$ambiente" in
                LXQt) desktop=(lxqt-desktop qterminal);;
                GNOME) desktop=(gnome); dm=gdm;;
                KDE) desktop=(plasma-desktop-meta dolphin konsole); dm=sddm;;
                Cinnamon) desktop=(cinnamon cinnamon-session nemo);;
                XFCE) desktop=(xfce4 xfce4-terminal);;
                MATE) desktop=(mate-desktop-environment mate-terminal mate-settings-daemon);;
            esac
            if [ "$dm" = lightdm ]; then base+=(xorg-server xf86-input-libinput); fi;;
        xbps)
            base=(dbus polkit elogind)
            case "$ambiente" in
                LXQt) desktop=(lxqt openbox qterminal);;
                GNOME) desktop=(gnome); dm=gdm;;
                KDE) desktop=('kde-plasma|kde5' dolphin konsole); dm=sddm;;
                Cinnamon) desktop=(cinnamon);;
                XFCE) desktop=(xfce4 xfce4-terminal);;
                MATE) desktop=(mate mate-terminal mate-settings-daemon);;
            esac
            if [ "$dm" = lightdm ]; then base+=(xorg); fi;;
        slackware)
            base=(xorg-server mesa dbus polkit)
            case "$ambiente" in
                KDE) desktop=(plasma-desktop plasma-workspace dolphin konsole); dm=sddm;;
                XFCE) desktop=(xfce4-session xfwm4 xfce4-panel xfdesktop thunar xfce4-settings xfce4-terminal); dm=xdm;;
                *) echo '[ERRO] Ambiente não disponível no conjunto oficial Slackware. Não serão adicionados repositórios externos.'; return 1;;
            esac;;
        *) echo '[ERRO] Gerenciador não suportado para instalações.'; return 1;;
    esac
    case "$PKG_MGR:$ambiente" in
        dnf:LXQt|dnf5:LXQt|yum:LXQt) if pacote_instalado lxqt-x11-session || repositorio_tem lxqt-x11-session; then desktop+=(lxqt-x11-session); fi;;
        dnf:GNOME|dnf5:GNOME|yum:GNOME) if pacote_instalado gnome-session-wayland-session || repositorio_tem gnome-session-wayland-session; then desktop+=(gnome-session-wayland-session); fi;;
        dnf:KDE|dnf5:KDE|yum:KDE)
            if pacote_instalado plasma-workspace-wayland || repositorio_tem plasma-workspace-wayland; then desktop+=(plasma-workspace-wayland); fi;;
    esac
    case "$dm" in
        lightdm) login=(lightdm 'lightdm-gtk-greeter|lightdm-gtk');;
        *) login=("$dm");;
    esac
    if [ "$PKG_MGR" = apk ]; then
        login+=("$dm-openrc" dbus-openrc)
    elif [ "$PKG_MGR" = xbps ] && [ "$dm" = sddm ]; then
        base+=('xorg-minimal|xorg')
    fi
}
selecionar_sessao() {
    local pasta f nome entrada teste executavel encontrado
    sessao=''; tipo_sessao=''
    local -a pastas
    if [ "$dm" = lightdm ] || [ "$dm" = xdm ]; then pastas=(/usr/share/xsessions)
    elif [ "$ambiente" = KDE ] && [ "${KDE_TIPO_PREFERIDO:-}" = xsessions ]; then pastas=(/usr/share/xsessions /usr/share/wayland-sessions)
    else pastas=(/usr/share/wayland-sessions /usr/share/xsessions); fi
    for pasta in "${pastas[@]}"; do
        for f in "$pasta"/*.desktop; do
            [ -r "$f" ] || continue
            nome=${f##*/}; nome=${nome%.desktop}
            case "$ambiente:$nome" in
                LXQt:lxqt|LXQt:lxqt-*) encontrado=startlxqt;;
                GNOME:gnome|GNOME:gnome-xorg|GNOME:gnome-wayland|GNOME:ubuntu|GNOME:ubuntu-xorg|GNOME:ubuntu-wayland) encontrado=gnome-session;;
                KDE:plasma|KDE:plasmawayland|KDE:plasmax11|KDE:plasma-x11|KDE:plasma-wayland) if [ "$pasta" = /usr/share/wayland-sessions ]; then encontrado=startplasma-wayland; else encontrado=startplasma-x11; fi;;
                Cinnamon:cinnamon|Cinnamon:cinnamon2d|Cinnamon:cinnamon-wayland) encontrado=cinnamon-session;;
                XFCE:xfce|XFCE:xfce4) encontrado=xfce4-session;;
                MATE:mate) encontrado=mate-session;;
                *) continue;;
            esac
            command -v "$encontrado" >/dev/null 2>&1 || continue
            if [ "$ambiente" = KDE ]; then
                if [ "$pasta" = /usr/share/xsessions ]; then
                    command -v kwin_x11 >/dev/null 2>&1 || { echo '[AVISO] Sessão Plasma X11 sem kwin_x11; procurando outra sessão.'; continue; }
                else
                    command -v kwin_wayland >/dev/null 2>&1 || { echo '[AVISO] Sessão Plasma Wayland sem kwin_wayland; procurando outra sessão.'; continue; }
                fi
            fi
            entrada=$(sed -n 's/^[[:space:]]*Exec[[:space:]]*=[[:space:]]*//p' "$f" | head -1)
            [ -n "$entrada" ] || continue
            teste=$(sed -n 's/^[[:space:]]*TryExec[[:space:]]*=[[:space:]]*//p' "$f" | head -1)
            [ -z "$teste" ] || command -v "$teste" >/dev/null 2>&1 || continue
            executavel=${entrada%%[[:space:]]*}; executavel=${executavel#\"}; executavel=${executavel%\"}
            command -v "$executavel" >/dev/null 2>&1 || continue
            sessao=$nome; tipo_sessao=${pasta##*/}
            echo "[OK] Sessão validada: $f | Exec: $entrada"
            return 0
        done
    done
    echo "[ERRO] Nenhuma sessão compatível com $ambiente e $dm foi encontrada. O login não será alterado."
    return 1
}
localizar_unidade_login() {
    local nome pasta f real
    local -a nomes pastas
    nomes=("$1.service")
    case "$1" in gdm3) nomes+=(gdm.service);; gdm) nomes+=(gdm3.service);; esac
    pastas=(/etc/systemd/system.control /run/systemd/system.control /run/systemd/transient
            /run/systemd/generator.early /etc/systemd/system /etc/systemd/system.attached
            /run/systemd/system /run/systemd/system.attached /run/systemd/generator
            /usr/local/lib/systemd/system /usr/lib/systemd/system /lib/systemd/system
            /run/systemd/generator.late)
    for nome in "${nomes[@]}"; do
        for pasta in "${pastas[@]}"; do
            f="$pasta/$nome"
            [ -e "$f" ] || [ -L "$f" ] || continue
            real=$(readlink -f -- "$f" 2>/dev/null) || return 1
            if [ "$real" = /dev/null ] || [ ! -s "$real" ] || [ ! -f "$real" ]; then
                printf '[ERRO] Unidade de login mascarada, vazia ou inválida: %s\n' "$f" >&2; return 1
            fi
            case "$pasta" in
                /etc/systemd/system|/usr/local/lib/systemd/system|/usr/lib/systemd/system|/lib/systemd/system) ;;
                *) printf '[ERRO] Unidade temporária ou com precedência administrativa: %s\n' "$f" >&2; return 1;;
            esac
            printf '%s\n' "$real"; return 0
        done
    done
    return 1
}
dm_alias_persistente() {
    local fase="$1" fragmento="$2" gerenciador="$3"
    rodar_root /bin/bash -c '
        set -e
        fase=$1; origem=$2; dm=$3
        alias=/etc/systemd/system/display-manager.service
        falhar() { printf "[ERRO] Login systemd: %s\n" "$*" >&2; exit 1; }
        case "$fase" in conferir|configurar|verificar) ;; *) exit 1;; esac
        alvo=$(readlink -f -- "$origem") || falhar "Unidade sem caminho resolvível."
        case "$alvo" in /usr/lib/systemd/system/*.service|/lib/systemd/system/*.service|/usr/local/lib/systemd/system/*.service|/etc/systemd/system/*.service) ;; *) falhar "Caminho de unidade inesperado: $alvo";; esac
        case "$dm:${alvo##*/}" in lightdm:lightdm.service|gdm3:gdm3.service|gdm3:gdm.service|gdm:gdm.service|gdm:gdm3.service|sddm:sddm.service) ;; *) falhar "Unidade incompatível: $dm / $alvo";; esac
        [ -f "$alvo" ] && [ -s "$alvo" ] || falhar "Unidade de login ausente ou vazia: $alvo"
        [ -d /etc/systemd/system ] && [ ! -L /etc/systemd/system ] || falhar "Diretório de unidades inválido."
        for p in /etc/systemd/system "$alvo"; do
            uid=$(stat -c %u -- "$p") || exit 1
            modo=$(stat -c %a -- "$p") || exit 1
            [ "$uid" = 0 ] && (( (8#$modo & 022) == 0 )) || falhar "Proprietário ou permissões inseguros: $p"
        done
        if [ -e "$alias" ] || [ -L "$alias" ]; then
            [ -L "$alias" ] || falhar "display-manager.service é um arquivo administrativo, não um link."
            [ "$(readlink -f -- "$alias" 2>/dev/null || true)" != /dev/null ] || falhar "display-manager.service está mascarado."
        fi
        for p in /etc/systemd/system.control /run/systemd/system.control /run/systemd/transient /run/systemd/generator.early; do
            if [ -e "$p/display-manager.service" ] || [ -L "$p/display-manager.service" ]; then
                falhar "Alias com precedência superior: $p/display-manager.service"
            fi
        done
        for p in /etc/systemd/system /run/systemd/system /usr/lib/systemd/system /lib/systemd/system; do
            for d in "$p/graphical.target.wants" "$p/graphical.target.requires" "$p/multi-user.target.wants" "$p/multi-user.target.requires"; do
                for n in lightdm gdm gdm3 sddm lxdm xdm; do
                    f="$d/$n.service"
                    [ -e "$f" ] || [ -L "$f" ] || continue
                    real=$(readlink -f -- "$f" 2>/dev/null || true)
                    [ "$real" = "$alvo" ] || falhar "Outro login está habilitado diretamente no boot: $f. Revise este vínculo antes de trocar o DM."
                done
            done
        done
        [ "$fase" != conferir ] || exit 0
        if [ "$fase" = configurar ] && { [ ! -L "$alias" ] || [ "$(readlink -f -- "$alias" 2>/dev/null || true)" != "$alvo" ]; }; then
            tmp=$(mktemp -d /etc/systemd/system/.muda-dm.XXXXXXXX) || exit 1
            trap '\''rm -f -- "$tmp/link"; rmdir -- "$tmp"'\'' EXIT
            ln -s -- "$alvo" "$tmp/link" || exit 1
            [ ! -e "$alias" ] || [ -L "$alias" ] || falhar "Alias mudou durante a operação."
            mv -fT -- "$tmp/link" "$alias" || exit 1
        fi
        [ -L "$alias" ] && [ "$(readlink -f -- "$alias")" = "$alvo" ] || falhar "Alias persistente não confirmado."
        printf "[OK] Alias persistente: %s -> %s\n" "$alias" "$alvo"
    ' muda-dm-alias "$fase" "$fragmento" "$gerenciador"
}
ativar_login_systemd() {
    local fragmento="$1" atual unit
    dm_alias_persistente conferir "$fragmento" "$dm" || return 1
    unit=${fragmento##*/}
    if [ "$(systemctl show -p LoadState "$unit" 2>/dev/null | sed -n 's/^LoadState=//p')" != loaded ]; then
        echo "[ERRO] Unidade $unit não carregada; consulte systemctl status $unit."; return 1
    fi
    if [ "$dm" = lightdm ]; then
        configurar_display_manager_limpo "$sessao" || { echo '[ERRO] LightDM: configuração de greeter/sessão falhou.'; return 1; }
    fi
    dm_alias_persistente configurar "$fragmento" "$dm" || return 1
    if [ "$PKG_MGR" = apt ]; then
        trocar_dm_oficial "$dm" || { echo "[ERRO] $dm: seleção padrão Debian/APT falhou."; return 1; }
    fi
    rodar_root systemctl daemon-reload || { echo '[ERRO] systemd: daemon-reload falhou.'; return 1; }
    rodar_root systemctl set-default graphical.target || return 1
    [ "$(systemctl get-default)" = graphical.target ] || { echo '[ERRO] Boot gráfico não confirmado.'; return 1; }
    dm_alias_persistente verificar "$fragmento" "$dm" || return 1
    atual=$(systemctl show -p FragmentPath display-manager.service 2>/dev/null | sed -n 's/^FragmentPath=//p') || atual=''
    if [ -n "$atual" ] && [ "$(readlink -f -- "$atual" 2>/dev/null || true)" = "$fragmento" ]; then
        echo "[OK] $dm confirmado no systemd."
    else
        printf '[INFO] Alias carregado na sessão atual: %s.\n' "${atual:-não carregado}"
        printf '[OK] Próximo boot: %s. Vínculo persistente validado, sem interromper o login atual.\n' "$fragmento"
    fi
    echo "[OK] $dm e sessão $sessao preparados para o próximo boot; sessão atual não reiniciada."
}
ativar_login() {
    local unit fragment atual servico outro destino
    case "$init" in
        systemd)
            rodar_root systemctl daemon-reload || return 1
            if fragment=$(localizar_unidade_login "$dm"); then
                ativar_login_systemd "$fragment"
                return $?
            fi
            if [ "$PKG_MGR" = zypper ] && [ -x "/usr/lib/X11/displaymanagers/$dm" ]; then
                [ "$dm" != lightdm ] || configurar_display_manager_limpo "$sessao" || return 1
                rodar_root update-alternatives --set default-displaymanager "/usr/lib/X11/displaymanagers/$dm" || return 1
                [ "$(readlink -f /etc/alternatives/default-displaymanager)" = "$(readlink -f "/usr/lib/X11/displaymanagers/$dm")" ] || { echo '[ERRO] Alternativa de login não confirmada.'; return 1; }
                rodar_root systemctl daemon-reload || return 1
                [ "$(systemctl show -p LoadState display-manager.service | sed -n 's/^LoadState=//p')" = loaded ] || return 1
                rodar_root systemctl enable display-manager.service || return 1
                rodar_root systemctl set-default graphical.target || return 1
                [ "$(systemctl get-default)" = graphical.target ] || return 1
                echo "[OK] Login $dm selecionado via alternatives, sem reiniciar a sessão."
                return 0
            fi
            echo "[ERRO] Serviço persistente não encontrado ou inválido: $dm.service"; return 1;;
        openrc)
            [ -x "/etc/init.d/$dm" ] && [ -x /etc/init.d/dbus ] || { echo '[ERRO] Serviços OpenRC do login ou D-Bus ausentes.'; return 1; }
            for outro in lightdm gdm sddm lxdm xdm; do
                [ "$outro" = "$dm" ] && continue
                if [ -e "/etc/runlevels/default/$outro" ]; then rodar_root rc-update del "$outro" default || return 1; fi
            done
            [ "$dm" != lightdm ] || configurar_display_manager_limpo "$sessao" || return 1
            rodar_root rc-update add dbus default || return 1
            if [ -x /etc/init.d/elogind ]; then rodar_root rc-update add elogind default || return 1; fi
            rodar_root rc-update add "$dm" default || return 1;;
        runit)
            destino=/etc/runit/runsvdir/default
            [ -d "$destino" ] && [ -d "/etc/sv/$dm" ] && [ -d /etc/sv/dbus ] || { echo '[ERRO] Serviços runit necessários ausentes.'; return 1; }
            for outro in lightdm gdm sddm lxdm xdm; do
                [ "$outro" = "$dm" ] && continue
                if [ -e "$destino/$outro" ]; then echo "[AVISO] Runit: $outro já habilitado. Selecione $sessao no login atual; não será interrompido."; dm=$outro; return 0; fi
            done
            [ "$dm" != lightdm ] || configurar_display_manager_limpo "$sessao" || return 1
            for servico in dbus "$dm"; do
                if [ ! -e "$destino/$servico" ] && [ ! -L "$destino/$servico" ]; then rodar_root ln -s "/etc/sv/$servico" "$destino/$servico" || return 1; fi
                [ "$(readlink -f "$destino/$servico")" = "/etc/sv/$servico" ] || return 1
            done;;
        sysv)
            [ -x /etc/rc.d/rc.4 ] && grep -q "$dm" /etc/rc.d/rc.4 && grep -q '^id:[0-6]:initdefault:' /etc/inittab || return 1
            rodar_root sed -i 's/^id:[0-6]:initdefault:/id:4:initdefault:/' /etc/inittab || return 1
            echo '[AVISO] Slackware seleciona o gerenciador pela ordem do rc.4; escolha o ambiente no login.';;
        *) return 1;;
    esac
}
instalar_e_configurar_ambiente() {
    local dm_anterior=''
    if [ "$PKG_MGR" = apt ] && command -v debconf-set-selections >/dev/null && [ -r /etc/X11/default-display-manager ]; then
        dm_anterior=$(basename "$(cat /etc/X11/default-display-manager)")
        case "$dm_anterior" in lightdm|gdm3|sddm|xdm|lxdm) printf '%s shared/default-x-display-manager select %s\n' "$dm_anterior" "$dm_anterior" | rodar_root debconf-set-selections || return 1;; esac
    fi
    instalar_requisitos "${base[@]}" "${desktop[@]}" "${login[@]}" || { echo "[ERRO] Instalação de $ambiente falhou ($PKG_MGR)."; return 1; }
    case "$PKG_MGR:$ambiente" in
        dnf:LXQt|dnf5:LXQt|yum:LXQt)
            if [ ! -r /usr/share/xsessions/lxqt.desktop ] && ! pacote_instalado lxqt-x11-session; then
                if repositorio_tem lxqt-x11-session; then
                    instalar_requisitos lxqt-x11-session || return 1
                fi
            fi;;
    esac
    case "$PKG_MGR:$ambiente" in
        dnf:KDE|dnf5:KDE|yum:KDE)
            if ! command -v startplasma-wayland >/dev/null 2>&1 && ! command -v startplasma-x11 >/dev/null 2>&1; then
                if repositorio_tem plasma-workspace-wayland; then instalar_requisitos plasma-workspace-wayland || return 1
                elif repositorio_tem plasma-workspace-x11; then instalar_requisitos plasma-workspace-x11 || return 1; fi
            fi;;
    esac
    selecionar_sessao || return 1
    validar_componentes_ambiente || return 1
    if [ "$tipo_sessao" = xsessions ] && ! command -v Xorg >/dev/null; then
        echo '[INFO] A sessão selecionada exige Xorg; verificando dependências X11.'
        case "$PKG_MGR" in
            apt) instalar_requisitos xserver-xorg;;
            dnf|dnf5|yum) instalar_requisitos xorg-x11-server-Xorg xorg-x11-drv-libinput;;
            pacman|apk) instalar_requisitos xorg-server xf86-input-libinput;;
            zypper) instalar_requisitos xorg-x11-server;;
            xbps) instalar_requisitos xorg;;
            slackware) instalar_requisitos xorg-server;;
            *) return 1;;
        esac || return 1
        command -v Xorg >/dev/null || { echo '[ERRO] Servidor Xorg não confirmado.'; return 1; }
    fi
    ativar_login || { echo '[ERRO] Configuração de login incompleta.'; return 1; }
    printf '%s\n' "$sessao" | rodar_root tee /var/lib/muda-ambientes/proxima-sessao.txt >/dev/null || return 1
    printf '%s\n' "$dm" | rodar_root tee /var/lib/muda-ambientes/proximo-dm.txt >/dev/null || return 1
    rodar_root rm -f -- /var/lib/muda-ambientes/reboot-bloqueado || return 1
    echo "[SUCESSO] $ambiente preparado ($tipo_sessao). Selecione a sessão no login; teste gráfico real ainda necessário."
}
validar_componentes_ambiente() {
    local c caminho encontrado falhas=0
    local -a componentes
    case "$ambiente" in
        LXQt) componentes=(startlxqt lxqt-panel pcmanfm-qt lxqt-config qterminal);;
        GNOME) componentes=(gnome-session gnome-shell nautilus gnome-control-center);;
        KDE) componentes=(plasmashell dolphin konsole systemsettings)
            case "$tipo_sessao" in xsessions) componentes+=(startplasma-x11 kwin_x11);; wayland-sessions) componentes+=(startplasma-wayland kwin_wayland);; *) return 1;; esac;;
        Cinnamon) componentes=(cinnamon-session cinnamon nemo cinnamon-settings);;
        XFCE) componentes=(xfce4-session xfwm4 xfce4-panel xfdesktop thunar xfce4-settings-manager);;
        MATE) componentes=(mate-session mate-settings-daemon mate-panel marco caja mate-terminal);;
        *) return 1;;
    esac
    for c in "${componentes[@]}"; do
        encontrado=$(command -v "$c" 2>/dev/null) || encontrado=''
        if [ "$ambiente:$c" = KDE:systemsettings ] && [ -z "$encontrado" ]; then
            encontrado=$(command -v systemsettings5 2>/dev/null) || encontrado=''
        fi
        if [ -z "$encontrado" ]; then
            for caminho in "/usr/libexec/$c" "/usr/lib/$c/$c" "/usr/libexec/mate-settings-daemon/$c" "/usr/lib64/$c/$c"; do
                [ ! -x "$caminho" ] || { encontrado=$caminho; break; }
            done
        fi
        if [ -z "$encontrado" ] && [ "$PKG_MGR" = apt ] && [ "$c" = mate-settings-daemon ]; then
            while IFS= read -r caminho; do
                case "$caminho" in /usr/lib/*/mate-settings-daemon|/usr/libexec/*/mate-settings-daemon|/usr/libexec/mate-settings-daemon)
                    if [ -f "$caminho" ] && [ -x "$caminho" ]; then encontrado=$caminho; break; fi;; esac
            done < <(dpkg-query -L mate-settings-daemon 2>/dev/null)
        fi
        if [ -n "$encontrado" ] && [ -f "$encontrado" ] && [ -x "$encontrado" ]; then echo "[OK] Componente confirmado: $c ($encontrado)"; else echo "[ERRO] Componente ausente: $c"; falhas=$((falhas+1)); fi
    done
    [ "$falhas" -eq 0 ]
}
apt_gnome_selecionar_perfil() {
    local perfil recomenda saida diagnostico ultima_saida='' indices=0
    local -a base_original=("${base[@]}") desktop_original=("${desktop[@]}")
    for perfil in completo componentes; do
        if [ "$perfil" = completo ]; then
            base=("${base_original[@]}"); desktop=("${desktop_original[@]}")
        else
            base=(xserver-xorg dbus 'dbus-user-session|dbus-x11' 'polkitd|policykit-1' libgl1-mesa-dri)
            desktop=(gnome-shell 'gnome-session|ubuntu-session' gnome-settings-daemon nautilus gnome-control-center
                     'gnome-terminal|gnome-console' gnome-keyring libpam-gnome-keyring gvfs gvfs-backends
                     gsettings-desktop-schemas adwaita-icon-theme fonts-cantarell xdg-desktop-portal-gnome)
        fi
        if ! resolver "${base[@]}" "${desktop[@]}" "${login[@]}"; then
            if [ "$indices" = 0 ]; then
                indices=1
                atualizar_indices || echo '[AVISO] Atualização dos índices indisponível; mantendo catálogo local.'
                resolver "${base[@]}" "${desktop[@]}" "${login[@]}" || continue
            else continue; fi
        fi
        if [ "${#PENDENTES[@]}" -eq 0 ]; then
            APT_RECOMENDA=true
            echo "[OK] GNOME: perfil $perfil já instalado; nenhum pacote será reinstalado."
            return 0
        fi
        for recomenda in true false; do
            echo "[INFO] GNOME: simulando perfil $perfil (Recommends=$recomenda, remoções proibidas)."
            if saida=$(rodar_root env LC_ALL=C apt-get -s --no-remove -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "${PENDENTES[@]}" 2>&1); then
                printf '%s\n' "$saida"
                APT_RECOMENDA=$recomenda
                echo "[OK] Perfil GNOME selecionado: $perfil (Recommends=$recomenda)."
                if [ "$perfil" = componentes ]; then echo '[INFO] Instalando sessão GNOME e ferramentas essenciais sem forçar o metapacote completo.'; fi
                return 0
            fi
            ultima_saida=$saida
            echo '[INFO] Alternativa incompatível com os pacotes existentes; nenhuma alteração efetuada.'
            diagnostico=$(rodar_root env LC_ALL=C apt-get -s -o APT::Get::Remove=true -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "${PENDENTES[@]}" 2>&1) || true
            printf '%s\n' "$diagnostico" | awk '/^(Remv|Purg) / {print "[INFO] Remoção rejeitada (somente simulação): " $0}'
        done
    done
    [ -z "$ultima_saida" ] || printf '%s\n' "$ultima_saida"
    echo '[ERRO] Nenhum perfil GNOME pode ser instalado sem remoção de pacotes ou conflito de dependências. Sistema preservado.'
    return 1
}
apt_kde_selecionar_perfil() {
    local perfil recomenda sessao_alvo pacote saida diagnostico ultima_saida='' rodada
    local -a base_kde desktop_kde sessoes extras
    base_kde=(xserver-xorg dbus 'dbus-user-session|dbus-x11' 'polkitd|policykit-1' libgl1-mesa-dri)
    desktop_kde=(plasma-desktop plasma-workspace dolphin konsole systemsettings
                 plasma-nm plasma-pa powerdevil kscreen polkit-kde-agent-1 breeze)
    sessoes=(wayland-sessions xsessions)
    case "$DISTRO_ID:$DISTRO_VERSION" in
        ubuntu:24.04*|ubuntu:22.04*|debian:12*) sessoes=(xsessions wayland-sessions);;
    esac
    for rodada in 1 2; do
        for perfil in padrao nucleo componentes; do
            for sessao_alvo in "${sessoes[@]}"; do
                base=("${base_kde[@]}"); desktop=("${desktop_kde[@]}"); extras=()
                case "$perfil" in padrao) desktop+=(kde-standard);; nucleo) desktop+=(kde-plasma-desktop);; esac
                if [ "$sessao_alvo" = xsessions ]; then
                    desktop+=(kwin-x11)
                    for pacote in plasma-workspace-x11 plasma-x11-session; do
                        if pacote_instalado "$pacote" || repositorio_tem "$pacote"; then extras+=("$pacote"); break; fi
                    done
                else
                    desktop+=(kwin-wayland)
                    if pacote_instalado plasma-workspace-wayland || repositorio_tem plasma-workspace-wayland; then extras+=(plasma-workspace-wayland); fi
                fi
                desktop+=("${extras[@]}")
                echo "[INFO] KDE Plasma: avaliando perfil $perfil / $sessao_alvo."
                resolver "${base[@]}" "${desktop[@]}" "${login[@]}" || continue
                if [ "${#PENDENTES[@]}" -eq 0 ]; then
                    APT_RECOMENDA=true; KDE_TIPO_PREFERIDO=$sessao_alvo
                    echo "[OK] KDE Plasma: perfil $perfil já instalado; nenhum pacote será reinstalado."
                    return 0
                fi
                for recomenda in true false; do
                    echo "[INFO] KDE Plasma: simulação (Recommends=$recomenda, remoções proibidas)."
                    if saida=$(rodar_root env LC_ALL=C apt-get -s --no-remove -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "${PENDENTES[@]}" 2>&1); then
                        printf '%s\n' "$saida"
                        APT_RECOMENDA=$recomenda; KDE_TIPO_PREFERIDO=$sessao_alvo
                        echo "[OK] KDE Plasma: perfil $perfil / $sessao_alvo selecionado."
                        return 0
                    fi
                    ultima_saida=$saida
                    diagnostico=$(rodar_root env LC_ALL=C apt-get -s -o APT::Get::Remove=true -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "${PENDENTES[@]}" 2>&1) || true
                    printf '%s\n' "$diagnostico" | awk '/^(Remv|Purg) / {print "[INFO] Remoção rejeitada (somente simulação): " $0}'
                done
            done
        done
        if [ "$rodada" = 1 ]; then
            echo '[INFO] KDE Plasma: atualizando índices uma vez antes de repetir a resolução.'
            atualizar_indices || break
        fi
    done
    [ -z "$ultima_saida" ] || printf '%s\n' "$ultima_saida"
    echo '[ERRO] Nenhum perfil KDE Plasma pode ser instalado sem remoção ou conflito. Nenhuma instalação iniciada.'
    return 1
}
apt_outros_selecionar_perfil() {
    local perfil recomenda saida diagnostico ultima_saida='' rodada resolvidos=0
    local -a orig=("${desktop[@]}") componentes=("${desktop[@]:1}")
    for rodada in 1 2; do
        for perfil in completo nucleo componentes; do
            case "$perfil:$ambiente" in
                completo:*) desktop=("${orig[@]}");;
                nucleo:LXQt) desktop=(lxqt-core "${componentes[@]}");;
                nucleo:Cinnamon) desktop=(cinnamon-core "${componentes[@]}");;
                nucleo:MATE) desktop=(mate-desktop-environment-core "${componentes[@]}");;
                nucleo:XFCE) continue;;
                componentes:*) desktop=("${componentes[@]}");;
            esac
            echo "[INFO] $ambiente: avaliando perfil $perfil."
            if ! resolver "${base[@]}" "${desktop[@]}" "${login[@]}"; then
                if [ "$ambiente" = XFCE ]; then echo "[AVISO] XFCE: perfil $perfil indisponível; confira os pacotes indicados acima."; fi
                continue
            fi
            resolvidos=$((resolvidos+1))
            if [ "${#PENDENTES[@]}" -eq 0 ]; then
                APT_RECOMENDA=true; echo "[OK] Perfil $perfil já instalado."; return 0
            fi
            for recomenda in true false; do
                echo "[INFO] $ambiente: simulação (Recommends=$recomenda, remoções proibidas)."
                if saida=$(rodar_root env LC_ALL=C apt-get -s --no-remove -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "${PENDENTES[@]}" 2>&1); then
                    printf '%s\n' "$saida"; APT_RECOMENDA=$recomenda
                    echo "[OK] Perfil $perfil selecionado para $ambiente."; return 0
                fi
                ultima_saida=$saida
                if [ "$ambiente" = XFCE ]; then
                    printf '[AVISO] XFCE: simulação do perfil %s (Recommends=%s) recusada pelo APT:\n%s\n' "$perfil" "$recomenda" "$saida"
                fi
                diagnostico=$(rodar_root env LC_ALL=C apt-get -s -o APT::Get::Remove=true -o APT::Get::AutomaticRemove=false -o "APT::Install-Recommends=$recomenda" install "${PENDENTES[@]}" 2>&1) || true
                printf '%s\n' "$diagnostico" | awk '/^(Remv|Purg) / {print "[INFO] Remoção rejeitada (somente simulação): " $0}'
            done
        done
        [ "$rodada" = 1 ] || break
        atualizar_indices || break
    done
    [ -z "$ultima_saida" ] || printf '%s\n' "$ultima_saida"
    if [ "$ambiente" = XFCE ] && [ "$resolvidos" -eq 0 ]; then
        echo '[ERRO] XFCE: pacotes obrigatórios indisponíveis no catálogo APT. Consulte os nomes indicados no LOG.'
    else
        echo "[ERRO] Nenhum perfil compatível de $ambiente sem remoções de pacotes."
    fi
    return 1
}
apt_verificar_consistencia() {
    local auditoria estado=0
    auditoria=$(rodar_root dpkg --audit) || return 1
    rodar_root apt-get -o DPkg::Lock::Timeout=600 check || estado=$?
    if [ -z "$auditoria" ] && [ "$estado" -eq 0 ]; then return 0; fi
    [ -z "$auditoria" ] || printf '[AVISO] DPKG possui pendências:\n%s\n' "$auditoria"
    echo '[INFO] Tentando concluir pendências com proteção de serviços e sem remoção de pacotes.'
    instalar_apt_protegido --recuperar-pendencias || { echo '[ERRO] Não foi possível corrigir o APT com segurança.'; return 1; }
}
detectar_init_real() {
    local pid1='' exe=''
    if [ -r /proc/1/comm ]; then IFS= read -r pid1 < /proc/1/comm || true; fi
    exe=$(readlink /proc/1/exe 2>/dev/null || true)
    case "$pid1:${exe##*/}" in
        systemd:*|*:systemd) command -v systemctl >/dev/null 2>&1 && { printf '%s\n' systemd; return; };;
        runit:*|*:runit) command -v sv >/dev/null 2>&1 && { printf '%s\n' runit; return; };;
        dinit:*|*:dinit) printf '%s\n' dinit; return;;
        s6-svscan:*|s6-linux-init:*|*:s6-svscan|*:s6-linux-init) printf '%s\n' s6; return;;
        openrc-init:*|*:openrc-init) printf '%s\n' openrc; return;;
        upstart:*|*:upstart) printf '%s\n' upstart; return;;
    esac
    if [ -d /run/openrc ] && command -v rc-status >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1; then printf '%s\n' openrc; return; fi
    if [ "$pid1" = init ]; then
        if command -v initctl >/dev/null 2>&1 && initctl version 2>/dev/null | grep -qi upstart; then printf '%s\n' upstart; return; fi
        if [ -r /etc/inittab ]; then printf '%s\n' sysv; return; fi
    fi
    printf '%s\n' desconhecido
}
executar_ambiente() {
    local ambiente=$1 dm=lightdm sessao='' tipo_sessao='' init='' APT_RECOMENDA=true KDE_TIPO_PREFERIDO=''
    if [ -e /var/lib/muda-ambientes/rollback-em-andamento ] || [ -L /var/lib/muda-ambientes/rollback-em-andamento ]; then
        echo '[ERRO] Rollback pendente. Conclua a recuperação antes de trocar o ambiente.'; return 1
    fi
    local -a base desktop login
    detectar_gerenciador || return 1
    init=$(detectar_init_real)
    echo "[INFO] Sistema de inicialização: $init"
    case "$init:$PKG_MGR" in
        systemd:*|openrc:apk|runit:xbps|sysv:slackware) ;;
        *) echo '[ERRO] Combinação de init e distribuição sem adaptação de boot homologada. Nenhuma instalação de desktop iniciada.'; return 1;;
    esac
    if modo_recuperacao_atual; then echo '[ERRO] Modo recovery: utilize apenas a restauração offline.'; return 1; fi
    local PREP_INDICES_TENTADOS=0
    preparar_motor_recuperacao || { echo '[ERRO] Ferramentas obrigatórias indisponíveis; instalação não iniciada. O menu permanece disponível.'; return 1; }
    perfil_ambiente || return 1
    if [ "$PKG_MGR" = apt ]; then
        apt_verificar_consistencia || return 1
        case "$ambiente" in
            GNOME) apt_gnome_selecionar_perfil || return 1;;
            KDE) apt_kde_selecionar_perfil || return 1;;
            *) apt_outros_selecionar_perfil || return 1;;
        esac
    else
        if ! resolver "${base[@]}" "${desktop[@]}" "${login[@]}"; then
            atualizar_indices || return 1
            resolver "${base[@]}" "${desktop[@]}" "${login[@]}" || { echo '[ERRO] Pacotes obrigatórios ausentes no catálogo desta versão.'; return 1; }
        fi
    fi
    rodar_root /bin/bash -c '
        set -e; umask 022
        for d in /var /var/lib /var/lib/muda-ambientes; do
            [ ! -L "$d" ] || exit 1
            if [ ! -e "$d" ] && [ "$d" = /var/lib/muda-ambientes ]; then mkdir -m 755 -- "$d"; fi
            [ -d "$d" ] && [ "$(stat -c %u -- "$d")" = 0 ] || exit 1
            escrita=$(find "$d" -maxdepth 0 -perm /022 -print) || exit 1
            [ -z "$escrita" ] || exit 1
        done
        d=/var/lib/muda-ambientes
        for nome in aguarda-validacao-grafica reboot-bloqueado rollback-em-andamento proxima-sessao.txt proximo-dm.txt; do
            f=$d/$nome
            [ ! -L "$f" ] || exit 1
            if [ -e "$f" ]; then
                [ -f "$f" ] && [ "$(stat -c %u:%h -- "$f")" = 0:1 ] || exit 1
                escrita=$(find "$f" -maxdepth 0 -perm /022 -print) || exit 1
                [ -z "$escrita" ] || exit 1
            fi
        done
        [ ! -e "$d/rollback-em-andamento" ] || exit 1
        touch -- "$d/aguarda-validacao-grafica" "$d/reboot-bloqueado"
    ' muda-estado || { echo '[ERRO] Estado administrativo inseguro ou recuperação pendente.'; return 1; }
    if ! instalar_e_configurar_ambiente; then
        echo '[ERRO] Instalação/configuração não concluída. Não reinicie; consulte os registros desta execução.'
        return 1
    fi
    return 0
}
executar_lxqt_independente() { executar_ambiente LXQt; }
executar_gnome_independente() { executar_ambiente GNOME; }
executar_kde_independente() { executar_ambiente KDE; }
executar_cinnamon_independente() { executar_ambiente Cinnamon; }
executar_xfce_independente() { executar_ambiente XFCE; }
executar_mate_independente() { executar_ambiente MATE; }
PREP_FERRAMENTAS=(rsync tar zstd python3 findmnt flock pgrep find sort xargs stat readlink getent mktemp du df awk uname date cp mkdir tee grep sed mv ln rm chmod chown basename dirname cut head tail tr wc id env sleep sync touch cat hostname od uniq cmp sha256sum)
preparar_motor_recuperacao() {
    local c pacote falhas=0 verificados=0 total=${#PREP_FERRAMENTAS[@]}
    for c in "${PREP_FERRAMENTAS[@]}"; do
        prep_comando command -v "$c"
        if ferramenta_presente "$c"; then
            echo "[OK] Ferramenta presente: $c"
        elif [ "${PREP_INVENTARIO:-0}" = 1 ] && [ "${PREP_AUTH_OK:-0}" != 1 ]; then
            echo "[ERRO] Ferramenta indisponível sem autorização administrativa: $c"; falhas=$((falhas+1))
        elif pacote=$(pacote_ferramenta "$c"); then
            echo "[INFO] Preparando ferramenta ausente: $c."
            if preparar_uma_ferramenta "$c" "$pacote"; then echo "[OK] Ferramenta instalada e confirmada: $c"
            else echo "[ERRO] Ferramenta não disponível após consulta/instalação: $c ($pacote)."; falhas=$((falhas+1)); fi
        else
            echo "[ERRO] Sem perfil de pacote para $c."; falhas=$((falhas+1))
        fi
        verificados=$((verificados+1))
        printf '[INFO] Progresso ferramentas: %s/%s\n' "$verificados" "$total"
    done
    printf '[INFO] Ferramentas verificadas: %s; indisponíveis: %s.\n' "$verificados" "$falhas"
    [ "$falhas" -eq 0 ]
}
preparacao_requer_autorizacao() {
    local c
    [ "$PREP_MODO" != RECOVERY ] || return 1
    [ "$PREP_MODO" != COMPLETA ] || return 0
    for c in "${PREP_FERRAMENTAS[@]}"; do ferramenta_presente "$c" || return 0; done
    return 1
}
ferramenta_presente() {
    command -v "$1" >/dev/null 2>&1 || return 1
    case "$1" in
        tar) tar --version 2>/dev/null | grep -q 'GNU tar' &&
             tar --help 2>/dev/null | grep -q -- '--xattrs' &&
             tar --help 2>/dev/null | grep -q -- '--acls' &&
             tar --help 2>/dev/null | grep -q -- '--selinux';;
        flock|findmnt) "$1" --version 2>/dev/null | grep -q 'util-linux';;
        python3) python3 -I -B -c 'import sys,subprocess,tarfile,fcntl; assert sys.version_info >= (3,5)' >/dev/null 2>&1;;
        find|xargs) "$1" --version 2>/dev/null | grep -qi 'GNU findutils';;
        mv|stat|date|du|readlink|sort) "$1" --version 2>/dev/null | grep -qi 'GNU coreutils';;
        *) return 0;;
    esac
}
pacote_ferramenta() {
    case "$1:$PKG_MGR" in
        python3:pacman) printf '%s' python;;
        python3:*) printf '%s' 'python3|python';;
        tar:*) printf '%s' tar;; zstd:*) printf '%s' zstd;; rsync:*) printf '%s' rsync;;
        findmnt:apk) printf '%s' 'findmnt|util-linux-misc|util-linux';;
        flock:apk) printf '%s' 'flock|util-linux-misc|util-linux';;
        findmnt:dnf*|flock:dnf*|findmnt:yum|flock:yum) printf '%s' 'util-linux-core|util-linux';;
        findmnt:*|flock:*) printf '%s' util-linux;;
        pgrep:apt) printf '%s' procps;;
        pgrep:apk|pgrep:zypper) printf '%s' 'procps|procps-ng';;
        pgrep:*) printf '%s' 'procps-ng|procps';;
        find:*|xargs:*) printf '%s' findutils;;
        cmp:*) printf '%s' diffutils;;
        hostname:apt) printf '%s' hostname;;
        hostname:apk) printf '%s' 'hostname|net-tools|busybox';;
        hostname:*) printf '%s' 'hostname|net-tools|inetutils';;
        awk:apt) printf '%s' 'gawk|mawk';; awk:*) printf '%s' gawk;;
        getent:apk) printf '%s' 'musl-utils|libc-utils';;
        getent:apt) printf '%s' libc-bin;; getent:pacman) printf '%s' glibc;;
        getent:xbps) printf '%s' 'glibc|musl-utils';;
        getent:dnf*|getent:yum) printf '%s' 'glibc-common|glibc';;
        getent:*) printf '%s' 'glibc|musl-utils';;
        grep:*) printf '%s' grep;; sed:*) printf '%s' sed;;
        *) printf '%s' coreutils;;
    esac
}
preparar_uma_ferramenta() {
    local c="$1" alternativas="$2" p rodada
    local -a candidatos
    IFS='|' read -r -a candidatos <<< "$alternativas"
    for rodada in 1 2; do
        for p in "${candidatos[@]}"; do
            ferramenta_presente "$c" && return 0
            if pacote_instalado "$p"; then continue; fi
            prep_comando repositorio_tem "$p"
            repositorio_tem "$p" || continue
            echo "[INFO] Pacote confirmado no catálogo: $p"
            instalar_requisitos "$p" && ferramenta_presente "$c" && return 0
        done
        [ "$rodada" = 1 ] && [ "${PREP_INDICES_TENTADOS:-0}" = 0 ] || break
        PREP_INDICES_TENTADOS=1
        atualizar_indices || echo '[AVISO] Índices não atualizados; usando catálogo disponível.'
    done
    ferramenta_presente "$c"
}
backup_preparacao_inicial() {
    muda_motor_recuperacao initial "$USUARIO_REAL"
}
consultar_backup_preparacao() {
    local acao="${1:-consultar}"
    case "$acao" in consultar|validar) ;; *) return 1;; esac
    if modo_recuperacao_atual; then echo '[AVISO] Em recovery, utilize a opção 9 para restaurar.'; return 0; fi
    rodar_root /bin/bash -c '
        set -e; export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C
        acao=$1
        estado=/var/lib/muda-ambientes
        base=/var/backups/muda-ambientes
        seguro() { [ -d "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %u -- "$1")" = 0 ] && [ -z "$(find "$1" -maxdepth 0 -perm /022 -print)" ]; }
        privado() { [ -f "$1" ] && [ ! -L "$1" ] && [ "$(stat -c %u -- "$1")" = 0 ] && [ -z "$(find "$1" -maxdepth 0 -perm /022 -print)" ]; }
        echo "[INFO] Nenhum backup é criado por esta opção."
        if ! seguro /var || ! seguro /var/lib; then
            echo "[ERRO] Diretório administrativo inseguro; nenhuma alteração realizada."; exit 1
        fi
        if [ ! -e "$estado" ] && [ ! -L "$estado" ]; then
            echo "[INFO] Nenhum ponto completo registrado foi identificado."
            echo "[INFO] Nenhuma validação gráfica pendente."
            [ "$acao" = consultar ]; exit $?
        fi
        if ! seguro "$estado"; then
            echo "[ERRO] Estado administrativo inseguro; nenhuma alteração realizada."; exit 1
        fi
        exec 7<"$estado"; flock -n 7 || { echo "[ERRO] Outra operação administrativa de recuperação está ativa."; exit 1; }
        ponto=""
        if seguro /var/backups && seguro "$base" && privado "$estado/ultimo-backup.txt"; then
            IFS= read -r ponto < "$estado/ultimo-backup.txt" || true
        fi
        if [ -n "$ponto" ] && [ "${ponto%/*}" = "$base" ] && seguro "$ponto" && privado "$ponto/.completo"; then
            printf "[INFO] Ponto de recuperação registrado: %s\n" "$ponto"
        else
            echo "[INFO] Nenhum ponto completo registrado foi identificado."
        fi
        if [ -e "$estado/reboot-bloqueado" ] || [ -L "$estado/reboot-bloqueado" ]; then
            echo "[AVISO] Instalação incompleta. Validação gráfica não autorizada; consulte os registros."; [ "$acao" = consultar ]; exit $?
        fi
        if [ ! -e "$estado/aguarda-validacao-grafica" ] && [ ! -L "$estado/aguarda-validacao-grafica" ]; then
            echo "[INFO] Nenhuma validação gráfica pendente."; exit 0
        fi
        if [ "$acao" = consultar ]; then
            echo "[INFO] Validação gráfica pendente."; exit 0
        fi
        privado "$estado/aguarda-validacao-grafica" || { echo "[ERRO] Marcador de validação inseguro."; exit 1; }
        rm -f -- "$estado/aguarda-validacao-grafica"
        echo "[OK] Ambiente confirmado. O próximo backup será criado somente na preparação inicial."
    ' muda-validacao-grafica "$acao"
}
ui_consulta_backup_capturar() {
    local rc
    if [ -n "${REL_EXEC_REGISTRO:-}" ]; then
        exec 5> >(rel_usuario tee -a "$LOG_FILE" "$REL_EXEC_REGISTRO" 9<&- >/dev/null)
    else
        exec 5> >(rel_usuario tee -a "$LOG_FILE" 9<&- >/dev/null)
    fi
    local captura_pid=$!
    local PREP_SEM_PROMPT=1
    "$@" >&5 2>&1; rc=$?
    if [ "$rc" -eq 0 ]; then printf '[OK] Consulta concluída.\n' >&5
    else printf '[ERRO] Operação retornou código %s.\n' "$rc" >&5; fi
    exec 5>&-
    if wait "$captura_pid" 2>/dev/null && [ -n "${REL_EXEC_REGISTRO:-}" ]; then REL_EXEC_CAPTURA_OK=1; fi
    return "$rc"
}

deletar_backup_anterior() {
    muda_motor_recuperacao prune "$USUARIO_REAL"
}
rollback_offline() {
    muda_motor_recuperacao restore "$USUARIO_REAL"
}
varrer_ferramentas() {
    if modo_recuperacao_atual; then echo '[AVISO] Modo recovery: não serão instaladas ferramentas. Use a opção 9.'; return 0; fi
    [ "${PREP_INVENTARIO:-0}" = 1 ] || detectar_gerenciador || return 1
    local c pacote falhas=0
    echo "[INFO] Init ativo: $(detectar_init_real)"
    if [ "${PREP_INVENTARIO:-0}" != 1 ]; then
        local PREP_INDICES_TENTADOS=0
        preparar_motor_recuperacao || falhas=1
    fi
    for c in nmcli ip iw rfkill systemctl rc-status rc-update sv service initctl s6-rc dinitctl; do
        if command -v "$c" >/dev/null 2>&1; then echo "[OK] Utilitário detectado: $c"; else echo "[INFO] Utilitário não presente (não obrigatório): $c"; fi
    done
    if command -v nmcli >/dev/null 2>&1; then prep_comando nmcli -w 5 -t -f DEVICE,TYPE,STATE device status; nmcli -w 5 -t -f DEVICE,TYPE,STATE device status 2>/dev/null || echo '[AVISO] NetworkManager não respondeu à consulta.'; fi
    if command -v ip >/dev/null 2>&1; then prep_comando ip -brief link; ip -brief link 2>/dev/null || true; fi
    if [ -d /run/systemd/system ]; then
        for c in NetworkManager systemd-networkd wpa_supplicant display-manager; do
            prep_comando systemctl is-active "$c"
            echo "[INFO] Serviço $c: $(systemctl is-active "$c" 2>/dev/null || true) / $(systemctl is-enabled "$c" 2>/dev/null || true)"
        done
    fi
    [ "$falhas" -eq 0 ]
}
modo_recuperacao_atual() {
    if [ -d /run/systemd/system ] && { systemctl is-active --quiet rescue.target || systemctl is-active --quiet emergency.target; }; then return 0; fi
    case " $(cat /proc/cmdline 2>/dev/null) " in *' recovery '*|*' single '*|*' systemd.unit=rescue.target '*|*' systemd.unit=emergency.target '*|*' 1 '*) return 0;; esac
    return 1
}
PREP_ANIM_PID=''
PREP_INICIO=0
prep_terminal_animado() {
    [ -t 3 ] && [ -n "${TERM:-}" ] && [ "${TERM:-}" != dumb ]
}
prep_barra() {
    local animado=0 linha
    if prep_terminal_animado; then animado=1; fi
    linha=$(prep_barra_linha "$1" "$2" "${3:- }" "${4:-0}" "$animado" "${5:--}" 3>&1)
    if [ "$animado" -eq 1 ]; then
        printf '\r%s' "$linha" >&3
    else
        printf '%s\n' "$linha" >&3
    fi
}
prep_campo() {
    local texto="$1" limite="$2" ui_parte ui_resto ui_padding
    ui_dividir_texto "$texto" "$limite"
    if [ -n "$ui_resto" ] && [ "$limite" -gt 3 ]; then
        ui_dividir_texto "$texto" "$((limite-3))"
        printf '%s...%*s' "$ui_parte" "$ui_padding" '' >&3
    else
        printf '%s%*s' "$ui_parte" "$ui_padding" '' >&3
    fi
}
prep_barra_linha() {
    local pct="$1" mensagem="$2" marca="${3:- }" quadro="${4:-0}" animado="${5:-0}" comando="${6:--}"
    local decorrido largura barras cheio vazio preenchido restante pos cor inicio fim tempo espaco etapa_w cmd_w
    local LC_ALL="${UI_UTF8_LOCALE:-C.UTF-8}"
    largura=$(ui_rel_largura)
    decorrido=$((SECONDS-PREP_INICIO)); [ "$decorrido" -ge 0 ] || decorrido=0
    printf -v tempo '%3d%% %s %ss' "$pct" "$marca" "$decorrido"
    if [ "$largura" -lt 40 ]; then
        ui_cor 226; printf '█ ' >&3; ui_reset_cor
        prep_campo "${tempo} CMD:${comando}" "$((largura-4))"
        ui_cor 226; printf ' █' >&3; ui_reset_cor
        return 0
    fi
    barras=$((largura/6)); [ "$barras" -le 32 ] || barras=32
    espaco=$((largura-6-barras-${#tempo}-1-3-8))
    if [ "$espaco" -lt 10 ]; then barras=4; espaco=$((largura-6-barras-${#tempo}-1-3-8)); fi
    if [ "$espaco" -lt 2 ]; then
        ui_cor 226; printf '█ ' >&3; ui_reset_cor
        prep_campo "$tempo CMD:$comando" "$((largura-4))"
        ui_cor 226; printf ' █' >&3; ui_reset_cor
        return 0
    fi
    etapa_w=$((espaco/2)); cmd_w=$((espaco-etapa_w))
    local etapa_medida cmd_medida
    etapa_medida=$(ui_medir_texto "$mensagem"); cmd_medida=$(ui_medir_texto "$comando")
    if [ "$etapa_medida" -lt "$etapa_w" ]; then
        etapa_w=$etapa_medida; [ "$etapa_w" -ge 1 ] || etapa_w=1
        cmd_w=$((espaco-etapa_w))
    elif [ "$cmd_medida" -lt "$cmd_w" ]; then
        cmd_w=$cmd_medida; [ "$cmd_w" -ge 1 ] || cmd_w=1
        etapa_w=$((espaco-cmd_w))
    fi
    cheio=$((barras*pct/100)); vazio=$((barras-cheio))
    printf -v preenchido '%*s' "$cheio" ''; preenchido=${preenchido// /█}
    printf -v restante '%*s' "$vazio" ''; restante=${restante// /░}
    ui_cor 226; printf '█ [' >&3; ui_reset_cor
    ui_cor 82; printf '%s' "$preenchido" >&3; ui_reset_cor
    if [ "$vazio" -gt 0 ] && [ "$marca" != '+' ] && [ "$marca" != '!' ] && [ "$animado" -eq 1 ]; then
        pos=$((quadro%vazio)); inicio=${restante:0:pos}; fim=${restante:pos+1}
        ui_cor 214; printf '%s' "$inicio" >&3; ui_reset_cor
        ui_cor 226; printf '▓' >&3; ui_reset_cor
        ui_cor 214; printf '%s' "$fim" >&3; ui_reset_cor
    else
        ui_cor 214; printf '%s' "$restante" >&3; ui_reset_cor
    fi
    ui_cor 226; printf ']' >&3; ui_reset_cor
    cor=39; case "$marca" in '!') cor=196;; '+') cor=82;; esac
    ui_exec_cor_valor "$cor"; printf ' %s' "$tempo" >&3; ui_reset_cor
    printf ' | ' >&3; prep_campo "$mensagem" "$etapa_w"
    ui_rotulo; printf ' | CMD: ' >&3; ui_reset_cor
    ui_exec_cor_valor 39; prep_campo "$comando" "$cmd_w"; ui_reset_cor
    ui_cor 226; printf ' █' >&3; ui_reset_cor
}
prep_nova_linha() { if prep_terminal_animado; then printf '\n' >&3; fi; return 0; }
prep_parar_animacao() {
    if [ -n "${PREP_ANIM_PID:-}" ]; then
        kill -TERM "$PREP_ANIM_PID" 2>/dev/null || true
        wait "$PREP_ANIM_PID" 2>/dev/null || true
        PREP_ANIM_PID=''
    fi
}
prep_animar() {
    local pct="$1" mensagem="$2" comando="$3" limite="${4:-$1}" i=0 marca detalhe registro atual p candidato cmd_registro feitos total
    atual=$pct; detalhe=$mensagem
    trap 'exit 0' TERM INT HUP
    while :; do
        case $((i%4)) in 0) marca='|';; 1) marca='/';; 2) marca='-';; 3) marca='\';; esac
        if [ "$mensagem" = 'Ferramentas do programa' ] && [ -r "${PREP_LOG:-}" ]; then
            registro=$(LC_ALL=C awk '/^\[INFO\] Preparação: Ferramentas do programa$/ {p=""} /^\[INFO\] Progresso ferramentas: [0-9]+\/[0-9]+$/ {p=$4} END {print p}' "$PREP_LOG")
            feitos=${registro%/*}; total=${registro#*/}
            case "$feitos:$total" in ''|:*|*:|*[!0-9:]*) ;; *)
                if [ "$total" -gt 0 ] && [ "$feitos" -le "$total" ]; then
                    candidato=$((pct+(limite-pct)*feitos/total)); [ "$candidato" -le "$atual" ] || atual=$candidato
                    detalhe="Ferramentas: $feitos/$total verificadas"
                fi;; esac
        fi
        if [ "$mensagem" = 'Backup local compactado' ] && [ -r "${PREP_LOG:-}" ]; then
            registro=$(tail -n 100 -- "$PREP_LOG" 2>/dev/null | grep -E '^\[(INFO|OK|BACKUP)\] (Aguardando atualização de pacotes liberar:|APT/DPKG livre;|Copiando arquivos de sistema,|Backup: estimando espaço necessário|Ponto anterior preservado|Progresso backup:|Backup local registrado:|Backup: ocupação)' | tail -n 1)
            case "$registro" in
                '[INFO] Aguardando atualização de pacotes liberar:'*) detalhe='Aguardando APT/DPKG';;
                '[OK] APT/DPKG livre;'*) detalhe='APT/DPKG livre';;
                '[INFO] Backup: estimando espaço necessário'*) detalhe='Estimando tamanho da origem';;
                '[BACKUP] Copiando arquivos de sistema,'*) detalhe='Compactando arquivos';;
                '[INFO] Progresso backup: compactacao '*)
                    p=${registro#*compactacao }; p=${p%% *}; detalhe="TAR/Zstd: ${registro#*compactacao }"
                    case "${p%%%}" in ''|*[!0-9]*) ;; *) candidato=$((35+${p%%%}*60/100)); [ "$candidato" -le "$atual" ] || atual=$candidato;; esac;;
                '[INFO] Progresso backup: copia concluida.'*) atual=96; detalhe='Compactacao concluida; metadados';;
                '[BACKUP] Ponto anterior preservado'*) atual=97; detalhe='Backup anterior preservado';;
                '[OK] Backup local registrado:'*) atual=97; detalhe='Backup local registrado';;
                '[INFO] Backup: ocupação'*) [ "$atual" -lt 97 ] || { atual=98; detalhe='Medindo ocupacao do disco'; };;
            esac
        fi
        if [ -r "${PREP_LOG:-}" ]; then
            cmd_registro=$(tail -n 150 -- "$PREP_LOG" 2>/dev/null | LC_ALL=C awk '/^\[INFO\] Preparação: / {c=""} /^\[COMANDO\] / {c=substr($0,11)} END {print c}')
            [ -z "$cmd_registro" ] || comando=$cmd_registro
        fi
        prep_barra "$atual" "$detalhe" "$marca" "$i" "$comando"
        i=$((i+1)); sleep 0.25
    done
}
prep_etapa() {
    local anterior="$1" concluido="$2" nome="$3" rc
    shift 3
    local PREP_RASTREAR=1 funcao="$1"
    printf '[INFO] Preparação: %s\n' "$nome"
    prep_comando "$@"
    prep_barra "$anterior" "$nome" '>' 0 "$funcao"
    if prep_terminal_animado; then
        (prep_animar "$anterior" "$nome" "$funcao" "$concluido") </dev/null >/dev/null 2>&1 4>&- 9<&- &
        PREP_ANIM_PID=$!
    fi
    "$@"; rc=$?
    prep_parar_animacao
    if [ "$rc" -ne 0 ]; then
        printf '[ERRO] Preparação: %s falhou (código %s).\n' "$nome" "$rc"
        local falha_pct="$anterior" p feitos total
        if [ "$nome" = 'Ferramentas do programa' ] && [ -r "$PREP_LOG" ]; then
            p=$(LC_ALL=C awk '/^\[INFO\] Progresso ferramentas: [0-9]+\/[0-9]+$/ {p=$4} END {print p}' "$PREP_LOG")
            feitos=${p%/*}; total=${p#*/}
            case "$feitos:$total" in ''|:*|*:|*[!0-9:]*) ;; *)
                if [ "$total" -gt 0 ] && [ "$feitos" -le "$total" ]; then falha_pct=$((anterior+(concluido-anterior)*feitos/total)); fi;; esac
        fi
        if [ "$nome" = 'Backup local compactado' ] && [ -r "$PREP_LOG" ]; then
            p=$(LC_ALL=C awk '/^\[INFO\] Preparação: Backup local compactado$/ {p=0} /^\[INFO\] Progresso backup: compactacao / {v=$5; sub(/%.*/,"",v); if(v+0>p) p=v+0} END{print p+0}' "$PREP_LOG")
            case "$p" in ''|*[!0-9]*) ;; *) [ "$p" -le 100 ] || p=100; falha_pct=$((35+p*60/100));; esac
        fi
        if [ "$nome" = 'Backup local compactado' ] && [ -r "$PREP_LOG" ]; then
            if grep -q '^\[OK\] Backup local registrado:' "$PREP_LOG"; then falha_pct=98
            elif grep -q '^\[INFO\] Progresso backup: copia concluida\.' "$PREP_LOG"; then falha_pct=96
            fi
        fi
        prep_barra "$falha_pct" "Falha: $nome" '!' 0 "$funcao"
        return "$rc"
    fi
    printf '[OK] Preparação: %s concluída.\n' "$nome"
    prep_barra "$concluido" "$nome - OK" '+' 0 "$funcao"
    return 0
}
prep_inicializar() {
    investigar_ambiente || return 1
    if ! ferramenta_presente flock; then
        if modo_recuperacao_atual; then return 1; fi
        autenticar_instalacao || return 1
        ui_mensagem_painel "$(printf '[INFO] Preparando ferramenta de bloqueio necessária: flock.\n')"
        local PREP_RASTREAR=1 PREP_SEM_PROMPT=1 PREP_INDICES_TENTADOS=0
        { detectar_gerenciador && preparar_uma_ferramenta flock "$(pacote_ferramenta flock)"; } 2>&1 | rel_usuario tee -a "$PREP_LOG" | ui_saida_avulsa_painel
        local -a estados=("${PIPESTATUS[@]}")
        [ "${estados[0]}" = 0 ] && [ "${estados[1]}" = 0 ] || return 1
    fi
    adquirir_bloqueio || return 1
}
preparacao_inicial_conteudo() {
    trap 'prep_parar_animacao' EXIT
    trap 'prep_parar_animacao; exit 130' INT
    trap 'prep_parar_animacao; exit 143' TERM HUP
    local PREP_INDICES_TENTADOS=0 PREP_INVENTARIO=1 PREP_SEM_PROMPT=1 falhas=0
    local det=10 aut=15 ferr=25 inv=35
    if [ "$PREP_MODO" = SEM_BACKUP ]; then det=20; aut=30; ferr=80; inv=95; fi
    echo "[INFO] Início da preparação: $(date '+%Y-%m-%d %H:%M:%S')"
    echo "[INFO] Modo da preparação: $PREP_MODO"
    echo "[OK] Identificação do usuário, diretórios e bloqueio: $USUARIO_REAL"
    echo "[INFO] Relatórios: $PREP_PASTA"
    case "$PREP_MODO" in
        SEM_BACKUP) echo '[INFO] Backup nesta preparação: PULADO por escolha do usuário; pontos anteriores não alterados.';;
        RECOVERY) echo '[INFO] Backup nesta preparação: Não executado em modo recovery.';;
        *) echo '[INFO] Backup nesta preparação: Não concluído.';;
    esac
    if modo_recuperacao_atual; then
        echo '[AVISO] Modo de recuperação: nenhuma instalação ou cópia nova.'
        echo '[INFO] Use a opção 9 ou bash muda-amb.sh --restaurar no prompt root.'
        return 0
    fi
    prep_etapa 5 "$det" 'Detectando sistema' detectar_gerenciador || return 1
    echo "[INFO] Gerenciador da preparação: $PKG_MGR"
    if [ "${PREP_AUTH_OK:-0}" != 1 ]; then
        echo '[ERRO] Sem autorização administrativa. Dependências ausentes não poderão ser instaladas; backup não será criado.'
        prep_barra "$aut" 'Autenticacao indisponivel' '!' 0 'sudo -v'
        falhas=1
    elif [ "${PREP_AUTH_NECESSARIA:-1}" = 0 ]; then
        echo '[OK] Privilégios administrativos dispensados: ferramentas presentes e backup pulado.'
        prep_barra "$aut" 'Sudo dispensado' '+' 0 'command -v'
    else
        echo '[OK] Autorização administrativa confirmada.'
        prep_barra "$aut" 'Autenticacao concluida' '+' 0 'sudo -v / sudo -n -v'
    fi
    prep_etapa "$aut" "$ferr" 'Ferramentas do programa' preparar_motor_recuperacao || falhas=1
    prep_etapa "$ferr" "$inv" 'Inventario de ferramentas e rede' varrer_ferramentas || falhas=1
    [ "$falhas" = 0 ] || { echo '[ERRO] Preparação de ferramentas incompleta; nenhum novo backup iniciado.'; return 1; }
    if [ "$PREP_MODO" = COMPLETA ]; then
        prep_etapa 35 98 'Backup local compactado' backup_preparacao_inicial || return 1
        echo '[OK] Etapa de backup concluída.'
    else
        prep_barra 97 'Backup pulado pelo usuario' '+' 0 'Nenhuma copia executada'
    fi
    echo "[OK] Preparação inicial concluída: $(date '+%Y-%m-%d %H:%M:%S')"
}
backup_automatico_silencioso() {
    local rc gravacao inicio fim modo_legivel pkg
    inicio=${PREP_DATA_INICIO:-$(date '+%Y-%m-%d %H:%M:%S')}
    case "$PREP_MODO" in SEM_BACKUP) modo_legivel='Sem backup — preparação de ferramentas';; RECOVERY) modo_legivel='Modo de recuperação';; *) modo_legivel='Preparação completa';; esac
    preparacao_inicial_conteudo 2>&1 | rel_usuario tee -a "$PREP_LOG" 9<&- >/dev/null
    local -a retorno=("${PIPESTATUS[@]}")
    rc=${retorno[0]}; gravacao=${retorno[1]}
    [ "$gravacao" = 0 ] || rc=1
    fim=$(date '+%Y-%m-%d %H:%M:%S')
    pkg=$(LC_ALL=C awk '/^\[INFO\] Gerenciador da preparação: / {sub(/^.*: /, ""); p=$0} END {print p}' "$PREP_LOG")
    [ "$rc" -ne 0 ] || prep_barra 99 'Gerando relatorios' '>' 0 'awk (TXT HTML CSV JSON)'
    PREP_REL_OK=0
    if [ "$gravacao" = 0 ] && PKG_MGR="$pkg" gerar_relatorios_execucao "$PREP_PASTA" "$PREP_LOG" 0 "$modo_legivel" "$inicio" "$fim" "$rc"; then PREP_REL_OK=1; fi
    if [ "$rc" -eq 0 ] && [ "$PREP_REL_OK" = 1 ]; then
        PREPARACAO_OK=1
        if [ "$PREP_MODO" = SEM_BACKUP ]; then prep_barra 100 'Concluida sem backup' '+' 0 'Relatorios gravados'
        elif [ "$PREP_MODO" = RECOVERY ]; then prep_barra 100 'Recovery: consulta local' '+' 0 'Relatorios gravados'
        else prep_barra 100 'Preparacao concluida' '+' 0 'Relatorios gravados'; fi
        prep_nova_linha
    else
        PREPARACAO_OK=0
        prep_nova_linha
        if [ "$gravacao" -ne 0 ]; then ui_linha '[ERRO] Falha na gravação do LOG de preparação.'; fi
        [ "$PREP_REL_OK" = 1 ] || ui_linha '[ERRO] Relatórios da preparação incompletos.'
        ui_linha 'Preparação incompleta. Consulte a opção 13 para detalhes.'
    fi
    ui_linha ''; ui_linha_cheia; printf '\n' >&3
    if [ "$PREPARACAO_OK" = 1 ]; then ui_prep_resumo "$modo_legivel — concluída" 82
    else ui_prep_resumo 'Preparação incompleta — consulte a opção 13' 196; fi
    return 0
}
corrigir_sessoes_duplicadas() {
    if modo_recuperacao_atual; then echo '[ERRO] Use a recuperação offline no modo recovery.'; return 1; fi
    detectar_gerenciador || return 1
    rodar_root mkdir -p /var/lib/muda-ambientes || return 1
    rodar_root touch /var/lib/muda-ambientes/aguarda-validacao-grafica || return 1
    limpar_sessoes_duplicadas
}
preparar_reboot_relatorio() {
    if [ -e /var/lib/muda-ambientes/reboot-bloqueado ] || [ -e /var/lib/muda-ambientes/rollback-em-andamento ]; then echo '[ERRO] Instalação incompleta. Reboot bloqueado.'; return 1; fi
    sync || return 1
    echo '[INFO] Preparação do reboot concluída. A solicitação depende da confirmação no rodapé e da gravação dos relatórios; este registro não confirma a reinicialização.'
}
executar_reboot() {
    if [ -e /var/lib/muda-ambientes/reboot-bloqueado ] || [ -e /var/lib/muda-ambientes/rollback-em-andamento ]; then echo '[ERRO] Instalação incompleta. Reboot bloqueado.'; return 1; fi
    sync && rodar_root reboot
}
abrir_documentacao() {
    local url='https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/MUDA-AMB_Manual_Atualizado.pdf'
    local disp="${DISPLAY:-$SESSAO_DISPLAY}" way="${WAYLAND_DISPLAY:-$SESSAO_WAYLAND}"
    local abridor pid motivo='Nenhum navegador ou abridor de links disponível.'
    local -a ambiente=() comando=()
    [ -z "$disp" ] || ambiente+=("DISPLAY=$disp")
    [ -z "$way" ] || ambiente+=("WAYLAND_DISPLAY=$way")
    [ -z "${XAUTHORITY:-$SESSAO_XAUTHORITY}" ] || ambiente+=("XAUTHORITY=${XAUTHORITY:-$SESSAO_XAUTHORITY}")
    [ -z "${XDG_RUNTIME_DIR:-$SESSAO_RUNTIME}" ] || ambiente+=("XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-$SESSAO_RUNTIME}")
    [ -z "${DBUS_SESSION_BUS_ADDRESS:-$SESSAO_DBUS}" ] || ambiente+=("DBUS_SESSION_BUS_ADDRESS=${DBUS_SESSION_BUS_ADDRESS:-$SESSAO_DBUS}")
    if [ -z "$disp$way" ] || [ "$USUARIO_REAL" = root ]; then motivo='Sessão gráfica de usuário comum não identificada.'
    else
        for abridor in xdg-open gio firefox firefox-esr chromium chromium-browser google-chrome brave-browser vivaldi; do
            command -v "$abridor" >/dev/null 2>&1 || continue
            if [ "$abridor" = gio ]; then comando=(gio open "$url"); else comando=("$abridor" "$url"); fi
            (exec 9<&- 3>&- 4>&-; rel_usuario env "${ambiente[@]}" "${comando[@]}") </dev/null >/dev/null 2>&1 &
            pid=$!; sleep 0.3
            if kill -0 "$pid" 2>/dev/null; then disown "$pid" 2>/dev/null || true; return 0
            elif wait "$pid"; then return 0; fi
            motivo='O aplicativo de abertura retornou erro.'
        done
    fi
    local rel_largura exec_col_rotulo=0 exec_col_valor=0 exec_primeira_secao=1 escolha
    rel_largura=$(ui_rel_largura); ui_exec_dimensionar 28
    ui_rel_borda; ui_rel_linha 'DOCUMENTAÇÃO DO PROGRAMA' titulo
    ui_exec_secao 'ABERTURA DO MANUAL'
    ui_exec_campo 'Resultado' "$motivo" 226
    ui_exec_campo 'Endereço do manual' "$url"
    ui_exec_divisoria fechar; ui_exec_span '[0] Voltar ao menu principal' opcoes
    ui_rodape_interno 'Escolha / 0 - Voltar ao menu:' simples
    local rodape_pronto=1
    while :; do
        ui_escolher 'Escolha / 0 - Voltar ao menu:' escolha "$rodape_pronto" || return 1
        rodape_pronto=0
        case "$escolha" in 0|x|X) return 1;; esac
    done
}
ui_ampliar_terminal
UI_LARGURA_ATUAL=''; UI_LARGURA_ATUAL=$(ui_rel_largura)
ui_topo_tela
ui_cabecalho
PREP_INICIO=$SECONDS
PREP_DATA_INICIO=$(date '+%Y-%m-%d %H:%M:%S')
trap cleanup_trap INT TERM
trap cleanup_normal EXIT
printf '\n' >&3
ui_preparacao_informativa || exit 0
PREP_INICIO=$SECONDS
PREP_DATA_INICIO=$(date '+%Y-%m-%d %H:%M:%S')
printf '\n' >&3
prep_inicializar; PREP_INIT_RC=$?
if [ "$PREP_INIT_RC" -ne 0 ]; then
    printf '\n' >&3; ui_linha_cheia
    ui_linha '[ERRO] Inicialização não concluída.'
    ui_linha_cheia
    exit 1
fi
PREP_AUTH_OK=0
PREP_AUTH_NECESSARIA=0
case "$PREP_MODO" in
    SEM_BACKUP) PREP_MODO_TELA='PULAR PREPARAÇÃO — SEM BACKUP | Ferramentas e inventário';;
    RECOVERY) PREP_MODO_TELA='RECOVERY — consulta local, sem instalação e sem backup';;
    *) PREP_MODO_TELA='PREPARAÇÃO COMPLETA — ferramentas, inventário e backup';;
esac
if preparacao_requer_autorizacao; then
    PREP_AUTH_NECESSARIA=1
    if autenticar_instalacao; then PREP_AUTH_OK=1; fi
else PREP_AUTH_OK=1; fi
printf '\n' >&3
ui_linha_cheia
ui_titulo_bloco_simples 'PREPARAÇÃO DO AMBIENTE — PROGRESSO POR ETAPAS'
ui_linha_centralizada_azul "$PREP_MODO_TELA"
ui_linha ''
prep_barra 5 'Ambiente identificado' '+' 0 'investigar_ambiente'
exec 1> >(rel_usuario tee -a "$LOG_FILE" 9<&-) 2>&1
backup_automatico_silencioso
while true; do
    ui_ajustar_largura_reducao
    ui_topo_tela
    ui_cabecalho
    ui_menu
    while :; do
        ui_escolher 'Escolha [0-16] / 0 - Sair:' opcao || exit 0
        case "$opcao" in 0|1|2|3|4|5|6|7|8|9|10|11|12|13|14|15|16) break;; esac
        ui_mensagem_painel '[AVISO] Escolha uma opção entre 0 e 16.'
    done
    case "$opcao" in
        1) ui_executar_ambiente_relatorio 1 LXQt "Trocar para LXQt" executar_lxqt_independente ;;
        2) ui_executar_ambiente_relatorio 2 GNOME "Trocar para GNOME" executar_gnome_independente ;;
        3) ui_executar_ambiente_relatorio 3 KDE "Trocar para KDE Plasma" executar_kde_independente ;;
        4) ui_executar_ambiente_relatorio 4 Cinnamon "Trocar para Cinnamon" executar_cinnamon_independente ;;
        5) ui_executar_ambiente_relatorio 5 XFCE "Trocar para XFCE" executar_xfce_independente ;;
        6) ui_executar_ambiente_relatorio 6 MATE "Trocar para MATE" executar_mate_independente ;;
        7) ui_executar_ambiente_relatorio 7 "Corrigir Duplicadas" "Corrigir Duplicadas" corrigir_sessoes_duplicadas ;;
        8) ui_executar_ambiente_relatorio 8 "Consultar backup" "Consultar backup da preparação" consultar_backup_preparacao ;;
        9) ui_executar_ambiente_relatorio 9 "Rollback sem internet" "Rollback sem internet" rollback_offline ;;
        10) ui_executar_ambiente_relatorio 10 "Varredura pré-execução" "Varredura pré-execução" varrer_ferramentas ;;
        11) verificar_log_outra_aba ;;
        12) abrir_documentacao || true ;;
        13) verificar_log_tela ;;
        14) ui_executar_ambiente_relatorio 14 "Deletar backup anterior" "Deletar backup anterior" deletar_backup_anterior ;;
        15) ui_executar_ambiente_relatorio 15 "Reboot do Sistema" "Reboot do Sistema" executar_reboot ;;
        16) ui_guia_login ;;
        0) ui_encerrar_mensagem; exit 0 ;;
        *) ui_mensagem_painel "[ERRO] Opção inválida! Digite um número entre 0 e 16." ;;
    esac
done
