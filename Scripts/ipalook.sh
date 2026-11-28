#!/bin/sh
# Entrada POSIX: mantém o motor Bash original, inclusive quando chamado por sh/ksh.
if [ -z "${BASH_VERSION-}" ] || case $- in *p*) false;; *) true;; esac; then
    if [ -x /bin/bash ]; then exec /bin/bash -p -- "$0" "$@"; fi
    if [ -x /usr/bin/bash ]; then exec /usr/bin/bash -p -- "$0" "$@"; fi
    printf '%s\n' 'IP-A Look requer Bash instalado para executar o motor de coleta.' >&2
    exit 1
fi
# =============================================================================
#  IP-A Look - Painel colorido com a saída do comando "ip a"
#  Requisitos : bash 3.x+ e o comando "ip" (pacote iproute2)
#  Uso        : ./IP-A_Look.sh   (terminal com pelo menos 116 colunas)
#  Observação : só lê a saída de "ip a"; nenhum valor é inventado.
# =============================================================================

# Ambiente previsível; não importa funções nem BASH_ENV na execução direta.
set -f
umask 077
VERSION=1.0.0
if [ "${1:-}" = --version ]; then printf "IP A Look %s\n" "$VERSION"; exit 0; fi
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
unset BASH_ENV ENV CDPATH GLOBIGNORE TERMINFO TERMINFO_DIRS TERMCAP
IFS=$' \t\n'
if locale -a 2>/dev/null | grep -Eiq '^C\.(utf8|utf-8)$'; then export LC_ALL=C.UTF-8; fi
# O painel não necessita de privilégios administrativos.
if [ "$EUID" -eq 0 ]; then
    printf '%s\n' 'Erro: execute o painel como usuario comum, sem sudo.' >&2
    exit 1
fi
# Não reutilizar valores de arrays eventualmente herdados do ambiente.
unset I_EXTRA I_IDX I_NAME I_PAR I_FLG I_MTU I_QD I_MAS I_ST I_GRP I_QL I_MODE I_AC I_AF I_LT I_MAC I_BRD I_PEER I_NSID I_NS I_ALT I_ALI A_FAM A_ADDR A_PFX A_PEER A_BRD A_MET A_SCOPE A_LBL A_ATT A_VAL A_PRF P_L P_N P_R P_TEXT P_COLOR FLN


# Identificacao sem executar o conteudo de arquivos de distribuicao.
DIST_ID=unknown; DIST_LIKE=''; DIST_NAME='Linux'; DIST_VERSION=''; KERNEL='desconhecido'; ARCH='desconhecida'
if [ -r /etc/os-release ]; then release=/etc/os-release
elif [ -r /usr/lib/os-release ]; then release=/usr/lib/os-release
else release=''; fi
if [ -n "$release" ]; then
 while IFS='=' read -r key val; do
  val=${val#\"}; val=${val%\"}; val=${val#\'}; val=${val%\'}
  # Somente caracteres imprimiveis, sem interpretar escapes ou codigo.
  case "$val" in *[![:print:]]*) val=desconhecido;; esac
  case "$key" in ID) DIST_ID=$val;; ID_LIKE) DIST_LIKE=$val;; PRETTY_NAME) DIST_NAME=$val;; VERSION_ID) DIST_VERSION=$val;; esac
 done < "$release"
else
 for item in alpine:alpine-release slackware:slackware-version arch:arch-release debian:debian_version fedora:fedora-release rhel:redhat-release opensuse:SuSE-release; do
  if [ -r "/etc/${item#*:}" ]; then DIST_ID=${item%%:*}; DIST_NAME=$DIST_ID; break; fi
 done
fi
PM=''
case " $DIST_ID $DIST_LIKE " in
 *' debian '*|*' ubuntu '*) PM=apt-get;;
 *' fedora '*|*' rhel '*|*' centos '*) PM=dnf; type -P dnf >/dev/null || PM=yum;;
 *' arch '*) PM=pacman;;
 *' opensuse'*|*' suse '*) PM=zypper;;
 *' slackware '*) PM=slackpkg;;
 *' alpine '*) PM=apk;;
esac
if [ -z "$PM" ] || ! type -P "$PM" >/dev/null; then
 PM=''; count=0
 for candidate in apt-get dnf yum pacman zypper slackpkg apk; do
  if type -P "$candidate" >/dev/null; then
   [ "$candidate" = yum ] && type -P dnf >/dev/null && continue
   PM=$candidate; count=$((count+1))
  fi
 done
 [ "$count" = 1 ] || PM=''
fi
installed() {
 case "$PM" in
 apt-get) [ "$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null)" = 'install ok installed' ];;
 dnf|yum|zypper) rpm -q "$1" >/dev/null 2>&1;;
 pacman) pacman -Q "$1" >/dev/null 2>&1;;
 apk) apk info -e "$1" >/dev/null 2>&1;;
 slackpkg) (set +f; for f in /var/log/packages/"$1"-* /var/lib/pkgtools/packages/"$1"-*; do [ -f "$f" ] || continue; b=${f##*/}; b=${b%-*}; b=${b%-*}; b=${b%-*}; [ "$b" = "$1" ] && exit 0; done; exit 1);;
 *) return 1;; esac
}
ensure() {
 local tool=$1 pkg=$2 bin sudo_bin pm_bin
 type -P "$tool" >/dev/null && return 0
 printf '[AVISO] Dependencia ausente: %s\n' "$tool" >&2
 [ -n "$PM" ] && [ -n "$pkg" ] || return 1
 if installed "$pkg"; then printf '[AVISO] %s instalado; verifique integridade/PATH.\n' "$pkg" >&2; return 1; fi
 sudo_bin=$(type -P sudo); pm_bin=$(type -P "$PM")
 [ -n "$sudo_bin" ] && [ -n "$pm_bin" ] && [ -t 0 ] || { printf '[AVISO] Instalacao requer sudo e terminal interativo.\n' >&2; return 1; }
 printf 'Instalar %s via %s (repositorios configurados)? [s/N] ' "$pkg" "$PM" >&2
 IFS= read -r consent || return 1
 case "$consent" in s|S|sim|SIM) ;; *) return 1;; esac
 "$sudo_bin" -k
 case "$PM" in
 apt-get) "$sudo_bin" "$pm_bin" install --no-install-recommends "$pkg";;
 dnf|yum) "$sudo_bin" "$pm_bin" install "$pkg";;
 pacman) "$sudo_bin" "$pm_bin" -S --needed "$pkg";;
 zypper) "$sudo_bin" "$pm_bin" install --no-recommends "$pkg";;
 slackpkg) "$sudo_bin" "$pm_bin" install "$pkg";;
 apk) "$sudo_bin" "$pm_bin" add "$pkg";;
 esac || printf '[AVISO] Falha na instalacao de %s.\n' "$pkg" >&2
 hash -r
 type -P "$tool" >/dev/null
}
IPPKG=iproute2; TPPKG=ncurses; LOCPKG=glibc
case "$PM" in
 apt-get) TPPKG=ncurses-bin; LOCPKG=libc-bin;;
 dnf|yum) IPPKG=iproute; LOCPKG=glibc-common;;
 zypper) TPPKG=ncurses-utils;;
 apk) IPPKG=iproute2; TPPKG=ncurses; LOCPKG='';;
esac
ensure ip "$IPPKG" || :
PYPKG=python3; case "$PM" in pacman|slackpkg) PYPKG=python;; esac
ensure python3 "$PYPKG" || :
 # less é opcional: o paginador interno não depende dele.
for tool in timeout head tr uname mkdir mktemp id; do ensure "$tool" coreutils || :; done
ensure tput "$TPPKG" || :
[ -n "$LOCPKG" ] && { ensure locale "$LOCPKG" || :; }
KERNEL=$(uname -r 2>/dev/null) || KERNEL=desconhecido
ARCH=$(uname -m 2>/dev/null) || ARCH=desconhecida

# Logs privados do usuário real; não seguir links no diretório de logs.
LOG_DIR=''; LOG_FILE=''; SESSION_DIR=''
cleanup_session() {
    if [ -n "$SESSION_DIR" ]; then
        rm -f -- "$SESSION_DIR/leitura.txt"
        rmdir -- "$SESSION_DIR" 2>/dev/null || :
    fi
}
trap cleanup_session EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
init_logs() {
 local account home_dir desktop owner
 account=$(id -un) || return 1
 if type -P getent >/dev/null; then
  home_dir=$(getent passwd "$account") || return 1
  IFS=: read -r _ _ _ _ _ home_dir _ <<< "$home_dir"
 else
  home_dir=$HOME
 fi
 case "$home_dir" in /*) ;; *) return 1;; esac
 [ -d "$home_dir" ] && [ -O "$home_dir" ] || return 1
 if [ -d "$home_dir/Área de trabalho" ]; then desktop="$home_dir/Área de trabalho"; else desktop="$home_dir/Desktop"; fi
 [ ! -L "$desktop" ] || return 1
 mkdir -p -- "$desktop" || return 1
 [ -O "$desktop" ] || return 1
 LOG_DIR="$desktop/IP A Logs"
 [ ! -L "$LOG_DIR" ] || { LOG_DIR=''; return 1; }
 mkdir -p -- "$LOG_DIR" || { LOG_DIR=''; return 1; }
 [ -d "$LOG_DIR" ] && [ -O "$LOG_DIR" ] && [ ! -L "$LOG_DIR" ] && chmod 700 -- "$LOG_DIR" || { LOG_DIR=''; return 1; }
}
save_log() {
 [ -n "$LOG_DIR" ] && [ ! -L "$LOG_DIR" ] && [ -O "$LOG_DIR" ] || return 1
 local py k x f menu=$1 title=$2
 [ -f "$LOG_FILE" ] && [ ! -L "$LOG_FILE" ] && [ -O "$LOG_FILE" ] || return 1
 py=$(type -P python3) || { printf '[AVISO] Python 3 ausente; exportação estruturada indisponível.\n' >&2; return 1; }
 {
 if [ "$menu" = 1 ] && [ "$READY" = 1 ]; then
 for ((k=1;k<=n;k++)); do
 printf '%s\0' I "${I_IDX[$k]}" "${I_NAME[$k]}" "${I_PAR[$k]}" "${I_FLG[$k]}" "${I_MTU[$k]}" "${I_QD[$k]}" "${I_MAS[$k]}" "${I_ST[$k]}" "${I_GRP[$k]}" "${I_QL[$k]}" "${I_MODE[$k]}" "${I_LT[$k]}" "${I_MAC[$k]}" "${I_BRD[$k]}" "${I_PEER[$k]}" "${I_NSID[$k]}" "${I_NS[$k]}" "${I_ALT[$k]}" "${I_ALI[$k]}"
 for ((x=I_AF[k];x<I_AF[k]+I_AC[k];x++)); do
 printf '%s\0' A "${I_IDX[$k]}" "${A_FAM[$x]}" "${A_ADDR[$x]}" "${A_PFX[$x]}" "${A_PEER[$x]}" "${A_BRD[$x]}" "${A_MET[$x]}" "${A_SCOPE[$x]}" "${A_LBL[$x]}" "${A_ATT[$x]}" "${A_VAL[$x]}" "${A_PRF[$x]}"
 done; done
 fi
 } | "$py" -I -c '
import sys, csv, json, html, pathlib, datetime, re
from urllib.parse import quote
p=pathlib.Path(sys.argv[1]); tokens=iter(sys.stdin.buffer.read().decode("utf-8", "replace").split("\0")[:-1]); interfaces=[]; rows=[]
keys="indice nome vinculo flags mtu qdisc master estado grupo fila modo tipo mac broadcast_link peer_link netns_id netns altname alias".split()
akeys="indice familia endereco prefixo peer broadcast metrica escopo rotulo atributos validade preferencia".split()
for kind in tokens:
    fields=keys if kind=="I" else akeys
    d=dict(zip(fields,[next(tokens) for _ in fields])); rows.append(dict(tipo_registro=kind,**d))
    if kind=="I": interfaces.append(dict(d,enderecos=[]))
    else: interfaces[-1]["enderecos"].append(d)
meta=dict(versao="1.0.0",menu=sys.argv[5],titulo=sys.argv[6],comando="ip a" if sys.argv[5]=="1" else "orientação didática",coleta=datetime.datetime.now(datetime.timezone.utc).isoformat(),kernel=sys.argv[2],arquitetura=sys.argv[3],distribuicao=sys.argv[4]); raw=re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", p.read_text(encoding="utf-8",errors="replace")); raw=re.sub(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]", "", raw); p.write_text(raw,encoding="utf-8"); lines=raw.splitlines()
with p.with_suffix(".json").open("x",encoding="utf-8") as f: json.dump(dict(ambiente=meta,interfaces=interfaces,saida_tela=raw,linhas_tela=lines),f,ensure_ascii=False,indent=2)
cols=list(dict.fromkeys(["tipo_registro","menu","titulo","linha","texto"]+keys+akeys))
with p.with_suffix(".csv").open("x",encoding="utf-8",newline="") as f:
    w=csv.DictWriter(f,fieldnames=cols); w.writeheader()
    for j,line in enumerate(lines,1): w.writerow(dict(tipo_registro="tela",menu=meta["menu"],titulo=meta["titulo"],linha=j,texto=("\x27"+line if line.lstrip().startswith(("=","+","-","@")) else line)))
    for r in rows: w.writerow({k:("\x27"+v if v.lstrip().startswith(("=","+","-","@")) else v) for k,v in r.items()})
e=html.escape
def value_class(k,v):
    if k=="estado": return {"UP":"up","DOWN":"down"}.get(v,"warn")
    if k=="familia": return "ipv6" if v=="IPv6" else "up"
    if k in ("mac","broadcast_link","peer_link"): return "mac"
    if k in ("endereco","prefixo"): return "up"
    return "value"
def table(d): return "<table>"+"".join("<tr><th>"+e(k.replace("_"," ").title())+"</th><td class="+("ipv6" if k in ("endereco","prefixo") and d.get("familia")=="IPv6" else value_class(k,v))+">"+e(str(v) or "—")+"</td></tr>" for k,v in d.items() if k!="enderecos")+"</table>"
body="<header><div class=brand><h1>IP A Look</h1></div><div class=eyebrow>INVENTÁRIO DE REDE / RELATÓRIO LOCAL</div><small>Autor: Everaldo Costa Silva | Licença: MIT</small></header><main>"
body+="<h2>Visão geral</h2><div class=cards>"+"".join("<article><strong>"+str(v)+"</strong><span>"+k+"</span></article>" for k,v in [("Interfaces",len(interfaces)),("Estado UP",sum(i["estado"]=="UP" for i in interfaces)),("Estado DOWN",sum(i["estado"]=="DOWN" for i in interfaces)),("Outros estados",sum(i["estado"] not in ("UP","DOWN") for i in interfaces)),("IPv4",sum(a["familia"]=="IPv4" for i in interfaces for a in i["enderecos"])),("IPv6",sum(a["familia"]=="IPv6" for i in interfaces for a in i["enderecos"]))])+"</div><p class=note>Estado operacional UP não garante acesso à internet. Dados de uma coleta pontual.</p>"
body+="<section><h2>Ambiente de execução</h2>"+table(meta)+"</section><nav><h2>Interfaces</h2>"+"".join("<a href=\"#if"+str(j)+"\">"+e(i["nome"])+"</a>" for j,i in enumerate(interfaces,1))+"</nav>"
for j,i in enumerate(interfaces,1):
    body+="<section id=if"+str(j)+"><div class=eyebrow>INTERFACE "+str(j)+"</div><h2>"+e(i["nome"])+" <small class="+value_class("estado",i["estado"])+">"+e(i["estado"] or "Não informado")+"</small></h2>"+table(i)+"<h3>Endereços IP</h3><div class=addresses>"+("".join("<article><h4>"+e(a["familia"])+" | Endereço "+str(k)+"</h4>"+table(a)+"</article>" for k,a in enumerate(i["enderecos"],1)) or "<p>Sem endereços atribuídos.</p>")+"</div></section>"
if meta["menu"]!="1" or not interfaces: body=body.split("<main>",1)[0]+"<main>"
body+="<section><div class=eyebrow>MENU "+e(meta["menu"])+"</div><h2>"+e(meta["titulo"])+"</h2><h3>Conteúdo integral exibido no terminal</h3><pre>"+e(raw)+"</pre></section></main>"
body+="<footer><div class=footer-title>ABRIR RELATÓRIOS DA COLETA</div><div class=report-links>"+"".join("<a class=fmt-"+ext+" href=\""+e(quote(p.with_suffix("."+ext).name),quote=True)+"\">"+str(j)+" - Abrir "+ext.upper()+"</a>" for j,ext in enumerate(("txt","html","json","csv"),1))+"</div><small>IP A Look • Relatório local • Informações de rede: uso restrito.</small></footer>"
css="""*{box-sizing:border-box}body{margin:0;background:#11151c;color:#e8edf4;font:15px system-ui,sans-serif;line-height:1.55}header{background:linear-gradient(120deg,#181610 0%,#302817 55%,#191710 100%);color:#f7e7b1;padding:24px 4% 22px;text-align:center;border-top:6px solid #f4d45d;border-bottom:5px solid #c79524}header h1{font-family:system-ui,"Segoe UI",sans-serif;font-size:clamp(2.1rem,5vw,3.4rem);font-weight:850;margin:0;letter-spacing:-.045em;line-height:1.15;color:#211900}header .brand{display:inline-flex;align-items:center;justify-content:center;background:linear-gradient(115deg,#fff3a4,#f3cf50 55%,#d7a32b);border:1px solid #ffe28a;border-radius:6px;padding:10px 30px;box-shadow:0 3px 0 #94701d;margin-bottom:14px}header small{display:block;margin-top:9px;font-size:12px;color:#e5d8b5;letter-spacing:.025em}.eyebrow{font-size:13px;font-weight:750;letter-spacing:.16em;color:#ffdc70}main{max-width:1200px;margin:auto;padding:24px}section,nav{background:#1b222d;border:1px solid #39424e;border-radius:14px;padding:24px;margin:24px 0;border-top:4px solid #eac34c}h2,h3,h4{color:#ffdb69;margin:0 0 14px}h2 small{font-size:14px;margin-left:12px}.cards,.addresses{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px}.cards{grid-template-columns:repeat(auto-fit,minmax(140px,1fr))}article{background:#252e3b;border:1px solid #414b59;border-radius:10px;padding:16px;min-width:0}.cards strong{display:block;font-size:34px;color:#ffdb69}.cards span{display:block}.note,footer{color:#b8c3d2}table{width:100%;border-collapse:collapse;table-layout:fixed;margin:12px 0}th,td{padding:8px;border-bottom:1px solid #414b59;text-align:left;overflow-wrap:anywhere}th{width:38%;color:#eac34c;font-weight:600}tr:nth-child(even){background:#222b37}.up{color:#75e6a3}.down{color:#ff9292}.warn{color:#ffd166}.ipv6{color:#e7a6ff}.mac{color:#ffb36b}nav a{display:inline-block;color:#ffdb69;border:1px solid #70603b;border-radius:6px;padding:6px 12px;margin:4px;text-decoration:none}pre{white-space:pre-wrap;overflow-wrap:anywhere;background:#10151c;padding:16px;border-radius:8px}footer{text-align:center;padding:18px 12px;background:#1b222d;border-top:3px solid #efc344}.footer-title{font-weight:800;color:#ffdb69;letter-spacing:.08em;font-size:12px}.report-links{display:flex;justify-content:center;flex-wrap:wrap;gap:10px;margin:12px 0}.report-links a{display:inline-block;padding:10px 18px;border-radius:8px;color:#111827;font-weight:800;text-decoration:none}.fmt-txt{background:#ffda65}.fmt-html{background:#ff9d55}.fmt-json{background:#c4a5ff}.fmt-csv{background:#55e5b0}.report-links a:hover,.report-links a:focus-visible{outline:3px solid #38e5ef;outline-offset:3px}@media(max-width:700px){main{padding:12px}section,nav{padding:14px}.addresses{grid-template-columns:1fr}}@media print{body,section,article,nav,pre,tr:nth-child(even){background:white;color:black}header{background:white;color:black;border-color:#94701d}header small,header .eyebrow{color:black}h2,h3,h4,th,td,.up,.down,.warn,.ipv6,.mac,.cards strong,.note,footer,nav a{color:black}article{break-inside:avoid}nav,.report-links{display:none}header .brand{background:white;box-shadow:none;border-color:#94701d}header h1{color:black}footer{background:white}}"""
with p.with_suffix(".html").open("x",encoding="utf-8") as f: f.write("<!doctype html><html lang=pt-BR><head><meta charset=utf-8><meta name=viewport content=\"width=device-width,initial-scale=1\"><meta http-equiv=Content-Security-Policy content=\"default-src &apos;none&apos;; style-src &apos;unsafe-inline&apos;\"><title>IP A Look | Relatório de rede</title><style>"+css+"</style></head><body>"+body+"</body></html>")
' "$LOG_FILE" "$KERNEL" "$ARCH" "$DIST_NAME" "$menu" "$title"
}

init_logs || printf '[AVISO] Não foi possível preparar a pasta de logs. O painel continuará.\n' >&2

# --- Locale UTF-8 (alinhamento correto dos caracteres) -----------------------
for _l in C.UTF-8 C.utf8 en_US.UTF-8 en_US.utf8 pt_BR.UTF-8 pt_BR.utf8; do
    if [ "$(LC_ALL=$_l locale charmap 2>/dev/null)" = "UTF-8" ]; then
        export LC_ALL=$_l
        break
    fi
done

# --- Localiza o comando ip ---------------------------------------------------
IPBIN=""
for _p in /usr/sbin/ip /usr/bin/ip /sbin/ip /bin/ip; do
    if [ -f "$_p" ] && [ -x "$_p" ]; then IPBIN=$_p; break; fi
done
if [ -z "$IPBIN" ]; then
    printf 'Erro: comando "ip" nao encontrado (pacote iproute2).\n' >&2
fi
TIMEBIN=$(type -P timeout)
HEADBIN=$(type -P head)
TRBIN=$(type -P tr)
if [ -z "$TIMEBIN" ] || [ -z "$HEADBIN" ] || [ -z "$TRBIN" ]; then
    printf '%s\n' 'Erro: ferramentas de coleta segura ausentes (timeout, head, tr).' >&2
fi

SP=""; _i=0
while [ $_i -lt 200 ]; do SP="$SP "; _i=$((_i+1)); done

# --- Cores -------------------------------------------------------------------
COLOR=''
if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ]; then
    _colors=$(tput colors 2>/dev/null) || _colors=0
    case "$_colors" in ''|*[!0-9]*) _colors=0;; esac
    [ "$_colors" -ge 256 ] && COLOR=1
fi
ESC=$'\033' 
R="${COLOR:+${ESC}[0m}"
C_BOR="${COLOR:+${ESC}[38;5;220m}"
C_LAB="${COLOR:+${ESC}[1;38;5;51m}"
C_FILL="${COLOR:+${ESC}[48;5;220m}${COLOR:+${ESC}[1;38;5;232m}"
C_VAL="${COLOR:+${ESC}[1;38;5;231m}"
C_V4="${COLOR:+${ESC}[1;38;5;46m}"
C_V6="${COLOR:+${ESC}[1;38;5;207m}"
C_MAC="${COLOR:+${ESC}[1;38;5;208m}"
C_ATT="${COLOR:+${ESC}[1;38;5;213m}"
C_DIM="${COLOR:+${ESC}[38;5;245m}"
C_WARN="${COLOR:+${ESC}[1;38;5;214m}"
V="${COLOR:+${ESC}[48;5;220m} ${R}"
[ -n "$COLOR" ] || V="|"
SEP=" "
GR=(230 229 228 227 226 220 214 178 172)

G1="112"
G4="16 36 16 35"
G6="5 43 6 15 14 14"
GS="16 16 16 16 16 17"

# --- Funções de desenho ------------------------------------------------------
# gseg LARGURA TEXTO : texto (já com a largura exata) sobre degradê amarelo
gseg() {
    local w=$1 s=$2 n i st en ci
    n=9
    [ "$w" -lt 9 ] && n=$w
    i=0
    while [ $i -lt $n ]; do
        st=$((i*w/n)); en=$(((i+1)*w/n))
        if [ $n -gt 1 ]; then ci=$((i*8/(n-1))); else ci=4; fi
        printf '%s%s' "${COLOR:+${ESC}[48;5;${GR[$ci]}m}${COLOR:+${ESC}[1;38;5;232m}" "${s:$st:$((en-st))}"
        i=$((i+1))
    done
    printf '%s' "$R"
}

# center LARGURA TEXTO -> CT
center() {
    local w=$1 t=$2 p l
    if [ ${#t} -gt "$w" ]; then t="${t:0:$((w-1))}…"; fi
    p=$((w-${#t})); l=$((p/2))
    CT="${SP:0:$l}${t}${SP:0:$((p-l))}"
}

# bar TEXTO : faixa grossa (3 linhas) em degradê amarelo
bar() {
    local t="  $1"
    if [ ${#t} -gt $W ]; then t="${t:0:$((W-1))}…"; fi
    gseg $W "${SP:0:$W}"; printf '\n'
    center "$W" "$1"; gseg $W "$CT"; printf '\n'
    gseg $W "${SP:0:$W}"; printf '\n'
}

# msec TEXTO : linha de seção (largura total) em degradê amarelo
msec() {
    local t="  ▸ $1"
    if [ ${#t} -gt $IN ]; then t="${t:0:$((IN-1))}…"; fi
    center 116 "$1"; gseg 116 "$CT"
    printf '\n'; panel_blank
}

# hl ESQ SEP DIR larguras... : linha horizontal da grade
panel_blank() { printf '%s%s%s\n' "$V" "${SP:0:114}" "$V"; }
panel_fill() {
    if [ -n "$COLOR" ]; then gseg 116 "${SP:0:116}"; else printf '%116s' '' | tr ' ' '='; fi
    printf '\n'
}
hl() { :; }

# ghrow "larg|Título"... : linha de cabeçalho com degradê por coluna
ghrow() {
    local a w t
    printf '%s' "$V"
    for a in "$@"; do
        w=${a%%|*}; t=${a#*|}
        center "$w" "$t"
        gseg $((w+2)) " ${CT} "
        printf '%s' "$V"
    done
    printf '\n'
}

# ctext LARG COR TEXTO : célula de texto simples
ctext() {
    local w=$1 c=$2 t=$3 style=${4:-auto}
    if [ ${#t} -gt "$w" ]; then t="${t:0:$((w-1))}…"; fi
    if [ -n "$COLOR" ] && [ "$style" != plain ] && [ "$c" = "$C_LAB" ] && [ -n "$t" ]; then
        gseg "$((w+2))" " $t${SP:0:$((w-${#t}))} "
    else
        printf ' %s%s%s%s ' "$c" "$t" "$R" "${SP:0:$((w-${#t}))}"
    fi
}

# craw LARG RAW TAMANHO_VISIVEL : célula com conteúdo já colorido
craw() {
    local p=$(($1-$3))
    [ $p -lt 0 ] && p=0
    printf ' %s%s ' "$2" "${SP:0:$p}"
}

# sumcell LARG COR TEXTO : célula centralizada (resumo)
sumcell() {
    center "$1" "$3"
    printf ' %s%s%s %s' "$2" "$CT" "$R" "$V"
}

# --- Traduções e cores -------------------------------------------------------
state_desc() {
    case "$1" in
        UP) SD="Ativa";;
        DOWN) SD="Inativa";;
        UNKNOWN) SD="Desconhecido";;
        DORMANT) SD="Dormente";;
        LOWERLAYERDOWN) SD="Camada inferior inativa";;
        NOTPRESENT) SD="Ausente";;
        TESTING) SD="Em teste";;
        *) SD="";;
    esac
}

flag_desc() {
    case "$1" in
        LOOPBACK) FD="interface de loopback (local)";;
        BROADCAST) FD="suporta broadcast";;
        MULTICAST) FD="suporta multicast";;
        UP) FD="ativada administrativamente";;
        LOWER_UP) FD="portadora detectada (link ativo)";;
        LOWER_DOWN) FD="camada inferior inativa";;
        NO-CARRIER) FD="sem portadora (sem link)";;
        POINTOPOINT) FD="enlace ponto a ponto";;
        NOARP) FD="sem protocolo ARP";;
        PROMISC) FD="modo promíscuo";;
        ALLMULTI) FD="recebe todo tráfego multicast";;
        MASTER) FD="mestre de agregação (bonding)";;
        SLAVE) FD="escrava de agregação (bonding)";;
        DORMANT) FD="dormente (aguarda evento)";;
        ECHO) FD="ecoa os pacotes enviados";;
        *) FD="—";;
    esac
}

chip() {
    CH=$(gseg "$((${#1}+2))" " $1 ")
    CHL=$((${#1}+2))
}

scope_col() {
    case "$1" in
        global) SC="${COLOR:+${ESC}[1;38;5;46m}";;
        host) SC="${COLOR:+${ESC}[1;38;5;226m}";;
        link) SC="${COLOR:+${ESC}[1;38;5;51m}";;
        site) SC="${COLOR:+${ESC}[1;38;5;207m}";;
        *) SC="$C_VAL";;
    esac
}

# fmt_lft VALOR -> TL (permanente ou d/h/m/s)
fmt_lft() {
    local v=$1 s d h m x out=""
    case "$v" in
        forever) TL="permanente"; return;;
    esac
    s=${v%sec}
    case "$s" in
        ''|*[!0-9]*) TL=$v; return;;
    esac
    if [ ${#s} -gt 10 ]; then TL=$v; return; fi
    s=$((10#$s))
    d=$((s/86400)); h=$((s%86400/3600)); m=$((s%3600/60)); x=$((s%60))
    [ $d -gt 0 ] && out="${out}${d}d "
    [ $h -gt 0 ] && out="${out}${h}h "
    [ $m -gt 0 ] && out="${out}${m}m "
    if [ $x -gt 0 ] || [ -z "$out" ]; then out="${out}${x}s "; fi
    TL=${out% }
}

collect() {
if [ -z "$IPBIN" ] || [ -z "$TIMEBIN" ] || [ -z "$HEADBIN" ] || [ -z "$TRBIN" ]; then printf '[AVISO] Coleta indisponivel: dependencias essenciais ausentes.\n' >&2; return 1; fi
unset I_EXTRA I_IDX I_NAME I_PAR I_FLG I_MTU I_QD I_MAS I_ST I_GRP I_QL I_MODE I_AC I_AF I_LT I_MAC I_BRD I_PEER I_NSID I_NS I_ALT I_ALI A_FAM A_ADDR A_PFX A_PEER A_BRD A_MET A_SCOPE A_LBL A_ATT A_VAL A_PRF
# --- Leitura e interpretação da saída de "ip a" ------------------------------
# Limita a coleta a 8 MiB e 15 segundos; rejeita saída parcial.
# Remove controles ASCII antes de qualquer renderização, preservando TAB/LF.
if ! OUT=$(set -o pipefail; LC_ALL=C "$TIMEBIN" -k 2 15 "$IPBIN" a | LC_ALL=C "$HEADBIN" -c 8388609 | LC_ALL=C "$TRBIN" -d '\000-\010\013-\037\177'); then
    printf '%s\n' 'Erro: falha, limite de tempo ou volume excedido na coleta de rede.' >&2
    return 1
fi
if [ "${#OUT}" -ge 8388608 ]; then
    printf '%s\n' 'Erro: limite de volume da coleta excedido.' >&2
    return 1
fi
if [ -z "$OUT" ]; then
    printf 'Erro: o comando "ip a" nao retornou dados.\n' >&2
    return 1
fi

n=0; a=0
while IFS= read -r line; do
    [ -z "$line" ] && continue
    read -r -a _fields <<< "$line"
    set -- "${_fields[@]}"
    case "$1" in
        [0-9]*:)
            [ $# -ge 3 ] || continue
            case "${1%:}" in ''|*[!0-9]*) continue;; esac
            n=$((n+1))
            I_IDX[$n]=${1%:}
            nm=${2%:}; par=""
            case "$nm" in
                *@*) par=${nm#*@}; nm=${nm%%@*};;
            esac
            I_NAME[$n]=$nm; I_PAR[$n]=$par
            fl=${3#<}; I_FLG[$n]=${fl%>}
            shift 3
            while [ $# -ge 2 ]; do
                case "$1" in
                    mtu) I_MTU[$n]=$2;;
                    qdisc) I_QD[$n]=$2;;
                    master) I_MAS[$n]=$2;;
                    state) I_ST[$n]=$2;;
                    group) I_GRP[$n]=$2;;
                    qlen) I_QL[$n]=$2;;
                    mode) I_MODE[$n]=$2;;
                    *) I_EXTRA[$n]="${I_EXTRA[$n]} $1"; shift; continue;;
                esac
                shift 2
            done
            I_AC[$n]=0
            I_AF[$n]=$((a+1))
            ;;
        link/*)
            [ $n -gt 0 ] || continue
            I_LT[$n]=${1#link/}
            shift
            if [ $# -gt 0 ]; then
                case "$1" in
                    brd|peer|link-netns|link-netnsid) ;;
                    *) I_MAC[$n]=$1; shift;;
                esac
            fi
            while [ $# -ge 2 ]; do
                case "$1" in
                    brd) I_BRD[$n]=$2;;
                    peer) I_PEER[$n]=$2;;
                    link-netnsid) I_NSID[$n]=$2;;
                    link-netns) I_NS[$n]=$2;;
                    permaddr) I_EXTRA[$n]="${I_EXTRA[$n]} permaddr $2";;
                    *) I_EXTRA[$n]="${I_EXTRA[$n]} $1"; shift; continue;;
                esac
                shift 2
            done
            ;;
        altname)
            [ $n -gt 0 ] || continue
            if [ -n "${I_ALT[$n]}" ]; then I_ALT[$n]="${I_ALT[$n]}, $2"; else I_ALT[$n]=$2; fi
            ;;
        alias)
            [ $n -gt 0 ] || continue
            I_ALI[$n]="${_fields[*]:1}"
            ;;
        inet|inet6)
            [ $n -gt 0 ] || continue
            [ $# -ge 2 ] || continue
            fam=$1; ad=$2
            a=$((a+1))
            I_AC[$n]=$((${I_AC[$n]}+1))
            if [ "$fam" = "inet" ]; then A_FAM[$a]=IPv4; else A_FAM[$a]=IPv6; fi
            A_ADDR[$a]=${ad%%/*}
            case "$ad" in
                */*) A_PFX[$a]="/${ad#*/}";;
            esac
            shift 2
            while [ $# -gt 0 ]; do
                if [ $# -ge 2 ]; then
                    case "$1" in
                        peer) A_PEER[$a]=$2; shift 2; continue;;
                        brd) A_BRD[$a]=$2; shift 2; continue;;
                        metric) A_MET[$a]=$2; shift 2; continue;;
                        scope) A_SCOPE[$a]=$2; shift 2; continue;;
                    esac
                fi
                if [ "$fam" = "inet" ] && [ $# -eq 1 ] && [[ "$1" = "${I_NAME[$n]}" || "$1" = "${I_NAME[$n]}:"* ]]; then
                    A_LBL[$a]=$1
                else
                    if [ -n "${A_ATT[$a]}" ]; then A_ATT[$a]="${A_ATT[$a]} $1"; else A_ATT[$a]=$1; fi
                fi
                shift
            done
            ;;
        valid_lft)
            [ $a -gt 0 ] && [ $# -ge 4 ] || continue
            A_VAL[$a]=$2
            A_PRF[$a]=$4
            ;;
        *) [ "$n" -eq 0 ] || I_EXTRA[$n]="${I_EXTRA[$n]} ${_fields[*]}";;
    esac
done <<< "$OUT"

if [ $n -eq 0 ]; then
    printf 'Erro: nenhuma interface encontrada na saida de "ip a".\n' >&2
    return 1
fi

[ "$n" -gt 0 ] || { printf '[AVISO] Nenhuma interface reconhecida na coleta.\n' >&2; return 1; }

# --- Totais ------------------------------------------------------------------
T_UP=0; T_DOWN=0; T_OUT=0; T_V4=0; T_V6=0
k=1
while [ $k -le $n ]; do
    case "${I_ST[$k]}" in
        UP) T_UP=$((T_UP+1));;
        DOWN) T_DOWN=$((T_DOWN+1));;
        *) T_OUT=$((T_OUT+1));;
    esac
    k=$((k+1))
done
k=1
while [ $k -le $a ]; do
    if [ "${A_FAM[$k]}" = "IPv4" ]; then T_V4=$((T_V4+1)); else T_V6=$((T_V6+1)); fi
    k=$((k+1))
done


return 0
}

# --- Funções auxiliares do painel de interface -------------------------------
pc=0
padd() {
    local v=${2:-Não informado}
    
    pc=$((pc+1)); P_L[$pc]=$1; P_N[$pc]=${#v}; P_R[$pc]="$3${v}${R}"; P_TEXT[$pc]=$v; P_COLOR[$pc]=$3
}
padd_raw() {
    pc=$((pc+1)); P_L[$pc]=$1; P_R[$pc]=$2; P_N[$pc]=$3
}

detail_row() {
    local label=$1 value=$2 color=$3 offset=0 chunk
    value=${value:-Não informado}
    while :; do
        chunk=${value:$offset:93}
        printf '%s' "$V"
        ctext 16 "$C_LAB" "$label"; printf '%s' " "
        ctext 93 "$color" "$chunk"; printf '%s\n' "$V"
        offset=$((offset+93)); label=""
        [ "$offset" -ge "${#value}" ] && break
    done
}

# Blocos de endereçamento: 56 + 2 + 56 colunas internas.
ip_half() {
    local label=$1 value=$2 color=$3
    ctext 13 "$C_LAB" "$label"
    ctext 39 "$color" "$value" plain
}
ip_pair_field() {
    local label=$1 lv=$2 rv=$3 lc=$4 rc=$5 l=$6 r=$7 off=0 ll rr
    [ -z "$l" ] || lv=${lv:-Não informado}
    [ -z "$r" ] || rv=${rv:-Não informado}
    while :; do
        ll=; rr=
        if [ -n "$l" ] && [ "$off" -eq 0 ]; then ll=$label; fi
        if [ -n "$r" ] && [ "$off" -eq 0 ]; then rr=$label; fi
        printf '%s' "$V"
        ip_half "$ll" "${lv:$off:39}" "$lc"
        printf '%s%s' "$V" "$V"
        ip_half "$rr" "${rv:$off:39}" "$rc"
        printf '%s\n' "$V"
        off=$((off+39))
        [ "$off" -lt "${#lv}" ] || [ "$off" -lt "${#rv}" ] || break
    done
}
ip_pair() {
    local l=$1 r=$2 ordinal=$3 lc rc key lv rv label idx

    printf '%s' "$V"
    if [ -n "$l" ]; then center 56 "${A_FAM[$l]} | ENDEREÇO $ordinal"; gseg 56 "$CT"; else printf '%s' "${SP:0:56}"; fi
    printf '%s%s' "$V" "$V"
    if [ -n "$r" ]; then center 56 "${A_FAM[$r]} | ENDEREÇO $((ordinal+1))"; gseg 56 "$CT"; else printf '%s' "${SP:0:56}"; fi
    printf '%s\n' "$V"
    for key in addr scope brd peer met lbl att val prf; do
        lv=; rv=; lc=$C_VAL; rc=$C_VAL
        case "$key" in
            addr) label='Endereço IP'; [ -z "$l" ] || lv="${A_ADDR[$l]}${A_PFX[$l]}"; [ -z "$r" ] || rv="${A_ADDR[$r]}${A_PFX[$r]}"; [ -z "$l" ] || { if [ "${A_FAM[$l]}" = IPv4 ]; then lc=$C_V4; else lc=$C_V6; fi; }; [ -z "$r" ] || { if [ "${A_FAM[$r]}" = IPv4 ]; then rc=$C_V4; else rc=$C_V6; fi; };;
            scope) label=Escopo; [ -z "$l" ] || { lv=${A_SCOPE[$l]}; scope_col "$lv"; lc=$SC; }; [ -z "$r" ] || { rv=${A_SCOPE[$r]}; scope_col "$rv"; rc=$SC; };;
            brd) label=Broadcast; [ -z "$l" ] || lv=${A_BRD[$l]}; [ -z "$r" ] || rv=${A_BRD[$r]}; lc=$C_MAC; rc=$C_MAC;;
            peer) label=Peer; [ -z "$l" ] || lv=${A_PEER[$l]}; [ -z "$r" ] || rv=${A_PEER[$r]};;
            met) label=Métrica; [ -z "$l" ] || lv=${A_MET[$l]}; [ -z "$r" ] || rv=${A_MET[$r]};;
            lbl) label=Rótulo; [ -z "$l" ] || lv=${A_LBL[$l]}; [ -z "$r" ] || rv=${A_LBL[$r]};;
            att) label=Atributos; [ -z "$l" ] || lv=${A_ATT[$l]}; [ -z "$r" ] || rv=${A_ATT[$r]}; lc=$C_ATT; rc=$C_ATT;;
            val) label=Validade; [ -z "$l" ] || lv=${A_VAL[$l]}; [ -z "$r" ] || rv=${A_VAL[$r]};;
            prf) label=Preferência; [ -z "$l" ] || lv=${A_PRF[$l]}; [ -z "$r" ] || rv=${A_PRF[$r]};;
        esac
        ip_pair_field "$label" "$lv" "$rv" "$lc" "$rc" "$l" "$r"
    done
}

# --- Painel ------------------------------------------------------------------
render_original_color() {
W=116; IN=114
if [ "$READY" != 1 ]; then printf "%s\n" "Coleta indisponível; consulte as orientações no menu."; return; fi
printf '\n'
bar "PAINEL DE REDE  ▪  SAÍDA DO COMANDO  ip a"
panel_blank
hl ┌ ┬ ┐ $GS
ghrow "16|Interfaces" "16|UP" "16|DOWN" "16|Outros estados" "16|Endereços IPv4" "17|Endereços IPv6"
hl ├ ┼ ┤ $GS
printf '%s' "$V"
sumcell 16 "$C_VAL" "$n"
sumcell 16 "${COLOR:+${ESC}[1;38;5;46m}" "$T_UP"
sumcell 16 "${COLOR:+${ESC}[1;38;5;196m}" "$T_DOWN"
sumcell 16 "${COLOR:+${ESC}[1;38;5;214m}" "$T_OUT"
sumcell 16 "$C_V4" "$T_V4"
sumcell 17 "$C_V6" "$T_V6"
printf '\n'
panel_blank
panel_fill
hl └ ┴ ┘ $GS
printf '\n'

k=1
while [ $k -le $n ]; do
    if [ "$SEL" != 0 ] && [ "$SEL" != "$k" ]; then k=$((k+1)); continue; fi
    st=${I_ST[$k]}
    if [ -n "$st" ]; then
        bar "INTERFACE Nº ${I_IDX[$k]}  ▸  ${I_NAME[$k]}  ▪  ESTADO: ${st}"
    else
        bar "INTERFACE Nº ${I_IDX[$k]}  ▸  ${I_NAME[$k]}"
    fi

    # ---- Dados da interface ----
    hl ┌ ─ ┐ $G1
    msec "DADOS DA INTERFACE"
    hl ├ ┬ ┤ $G4

    pc=0
    padd "Índice" "${I_IDX[$k]}" "$C_VAL"
    padd "Nome" "${I_NAME[$k]}" "$C_LAB"
    if [ -n "$st" ]; then
        case "$st" in
            UP) bgc=46; fgc=232;;
            DOWN) bgc=196; fgc=231;;
            UNKNOWN) bgc=214; fgc=232;;
            *) bgc=39; fgc=232;;
        esac
        state_desc "$st"
        raw=$(gseg "$((${#st}+2))" " $st ")
        len=$((${#st}+2))
        if [ -n "$SD" ]; then
            raw="${raw} ${C_VAL}${SD}${R}"
            len=$((len+1+${#SD}))
        fi
        padd "Estado" "$st${SD:+ - $SD}" "${COLOR:+${ESC}[1;38;5;${bgc}m}"
    fi
    padd "MTU" "${I_MTU[$k]:+${I_MTU[$k]} bytes}" "$C_VAL"
    padd "Qdisc" "${I_QD[$k]}" "$C_VAL"
    padd "Grupo" "${I_GRP[$k]}" "$C_VAL"
    padd "Fila (qlen)" "${I_QL[$k]:+${I_QL[$k]} pacotes}" "$C_VAL"
    padd "Tipo de link" "${I_LT[$k]}" "$C_WARN"
    padd "Endereço link" "${I_MAC[$k]}" "$C_MAC"
    padd "Broadcast link" "${I_BRD[$k]}" "$C_MAC"
    padd "Peer link" "${I_PEER[$k]}" "$C_MAC"
    padd "Altname" "${I_ALT[$k]}" "$C_LAB"
    padd "Vinculado a" "${I_PAR[$k]}" "$C_LAB"
    padd "Master" "${I_MAS[$k]}" "$C_LAB"
    padd "Modo" "${I_MODE[$k]}" "$C_VAL"
    padd "Alias" "${I_ALI[$k]}" "$C_VAL"
    padd "Netns ID" "${I_NSID[$k]}" "$C_VAL"
    padd "Netns" "${I_NS[$k]}" "$C_VAL"

    padd "Outros atributos" "${I_EXTRA[$k]}" "$C_ATT"
    i=1
    while [ $i -le $pc ]; do
        j=$((i+1))
        left=${P_TEXT[$i]}; right=""; rightlabel=""; rightcolor=""
        if [ $j -le $pc ]; then
            right=${P_TEXT[$j]}; rightlabel=${P_L[$j]}; rightcolor=${P_COLOR[$j]}
        fi
        off=0; roff=0; row=0
        while :; do
            printf '%s' "$V"
            if [ "$row" -eq 0 ]; then ctext 16 "$C_LAB" "${P_L[$i]}"; else ctext 16 "" ""; fi
            printf '%s' "$V"
            ctext 36 "${P_COLOR[$i]}" "${left:$off:36}" plain; printf '%s' "$V"
            if [ "$row" -eq 0 ]; then ctext 16 "$C_LAB" "$rightlabel"; else ctext 16 "" ""; fi
            printf '%s' "$V"
            ctext 35 "$rightcolor" "${right:$roff:35}" plain; printf '%s\n' "$V"
            off=$((off+36)); roff=$((roff+35)); row=$((row+1))
            [ "$off" -ge "${#left}" ] && [ "$roff" -ge "${#right}" ] && break
        done
        if [ $((i+2)) -le $pc ]; then hl ├ ┼ ┤ $G4; fi
        i=$((i+2))
    done
    panel_blank
    panel_fill
    hl ├ ┴ ┤ $G4

    # ---- Flags ----
    oldifs=$IFS; IFS=,
    read -r -a _flags <<< "${I_FLG[$k]}"
    set -- "${_flags[@]}"
    IFS=$oldifs
    fc=$#
    FLN=("$@")
    if [ $fc -gt 0 ]; then
        msec "FLAGS DA INTERFACE"
        hl ├ ┬ ┤ $G4
        i=0
        while [ $i -lt $fc ]; do
            j=$((i+1))
            printf '%s' "$V"
            chip "${FLN[$i]}"
            craw 16 "$CH" "$CHL"; printf '%s' "$V"
            flag_desc "${FLN[$i]}"
            ctext 36 "$C_VAL" "$FD"; printf '%s' "$V"
            if [ $j -lt $fc ]; then
                chip "${FLN[$j]}"
                craw 16 "$CH" "$CHL"; printf '%s' "$V"
                flag_desc "${FLN[$j]}"
                ctext 35 "$C_VAL" "$FD"; printf '%s' "$V"
            else
                ctext 16 "" ""; printf '%s' "$V"
                ctext 35 "" ""; printf '%s' "$V"
            fi
            printf '\n'
            if [ $((i+2)) -lt $fc ]; then hl ├ ┼ ┤ $G4; fi
            i=$((i+2))
        done
        if [ "${I_AC[$k]}" -eq 0 ]; then panel_blank; fi
    panel_fill
    hl ├ ┴ ┤ $G4
    fi

    # ---- Endereços IP ----
    cnt=${I_AC[$k]}
    if [ "$cnt" -eq 0 ]; then
        hl └ ─ ┘ $G1
    else
        msec "ENDEREÇOS IP"
        local x first last left right
        first=${I_AF[$k]}; last=$((first+cnt-1))
        for ((x=first;x<=last;x+=2)); do
            left=$x; right=''
            if [ "$((x+1))" -le "$last" ]; then right=$((x+1)); fi
            ip_pair "$left" "$right" "$((x-first+1))"
            if [ "$((x+2))" -le "$last" ]; then panel_blank; fi
        done
    fi
    if [ "$cnt" -gt 0 ]; then panel_blank; panel_fill; fi
    printf '\n'
    k=$((k+1))
done


}

render_original() {
 if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR+x}" ]; then
  render_original_color
 else
  render_original_color
 fi
}
width() { W=116; IN=112; }
rule() { hl ├ ─ ┤ 112; }
close_panel() { panel_blank; panel_fill; }
row() {
    local IN=112 s=$1 color=${2:-$C_VAL} part
    while :; do
        part=${s:0:$IN}
        if [ "${#s}" -gt "$IN" ] && [[ "$part" = *' '* ]]; then
            local candidate=${part% *}
            [ -n "$candidate" ] && part=$candidate
        fi
        if [ -n "$COLOR" ] && [ "$color" = "$C_FILL" ]; then
            printf '%s' "$V"; gseg 114 " $part${SP:0:$((IN-${#part}))} "; printf '%s\n' "$V"
        else
            printf '%s %s%s%s%s %s\n' "$V" "$color" "$part" "${SP:0:$((IN-${#part}))}" "$R" "$V"
        fi
        [ "${#s}" -le "${#part}" ] && break
        s=${s:${#part}}; s=${s# }
    done
}
section() {
    hl ┌ ─ ┐ 112
    center 116 "$1"; gseg 116 "$CT"; printf '\n'
    panel_blank
}
field() {
    local label=$1 value=${2:-Não informado pelo ip a} part
    while :; do
        part=${value:0:87}
        printf '%s' "$V"; ctext 22 "$C_LAB" "$label"; printf '%s' "$V"
        ctext 87 "$C_V4" "$part"; printf '%s\n' "$V"
        [ "${#value}" -le 87 ] && break
        value=${value:87}; label=''
    done
}
menurow() {
    local key=${1%% - *} text=${1#* - }
    printf '%s' "$V"; ctext 4 "$C_LAB" "$key"; printf '%s' "$V"
    ctext 105 "$C_V4" "$text"; printf '%s\n' "$V"
}
lesson() {
    row "$1" "$C_FILL"
    field 'Valor coletado' "$2"
    row 'Significado e aplicação' "$C_FILL"
    row "$3" "$C_VAL"
    rule
}
interface() { section "INTERFACE ${I_IDX[$k]} | ${I_NAME[$k]} | ${I_ST[$k]:-sem estado}"; }
selected() { [ "$SEL" = 0 ] || [ "$SEL" = "$k" ]; }
summary() { section '02 | VISAO GERAL'; lesson 'Interfaces' "$n" 'Cada interface e um ponto de comunicacao do sistema, fisico ou virtual. A contagem inclui loopback e dispositivos sem endereco.'; lesson 'Estado operacional UP / DOWN / outros' "$T_UP / $T_DOWN / $T_OUT" 'Contagem pelo campo state, nao pela flag UP. UP indica estado operacional ativo; DOWN indica inatividade. Outros estados precisam de contexto.'; lesson 'IPv4 / IPv6' "$T_V4 / $T_V6" 'Contagem de enderecos, nao de interfaces. Uma interface pode ter varios enderecos ou nenhum.'; close_panel; }
identity() { section '03 | IDENTIFICACAO'; close_panel; for ((k=1;k<=n;k++)); do selected || continue; interface; lesson 'Indice' "${I_IDX[$k]}" 'Identificador numerico atribuido pelo kernel dentro do namespace. Pode mudar apos recriacao; nao e um identificador permanente.'; lesson 'Nome' "${I_NAME[$k]}" 'Nome usado nos comandos de rede. Nomes como lo, enp e wlan sugerem tipos, mas nao provam a tecnologia.'; lesson 'Tipo de enlace' "${I_LT[$k]}" 'Tipo de endereco de camada de enlace informado pelo kernel. ether pode representar Ethernet fisica ou virtual; loopback representa comunicacao interna.'; lesson 'Endereco de enlace (MAC quando Ethernet)' "${I_MAC[$k]}" 'Identifica a interface no enlace local. Pode ser alterado ou aleatorio; nao comprova identidade nem fabricante.'; lesson 'Broadcast de enlace' "${I_BRD[$k]}" 'Destino coletivo no enlace, quando suportado. Nao confundir com broadcast IPv4.'; lesson 'Peer de enlace' "${I_PEER[$k]}" 'Endereco do outro extremo quando informado; comum em enlaces ponto a ponto.'; lesson 'Altname' "${I_ALT[$k]}" 'Nome alternativo para identificar a mesma interface.'; lesson 'Alias' "${I_ALI[$k]}" 'Descricao administrativa opcional; nao altera o funcionamento da rede.'; close_panel; done; }
config() { section '04 | CONFIGURACAO'; close_panel; for ((k=1;k<=n;k++)); do selected || continue; interface; lesson 'MTU (bytes)' "${I_MTU[$k]}" 'MTU (Maximum Transmission Unit) é o tamanho máximo do pacote IP que a interface transporta em uma unidade de transmissão, sem contar o cabeçalho Ethernet. Ethernet costuma usar 1500 bytes; túneis podem exigir menos devido ao encapsulamento. Uma MTU incompatível no caminho pode causar falhas parciais em transferências. Consulte ip link show para verificar a configuração local e tracepath DESTINO para investigar a MTU do caminho. Não altere o valor apenas por ser diferente de 1500.'; lesson 'Qdisc' "${I_QD[$k]}" 'Qdisc (queueing discipline) é a disciplina de enfileiramento de transmissão do Linux. Define como pacotes aguardam e são escolhidos para envio quando há disputa por capacidade. fq_codel combina separação de fluxos com controle de atraso; noqueue indica ausência de fila de software convencional. Não representa a velocidade do enlace. Consulte tc -s qdisc show para investigar descartes e estatísticas da fila.'; lesson 'Fila txqueuelen' "${I_QL[$k]}" 'Limite configurado da fila de transmissao em pacotes; nao representa ocupacao atual nem velocidade.'; lesson 'Grupo' "${I_GRP[$k]}" 'Agrupamento administrativo de interfaces para consultas e operacoes coletivas.'; lesson 'Master' "${I_MAS[$k]}" 'Interface superior, como bridge, bond ou VRF, a qual esta interface esta associada.'; lesson 'Vinculo (@)' "${I_PAR[$k]}" 'Referencia a interface relacionada, como dispositivo inferior ou peer virtual. O significado depende do tipo de enlace.'; lesson 'Modo' "${I_MODE[$k]}" 'Modo operacional informado pelo ip; DEFAULT e DORMANT podem representar politica de estado do enlace, nao modo Wi-Fi.'; lesson 'Namespace / ID' "${I_NS[$k]} ${I_NSID[$k]}" 'Namespaces isolam interfaces e tabelas de rede. O ID identifica um namespace relativo ao atual, nao um identificador global.'; close_panel; done; }
addresses() { local family=$1 x scope; section "ENDERECAMENTO $family"; close_panel; for ((k=1;k<=n;k++)); do selected || continue; interface; found=0; for ((x=I_AF[k];x<I_AF[k]+I_AC[k];x++)); do [ "${A_FAM[$x]}" = "$family" ] || continue; found=1; lesson 'Endereco / prefixo' "${A_ADDR[$x]}${A_PFX[$x]}" 'O endereço IP identifica uma origem ou destino na camada de rede (OSI 3). O prefixo após a barra informa quantos bits identificam a rede: por exemplo, /24 em IPv4 corresponde à máscara 255.255.255.0. Dois endereços no mesmo prefixo podem comunicar-se diretamente se o enlace e as políticas permitirem. O prefixo não informa sozinho o gateway, DNS ou acesso à internet. Consulte ip route show para verificar as rotas.'; if [ "$family" = IPv4 ]; then row 'IPv4 usa 32 bits. 127/8 e loopback; 169.254/16 e link-local; 10/8, 172.16/12 e 192.168/16 sao privados.'; else row 'IPv6 usa 128 bits. ::1 e loopback; fe80::/10 e link-local; fc00::/7 e local unico. /64 e comum em redes com SLAAC.'; fi; lesson 'Escopo' "${A_SCOPE[$x]}" 'host limita ao proprio host; link ao enlace; global permite escopo mais amplo, mas nao garante roteamento publico ou internet.'; lesson 'Broadcast IP' "${A_BRD[$x]}" 'Destino coletivo IPv4 da sub-rede quando definido. IPv6 usa multicast em vez de broadcast.'; lesson 'Peer IP' "${A_PEER[$x]}" 'Endereco do outro extremo em configuracoes ponto a ponto.'; lesson 'Metrica' "${A_MET[$x]}" 'Prioridade associada a rota de prefixo criada para o endereco, quando informada. Nao mede latencia.'; lesson 'Rotulo' "${A_LBL[$x]}" 'Nome administrativo associado ao endereco IPv4, por exemplo eth0:1.'; lesson 'Atributos' "${A_ATT[$x]}" 'dynamic indica endereco nao marcado permanente; nao comprova DHCP. temporary indica endereco temporario IPv6; tentative indica verificacao de duplicidade; dadfailed indica falha nessa verificacao; deprecated evita novas selecoes de origem; noprefixroute evita criacao automatica da rota de prefixo; secondary indica endereco secundario IPv4.'; lesson 'Validade (valid_lft)' "${A_VAL[$x]}" 'Tempo restante ate o endereco deixar de ser valido. forever indica ausencia de expiracao configurada.'; lesson 'Preferencia (preferred_lft)' "${A_PRF[$x]}" 'Tempo restante durante o qual o endereço é preferido na seleção de origem. Ao chegar a zero, torna-se depreciado, mas pode continuar válido até valid_lft. Isso permite transição entre endereços sem necessariamente interromper conexões existentes. forever indica que não há expiração configurada. Os tempos são os observados na coleta, não um contador atualizado em tempo real.'; close_panel; done; [ "$found" = 1 ] || row "Nenhum endereco $family informado nesta interface."; done; close_panel; }
states() { section '07 | ESTADOS OPERACIONAIS'; close_panel; for ((k=1;k<=n;k++)); do selected || continue; interface; case "${I_ST[$k]}" in UP) msg='Operacionalmente ativa; nao garante acesso a internet.';; DOWN) msg='Operacionalmente inativa; verificar flag UP e enlace.';; UNKNOWN) msg='Kernel nao determina o estado; comum em interfaces virtuais e loopback.';; DORMANT) msg='Aguarda evento externo, como autenticacao.';; LOWERLAYERDOWN) msg='Camada inferior inativa; investigar dispositivo subjacente.';; NOTPRESENT) msg='Dispositivo nao presente.';; TESTING) msg='Interface em teste.';; *) msg='Estado nao reconhecido; consulte documentacao do driver.';; esac; lesson 'state' "${I_ST[$k]}" "$msg"; lesson 'Flags' "${I_FLG[$k]}" 'UP indica habilitacao administrativa; LOWER_UP indica sinal de enlace informado pelo driver. Sao conceitos diferentes do campo state.'; close_panel; done; }
flags() { local f oldifs; section '08 | FLAGS'; close_panel; for ((k=1;k<=n;k++)); do selected || continue; interface; oldifs=$IFS; IFS=,; read -r -a FLN <<< "${I_FLG[$k]}"; IFS=$oldifs; for f in "${FLN[@]}"; do flag_desc "$f"; case "$f" in UP) FD='Habilitada administrativamente; nao garante enlace ou conectividade.';; LOWER_UP) FD='Driver informa camada inferior ativa; nao garante DHCP, DNS ou internet.';; NO-CARRIER) FD='Sem portadora detectada; investigar cabo, associacao Wi-Fi ou enlace virtual.';; PROMISC) FD='Aceita quadros alem dos destinados ao proprio MAC; comum em bridges e captura autorizada.';; MULTICAST) FD='Suporta envio e recepcao de grupos multicast; nao indica inscricao em todos os grupos.';; RUNNING) FD='Indicador historico de disponibilidade operacional, dependente do driver.';; *) [ "$FD" != '—' ] || FD='Flag nao reconhecida nesta versao; consulte ip-link e documentacao do kernel.';; esac; lesson "$f" 'Presente' "$FD"; done; close_panel; done; }
diagnose() { section '09 | DIAGNOSTICO ORIENTATIVO'; close_panel; for ((k=1;k<=n;k++)); do selected || continue; interface; case ",${I_FLG[$k]}," in *,NO-CARRIER,*) row 'ATENCAO: sem portadora. Investigue enlace fisico ou virtual.' "$C_WARN";; esac; case ",${I_FLG[$k]}," in *,UP,*) row 'Interface habilitada administrativamente.';; *) row 'Interface nao apresenta flag UP; pode estar desabilitada intencionalmente.' "$C_WARN";; esac; [ "${I_AC[$k]}" -gt 0 ] || row 'Sem IP: pode ser normal em portas de bridge ou interfaces nao utilizadas.'; row 'Compare estado, flags e enderecos. A coleta nao verifica rotas, DNS, DHCP ou conectividade externa.'; close_panel; done; }
commands() { section '10 | COMANDOS DE CONSULTA (NAO EXECUTADOS)'; lesson 'ip -details link show' 'Camada de enlace' 'Mostra detalhes de interfaces, incluindo tipos virtuais quando disponiveis.'; lesson 'ip -4 address show / ip -6 address show' 'Camada de rede' 'Filtra enderecos por familia.'; lesson 'ip route show / ip -6 route show' 'Roteamento' 'Mostra rotas; procure default para identificar a rota padrao.'; lesson 'ip neigh show' 'Vizinhos' 'Mostra associacoes IP/enlace e estados de descoberta.'; lesson 'ip -s link show' 'Estatisticas' 'Mostra contadores de trafego, erros e descartes; compare amostras no tempo.'; lesson 'tc qdisc show' 'Filas' 'Consulta disciplinas de fila.'; lesson 'man ip-address / man ip-link' 'Documentacao' 'Manuais locais do iproute2. Fontes de referencia: kernel.org e iproute2.'; close_panel; }
glossary() { section '02 | GLOSSÁRIO'; lesson 'OSI / TCP-IP' 'Modelos de referencia' 'OSI camada 2 trata enlace e MAC; camada 3 trata IP e roteamento. TCP e UDP pertencem a camada 4. ip a nao mostra portas de transporte.'; lesson 'Bridge / VLAN / Bond' 'Enlaces virtuais' 'Bridge comuta quadros; VLAN separa dominios logicos de enlace; bond agrega interfaces para redundancia ou capacidade conforme modo.'; lesson 'Tunel / VPN / veth' 'Interfaces virtuais' 'Tunel encapsula trafego; VPN pode proteger comunicacao; veth conecta dois extremos virtuais, frequentemente namespaces.'; lesson 'DHCP / SLAAC / DNS' 'Servicos e mecanismos' 'DHCP fornece parametros; SLAAC permite autoconfiguracao IPv6; DNS resolve nomes. ip a sozinho nao confirma funcionamento desses mecanismos.'; close_panel; }
doc_line() {
    local t=$1 color=${2:-$C_VAL}
    while [ "${#t}" -gt 112 ]; do
        printf '%s%s%s%s%s%s\n' "$V" "${SP:0:1}" "$color" "${t:0:112}" "$R" " $V"
        t=${t:112}
    done
    printf '%s%s%s%s%s%s%s\n' "$V" "${SP:0:1}" "$color" "$t" "$R" "${SP:0:$((112-${#t}))}" " $V"
}
doc_paragraph() {
    local text=$1 line part candidate
    while IFS= read -r line; do
        while [ "${#line}" -gt 112 ]; do
            part=${line:0:112}
            if [[ "$part" = *' '* ]]; then candidate=${part% *}; [ -z "$candidate" ] || part=$candidate; fi
            doc_line "$part"
            line=${line:${#part}}; line=${line# }
        done
        doc_line "$line"
    done <<< "$text"
    panel_blank
}
doc_topic() {
    DOC_COMMANDS_SHOWN=0
    doc_line "$1" "$C_WARN"
    panel_blank
    doc_paragraph "$2"
}
doc_command_row() {
    local label=$1 value=$2 color=${3:-$C_VAL} mode=${4:-text}
    local line part candidate first=1 prefix label_width=22 value_width=89
    while IFS= read -r line; do
        while :; do
            part=${line:0:$value_width}
            if [ "$mode" = text ] && [ "${#line}" -gt "$value_width" ] && [[ "$part" = *' '* ]]; then
                candidate=${part% *}; [ -z "$candidate" ] || part=$candidate
            fi
            prefix=''
            if [ "$first" = 1 ]; then prefix=$label; first=0; fi
            printf '%s%s%s%s%s%s  %s' "$V" "${SP:0:1}" "$C_WARN" "$prefix" "${SP:0:$((label_width-${#prefix}))}" "$R" "$color"
            printf '%s%s%s%s\n' "$part" "$R" "${SP:0:$((value_width-${#part}))}" "$V"
            [ "${#line}" -le "${#part}" ] && break
            line=${line:${#part}}
            if [ "$mode" = text ]; then line=${line# }; fi
        done
    done <<< "$value"
}
doc_commands_subsection() {
    if [ "${DOC_COMMANDS_SHOWN:-0}" = 0 ]; then
        panel_blank
        doc_line "COMANDOS" "$C_FILL"
        panel_blank
        DOC_COMMANDS_SHOWN=1
    fi
}
doc_command() {
    doc_commands_subsection
    doc_command_row 'Nível' "$1" "$C_WARN"
    doc_command_row 'Comando' "$2" "$C_FILL" literal
    panel_blank
    doc_command_row 'Finalidade' "$3"
    panel_blank
    doc_command_row 'Exemplo (simulado)' "$4" "$C_VAL" literal
    panel_blank
    doc_command_row 'Interpretação' "$5"
    panel_blank
    panel_blank
}
doc_command_refs() {
    local cmd
    doc_commands_subsection
    for cmd in "$@"; do
        doc_command_row 'Comando (referência)' "$cmd" "$C_FILL" literal
        panel_blank
    done
}
orientacao_detalhada() {
    local DOC_COMMANDS_SHOWN=0
    section "GUIA DE ESTUDO | $2"
    case "$1" in
    2)
        doc_topic 'Fundamentos de redes de computadores' 'Uma rede de computadores é um conjunto de sistemas que trocam informações segundo regras comuns, chamadas protocolos. Uma LAN interliga equipamentos em uma área local; uma WAN conecta redes distantes. A internet é uma interligação de redes independentes, não um único enlace. A topologia física descreve cabos e rádios; a lógica descreve os caminhos efetivos dos dados.

Em uma estação 192.168.1.20/24, o destino 192.168.1.30 pertence ao mesmo prefixo. A estação normalmente resolve o MAC do vizinho por ARP e transmite diretamente pelo enlace. Para alcançar 192.0.2.10, consulta a tabela de rotas e pode entregar o quadro ao gateway 192.168.1.1. O IP de destino continua sendo o remoto, salvo traduções como NAT; os endereços de enlace mudam a cada salto roteado.

Um switch aprende MACs de origem e encaminha quadros; um roteador decide com base em prefixos IP. DNS, DHCP e aplicações operam sobre essa infraestrutura. Uma falha em qualquer etapa pode impedir o acesso mesmo quando a interface está ativa.'
        doc_topic '1. Como uma rede funciona' 'Imagine uma cidade: o IP identifica o destino de uma encomenda, o MAC ajuda na entrega dentro do trecho local e o roteador escolhe o próximo caminho.

Fundamentação e aplicação: Uma rede conecta sistemas por enlaces físicos ou virtuais. Cada enlace transporta sinais e quadros; roteadores interligam redes IP. Ao acessar um servidor remoto, o computador consulta a rota e entrega o quadro ao próximo salto, não diretamente ao MAC do servidor distante.

Um enlace Ethernet entrega quadros dentro de um domínio de camada 2. A máscara decide se o destino é local; para destinos remotos, a rota indica o próximo salto. Um gateway indisponível pode impedir acesso externo sem afetar a comunicação entre vizinhos.'
        doc_command 'BÁSICO' 'ip -br a' 'Resume interfaces e endereços; compare com a topologia esperada. Parâmetros: -br: formato resumido.' 'lo UNKNOWN 127.0.0.1/8 ::1/128
eth0 UP 192.168.1.20/24' 'UP é o estado operacional reportado; não confirma acesso externo. /24 representa 24 bits de prefixo. UNKNOWN no loopback não indica defeito. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '2. Camadas de comunicação' 'Enlace (OSI 2): transporta quadros entre dispositivos locais.

Rede (OSI 3): transporta pacotes IP entre redes.

Transporte (OSI 4): TCP oferece entrega confiável e ordenada.

UDP envia datagramas sem garantir entrega por si só.

Fundamentação e aplicação: O modelo OSI separa responsabilidades para facilitar diagnóstico: camada física transmite bits, enlace entrega quadros, rede encaminha pacotes e transporte identifica fluxos. As camadas superiores organizam sessões, representação e serviços. Uma falha de cabo não se resolve alterando DNS.

Cada camada oferece serviços à camada superior. Uma falha física impede a troca de quadros, mas um erro HTTP pode ocorrer com todas as camadas inferiores funcionando. Essa separação permite localizar a falha sem reiniciar serviços indiscriminadamente.'
        doc_command 'INTERMEDIÁRIO' 'ip neigh show' 'Mostra vizinhos IP e MAC; FAILED indica falha de resolução local, não necessariamente falha do destino.' '192.168.1.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'REACHABLE indica confirmação recente do vizinho IPv4, não que ele seja necessariamente o gateway. Confira a rota padrão separadamente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'ss -ltn' 'Lista sockets TCP em escuta; -l filtra escuta, -t TCP e -n evita resolução de nomes.' 'State Recv-Q Send-Q Local Address:Port Peer Address:Port
LISTEN 0 128 127.0.0.1:5432 0.0.0.0:*' 'PostgreSQL pode estar restrito ao loopback; confirme o processo e não deduza acesso externo.'
        doc_topic '3. Equipamentos e redes virtuais' 'Switch e bridge encaminham quadros.

VLAN separa redes lógicas.

Bond reúne interfaces conforme seu modo.

Veth conecta dois extremos virtuais.

Túneis encapsulam tráfego; uma VPN pode protegê-lo.

Fundamentação e aplicação: Um switch aprende endereços MAC de origem e encaminha quadros conforme sua tabela. Um roteador consulta prefixos IP. Uma VLAN cria um domínio de broadcast independente; comunicação entre VLANs normalmente exige roteamento e política de acesso.

O switch aprende o MAC de origem por porta e pode inundar quadros de destino desconhecido. O roteador separa domínios de broadcast IPv4 e decrementa o TTL ao encaminhar pacotes. Uma VLAN cria separação lógica mesmo em um switch compartilhado.'
        doc_command 'INTERMEDIÁRIO' 'bridge link show' 'Identifica portas de bridges e seus estados de encaminhamento.' '2: eth0: <UP,LOWER_UP> mtu 1500 master br0 state forwarding' 'A porta integra br0 e encaminha quadros. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '4. Serviços essenciais' 'DHCP distribui parâmetros de rede.

SLAAC permite autoconfiguração IPv6.

DNS traduz nomes em endereços.

Gateway é o próximo salto de uma rota.

NAT traduz endereços e, frequentemente, portas; firewall aplica regras de tráfego.

Fundamentação e aplicação: DHCPv4 normalmente utiliza descoberta, oferta, solicitação e confirmação. DNS consulta registros como A e AAAA; o cache respeita TTL. A rota padrão atende destinos sem rota mais específica. NAT não substitui firewall: tradução e filtragem são funções distintas.

DHCPv4 normalmente usa descoberta, oferta, solicitação e confirmação. DNS consulta registros como A e AAAA; o resolvedor pode usar cache. NTP sincroniza relógios, importantes para logs e validação de certificados. Cada serviço tem dependências distintas.'
        doc_command 'BÁSICO' 'getent hosts example.org' 'Consulta a resolução de nomes conforme NSS; pode gerar tráfego DNS.' '2001:db8::10 example.org' 'O resolvedor NSS retornou um IPv6 ilustrativo; não prova acesso ao serviço. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_command 'MODERNO' 'dig example.org A' 'Consulta DNS IPv4; observe status, ANSWER e SERVER. Requer dig.' ';; ->>HEADER<<- opcode: QUERY, status: NOERROR
example.org. 300 IN A 192.0.2.10' 'NOERROR e registro A indicam resposta IPv4; 300 é o TTL em segundos. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'nslookup example.org' 'Alternativa clássica para consultar DNS; compare o servidor e a resposta.' 'Server: 192.168.1.1
Name: example.org
Address: 192.0.2.10' 'O servidor DNS indicado retornou um endereço ilustrativo. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_command 'BÁSICO' 'nmcli -f IP4,DHCP4 device show eth0' 'Consulta parâmetros IPv4 e opções recebidas por DHCP no NetworkManager.' 'IP4.ADDRESS[1]: 192.168.1.20/24
IP4.GATEWAY: 192.168.1.1
DHCP4.OPTION[1]: dhcp_lease_time = 86400' 'A concessão é de 86400 segundos; não representa o tempo restante. A interface deve estar gerenciada pelo NetworkManager.'
        doc_topic '5. O que o painel mostra' 'O comando ip a mostra interfaces e endereços.

Não confirma funcionamento do DNS, acesso à internet ou portas TCP e UDP.

Fundamentação e aplicação: O inventário representa uma fotografia do kernel: interface, endereço, prefixo, escopo e validade. Não mostra sozinho a disponibilidade de um serviço remoto. Cruze os dados com rotas, vizinhos e testes de aplicação.

O painel é uma fotografia local: endereço e estado não revelam por si só a rota efetiva, o DNS ou a disponibilidade de uma aplicação. Compare o prefixo, a interface e a origem selecionada antes de concluir que existe conectividade.'
        doc_command 'MODERNO' 'ip a' 'Lista interfaces e endereços em formato detalhado.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 state UNKNOWN
    inet 127.0.0.1/8 scope host lo
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP
    inet 192.168.1.20/24 scope global eth0' 'O loopback tem escopo local ao host; eth0 tem endereço /24 e portadora. Não demonstra rota externa.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'ifconfig -a' 'Ferramenta clássica net-tools; inclui interfaces inativas, mas não substitui todos os detalhes do iproute2.' 'eth0: flags=4163<UP,BROADCAST,RUNNING,MULTICAST> mtu 1500
inet 192.168.1.20 netmask 255.255.255.0' 'Interface habilitada com máscara /24. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. Pacote, quadro e porta' 'Imagine uma carta dentro de um envelope.

O pacote IP contém os endereços de origem e destino; o quadro carrega esse pacote pelo enlace local.

Uma porta TCP ou UDP identifica um serviço de transporte, como a porta TCP 443 usada normalmente por HTTPS.

Não confunda porta lógica com a entrada física do cabo.

Fundamentação e aplicação: Quadros carregam pacotes dentro de um enlace; pacotes IP carregam segmentos TCP ou datagramas UDP. Portas identificam serviços de transporte, não conectores físicos. Ao atravessar um roteador, o quadro é reconstruído para o próximo enlace.

Um quadro contém endereços de enlace; um pacote IP contém endereços de rede; um segmento TCP contém portas e números de sequência. O receptor remove os cabeçalhos sucessivamente. Portas não existem em todos os protocolos IP, como ICMP.'
        doc_command 'INTERMEDIÁRIO' 'ss -tun' 'Lista sockets TCP e UDP numericamente; observe endereços e portas locais e remotos.' 'tcp ESTAB 0 0 192.168.1.20:51000 192.0.2.10:443' 'Sessão TCP estabelecida; filas zeradas nesta amostra. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '7. Modelo OSI: sete etapas' 'Imagine uma encomenda enviada por uma loja.

Cada camada resolve uma parte da entrega.

O modelo OSI organiza a comunicação em sete camadas conceituais, da transmissão física até os serviços usados pelas aplicações.

Fundamentação e aplicação: As sete camadas são um modelo conceitual, não sete programas obrigatórios. Um navegador usa protocolos de aplicação, transporte e rede sobre o enlace disponível. Investigar de baixo para cima evita confundir sintomas com causas.

O OSI é um modelo de referência, não uma exigência de sete programas separados. Em um acesso HTTPS, Ethernet e IP transportam TCP, enquanto TLS protege a comunicação da aplicação. As fronteiras entre sessão, apresentação e aplicação nem sempre são explícitas.'
        doc_command 'AVANÇADO' 'sudo tcpdump -ni eth0 -c 20' 'Captura até 20 pacotes no enlace autorizado; -n evita resolução e -i escolhe interface. Pode expor dados. Parâmetros: sudo: requer autorização administrativa.' '12:00:00 IP 192.168.1.20.51000 > 192.0.2.10.443: Flags [S], length 0' 'SYN inicia conexão TCP; não comprova resposta do destino. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '8.1 OSI - Física (1)' 'Transporta bits por sinais elétricos, ópticos ou rádio. Cabos, conectores, transceptores e antenas determinam o meio físico. Velocidade negociada e duplex descrevem o enlace, não a vazão da aplicação. Em uma empresa, uma fibra desconectada ou cabo defeituoso pode interromper todos os protocolos superiores. Verifique portadora, erros físicos e negociação antes de investigar IP.'
        doc_command 'INTERMEDIÁRIO' 'ethtool eth0' 'Consulta velocidade, duplex e portadora da interface Ethernet.' 'Speed: 1000Mb/s
Duplex: Full
Link detected: yes' 'Portadora presente e negociação de 1 Gbit/s; não garante ausência de erros.'
        doc_topic '8.2 OSI - Enlace (2)' 'Organiza bits em quadros e permite comunicação no mesmo domínio de enlace. Ethernet usa endereços MAC; switches aprendem endereços de origem e encaminham quadros. VLANs separam domínios de broadcast; STP evita ciclos em topologias de bridge. Um host pode ter portadora e ainda estar na VLAN errada. ARP relaciona IPv4 a MAC na fronteira entre enlace e rede.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show dev eth0' 'Consulta estado e contadores de quadros da interface.' 'RX: bytes packets errors dropped
    120000  900     0      0' '900 pacotes recebidos e nenhum erro RX registrado nesta amostra; compare deltas.'
        doc_topic '8.3 OSI - Rede (3)' 'Endereços lógicos e prefixos identificam redes e destinos. Roteadores selecionam próximos saltos; IPv4 usa TTL e IPv6 Hop Limit para limitar encaminhamento. IP oferece melhor esforço, sem garantia de entrega. Em redes corporativas, rotas específicas, tabelas e políticas podem alterar o caminho de saída.'
        doc_command 'INTERMEDIÁRIO' 'ip route get 192.0.2.1' 'Consulta a decisão local de encaminhamento sem transmitir pacote.' '192.0.2.1 via 192.168.1.1 dev eth0 src 192.168.1.20' 'Gateway, interface e origem selecionados; não prova resposta remota.'
        doc_topic '8.4 OSI - Transporte (4)' 'Permite comunicação entre processos. TCP oferece fluxo ordenado, confirmações e retransmissões; UDP preserva datagramas sem garantir entrega. Portas identificam pontos de comunicação. Um serviço pode estar em escuta local e inacessível externamente por firewall ou bind restrito.'
        doc_command 'INTERMEDIÁRIO' 'ss -lnt' 'Lista sockets TCP em escuta, sem resolver nomes.' 'LISTEN 0 128 127.0.0.1:631 0.0.0.0:*' 'Porta 631 acessível apenas pelo loopback IPv4 nesta configuração.'
        doc_topic '8.5 OSI - Sessão (5)' 'Organiza diálogos, estabelecimento, manutenção e encerramento de sessões entre aplicações. Uma sessão lógica pode sobreviver a uma reconexão de transporte, conforme o protocolo. Em sistemas modernos essas funções frequentemente pertencem à própria aplicação; não existe comando Linux universal para listar sessões OSI. SSH ilustra estabelecimento e autenticação de uma sessão, mas não pertence exclusivamente à camada 5.'
        doc_command 'INTERMEDIÁRIO' 'ssh -v usuario@192.0.2.10' 'Exibe diagnóstico da negociação SSH em servidor autorizado.' 'debug1: Authenticated to 192.0.2.10' 'Autenticação concluída; não garante autorização para todas as operações.'
        doc_topic '8.6 OSI - Apresentação (6)' 'Trata representação dos dados, codificação, serialização e transformações como compressão e criptografia. UTF-8 e formatos de serialização permitem interpretação consistente. TLS exemplifica funções de proteção e negociação, embora não se encaixe exclusivamente nesta camada. Certificados inválidos podem impedir HTTPS mesmo com IP e TCP funcionando.'
        doc_command 'INTERMEDIÁRIO' 'openssl s_client -connect example.org:443 -servername example.org -verify_hostname example.org -verify_return_error' 'Inspeciona negociação TLS e valida nome e cadeia com a confiança local.' 'Verification: OK
Verify return code: 0 (ok)' 'Validação bem-sucedida neste exemplo; não comprova resposta HTTP.'
        doc_topic '8.7 OSI - Aplicação (7)' 'Define mensagens e serviços usados por aplicações: HTTP, DNS, SMTP e SSH são exemplos. Um navegador interpreta respostas HTTP; um resolvedor consulta registros DNS. Um erro HTTP 503 indica resposta de aplicação, diferente de falha de resolução ou conexão TCP. Observe códigos de resposta e logs do serviço.'
        doc_command 'INTERMEDIÁRIO' 'curl -I --max-time 10 https://example.org' 'Solicita cabeçalhos HTTP com limite de tempo.' 'HTTP/2 200
content-type: text/html' 'Resposta HTTP de sucesso; não comprova funcionamento de todas as funções do site.'
        doc_topic '9.1 TCP/IP - Acesso à rede' 'Reúne funções físicas e de enlace do OSI. Ethernet e Wi-Fi entregam quadros ao próximo salto; drivers e hardware realizam transmissão. MAC, VLAN, MTU e portadora são elementos de diagnóstico local.'
        doc_command 'INTERMEDIÁRIO' 'ip link show dev eth0' 'Consulta atributos do enlace.' '2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP' 'Interface habilitada com portadora e MTU 1500.'
        doc_topic '9.2 TCP/IP - Internet' 'IP encaminha pacotes entre redes; ICMP comunica condições e erros. Prefixos e rotas determinam destinos locais e remotos. A rota padrão é usada quando não existe rota mais específica aplicável.'
        doc_command 'INTERMEDIÁRIO' 'ip route show' 'Exibe rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0' 'Rota padrão configurada; não garante alcance do gateway.'
        doc_topic '9.3 TCP/IP - Transporte' 'TCP e UDP multiplexam comunicações por portas. TCP controla congestionamento e retransmite dados; UDP permite que aplicações implementem suas próprias garantias, como QUIC. Examine sockets e filas para localizar problemas de transporte.'
        doc_command 'INTERMEDIÁRIO' 'ss -tin' 'Consulta conexões TCP e informações internas.' 'ESTAB 0 0 192.168.1.20:51000 192.0.2.10:443
 rtt:12.4/2.1' 'Conexão estabelecida; RTT suavizado de 12,4 ms e estimativa de variação de 2,1 ms.'
        doc_topic '9.4 TCP/IP - Aplicação' 'Agrupa funções de aplicação, apresentação e sessão do OSI. Protocolos definem mensagens, autenticação e semântica dos serviços. DNS pode funcionar enquanto HTTP falha; diagnostique cada protocolo separadamente.'
        doc_command 'MODERNO' 'dig example.org A' 'Consulta registro DNS do tipo A.' ';; ->>HEADER<<- opcode: QUERY, status: NOERROR
example.org. 300 IN A 192.0.2.10' 'Resposta ilustrativa com endereço IPv4 e TTL de 300 segundos; não prova acesso HTTP.'
        doc_topic '10. TCP, UDP e ICMP' 'TCP (Transmission Control Protocol)
TCP oferece um fluxo de bytes confiável e ordenado, com retransmissão e controle de congestionamento.

UDP (User Datagram Protocol)
UDP envia datagramas sem garantir entrega ou ordem.

ICMP (Internet Control Message Protocol)
ICMP transporta mensagens de controle e diagnóstico, como as usadas pelo ping. ICMP não usa portas TCP ou UDP.

Fundamentação e aplicação: TCP usa números de sequência, confirmações e retransmissões; UDP preserva datagramas sem garantir entrega; ICMP informa condições da rede e suporta diagnóstico. Ausência de resposta ICMP não demonstra indisponibilidade de TCP ou UDP.

TCP estabelece conexão e usa confirmação, sequência e controle de congestionamento. UDP envia datagramas sem garantir entrega ou ordem; aplicações podem implementar suas próprias garantias. ICMP comunica condições de rede e não usa portas TCP ou UDP.'
        doc_command 'BÁSICO' 'ping -c 4 127.0.0.1' 'Testa ICMP local; não demonstra conectividade externa.' '4 packets transmitted, 4 received, 0% packet loss' 'Pilha local respondeu aos quatro testes. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_command 'INTERMEDIÁRIO' 'ss -tin' 'Mostra detalhes TCP, incluindo RTT e retransmissões quando disponíveis.' 'ESTAB 0 0 192.168.1.20:51000 192.0.2.10:443
rtt:12.4/2.1' 'rtt:12.4/2.1 representa RTT suavizado e estimativa de variação, em ms; não é jitter unidirecional. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'INTERMEDIÁRIO' 'ss -uan' 'Lista sockets UDP; ausência de conexão TCP não significa falha de UDP.' 'UNCONN 0 0 0.0.0.0:5353 0.0.0.0:*' 'Socket UDP ligado à porta 5353 em todos os IPv4 locais. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '11. Protocolos do cotidiano' 'ARP resolve endereços IPv4 de vizinhos em endereços de enlace.

IPv6 usa Neighbor Discovery.

DNS resolve nomes e outros registros.

DHCP fornece parâmetros de rede.

HTTP transporta mensagens web.

HTTPS protege HTTP com TLS.

SSH permite administração remota protegida.

Fundamentação e aplicação: HTTP transfere mensagens de aplicação, HTTPS usa proteção TLS, SSH permite administração remota e DNS resolve nomes. Cada serviço tem requisitos próprios de autenticação, transporte e configuração; uma porta convencional não comprova qual protocolo está em uso.

ARP atende IPv4 no enlace; IPv6 usa Neighbor Discovery por ICMPv6. DNS resolve nomes e DHCP fornece configuração. HTTPS combina HTTP e TLS, geralmente sobre TCP ou, no HTTP/3, QUIC sobre UDP. Bloquear um protocolo pode afetar outros serviços.'
        doc_command 'MODERNO' 'ip -4 neigh show' 'Consulta vizinhos IPv4 e estados NUD.' '192.168.1.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'Vizinho recentemente confirmado; não garante acesso à internet.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'arp -n' 'Consulta cache ARP clássico; equivalente parcial a ip -4 neigh.' '192.168.1.1 ether 02:00:00:00:00:01 C eth0' 'Entrada ARP completa para o gateway. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'curl -I --max-time 10 https://example.org' 'Solicita cabeçalhos HTTP via TLS; observe status e erros de certificado. Parâmetros: --max-time: limita a duração total em segundos.' 'HTTP/2 200
content-type: text/html' 'Servidor respondeu com sucesso HTTP; TLS foi aceito pelo cliente. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '12. Portas e sockets' 'Pense no IP como o endereço de um prédio e na porta como o número de um apartamento.

TCP e UDP possuem portas de 0 a 65535.

Exemplos usuais: SSH 22/TCP, DNS 53/UDP e TCP, HTTP 80/TCP, HTTPS 443/TCP (HTTP/3 usa QUIC sobre UDP).

DHCPv4 usa UDP 67 e 68.

Uma porta não garante que o serviço esperado esteja presente.

Um socket é um ponto de comunicação; uma conexão TCP é identificada pelos endereços e portas dos dois extremos.

Fundamentação e aplicação: Um socket é um ponto de comunicação do sistema operacional. Um fluxo TCP pode ser identificado por endereços e portas de origem e destino, além do protocolo. LISTEN indica espera por conexões, não uma sessão estabelecida.

Um socket TCP conectado é identificado pelo protocolo e pelos endereços e portas locais e remotos. Uma porta em escuta não prova acesso externo: firewall, bind e roteamento ainda interferem. UDP não possui o mesmo estabelecimento de conexão do TCP.'
        doc_command 'MODERNO' 'ss -tuln' 'Lista sockets TCP/UDP em escuta; não comprova acesso externo.' 'tcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:*' 'Serviço TCP escuta somente no loopback IPv4. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'netstat -tuln' 'Alternativa clássica net-tools para portas em escuta.' 'tcp 0 0 0.0.0.0:22 0.0.0.0:* LISTEN' 'LISTEN em 0.0.0.0:22 indica escuta em todos os IPv4 locais. A porta sugere SSH, mas confirme o processo com ss -lntp. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '13. Exercício prático' 'Compare ip a, ip route show e ss -tuln.

O primeiro mostra endereços, o segundo caminhos e o terceiro sockets TCP e UDP em escuta.

Esses comandos consultam o sistema sem alterar sua configuração.

Fundamentação e aplicação: Monte um mapa com interface, endereço, gateway e serviço. Compare um destino local e outro remoto; identifique qual etapa falha. Não conclua que a internet caiu apenas porque um único servidor não respondeu.

Escolha um destino autorizado e registre endereço local, rota selecionada e serviço esperado. Compare os resultados em ordem: primeiro enlace, depois IP e por último aplicação. Não confunda uma porta local aberta com uma conexão remota bem-sucedida.'
        doc_command 'MODERNO' 'ip a' 'Lista interfaces e endereços em formato detalhado.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 state UNKNOWN
    inet 127.0.0.1/8 scope host lo
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP
    inet 192.168.1.20/24 scope global eth0' 'O loopback tem escopo local ao host; eth0 tem endereço /24 e portadora. Não demonstra rota externa.'
        doc_command 'BÁSICO' 'ip route show' 'Lista rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0
192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'A rota conectada atende a LAN; a padrão usa o gateway para destinos sem rota mais específica.'
        doc_command 'MODERNO' 'ss -tuln' 'Lista sockets TCP/UDP em escuta; não comprova acesso externo.' 'tcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:*' 'Serviço TCP escuta somente no loopback IPv4. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '14. Encapsulamento na prática' 'Ao abrir uma página, a aplicação produz dados.

O transporte acrescenta suas informações, o IP identifica origem e destino e o enlace entrega o quadro ao próximo salto.

Cada roteador troca o quadro local; o pacote IP segue adiante, sujeito a alterações como TTL e NAT.

Fundamentação e aplicação: Ao enviar dados, cada camada acrescenta informações de controle. O receptor interpreta e remove essas informações conforme o protocolo. MTU limita o tamanho do pacote transportado pelo enlace; cabeçalhos consomem parte desse espaço.

Ao enviar dados TCP, o kernel acrescenta cabeçalho de transporte e IP; o enlace acrescenta seu próprio cabeçalho. Um roteador substitui o encapsulamento de enlace, mantendo normalmente os endereços IP. NAT é uma exceção que pode modificar endereços e portas.'
        doc_command 'AVANÇADO' 'sudo tcpdump -ni eth0 -c 10 -e' 'Exibe cabeçalhos de enlace e protocolos; capture apenas tráfego autorizado. Parâmetros: sudo: requer autorização administrativa.' '12:00:00 02:00:00:00:00:01 > ff:ff:ff:ff:ff:ff, ethertype ARP' 'Quadro ARP enviado ao broadcast Ethernet. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '15. Multiplexação e sessões' 'Dois navegadores podem acessar o mesmo servidor simultaneamente.

O sistema distingue conexões pelos endereços, portas e protocolo.

Uma porta de destino conhecida não identifica sozinha uma aplicação nem assegura que o tráfego esteja autorizado.

Fundamentação e aplicação: Multiplexação permite que vários processos compartilhem a mesma rede. Portas e identificadores de conexão distinguem fluxos simultâneos. Uma sessão de aplicação pode sobreviver a várias conexões ou exigir autenticação novamente.

O sistema distingue conexões simultâneas pelos pares de endereços e portas. Portas efêmeras permitem várias conexões ao mesmo serviço. Uma sessão de aplicação pode sobreviver a várias conexões TCP, por exemplo mediante cookies ou tokens.'
        doc_command 'INTERMEDIÁRIO' 'ss -tn state established' 'Lista sessões TCP estabelecidas; compare os pares de endereços e portas.' '0 0 192.168.1.20:51000 192.0.2.10:443' 'Conexão estabelecida com servidor na porta 443. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic 'ESTUDO DE CASO | Investigação por camadas' 'Comece pelo enlace, depois endereço, rota, resolução de nomes e serviço. Um ping bem-sucedido não demonstra que HTTPS funciona; uma falha de ping não demonstra que o servidor está desligado. Compare testes para o mesmo destino e registre o horário.'
        doc_command 'BÁSICO' 'getent ahosts example.org' 'Consulta a resolução de nomes pelo mecanismo NSS do sistema.' '192.0.2.10 STREAM example.org' 'O endereço ilustrativo foi resolvido; isso não prova que a porta do serviço esteja acessível. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_topic 'ESTUDO DE CASO | Conexão TCP e aplicação' 'Separe resolução DNS, conexão TCP, negociação TLS e resposta HTTP. Um código HTTP 403 demonstra resposta da aplicação, não necessariamente defeito na rede.'
        doc_command 'INTERMEDIÁRIO' 'curl -I --connect-timeout 5 --max-time 15 https://example.org' 'Solicita cabeçalhos HTTP com limites de tempo. Parâmetros: --connect-timeout: limita a fase de conexão em segundos; --max-time: limita a duração total em segundos.' 'HTTP/2 200' 'A aplicação respondeu com sucesso ao método HEAD; não comprova que todos os recursos funcionam. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        ;;
    3)
        doc_topic 'Interfaces de rede e configuração' 'Uma interface é a representação de um ponto de comunicação no sistema operacional. O driver liga o kernel ao hardware; interfaces virtuais podem existir sem placa própria. Cada interface possui índice, nome, estado administrativo, estado operacional e parâmetros de enlace. Endereços IP são associados à interface, mas rotas e políticas determinam como são utilizados.

Em uma VM, a interface Ethernet virtual recebe quadros do hipervisor. Em uma bridge, portas físicas ou virtuais participam de um domínio de enlace. Uma VLAN cria separação lógica por identificador; um bond agrega interfaces conforme uma política. Nenhum desses tipos garante por si só acesso à internet.

Configuração em execução e configuração persistente são diferentes: ip modifica ou consulta o kernel; NetworkManager, systemd-networkd ou outro gerenciador pode reaplicar configurações no boot. Antes de alterar uma interface remota, identifique seu gerenciador e preserve acesso alternativo.'
        doc_topic '1. O que é uma interface?' 'É um ponto de comunicação físico ou virtual.

Pense nela como uma porta pela qual o computador envia e recebe informações.

Fundamentação e aplicação: Uma interface é o ponto pelo qual o kernel envia e recebe tráfego. Pode representar placa Ethernet, rádio Wi-Fi, loopback ou dispositivo virtual. Endereço IP pertence à configuração lógica, não necessariamente ao hardware.

Uma interface física depende de driver e hardware; uma virtual depende de objetos do kernel. Ambas podem receber endereços e rotas. O índice identifica a interface no namespace atual e pode mudar após sua recriação.'
        doc_command 'BÁSICO' 'ip link show' 'Lista interfaces, flags e MTU.' '2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP' 'Interface habilitada e com portadora. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '2. Como interpretar a identificação' 'Em 2: enp3s0: <UP,LOWER_UP>, o número 2 é o índice atribuído pelo kernel, enp3s0 é o nome e os itens entre os sinais são flags.

O índice pode mudar quando a interface é recriada.

Fundamentação e aplicação: O índice identifica a interface no namespace atual; o nome facilita administração e pode mudar. Em nomes com @, o sufixo indica vínculo ou par conforme o tipo de dispositivo. Não confunda índice com número de porta física.

O índice precede o nome; sufixos como @if8 podem indicar vínculo com outro índice. Flags mostram propriedades e estado administrativo, enquanto state resume o estado operacional. Não deduza velocidade pelo nome ou índice.'
        doc_command 'BÁSICO' 'ip -o link show' 'Mostra uma linha por interface; útil para inventário. Parâmetros: -o: uma linha por registro.' '2: eth0: <UP,LOWER_UP> mtu 1500 state UP' 'Formato compacto de uma linha por interface. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'nmcli -f GENERAL.DEVICE,GENERAL.STATE,GENERAL.CONNECTION device show eth0' 'Seleciona campos relevantes de uma interface gerenciada.' 'GENERAL.DEVICE: eth0
GENERAL.STATE: 100 (connected)
GENERAL.CONNECTION: LAN' '100 indica conexão ativada pelo NetworkManager, não comprova acesso à internet.'
        doc_topic '3. Endereço MAC e tipo de enlace' 'link/ether indica endereçamento Ethernet, físico ou virtual.

O MAC normalmente tem seis octetos hexadecimais, como 02:00:00:00:00:01.

Pode ser alterado e não é uma senha. link/loopback identifica comunicação interna; lo permite ao computador conversar consigo mesmo.

Fundamentação e aplicação: MAC Ethernet tem normalmente 48 bits. É usado na entrega local de quadros; não é o identificador de roteamento entre redes. Interfaces de túnel e loopback podem ter tipos de enlace diferentes de Ethernet.

MAC Ethernet tem 48 bits; o bit de grupo distingue endereços individuais de multicast. O endereço ff:ff:ff:ff:ff:ff representa broadcast Ethernet. Interfaces de túnel podem não possuir MAC Ethernet convencional.'
        doc_command 'BÁSICO' 'ip link show dev eth0' 'Consulta MAC e estado da interface escolhida. Parâmetros: dev: limita à interface indicada.' '2: eth0: <UP,LOWER_UP> mtu 1500 state UP
link/ether 02:00:00:00:00:20' 'MAC atual e estado da interface. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '4. Outros campos' 'brd indica broadcast de enlace.

peer identifica o outro extremo quando informado. altname é um nome alternativo; alias é uma descrição administrativa.

O broadcast de enlace não é o mesmo que broadcast IPv4.

Fundamentação e aplicação: MTU limita o pacote, qdisc organiza transmissão e master indica associação a outro dispositivo. Cada campo descreve uma dimensão diferente; nenhum deles sozinho demonstra conectividade.

O campo qdisc identifica a disciplina de fila; mtu limita o pacote de camada 3 no enlace; group permite agrupar interfaces. Esses atributos são independentes do endereço IP e podem variar entre tipos de interface.'
        doc_command 'INTERMEDIÁRIO' 'ip -d link show' 'Exibe atributos detalhados e tipos de interfaces virtuais. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Interface virtual VLAN 10 sobre eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '5. Nomes comuns no Linux' 'lo é a interface interna; enp3s0 costuma indicar Ethernet e wlp2s0 costuma indicar Wi-Fi. docker0 pode ser uma bridge de containers.

Esses nomes são pistas, não provas: o administrador pode renomear interfaces.

Consulte ip -details link show para confirmar o tipo.

Fundamentação e aplicação: Nomes previsíveis como enp3s0 refletem informações de localização ou firmware; eth0 é uma convenção tradicional. O nome não garante o tipo real. Consulte detalhes do dispositivo antes de automatizar configurações.

Nomes previsíveis podem refletir localização PCI ou firmware, mas regras locais podem renomeá-los. Consulte o tipo e o driver antes de assumir que eth0 é físico ou que uma interface com nome incomum é defeituosa.'
        doc_command 'INTERMEDIÁRIO' 'ip -details link show' 'Exibe atributos detalhados e tipos de interfaces virtuais. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Interface virtual VLAN 10 sobre eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ls /sys/class/net' 'Lista interfaces visíveis no namespace atual.' 'eth0 lo wlan0' 'Três interfaces visíveis no namespace atual. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. MAC atual e permanente' 'O campo permaddr, quando disponível, informa o endereço permanente registrado pelo driver.

O endereço atual pode ser diferente por configuração ou privacidade.

Dois dispositivos com o mesmo MAC no mesmo enlace podem causar problemas de entrega.

Fundamentação e aplicação: O MAC atual pode ser alterado por software ou políticas de privacidade. O permanente, quando disponibilizado pelo driver, representa o endereço original. Inventários devem distinguir ambos para evitar identificar incorretamente equipamentos.

A troca do MAC atual pode ocorrer por política de privacidade, virtualização ou configuração administrativa. O MAC permanente pode não estar disponível em interfaces virtuais. Controles de acesso baseados em MAC precisam considerar essa diferença.'
        doc_command 'INTERMEDIÁRIO' 'ethtool -P eth0' 'Consulta MAC permanente se suportado pelo driver.' 'Permanent address: 02:00:00:00:00:20' 'Endereço permanente informado pelo driver. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'ethtool --json -i eth0' 'Consulta driver em JSON quando a versão e o driver oferecem suporte; útil para automação.' '[{"ifname":"eth0","driver":"virtio_net","version":"6.8.0"}]' 'Trecho ilustrativo: virtio_net identifica driver virtual; campos variam conforme versão. Se JSON não for suportado, use ethtool -i eth0.'
        doc_topic '7. MTU: tamanho, não velocidade' 'Imagine uma caixa com limite de tamanho.

A MTU limita o tamanho do pacote IP transportado no enlace, sem contar o cabeçalho Ethernet.

Ethernet costuma usar 1500 bytes; túneis podem exigir menos.

Roteadores IPv6 não fragmentam pacotes em trânsito.

Fundamentação e aplicação: Uma MTU Ethernet de 1500 permite normalmente um pacote IP de até 1500 bytes sem fragmentação naquele enlace. Encapsulamentos adicionam cabeçalhos e podem reduzir a MTU útil. Velocidade é medida em bits por segundo, não bytes por pacote.

Uma MTU Ethernet de 1500 permite normalmente um pacote IP de até 1500 bytes, sem contar o cabeçalho Ethernet. IPv4 e IPv6 têm cabeçalhos diferentes; encapsulamentos de VPN reduzem a capacidade disponível para o pacote interno.'
        doc_command 'BÁSICO' 'ip link show dev eth0' 'Observe mtu; não confunda tamanho com velocidade. Parâmetros: dev: limita à interface indicada.' '2: eth0: <UP,LOWER_UP> mtu 1500 state UP
link/ether 02:00:00:00:00:20' 'MAC atual pode diferir do permanente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '8. Qdisc e fila de transmissão' 'Qdisc organiza a fila de pacotes, como uma fila de supermercado. fq_codel separa fluxos e controla atrasos; noqueue indica ausência de fila convencional. qlen é o comprimento configurado da fila, não a ocupação atual.

Fundamentação e aplicação: A disciplina de fila controla como pacotes aguardam transmissão. Filas longas podem elevar latência; descartes podem indicar congestionamento ou política. Compare contadores e carga antes de modificar parâmetros.

Uma fila absorve rajadas, mas filas longas podem aumentar atraso. fq_codel combina separação de fluxos e controle de atraso. Descartes e backlog devem ser observados durante a carga, não apenas em uma fotografia isolada.'
        doc_command 'INTERMEDIÁRIO' 'tc -s qdisc show dev eth0' 'Mostra filas, drops e backlog; compare amostras.' 'qdisc fq_codel 0: root
Sent 12000 bytes 100 pkt (dropped 2, overlimits 0 requeues 0)' 'Dois descartes acumulados na fila; compare novas amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '9. Grupos e vínculos' 'group agrupa interfaces para administração. master identifica uma interface superior, como bridge, bond ou VRF.

O sufixo @ aponta para uma relação que depende do tipo de interface.

Fundamentação e aplicação: Uma interface pode pertencer a uma bridge, bond ou VRF. A associação muda a forma de encaminhamento ou a tabela usada. O grupo administrativo permite organizar interfaces sem necessariamente alterar o tráfego.

Uma porta de bridge pode encaminhar quadros sem possuir IP próprio. O endereço de gerenciamento pode estar na bridge. Em bonding, a interface lógica agrega membros segundo um modo configurado; redundância e capacidade dependem desse modo.'
        doc_command 'INTERMEDIÁRIO' 'ip link show master br0' 'Lista interfaces subordinadas à bridge br0, se existente.' '2: eth0: <UP,LOWER_UP> mtu 1500 master br0 state UP' 'eth0 é porta da bridge br0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '10. Modo e namespace' 'mode indica uma política operacional, não necessariamente um modo Wi-Fi.

Namespace isola recursos de rede; seu identificador é relativo ao namespace atual.

Fundamentação e aplicação: Namespaces isolam interfaces, rotas e sockets. Um container pode ter eth0 diferente da eth0 do host. A visibilidade depende do namespace consultado; o modo de operação depende do tipo e driver.

Namespaces isolam interfaces, rotas e sockets. Uma interface pode ser movida entre namespaces e deixar de aparecer no host. O atributo mode depende do tipo de dispositivo e deve ser interpretado junto aos detalhes do enlace.'
        doc_command 'INTERMEDIÁRIO' 'ip netns list' 'Lista namespaces nomeados; não inclui necessariamente todos os namespaces de processos.' 'lab (id: 0)' 'Namespace nomeado lab; ID relativo ao namespace atual. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '11. Quando a MTU merece atenção' 'Se mensagens pequenas funcionam, mas transferências maiores falham, investigue a MTU do caminho.

Um túnel acrescenta cabeçalhos e pode reduzir o espaço disponível.

O comando tracepath, quando instalado, ajuda a investigar esse limite e gera tráfego de teste.

Fundamentação e aplicação: Suspeite de MTU quando pequenas mensagens funcionam e transferências maiores falham. Investigue descoberta de MTU do caminho e encapsulamento. Não reduza a MTU indiscriminadamente sem medir o problema.

Path MTU Discovery depende de mensagens de controle e do comportamento dos extremos. Bloqueios indevidos de ICMP podem produzir conexões que iniciam mas travam em transferências maiores. Compare tamanhos e caminhos antes de alterar MTU.'
        doc_command 'INTERMEDIÁRIO' 'tracepath -n example.org' 'Informe destino autorizado; -n evita resolução reversa.' '1?: [LOCALHOST] pmtu 1500
1: 192.168.1.1 1.2ms
2: no reply' 'PMTU inicial 1500; ausência de resposta de um salto não prova interrupção do encaminhamento.'
        doc_command 'INTERMEDIÁRIO' 'tracepath -n example.org' 'Investiga caminho e MTU estimada; gera tráfego e depende de respostas remotas.' '1: 192.168.1.1 1.2ms
2: 192.0.2.10 12.0ms reached
Resume: pmtu 1500' 'Destino alcançado e MTU estimada de 1500 bytes. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '12. Velocidade e filas' 'Uma fila maior pode absorver rajadas, mas também aumentar o atraso.

A MTU, qlen e qdisc não mostram a velocidade negociada.

Em Ethernet, ethtool NOME pode consultar velocidade e duplex quando o driver oferece suporte.

Fundamentação e aplicação: Velocidade negociada é capacidade do enlace; throughput depende de todo o caminho. Duplex, erros e filas ajudam a identificar limitações. Em Wi-Fi, taxa física varia com sinal e modulação.

A velocidade negociada representa capacidade física, não tráfego atual. Duplex e autonegociação incompatíveis podem gerar erros. Filas e contadores do driver ajudam a distinguir saturação de defeitos físicos.'
        doc_command 'INTERMEDIÁRIO' 'ethtool eth0' 'Substitua NOME pela interface Ethernet real.' 'Settings for eth0:
    Speed: 1000Mb/s
    Duplex: Full
    Link detected: yes' 'Enlace negociado a 1 Gbit/s full duplex; não representa vazão atual.'
        doc_command 'AVANÇADO' 'ethtool -S eth0' 'Consulta contadores específicos do driver; nomes variam conforme hardware.' 'NIC statistics: rx_crc_errors: 12
tx_errors: 0' 'Erros CRC acumulados sugerem investigar enlace se crescerem. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '13. Experimente' 'Execute ip -details link show para consultar detalhes e vínculos.

O comando não modifica a configuração.

Fundamentação e aplicação: Identifique primeiro a interface utilizada pela rota ao destino. Compare endereço, estado e tipo de enlace com a topologia. Isso evita diagnosticar uma interface inativa que nem participa da comunicação.

Compare a lista resumida com a detalhada e identifique o índice, o tipo e o vínculo de cada interface. Registre quais possuem portadora e quais possuem endereço; são observações independentes.'
        doc_command 'INTERMEDIÁRIO' 'ip -details link show' 'Exibe atributos detalhados e tipos de interfaces virtuais. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Interface virtual VLAN 10 sobre eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '14. Experimente' 'Use ip -details link show e tc -s qdisc show.

Uma porta de bridge sem IP próprio pode estar funcionando normalmente.

Não altere MTU ou filas apenas porque os valores parecem diferentes.

Fundamentação e aplicação: Compare duas coletas sem alterar a configuração. Observe se endereço, estado ou contadores mudaram. Uma diferença temporal ajuda a separar falha persistente de evento transitório.

Identifique o driver de uma interface física e compare a velocidade negociada com a especificação do enlace. Em interfaces virtuais, alguns campos de ethtool podem não existir; isso não representa necessariamente falha.'
        doc_command 'INTERMEDIÁRIO' 'ip -details link show' 'Exibe atributos detalhados e tipos de interfaces virtuais. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Interface virtual VLAN 10 sobre eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'tc -s qdisc show' 'Consulta estatísticas das filas de transmissão.' 'Sent 120000 bytes 1000 pkt (dropped 3, overlimits 0 requeues 0)' 'Três descartes acumulados; compare amostras para identificar crescimento e relação com carga. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '15. Interface física e lógica' 'Uma placa Ethernet possui um enlace físico, mas bridge e VLAN são interfaces lógicas.

Uma VLAN pode depender da placa inferior.

A falha dessa placa pode afetar várias interfaces de uma vez.

Fundamentação e aplicação: Interfaces físicas dependem de hardware e driver; virtuais são criadas pelo kernel ou software. Uma bridge pode conectar VMs a um segmento, enquanto um túnel transporta pacotes encapsulados. Ambas aparecem no inventário.

Uma bridge pode ligar VMs a uma rede física, enquanto um par veth conecta namespaces. A interface lógica não precisa corresponder a uma placa exclusiva. Observe a relação master e peer para reconstruir a topologia.'
        doc_command 'INTERMEDIÁRIO' 'ip -d link show type vlan' 'Identifica VLANs e seus parâmetros. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Tag VLAN 10 associada à interface inferior. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '16. MTU no caminho' 'Cada enlace pode ter um limite diferente.

O menor limite define a MTU do caminho.

Sintoma possível: conexões pequenas funcionam, mas transferências maiores falham.

Consulte tracepath quando disponível; não altere a MTU sem investigar.

Fundamentação e aplicação: A MTU do caminho é limitada pelo menor enlace percorrido. IPv6 depende de mensagens Packet Too Big para adaptação da origem; IPv4 pode fragmentar em condições específicas. Bloquear indiscriminadamente ICMP pode prejudicar esse mecanismo.

A MTU efetiva do caminho é limitada pelo menor enlace atravessado. Túneis adicionam cabeçalhos; ajustar apenas uma ponta pode criar assimetria. Valide transferências nos dois sentidos em ambiente autorizado.'
        doc_command 'INTERMEDIÁRIO' 'tracepath -n example.org' 'Informe destino autorizado; -n evita resolução reversa.' '1?: [LOCALHOST] pmtu 1500
1: 192.168.1.1 1.2ms
2: no reply' 'PMTU inicial 1500; ausência de resposta de um salto não prova interrupção do encaminhamento.'
        doc_command 'INTERMEDIÁRIO' 'ping -4 -M do -s 1472 -c 3 example.org' 'Testa pacote IPv4 de 1500 bytes sem fragmentação, com cabeçalhos usuais; falha não prova problema de MTU.' '3 packets transmitted, 3 received, 0% packet loss' 'Payload 1472 mais 28 bytes de cabeçalhos IPv4/ICMP passou neste teste. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic 'ESTUDO DE CASO | Driver e enlace físico' 'Compare velocidade negociada, duplex e portadora. Erros CRC crescentes podem indicar cabo, transceptor ou porta defeituosa. Não force velocidade sem verificar as duas extremidades.'
        doc_command 'INTERMEDIÁRIO' 'ethtool eth0' 'Consulta negociação e estado do enlace Ethernet.' 'Speed: 1000Mb/s
Duplex: Full
Link detected: yes' 'O enlace negociou 1 Gbit/s full duplex; isso não mede vazão real. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic 'ESTUDO DE CASO | Identificação do driver' 'A versão do driver e firmware ajuda a correlacionar falhas com mudanças de kernel. Interfaces virtuais podem não fornecer todos os campos.'
        doc_command 'AVANÇADO' 'ethtool -i eth0' 'Consulta driver, firmware e identificação do barramento.' 'driver: e1000e
bus-info: 0000:00:19.0' 'Identifica o driver e dispositivo PCI ilustrativos para investigação. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        ;;
    4)
        doc_topic 'IPv4 e sub-redes' 'IPv4 representa endereços de 32 bits em quatro octetos decimais. O prefixo CIDR informa quantos bits pertencem à rede. A máscara /24 equivale a 255.255.255.0; /26 equivale a 255.255.255.192. Para calcular a rede, aplique AND binário entre endereço e máscara.

Exemplo: 192.168.10.70/26 pertence ao bloco 192.168.10.64 a 192.168.10.127. Em uma sub-rede convencional, .64 identifica a rede, .127 é broadcast e .65 a .126 são endereços de hosts. São 64 endereços totais e 62 utilizáveis. /31 em enlaces ponto a ponto e /32 para endereço individual são exceções à regra de subtrair dois.

O gateway deve ser alcançável conforme a configuração de enlace e rotas. Um endereço privado não é roteável globalmente na internet pública; NAT pode traduzir endereços, mas não substitui firewall nem DNS.'
        doc_topic '1. O endereço' 'IPv4 identifica origens e destinos usando quatro números de 0 a 255.

Pense no IP como um endereço de entrega.

A tabela de rotas decide o caminho; ARP ajuda a encontrar o endereço de enlace de vizinhos.

Fundamentação e aplicação: IPv4 possui 32 bits, representados por quatro octetos de 0 a 255. O endereço identifica uma interface lógica no contexto de roteamento. O prefixo determina quais bits representam a rede.

IPv4 possui 32 bits, representados em quatro octetos de 0 a 255. O endereço identifica uma interface no contexto de uma rede, não uma pessoa ou equipamento de forma permanente. DHCP pode alterar a atribuição ao longo do tempo.'
        doc_command 'BÁSICO' 'ip -4 addr show' 'Lista somente endereços IPv4. Parâmetros: -4: restringe a IPv4.' 'inet 192.168.1.20/24 brd 192.168.1.255 scope global eth0' 'IPv4 /24 com broadcast correspondente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '2. Prefixo e máscara' 'Em 192.168.10.42/24, os primeiros 24 bits identificam o prefixo.

A máscara é 255.255.255.0; a rede é 192.168.10.0 e o broadcast convencional é 192.168.10.255.

Os hosts normalmente usam .1 a .254. /31 e /32 têm regras diferentes.

Fundamentação e aplicação: A máscara separa bits de rede e host. /24 equivale a 255.255.255.0; em 192.168.1.20/24, a rede é 192.168.1.0. A operação AND entre endereço e máscara produz o endereço de rede.

O prefixo indica quantos bits pertencem à rede. Em /24, a máscara é 255.255.255.0; o AND binário entre endereço e máscara produz o endereço de rede. A comparação de prefixos orienta a decisão de entrega local.'
        doc_command 'INTERMEDIÁRIO' 'ipcalc 192.168.10.42/24' 'Calcula rede e broadcast; requer ipcalc, cuja saída varia por implementação.' 'Network: 192.168.10.0/24
Broadcast: 192.168.10.255
Hosts/Net: 254' 'Rede convencional com 254 endereços utilizáveis. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '3. Endereços especiais' '10/8, 172.16/12 e 192.168/16 são privados; 127/8 é loopback; 169.254/16 é link-local.

Um endereço privado ou link-local não comprova defeito.

Fundamentação e aplicação: 127.0.0.0/8 é reservado para loopback; 169.254.0.0/16 é link-local; 224.0.0.0/4 é multicast. Endereços especiais têm regras próprias e não devem ser tratados como endereços públicos comuns.

127.0.0.0/8 é reservado ao loopback; 169.254.0.0/16 é link-local; 224.0.0.0/4 é multicast. Endereços de documentação não devem ser tratados como destinos públicos reais. O significado depende do bloco e do contexto.'
        doc_command 'BÁSICO' 'ip -4 addr show scope global' 'Filtra escopo global; inclui IPs privados. Parâmetros: -4: restringe a IPv4.' 'inet 192.168.1.20/24 scope global eth0' 'Escopo global não significa IP público. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '4. Campos do ip a' 'inet identifica IPv4. brd é broadcast.

scope host limita ao computador, link ao enlace e global indica escopo mais amplo. peer indica o outro extremo.

metric é a prioridade da rota de prefixo, não latência. label é um rótulo administrativo.

Fundamentação e aplicação: O campo inet apresenta endereço e prefixo; brd indica broadcast quando aplicável; scope informa alcance. A validade descreve o tempo de uso do endereço, não o tempo de atividade da interface.

inet indica IPv4; brd representa broadcast quando aplicável; scope delimita o alcance. O prefixo acompanha o endereço após a barra. Uma interface pode possuir múltiplos endereços IPv4 com funções distintas.'
        doc_command 'BÁSICO' 'ip -o -4 addr show' 'Mostra endereços e prefixos em linhas compactas. Parâmetros: -o: uma linha por registro; -4: restringe a IPv4.' '2: eth0 inet 192.168.1.20/24 scope global eth0' 'Uma linha por endereço IPv4. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '5. Atributos e validade' 'dynamic não comprova DHCP.

secondary indica endereço secundário.

noprefixroute evita a rota automática de prefixo. valid_lft indica validade e preferred_lft indica preferência para novas comunicações. forever significa ausência de prazo configurado.

Fundamentação e aplicação: Endereços podem ser configurados manualmente ou por DHCP. preferred_lft e valid_lft representam tempos distintos; atributos como secondary descrevem a configuração. Verifique o gerenciador responsável antes de alterar um endereço.

valid_lft indica por quanto tempo o endereço permanece válido; preferred_lft indica o período preferencial. A origem dinâmica não prova que DHCP está saudável neste instante. Compare tempos e logs do gerenciador responsável.'
        doc_command 'INTERMEDIÁRIO' 'nmcli device show eth0' 'Consulta IP, gateway, DNS e dados DHCP quando gerenciados pelo NetworkManager.' 'GENERAL.STATE: 100 (connected)
IP4.ADDRESS[1]: 192.168.1.20/24
IP4.GATEWAY: 192.168.1.1' 'NetworkManager informa conexão e gateway. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. Comparando duas sub-redes' 'Com /26, a máscara é 255.255.255.192.

A rede 192.168.10.0/26 vai de .0 até .63, com hosts convencionais de .1 a .62.

O endereço .70 pertence à rede seguinte, .64/26.

Para chegar a outro prefixo, normalmente é necessária uma rota.

Fundamentação e aplicação: Dois hosts com /24 e prefixos 192.168.1.0 e 192.168.2.0 normalmente precisam de roteamento entre eles. A decisão local depende da máscara e da tabela de rotas, não apenas da aparência dos números.

192.168.1.20/24 e 192.168.2.20/24 pertencem a redes distintas. Já com /16 pertencem ao mesmo prefixo. Máscaras divergentes entre extremos podem gerar comunicação assimétrica, mesmo com endereços aparentemente próximos.'
        doc_command 'INTERMEDIÁRIO' 'ipcalc 192.168.10.70/26' 'Confere máscara e limites da sub-rede de exemplo.' 'Network: 192.168.10.64/26
Broadcast: 192.168.10.127
Hosts/Net: 62' 'Faixa utilizável de .65 a .126. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '7. IP privado, público e NAT' 'O endereço privado pode acessar a internet por um roteador que realiza NAT.

Um IP com scope global no Linux não é necessariamente público.

Para descobrir o caminho escolhido pelo kernel, use ip -4 route get 192.0.2.1; essa consulta não envia pacotes ao destino.

Fundamentação e aplicação: As faixas privadas RFC 1918 são 10/8, 172.16/12 e 192.168/16. NAT pode permitir acesso externo compartilhado, mas não é obrigatório para roteamento privado. Nem todo endereço fora dessas faixas é público roteável.

RFC 1918 reserva 10/8, 172.16/12 e 192.168/16 para redes privadas. NAT pode traduzir origem e portas para compartilhar um endereço externo. NAT não substitui política de firewall e endereço público não implica serviço acessível.'
        doc_command 'INTERMEDIÁRIO' 'ip -4 route get 192.0.2.1' 'Consulta decisão local de rota sem enviar pacote; observe dev, via e src.' '192.0.2.1 via 192.168.1.1 dev eth0 src 192.168.1.20' 'Kernel selecionou gateway, interface e origem. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'AVANÇADO' 'sudo nft list ruleset' 'Consulta regras nftables, inclusive NAT se configurado; pode revelar políticas sensíveis. Parâmetros: sudo: requer autorização administrativa.' 'table inet filter {
    chain input {
        type filter hook input priority filter; policy drop;
    }
}' 'Política de entrada descarta tráfego não permitido por regras. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'INTERMEDIÁRIO' 'ip -4 route show table local' 'Exibe rotas locais e de broadcast do kernel.' 'local 192.168.1.20 dev eth0 proto kernel scope host src 192.168.1.20' 'A rota local entrega pacotes ao próprio host; não revela o endereço público do NAT.'
        doc_topic '8. Máscaras, prefixos e sub-redes' 'Uma sub-rede é como um bairro.

Em IPv4, /24 representa 24 bits de prefixo e 8 bits restantes: 256 endereços, normalmente 254 para hosts. /26 deixa 6 bits: 64 endereços, normalmente 62 para hosts. /31 e /32 são casos especiais.

IPv6 usa prefixos também; /64 é comum em redes com SLAAC.

Fundamentação e aplicação: Para um prefixo /n, existem 2 elevado a (32-n) endereços. Em sub-redes convencionais, rede e broadcast não são atribuídos a hosts; /31 ponto a ponto e /32 têm regras específicas.

Cada bit adicional de prefixo divide o bloco em dois. Um /25 contém 128 endereços; em uma LAN convencional, rede e broadcast deixam 126 utilizáveis. /31 em ponto a ponto e /32 têm regras diferentes.'
        doc_command 'MODERNO' 'ip route show' 'Consulta rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0 metric 100' 'Rota padrão com métrica 100; não mede latência.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'route -n' 'Mostra tabela IPv4 clássica sem resolução de nomes; não cobre todo o roteamento por políticas.' 'Destination Gateway Genmask Flags Metric Ref Use Iface
0.0.0.0 192.168.1.1 0.0.0.0 UG 100 0 0 eth0' 'Rota padrão via gateway na eth0. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_topic '9. Dividindo uma rede' '192.168.10.0/24 pode ser dividida em quatro /26: .0, .64, .128 e .192.

Na primeira, .0 é a rede, .1 a .62 são hosts e .63 é broadcast.

A próxima começa em .64.

O prefixo, e não apenas os primeiros números do IP, define a sub-rede.

Fundamentação e aplicação: Dividir /24 em /26 acrescenta dois bits de rede e gera quatro blocos de 64 endereços. Os limites são .0, .64, .128 e .192. Planeje capacidade e crescimento antes de distribuir blocos.

Dividir um /24 em quatro /26 produz blocos iniciados em 0, 64, 128 e 192. Planeje capacidade, gateways e crescimento antes de atribuir endereços. Evite sobreposição entre redes que precisam ser roteadas.'
        doc_command 'INTERMEDIÁRIO' 'ip -4 route show scope link' 'Mostra rotas de alcance local na tabela principal. Parâmetros: -4: restringe a IPv4.' '192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'Rede diretamente conectada, sem gateway intermediário. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_topic '10. Exercício prático' '192.168.10.80 está no mesmo prefixo do exemplo /24.

Isso não garante comunicação: VLAN e firewall também importam.

Consulte ip -4 address show, ip -4 route show e ip neigh show.

O gateway não é necessariamente .1.

Fundamentação e aplicação: Calcule a rede a partir do IP e prefixo, identifique o intervalo e compare o gateway. O gateway precisa ser alcançável conforme as rotas e o tipo de enlace; não precisa terminar em .1.

Calcule rede, broadcast e faixa de hosts antes de consultar a ferramenta. Compare o resultado com a rota conectada. Um cálculo correto não garante que o endereço esteja livre ou autorizado.'
        doc_command 'BÁSICO' 'ip -4 address show' 'Lista somente endereços IPv4. Parâmetros: -4: restringe a IPv4.' 'inet 192.168.1.20/24 brd 192.168.1.255 scope global eth0' 'IPv4 /24 com broadcast correspondente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip -4 route show' 'Restringe a listagem às rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0
192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'A rota conectada usa entrega local; a padrão aponta para o gateway.'
        doc_command 'INTERMEDIÁRIO' 'ip neigh show' 'Mostra vizinhos IP e MAC; FAILED indica falha de resolução local, não necessariamente falha do destino.' '192.168.1.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'REACHABLE indica confirmação recente do vizinho IPv4, não que ele seja necessariamente o gateway. Confira a rota padrão separadamente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '11. Calculando uma rede /26' 'Em 192.168.10.70/26, o bloco tem 64 endereços.

Os blocos começam em 0, 64, 128 e 192.

A rede é .64, o broadcast .127 e os hosts convencionais vão de .65 a .126.

A máscara é 255.255.255.192.

Fundamentação e aplicação: Em 192.168.1.70/26, a rede é .64, broadcast .127 e intervalo convencional de hosts .65 a .126. A máscara é 255.255.255.192. O próximo bloco começa em .128.

Para 192.168.10.70/26, o bloco começa em 64 e termina em 127; hosts convencionais vão de 65 a 126. O endereço 70 pertence a esse intervalo. O próximo bloco começa em 128.'
        doc_topic '12. Rotas mais específicas' 'Uma rota /24 prevalece sobre uma /16 correspondente, na mesma tabela de roteamento, pelo maior prefixo.

A rota /0 atende destinos sem correspondência mais específica.

Políticas de roteamento podem selecionar tabelas diferentes.

Fundamentação e aplicação: O roteamento escolhe o maior prefixo correspondente dentro da tabela selecionada. Métricas ajudam a escolher rotas comparáveis; regras de política podem selecionar outra tabela antes dessa decisão.

A seleção de rota normalmente prefere o prefixo mais longo dentro da tabela consultada. Regras de política podem escolher outra tabela antes dessa comparação. Métrica resolve preferências entre rotas comparáveis, não substitui o prefixo.'
        doc_command 'AVANÇADO' 'ip rule show' 'Mostra regras de seleção de tabelas; examine prioridades antes de interpretar rotas.' '0: from all lookup local
32766: from all lookup main
32767: from all lookup default' 'Regras consultadas por prioridade numérica crescente. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'AVANÇADO' 'ip route show table all' 'Lista rotas de todas as tabelas IPv4.' 'default via 192.168.1.1 dev eth0
local 192.168.1.20 dev eth0 table local proto kernel scope host' 'Rota padrão e rota local pertencem a tabelas distintas. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'AVANÇADO' 'ip -4 route get 192.0.2.10 from 192.168.1.20' 'Simula a decisão de roteamento com origem explícita, sem enviar pacote.' '192.0.2.10 from 192.168.1.20 via 192.168.1.1 dev eth0 uid 1000' 'A origem pode influenciar regras de política. O resultado não garante resposta do destino.'
        doc_topic 'ESTUDO DE CASO | Roteamento efetivo e múltiplas interfaces' 'Uma rota padrão não basta para determinar o caminho. Regras de política, tabelas alternativas e origem podem mudar a escolha. Investigue sem modificar a tabela.'
        doc_command 'INTERMEDIÁRIO' 'ip route get 192.0.2.10' 'Consulta a decisão de roteamento para um destino de documentação.' '192.0.2.10 via 192.168.1.1 dev eth0 src 192.168.1.20' 'A rota selecionada usa eth0, gateway e origem indicados; não envia pacotes. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_topic 'ESTUDO DE CASO | Conflito de endereço IPv4' 'Conflitos podem produzir comunicação intermitente. Compare vizinhança, registros DHCP e MACs; entradas ARP podem mudar legitimamente em alta disponibilidade.'
        doc_command 'AVANÇADO' 'sudo arping -D -I eth0 -c 3 192.168.1.20' 'Sonda duplicidade no enlace autorizado; use a implementação iputils e um endereço candidato ainda não atribuído. Execute apenas em rede autorizada; -D seleciona detecção de duplicidade, -I define a interface e -c limita as sondas. Parâmetros: sudo: requer autorização administrativa.' 'Received 0 response(s)' 'Nenhuma resposta observada durante a sonda; não garante ausência absoluta de conflito. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        ;;
    5)
        doc_topic 'IPv6 e seu funcionamento' 'IPv6 utiliza endereços de 128 bits, escritos em hexadecimal. Zeros à esquerda de cada grupo podem ser omitidos e uma sequência contínua de grupos zero pode ser comprimida uma única vez com ::. IPv6 não utiliza broadcast: multicast atende funções de descoberta e distribuição seletiva.

Neighbor Discovery usa ICMPv6 para descobrir vizinhos e roteadores. Router Advertisements podem anunciar prefixos, parâmetros e rota padrão; SLAAC permite formar endereços automaticamente. DHCPv6 pode fornecer endereços ou outros parâmetros, mas a rota padrão normalmente é aprendida por RA. Bloquear indiscriminadamente ICMPv6 pode prejudicar descoberta e Path MTU Discovery.

Uma interface pode possuir simultaneamente endereço link-local, global e temporário. A seleção de origem depende do destino e das políticas do sistema. O prefixo 2001:db8::/32 é reservado para documentação e não deve ser tratado como destino público real.'
        doc_topic '1. Como ler o endereço' 'IPv6 usa oito grupos hexadecimais de 16 bits.

Zeros iniciais podem ser omitidos; :: substitui uma sequência de grupos zero uma única vez.

Fundamentação e aplicação: IPv6 possui 128 bits. Zeros à esquerda de cada grupo podem ser omitidos e uma única sequência de grupos zero pode virar ::. A representação muda, mas o valor binário permanece igual.

IPv6 possui 128 bits em oito grupos hexadecimais. Zeros à esquerda podem ser omitidos e uma sequência de grupos zero pode ser comprimida uma única vez com ::. A forma textual não altera o valor binário.'
        doc_command 'BÁSICO' 'ip -6 addr show' 'Lista endereços IPv6 e prefixos. Parâmetros: -6: restringe a IPv6.' 'inet6 fe80::20/64 scope link
inet6 2001:db8:1::20/64 scope global' 'Endereços de enlace e global ilustrativo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '2. Exemplo de prefixo' '2001:db8::10/64 equivale a 2001:0db8:0000:0000:0000:0000:0000:0010/64.

Os primeiros quatro grupos formam o prefixo.

Esse endereço é reservado para documentação.

Fundamentação e aplicação: Um /64 separa os primeiros 64 bits do restante. É o tamanho habitual para SLAAC em redes comuns, não uma regra universal de todos os enlaces. O prefixo de documentação 2001:db8::/32 não é destinado à internet pública.

Em 2001:db8:1:2::10/64, os primeiros 64 bits identificam o prefixo e os restantes identificam a interface dentro dele. 2001:db8::/32 é reservado para documentação. /64 é usual em redes com SLAAC, não obrigatório em toda rota.'
        doc_command 'BÁSICO' 'ip -6 route show' 'Mostra rotas IPv6 da tabela principal. Parâmetros: -6: restringe a IPv6.' 'default via fe80::1 dev eth0 proto ra metric 1024' 'Rota padrão IPv6 aprendida por anúncio de roteador. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_topic '3. Tipos de endereço' '::1 é loopback; fe80::/10 é link-local; fc00::/7 é ULA.

Uma interface pode ter vários endereços ao mesmo tempo.

IPv6 usa multicast, não broadcast, e Neighbor Discovery via ICMPv6 em vez de ARP.

Fundamentação e aplicação: Link-local serve à comunicação no enlace; ULA permite endereçamento local; global unicast pode ser roteado conforme política. IPv6 não possui broadcast: utiliza multicast para diversas funções de descoberta.

::1 é loopback; fe80::/10 é link-local; fc00::/7 corresponde a ULA; ff00::/8 é multicast. Endereços globais não garantem acesso externo. IPv6 não usa broadcast como IPv4.'
        doc_command 'BÁSICO' 'ping -6 -c 3 ::1' 'Testa loopback IPv6 sem depender da rede externa.' '3 packets transmitted, 3 received, 0% packet loss' 'Loopback IPv6 funciona; não testa rede externa. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '4. Configuração e atributos' 'Router Advertisements podem anunciar prefixos e roteadores.

SLAAC permite autoconfiguração; DHCPv6 fornece endereços ou parâmetros. temporary indica endereço temporário.

tentative indica verificação de duplicidade.

dadfailed indica falha nessa verificação.

Fundamentação e aplicação: RA informa parâmetros do roteador e prefixos; SLAAC permite gerar endereços; DHCPv6 pode fornecer configuração adicional. A rota padrão normalmente é aprendida por RA. DAD verifica duplicidade antes do uso normal.

Router Advertisements anunciam parâmetros de rede e podem indicar prefixos para SLAAC. DHCPv6 pode fornecer endereços ou opções adicionais. A rota padrão normalmente é aprendida por RA, não pelo DHCPv6.'
        doc_command 'INTERMEDIÁRIO' 'ip -6 neigh show' 'Consulta descoberta de vizinhos e estados NUD. Parâmetros: -6: restringe a IPv6.' 'fe80::1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'Vizinho IPv6 confirmado por descoberta de vizinhança. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'sudo tcpdump -ni eth0 -c 10 icmp6' 'Observa mensagens ICMPv6, inclusive anúncios se presentes; captura autorizada. Parâmetros: sudo: requer autorização administrativa.' 'IP6 fe80::20 > ff02::1:ff00:1: ICMP6, neighbor solicitation' 'Solicitação de vizinhança procura o endereço de enlace do alvo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'ip -6 rule show' 'Mostra regras que selecionam tabelas IPv6 por prioridade.' '0: from all lookup local
32766: from all lookup main' 'Números menores são consultados primeiro. Regras extras podem modificar o caminho.'
        doc_topic '5. Campos e validade' 'inet6 identifica IPv6. scope indica alcance.

peer identifica outro extremo quando informado. deprecated indica perda de preferência.

noprefixroute evita a rota automática de prefixo. preferred_lft e valid_lft são os prazos de preferência e validade.

Fundamentação e aplicação: inet6 indica a família; scope delimita o alcance; preferred_lft define preferência para novas comunicações e valid_lft define validade. Um endereço deprecated ainda pode servir a conexões existentes enquanto válido.

Um endereço tentative aguarda detecção de duplicidade; dadfailed indica falha nesse processo. Deprecated continua válido, mas normalmente deixa de ser preferido para novas conexões. Os tempos de validade e preferência são distintos.'
        doc_command 'BÁSICO' 'ip -6 addr show tentative' 'Lista endereços em verificação de duplicidade. Parâmetros: -6: restringe a IPv6.' 'inet6 2001:db8:1::20/64 scope global tentative' 'Endereço ainda em verificação de duplicidade. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. Por que existem vários IPv6?' 'É normal encontrar um endereço link-local e um ou mais endereços de escopo global na mesma interface.

Endereços temporários podem ajudar na privacidade de conexões de saída.

O sistema escolhe a origem conforme regras de seleção e a rota disponível.

Fundamentação e aplicação: Uma interface pode ter endereços estáveis e temporários simultaneamente. A seleção de origem considera destino, escopo e políticas. Endereços temporários podem reduzir rastreamento, mas não garantem anonimato.

Uma interface pode ter link-local, endereço estável e temporário simultaneamente. A seleção de origem considera escopo, prefixo e políticas. Endereços temporários ajudam na privacidade, mas não garantem anonimato.'
        doc_command 'BÁSICO' 'ip -6 addr show scope global' 'Mostra endereços de escopo global, inclusive temporários e ULA. Parâmetros: -6: restringe a IPv6.' 'inet6 2001:db8:1::20/64 scope global dynamic' 'dynamic indica endereço não marcado como permanente; não distingue SLAAC de DHCPv6. Consulte o gerenciador de rede. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '7. Identificando o enlace correto' 'O mesmo endereço link-local pode existir em enlaces diferentes.

Por isso, um destino como fe80::1%eth0 inclui a identificação da interface.

A rota padrão IPv6 frequentemente aponta para um roteador link-local.

O símbolo % não faz parte dos 128 bits do endereço.

Fundamentação e aplicação: Endereços link-local podem repetir em interfaces diferentes. O identificador de zona, como %eth0, informa qual enlace usar. Sem essa informação, o destino pode ser ambíguo.

Endereços link-local podem repetir-se em enlaces diferentes. Por isso fe80::1%eth0 identifica também a zona de interface. Um destino global geralmente não exige esse identificador explícito.'
        doc_command 'INTERMEDIÁRIO' 'ping -6 -c 3 fe80::1%eth0' 'Testa vizinho link-local de exemplo; substitua endereço e interface reais.' '3 packets transmitted, 3 received, 0% packet loss' 'Vizinho link-local respondeu pela interface eth0. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '8. Exercício prático' 'Use ip -6 address show, ip -6 route show e ip -6 neigh show.

Ter fe80:: não comprova acesso externo.

Investigue rota padrão, anúncios de roteador e ICMPv6.

Fundamentação e aplicação: Compare endereço, rota e vizinhança IPv6 antes de testar serviços. Um endereço global sozinho não garante rota padrão nem DNS. Use um destino autorizado e diferencie falha de resolução de falha de transporte.

Compare endereços, rota padrão e vizinhos IPv6. Teste primeiro loopback, depois vizinho autorizado e destino remoto. Não use o sucesso do IPv4 como prova de funcionamento IPv6.'
        doc_command 'BÁSICO' 'ip -6 address show' 'Lista endereços IPv6 e prefixos. Parâmetros: -6: restringe a IPv6.' 'inet6 fe80::20/64 scope link
inet6 2001:db8:1::20/64 scope global' 'Endereços de enlace e global ilustrativo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip -6 route show' 'Mostra rotas IPv6 da tabela principal. Parâmetros: -6: restringe a IPv6.' 'default via fe80::1 dev eth0 proto ra metric 1024' 'Rota padrão IPv6 aprendida por anúncio de roteador. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'INTERMEDIÁRIO' 'ip -6 neigh show' 'Consulta descoberta de vizinhos e estados NUD. Parâmetros: -6: restringe a IPv6.' 'fe80::1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'Vizinho IPv6 confirmado por descoberta de vizinhança. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '9. Unicast, anycast e multicast' 'Unicast identifica uma interface.

Anycast permite alcançar uma entre interfaces que compartilham um endereço, segundo o roteamento.

Multicast entrega mensagens a membros de um grupo.

IPv6 não utiliza broadcast.

Referência: RFC 4291.

Fundamentação e aplicação: Unicast entrega a um destino; anycast usa o mesmo endereço em múltiplos nós e o roteamento seleciona um deles; multicast entrega a membros de um grupo. Anycast não garante menor latência geográfica.

Unicast identifica um destino individual; anycast atribui o mesmo endereço a múltiplos pontos e o roteamento seleciona um deles; multicast entrega a membros de um grupo. Neighbor Discovery utiliza multicast e ICMPv6.'
        doc_command 'INTERMEDIÁRIO' 'ip maddr show' 'Consulta grupos multicast associados às interfaces.' '2: eth0
inet6 ff02::1
inet6 ff02::1:ff00:20' 'Grupos multicast inscritos na interface. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'ip -6 maddr show dev eth0' 'Consulta associações multicast IPv6 da interface.' '2: eth0
    inet6 ff02::1
    inet6 ff02::1:ff00:20' 'ff02 indica escopo de enlace; o segundo grupo é usado na descoberta de vizinhos para endereço correspondente.'
        doc_topic '10. Vida útil na coleta' 'Se um endereço tem preferred_lft de 300 segundos e valid_lft de 600, ele perde preferência primeiro e deixa de ser válido depois, salvo renovação.

Os valores são uma fotografia do instante da consulta.

Fundamentação e aplicação: Tempos de vida podem ser renovados por anúncios ou configuração. Após perder preferência, o endereço normalmente não é escolhido para novas conexões quando há alternativa; após expirar a validade, deixa de ser utilizável.

Um endereço pode permanecer válido depois de perder preferência. Observe os tempos em duas coletas e compare com anúncios do roteador. A expiração pode afetar novas conexões ou remover o endereço quando termina a validade.'
        doc_command 'BÁSICO' 'ip -6 addr show deprecated' 'Lista endereços depreciados, ainda possivelmente válidos. Parâmetros: -6: restringe a IPv6.' 'inet6 2001:db8:1::20/64 scope global deprecated
valid_lft 600sec preferred_lft 0sec' 'Endereço ainda válido, mas não preferido para novas origens. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic 'ESTUDO DE CASO | IPv6 e seleção de rota' 'Um endereço link-local não basta para alcançar redes externas. Verifique rota padrão, escopo e origem selecionada. ICMPv6 é essencial para descoberta de vizinhos e MTU do caminho.'
        doc_command 'INTERMEDIÁRIO' 'ip -6 route get 2001:db8::10' 'Consulta a rota IPv6 para endereço reservado à documentação. Parâmetros: -6: restringe a IPv6.' '2001:db8::10 via fe80::1 dev eth0 src 2001:db8:1::20' 'O exemplo mostra gateway link-local e origem global de documentação; não prova conectividade. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_topic 'ESTUDO DE CASO | Multicast e descoberta' 'A associação a grupos multicast permite receber mensagens destinadas a grupos. Não confunda inscrição multicast com existência de rota externa.'
        doc_command 'BÁSICO' 'ip maddr show dev eth0' 'Lista grupos multicast IPv6 da interface. Parâmetros: dev: limita à interface indicada.' 'inet6 ff02::1
inet6 ff02::1:ff00:20' 'Grupo de todos os nós e grupo solicited-node ilustrativo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        ;;
    6)
        doc_topic 'Estados, flags e atributos' 'O kernel distingue intenção administrativa, disponibilidade do enlace e propriedades dos endereços. A flag UP indica habilitação administrativa; LOWER_UP indica que a camada inferior reporta disponibilidade. O campo state descreve o estado operacional. Esses sinais não são equivalentes a conectividade de aplicação.

Uma interface Ethernet habilitada sem cabo pode apresentar UP e NO-CARRIER com state DOWN. Uma interface loopback pode apresentar UNKNOWN e funcionar normalmente. Em Wi-Fi, autenticação e associação também influenciam o acesso.

Atributos como tentative e deprecated pertencem ao endereço, não à interface inteira. Um endereço IPv6 tentative está passando por verificação de duplicidade; deprecated continua válido durante sua vida útil restante, mas normalmente não é preferido para novas conexões. Correlacione os campos com rotas e eventos antes de diagnosticar.'
        doc_topic '1. Ligado não significa conectado' 'Imagine uma televisão ligada sem antena.

A flag UP é a habilitação administrativa.

LOWER_UP indica camada inferior ativa.

O campo state informa a condição operacional.

Fundamentação e aplicação: Estado administrativo indica intenção de habilitar; estado operacional indica condição observada. Uma placa habilitada sem cabo pode manter UP administrativo e não ter portadora.

UP administrativo significa que o kernel foi autorizado a usar a interface. LOWER_UP indica sinal da camada inferior quando o driver o informa. Mesmo com ambos presentes, DHCP, autenticação e roteamento podem falhar.'
        doc_command 'BÁSICO' 'ip -br link' 'Resume estados operacionais e flags. Parâmetros: -br: formato resumido.' 'lo UNKNOWN 00:00:00:00:00:00
eth0 UP 02:00:00:00:00:20' 'Resumo de estados e endereços de enlace. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'nmcli -f DEVICE,TYPE,STATE,CONNECTION device status' 'Resume o estado das interfaces na perspectiva do NetworkManager.' 'DEVICE TYPE STATE CONNECTION
eth0 ethernet connected LAN
wlan0 wifi disconnected --' 'A Ethernet tem perfil ativo; Wi-Fi não está associado. Isso não prova resolução DNS.'
        doc_topic '2. Estados principais' 'UP: operacionalmente ativa.

DOWN: inativa.

UNKNOWN: kernel não determina o estado, comum em loopback e interfaces virtuais.

Fundamentação e aplicação: O estado UP representa operação conforme o kernel; DOWN indica indisponibilidade operacional; UNKNOWN significa que o estado não é determinado. Loopback frequentemente apresenta UNKNOWN sem defeito.

DOWN pode refletir desativação administrativa ou condição operacional. UNKNOWN é comum em dispositivos sem informação de portadora convencional. Compare flags e tipo de interface antes de classificar o estado como defeito.'
        doc_command 'BÁSICO' 'cat /sys/class/net/eth0/operstate' 'Consulta estado operacional informado pelo kernel.' 'up' 'Kernel informa estado operacional ativo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '3. Outros estados' 'DORMANT: aguarda evento externo, como autenticação.

LOWERLAYERDOWN: camada inferior inativa.

TESTING: em teste.

NOTPRESENT: dispositivo ausente.

Fundamentação e aplicação: DORMANT pode indicar espera por autenticação; LOWERLAYERDOWN indica dependência inferior indisponível; NOTPRESENT e TESTING são estados previstos pelo modelo operacional. Nem todos os drivers reportam todos os estados.

DORMANT pode indicar espera por autenticação ou outro evento externo; LOWERLAYERDOWN indica dependência inferior indisponível. NOTPRESENT e TESTING têm significados próprios no modelo operacional do kernel. Nem todo driver reporta todos os estados.'
        doc_command 'INTERMEDIÁRIO' 'networkctl status eth0' 'Consulta estado no systemd-networkd quando disponível.' 'State: routable (configured)
Address: 192.168.1.20' 'networkd informa interface configurada e roteável, não acesso à internet. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '4. Interpretação prática' 'Compare state, UP e LOWER_UP.

Nenhum desses indicadores sozinho confirma acesso à internet.

Consulte ip link show.

Fundamentação e aplicação: Compare flags e estado com o tipo de interface. LOWER_UP indica sinal da camada inferior reportado pelo driver; não prova endereço, rota ou acesso à aplicação.

Uma interface com UP e sem LOWER_UP pode estar habilitada sem portadora. Verifique cabo, associação Wi-Fi ou interface inferior. Um endereço ainda configurado não demonstra que os quadros estão sendo entregues.'
        doc_command 'BÁSICO' 'ip link show' 'Lista interfaces, flags e MTU.' '2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP' 'Interface habilitada e com portadora. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip link show dev eth0' 'Compare UP, LOWER_UP e state. Parâmetros: dev: limita à interface indicada.' '2: eth0: <UP,LOWER_UP> mtu 1500 state UP' 'UP administrativo e portadora presentes. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '5. Três situações comuns' 'UP com LOWER_UP: o enlace está disponível, mas ainda pode faltar IP ou rota.

UP com NO-CARRIER: a interface foi habilitada, mas não detecta portadora.

UNKNOWN em lo: pode ser perfeitamente normal.

Compare os indicadores antes de concluir que existe uma falha.

Fundamentação e aplicação: Sem portadora, investigue cabo, rádio ou vínculo virtual. Com portadora e sem endereço, investigue configuração. Com endereço e sem acesso remoto, investigue rota, vizinhança, filtragem e serviço.

Separe três hipóteses: ausência de portadora, ausência de configuração IP e falha de rota. Cada uma exige evidência diferente. Reiniciar toda a rede pode ocultar a causa e interromper conexões saudáveis.'
        doc_command 'INTERMEDIÁRIO' 'ethtool eth0' 'Observe Link detected; não comprova acesso IP.' 'Speed: 1000Mb/s
Duplex: Full
Link detected: yes' 'Enlace ativo e negociação informada pelo driver. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. Como ler as flags' 'São etiquetas entre < e > que descrevem capacidades e condições da interface.

UP indica habilitação administrativa.

LOWER_UP indica camada inferior ativa.

NO-CARRIER indica ausência de portadora.

Fundamentação e aplicação: Flags são indicadores independentes e podem coexistir. UP é administrativo, LOWER_UP indica camada inferior e MULTICAST indica capacidade. Não interprete uma flag isoladamente como diagnóstico completo.

As flags são propriedades simultâneas, não etapas sequenciais. BROADCAST e MULTICAST descrevem capacidades; UP é administrativo; RUNNING tem semântica histórica. Leia o conjunto junto ao estado operacional.'
        doc_command 'INTERMEDIÁRIO' 'ip -d link show dev eth0' 'Exibe flags e atributos detalhados. Parâmetros: -d: detalhes adicionais; dev: limita à interface indicada.' '2: eth0: <UP,LOWER_UP> mtu 1500 state UP
promiscuity 0' 'promiscuity 0 indica contador de referências ao modo promíscuo igual a zero; não exclui outros mecanismos de captura. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '7. Tipos de comunicação' 'BROADCAST permite comunicação coletiva no domínio correspondente.

MULTICAST indica suporte a grupos.

LOOPBACK identifica comunicação interna.

POINTOPOINT indica ligação entre extremos.

NOARP indica ausência de ARP nessa interface.

Fundamentação e aplicação: Broadcast entrega ao domínio local correspondente; multicast atende grupos; point-to-point representa enlace entre extremos. IPv6 usa multicast em vez de broadcast. A capacidade da interface não demonstra tráfego efetivo.

POINTOPOINT indica enlace entre extremos; LOOPBACK permite comunicação interna; MULTICAST indica suporte a grupos. Uma interface sem BROADCAST pode funcionar normalmente em um túnel.'
        doc_command 'INTERMEDIÁRIO' 'ip maddr show dev eth0' 'Consulta endereços multicast associados à interface. Parâmetros: dev: limita à interface indicada.' '2: eth0
link 01:00:5e:00:00:01
inet 224.0.0.1' 'Associação multicast de enlace e IPv4. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '8. Recepção e agregação' 'PROMISC amplia a recepção de quadros; não prova invasão.

ALLMULTI recebe todos os quadros multicast.

MASTER e SLAVE indicam papéis de agregação quando presentes.

RUNNING é um indicador histórico de disponibilidade.

Fundamentação e aplicação: PROMISC permite receber quadros além dos normalmente destinados à interface; ALLMULTI amplia recepção multicast. Bridges e ferramentas de captura podem usar esses modos legitimamente. Avalie configuração e contexto.

PROMISC permite receber quadros além dos normalmente destinados à interface; bridges e captura podem solicitá-lo. ALLMULTI amplia recepção multicast. SLAVE e MASTER podem refletir relações de agregação, conforme o tipo de dispositivo.'
        doc_command 'INTERMEDIÁRIO' 'cat /proc/net/bonding/bond0' 'Consulta modo e estado de bond existente.' 'Bonding Mode: fault-tolerance (active-backup)
Currently Active Slave: eth0
MII Status: up' 'Bond usa redundância com eth0 ativa. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '9. Atributos dos endereços' 'dynamic, secondary, temporary, tentative, dadfailed, deprecated e noprefixroute descrevem endereços, não a interface inteira.

Consulte man ip-link e man ip-address para detalhes.

Fundamentação e aplicação: Atributos de endereço descrevem origem, validade ou comportamento de configuração. tentative indica verificação de duplicidade em andamento; dadfailed indica falha dessa verificação. Não são estados administrativos da placa.

Flags de endereço não são flags de enlace. tentative e dadfailed relacionam-se à detecção de duplicidade IPv6; deprecated indica preferência expirada. Um endereço secundário IPv4 pode coexistir com o primário.'
        doc_command 'BÁSICO' 'man ip-link' 'Consulta a documentação local de interfaces.' 'IP-LINK(8)
NAME
    ip-link - network device configuration' 'Consulte SYNOPSIS e OPTIONS para sintaxe e atributos; q encerra a leitura.'
        doc_command 'BÁSICO' 'man ip-address' 'Consulta a documentação local de endereços.' 'IP-ADDRESS(8)
NAME
    ip-address - protocol address management' 'A seção OPTIONS descreve prefixo, escopo e validade; q encerra a leitura.'
        doc_command 'BÁSICO' 'ip addr show dev eth0' 'Exibe atributos e validade dos endereços. Parâmetros: dev: limita à interface indicada.' 'inet 192.168.1.20/24 scope global dynamic eth0
valid_lft 3600sec preferred_lft 3600sec' 'Endereço válido e preferido por mais uma hora. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '10. Interpretando uma combinação' 'Em <BROADCAST,MULTICAST,UP,LOWER_UP>, a interface suporta broadcast e multicast, está habilitada e possui camada inferior ativa.

Isso não informa se recebeu IP por DHCP.

As flags são pistas complementares, não um diagnóstico completo.

Fundamentação e aplicação: A combinação indica capacidades e condições locais. Para concluir conectividade, confirme endereço, prefixo, rota e resposta do serviço. Uma interface operacional pode estar em VLAN incorreta.

UP, LOWER_UP e MULTICAST descrevem dimensões diferentes. A combinação não confirma endereço válido ou rota padrão. Compare com a configuração esperada para a função da interface.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show dev eth0' 'Compara flags e contadores de tráfego. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped
100000 1000 2 3
TX: bytes packets errors dropped
80000 800 0 0' 'Contadores acumulados; compare diferenças entre amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '11. Estados de endereços e interfaces' 'Uma interface pode estar UP enquanto um endereço IPv6 está tentative.

Nesse caso, a interface funciona, mas o endereço ainda passa pela verificação de duplicidade.

Separe sempre os atributos do endereço das flags do dispositivo.

Fundamentação e aplicação: Estado do endereço e estado do enlace são independentes. Um IPv6 tentative ainda não está pronto para uso normal, mesmo com portadora. Um endereço configurado pode permanecer após perda de enlace.

O estado operacional pode mudar sem remoção imediata dos endereços. Da mesma forma, um endereço pode expirar com o enlace ativo. Monitore eventos de link e address separadamente.'
        doc_command 'BÁSICO' 'ip -6 addr show dadfailed' 'Identifica falhas de detecção de duplicidade IPv6. Parâmetros: -6: restringe a IPv6.' 'inet6 2001:db8:1::20/64 scope global tentative dadfailed' 'Detecção de duplicidade falhou; investigue conflito antes de usar. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '12. Comparando sinais' 'UP com NO-CARRIER sugere que a interface foi habilitada, mas não detecta enlace.

UP com LOWER_UP indica disponibilidade da camada inferior, mas ainda é necessário verificar IP, rotas e aplicações.

Fundamentação e aplicação: NO-CARRIER indica ausência de portadora reportada. Em dispositivos virtuais, a causa pode estar no par ou dispositivo inferior. Compare com logs e topologia antes de reiniciar serviços.

Compare flags, portadora, estado e contadores em duas coletas. Uma transição breve pode não aparecer em inventário estático. Logs com horário ajudam a correlacionar perda de enlace e falha da aplicação.'
        doc_command 'INTERMEDIÁRIO' 'rfkill list' 'Identifica bloqueio de rádio soft ou hard; hard requer investigar hardware ou firmware.' '0: phy0: Wireless LAN
Soft blocked: no
Hard blocked: yes' 'Bloqueio físico não é removido apenas por software. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'ethtool --show-eee eth0' 'Consulta Energy Efficient Ethernet quando suportado, sem modificar parâmetros.' 'EEE status: enabled - active
Tx LPI: 30 (us)' 'EEE está ativo neste exemplo; compare com sintomas e dados do switch antes de atribuir falhas ao recurso.'
        doc_topic '13. Estado e endereço são independentes' 'Uma interface pode manter um endereço configurado quando perde o sinal.

Um endereço IPv6 tentative ainda passa pela verificação de duplicidade.

Não conclua que um endereço exibido está pronto para uso sem observar os atributos.

Fundamentação e aplicação: O kernel pode conservar configuração durante desconexões. Quando o enlace volta, o gerenciador pode renovar DHCP ou revalidar endereços. A presença do IP não comprova que o enlace está funcionando.

Um IP configurado pode permanecer em interface sem portadora; uma interface ativa pode operar sem IP, como porta de bridge. Avalie a função antes de exigir um endereço em cada dispositivo.'
        doc_command 'AVANÇADO' 'ip monitor link address' 'Acompanha mudanças de enlace e IP até Ctrl+C; não altera configuração.' '2: eth0: <UP,LOWER_UP> mtu 1500 state UP' 'Evento de mudança observado; comando continua até Ctrl+C. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic 'ESTUDO DE CASO | Eventos intermitentes' 'Uma fotografia do estado não identifica oscilações. Monitore mudanças durante uma janela limitada e compare com logs do driver.'
        doc_command 'INTERMEDIÁRIO' 'timeout 30 ip monitor link' 'Observa mudanças de enlace por até 30 segundos.' '2: eth0: <NO-CARRIER,BROADCAST,MULTICAST,UP> state DOWN' 'A interface segue habilitada administrativamente, mas perdeu portadora. Sem eventos, pode não haver saída; timeout retorna 124. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic 'ESTUDO DE CASO | Bloqueios físicos e lógicos' 'Bloqueio físico não é removido por rfkill unblock. Verifique chave física, firmware e plataforma antes de modificar serviços.'
        doc_command 'INTERMEDIÁRIO' 'sudo rfkill unblock wifi' 'Remove bloqueio lógico de rádio Wi-Fi, mediante autorização.' '(sem saída em caso de sucesso)' 'Confirme com rfkill list; hard blocked não é removido por este comando.'
        doc_command 'BÁSICO' 'rfkill list' 'Consulta bloqueios de rádio.' 'Soft blocked: no
Hard blocked: yes' 'O rádio está bloqueado por mecanismo físico ou de plataforma. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        ;;
    7)
        doc_topic 'Método de diagnóstico de redes' 'Diagnosticar significa formular uma hipótese, coletar evidência e testar uma variável por vez. Defina primeiro o sintoma: ausência total de acesso, falha de um serviço, lentidão ou intermitência. Registre origem, destino, horário, protocolo e alterações recentes.

Investigue em sequência: enlace, endereço, rota, vizinhança, resolução de nomes, transporte e aplicação. Se o gateway responde mas o nome não resolve, examine DNS; se DNS resolve mas a conexão TCP falha, examine caminho, firewall e serviço. Uma resposta HTTP 403 indica que houve comunicação com uma aplicação, embora o acesso tenha sido recusado.

Em produção, consultas precedem alterações. Preserve evidências e compare resultados antes e depois da intervenção. Não reinicie a rede como primeiro teste, pois isso pode apagar sintomas e interromper sessões administrativas.'
        doc_topic '1. Comece pelo enlace' 'Use ip link show.

Se houver NO-CARRIER, investigue cabo, Wi-Fi ou enlace virtual.

Uma interface desabilitada pode estar assim intencionalmente.

Fundamentação e aplicação: Diagnóstico começa na camada física e no enlace: verifique portadora, estado e vínculo. Se a interface correta não tem sinal, testes de DNS não isolam a causa.

Comece pela camada física ou virtual: confirme portadora, driver e vínculo com a interface inferior. Se não houver enlace, testes DNS não isolam a causa. Em Wi-Fi, confirme associação e bloqueios de rádio.'
        doc_command 'BÁSICO' 'ip link show' 'Lista interfaces, flags e MTU.' '2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP' 'Interface habilitada e com portadora. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'nmcli device status' 'Resume dispositivos gerenciados pelo NetworkManager.' 'DEVICE TYPE STATE CONNECTION
eth0 ethernet connected Wired connection 1' 'NetworkManager gerencia conexão Ethernet ativa. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '2. Confira endereço e prefixo' 'Use ip address show.

Uma interface sem IP pode ser uma porta de bridge.

Um endereço privado não é sinal de defeito.

Fundamentação e aplicação: Confira família IP, prefixo, escopo e validade. Um prefixo incorreto altera a decisão sobre destinos locais. Compare com o plano de endereçamento e com o gerenciador ativo.

Compare o endereço com o plano de rede e calcule o prefixo. Verifique duplicidade e origem da configuração. Um endereço válido sintaticamente pode pertencer à VLAN ou sub-rede errada.'
        doc_command 'BÁSICO' 'ip address show' 'Lista interfaces e endereços em formato detalhado.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 state UNKNOWN
    inet 127.0.0.1/8 scope host lo
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP
    inet 192.168.1.20/24 scope global eth0' 'O loopback tem escopo local ao host; eth0 tem endereço /24 e portadora. Não demonstra rota externa.'
        doc_command 'BÁSICO' 'hostname -I' 'Lista endereços locais sem indicar prefixos ou interface; compare com ip a.' '192.168.1.20 2001:db8:1::20' 'Endereços locais; não informa interface ou prefixo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '3. Confira rotas e vizinhos' 'Use ip route show e ip neigh show. ip route get 192.0.2.1 mostra uma decisão de roteamento sem enviar o pacote ao destino.

Fundamentação e aplicação: Rotas determinam o próximo salto; vizinhança associa IP local ao endereço de enlace. Uma entrada FAILED pode indicar problema local de resolução. A decisão de rota não envia tráfego por si só.

A tabela de rotas indica caminhos possíveis; route get consulta uma decisão para destino específico. A tabela de vizinhos mostra resolução de enlace. Uma entrada FAILED pode indicar ausência de resposta local, não falha de DNS.'
        doc_command 'BÁSICO' 'ip route show' 'Lista rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0
192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'A rota conectada atende a LAN; a padrão usa o gateway para destinos sem rota mais específica.'
        doc_command 'INTERMEDIÁRIO' 'ip neigh show' 'Mostra vizinhos IP e MAC; FAILED indica falha de resolução local, não necessariamente falha do destino.' '192.168.1.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'REACHABLE indica confirmação recente do vizinho IPv4, não que ele seja necessariamente o gateway. Confira a rota padrão separadamente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'ip route get 192.0.2.1' 'Consulta decisão local de rota sem enviar pacote; observe dev, via e src.' '192.0.2.1 via 192.168.1.1 dev eth0 src 192.168.1.20' 'Kernel selecionou gateway, interface e origem. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'INTERMEDIÁRIO' 'ip route get 1.1.1.1' 'Identifica rota e origem escolhidas sem enviar pacote.' '1.1.1.1 via 192.168.1.1 dev eth0 src 192.168.1.20' 'Decisão de rota local, sem testar conectividade. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'INTERMEDIÁRIO' 'traceroute -n example.org' 'Investiga saltos; asteriscos podem indicar filtragem ou ausência de resposta.' '1 192.168.1.1 1.0 ms
2 * * *
3 192.0.2.10 12.0 ms' 'Salto intermediário não respondeu, mas destino respondeu. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '4. Confira DNS e serviço' 'getent hosts example.org consulta resolução de nomes e pode gerar tráfego DNS.

Uma falha pode estar no resolvedor, na rede ou na política local.

Ping sem resposta não prova indisponibilidade.

Fundamentação e aplicação: DNS e aplicação são etapas distintas. Um nome resolvido pode apontar para serviço indisponível; um serviço pode funcionar por IP e falhar por nome. Verifique também TLS e portas quando pertinentes.

Teste resolução de nome e depois conexão ao serviço. getent segue a política NSS local; dig consulta DNS diretamente. Uma diferença entre ambos pode indicar cache, hosts local ou configuração do resolvedor.'
        doc_command 'BÁSICO' 'getent hosts example.org' 'Consulta a resolução de nomes conforme NSS; pode gerar tráfego DNS.' '2001:db8::10 example.org' 'O resolvedor NSS retornou um IPv6 ilustrativo; não prova acesso ao serviço. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_command 'INTERMEDIÁRIO' 'resolvectl status' 'Mostra DNS por enlace em sistemas com systemd-resolved.' 'Link 2 (eth0)
Current DNS Server: 192.168.1.1
DNS Servers: 192.168.1.1' 'Resolvedor informa servidor associado ao enlace. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_command 'INTERMEDIÁRIO' 'nc -vz -w 3 example.org 443' 'Testa conexão TCP à porta 443; sucesso não valida TLS ou aplicação.' 'Connection to example.org 443 port [tcp/https] succeeded!' 'Handshake TCP funcionou; não testa TLS nem HTTP. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_command 'INTERMEDIÁRIO' 'curl --silent --show-error --output /dev/null --write-out "%{http_code} %{time_total}\n" --max-time 10 https://example.org' 'Exibe código HTTP e duração total; limita o teste a dez segundos.' '200 0.183420' '200 indica resposta HTTP bem-sucedida; 0.183420 é duração total em segundos, incluindo fases anteriores à resposta.'
        doc_topic '5. Observe antes de alterar' 'Use ip -s link show para comparar erros e descartes.

Não modifique MTU, firewall ou rotas por suspeita.

O painel não testa conectividade externa.

Fundamentação e aplicação: Contadores são acumulados desde uma referência do dispositivo. Calcule diferenças entre amostras para avaliar erros recentes. Reiniciar antes de coletar evidências pode eliminar informações importantes.

Registre estado, horário e sintomas antes de alterar. Mudanças simultâneas impedem atribuir causalidade. Em acesso remoto, mantenha console alternativo e plano de reversão.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show' 'Compara flags e contadores de tráfego. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped
100000 1000 2 3
TX: bytes packets errors dropped
80000 800 0 0' 'Contadores acumulados; compare diferenças entre amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'AVANÇADO' 'journalctl -k -b --no-pager' 'Consulta mensagens do kernel no boot atual; acesso pode exigir privilégio. Parâmetros: --no-pager: desativa o paginador.' 'kernel: eth0: Link is Down
kernel: eth0: Link is Up' 'Eventos de enlace no boot; recorrência pode indicar instabilidade. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. Um exemplo de investigação' 'Imagine que o navegador não abre páginas.

Primeiro confira enlace e endereço.

Depois examine a rota padrão.

Se a comunicação por IP funciona, mas nomes falham, investigue DNS.

Se apenas um serviço falha, considere firewall, aplicação e porta de transporte.

Não conclua pela primeira pista.

Fundamentação e aplicação: Separe falha de navegador, DNS, conexão TCP e enlace. Teste primeiro o caminho esperado e depois o serviço autorizado. Registre resultados negativos e positivos para reduzir hipóteses.

Se o gateway responde mas HTTPS falha, examine resolução, rota ao destino, conexão TCP e TLS. Um erro de certificado não é equivalente a timeout de conexão. Registre cada etapa separadamente.'
        doc_command 'INTERMEDIÁRIO' 'curl -v --max-time 10 https://example.org' 'Exibe etapas DNS, TCP, TLS e HTTP; evite compartilhar cabeçalhos sensíveis. Parâmetros: --max-time: limita a duração total em segundos.' '* SSL certificate verify ok.
< HTTP/2 200' 'Certificado aceito e resposta HTTP bem-sucedida. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '7. Comparando coletas' 'Use os relatórios do IP A Look para comparar o estado antes e depois de um incidente.

Observe mudanças de endereço, prefixo, MTU e flags.

Os relatórios representam momentos específicos; não são monitoramento contínuo.

Proteja os arquivos, pois contêm informações da rede.

Fundamentação e aplicação: Relatórios permitem estabelecer uma linha de base. Compare o mesmo host, namespace e interface em horários conhecidos. Mudanças de endereço ou rota podem ser legítimas, por exemplo após renovação DHCP.

Use coletas com horários e condições de carga semelhantes. Contadores acumulados exigem diferenças entre amostras. Mudanças de índice ou reinício de driver podem invalidar comparações diretas.'
        doc_command 'INTERMEDIÁRIO' 'diff -u antes.txt depois.txt' 'Compara dois relatórios locais; código 1 significa diferenças, não erro de execução.' '-eth0 DOWN
+eth0 UP' 'Linha removida e adicionada indicam mudança de estado; diff retorna 1 quando há diferenças. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '8. Interfaces' 'ip -details link show — detalhes de interfaces.
ip link show dev lo — consulta a interface interna.

Fundamentação e aplicação: Detalhes de interface ajudam a identificar driver, tipo virtual e vínculos. A consulta deve ocorrer no namespace correto. O nome da interface não é suficiente para determinar sua função.

Identifique interfaces físicas, virtuais e seus vínculos. Compare flags administrativas e operacionais. Não presuma que a primeira interface listada é a usada pelo tráfego.'
        doc_command 'INTERMEDIÁRIO' 'ip -details link show' 'Exibe atributos detalhados e tipos de interfaces virtuais. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Interface virtual VLAN 10 sobre eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip link show dev lo' 'Consulta somente a interface loopback.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN' 'UNKNOWN é normal para loopback; UP indica habilitação administrativa.'
        doc_command 'INTERMEDIÁRIO' 'lspci -nnk' 'Identifica dispositivos PCI e drivers; útil para placas de rede.' '02:00.0 Ethernet controller [0200]: Intel Corporation [8086:100e]
Kernel driver in use: e1000' 'Controladora PCI e driver em uso. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'lsusb' 'Identifica adaptadores USB detectados.' 'Bus 001 Device 003: ID 0bda:8153 Realtek USB Ethernet' 'Adaptador USB identificado; não comprova driver ativo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '9. Endereços' 'ip -4 address show — somente IPv4.
ip -6 address show — somente IPv6.

Fundamentação e aplicação: Filtrar por família evita misturar IPv4 e IPv6. Uma aplicação pode escolher uma família diferente da testada. Compare endereços e rotas correspondentes ao destino real.

Examine IPv4 e IPv6 separadamente. Observe escopo, prefixo e validade; endereços temporários podem mudar. Compare a origem selecionada com o serviço que está sendo investigado.'
        doc_command 'BÁSICO' 'ip -4 address show' 'Lista somente endereços IPv4. Parâmetros: -4: restringe a IPv4.' 'inet 192.168.1.20/24 brd 192.168.1.255 scope global eth0' 'IPv4 /24 com broadcast correspondente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip -6 address show' 'Lista endereços IPv6 e prefixos. Parâmetros: -6: restringe a IPv6.' 'inet6 fe80::20/64 scope link
inet6 2001:db8:1::20/64 scope global' 'Endereços de enlace e global ilustrativo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'ip -j address show' 'Gera JSON nativo do iproute2 moderno; versões antigas podem não suportar -j. Parâmetros: -j: formato JSON.' '[{"ifindex":2,"ifname":"eth0","addr_info":[{"family":"inet","local":"192.168.1.20","prefixlen":24}]}]' 'Trecho JSON estruturado com interface e endereço. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '10. Rotas e vizinhos' 'ip route show — rotas IPv4.
ip -6 route show — rotas IPv6.
ip neigh show — tabela de vizinhos, não todos os dispositivos da rede.

Fundamentação e aplicação: A tabela de rotas indica caminhos configurados; a tabela de vizinhos registra resolução local. Estados de vizinhança mudam naturalmente. STALE não significa necessariamente falha.

Verifique regras de política e tabela efetiva quando houver múltiplos uplinks. Um vizinho pode estar STALE e ainda ser utilizável. FAILED persistente merece investigação do enlace e do destino.'
        doc_command 'BÁSICO' 'ip route show' 'Lista rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0
192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'A rota conectada atende a LAN; a padrão usa o gateway para destinos sem rota mais específica.'
        doc_command 'BÁSICO' 'ip -6 route show' 'Mostra rotas IPv6 da tabela principal. Parâmetros: -6: restringe a IPv6.' 'default via fe80::1 dev eth0 proto ra metric 1024' 'Rota padrão IPv6 aprendida por anúncio de roteador. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'INTERMEDIÁRIO' 'ip neigh show' 'Mostra vizinhos IP e MAC; FAILED indica falha de resolução local, não necessariamente falha do destino.' '192.168.1.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'REACHABLE indica confirmação recente do vizinho IPv4, não que ele seja necessariamente o gateway. Confira a rota padrão separadamente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'ip neigh show nud failed' 'Filtra vizinhos cuja resolução falhou.' '192.168.1.50 dev eth0 FAILED' 'Resolução de vizinho falhou; investigue enlace, VLAN e destino. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '11. Estatísticas e filas' 'ip -s link show — contadores RX (recepção) e TX (transmissão).
tc -s qdisc show — filas, descartes e estatísticas.

Fundamentação e aplicação: RX e TX representam recepção e transmissão. Erros e descartes podem ter causas distintas, incluindo driver, fila e política. Compare intervalos e volume de tráfego para interpretar taxas.

Calcule taxa de erros e descartes em intervalo conhecido. RX e TX representam direções distintas. Descartes de fila podem decorrer de congestionamento, enquanto CRC sugere problema físico.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show' 'Compara flags e contadores de tráfego. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped
100000 1000 2 3
TX: bytes packets errors dropped
80000 800 0 0' 'Contadores acumulados; compare diferenças entre amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'AVANÇADO' 'tc -s qdisc show' 'Consulta estatísticas das filas de transmissão.' 'Sent 120000 bytes 1000 pkt (dropped 3, overlimits 0 requeues 0)' 'Três descartes acumulados; compare amostras para identificar crescimento e relação com carga. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'AVANÇADO' 'nstat -az' 'Mostra contadores absolutos de protocolos, incluindo TCP e IP; compare intervalos.' 'TcpRetransSegs 12 0.0
IpInDiscards 3 0.0' 'Contadores de retransmissões e descartes; avalie evolução temporal. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '12. Documentação' 'man ip-address e man ip-link — manuais locais.

Os comandos acima são exemplos de consulta; não são executados automaticamente pelo menu. tc e man podem não estar instalados.

Fundamentação e aplicação: Manuais locais descrevem a versão instalada e seus parâmetros. A ajuda rápida é útil para sintaxe, mas não substitui a descrição de efeitos e permissões. Consulte antes de alterar produção.

Manuais locais correspondem melhor à versão instalada. Consulte a seção 8 para administração e 7 para conceitos de protocolos. Opções podem variar entre implementações e distribuições.'
        doc_command 'BÁSICO' 'man ip-address' 'Consulta a documentação local de endereços.' 'IP-ADDRESS(8)
NAME
    ip-address - protocol address management' 'A seção OPTIONS descreve prefixo, escopo e validade; q encerra a leitura.'
        doc_command 'BÁSICO' 'man ip-link' 'Consulta a documentação local de interfaces.' 'IP-LINK(8)
NAME
    ip-link - network device configuration' 'Consulte SYNOPSIS e OPTIONS para sintaxe e atributos; q encerra a leitura.'
        doc_command 'BÁSICO' 'man ss' 'Abre manual local de sockets; saia com q.' 'SS(8) System Manager Manual SS(8)
NAME ss - another utility to investigate sockets' 'Manual local descreve opções da versão instalada; saia com q. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '13. Consultas complementares' 'ip route get 192.0.2.1 — consulta a decisão de roteamento local.
ss -tuln — lista sockets TCP e UDP em escuta, sem resolver nomes.
getent hosts example.org — consulta resolução de nomes e pode gerar tráfego DNS.

Fundamentação e aplicação: Uma consulta de rota pode revelar interface, origem e próximo salto selecionados. Regras de política e marcas podem alterar a decisão. Reproduza o contexto da aplicação quando possível.

Ferramentas complementares observam camadas distintas: sockets, DNS, TLS e driver. Escolha a consulta segundo a hipótese. Evite capturas indiscriminadas que possam expor informações sensíveis.'
        doc_command 'INTERMEDIÁRIO' 'ip route get 192.0.2.1' 'Consulta decisão local de rota sem enviar pacote; observe dev, via e src.' '192.0.2.1 via 192.168.1.1 dev eth0 src 192.168.1.20' 'Kernel selecionou gateway, interface e origem. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'MODERNO' 'ss -tuln' 'Lista sockets TCP/UDP em escuta; não comprova acesso externo.' 'tcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:*' 'Serviço TCP escuta somente no loopback IPv4. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'BÁSICO' 'getent hosts example.org' 'Consulta a resolução de nomes conforme NSS; pode gerar tráfego DNS.' '2001:db8::10 example.org' 'O resolvedor NSS retornou um IPv6 ilustrativo; não prova acesso ao serviço. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_command 'INTERMEDIÁRIO' 'mtr -r -c 10 example.org' 'Combina rota e amostras de latência; perda em salto intermediário isolado pode ser limitação ICMP.' 'Host Loss% Snt Avg
1. 192.168.1.1 0.0% 10 1.2
2. 192.0.2.10 0.0% 10 12.4' 'Sem perda nas dez sondas; média de 12,4 ms no destino. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '14. Pequeno laboratório' 'Execute ip -br address show para obter uma visão compacta.

Depois compare com ip address show, que apresenta mais atributos.

Use ip -s link show em dois momentos para observar a evolução dos contadores.

Nenhum desses comandos altera a configuração de rede.

Opções podem variar conforme a versão do iproute2.

Fundamentação e aplicação: Use um laboratório autorizado com dois hosts e um gateway conhecido. Registre a topologia e compare as saídas esperadas com as reais. Evite mudanças em produção para demonstrar conceitos.

Em laboratório autorizado, registre uma condição saudável antes de simular uma falha reversível. Compare a saída de cada ferramenta e restaure o estado inicial. Não reproduza alterações em produção sem autorização.'
        doc_command 'BÁSICO' 'ip -br address show' 'Confirma endereços e estados após a intervenção. Parâmetros: -br: formato resumido.' 'eth0 UP 192.168.1.20/24' 'Interface operacional com endereço após intervenção. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip address show' 'Lista interfaces e endereços em formato detalhado.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 state UNKNOWN
    inet 127.0.0.1/8 scope host lo
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP
    inet 192.168.1.20/24 scope global eth0' 'O loopback tem escopo local ao host; eth0 tem endereço /24 e portadora. Não demonstra rota externa.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show' 'Compara flags e contadores de tráfego. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped
100000 1000 2 3
TX: bytes packets errors dropped
80000 800 0 0' 'Contadores acumulados; compare diferenças entre amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'INTERMEDIÁRIO' 'watch -n 2 ip -s link' 'Atualiza contadores a cada dois segundos; saia com Ctrl+C.' 'Every 2.0s: ip -s link
RX: bytes packets errors dropped
100000 1000 0 0' 'Tela atualizada a cada dois segundos; compare contadores e saia com Ctrl+C. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '15. Roteiro de investigação' 'Registre o horário, o sintoma e a interface.

Compare ip link show, ip address show, ip route show e ip neigh show.

Se apenas nomes falham, examine DNS.

Se somente um serviço falha, investigue sua porta e a política de filtragem.

Fundamentação e aplicação: Um roteiro reproduzível começa pelo sintoma, horário e escopo. Em seguida testa enlace, IP, rota, DNS e aplicação. Cada etapa deve eliminar ou confirmar uma hipótese.

Formule uma hipótese por etapa e defina o resultado esperado. Se a evidência contradiz a hipótese, avance para outra camada. Documente o destino, protocolo e horário dos testes.'
        doc_command 'BÁSICO' 'ip link show' 'Lista interfaces, flags e MTU.' '2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP' 'Interface habilitada e com portadora. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip address show' 'Lista interfaces e endereços em formato detalhado.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 state UNKNOWN
    inet 127.0.0.1/8 scope host lo
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP
    inet 192.168.1.20/24 scope global eth0' 'O loopback tem escopo local ao host; eth0 tem endereço /24 e portadora. Não demonstra rota externa.'
        doc_command 'BÁSICO' 'ip route show' 'Lista rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0
192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'A rota conectada atende a LAN; a padrão usa o gateway para destinos sem rota mais específica.'
        doc_command 'INTERMEDIÁRIO' 'ip neigh show' 'Mostra vizinhos IP e MAC; FAILED indica falha de resolução local, não necessariamente falha do destino.' '192.168.1.1 dev eth0 lladdr 02:00:00:00:00:01 REACHABLE' 'REACHABLE indica confirmação recente do vizinho IPv4, não que ele seja necessariamente o gateway. Confira a rota padrão separadamente. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'journalctl -u NetworkManager -b --no-pager' 'Investiga eventos de conexão e DHCP em sistemas que usam esse serviço. Parâmetros: --no-pager: desativa o paginador.' 'NetworkManager: device (eth0): state change: ip-config -> activated' 'Conexão ativada após configuração IP. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'journalctl -u systemd-networkd -b --no-pager' 'Alternativa para sistemas gerenciados pelo networkd. Parâmetros: --no-pager: desativa o paginador.' 'systemd-networkd: eth0: Gained carrier
eth0: DHCPv4 address 192.168.1.20/24' 'Portadora e endereço DHCP registrados pelo networkd. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'curl --silent --show-error --output /dev/null --write-out "%{time_namelookup} %{time_connect} %{time_appconnect} %{time_starttransfer}\n" --max-time 10 https://example.org' 'Mede instantes acumulados de DNS, TCP, TLS e primeiro byte.' '0.012 0.035 0.080 0.150' 'Neste exemplo sem proxy ou redirecionamento, TCP levou cerca de 23 ms após DNS, TLS 45 ms após TCP e primeiro byte 70 ms após TLS. Não são durações independentes.'
        doc_topic '16. Contadores e evidências' 'Compare duas amostras de ip -s link show com intervalo conhecido.

Um contador elevado pode ser antigo; o crescimento durante a falha é mais útil.

Não confunda descartes locais com perda medida de ponta a ponta.

Fundamentação e aplicação: Diferenças de contadores divididas pelo intervalo fornecem taxas aproximadas. Observe reinicializações e possíveis mudanças de interface. Correlacione com carga e mensagens do kernel.

Uma diferença de 100 descartes em 10 segundos corresponde a 10 por segundo. Compare com volume de pacotes e carga. Reinícios podem zerar contadores; não interprete diferenças negativas como melhora.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show' 'Compara flags e contadores de tráfego. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped
100000 1000 2 3
TX: bytes packets errors dropped
80000 800 0 0' 'Contadores acumulados; compare diferenças entre amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'AVANÇADO' 'ss -s' 'Resume estados de sockets; compare durante e fora do incidente.' 'Total: 180
TCP: 20 (estab 5, closed 8, timewait 4)' 'Resumo de sockets; cinco TCP estabelecidos. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '17. Recuperação controlada' 'Após identificar a causa, escolha apenas a ação correspondente ao gerenciador ativo. Registre a configuração anterior e tenha acesso local ou console de recuperação. As ações abaixo modificam o ambiente; não são executadas automaticamente.

Fundamentação e aplicação: Recuperação exige conhecer o responsável pela configuração, como NetworkManager ou systemd-networkd. Preserve configuração e acesso alternativo; aplique apenas a mudança necessária e tenha rollback.

Identifique o gerenciador responsável antes de renovar DHCP ou ativar uma interface. Alterações podem interromper SSH. Preserve configuração anterior e valide por console independente quando necessário.'
        doc_command 'ALTERAÇÃO / SUDO' 'sudo ip link set dev eth0 up' 'Habilita administrativamente a interface. Não configura IP nem garante enlace; se estava desabilitada, restaure com down somente quando seguro. Altera o estado administrativo, não a configuração persistente; tenha acesso alternativo. Parâmetros: sudo: requer autorização administrativa.' '(sem saída
código de retorno 0)' 'Habilitação administrativa aceita; confirme com ip link show dev eth0. O código de retorno deve ser consultado imediatamente após o comando; ausência de texto não prova recuperação da rede.'
        doc_command 'ALTERAÇÃO / SUDO' 'sudo nmcli device connect eth0' 'Solicita conexão pelo NetworkManager. Pode ativar um perfil e alterar rotas; use somente se este for o gerenciador responsável. Pode ativar ou criar um perfil e alterar rotas; confirme a configuração antes de usar remotamente. Parâmetros: sudo: requer autorização administrativa.' 'Device eth0 successfully activated with connection UUID.' 'NetworkManager ativou conexão; confira endereço e rota. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'ALTERAÇÃO / SUDO' 'sudo networkctl renew eth0' 'Solicita renovação de configuração dinâmica em interface gerenciada pelo systemd-networkd, quando suportado. Aplica-se a interfaces gerenciadas pelo systemd-networkd; pode modificar parâmetros recebidos dinamicamente. Parâmetros: sudo: requer autorização administrativa.' '(sem saída
código de retorno 0)' 'Solicitação de renovação aceita; confirme concessão com networkctl status eth0. O código de retorno deve ser consultado imediatamente após o comando; ausência de texto não prova recuperação da rede.'
        doc_command 'ALTERAÇÃO / SUDO' 'sudo resolvectl flush-caches' 'Limpa cache DNS do systemd-resolved ativo. Não corrige servidor DNS incorreto; novas consultas repovoam o cache. Parâmetros: sudo: requer autorização administrativa.' '(sem saída
código de retorno 0)' 'Cache do resolvedor limpo; não garante resolução futura. O código de retorno deve ser consultado imediatamente após o comando; ausência de texto não prova recuperação da rede.'
        doc_command 'ALTERAÇÃO / SUDO' 'sudo rfkill unblock wifi' 'Remove bloqueio lógico Wi-Fi; não remove bloqueio físico. Verifique rfkill list antes e depois. Remove bloqueio lógico, não um bloqueio físico. Parâmetros: sudo: requer autorização administrativa.' '(sem saída
código de retorno 0)' 'Solicitação de desbloqueio aceita; confirme com rfkill list, inclusive bloqueio físico. O código de retorno deve ser consultado imediatamente após o comando; ausência de texto não prova recuperação da rede.'
        doc_topic '18. Confirmação após a correção' 'Repita as mesmas consultas anteriores e compare IP, rota, DNS, porta e aplicação. Se o sintoma persistir, preserve as evidências e reverta somente a alteração autorizada.

Fundamentação e aplicação: Valide a correção com os mesmos testes usados para reproduzir a falha. Confirme também que serviços dependentes continuam operacionais. Documente a causa e a evidência da recuperação.

Repita os testes que demonstraram a falha e compare com a linha de base. Verifique também serviços dependentes e estabilidade ao longo do tempo. Uma resposta isolada não comprova recuperação definitiva.'
        doc_command 'BÁSICO' 'ip -br a' 'Confirma endereços e estados após a intervenção. Parâmetros: -br: formato resumido.' 'eth0 UP 192.168.1.20/24' 'Interface operacional com endereço após intervenção. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'curl -I --max-time 10 https://example.org' 'Confirma resposta HTTP sobre TLS para um destino de teste autorizado. Parâmetros: --max-time: limita a duração total em segundos.' 'HTTP/2 200
content-type: text/html' 'Teste de aplicação respondeu; não comprova todos os serviços. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic 'ESTUDO DE CASO | Investigação de falha DNS' 'Compare a resolução usada pelas aplicações com uma consulta DNS explícita. NXDOMAIN indica nome inexistente segundo a resposta; SERVFAIL indica falha de processamento. Timeout não equivale a NXDOMAIN.'
        doc_command 'INTERMEDIÁRIO' 'dig +time=2 +tries=1 example.org A' 'Consulta registro A com tentativas limitadas.' ';; ->>HEADER<<- opcode: QUERY, status: NOERROR
;; flags: qr rd ra; QUERY: 1, ANSWER: 1
example.org. 300 IN A 192.0.2.10' 'O servidor retornou sucesso e uma resposta; examine o registro e TTL. Resolução de nomes não comprova disponibilidade da aplicação; teste a porta e o protocolo separadamente.'
        doc_topic 'ESTUDO DE CASO | Correlação temporal de falhas' 'Antes de reiniciar serviços, registre horário, interface, rota, vizinhos e mensagens recentes. Em acesso remoto, tenha console alternativo e plano de retorno.'
        doc_command 'AVANÇADO' 'journalctl -k -b --since "-15 min" --no-pager' 'Consulta mensagens recentes do kernel no boot atual; pode exigir permissão de leitura. Parâmetros: --no-pager: desativa o paginador.' 'kernel: eth0: Link is Down' 'O evento indica perda de enlace; correlacione o horário com sintomas e contadores. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        ;;
    8)
        doc_topic 'Infraestrutura de redes' 'Infraestrutura reúne enlaces, switches, roteadores, pontos de acesso, serviços de endereçamento, segurança e componentes virtuais. O plano de dados encaminha tráfego; o plano de controle mantém informações necessárias ao encaminhamento; o plano de gerenciamento permite administração e monitoramento.

Uma empresa pode separar estações e servidores em VLANs distintas. A comunicação dentro da VLAN ocorre no enlace; entre VLANs depende de roteamento e políticas. Um trunk transporta VLANs identificadas por tags, enquanto uma porta de acesso normalmente entrega quadros sem tag ao equipamento final.

Em virtualização, NAT, bridge e redes internas oferecem conectividade diferente. Uma VM em NAT pode iniciar conexões externas sem estar diretamente acessível pela LAN; redirecionamentos permitem publicar serviços específicos. Containers podem usar namespaces, pares veth e bridges. Inventariar apenas o host não revela necessariamente as rotas internas de cada namespace.'
        doc_topic '1. Rotas e gateways' 'O roteador funciona como um cruzamento com placas.

O kernel escolhe a rota aplicável pelo prefixo mais específico, considerando também regras e métricas.

A rota padrão IPv4 é 0.0.0.0/0; em IPv6, ::/0.

O gateway é o próximo salto, não necessariamente o endereço terminado em .1.

Redes diretamente conectadas podem dispensar gateway.

Fundamentação e aplicação: Roteadores encaminham pacotes entre redes conforme tabelas e políticas. Gateway é o próximo salto, não necessariamente o equipamento que fornece DNS. Rotas específicas podem substituir o caminho padrão.

O gateway é o próximo salto para destinos não diretamente conectados. Uma rota padrão atende destinos sem rota mais específica na tabela selecionada. Políticas de roteamento podem escolher caminhos diferentes conforme origem ou marca.'
        doc_command 'BÁSICO' 'ip route show default' 'Mostra gateways padrão IPv4 na tabela principal.' 'default via 192.168.1.1 dev eth0 metric 100' 'Gateway padrão e métrica de preferência. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'AVANÇADO' 'ip rule show' 'Investiga roteamento por políticas e prioridades.' '0: from all lookup local
100: from 192.168.2.0/24 lookup 100
32766: from all lookup main' 'Regra específica consulta tabela 100 antes da main. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_topic '2. Bridge, VLAN e NAT' 'Uma bridge conecta segmentos de enlace e encaminha quadros por MAC.

VLAN separa domínios de enlace logicamente; 802.1Q identifica VLANs em quadros marcados.

NAT traduz endereços e, frequentemente, portas.

NAT não substitui firewall.

Uma VM em NAT pode acessar redes externas sem estar diretamente no mesmo segmento físico.

Fundamentação e aplicação: Bridge encaminha quadros por MAC; VLAN separa domínios de enlace; NAT modifica endereços ou portas. Uma VLAN pode exigir roteamento entre segmentos, e NAT não substitui regras de segurança.

Bridge encaminha quadros por MAC; VLAN separa domínios de camada 2; NAT modifica endereços ou portas. São funções distintas que podem coexistir. Comunicação entre VLANs exige roteamento e política adequada.'
        doc_command 'INTERMEDIÁRIO' 'bridge vlan show' 'Consulta VLANs permitidas e PVID nas portas de bridge.' 'port vlan-id
eth0 10 PVID Egress Untagged' 'Quadros sem tag entram na VLAN 10 e saem sem tag nessa porta. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'MODERNO' 'bridge link show' 'Consulta portas de bridge e seus estados.' '2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> master br0 state forwarding' 'eth0 pertence a br0 e está encaminhando quadros.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'brctl show' 'Ferramenta clássica bridge-utils; mostra bridges e portas, sem todos os recursos modernos.' 'bridge name bridge id STP enabled interfaces
br0 8000.020000000020 yes eth0' 'Bridge com STP ativo e porta eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'ip -j -d link show type bridge' 'Consulta bridges com detalhes em JSON, adequado para inventário automatizado.' '[{"ifname":"br0","mtu":1500,"linkinfo":{"info_kind":"bridge"}}]' 'Trecho de JSON: identifica bridge lógica e MTU; outras propriedades foram omitidas para facilitar leitura.'
        doc_topic '3. VPN, VETH, TUN e TAP' 'VPN cria uma rede lógica sobre outra rede e pode proteger o tráfego com criptografia.

VETH é um par de interfaces virtuais: o que entra em uma sai na outra.

TUN transporta pacotes de camada 3.

TAP transporta quadros de camada 2.

Containers podem usar namespaces, bridges e pares VETH para separar e conectar redes.

Fundamentação e aplicação: Veth cria pares de interfaces virtuais; TUN transporta pacotes de camada 3 e TAP quadros de camada 2. VPN usa uma rede sobreposta e pode autenticar e criptografar tráfego conforme protocolo.

Veth cria um par de interfaces interligadas; TUN transporta pacotes IP e TAP transporta quadros Ethernet. VPN pode usar interfaces virtuais e encapsulamento criptografado. O overhead pode reduzir a MTU efetiva.'
        doc_command 'INTERMEDIÁRIO' 'ip tuntap show' 'Lista dispositivos TUN/TAP persistentes visíveis.' 'tun0: tun persist user 1000' 'Dispositivo TUN persistente associado ao usuário 1000. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'sudo wg show' 'Consulta estado WireGuard, peers e último handshake; não divulgue dados de topologia. Parâmetros: sudo: requer autorização administrativa.' 'interface: wg0
peer: [chave pública omitida]
latest handshake: 20 seconds ago
transfer: 1 KiB received, 2 KiB sent' 'Handshake recente e tráfego registrado; não prova acesso a todos os destinos. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'lsns -t net' 'Lista namespaces de rede visíveis ao usuário.' 'NS TYPE NPROCS PID COMMAND
4026531992 net 42 1 /sbin/init' 'Namespace de rede com processos associados; visibilidade depende de privilégios. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '4. Redes sem fio' 'SSID é o nome anunciado da rede Wi-Fi; BSSID identifica um conjunto de serviço, normalmente pelo MAC da interface do ponto de acesso.

As bandas de 2,4, 5 e 6 GHz têm características distintas de alcance, canais e capacidade.

Paredes, interferência e congestionamento afetam a qualidade.

WPA2 e WPA3 oferecem mecanismos de proteção; sinal forte não garante internet rápida.

Fundamentação e aplicação: Wi-Fi compartilha o meio de rádio. Canal, interferência, sinal e modulação influenciam capacidade. Associação ao ponto de acesso não garante DHCP, rota ou acesso à internet.

Wi-Fi usa um meio compartilhado e mecanismos de acesso ao canal. RSSI em dBm é uma medida de potência recebida, não de velocidade. Ruído, interferência e retransmissões influenciam a capacidade útil.'
        doc_command 'BÁSICO' 'iw dev' 'Lista interfaces Wi-Fi e seus tipos.' 'phy#0
Interface wlan0
type managed
channel 36 (5180 MHz)' 'Interface Wi-Fi cliente em canal de 5 GHz. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'MODERNO' 'iw dev wlan0 link' 'Mostra associação, sinal e taxa de enlace; substitua wlan0.' 'Connected to 02:00:00:00:00:01 (on wlan0)
SSID: LAB
signal: -55 dBm
tx bitrate: 144.4 MBit/s' 'Sinal recebido e taxa física; não equivalem à vazão útil. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'CLÁSSICO / COMPATIBILIDADE' 'iwconfig' 'Consulta informações Wi-Fi clássicas via Wireless Extensions, se suportado.' 'wlan0 IEEE 802.11 ESSID:"LAB"
Mode:Managed Frequency:5.18 GHz
Signal level=-55 dBm' 'Cliente associado; ferramenta legada pode não mostrar todos os atributos. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'nmcli -f SSID,CHAN,SIGNAL,SECURITY device wifi list' 'Lista redes detectadas, canal, qualidade de sinal e segurança.' 'SSID CHAN SIGNAL SECURITY
LAB 36 78 WPA2' '78 é a qualidade relativa do sinal, não dBm nem taxa de transferência. Uma varredura pode ocorrer.'
        doc_topic '5. Exercício prático' 'Use ip -details link show para identificar vínculos e VLANs, ip route show para rotas e ip route get 192.0.2.1 para consultar uma decisão local.

Se instalado, iw dev mostra interfaces Wi-Fi.

O comando ip a sozinho não revela canais, SSID nem todas as regras de roteamento.

Fundamentação e aplicação: Desenhe a relação entre interfaces físicas, bridges, VLANs e rotas. Identifique o caminho de uma VM ou container até o destino. Compare a configuração dos dois extremos do enlace.

Mapeie o caminho de uma VM: interface convidada, switch virtual, uplink e gateway. Em NAT, o endereço observado externamente pode ser diferente. Compare os dois extremos antes de atribuir a falha à virtualização.'
        doc_command 'INTERMEDIÁRIO' 'ip -details link show' 'Exibe atributos detalhados e tipos de interfaces virtuais. Parâmetros: -d: detalhes adicionais.' '5: vlan10@eth0: <UP,LOWER_UP> mtu 1500
vlan protocol 802.1Q id 10' 'Interface virtual VLAN 10 sobre eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'BÁSICO' 'ip route show' 'Lista rotas IPv4 da tabela principal.' 'default via 192.168.1.1 dev eth0
192.168.1.0/24 dev eth0 proto kernel scope link src 192.168.1.20' 'A rota conectada atende a LAN; a padrão usa o gateway para destinos sem rota mais específica.'
        doc_command 'INTERMEDIÁRIO' 'ip route get 192.0.2.1' 'Consulta decisão local de rota sem enviar pacote; observe dev, via e src.' '192.0.2.1 via 192.168.1.1 dev eth0 src 192.168.1.20' 'Kernel selecionou gateway, interface e origem. A tabela ou decisão local não comprova que o próximo salto ou destino responda.'
        doc_command 'BÁSICO' 'iw dev' 'Lista interfaces Wi-Fi e seus tipos.' 'phy#0
Interface wlan0
type managed
channel 36 (5180 MHz)' 'Interface Wi-Fi cliente em canal de 5 GHz. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'MODERNO' 'ip a' 'Lista interfaces e endereços em formato detalhado.' '1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 state UNKNOWN
    inet 127.0.0.1/8 scope host lo
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 state UP
    inet 192.168.1.20/24 scope global eth0' 'O loopback tem escopo local ao host; eth0 tem endereço /24 e portadora. Não demonstra rota externa.'
        doc_command 'INTERMEDIÁRIO' 'ip -d link show type veth' 'Identifica pares virtuais usados por containers. Parâmetros: -d: detalhes adicionais.' '7: veth0@if8: <UP,LOWER_UP> mtu 1500
veth' 'Interface virtual com peer de índice 8. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '6. Segmentação de redes' 'VLAN separa domínios de enlace.

Para comunicar VLANs distintas, normalmente é necessário roteamento.

Uma bridge opera como um switch virtual e não substitui automaticamente um roteador.

Fundamentação e aplicação: Segmentação limita domínios de broadcast e facilita políticas. VLAN sozinha não controla todo acesso entre redes; o roteador ou firewall deve aplicar as regras necessárias. Planeje portas tagged e untagged.

Uma porta access normalmente entrega quadros sem tag em uma VLAN; um trunk pode transportar múltiplas VLANs marcadas. O PVID classifica quadros recebidos sem tag. O firewall controla comunicação entre segmentos roteados.'
        doc_command 'AVANÇADO' 'bridge fdb show' 'Consulta tabela de encaminhamento MAC de bridges.' '02:00:00:00:00:20 dev eth0 master br0' 'Bridge aprendeu ou possui entrada MAC associada à porta eth0. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '7. Wi-Fi e capacidade compartilhada' 'O SSID identifica uma rede anunciada, e o BSSID identifica uma instância de enlace sem fio.

Dispositivos compartilham tempo de transmissão.

Interferência, distância e obstáculos podem reduzir a capacidade; a taxa de enlace não equivale à velocidade útil.

Fundamentação e aplicação: A capacidade Wi-Fi é compartilhada entre estações e depende do tempo de ocupação do canal. Taxa física não equivale a throughput. Compare sinal, retransmissões e congestionamento antes de trocar canais.

Estações lentas podem consumir mais tempo de rádio para transmitir o mesmo volume. Taxa física inclui overhead e não equivale a vazão da aplicação. Compare ocupação do canal em intervalos e condições semelhantes.'
        doc_command 'INTERMEDIÁRIO' 'nmcli device wifi list' 'Lista redes Wi-Fi conhecidas ou detectadas; pode iniciar varredura.' 'IN-USE SSID CHAN RATE SIGNAL SECURITY
* LAB 36 270 Mbit/s 75 WPA2' 'Rede associada, sinal relativo e segurança anunciada. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'iw dev wlan0 survey dump' 'Consulta ocupação e ruído de canais se o driver oferecer suporte.' 'frequency: 5180 MHz [in use]
noise: -95 dBm
channel active time: 1000 ms
channel busy time: 300 ms' '300/1000 = 30% de ocupação acumulada. Para medir um intervalo recente, calcule a diferença dos dois contadores entre amostras. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic 'ESTUDO DE CASO | Namespaces e containers' 'Cada namespace pode possuir interfaces, rotas e firewall próprios. O inventário do host não representa necessariamente o interior de um container.'
        doc_command 'AVANÇADO' 'ip netns list' 'Lista namespaces nomeados visíveis pelo iproute2.' 'lab (id: 0)' 'Existe namespace nomeado lab; namespaces de containers podem não aparecer nessa lista. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic 'ESTUDO DE CASO | VLAN e segmentação' 'Verifique a identificação da VLAN, porta e política de tags nos dois lados. Um endereço correto em VLAN incorreta pode impedir resolução de vizinhos.'
        doc_command 'INTERMEDIÁRIO' 'bridge vlan show' 'Consulta VLANs configuradas em portas de bridge.' 'port vlan-id
eth0 10 PVID Egress Untagged' 'Quadros sem tag recebidos são associados à VLAN 10; saída dessa VLAN pela porta é sem tag. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        ;;
    9)
        doc_topic 'Segurança e desempenho de redes' 'Segurança de redes busca confidencialidade, integridade e disponibilidade. A autenticação identifica entidades; a autorização determina o que podem fazer. Segmentação reduz alcance de incidentes, firewall controla fluxos e criptografia protege dados em trânsito. Nenhum mecanismo isolado garante segurança completa.

Desempenho envolve capacidade, vazão útil, atraso, variação de atraso e perda. Um enlace de 100 Mbit/s não garante 100 Mbit/s de dados úteis: cabeçalhos, concorrência, retransmissões e limitações dos extremos influenciam o resultado. Um RTT de 40 ms mede ida e volta, não necessariamente 20 ms em cada direção.

Em um incidente, compare contadores em intervalos iguais. Se os descartes crescem durante saturação, investigue filas; se erros físicos aumentam, investigue enlace e driver. Se a rede está estável mas a aplicação demora, examine processamento e dependências. Testes ativos exigem autorização e limites de carga.'
        doc_topic '1. Largura de banda e latência' 'Largura de banda é a capacidade de transmissão, como a quantidade de carros que uma avenida comporta por segundo.

Latência é o tempo de viagem.

Uma rede de alta capacidade ainda pode apresentar atrasos, perdas e congestionamento.

Fundamentação e aplicação: Capacidade nominal é medida em bits por segundo; latência mede atraso. Uma conexão de alta capacidade pode ter RTT elevado. Aplicações interativas dependem também de jitter e perda.

Capacidade nominal e atraso são grandezas independentes. Um enlace de 1 Gbit/s pode apresentar RTT alto por distância ou filas. Aplicações interativas sofrem com atraso mesmo quando a transferência de arquivos tem boa vazão.'
        doc_command 'BÁSICO' 'ping -c 10 example.org' 'Estima RTT e perda de respostas; ICMP pode sofrer limitação.' '10 packets transmitted, 10 received, 0% packet loss
rtt min/avg/max/mdev = 10/12/18/2 ms' 'Sem perda na amostra; média de 12 ms. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '2. Segurança em camadas' 'Imagine um prédio com portaria, fechaduras e identificação de visitantes.

Firewall, autenticação, atualização e criptografia são controles complementares.

Uma rede privada não é automaticamente segura.

Use privilégios mínimos e mantenha somente os serviços necessários acessíveis.

Fundamentação e aplicação: Defesa em profundidade combina segmentação, autenticação, atualização, filtragem e monitoramento. Nenhuma camada elimina todos os riscos. Privilégio mínimo limita o impacto de falhas.

Defesa em profundidade combina controles preventivos, detectivos e de recuperação. Privilégio mínimo reduz impacto de credenciais comprometidas. Segmentação limita propagação, mas precisa de políticas e monitoramento.'
        doc_command 'INTERMEDIÁRIO' 'ss -lntup' 'Lista serviços em escuta e processos visíveis; privilégios podem limitar nomes.' 'tcp LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=1234,fd=3))' 'sshd escuta em todos os IPv4; exposição depende de firewall e rotas. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '3. Firewall e exposição' 'Firewall permite ou bloqueia tráfego conforme regras, por exemplo endereço, protocolo, porta e estado da conexão.

No Linux, nftables é uma tecnologia de filtragem; ferramentas como firewalld e UFW administram políticas.

Um socket em escuta não significa que esteja acessível externamente.

Consulte ss -tuln e, quando autorizado, sudo nft list ruleset, sem alterar regras.

Fundamentação e aplicação: Firewall avalia tráfego conforme regras e, quando configurado, estado de conexão. Um serviço em LISTEN pode estar inacessível externamente por política ou endereço de bind. Verifique exposição a partir de uma origem autorizada.

Um firewall avalia tráfego segundo regras, direção e estado da conexão. Uma porta em escuta pode estar restrita ao loopback ou bloqueada externamente. Verifique exposição a partir de origem autorizada.'
        doc_command 'MODERNO' 'ss -tuln' 'Lista sockets TCP/UDP em escuta; não comprova acesso externo.' 'tcp LISTEN 0 128 127.0.0.1:631 0.0.0.0:*' 'Serviço TCP escuta somente no loopback IPv4. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'AVANÇADO' 'sudo nft list ruleset' 'Consulta regras e políticas nftables sem alterá-las. Parâmetros: sudo: requer autorização administrativa.' 'table inet filter {
    chain input {
        type filter hook input priority filter; policy drop;
    }
}' 'Política padrão de descarte na cadeia de entrada. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'INTERMEDIÁRIO' 'sudo ufw status verbose' 'Consulta firewall UFW quando instalado. Parâmetros: sudo: requer autorização administrativa.' 'Status: active
Default: deny (incoming), allow (outgoing)
22/tcp ALLOW IN 192.168.1.0/24' 'UFW ativo com SSH permitido a partir da rede indicada. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'INTERMEDIÁRIO' 'sudo firewall-cmd --list-all' 'Consulta zona padrão do firewalld ativo; outras zonas podem ter regras diferentes. Parâmetros: sudo: requer autorização administrativa.' 'public (active)
interfaces: eth0
services: ssh
ports:' 'A zona public aparece ativa na eth0 e permite o serviço ssh. Outras zonas, políticas e regras podem alterar a exposição efetiva. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'AVANÇADO' 'sudo iptables -L -n -v' 'Consulta regras IPv4 clássicas e contadores; backend pode ser nftables. Parâmetros: sudo: requer autorização administrativa.' 'Chain INPUT (policy DROP 0 packets, 0 bytes)
pkts bytes target prot opt in out source destination
10 600 ACCEPT tcp -- * * 192.168.1.0/24 0.0.0.0/0 tcp dpt:22' 'Regra permite SSH da rede indicada; contadores mostram correspondências. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'AVANÇADO' 'sudo nft list ruleset' 'Consulta regras e políticas nftables sem alterá-las. Parâmetros: sudo: requer autorização administrativa.' 'table inet filter {
    chain input {
        type filter hook input priority filter; policy drop;
    }
}' 'Política padrão de descarte na cadeia de entrada. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_topic '4. Criptografia e autenticação' 'TLS protege dados em trânsito e permite verificar a identidade do servidor quando a validação é correta.

SSH protege sessões remotas; verifique a chave do servidor.

VPN pode proteger o caminho até seu ponto de saída, mas não elimina riscos nos extremos.

Não compartilhe senhas, chaves privadas ou relatórios de rede indiscriminadamente.

Fundamentação e aplicação: TLS protege confidencialidade e integridade em trânsito quando corretamente configurado. Certificados vinculam identidade a chaves; validação de nome e cadeia é essencial. Criptografia não substitui autorização da aplicação.

TLS protege dados em trânsito e permite validar identidade por certificados. Autenticação não equivale a autorização. Verifique nome, cadeia de confiança e validade, sem desabilitar verificações para contornar erros.'
        doc_command 'INTERMEDIÁRIO' 'ssh -G example.org' 'Mostra configuração efetiva do cliente SSH sem conectar ao servidor.' 'host example.org
user aluno
hostname example.org
port 22' 'Configuração efetiva do cliente SSH; não abre conexão. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'openssl s_client -connect example.org:443 -servername example.org' 'Inspeciona negociação TLS e cadeia; não basta para validar identidade sem opções de verificação. Parâmetros: -servername: envia o nome SNI.' 'Verification: OK
Verify return code: 0 (ok)' 'Código 0 indica que a verificação da cadeia apresentada não encontrou erro. Sem -verify_hostname, não confirma a identidade DNS; sem -verify_return_error, erros podem não interromper a sessão. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_topic '5. Largura de banda e throughput' 'Imagine uma estrada: a largura de banda é sua capacidade nominal; throughput é a quantidade efetivamente transferida por unidade de tempo.

Uma conexão de 100 Mbit/s tem limite teórico de 12,5 MB/s em unidades decimais, antes dos overheads.

Goodput considera apenas os dados úteis entregues à aplicação.

Fundamentação e aplicação: Throughput é a taxa efetiva de transferência; goodput considera dados úteis da aplicação. Cabeçalhos, retransmissões e limitações de CPU reduzem o resultado. Compare medições na mesma direção e condições.

Throughput é a taxa efetivamente transferida; goodput exclui overhead e retransmissões. Compare bits por segundo com bytes por segundo usando fator oito. Limites de CPU, disco e janela TCP também podem restringir resultados.'
        doc_command 'AVANÇADO' 'iperf3 -c 192.0.2.10 -t 10' 'Mede throughput TCP com servidor autorizado real; gera carga. Substitua o IP de documentação.' '[  5] 0.00-10.00 sec 112 MBytes 94.0 Mbits/sec sender' 'Vazão TCP medida no teste; exige servidor iperf3 autorizado. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '6. Latência, jitter e perda' 'Latência é o atraso; RTT é o tempo de ida e volta.

Jitter é a variação do atraso, importante em voz e vídeo.

Perda ocorre quando pacotes não chegam ao destino.

Uma rede pode ter grande capacidade e ainda apresentar atraso elevado, como uma estrada larga com congestionamento.

Fundamentação e aplicação: RTT inclui ida e volta; jitter é variação do atraso; perda é ausência de entrega observada. Voz e vídeo são sensíveis a variações e perdas mesmo quando a largura de banda média parece suficiente.

RTT mede ida e volta; jitter representa variação de atraso; perda mede ausência de entrega ou resposta na amostra. ICMP pode ser limitado por políticas. Voz e vídeo em tempo real são particularmente sensíveis à variação.'
        doc_command 'INTERMEDIÁRIO' 'ping -c 20 -i 1 example.org' 'Amostra RTT e variação; não mede diretamente jitter unidirecional.' '20 packets transmitted, 19 received, 5% packet loss
rtt min/avg/max/mdev = 10/15/30/4 ms' 'Uma sonda perdida e variação de atraso; repita antes de concluir. O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '7. Investigação de desempenho' 'Compare ip -s link show em dois momentos para observar erros e descartes.

Ping pode estimar RTT e perda de respostas ICMP, mas bloqueio ou limitação de ICMP pode distorcer a conclusão. iperf3 mede transferência entre extremos autorizados e exige um servidor; gera tráfego e não deve ser executado automaticamente em produção.

Fundamentação e aplicação: Compare contadores de interface, retransmissões TCP, filas e carga. Uma única medida não identifica gargalo. Testes ativos podem consumir capacidade e devem ser autorizados.

Compare CPU, interface, filas e transporte antes de atribuir lentidão ao provedor. Testes de vazão geram carga e exigem autorização. Use intervalos definidos e registre direção e destino.'
        doc_command 'INTERMEDIÁRIO' 'ip -s link show' 'Compara flags e contadores de tráfego. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped
100000 1000 2 3
TX: bytes packets errors dropped
80000 800 0 0' 'Contadores acumulados; compare diferenças entre amostras. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'INTERMEDIÁRIO' 'sar -n DEV 1 5' 'Mostra taxas por interface em cinco amostras; requer sysstat.' 'IFACE rxpck/s txpck/s rxkB/s txkB/s
eth0 100.00 80.00 120.00 90.00' 'Taxas médias de pacotes e dados no intervalo. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'INTERMEDIÁRIO' 'iftop -n' 'Monitora fluxos de tráfego; pode exigir sudo e acesso autorizado à captura.' '192.168.1.20 => 192.0.2.10 1.2Mb 1.0Mb 900Kb
<= 400Kb 350Kb 300Kb' 'Taxas por direção em janelas temporais; saia com q. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        doc_command 'AVANÇADO' 'ss -ti' 'Investiga RTT, congestionamento e retransmissões TCP quando disponíveis.' 'ESTAB 0 0 192.168.1.20:51000 192.0.2.10:443
rtt:15/3 cwnd:10 retrans:0/2' 'rtt:15/3 indica RTT suavizado e variação estimada em ms. cwnd:10 é a janela em segmentos; retrans:0/2 indica zero retransmissões atualmente pendentes e duas totais. Correlacione com a interface, namespace e regras efetivas; a amostra isolada não comprova acesso remoto.'
        doc_command 'AVANÇADO' 'ethtool -k eth0' 'Consulta offloads do driver, sem alterar a interface.' 'tcp-segmentation-offload: on
generic-receive-offload: on' 'TSO e GRO reduzem trabalho de processamento; capturas locais podem mostrar segmentos maiores que os transmitidos fisicamente.'
        doc_topic '8. Exercício de interpretação' 'Uma chamada de vídeo trava apesar de um download rápido.

Investigue jitter, perda, latência e congestionamento antes de concluir que falta largura de banda.

Registre horários e compare medições.

O IP A Look mostra um retrato das interfaces, não mede sozinho a qualidade de ponta a ponta.

Fundamentação e aplicação: Uma videoconferência pode falhar por jitter, perda ou congestionamento de upload. Um teste de download isolado não representa tráfego bidirecional em tempo real. Observe horários e direção do problema.

Se a taxa física é 100 Mbit/s e a aplicação entrega 80 Mbit/s, a diferença pode incluir overhead e limitações dos extremos. Não conclua defeito sem linha de base. Compare retransmissões, carga e latência.'
        doc_command 'AVANÇADO' 'iperf3 -c 192.0.2.10 -u -b 1M -t 10' 'Teste UDP limitado a 1 Mbit/s com servidor autorizado; observe perda e jitter. Gera carga.' '[  5] 0.00-10.00 sec 1.19 MBytes 998 Kbits/sec 0.250 ms 2/850 (0.24%) receiver' '998 Kbits/sec é a vazão recebida; 0.250 ms é o jitter estimado pelo receptor; 2 de 850 datagramas foram perdidos (0,24%). O resultado vale para o destino, protocolo e instante testados; repita se houver intermitência.'
        doc_topic '9. Confiança e limites do firewall' 'Filtrar uma porta reduz exposição, mas não corrige vulnerabilidades do serviço permitido.

Combine atualização, autenticação forte, privilégio mínimo e registros.

Faça mudanças em produção somente com acesso de recuperação e autorização.

Fundamentação e aplicação: Firewall reduz exposição, mas serviços permitidos continuam sujeitos a vulnerabilidades e credenciais comprometidas. Combine atualizações, autenticação e registros. Não desative filtragem para diagnosticar sem controle.

Firewall não valida automaticamente a segurança do conteúdo permitido. Regras de saída, segmentação e autenticação complementam filtros de entrada. NAT não é substituto de controle de acesso.'
        doc_command 'AVANÇADO' 'sudo conntrack -S' 'Consulta estatísticas do rastreamento de conexões; requer conntrack-tools e suporte do kernel. Parâmetros: sudo: requer autorização administrativa.' 'cpu=0 found=0 invalid=2 insert=0 insert_failed=0 drop=0 early_drop=0 error=0 search_restart=0' 'Estatísticas conntrack por CPU; invalid não implica ataque por si só. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic '10. Medidas comparáveis' 'Compare amostras no mesmo intervalo e sob condições semelhantes.

Um RTT de 20 ms não significa atraso de 10 ms em cada direção.

Caminhos podem ser assimétricos.

Diferencie taxa nominal, throughput e dados úteis.

Fundamentação e aplicação: Use intervalos, destinos, protocolos e cargas comparáveis. Registre unidade e direção de cada medida. Compare taxas e tendências em vez de interpretar contadores absolutos como falha atual.

Repita medições com mesma duração, protocolo, direção e destino. Registre carga concorrente e condições de rádio. Compare medianas e variação, não apenas o melhor resultado.'
        doc_command 'INTERMEDIÁRIO' 'ip -s -s link show dev eth0' 'Mostra contadores detalhados; compare diferenças no mesmo intervalo. Parâmetros: dev: limita à interface indicada.' 'RX: bytes packets errors dropped missed mcast
100000 1000 2 3 0 10
RX errors: length crc frame fifo overrun
0 2 0 0 0' 'Dois erros CRC detalhados; compare crescimento e investigue enlace. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_command 'AVANÇADO' 'ethtool -g eth0' 'Consulta capacidades e tamanhos atuais dos anéis de recepção e transmissão.' 'Pre-set maximums:
RX: 4096
TX: 4096
Current hardware settings:
RX: 512
TX: 512' 'Os anéis atuais têm 512 entradas; não são contadores de ocupação. Correlacione descartes antes de sugerir mudanças.'
        doc_topic 'ESTUDO DE CASO | Perda, descartes e saturação' 'Compare diferenças de contadores em intervalos iguais. Erros físicos, descartes de fila e retransmissões TCP representam fenômenos distintos. Não conclua ataque a partir de um contador isolado.'
        doc_command 'AVANÇADO' 'tc -s qdisc show dev eth0' 'Consulta estatísticas das filas de transmissão.' 'Sent 120000 bytes 1000 pkt (dropped 3, overlimits 0 requeues 0)' 'Três descartes acumulados; compare amostras para identificar crescimento e relação com carga. Compare duas amostras com intervalo conhecido; valores absolutos não demonstram falha atual.'
        doc_topic 'ESTUDO DE CASO | Validação TLS e identidade' 'Criptografia sem validação de identidade não garante que o destino seja legítimo. Verifique nome, cadeia de confiança e validade; não desabilite a verificação para contornar erros.'
        doc_command 'AVANÇADO' 'openssl s_client -connect example.org:443 -servername example.org -verify_hostname example.org -verify_return_error </dev/null' 'Verifica cadeia e nome do servidor com o armazenamento de confiança disponível. Parâmetros: -servername: envia o nome SNI; -verify_hostname: verifica o nome DNS do certificado; -verify_return_error: interrompe diante de erro de verificação.' 'Verify return code: 0 (ok)' 'A verificação apresentada foi bem-sucedida; não comprova segurança da aplicação inteira. Compare com a configuração esperada e com uma nova coleta se o sintoma persistir.'
        ;;
    esac
    doc_topic 'Como utilizar os comandos' 'Os exemplos são orientativos e não são executados pelo programa. Substitua eth0, wlan0, br0, bond0 e endereços de documentação pelos valores reais do seu ambiente. Use command -v NOME para verificar se a ferramenta existe e man NOME para consultar sua versão local.

Comandos sudo exigem autorização. Capturas e testes ativos devem ocorrer somente em redes autorizadas. Consultas podem revelar dados sensíveis. Não altere configurações remotamente sem acesso de recuperação.'
        doc_command 'BÁSICO' 'command -v ip' 'Substitua NOME pelo executável desejado; verifica resolução do comando no shell.' '/usr/sbin/ip' 'O shell encontrou ip nesse caminho; ausência de saída e status diferente de zero indicam que não foi encontrado.'
        doc_command 'BÁSICO' 'man ip' 'Substitua NOME pelo manual desejado.' 'IP(8)
NAME
    ip - show / manipulate routing, network devices, interfaces and tunnels' 'O manual descreve a versão local; pressione q para sair.'
    doc_topic 'Como aplicar os comandos com segurança' 'Os exemplos são simulados. Substitua eth0, wlan0 e endereços de documentação pelos valores autorizados do seu ambiente. Use command -v NOME para verificar a ferramenta e man NOME para consultar a versão local. Não execute comandos de alteração por tentativa e erro. Registre a configuração anterior, obtenha autorização e valide o resultado antes de encerrar a intervenção. Em produção, use console alternativo para mudanças que possam interromper SSH.'
        doc_command 'BÁSICO' 'command -v ip' 'Substitua NOME pelo executável desejado; verifica resolução do comando no shell.' '/usr/sbin/ip' 'O shell encontrou ip nesse caminho; ausência de saída e status diferente de zero indicam que não foi encontrado.'
        doc_command 'BÁSICO' 'man ip' 'Substitua NOME pelo manual desejado.' 'IP(8)
NAME
    ip - show / manipulate routing, network devices, interfaces and tunnels' 'O manual descreve a versão local; pressione q para sair.'
    doc_topic 'Referências para aprofundamento' 'Referências consultadas para os novos exemplos: iproute2: https://www.man7.org/linux/man-pages/man8/ip.8.html
NetworkManager: https://www.networkmanager.dev/docs/api/latest/nmcli-examples.html
ethtool: https://man7.org/linux/man-pages/man8/ethtool.8.html
curl: https://curl.se/docs/manpage.html

Manual ip-address: https://man7.org/linux/man-pages/man8/ip-address.8.html
Manual ip-link: https://man7.org/linux/man-pages/man8/ip-link.8.html
Manual IPv4: https://man7.org/linux/man-pages/man7/ip.7.html
RFC 4632 (CIDR): https://www.rfc-editor.org/info/rfc4632/
RFC 4291 (IPv6): https://www.rfc-editor.org/info/rfc4291/'
    if [ "$READY" = 1 ]; then
        doc_topic 'Aplicação aos dados do computador' 'Os valores reais estão nos painéis da opção 1.

Compare os campos da coleta com os conceitos deste guia.'
    else
        doc_topic 'Aplicação prática' 'Use a opção 1 para coletar os valores reais do computador e comparar com os exemplos deste guia.'
    fi
    close_panel
}
full() { render_original; }
browse_logs() {
 local ext=$1 f pick count=0 line
 local -a files
 [ -n "$LOG_DIR" ] && [ ! -L "$LOG_DIR" ] && [ -O "$LOG_DIR" ] || { section 'LOGS INDISPONÍVEIS'; close_panel; return; }
 section "ARQUIVOS $ext"
 set +f
 for f in "$LOG_DIR"/ip-a.*."$ext"; do
  [ -f "$f" ] && [ ! -L "$f" ] && [ -O "$f" ] || continue
  count=$((count+1)); files[$count]=$f; menurow "$count - ${f##*/}"
 done
 set -f
 [ "$count" -gt 0 ] || row 'Nenhum arquivo encontrado.'
 menurow 'X - Retornar'; row ''; menurow '0 - SAIR'; close_panel
 choose_option pick 7 Arquivo
 case "$pick" in 0) exit 0;; x|X) return;; ''|*[!0-9]*|0*) return;; esac
 [ "${#pick}" -lt 8 ] && [ "$pick" -le "$count" ] || return
 f=${files[$pick]}
 [ -f "$f" ] && [ ! -L "$f" ] && [ -O "$f" ] || return
 open_report "$ext" "$f"
}
open_report() {
 local ext=$1 f=$2 app path line
 local -a candidates
 case "$ext" in
  txt|json) candidates=(mousepad kate kwrite gedit xed pluma leafpad geany featherpad gnome-text-editor);;
  html) candidates=(firefox firefox-esr chromium chromium-browser google-chrome brave-browser vivaldi opera epiphany falkon);;
  csv) candidates=(localc libreoffice gnumeric scalc);;
  *) return 1;;
 esac
 if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  for app in "${candidates[@]}"; do
   path=$(type -P "$app") || continue
   [ -x "$path" ] || continue
   case "$app" in
    libreoffice) "$path" --calc "$f" >/dev/null 2>&1 &;;
    *) "$path" "$f" >/dev/null 2>&1 &;;
   esac
   local pid=$!
   sleep 1
   if kill -0 "$pid" 2>/dev/null || wait "$pid"; then
    section 'RELATÓRIO ABERTO'; row "Aplicativo: $app"; row "Arquivo: ${f##*/}"; close_panel
    return 0
   fi
  done
 fi
 section 'CONSULTA NO TERMINAL'
 row 'Nenhum aplicativo gráfico compatível disponível ou iniciado.' "$C_WARN"
 row "Arquivo: ${f##*/}"; close_panel
 if [ -t 0 ] && [ -t 1 ] && type -P less >/dev/null; then
  LESSSECURE=1 LESSOPEN= LESSCLOSE= less -- "$f"
 else
  section "LOG | ${f##*/}"
  while IFS= read -r line || [ -n "$line" ]; do row "$line"; done < <(LC_ALL=C tr -d '\000-\010\013-\037\177' < "$f")
  close_panel
 fi

}
# Abre a documentação oficial no navegador padrão, fora do terminal.
abrir_documentacao() {
 local url='https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/IP_A_Look_Manual_Tecnico.pdf'
 local app path
 local -a browsers
 browsers=(xdg-open gio sensible-browser firefox firefox-esr chromium chromium-browser google-chrome brave-browser vivaldi opera epiphany falkon)
 for app in "${browsers[@]}"; do
  path=$(type -P "$app") || continue
  [ -x "$path" ] || continue
  if [ "$app" = gio ]; then
   "$path" open "$url" >/dev/null 2>&1 &
  else
   "$path" "$url" >/dev/null 2>&1 &
  fi
  return 0
 done
 section 'DOCUMENTAÇÃO'
 row 'Nenhum navegador ou abridor de URL está disponível.' "$C_WARN"
 row "Link: $url"
 close_panel
}
abrir_atual() {
 local ext=$1 f
 f=${LOG_FILE%.txt}.$ext
 if [ -n "$LOG_FILE" ] && [ -f "$f" ] && [ ! -L "$f" ] && [ -O "$f" ]; then open_report "$ext" "$f"; else section 'RELATÓRIO ATUAL INDISPONÍVEL'; row 'Consulte os relatórios anteriores pelo menu principal.'; close_panel; fi
}
program_header() {
    panel_fill
    panel_blank
    local line i ch
    for line in \
        '##########  ########          ######        ##            ######      ######    ##      ##' \
        '    ##      ##      ##      ##      ##      ##          ##      ##  ##      ##  ##    ##  ' \
        '    ##      ########        ##########      ##          ##      ##  ##      ##  ######    ' \
        '    ##      ##              ##      ##      ##          ##      ##  ##      ##  ##    ##  ' \
        '##########  ##              ##      ##      ##########    ######      ######    ##      ##'; do
        center 112 "$line"
        printf '%s ' "$V"
        if [ -n "$COLOR" ]; then
            for ((i=0;i<112;i++)); do
                ch=${CT:i:1}
                if [ "$ch" = '#' ]; then
                    printf '%s ' "${ESC}[48;5;${GR[$((i*9/112))]}m"
                else
                    printf '%s ' "$R"
                fi
            done
            printf '%s' "$R"
        else
            printf '%s' "$CT"
        fi
        printf ' %s\n' "$V"
    done
    row ''
    for line in 'Autor: Everaldo Costa Silva | Licença: MIT | Versão 1.0.0' 'Consulta, diagnóstico e aprendizado de redes Linux' 'Inventário local de interfaces, IPv4, IPv6 e relatórios'; do
        center 112 "$line"; row "$CT" "$C_VAL"
    done
    close_panel
}
quick_up_summary() {
    local k x count=0
    section 'RESUMO RÁPIDO | INTERFACES UP'
    if [ "$READY" != 1 ]; then
        row 'Nenhuma coleta disponível. Utilize a opção 1.' "$C_WARN"
    else
        for ((k=1;k<=n;k++)); do
            [ "${I_ST[$k]}" = UP ] || continue
            count=$((count+1))
            field 'Interface | UP' "${I_NAME[$k]} | MTU: ${I_MTU[$k]:-não informada}"
            for ((x=I_AF[k];x<I_AF[k]+I_AC[k];x++)); do
                field "${A_FAM[$x]}" "${A_ADDR[$x]}${A_PFX[$x]}"
            done
            if [ "${I_AC[$k]}" -eq 0 ]; then
                field 'Endereços IP' 'Nenhum endereço informado'
            fi
        done
        field 'Total em UP' "$count"
        panel_blank
        row ' Estado operacional UP na última coleta; não garante acesso à internet.'
    fi
    close_panel
}
ambiente_execucao() {
 section 'AMBIENTE DE EXECUÇÃO'; field Distribuição "$DIST_NAME ($DIST_ID $DIST_VERSION)"; field Kernel "$KERNEL"; field Arquitetura "$ARCH"; field Gerenciador "${PM:-não identificado}"; field Logs "${LOG_DIR:-indisponível}"; field "Última coleta" "${LOG_FILE:-não realizada}"; close_panel
}
# Leitura de teclas sem eco: sequências de controle não entram nas escolhas.
read_key() {
    local c tail
    KEY=''
    IFS= read -r -s -n 1 c || return 1
    if [ "$c" = $'\033' ]; then
        IFS= read -r -s -n 1 -t 1 tail || return 0
        case "$tail" in '['|'O')
            while IFS= read -r -s -n 1 -t 1 c; do
                tail=$tail$c
                case "$c" in [@-~]) break;; esac
            done
            KEY=$tail;;
        esac
    elif [ -z "$c" ]; then KEY=ENTER
    else KEY=$c
    fi
}
choose_option() {
    local answer='' KEY limit=${2:-2} prompt=${3:-Escolha}
    printf '\n%s: ' "$prompt"
    if [ -t 0 ]; then
        while read_key; do
            case "$KEY" in
                ENTER) break;;
                $'\177'|$'\b')
                    if [ -n "$answer" ]; then
                        answer=${answer%?}; printf '\b \b'
                    fi;;
                [0-9xX])
                    if [ "${#answer}" -lt "$limit" ]; then answer=$answer$KEY; printf '%s' "$KEY"; fi;;
            esac
        done || exit 0
        printf -v "$1" '%s' "$answer"
    else
        IFS= read -r "$1" || exit 0
    fi
    printf '\n\n'
}

# Paginador interno: somente q encerra a leitura; espaço no fim não sai.
ler_orientacao() {
    local arquivo=$1 line KEY top=0 total=0 height page last i next cols
    local -a lines
    if [ ! -t 0 ] || [ ! -t 1 ] || [ "${TERM:-dumb}" = dumb ] || ! command -v tput >/dev/null || ! tput lines >/dev/null 2>&1; then
        cat -- "$arquivo"
        return
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        lines[$total]=$line; total=$((total+1))
    done < "$arquivo"
    while :; do
        height=$(tput lines 2>/dev/null) || height=24
        case "$height" in ''|*[!0-9]*) height=24;; esac
        cols=$(tput cols 2>/dev/null) || cols=116
        case "$cols" in ''|*[!0-9]*) cols=116;; esac
        # Mantém os painéis originais; contabiliza linhas físicas em terminais estreitos.
        [ "$cols" -gt 0 ] || cols=116
        page=$(((height-4)/((116+cols-1)/cols))); [ "$page" -gt 0 ] || page=1
        last=$((total-page)); [ "$last" -ge 0 ] || last=0
        [ "$top" -le "$last" ] || top=$last
        tput clear
        for ((i=top;i<total && i<top+page;i++)); do printf '%s\n' "${lines[$i]}"; done
        if [ "$top" -eq "$last" ]; then
            printf '\nFim da leitura | Setas: rolar | q: abrir NAVEGAÇÃO'
        else
            printf '\nSetas: rolar | PgUp/PgDn: páginas | Home/End: início/fim | q: abrir NAVEGAÇÃO'
        fi
        while read_key; do
            next=$top
            case "$KEY" in
                q) printf '\n'; return 0;;
                '[A'|'OA') next=$((top-1));;
                '[B'|'OB') next=$((top+1));;
                '[5~') next=$((top-page));;
                '[6~'|' ') next=$((top+page));;
                '[H'|'OH'|'[1~'|'[7~') next=0;;
                '[F'|'OF'|'[4~'|'[8~') next=$last;;
            esac
            [ "$next" -ge 0 ] || next=0
            [ "$next" -le "$last" ] || next=$last
            if [ "$next" -ne "$top" ]; then top=$next; break; fi
        done || return 0
    done
}

executar_menu() {
 case "$opt" in
 0) exit 0;;
 1) if collect; then READY=1; SEL=0; ambiente_execucao; render_original; else READY=0; ambiente_execucao; fi;;
 2) orientacao_detalhada 2 "Os fundamentos de REDES";;
 3) orientacao_detalhada 3 "as interfaces e suas configurações";;
 4) orientacao_detalhada 4 "IPV4 e sub-redes";;
 5) orientacao_detalhada 5 "IPV6";;
 6) orientacao_detalhada 6 "os estados, flags e atributos";;
 7) orientacao_detalhada 7 "o diagnóstico e comandos de rede";;
 8) orientacao_detalhada 8 "a infraestrutura de redes";;
 9) orientacao_detalhada 9 "segurança e desempenho de redes";;
 10) browse_logs txt;; 11) browse_logs csv;; 12) browse_logs html;; 13) browse_logs json;;
 *) section 'OPÇÃO INVÁLIDA'; row 'Selecione uma opção do menu.' "$C_WARN"; close_panel;; esac
 case "$opt" in 2|3|4|5|6|7|8|9) ;; *) quick_up_summary;; esac
}
SEL=0
width
READY=0
n=0; a=0; OUT=''
while :; do
 LOG_FILE=''
 width; program_header
 gseg 116 " MENU PRINCIPAL${SP:0:101}"; printf '\n'; panel_blank
 menurow '1 - Ler IP A na tela'; menurow '2 - Explicando Os fundamentos de REDES'; menurow '3 - Explicando as interfaces e suas configurações'; menurow '4 - Explicando IPV4 e sub-redes'; menurow '5 - Explicando IPV6'; menurow '6 - Explicando os estados, flags e atributos'; menurow '7 - Explicando o diagnóstico e comandos de rede'; menurow '8 - Explicando a infraestrutura de redes'; menurow '9 - Explicando segurança e desempenho de redes'; menurow '10 - Consultar logs TXT'; menurow '11 - Consultar logs CSV'; menurow '12 - Consultar logs HTML'; menurow '13 - Consultar logs JSON'; menurow '14 - Abrir documentação'; row ''; menurow '0 - SAIR'; close_panel
 choose_option opt
 if [ "$opt" = 14 ]; then abrir_documentacao; continue; fi
 if [ "$READY" = 0 ]; then case "$opt" in 0|1|2|3|4|5|6|7|8|9|10|11|12|13|14) ;; *) section 'COLETA PENDENTE'; row 'Selecione a opção 1 para obter os dados atuais.' "$C_WARN"; close_panel; continue;; esac; fi
 case "$opt" in
 1|2|3|4|5|6|7|8|9)
  case "$opt" in
   1) titulo='Ler IP A na tela';; 2) titulo='Explicando Os fundamentos de REDES';; 3) titulo='Explicando as interfaces e suas configurações';; 4) titulo='Explicando IPV4 e sub-redes';; 5) titulo='Explicando IPV6';; 6) titulo='Explicando os estados, flags e atributos';; 7) titulo='Explicando o diagnóstico e comandos de rede';; 8) titulo='Explicando a infraestrutura de redes';; 9) titulo='Explicando segurança e desempenho de redes';;
  esac
  LOG_FILE=''
  if [ -n "$LOG_DIR" ] && [ ! -L "$LOG_DIR" ] && [ -O "$LOG_DIR" ] && LOG_FILE=$(mktemp -- "$LOG_DIR/ip-a.$(date +%Y-%m-%d_%H-%M-%S).menu-${opt}.XXXXXXXX.txt"); then
   if ! executar_menu > "$LOG_FILE" 2>&1; then printf '[AVISO] Execução retornou falha.\n' >&2; fi
   case "$opt" in
    2|3|4|5|6|7|8|9) ler_orientacao "$LOG_FILE";;
    *) cat -- "$LOG_FILE";;
   esac
   save_log "$opt" "$titulo" || printf '[AVISO] Falha total ou parcial na geração dos relatórios.\n' >&2
  else
   LOG_FILE=''
   printf '[AVISO] Não foi possível criar os relatórios.\n' >&2
   case "$opt" in
    2|3|4|5|6|7|8|9)
     if SESSION_DIR=$(mktemp -d /tmp/ip-a-look.XXXXXXXX); then
      executar_menu > "$SESSION_DIR/leitura.txt" 2>&1
      ler_orientacao "$SESSION_DIR/leitura.txt"
      cleanup_session; SESSION_DIR=''
     else executar_menu; fi;;
    *) executar_menu;;
   esac
  fi;;
 *) executar_menu;;
 esac
 while :; do
  section 'NAVEGAÇÃO'
  panel_fill
  case "$opt" in
   2|3|4|5|6|7|8|9)
    center 112 '1 - Abrir TXT | 2 - Abrir HTML | 3 - Abrir JSON | 4 - Abrir CSV | X - VOLTAR ao MENU principal | 0 - SAIR';;
   *) center 112 '1 - Abrir TXT | 2 - Abrir HTML | 3 - Abrir JSON | 4 - Abrir CSV | X - Retornar | 0 - SAIR';;
  esac
  row "$CT" "$C_FILL"
  panel_fill
  close_panel
  choose_option back
  case "$back" in
   x|X) break;; 0) exit 0;;
   1) abrir_atual txt;; 2) abrir_atual html;; 3) abrir_atual json;; 4) abrir_atual csv;;
  esac
 done
done

