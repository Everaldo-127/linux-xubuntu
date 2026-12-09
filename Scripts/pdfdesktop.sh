#!/usr/bin/env bash
# PDF Easy Desktop - Instalador
# Autor: Everaldo Costa Silva - Licenca MIT
# Rode: bash PDF-Easy-Desktop-FINAL.sh
umask 077
unset PYTHONPATH PYTHONHOME
if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != root ]; then
  exec sudo -H -u "$SUDO_USER" bash "$0" "$@"
fi
if ! command -v python3 >/dev/null 2>&1; then
  echo "Python 3 ausente: iniciando preparacao pelo gerenciador nativo."
  PRIV=""
  if command -v sudo >/dev/null 2>&1; then PRIV=sudo; elif command -v doas >/dev/null 2>&1; then PRIV=doas; fi
  if [ -n "${PDF_EASY_DRYRUN:-}" ]; then echo "Simulacao: Python 3 necessario."; exit 0; fi
  if [ "$(id -u)" -eq 0 ]; then PRIV=""; elif [ -z $PRIV ]; then echo "Sem sudo/doas para instalar Python 3."; exit 1; fi
  if command -v apt-get >/dev/null 2>&1; then $PRIV apt-get install -y python3
  elif command -v dnf >/dev/null 2>&1; then $PRIV dnf install -y python3
  elif command -v yum >/dev/null 2>&1; then $PRIV yum install -y python3
  elif command -v pacman >/dev/null 2>&1; then $PRIV pacman -S --needed --noconfirm python
  elif command -v zypper >/dev/null 2>&1; then $PRIV zypper --non-interactive install python3
  elif command -v apk >/dev/null 2>&1; then $PRIV apk add python3
  elif command -v xbps-install >/dev/null 2>&1; then $PRIV xbps-install -y python3
  elif command -v emerge >/dev/null 2>&1; then $PRIV emerge --noreplace dev-lang/python
  fi
  command -v python3 >/dev/null 2>&1 || { echo "Python 3 indispensavel e indisponivel."; exit 1; }
fi
APP_DIR="$HOME/PDF-Easy-Desktop"
AMBIENTE_GRAFICO=0
if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then AMBIENTE_GRAFICO=1; fi
[ "${1:-}" = "--cli" ] && AMBIENTE_GRAFICO=0
echo "Kernel: $(uname -sr 2>/dev/null)"
if [ -r /etc/os-release ]; then
  DISTRO=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release | head -n 1)
  echo "Distribuicao: $DISTRO"
fi
if [ "$AMBIENTE_GRAFICO" -eq 1 ]; then echo "Ambiente: sessao grafica detectada"; else echo "Ambiente: console/TTY/SSH (modo CLI)"; fi
DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
if [ -z "$DESKTOP_DIR" ] || [ ! -d "$DESKTOP_DIR" ]; then DESKTOP_DIR=""; fi
for c in "$HOME/Área de trabalho" "$HOME/Área de Trabalho" "$HOME/Area de trabalho" "$HOME/Desktop" "$HOME/desktop"; do
  if [ -z "$DESKTOP_DIR" ] && [ -d "$c" ]; then DESKTOP_DIR="$c"; fi
done
[ -z "$DESKTOP_DIR" ] && DESKTOP_DIR="$HOME/Desktop"
if [ -n "${PDF_EASY_DRYRUN:-}" ]; then echo "Simulacao: nenhuma alteracao no sistema ou nos arquivos."; exit 0; fi
if [ -L "$APP_DIR" ]; then echo "Diretorio do programa e link simbolico: recusado." >&2; exit 1; fi
mkdir -p -- "$APP_DIR" || exit 1
python3 -I - <<'PYSEG' || exit 1
from pathlib import Path
import os, stat, shutil, tempfile
app=Path(os.environ["HOME"])/"PDF-Easy-Desktop"
def verificar(p):
    if p.is_symlink(): raise SystemExit("Link simbolico recusado: "+str(p))
    if p.exists():
        st=p.stat()
        if st.st_uid==os.getuid() and st.st_mode & 0o022:
            if not (p.is_dir() or (p.is_file() and st.st_nlink==1)): raise SystemExit("Tipo de arquivo invalido: "+str(p))
            p.chmod(stat.S_IMODE(st.st_mode) & ~0o022)
            print("Permissoes ajustadas automaticamente: "+str(p))
        elif st.st_uid!=os.getuid():
            raise SystemExit("Arquivo pertence a outro usuario: "+str(p))
verificar(app)
for nome in ("app.py","abrir.sh","erro.log","pdf-easy.png","instalacao-pip.log","venv","backups"):
    p=app/nome; verificar(p)
    if p.exists():
        if nome in ("venv","backups"):
            if not p.is_dir(): raise SystemExit("Diretorio invalido: "+str(p))
        elif not p.is_file() or p.stat().st_nlink!=1: raise SystemExit("Arquivo inseguro: "+str(p))
        elif nome.endswith(".log"): p.chmod(0o600)
nomes=("app.py","abrir.sh","pdf-easy.png")
if any((app/n).is_file() for n in nomes):
    base=app/"backups";base.mkdir(mode=0o700,exist_ok=True)
    b=Path(tempfile.mkdtemp(prefix="antes-",dir=base))
    for n in nomes:
        p=app/n
        if p.is_file(): shutil.copy2(p,b/n)
    rollback="""#!/usr/bin/env bash
set -e
umask 077
unset PYTHONPATH PYTHONHOME
python3 -I - "$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)" <<'PYREST'
from pathlib import Path
import os, tempfile, shutil
b=Path(__import__('sys').argv[1])
app=b.parent.parent
if app.name!='PDF-Easy-Desktop' or app.parent!=Path.home() or app.is_symlink() or b.is_symlink() or b.parent.is_symlink(): raise SystemExit('Backup invalido')
for n in ('app.py','abrir.sh','pdf-easy.png'):
    src=b/n;dst=app/n
    if src.is_symlink() or dst.is_symlink(): raise SystemExit('Link recusado')
    if src.exists() and (src.stat().st_uid!=os.getuid() or not src.is_file()): raise SystemExit('Backup inseguro')
    if dst.exists() and (dst.stat().st_uid!=os.getuid() or not dst.is_file()): raise SystemExit('Destino inseguro')
    if src.is_file():
        fd,tmp=tempfile.mkstemp(dir=app,prefix='.rollback-');os.close(fd)
        try: shutil.copy2(src,tmp);os.replace(tmp,dst)
        finally:
            if os.path.exists(tmp): os.unlink(tmp)
print('Backup do aplicativo restaurado; relatorios e documentos preservados.')
PYREST
"""
    f=b/"rollback.sh";f.write_text(rollback,encoding="utf-8");f.chmod(0o700)
    print("Backup offline: "+str(b))
PYSEG
if [ "$AMBIENTE_GRAFICO" -eq 1 ]; then mkdir -p -- "$DESKTOP_DIR"; fi
echo "=== PDF Easy Desktop - Instalador FULL ==="
echo "[1/5] Programa: $APP_DIR"
echo "[1/5] Area de trabalho: $DESKTOP_DIR"
echo "[2/5] Ferramentas: instalando SOMENTE o que falta, com o gerenciador de pacotes reconhecido neste computador..."
tem_cmd(){ command -v "$1" >/dev/null 2>&1; }
tem_lo(){ tem_cmd libreoffice || tem_cmd soffice; }
executar(){ if [ -n "${PDF_EASY_DRYRUN:-}" ]; then echo "      [simulado] $*"; return 0; fi; "$@"; }
calcular_faltas(){
  FALTAS=()
  if [ "$AMBIENTE_GRAFICO" -eq 1 ]; then python3 -c "import tkinter" 2>/dev/null || FALTAS+=(tk); fi
  tem_cmd pdfseparate || FALTAS+=(poppler)
  tem_cmd qpdf || FALTAS+=(qpdf)
  tem_cmd gs || FALTAS+=(gs)
  tem_lo || FALTAS+=(lo)
  python3 -m pip --version >/dev/null 2>&1 || FALTAS+=(pip)
  python3 -c "import ensurepip" 2>/dev/null || FALTAS+=(venv)
  python3 -c "import PIL" 2>/dev/null || FALTAS+=(pil)
  if [ "$AMBIENTE_GRAFICO" -eq 1 ]; then tem_cmd xdg-open || FALTAS+=(xdg); fi
}
pacotes_de(){
  case "$1" in
    apt) case "$2" in tk) echo python3-tk;; poppler) echo poppler-utils;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo "libreoffice-writer libreoffice-pdfimport";; pip) echo python3-pip;; venv) echo python3-venv;; pil) echo python3-pil;; xdg) echo xdg-utils;; esac;;
    dnf|yum) case "$2" in tk) echo python3-tkinter;; poppler) echo poppler-utils;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo "libreoffice-writer libreoffice-pdfimport";; pip) echo python3-pip;; pil) echo python3-pillow;; xdg) echo xdg-utils;; esac;;
    pacman) case "$2" in tk) echo tk;; poppler) echo poppler;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo libreoffice-fresh;; pip) echo python-pip;; pil) echo python-pillow;; xdg) echo xdg-utils;; esac;;
    zypper) case "$2" in tk) echo python3-tk;; poppler) echo poppler-tools;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo libreoffice-writer;; pip) echo python3-pip;; pil) echo python3-Pillow;; xdg) echo xdg-utils;; esac;;
    apk) case "$2" in tk) echo py3-tkinter;; poppler) echo poppler-utils;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo libreoffice-writer;; pip) echo py3-pip;; pil) echo py3-pillow;; xdg) echo xdg-utils;; esac;;
    xbps) case "$2" in tk) echo python3-tkinter;; poppler) echo poppler-utils;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo libreoffice-writer;; pip) echo python3-pip;; pil) echo python3-Pillow;; xdg) echo xdg-utils;; esac;;
    emerge) case "$2" in tk) echo dev-lang/tk;; poppler) echo app-text/poppler;; qpdf) echo app-text/qpdf;; gs) echo app-text/ghostscript-gpl;; lo) echo app-office/libreoffice;; pip) echo dev-python/pip;; pil) echo dev-python/pillow;; xdg) echo x11-misc/xdg-utils;; esac;;
    brew) case "$2" in tk) echo python-tk;; poppler) echo poppler;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo libreoffice;; pil) echo pillow;; esac;;
    nix) case "$2" in tk) echo python3Packages.tkinter;; poppler) echo poppler_utils;; qpdf) echo qpdf;; gs) echo ghostscript;; lo) echo libreoffice;; pip) echo python3Packages.pip;; pil) echo python3Packages.pillow;; xdg) echo xdg-utils;; esac;;
    snap) case "$2" in lo) echo libreoffice;; esac;;
  esac
}
atualizar_indice(){
  case "$1" in
    apt) executar $SUDO apt-get update;;
    zypper) executar $SUDO zypper --non-interactive refresh;;
    apk) executar $SUDO apk update;;
    xbps) executar $SUDO xbps-install -S;;
  esac
}
instalar_um(){
  case "$1" in
    apt) executar $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$2";;
    dnf) executar $SUDO dnf install -y "$2";;
    yum) executar $SUDO yum install -y "$2";;
    pacman) executar $SUDO pacman -S --noconfirm --needed "$2";;
    zypper) executar $SUDO zypper --non-interactive install "$2";;
    apk) executar $SUDO apk add "$2";;
    xbps) executar $SUDO xbps-install -y "$2";;
    emerge) executar $SUDO emerge --noreplace "$2";;
    brew) if [ "$2" = libreoffice ]; then executar brew install --cask libreoffice; else executar brew install "$2"; fi;;
    nix) executar nix-env -iA "nixpkgs.$2";;
    snap) executar $SUDO snap install "$2";;
  esac
}
pacote_instalado(){
  case "$1" in
    apt) dpkg-query -W -f='${Status}' "$2" 2>/dev/null | grep -q 'install ok installed';;
    dnf|yum|zypper) rpm -q "$2" >/dev/null 2>&1;;
    pacman) pacman -Q "$2" >/dev/null 2>&1;;
    apk) apk info -e "$2" >/dev/null 2>&1;;
    xbps) xbps-query "$2" >/dev/null 2>&1;;
    emerge) command -v qlist >/dev/null 2>&1 && qlist -I "$2" | grep -q .;;
    brew) brew list --versions "$2" >/dev/null 2>&1;;
    snap) snap list "$2" >/dev/null 2>&1;;
    *) return 1;;
  esac
}
pacote_disponivel(){
  case "$1" in
    apt) apt-cache show "$2" 2>/dev/null | grep -q '^Package:';;
    dnf|yum) "$1" list --available "$2" >/dev/null 2>&1;;
    pacman) pacman -Si "$2" >/dev/null 2>&1;;
    zypper) zypper --non-interactive info "$2" 2>/dev/null | grep -q '^Name *:';;
    apk) apk search -x "$2" 2>/dev/null | grep -q .;;
    xbps) xbps-query -R "$2" >/dev/null 2>&1;;
    emerge) emerge --pretend --nodeps "$2" >/dev/null 2>&1;;
    brew) brew info "$2" >/dev/null 2>&1;;
    nix) nix-env -qaA "nixpkgs.$2" 2>/dev/null | grep -q .;;
    snap) snap info "$2" >/dev/null 2>&1;;
    *) return 1;;
  esac
}
SUDO=""
if [ "$(id -u)" -ne 0 ]; then
  if tem_cmd sudo; then SUDO="sudo"; elif tem_cmd doas; then SUDO="doas"; fi
fi
GERENCIADORES=()
for g in apt-get:apt dnf:dnf yum:yum pacman:pacman zypper:zypper apk:apk xbps-install:xbps emerge:emerge brew:brew nix-env:nix snap:snap; do
  tem_cmd "${g%%:*}" && GERENCIADORES+=("${g##*:}")
done
calcular_faltas
if [ "${#FALTAS[@]}" -eq 0 ]; then
  echo "      Tudo ja instalado: nada para baixar."
elif [ "${#GERENCIADORES[@]}" -eq 0 ]; then
  echo "      AVISO: nenhum gerenciador de pacotes reconhecido. Instale manualmente: ${FALTAS[*]}"
else
  echo "      Gerenciadores reconhecidos: ${GERENCIADORES[*]}"
  echo "      Faltando: ${FALTAS[*]}"
  [ -n "$SUDO" ] && echo "      Permissao de administrador via: $SUDO (pode pedir a sua senha)"
  ID_DISTRO=$(sed -n 's/^ID=//p' /etc/os-release 2>/dev/null | tr -d '"' | head -n 1)
  case "$ID_DISTRO" in
    ubuntu|debian|linuxmint|pop|kali|neon|zorin|elementary) pm_preferido=apt;;
    fedora|rhel|centos|rocky|almalinux|ol) pm_preferido=dnf;;
    arch|manjaro|endeavouros|garuda) pm_preferido=pacman;;
    opensuse*|sles) pm_preferido=zypper;;
    alpine) pm_preferido=apk;; void) pm_preferido=xbps;; gentoo) pm_preferido=emerge;;
    *) pm_preferido="${GERENCIADORES[0]}";;
  esac
  PM="${GERENCIADORES[0]}"
  for g in "${GERENCIADORES[@]}"; do [ "$g" = "$pm_preferido" ] && PM="$g"; done
  for pm in "$PM"; do
    calcular_faltas
    [ "${#FALTAS[@]}" -eq 0 ] && break
    echo "      [$pm] instalando: ${FALTAS[*]}"
    atualizar_indice "$pm" || true
    for item in "${FALTAS[@]}"; do
      for pacote in $(pacotes_de "$pm" "$item"); do
        if pacote_instalado "$pm" "$pacote"; then echo "      OK: $pacote ja instalado"; continue; fi
        if ! pacote_disponivel "$pm" "$pacote"; then echo "      AVISO: $pacote nao confirmado no repositorio configurado"; continue; fi
        if [ "$(id -u)" -ne 0 ] && [ -z "$SUDO" ] && [ "$pm" != brew ] && [ "$pm" != nix ]; then echo "      AVISO: sudo/doas indisponivel para $pacote"; continue; fi
        instalar_um "$pm" "$pacote" || echo "      AVISO: [$pm] nao instalou $pacote"
      done
    done
  done
fi
PYX="python3"
LOG_PIP="$APP_DIR/instalacao-pip.log"
LIBS=()
for par in fitz:PyMuPDF PIL:Pillow pdf2docx:pdf2docx; do
  python3 -c "import ${par%%:*}" 2>/dev/null || { [ -x "$APP_DIR/venv/bin/python" ] && "$APP_DIR/venv/bin/python" -c "import ${par%%:*}" 2>/dev/null; } || LIBS+=("$par")
done
[ -x "$APP_DIR/venv/bin/python" ] && PYX="$APP_DIR/venv/bin/python"
if [ "${#LIBS[@]}" -gt 0 ] && python3 -m pip --version >/dev/null 2>&1; then
  echo "      [pip] bibliotecas Python que faltam: ${LIBS[*]##*:}"
  if [ ! -x "$APP_DIR/venv/bin/python" ]; then
    executar python3 -m venv --system-site-packages "$APP_DIR/venv" >>"$LOG_PIP" 2>&1 && echo "      [pip] ambiente proprio criado: $APP_DIR/venv" || echo "      [pip] ambiente proprio indisponivel: usando a instalacao do usuario"
  fi
  [ -x "$APP_DIR/venv/bin/python" ] && PYX="$APP_DIR/venv/bin/python"
  echo "      [pip] aguarde: o pdf2docx baixa NumPy e OpenCV (centenas de MB) e pode levar alguns minutos. Nao esta travado."
  pip_instalar(){
    if [ "$PYX" != python3 ]; then executar "$PYX" -m pip --isolated install --index-url https://pypi.org/simple --quiet --progress-bar off --default-timeout 60 --retries 3 "$1"
    else echo "Ambiente virtual indisponivel; Python do sistema nao sera alterado."; return 1
    fi
  }
  for par in "${LIBS[@]}"; do
    biblioteca="${par##*:}"
    pip_instalar "$biblioteca" >>"$LOG_PIP" 2>&1 &
    pid=$!; seg=0
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r      [pip] baixando e instalando %s ... %ds ' "$biblioteca" "$seg"; sleep 1; seg=$((seg+1))
    done
    if wait "$pid"; then printf '\r      OK: %s instalado em %ds                              \n' "$biblioteca" "$seg"
    else printf '\r      AVISO: nao instalou %s (veja %s)                    \n' "$biblioteca" "$LOG_PIP"; fi
  done
fi
echo "[3/5] Verificacao de TUDO:"
for C in python3 pdfseparate pdfunite pdfinfo pdftotext pdfimages qpdf gs xdg-open; do
  if tem_cmd "$C"; then echo "      OK: $C"; else echo "      FALTA: $C"; fi
done
if tem_lo; then echo "      OK: libreoffice (PDF -> .DOC)"; else echo "      FALTA: libreoffice (necessario para a funcao 19)"; fi
python3 -c "import tkinter" 2>/dev/null && echo "      OK: tkinter" || echo "      FALTA: tkinter"
"$PYX" -c "import fitz" 2>/dev/null && echo "      OK: PyMuPDF" || echo "      FALTA: PyMuPDF"
"$PYX" -c "import pdf2docx" 2>/dev/null && echo "      OK: pdf2docx (conversao PDF -> DOC com layout)" || echo "      AVISO: pdf2docx ausente (a funcao 19 usa o LibreOffice)"
echo "[4/5] Criando o programa PYTHON (texto limpo, 24 menus, mecanismos da CLI)..."

APP_STAGE=$(mktemp "$APP_DIR/.app.XXXXXX") || exit 1
trap '[ -z "${APP_STAGE:-}" ] || rm -f -- "$APP_STAGE"' EXIT
cat > "$APP_STAGE" <<'PYEOF'
#!/usr/bin/env python3
# PDF Easy Desktop - Autor: Everaldo Costa Silva - Licenca MIT
import os, sys, json, csv, shutil, subprocess, glob, re, time, platform
from urllib.parse import quote
os.umask(0o077)
from pathlib import Path
from datetime import datetime
try:
    import tkinter as tk
    from tkinter import scrolledtext
except ImportError:
    tk=None; scrolledtext=None
PROG="PDF Easy Desktop"; VER="1.6.0"
CORES_MENU={n:"#01875a" for n in range(1,25)}
COLOR_MENU=[("#1d4ed8","#dbeafe"),("#7c3aed","#ede9fe"),("#0f766e","#ccfbf1"),("#b45309","#fef3c7"),("#be185d","#fce7f3"),("#047857","#d1fae5"),("#b91c1c","#fee2e2"),("#4338ca","#e0e7ff")]
COLOR_FORMATOS={"json":"#7c3aed","html":"#1d4ed8","csv":"#047857","txt":"#b45309"}
AUTOR="Everaldo Costa Silva"
HOME=Path(os.environ.get("HOME") or str(Path.home()))
UI="Helvetica"; MONO="Courier"; BRAND="Helvetica"
def escolher_fontes(root):
    global UI, MONO, BRAND
    try:
        import tkinter.font as tkfont
        fam={f.lower():f for f in tkfont.families(root)}
        def pick(lista, padrao):
            for n in lista:
                if n.lower() in fam: return fam[n.lower()]
            return padrao
        UI=pick(["Poppins","Nunito","Segoe UI","Ubuntu","Open Sans","Roboto","Noto Sans","DejaVu Sans"],"Helvetica")
        BRAND=pick(["Poppins","Montserrat","Ubuntu","Nunito","Roboto","DejaVu Sans"],UI)
        MONO=pick(["JetBrains Mono","Fira Code","Ubuntu Mono","Roboto Mono","DejaVu Sans Mono","Liberation Mono"],"Courier")
    except Exception: pass
GRAFICO_INVALIDO=False
def ambiente_grafico():
    return not GRAFICO_INVALIDO and bool(os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY"))
def find_desktop():
    try:
        r=subprocess.run(["xdg-user-dir","DESKTOP"], capture_output=True, text=True)
        c=Path(r.stdout.strip())
        if c.is_absolute() and str(c).startswith(str(HOME)) and c.is_dir(): return c
    except Exception: pass
    for envk in ["XDG_DESKTOP_DIR"]:
        c=Path(os.environ.get(envk) or "")
        if c.is_absolute() and str(c).startswith(str(HOME)) and c.is_dir(): return c
    for c in [HOME/"Área de trabalho", HOME/"Área de Trabalho", HOME/"Area de trabalho", HOME/"Desktop", HOME/"desktop"]:
        if c.is_dir(): return c
    return HOME/"Desktop" if ambiente_grafico() else HOME
DESKTOP=find_desktop()
BASE=HOME/"pdf-easy"; REPORTS=BASE/"reports"
SEQ=[0]
CURRENT={"prefix":"", "dest":None, "custom_dir":None, "custom_prefix":None}
CONTADOR=[0]
def expandir_padrao(padrao, indice):
    s=(padrao or "").strip()
    if "/" in s or "\\" in s or s in (".","..") or any(ord(c)<32 for c in s) or len(s.encode("utf-8"))>180: raise ValueError("Prefixo invalido: use apenas um nome de arquivo de ate 180 bytes.")
    if s.lower().endswith(".pdf"): s=s[:-4]
    if "*" in s:
        antes, depois = s.split("*", 1)
        zeros=len(antes) - len(antes.rstrip("0")) if antes.endswith("0") else 0
        if zeros:
            largura=zeros+1; base=antes[:len(antes)-zeros]
            return f"{base}{indice:0{largura}d}{depois}"
        return f"{antes}{indice:02d}{depois}"
    if s and s[-1].isdigit():
        return s[:-1] + f"{indice:02d}"
    return f"{s}{indice:02d}"
def nome_pdf(stem, sufixo, indice=None, ext="pdf"):
    if CURRENT.get("custom_prefix"):
        if indice is None:
            CONTADOR[0]+=1; indice=CONTADOR[0]
        base=expandir_padrao(CURRENT["custom_prefix"], indice)
        return f"{base}.{ext}"
    base=f"{stem}-{CURRENT.get('prefix') or datetime.now().strftime('%d%m%Y%H%M')}"
    if indice is not None:
        base=f"{base}-{indice:03d}"
    return f"{base}.{ext}"
def verificar_saida(caminho):
    p=Path(caminho)
    if not p.is_file() or p.is_symlink() or p.stat().st_size==0:
        raise RuntimeError(f"PDF nao foi criado: {p.name} (arquivo ausente ou vazio em {p.parent})")
    return p
def garantir_fitz():
    try:
        import fitz; return fitz
    except Exception as e:
        raise RuntimeError("PyMuPDF (fitz) nao esta instalado e e o motor principal da geracao. Rode o instalador de novo (ele instala PyMuPDF) ou: pip3 install --user PyMuPDF") from e
LAST_EXEC={"dest":None, "arquivos":[], "relatorios":[], "op":"", "detalhe":""}
def prefixo(): return CURRENT.get("prefix") or "PDFEasy"
def arquivo_info(p):
    p=Path(p)
    try: tam=p.stat().st_size if p.exists() else 0
    except Exception: tam=0
    pags=""
    if p.suffix.lower()==".pdf" and p.exists():
        try: pags=str(paginas(p) or "")
        except Exception: pags=""
    return {"numero":0,"nome":p.name,"tipo":(p.suffix[1:].upper() or "ARQUIVO"),"tamanho_bytes":tam,"tamanho":f"{tam/1024:.1f} KB" if tam>=1024 else f"{tam} bytes","paginas":pags,"caminho":str(p)}
def arquivos_da_pasta(dest):
    dest=Path(dest); out=[]
    if not dest.is_dir(): return out
    for f in sorted(dest.iterdir()):
        if f.is_file() and "-report-" not in f.name and f.name not in ("resumo-exclusao.txt",):
            out.append(f)
    return out
def tem(cmd): return shutil.which(cmd) is not None
def apagar_seguro(p):
    p=Path(p)
    if not any(re.fullmatch(r"LOG-MENU[0-9]+",x) for x in p.parts): return False
    if p.is_symlink() or "-report-" not in p.name: return False
    if p.suffix not in (".json",".csv",".html",".txt"): return False
    if not p.is_file() or p.resolve()!=p.absolute(): return False
    try:
        st=p.stat(); parent=p.parent.stat()
        if st.st_uid!=os.getuid() or parent.st_uid!=os.getuid() or st.st_nlink!=1 or parent.st_mode & 0o022: return False
        p.unlink(); return True
    except Exception: return False
def excluir_relatorios_cli(escolhidos,menu,operacao):
    # Snapshot only the exact report sets confirmed by the user.
    origens=[Path(p) for p in escolhidos]
    if not origens: raise ValueError("Nenhum relatorio para excluir.")
    d=pasta_menu(menu)
    auditoria=d/f"{prefixo()}-resumo-exclusao.txt"
    # Create the audit file before deleting anything, so write permissions are checked.
    linhas=["PDF Easy Desktop | "+operacao,"Data: "+datetime.now().strftime("%Y-%m-%d %H:%M:%S"),"Somente relatorios; PDFs e demais arquivos originais preservados.",""]
    removidos=ausentes=falhas=conjuntos_ok=0
    with auditoria.open("x",encoding="utf-8") as log:
        log.write("\n".join(linhas)+"\n"); log.flush()
        for origem in origens:
            grupo_ok=True
            try:
                meta=json.loads(origem.read_text(encoding="utf-8"))
                valido=(not origem.is_symlink() and origem.parent.stat().st_uid==os.getuid() and not origem.parent.stat().st_mode & 0o022 and meta.get("programa") in ("PDF Easy","PDF Easy Desktop") and meta.get("relatorio")==origem.stem and Path(meta.get("pasta_saida","")).resolve()==origem.parent.resolve())
            except (OSError,ValueError,TypeError,AttributeError): valido=False
            if not valido:
                falhas+=4; log.write("\nRelatorio nao excluido (identidade nao confirmada): "+str(origem)+"\n"); log.flush(); continue
            log.write("\nRelatorio: "+str(origem.with_suffix(""))+"\n")
            for ext in ("html","csv","txt","json"):
                alvo=origem.with_suffix("."+ext)
                try:
                    if not alvo.exists() and not alvo.is_symlink():
                        estado="JA AUSENTE"; ausentes+=1
                    elif ext=="json" and not grupo_ok:
                        estado="PRESERVADO PARA NOVA TENTATIVA"; falhas+=1
                    elif alvo.is_symlink() or alvo.resolve()!=alvo.absolute():
                        estado="NAO EXCLUIDO (caminho inseguro)"; falhas+=1; grupo_ok=False
                    elif apagar_seguro(alvo):
                        estado="EXCLUIDO"; removidos+=1
                    else:
                        estado="FALHA NA EXCLUSAO"; falhas+=1; grupo_ok=False
                except OSError:
                    estado="FALHA NA EXCLUSAO"; falhas+=1; grupo_ok=False
                log.write(f"  {ext.upper():4s} | {estado} | {alvo.name}\n"); log.flush()
            if grupo_ok: conjuntos_ok+=1
        detalhe=f"Relatorios: {conjuntos_ok}/{len(origens)} | Arquivos excluidos: {removidos} | Ausentes: {ausentes} | Falhas/preservados: {falhas}. PDFs e arquivos originais preservados."
        log.write("\nRESUMO\n"+detalhe+"\n")
    relatorio(operacao,detalhe,d,[auditoria])
    return d,detalhe

def navegador_candidatos(uri):
    import shlex
    vistos=set()
    def unico(cmd):
        k=tuple(cmd)
        if k not in vistos:
            vistos.add(k); return cmd
        return None
    # Honor the explicitly configured browser without shell evaluation.
    configurado=os.environ.get("BROWSER","")
    for item in configurado.split(os.pathsep):
        if not item.strip(): continue
        try: args=shlex.split(item)
        except ValueError: continue
        if not args: continue
        exe=shutil.which(args[0])
        if not exe: continue
        if Path(exe).name in ("lynx","links","links2","w3m","elinks"): continue
        cmd=[exe]+[a.replace("%s",uri) for a in args[1:]]
        if not any("%s" in a for a in args[1:]): cmd.append(uri)
        x=unico(cmd)
        if x: yield x
    # Query the desktop's actual default browser, not the default PDF viewer.
    if shutil.which("xdg-settings") and shutil.which("gio"):
        try:
            r=subprocess.run(["xdg-settings","get","default-web-browser"],capture_output=True,text=True,timeout=3)
            desktop=r.stdout.strip()
            if r.returncode==0 and re.fullmatch(r"[A-Za-z0-9_.-]+\.desktop",desktop):
                bases=[Path(os.environ.get("XDG_DATA_HOME",str(HOME/".local/share")))]
                bases.extend(Path(x) for x in os.environ.get("XDG_DATA_DIRS","/usr/local/share:/usr/share").split(":") if x)
                for base in bases:
                    entry=base/"applications"/desktop
                    if entry.is_file():
                        x=unico(["gio","launch",str(entry),uri])
                        if x: yield x
                        break
        except (OSError,subprocess.SubprocessError): pass
    for nome in ("firefox","firefox-esr","chromium","chromium-browser","google-chrome","google-chrome-stable","brave-browser","brave","microsoft-edge","microsoft-edge-stable","vivaldi","vivaldi-stable","opera","librewolf","waterfox","floorp","thorium-browser","falkon","epiphany","qutebrowser","konqueror"):
        exe=shutil.which(nome)
        if exe:
            x=unico([exe,uri])
            if x: yield x
    if shutil.which("flatpak"):
        for appid in ("org.mozilla.firefox","org.chromium.Chromium","com.google.Chrome","com.brave.Browser","com.microsoft.Edge","io.gitlab.librewolf-community","com.vivaldi.Vivaldi","org.gnome.Epiphany"):
            try:
                r=subprocess.run(["flatpak","info",appid],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=3)
                if r.returncode==0: yield ["flatpak","run",appid,uri]
            except (OSError,subprocess.SubprocessError): pass
def abrir_navegador(alvo):
    if not ambiente_grafico(): return False
    uri=str(alvo) if str(alvo).startswith(("https://","http://")) else Path(alvo).resolve().as_uri()
    for cmd in navegador_candidatos(uri):
        try:
            p=subprocess.Popen(cmd,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            try: rc=p.wait(timeout=0.35)
            except subprocess.TimeoutExpired: return True
            if rc==0: return True
        except OSError: continue
    return False
def visualizar_pdf_ambiente(pdf):
    pdf=Path(pdf)
    if abrir_navegador(pdf): return "PDF aberto no navegador detectado (uma unica aba/arquivo)."
    if ambiente_grafico():
        if shutil.which("xdg-open"):
            subprocess.Popen(["xdg-open",str(pdf)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
            return "Navegador nao encontrado; PDF enviado ao visualizador padrao do sistema."
        return "Nenhum navegador/visualizador detectado. PDF salvo em "+str(pdf)
    # Without a display, do not launch graphical programs or pretend to render a PDF.
    if sys.stdin.isatty() and sys.stdout.isatty():
        try:
            fitz=garantir_fitz(); import pydoc
            with fitz.open(str(pdf)) as doc:
                partes=[]
                for i,pg in enumerate(doc,1):
                    texto=pg.get_text().strip()
                    partes.append(f"=== PAGINA {i}/{doc.page_count} ===\n"+(texto or "[Pagina sem texto extraivel; consulte o PDF para imagens e layout.]"))
            pydoc.pager("\n\n".join(partes))
            return "Texto exibido no terminal; PDF integral salvo em "+str(pdf)
        except Exception as e: return "Visualizacao textual indisponivel: "+str(e)+". PDF salvo em "+str(pdf)
    return "Sem sessao grafica/TTY interativo: PDF integral salvo em "+str(pdf)
def abrir_seguro(p):
    import subprocess as _sp
    if isinstance(p, str) and p.startswith("https://github.com/Everaldo-127/"):
        if abrir_navegador(p): return True
        print("Documentacao: "+p); return False
    p=Path(p)
    if not p.is_file() or p.is_symlink(): return False
    if p.suffix.lower() not in (".pdf",".doc",".docx",".png",".jpg",".jpeg",".txt",".csv",".json",".html"): return False
    if not any(re.fullmatch(r"LOG-MENU[0-9]+",x) for x in p.parts): return False
    if p.suffix.lower()==".html" and abrir_navegador(p): return True
    if not ambiente_grafico():
        if p.suffix.lower() in (".json",".csv",".txt",".html") and sys.stdout.isatty():
            import pydoc; pydoc.pager(p.read_text(encoding="utf-8",errors="replace")); return True
        print(str(p)); return True
    if not shutil.which("xdg-open"): return False
    _sp.Popen(["xdg-open", str(p)]); return True
def salvar_seguro(dest, nome):
    dest=Path(dest); alvo=dest/nome
    if alvo.suffix.lower()==".pdf" and alvo.name.startswith("arquivo1"):
        pass
    return alvo
def run(cmd):
    permitidos=(["libreoffice"], ["pdfinfo"])
    if not any(cmd[:1]==p for p in permitidos): raise RuntimeError(f"Comando nao permitido: {cmd[:1]}")
    r=subprocess.run(cmd, capture_output=True, text=True,timeout=60); return r
def slug(s):
    import unicodedata
    p=unicodedata.normalize("NFKD", s.casefold()).encode("ascii","ignore").decode()
    w=re.findall(r"[a-z0-9]+", p); return "-".join(w[:3])[:20] or "execucao"
class OperacaoCancelada(Exception):
    pass

def abrir_pasta_execucao(dest):
    # Only a completed execution's newly created directory may be opened.
    if not dest: return False
    pasta=Path(dest)
    if not pasta.is_absolute() or not pasta.is_dir() or pasta.is_symlink(): return False
    if not any(re.fullmatch(r"LOG-MENU[0-9]+",part) for part in pasta.parts): return False
    if not any(f.is_file() and not f.is_symlink() for f in pasta.iterdir()): return False
    if not ambiente_grafico() or not shutil.which("xdg-open"):
        print("Pasta de saida: "+str(pasta))
        return True
    subprocess.Popen(["xdg-open",str(pasta)],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    return True

def pasta_menu(n):
    CURRENT["menu"]=n
    if n in (19,20):
        base=find_desktop()/f"LOG-MENU{n}"
    elif CURRENT.get("custom_dir"):
        base0=Path(CURRENT["custom_dir"])
        if base0.is_file(): base0=base0.parent
        base=base0 if base0.name.startswith("LOG-MENU") else base0/f"LOG-MENU{n}"
    else:
        base=find_desktop()/f"LOG-MENU{n}"
    if CURRENT.get("custom_prefix"): expandir_padrao(CURRENT["custom_prefix"],1)
    if base.is_symlink(): raise RuntimeError("Pasta de saida com link simbolico recusada.")
    base.mkdir(parents=True,exist_ok=True,mode=0o700)
    st=base.stat()
    if st.st_uid==os.getuid() and st.st_mode & 0o022:
        try: base.chmod(st.st_mode & 0o777 & ~0o022)
        except OSError: pass
    # A nova execucao usa um subdiretorio exclusivo e privado.
    stamp=datetime.now().strftime("%Y-%m-%d-%H%M%S")
    i=1
    while True:
        d=base/(stamp if i==1 else f"{stamp}-{i:02d}")
        try: d.mkdir(mode=0o700); break
        except FileExistsError: i+=1
    CURRENT["prefix"]=datetime.now().strftime("%d%m%Y%H%M"); CURRENT["dest"]=d
    return d
def fmt_tam(b):
    if b>=1048576: return f"{b/1048576:.1f} MB"
    if b>=1024: return f"{b/1024:.1f} KB"
    return f"{b} bytes"
def curto(p):
    s=str(p); h=str(HOME)
    return "~"+s[len(h):] if s==h or s.startswith(h+"/") else s
def raiz_exibicao(dest):
    dest=Path(dest)
    for base,nome in ((DESKTOP,"Area de trabalho"),(HOME,"Pasta pessoal (~)")):
        try: return nome, dest.relative_to(base).parts
        except ValueError: pass
    return (dest.anchor or "/"), dest.parts[1:]
def linhas_arvore(dest, infos):
    raiz, partes = raiz_exibicao(dest)
    out=[(raiz,"pasta")]
    for i,p in enumerate(partes): out.append(("   "*i+"└─ "+p,"pasta"))
    ind="   "*len(partes)
    w=min(56, max([len(i["nome"]) for i in infos] or [10]))
    for inf in infos:
        nome=inf["nome"] if len(inf["nome"])<=w else inf["nome"][:w-1]+"…"
        pg=f"{inf['paginas']} pag." if inf.get("paginas") not in ("","0",None) else ""
        out.append((f"{ind}├─ {nome:<{w}}  {inf['tamanho']:>9}  {pg}".rstrip(),"arquivo"))
    out.append((f"{ind}└─ relatorio (JSON • HTML • CSV • TXT)","relatorio"))
    return out
def contexto_execucao():
    distro=platform.system()
    try:
        for linha in Path("/etc/os-release").read_text(encoding="utf-8",errors="replace").splitlines():
            if linha.startswith("PRETTY_NAME="): distro=linha.split("=",1)[1].strip('"'); break
    except OSError: pass
    inicio=CURRENT.get("inicio_monotonic")
    return {"distribuicao":distro,"kernel":platform.release(),"arquitetura":platform.machine(),"interface":CURRENT.get("interface","CLI" if not ambiente_grafico() else "Desktop"),"duracao_s":round(max(0,time.monotonic()-inicio),2) if inicio is not None else None,"origens":list(CURRENT.get("origens",[])),"parametros":list(CURRENT.get("parametros",[])),"prefixo":CURRENT.get("custom_prefix") or "Padrao"}
def csv_seguro(v):
    if isinstance(v,str) and (v.startswith(("\t","\r","\n")) or v.lstrip().startswith(("=","+","-","@"))): return "'"+v
    return v
def relatorio(op, detalhe, dest, arquivos):
    SEQ[0]+=1; agora=datetime.now(); _px=CURRENT.get("prefix") or "PDFEasy"; ident=f"{_px}-report-{slug(op)}-{agora:%d%m%Y%H%M}-{SEQ[0]:03d}"
    dest=Path(dest); dest.mkdir(parents=True, exist_ok=True)
    vistos=set(); reais=[]
    for f in list(arquivos or []) + arquivos_da_pasta(dest):
        fp=Path(f)
        if str(fp) in vistos: continue
        vistos.add(str(fp))
        if fp.is_file() and not fp.is_symlink() and fp.parent==dest and fp.suffix.lower() in (".pdf",".doc",".docx",".png",".jpg",".jpeg",".txt",".csv",".json",".html"): reais.append(fp)
    reais=sorted(reais, key=lambda x: x.name)
    if not reais:
        raise RuntimeError("Nenhum arquivo foi gerado nesta execucao - relatorio NAO criado. Verifique o PDF de origem e tente de novo.")
    menu_numero=int(CURRENT.get("menu") or 0)
    infos=[arquivo_info(f) for f in reais]
    for i,inf in enumerate(infos,1): inf["numero"]=i
    total_bytes=sum(i["tamanho_bytes"] for i in infos)
    total_pdfs=sum(1 for i in infos if i["tipo"]=="PDF")
    rec={"programa":PROG,"versao":VER,"menu_numero":menu_numero,"autor":AUTOR,"licenca":"MIT","data":agora.strftime("%Y-%m-%d %H:%M:%S"),"relatorio":ident,"operacao":op,"estado":"Concluída","detalhe":detalhe,"pasta_saida":str(dest),"total_arquivos":len(infos),"total_pdfs":total_pdfs,"total_tamanho_bytes":total_bytes,"arquivos":infos,"arquivos_gerados":[str(x) for x in reais]}
    ctx=contexto_execucao()
    rec["contexto"]=ctx
    rec["formatos"]={e:f"{ident}.{e}" for e in ("json","html","csv","txt")}
    _tam=fmt_tam(total_bytes); _arv=linhas_arvore(dest, infos)
    linhas=["PDF Easy Desktop  |  Relatorio da execucao","="*66,
        f"{'Funcao':<10}: {menu_numero:02d} - {op}", f"{'Detalhe':<10}: {detalhe}", f"{'Data':<10}: {rec['data']}",
        f"{'Total':<10}: {len(infos)} arquivo(s)  •  {total_pdfs} PDF(s)  •  {_tam}", f"{'Local':<10}: {dest}",
        "-"*66,"ONDE FICARAM OS ARQUIVOS"]+[t for t,_k in _arv]+["-"*66,f"Relatorio: {ident}"]
    linhas+=["","CONTEXTO DA EXECUCAO",f"Distribuicao: {ctx['distribuicao']}",f"Kernel: {ctx['kernel']}",f"Interface: {ctx['interface']}",f"Duracao (s): {ctx['duracao_s']}",f"Prefixo: {ctx['prefixo']}"]
    linhas += ["Origem: "+str(x) for x in ctx["origens"]]
    linhas += [f"{x['campo']}: {x['valor']}" for x in ctx["parametros"]]
    with (dest/f"{ident}.txt").open("x",encoding="utf-8") as f: f.write("\n".join(linhas)+"\n")
    with open(dest/f"{ident}.csv","x",encoding="utf-8",newline="") as f:
        w=csv.writer(f); w.writerow(["menu_numero","numero","arquivo","tipo","tamanho_bytes","tamanho","paginas","pasta_saida","operacao","data","detalhe","distribuicao","kernel","interface","duracao_s","origens","parametros","prefixo"])
        for inf in infos: w.writerow([csv_seguro(v) for v in [menu_numero,inf["numero"],inf["nome"],inf["tipo"],inf["tamanho_bytes"],inf["tamanho"],inf["paginas"],str(dest),op,rec["data"],detalhe,ctx["distribuicao"],ctx["kernel"],ctx["interface"],ctx["duracao_s"],json.dumps(ctx["origens"],ensure_ascii=False),json.dumps(ctx["parametros"],ensure_ascii=False),ctx["prefixo"]]])
        if not infos: w.writerow([menu_numero,0,"(nenhum arquivo gerado)","","", "", "",str(dest),op,rec["data"],detalhe])
    from html import escape as esc
    _arv_html="".join(f"<span class='{k}'>{esc(t)}</span>" for t,k in linhas_arvore(dest, infos))
    def h(v): return esc(str(v),quote=True)
    def link(nome,rotulo=None):
        return f'<a href="./{quote(nome,safe="")}">{h(rotulo or nome)}</a>'
    rows="".join(f"<tr><td>{i['numero']:02d}</td><td class='nome'>{link(i['nome'])}</td><td><span class='tag'>{h(i['tipo'])}</span></td><td class='r'>{h(i['tamanho'])}</td><td class='r'>{h(i['paginas'] or '—')}</td></tr>" for i in infos)
    origens="".join(f"<li>{h(x)}</li>" for x in ctx["origens"]) or "<li>Nao se aplica a esta operacao.</li>"
    parametros="".join(f"<dt>{h(x['campo'])}</dt><dd>{h(x['valor'])}</dd>" for x in ctx["parametros"])
    dados=[("Funcao",f"{menu_numero:02d} - {op}"),("Detalhe",detalhe),("Data",rec["data"]),("Destino",dest),("Prefixo",ctx["prefixo"]),("Duracao",f"{ctx['duracao_s']} s" if ctx["duracao_s"] is not None else "Nao registrada")]
    resumo="".join(f"<dt>{h(k)}</dt><dd>{h(v)}</dd>" for k,v in dados)
    ambiente="".join(f"<dt>{h(k)}</dt><dd>{h(v)}</dd>" for k,v in [("Distribuicao",ctx["distribuicao"]),("Kernel",ctx["kernel"]),("Arquitetura",ctx["arquitetura"]),("Interface",ctx["interface"])])
    formatos="".join(link(nome,ext.upper()) for ext,nome in rec["formatos"].items())
    auditoria=""
    if menu_numero in (22,23):
        for f in reais:
            if f.name.endswith("-resumo-exclusao.txt"):
                with f.open("r",encoding="utf-8",errors="replace") as arq: texto=arq.read(200000)
                auditoria="<section><h3>AUDITORIA DA EXCLUSAO</h3><pre class='audit'>"+h(texto)+"</pre><p class='note'>Registro integral: "+link(f.name)+"</p></section>"
                break
    css="""*{box-sizing:border-box}body{color-scheme:dark;margin:0;background:#0b1120;color:#e2e8f0;font-family:'Segoe UI',Arial,sans-serif;font-size:14px;line-height:1.5}
header{background:linear-gradient(110deg,#102d35,#087f5b);color:white;padding:22px clamp(12px,3vw,40px)}header h1{margin:0;font-size:28px}header p{margin:4px 0 0;color:#d1fae5}main{max-width:1500px;margin:14px auto;padding:0 clamp(10px,2vw,26px)}
.title{display:flex;align-items:center;gap:12px;flex-wrap:wrap;margin-bottom:12px}.num{background:#087f5b;color:white;border-radius:8px;padding:8px 14px;font-size:22px;font-weight:800}.title h2{margin:0;flex:1;font-size:23px;min-width:180px;overflow-wrap:anywhere}.status{border-radius:16px;background:#123d30;color:#86efac;padding:6px 12px;font-weight:700}
.cards{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:10px;margin-bottom:12px}.card{background:#131f30;border:1px solid #334155;border-top:3px solid #087f5b;border-radius:9px;padding:12px}.card:nth-child(2){border-top-color:#2563eb}.card:nth-child(3){border-top-color:#7c3aed}.card:nth-child(4){border-top-color:#b45309}.card b{display:block;font-size:23px;color:#e2e8f0;overflow-wrap:anywhere}.card span{color:#a9b9cc;font-size:12px;font-weight:bold}
section{background:#131f30;border:1px solid #334155;border-radius:9px;margin-bottom:12px;overflow:auto}section h3{margin:0;padding:9px 12px;background:#172e35;color:#6ee7b7;font-size:13px;letter-spacing:.4px;border-bottom:1px solid #334155}.pair{display:grid;grid-template-columns:minmax(0,1.4fr) minmax(0,1fr);gap:12px}dl{display:grid;grid-template-columns:minmax(90px,130px) minmax(0,1fr);margin:0}dt,dd{padding:7px 12px;margin:0;border-bottom:1px solid #293548;overflow-wrap:anywhere}dt{font-weight:bold;color:#a9b9cc}ul{margin:8px 12px;padding-left:20px;overflow-wrap:anywhere}
pre{margin:0;padding:12px;font:12px/1.65 monospace;overflow:auto;white-space:pre-wrap;overflow-wrap:anywhere}.tree span{display:block}.tree .pasta{color:#6ee7b7;font-weight:bold}.tree .relatorio{color:#a9b9cc}table{border-collapse:collapse;width:100%}th,td{padding:8px 12px;border-bottom:1px solid #293548;text-align:left;vertical-align:top}th{background:#1c293b;color:#a9b9cc;font-size:12px}td.nome{overflow-wrap:anywhere}.r{text-align:right;white-space:nowrap}.tag{background:#312e59;color:#c4b5fd;padding:2px 7px;border-radius:4px}.formats{display:flex;flex-wrap:wrap;gap:8px;padding:12px}.formats a{background:#087f5b;color:white;padding:7px 16px;border-radius:6px;text-decoration:none;font-weight:bold}a{color:#93c5fd;text-decoration:underline}.note{padding:0 12px;color:#a9b9cc}footer{text-align:center;color:#a9b9cc;font-size:12px;margin:14px 0 20px}
@media(max-width:760px){.pair{grid-template-columns:1fr}.cards{grid-template-columns:repeat(2,minmax(0,1fr))}}@media(max-width:420px){dl{grid-template-columns:1fr}dt{padding-bottom:0;border:0}dd{padding-top:2px}.title h2{font-size:18px}.card b{font-size:18px}}
@media print{body{color-scheme:light;background:white;color:#172334}header{background:white;color:#172334;border-bottom:2px solid #087f5b}header p{color:#52677c}section,.card{background:white;color:#172334;border-color:#dbe4ec;break-inside:avoid}section h3,th{background:#e8f2ef;color:#075c48}dt,.card span,.tree .relatorio,.note,footer{color:#52677c}.card b{color:#172334}.tree .pasta,a{color:#145ab5}.formats a{color:#172334;background:white;border:1px solid #ccc}.status,.tag{background:#eee;color:#172334}}"""
    html=("<!doctype html><html lang='pt-BR'><head><meta charset='utf-8'>"
      "<meta name='viewport' content='width=device-width,initial-scale=1'>"
      "<meta http-equiv='Content-Security-Policy' content=\"default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'\">"
      "<title>"+h(PROG+" | "+op)+"</title><style>"+css+"</style></head><body>"
      "<header><h1>PDF Easy Desktop</h1><p>RELATORIO DA EXECUCAO &nbsp;•&nbsp; "+h(AUTOR)+" &nbsp;•&nbsp; Licenca MIT</p></header><main>"
      "<div class='title'><span class='num'>"+f"{menu_numero:02d}"+"</span><h2>"+h(op)+"</h2><span class='status'>Concluida</span></div>"
      "<div class='cards'><div class='card'><span>ARQUIVOS GERADOS</span><b>"+str(len(infos))+"</b></div><div class='card'><span>PDFs</span><b>"+str(total_pdfs)+"</b></div><div class='card'><span>TAMANHO TOTAL</span><b>"+h(_tam)+"</b></div><div class='card'><span>PAGINAS IDENTIFICADAS</span><b>"+str(sum(int(i["paginas"]) for i in infos if str(i["paginas"]).isdigit()))+"</b></div></div>"
      "<div class='pair'><section><h3>RESUMO</h3><dl>"+resumo+"</dl></section><section><h3>AMBIENTE DA EXECUCAO</h3><dl>"+ambiente+"</dl></section></div>"
      "<section><h3>ORIGEM E PARAMETROS</h3><ul>"+origens+"</ul>"+("<dl>"+parametros+"</dl>" if parametros else "")+"</section>"
      "<section><h3>ONDE FICARAM OS ARQUIVOS</h3><pre class='tree'>"+_arv_html+"</pre></section>"
      "<section><h3>ARQUIVOS GERADOS</h3><table><thead><tr><th>Nº</th><th>Arquivo (clique para abrir)</th><th>Tipo</th><th class='r'>Tamanho</th><th class='r'>Paginas</th></tr></thead><tbody>"+rows+"</tbody></table></section>"
      +auditoria+"<section><h3>FORMATOS DO RELATORIO</h3><div class='formats'>"+formatos+"</div></section>"
      "<footer>Identificador: "+h(ident)+" &nbsp;•&nbsp; Relatorio local, sem recursos externos.</footer></main></body></html>")
    with (dest/f"{ident}.html").open("x",encoding="utf-8") as f: f.write(html)
    with (dest/f"{ident}.json").open("x",encoding="utf-8") as f: json.dump(rec,f,ensure_ascii=False,indent=2)
    LAST_EXEC.update({"dest":str(dest), "arquivos":[str(x) for x in reais], "relatorios":[str(dest/f"{ident}.{e}") for e in ["json","csv","html","txt"]], "op":op, "detalhe":detalhe, "menu":menu_numero, "data":rec["data"]})
    registrar_relatorio(dest/f"{ident}.json")
    CURRENT["completed_dest"]=dest
    return ident
HISTORICO_INDEX=BASE/"historico-relatorios.json"
def indice_relatorios():
    try:
        if HISTORICO_INDEX.is_symlink() or BASE.is_symlink(): return []
        dados=json.loads(HISTORICO_INDEX.read_text(encoding="utf-8"))
        return [Path(x) for x in dados if isinstance(x,str) and Path(x).is_absolute()] if isinstance(dados,list) else []
    except (OSError,ValueError): return []
def registrar_relatorio(p):
    try:
        paths={str(x) for x in indice_relatorios() if x.is_file()}
        paths.add(str(Path(p).absolute()))
        BASE.mkdir(parents=True,exist_ok=True,mode=0o700)
        if BASE.is_symlink() or BASE.stat().st_uid!=os.getuid() or HISTORICO_INDEX.is_symlink(): return
        if BASE.stat().st_mode & 0o022: BASE.chmod(BASE.stat().st_mode & 0o777 & ~0o022)
        import tempfile
        with tempfile.NamedTemporaryFile(mode="w",encoding="utf-8",dir=BASE,delete=False) as f:
            tmp=Path(f.name); json.dump(sorted(paths),f,ensure_ascii=False)
        try: os.replace(tmp,HISTORICO_INDEX)
        finally:
            if tmp.exists(): tmp.unlink()
    except OSError: pass
def listar_relatorios():
    achados=indice_relatorios()
    bases=[find_desktop(), HOME]
    if CURRENT.get("custom_dir"): bases.append(Path(CURRENT["custom_dir"]))
    for base in bases:
        try: achados.extend(base.glob("LOG-MENU*/**/*-report-*.json"))
        except OSError: pass
    vistos={}
    for f in achados:
        try:
            if not f.is_file() or f.is_symlink() or "-report-" not in f.name or not any(re.fullmatch(r"LOG-MENU[0-9]+",x) for x in f.parts): continue
            key=str(f.resolve())
            vistos[key]=(f.stat().st_mtime, f)
        except OSError: pass
    return [f for _,f in sorted(vistos.values(),key=lambda item:(item[0],str(item[1])),reverse=True)]
def ler_execucao(p):
    p=Path(p)
    if p.is_symlink() or not p.is_file() or not any(re.fullmatch(r"LOG-MENU[0-9]+",x) for x in p.parts): raise ValueError("Caminho de relatorio invalido")
    m=json.loads(p.read_text(encoding="utf-8"))
    if not isinstance(m,dict): raise ValueError("Relatorio invalido")
    dest=p.parent
    arquivos=[]
    for x in m.get("arquivos_gerados",[]) or []:
        if isinstance(x,str):
            q=dest/Path(x).name
            if q.is_file() and not q.is_symlink(): arquivos.append(str(q))
    return {"dest":str(dest),"arquivos":arquivos,"relatorios":[str(p.with_suffix("."+e)) for e in ("json","html","csv","txt")],"op":str(m.get("operacao","")),"detalhe":str(m.get("detalhe","")),"menu":int(m.get("menu_numero") or 0),"data":str(m.get("data",""))}
def paginas(src):
    if tem("pdfinfo"):
        try: r=run(["pdfinfo",str(src)])
        except (OSError,subprocess.SubprocessError): r=None
        for l in r.stdout.splitlines() if r is not None else []:
            if l.lower().startswith("pages"):
                try: return int(l.split(":")[1].strip())
                except Exception: pass
    try:
        import fitz; d=fitz.open(str(src)); n=d.page_count; d.close(); return n
    except Exception: return 0
def visualizar_cli(src,inicio,fim,menu):
    fitz=garantir_fitz()
    src=Path(src)
    with fitz.open(str(src)) as doc:
        if doc.needs_pass: raise RuntimeError("PDF protegido: desbloqueie o arquivo antes de visualizar.")
        if not (1<=inicio<=fim<=doc.page_count):
            raise ValueError(f"Intervalo invalido. O PDF tem {doc.page_count} pagina(s).")
        d=pasta_menu(menu)
        out=d/nome_pdf(src.stem,"",indice=inicio,ext="pdf")
        # Preserve the original PDF content, vectors, text and page dimensions.
        with fitz.open() as recorte:
            recorte.insert_pdf(doc,from_page=inicio-1,to_page=fim-1)
            recorte.save(str(out))
        verificar_saida(out)
        return d,[out]

def separar_cli(src, inicio, fim, menu):
    import fitz
    fitz=garantir_fitz(); outs=[]
    doc=fitz.open(str(src))
    if not 1<=inicio<=fim<=doc.page_count: doc.close(); raise ValueError("Intervalo invalido.")
    d=pasta_menu(menu)
    for n in range(inicio, fim+1):
        nd=fitz.open(); nd.insert_pdf(doc, from_page=n-1, to_page=n-1)
        out=d/nome_pdf(src.stem, "", indice=n)
        nd.save(str(out)); nd.close(); verificar_saida(out); outs.append(out)
    doc.close(); return d, outs

def separar_para_pasta(src, inicio, fim, d):
    import fitz; fitz=garantir_fitz(); outs=[]
    doc=fitz.open(str(src))
    for n in range(inicio, fim+1):
        nd=fitz.open(); nd.insert_pdf(doc, from_page=n-1, to_page=n-1)
        out=d/nome_pdf(src.stem, "", indice=n)
        nd.save(str(out)); nd.close(); verificar_saida(out); outs.append(out)
    doc.close(); return d, outs

def juntar_cli(a, b, menu):
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu)
    d1=fitz.open(str(a)); d2=fitz.open(str(b)); res=fitz.open(); res.insert_pdf(d1); res.insert_pdf(d2)
    out=d/nome_pdf(a.stem, "", indice=1)
    res.save(str(out)); res.close(); d1.close(); d2.close(); verificar_saida(out); return d,[out]

def deletar_cli(src, pages, menu):
    import fitz; fitz=garantir_fitz()
    doc=fitz.open(str(src))
    if not pages or any(p<1 or p>doc.page_count for p in pages) or len(set(pages))>=doc.page_count: doc.close(); raise ValueError("Paginas invalidas ou exclusao de todas as paginas.")
    d=pasta_menu(menu); doc.delete_pages([p-1 for p in sorted(set(pages))])
    out=d/nome_pdf(src.stem, "pagina-deletada", indice=1)
    doc.save(str(out)); doc.close(); verificar_saida(out); return d,[out]

def senha_cli(src, senha, menu):
    if not senha: raise ValueError("Informe uma senha nao vazia.")
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu)
    doc=fitz.open(str(src)); out=d/nome_pdf(src.stem, "com-senha", indice=1)
    doc.save(str(out), encryption=fitz.PDF_ENCRYPT_AES_256, user_pw=senha, owner_pw=senha); doc.close(); verificar_saida(out); return d,[out]

def texto_cli(src, pg, menu):
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu)
    doc=fitz.open(str(src)); conteudo=doc[pg-1].get_text() if 1 <= pg <= doc.page_count else ""; doc.close()
    txt=d/nome_pdf(src.stem, f"texto-p{pg}", indice=1, ext="txt"); txt.write_text(conteudo, encoding="utf-8")
    pdfout=d/nome_pdf(src.stem, f"texto-p{pg}", indice=1, ext="pdf")
    nd=fitz.open(); page=nd.new_page(); page.insert_text((72,72), conteudo[:4000] or "(pagina sem texto)", fontsize=11); nd.save(str(pdfout)); nd.close(); verificar_saida(pdfout)
    return d,[x for x in [txt, pdfout] if Path(x).exists()]

def imagens_cli(src, menu):
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu); outs=[]
    doc=fitz.open(str(src)); from PIL import Image; import io
    idx=0
    for i,page in enumerate(doc):
        for j,img in enumerate(page.get_images(full=True)):
            idx+=1; data=doc.extract_image(img[0])["image"]; im=Image.open(io.BytesIO(data)).convert("RGB")
            png=d/nome_pdf(src.stem, "", indice=idx, ext="png"); im.save(str(png))
            pdfp=d/nome_pdf(src.stem, "", indice=idx, ext="pdf"); im.save(str(pdfp),"PDF"); verificar_saida(pdfp); outs += [pdfp, png]
    doc.close()
    if not outs: raise RuntimeError(f"Nenhuma imagem encontrada em {src.name} - nenhum PDF gerado.")
    return d, sorted(set(outs), key=lambda x: Path(x).name)

def contraste_cli(src, inicio, fim, menu):
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu); outs=[]
    from PIL import Image, ImageEnhance; import io
    doc=fitz.open(str(src))
    for n in range(inicio, fim+1):
        if not (1 <= n <= doc.page_count): continue
        pix=doc[n-1].get_pixmap(dpi=150); im=Image.open(io.BytesIO(pix.tobytes("png"))).convert("RGB")
        im=ImageEnhance.Contrast(im).enhance(1.5); out=d/nome_pdf(src.stem, f"contraste-p{n}", indice=n)
        im.save(str(out),"PDF"); verificar_saida(out); outs.append(out)
    doc.close()
    if not outs: raise RuntimeError("Nenhuma pagina no intervalo - nenhum PDF gerado.")
    return d, outs

def trocar_texto_cli(src, pg, velho, novo, menu):
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu)
    doc=fitz.open(str(src)); page=doc[pg-1]; rects=page.search_for(velho)
    if not rects: doc.close(); return None, []
    for r in rects: page.add_redact_annot(r, fill=(1,1,1)); page.apply_redactions(); page.insert_text((r.x0, r.y1-2), novo, fontsize=11)
    out=d/nome_pdf(src.stem, "texto-trocado", indice=1); doc.save(str(out)); doc.close(); verificar_saida(out); return d,[out]

def adicionar_cli(principal, segundo, pg_seg, alvo, onde, menu):
    import fitz; fitz=garantir_fitz(); d=pasta_menu(menu)
    d1=fitz.open(str(principal)); d2=fitz.open(str(segundo)); res=fitz.open()
    for i in range(d1.page_count):
        if onde=="ANTES" and i+1==alvo: res.insert_pdf(d2, from_page=pg_seg-1, to_page=pg_seg-1)
        res.insert_pdf(d1, from_page=i, to_page=i)
        if onde=="APOS" and i+1==alvo: res.insert_pdf(d2, from_page=pg_seg-1, to_page=pg_seg-1)
    out=d/nome_pdf(principal.stem, "pagina-adicionada", indice=1); res.save(str(out)); res.close(); d1.close(); d2.close(); verificar_saida(out); return d,[out]

def lo_bin():
    for c in ("libreoffice","soffice"):
        p=shutil.which(c)
        if p: return p
    for p in ("/usr/bin/soffice","/opt/libreoffice/program/soffice","/snap/bin/libreoffice","/Applications/LibreOffice.app/Contents/MacOS/soffice"):
        if os.path.exists(p): return p
    return None
def lo_run(lo, entrada, saida, alvo, infiltro=None):
    import tempfile
    perfil=tempfile.mkdtemp(prefix="pdfeasy-lo-")
    cmd=[lo, f"-env:UserInstallation=file://{perfil}", "--headless", "--norestore"]
    if infiltro: cmd.append(f"--infilter={infiltro}")
    cmd+=["--convert-to", alvo, "--outdir", str(saida), str(entrada)]
    try: return subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    except Exception: return None
    finally: shutil.rmtree(perfil, ignore_errors=True)
def doc_valido(p):
    p=Path(p)
    try:
        with p.open("rb") as f: return f.read(8)==bytes.fromhex("d0cf11e0a1b11ae1")
    except Exception: return False
def converter_doc_cli(src, menu):
    d=pasta_menu(menu); src=Path(src); lo=lo_bin()
    if not lo: raise RuntimeError("LibreOffice nao encontrado. Rode o instalador de novo (ele instala o LibreOffice).")
    import tempfile
    tmp=Path(tempfile.mkdtemp(prefix="pdfeasy-doc-")); produzido=None; metodo=""; WORD="doc:MS Word 97"
    try:
        try:
            from pdf2docx import Converter
            dx=tmp/(src.stem+".docx"); cv=Converter(str(src)); cv.convert(str(dx)); cv.close()
            (tmp/"a").mkdir(); lo_run(lo, dx, tmp/"a", WORD)
            if doc_valido(tmp/"a"/(src.stem+".doc")): produzido=tmp/"a"/(src.stem+".doc"); metodo="pdf2docx + LibreOffice"
        except Exception: pass
        if produzido is None:
            (tmp/"b").mkdir(); lo_run(lo, src, tmp/"b", WORD, "writer_pdf_import")
            if doc_valido(tmp/"b"/(src.stem+".doc")): produzido=tmp/"b"/(src.stem+".doc"); metodo="LibreOffice (importador de PDF)"
        if produzido is None:
            import html as _h
            fitz=garantir_fitz(); docp=fitz.open(str(src)); partes=[]
            for i,pg in enumerate(docp,1): partes.append(f"<h3>Pagina {i}</h3><p>"+_h.escape(pg.get_text()).replace("\n","<br>")+"</p>")
            docp.close()
            hp=tmp/(src.stem+".html"); hp.write_text("<html><head><meta charset='utf-8'></head><body>"+"".join(partes)+"</body></html>", encoding="utf-8")
            (tmp/"c").mkdir(); lo_run(lo, hp, tmp/"c", WORD, "HTML (StarWriter)")
            if doc_valido(tmp/"c"/(src.stem+".doc")): produzido=tmp/"c"/(src.stem+".doc"); metodo="texto do PDF + LibreOffice"
        if produzido is None: raise RuntimeError("Nao foi possivel converter o PDF em .DOC. Rode o instalador de novo para instalar as ferramentas.")
        out=d/nome_pdf(src.stem, "", indice=1, ext="doc"); shutil.move(str(produzido), str(out))
    finally: shutil.rmtree(tmp, ignore_errors=True)
    verificar_saida(out); CURRENT["metodo_doc"]=metodo
    original=d/(out.stem+"-original.pdf"); shutil.copy2(src, original); verificar_saida(original)
    return d, [out, original]

def tool_status():
    import importlib.util as iu
    return [("poppler",tem("pdfseparate")),("qpdf",tem("qpdf")),("Ghostscript",tem("gs")),("LibreOffice",lo_bin() is not None),("PyMuPDF",iu.find_spec("fitz") is not None)]
def round_rect(cv, x, y, w, h, r, **kw):
    pts=[x+r,y, x+w-r,y, x+w,y+r, x+w,y+h-r, x+w-r,y+h, x+r,y+h, x,y+h-r, x,y+r]
    return cv.create_polygon(pts, smooth=True, **kw)
class App:
    def __init__(self, root):
        self.root=root; escolher_fontes(root); root.title(f"{PROG} - {AUTOR} - Licenca MIT")
        try: sw=root.winfo_screenwidth(); sh=root.winfo_screenheight()
        except Exception: sw, sh = 1280, 720
        self.sw, self.sh = sw, sh
        root.geometry(f"{sw}x{max(1,sh-48)}+0+0"); root.minsize(min(900,sw), min(560,max(1,sh-48)))
        self.mode=tk.StringVar(value="DarkMode")
        self.header_frame=tk.Frame(root, bg="#ffffff"); self.header_frame.pack(fill="x", padx=0, pady=0)
        _hcenter=tk.Frame(self.header_frame, bg="#ffffff"); _hcenter.pack(anchor="center", pady=(2,0))
        self.header_icon=tk.Label(_hcenter, text="▶", bg="#01875a", fg="white", font=(BRAND, 18, "bold"), width=2, padx=8, pady=3); self.header_icon.pack(side="left")
        self.header_title=tk.Label(_hcenter, text="PDF Easy Desktop", bg="#ffffff", fg="#01875a", font=(BRAND, 20, "bold")); self.header_title.pack(side="left", padx=(10,6))
        self.header_sub=tk.Label(self.header_frame, text=f"{AUTOR}  •  Licenca MIT  •  24 funcoes", bg="#ffffff", fg="#5f6368", font=(UI, 10, "bold")); self.header_sub.pack(anchor="center", pady=(1,1))
        if sh>800:
            _badges=tk.Frame(self.header_frame, bg="#ffffff"); _badges.pack(fill="x", pady=(0,2))
            _badges_in=tk.Frame(_badges, bg="#ffffff"); _badges_in.pack(anchor="center")
            for _txt,_bg,_fg in [("24 FUNCOES","#D3F0E4","#016a46"),("100% OFFLINE","#E8F0FE","#174ea6"),("PDF  •  DOC  •  TXT  •  HTML  •  CSV","#F1F3F4","#3c4043")]:
                tk.Label(_badges_in, text=_txt, bg=_bg, fg=_fg, font=(UI, 8, "bold"), padx=8, pady=2).pack(side="left", padx=(0,6))
        _info=tk.Frame(self.header_frame, bg="#f1f8f5"); _info.pack(fill="x", pady=(2,0))
        _info_in=tk.Frame(_info, bg="#f1f8f5"); _info_in.pack(anchor="center", pady=2)
        tk.Label(_info_in, text="FERRAMENTAS", bg="#f1f8f5", fg="#5f6368", font=(UI,8,"bold")).pack(side="left", padx=(0,6))
        for _nome,_ok in tool_status():
            tk.Label(_info_in, text=f"{'✔' if _ok else '✘'} {_nome}", bg="#E6F4EA" if _ok else "#FCE8E6", fg="#137333" if _ok else "#c5221f", font=(UI,8,"bold"), padx=6, pady=1).pack(side="left", padx=2)
        self.header_clock=tk.Label(_info_in, text="", bg="#f1f8f5", fg="#01875a", font=(UI,8,"bold")); self.header_clock.pack(side="left",padx=(10,0))
        def _tick():
            try:
                self.header_clock.configure(text=datetime.now().strftime("🕒 %d/%m/%Y  %H:%M:%S")); self.root.after(1000, _tick)
            except Exception: pass
        _tick()
        self.header_strip=tk.Frame(root, bg="#01875a", height=2); self.header_strip.pack(fill="x", padx=0, pady=0)
        top=tk.Frame(root, bg="#0f1115"); top.pack(fill="x", padx=4, pady=1); self.top_frame=top; self.top_labels=[]
        lbl_tema=tk.Label(top, text="Tema:", font=(UI,10,"bold"), bg="#0f1115", fg="#e6e6e6"); lbl_tema.pack(side="left"); self.top_labels.append(lbl_tema)
        self.mode_radios=[]
        for m in ["DarkMode","Monocromático","CleanMode","ColorMode"]:
            _rb=tk.Radiobutton(top, text=m, variable=self.mode, value=m, command=self.apply_mode, font=(UI,10), bg="#0f1115", fg="#e6e6e6", selectcolor="#01875a", activebackground="#0f1115"); _rb.pack(side="left", padx=3); self.mode_radios.append(_rb)
        lbl_dica=tk.Label(top, text="   Duplo clique em uma funcao tambem executa.", font=(UI,9,"italic"), bg="#0f1115", fg="#9aa0a6"); lbl_dica.pack(side="left",fill="x",expand=True); lbl_dica.bind("<Configure>", lambda e: lbl_dica.configure(wraplength=max(20,e.width-4)) if int(lbl_dica.cget("wraplength"))!=max(20,e.width-4) else None); self.top_labels.append(lbl_dica)
        self.main=tk.PanedWindow(root, orient="horizontal", bg="#0f1115", sashwidth=2); self.main.pack(fill="both", expand=True, padx=4, pady=2)
        self._left_canvas, left, self._left_outer=self._rounded_pane(self.main, "#ffffff", radius=4, outer_bg="#0f1115", minsize=int(sw*0.38))
        self.left_title=tk.Label(left, text="  MENU PRINCIPAL  —  24 FUNCOES", bg="#01875a", fg="white", font=(UI,10,"bold"), anchor="w", padx=6, pady=4); self.left_title.pack(fill="x")
        self._row_font=-12 if sh<=800 else -14
        self.bar_relatorio=tk.Frame(left, bg="#ffffff"); self.bar_relatorio.pack(side="bottom", fill="x", padx=4, pady=(2,4))
        tk.Frame(self.bar_relatorio, bg="#d9dee3", height=1).pack(fill="x", pady=(0,2))
        self.exec_label=tk.Label(self.bar_relatorio, text="Nenhuma execucao selecionada", font=(UI,9,"bold"), bg="#ffffff", fg="#1e293b", anchor="center")
        self.exec_label.pack(fill="x"); self.exec_label.bind("<Configure>",lambda e: self.exec_label.configure(wraplength=max(20,e.width-4)) if int(self.exec_label.cget("wraplength"))!=max(20,e.width-4) else None)
        _btnrow=tk.Frame(self.bar_relatorio, bg="#ffffff"); _btnrow.pack(fill="x", pady=(2,0))
        self.report_buttons={}
        for ext in ["json","html","csv","txt"]:
            _b=tk.Button(_btnrow, text=f"Abrir {ext.upper()}", command=lambda e=ext: self.abrir_relatorio(e), font=(UI,9,"bold"), bg="#01875a", fg="white", relief="flat", padx=6, pady=2, activebackground="#016a46", activeforeground="white", cursor="hand2")
            _b.pack(side="left", fill="x", expand=True, padx=2); self.report_buttons[ext]=_b; _b.configure(state="disabled")
            _b.bind("<Enter>", lambda e,x=ext: self._report_hover(x,True)); _b.bind("<Leave>", lambda e,x=ext: self._report_hover(x,False))
        self.menu_frame=tk.Frame(left, bg="#ffffff"); self.menu_frame.pack(side="top", fill="both", expand=True)
        self.menu_frame.columnconfigure(0, weight=1)
        self.menus=[(1,"Separar todas as paginas"),(2,"Separar intervalo de paginas"),(3,"Extrair uma pagina"),(4,"Extrair paginas pares"),(5,"Extrair paginas impares"),(6,"Extrair texto e criar PDF"),(7,"Extrair imagens e criar PDF"),(8,"Ajustar contraste (uma pagina)"),(9,"Ajustar contraste (intervalo)"),(10,"Mudar texto (uma pagina)"),(11,"Adicionar pagina ANTES de outra"),(12,"Adicionar pagina APOS outra"),(13,"Deletar uma pagina"),(14,"Deletar intervalo de paginas"),(15,"Visualizar uma pagina"),(16,"Visualizar intervalo de paginas"),(17,"Juntar 2 PDFs em 1"),(18,"Ler relatorios (abrir formatos)"),(19,"Converter PDF em .DOC"),(20,"Criar PDF com senha"),(21,"Abrir DOCUMENTACAO do programa"),(22,"Deletar relatorio"),(23,"Deletar todos os relatorios"),(24,"SAIR")]
        self.menu_rows=[]; self.selecionado=1
        for n,tt in self.menus:
            self.menu_frame.rowconfigure(n-1, weight=1, uniform="menu")
            row=tk.Frame(self.menu_frame, bg="#ffffff"); row.grid(row=n-1, column=0, sticky="nsew")
            num=tk.Label(row, text=f"{n:02d}", bg="#01875a", fg="white", font=(UI,self._row_font,"bold"), width=3, padx=0, pady=0, borderwidth=0, highlightthickness=0); num.pack(side="left", fill="y")
            txt=tk.Label(row, text=tt, bg="#ffffff", fg="#1e293b", font=(UI,self._row_font,"bold"), anchor="w", padx=0, pady=0, borderwidth=0, highlightthickness=0); txt.pack(side="left", fill="both", expand=True, padx=(5,2), pady=0)
            row.bind("<Button-1>", lambda e,n=n: self.selecionar_menu(n)); num.bind("<Button-1>", lambda e,n=n: self.selecionar_menu(n)); txt.bind("<Button-1>", lambda e,n=n: self.selecionar_menu(n))
            row.bind("<Double-Button-1>", lambda e,n=n: (self.selecionar_menu(n), self.run())); num.bind("<Double-Button-1>", lambda e,n=n: (self.selecionar_menu(n), self.run())); txt.bind("<Double-Button-1>", lambda e,n=n: (self.selecionar_menu(n), self.run()))
            for _w in (row,num,txt):
                _w.bind("<Enter>", lambda e,n=n: self._hover_menu(n,True)); _w.bind("<Leave>", lambda e,n=n: self._hover_menu(n,False))
            self.menu_rows.append((n,row,num,txt))
        def _ajustar_fonte(_e=None):
            try:
                from tkinter import font as tkfont
                h=self.menu_frame.winfo_height()//len(self.menus)
                w=self.menu_frame.winfo_width()
                if h<2 or w<10: return
                for px in range(min(17,h), 4, -1):
                    ft=tkfont.Font(root=self.root, font=(UI,-px,"bold"))
                    if ft.metrics("linespace")<=h and max(ft.measure(t) for _,t in self.menus)+3*ft.measure("0")+14<=w:
                        break
                f=-px
                if f!=self._row_font:
                    self._row_font=f; self.atualizar_menus()
            except Exception: pass
        self.menu_frame.bind("<Configure>", _ajustar_fonte)
        self.root.bind("<Up>", lambda e: self._mover_selecao(-1))
        self.root.bind("<Down>", lambda e: self._mover_selecao(1))
        self.menu_frame.bind("<Up>", lambda e: self._mover_selecao(-1))
        self.menu_frame.bind("<Down>", lambda e: self._mover_selecao(1))
        self.lb=None
        self._right_canvas, right, self._right_outer=self._rounded_pane(self.main, "#ffffff", radius=4, outer_bg="#0f1115", minsize=int(sw*0.30))
        self.right_title=tk.Label(right, text="  SAIDA  /  RELATORIO DA EXECUCAO", bg="#1a1d24", fg="white", font=(UI,10,"bold"), anchor="w", padx=6, pady=4)
        self.right_title.pack(fill="x")
        self.history_paths=[]; self.history_selected=None
        self.history_box=tk.Frame(right,bg="#ffffff",highlightthickness=1,highlightbackground="#d9dee3")
        self.history_box.pack(fill="x",padx=4,pady=(2,0))
        tk.Label(self.history_box,text="HISTORICO DE EXECUCOES  •  Clique para abrir  •  ↑ ↓",bg="#ffffff",fg="#01875a",font=(UI,9,"bold"),anchor="w").pack(fill="x",padx=4)
        self.history_list=self._listbox(self.history_box,9,3)
        self.history_list.configure(exportselection=False,cursor="hand2")
        self.history_list.bind("<<ListboxSelect>>",self._history_event)
        self.history_list.bind("<Button-1>",self._history_click)
        self.history_list.bind("<Up>",lambda e:self._history_move(-1))
        self.history_list.bind("<Down>",lambda e:self._history_move(1))
        self.history_list.bind("<Return>",self._history_open)
        tk.Label(right, text="  RESUMO", bg="#ffffff", fg="#607d8b", font=(UI,8,"bold"), anchor="w", padx=6, pady=2).pack(fill="x")
        self.cards_frame=tk.Frame(right, bg="#ffffff"); self.cards_frame.pack(fill="x", padx=4, pady=(0,2))
        for _c in range(3): self.cards_frame.columnconfigure(_c, weight=1, uniform="card")
        self.card_labels={}; self._card_frames={}
        for _i,(titulo, chave) in enumerate([("FUNCAO SELECIONADA","funcao"),("ARQUIVOS GERADOS","arquivos"),("STATUS","status")]):
            _cf_canvas, cf=self._rounded_panel(self.cards_frame, "#f4f6f8", radius=4, outer_bg="#ffffff"); _cf_canvas.grid(row=0, column=_i, sticky="nsew", padx=2, pady=0)
            tk.Label(cf, text=titulo, bg="#f4f6f8", fg="#607d8b", font=(UI,8,"bold")).pack(anchor="w", padx=6, pady=(4,0))
            vl=tk.Label(cf, text="—", bg="#f4f6f8", fg="#1e293b", font=(UI,9,"bold"), anchor="w", wraplength=260, justify="left"); vl.pack(fill="x", padx=6, pady=(0,2)); vl.bind("<Configure>", lambda e,l=vl: l.configure(wraplength=max(1,e.width-4)) if abs(int(l.cget("wraplength"))-max(1,e.width-4))>2 else None)
            self.card_labels[chave]=vl; self._card_frames[chave]=cf
        self.card_labels["funcao"].configure(text="01 — Separar todas as paginas"); self.card_labels["status"].configure(text="●  Pronto")
        tk.Label(right, text="  SAIDA DA EXECUCAO", bg="#ffffff", fg="#607d8b", font=(UI,8,"bold"), anchor="w", padx=6, pady=2).pack(fill="x")
        self.log=scrolledtext.ScrolledText(right, font=(MONO,9), wrap="word", highlightthickness=0, borderwidth=0, spacing1=3, spacing3=3, padx=12, pady=10); self.log.pack(fill="both", expand=True, padx=4, pady=2)
        try:
            self.log.tag_config("titulo", foreground="#01875a", font=(MONO,9,"bold"))
            self.log.tag_config("rotulo", foreground="#607D8B", font=(MONO,9,"bold"))
            self.log.tag_config("valor", foreground="#1e293b", font=(MONO,9))
            self.log.tag_config("arquivo", foreground="#1e293b", font=(MONO,9))
            self.log.tag_config("destaque", foreground="#2E9E4F", font=(MONO,9,"bold"))
            self.log.tag_config("separador", foreground="#C9C9C9", font=(MONO,9))
        except Exception: pass
        # Rodape nativo: altura natural, colunas proporcionais e quebra automatica.
        self.footer_strip=tk.Frame(root,bg="#01875a",height=2)
        self.footer_frame=tk.Frame(root,bg="#101827",borderwidth=0)
        self._footer_canvas=self.footer_frame
        self.footer_cv=self.footer_frame
        self.footer_fields=[]
        self.footer_cards=[]
        _ff=self.footer_frame
        for col,weight in ((0,3),(2,5),(4,3)):
            _ff.columnconfigure(col,weight=weight,uniform="footer")
        def _col(c,bg,accent,title):
            f=tk.Frame(_ff,bg=bg)
            f.grid(row=0,column=c,sticky="nsew",padx=3,pady=3)
            tk.Label(f,text=title,bg=bg,fg=accent,font=(UI,8,"bold"),anchor="w").pack(fill="x",padx=8,pady=(3,0))
            self.footer_cards.append((f,bg,accent))
            return f
        def _lin(f,t,cor,fonte):
            l=tk.Label(f,text=t,bg=f.cget("bg"),fg=cor,font=fonte,anchor="w",justify="left",wraplength=180,padx=0,pady=0)
            l.pack(fill="x",padx=8,pady=0)
            def _fit(e=None):
                w=max(20,f.winfo_width()-16)
                if int(l.cget("wraplength"))!=w: l.configure(wraplength=w)
            f.bind("<Configure>",_fit,add="+")
            self.footer_fields.append(l)
            return l
        f1=_col(0,"#172c28","#6ee7b7","●  STATUS DA SESSAO")
        f2=_col(2,"#17283c","#93c5fd","▸  ULTIMA EXECUCAO")
        f3=_col(4,"#29243c","#fde68a","◆  PDF EASY DESKTOP")
        self.footer_status=_lin(f1,"Pronto. Escolha um PDF e um menu.","#ffffff",(UI,9,"bold"))
        self.footer_sessao=_lin(f1,"Execucoes nesta sessao: 0","#cbd5e1",(UI,8))
        self.footer_op=_lin(f2,"Funcao: —","#ffffff",(UI,9,"bold"))
        self.footer_stats=_lin(f2,"Arquivos: 0  •  PDFs: 0  •  JSON + HTML + CSV + TXT","#cbd5e1",(UI,8))
        _ts=tool_status()
        _lin(f3,f"Ferramentas: {sum(1 for _n,_o in _ts if _o)}/{len(_ts)}  •  PDF → DOC: {'pronto' if lo_bin() else 'falta LibreOffice'}","#ffffff",(UI,8))
        _lin(f3,"Everaldo Costa Silva  •  Licenca MIT","#cbd5e1",(UI,8))
        self.main.pack_forget()
        self.footer_frame.pack(side="bottom",fill="x",padx=4,pady=(0,3))
        self.footer_strip.pack(side="bottom",fill="x",padx=4)
        self.main.pack(fill="both",expand=True,padx=4,pady=2)
        root.after(120,lambda: self.main.sash_place(0,int(self.root.winfo_width()*0.38),0))
        self.last_dest=None; self.last_files=[]; self.last_reports=[]
        self._color_restore={}
        self._file_tags=[]
        self._file_links={}
        self.log.bind("<Button-1>",self._click_saida)
        self.log.bind("<Motion>",self._hover_saida)
        self.log.bind("<Leave>",lambda e:self.log.configure(cursor="xterm"))
        self.apply_mode()
        self.refresh_history()
    def apply_mode(self):
        m=self.mode.get()
        self._restore_color_widgets()
        if m=="ColorMode": bg,fg,head,panel,acc="#e0e7ff","#172554","#4338ca","#fff7ed","#7c3aed"
        elif m=="Monocromático": bg,fg,head,panel,acc="#ffffff","#000000","#000000","#f0f0f0","#000000"
        elif m=="CleanMode": bg,fg,head,panel,acc="#f8fafc","#1e293b","#01875a","#ffffff","#01875a"
        else: bg,fg,head,panel,acc="#0f1115","#e6e6e6","#01875a","#1a1d24","#01875a"
        self.theme={"bg":bg,"fg":fg,"head":head,"panel":panel,"acc":acc}
        self.root.configure(bg=bg)
        try:
            pass
            try:
                self.header_frame.configure(bg="#ffffff"); self.header_title.configure(bg="#ffffff", fg="#01875a" if m!="Monocromático" else "#000000"); self.header_sub.configure(bg="#ffffff", fg="#5f6368" if m!="Monocromático" else "#000000")
            except Exception: pass
        except Exception: pass
        try:
            try: self.menu_frame.configure(bg=panel)
            except Exception: pass
            try: self.menu_canvas.configure(bg=panel)
            except Exception: pass
            try:
                for _c in getattr(self, "_rounded_canvases", []): _c.configure(bg=panel)
            except Exception: pass
            try: self.menu_frame.configure(bg=panel)
            except Exception: pass
            self.atualizar_menus()
            self.history_list.configure(bg=panel,fg=fg,selectbackground=acc,selectforeground="white")
            self.log.configure(bg=panel, fg=fg, insertbackground=fg)
            try:
                if m=="ColorMode":
                    for tag,cor in {"titulo":"#4338ca","rotulo":"#7c3aed","valor":"#172554","arquivo":"#1d4ed8","destaque":"#047857","separador":"#c4b5fd"}.items(): self.log.tag_config(tag,foreground=cor)
                elif m=="Monocromático":
                    self.log.tag_config("titulo", foreground="#000000"); self.log.tag_config("rotulo", foreground="#000000"); self.log.tag_config("valor", foreground="#000000"); self.log.tag_config("arquivo", foreground="#000000"); self.log.tag_config("destaque", foreground="#000000"); self.log.tag_config("separador", foreground="#000000")
                elif m=="CleanMode":
                    self.log.tag_config("titulo", foreground="#01875a"); self.log.tag_config("rotulo", foreground="#607D8B"); self.log.tag_config("valor", foreground="#1e293b"); self.log.tag_config("arquivo", foreground="#1e293b"); self.log.tag_config("destaque", foreground="#2E9E4F"); self.log.tag_config("separador", foreground="#C9C9C9")
                else:
                    self.log.tag_config("titulo", foreground="#34d399"); self.log.tag_config("rotulo", foreground="#9aa0a6"); self.log.tag_config("valor", foreground="#e6e6e6"); self.log.tag_config("arquivo", foreground="#e6e6e6"); self.log.tag_config("destaque", foreground="#4ade80"); self.log.tag_config("separador", foreground="#555555")
            except Exception: pass
            self.left_title.configure(bg=head, fg="white")
            self.right_title.configure(bg=head, fg="white")
            self.top_frame.configure(bg=bg)
            pass
            for _rb in getattr(self, "mode_radios", []):
                try: _rb.configure(bg=bg, fg=fg, selectcolor=acc, activebackground=bg, activeforeground=fg)
                except Exception: pass
            for _lbl in getattr(self, "top_labels", []):
                try: _lbl.configure(bg=bg, fg=fg)
                except Exception: pass
        except Exception: pass
        if m in ("CleanMode","Monocromático"):
            for f,_,_ in self.footer_cards:
                c_bg="#ffffff" if m=="Monocromático" else "#edf3f8"
                self._color_widget(f,bg=c_bg)
                for w in f.winfo_children():
                    if isinstance(w,tk.Label): self._color_widget(w,bg=c_bg,fg="#111827")
            self._color_widget(self.footer_frame,bg="#f1f5f9")
        if m=="ColorMode": self._apply_color_widgets()
        self.log.tag_config("arquivo_link",foreground={"DarkMode":"#7dd3fc","Monocromático":"#000000","CleanMode":"#1d4ed8","ColorMode":"#1d4ed8"}.get(m,"#1d4ed8"),underline=True)
    def _color_widget(self,w,**opts):
        try:
            if w not in self._color_restore: self._color_restore[w]={}
            for k,v in opts.items():
                if k not in self._color_restore[w]: self._color_restore[w][k]=w.cget(k)
            w.configure(**opts)
        except tk.TclError: pass
    def _restore_color_widgets(self):
        for w,opts in getattr(self,"_color_restore",{}).items():
            try: w.configure(**opts)
            except tk.TclError: pass
        self._color_restore={}
    def _apply_color_widgets(self):
        c=self._color_widget
        c(self.main,bg="#c4b5fd")
        c(self.header_frame,bg="#e0e7ff")
        c(self.header_title.master,bg="#e0e7ff")
        c(self.header_title,bg="#e0e7ff",fg="#4338ca")
        c(self.header_sub,bg="#e0e7ff",fg="#5b21b6")
        c(self.header_icon,bg="#7c3aed",fg="white")
        c(self.header_strip,bg="#ec4899")
        c(self.footer_strip,bg="#0ea5e9")
        c(self.left_title,bg="#4338ca")
        c(self.right_title,bg="#0f766e")
        c(self.history_box,bg="#ede9fe",highlightbackground="#a78bfa")
        for w in self.history_box.winfo_children():
            if isinstance(w,tk.Label): c(w,bg="#ede9fe",fg="#5b21b6")
        c(self.bar_relatorio,bg="#dbeafe")
        c(self.exec_label,bg="#dbeafe",fg="#1e40af")
        for ext,b in self.report_buttons.items():
            c(b,bg=COLOR_FORMATOS[ext],activebackground=COLOR_FORMATOS[ext],fg="white")
        for chave,(cor,fundo) in zip(("funcao","arquivos","status"),(COLOR_MENU[1],COLOR_MENU[0],COLOR_MENU[5])):
            cf=self._card_frames[chave]
            c(cf,bg=fundo)
            for w in cf.winfo_children():
                if isinstance(w,tk.Label): c(w,bg=fundo,fg=cor)
        for col,cor in ((0,"#312e81"),(2,"#164e63"),(4,"#581c87")):
            for f in self.footer_frame.grid_slaves(row=0,column=col):
                c(f,bg=cor)
                for w in f.winfo_children():
                    if isinstance(w,tk.Label): c(w,bg=cor,fg="#ffffff")
    def _report_hover(self,ext,on):
        b=self.report_buttons[ext]
        cor=COLOR_FORMATOS[ext] if self.mode.get()=="ColorMode" else "#01875a"
        b.configure(bg=("#334155" if self.mode.get()=="ColorMode" else "#016a46") if on else cor)
    def atualizar_resumo_saida(self):
        try: self.footer_sessao.configure(text=f"Execucoes nesta sessao: {getattr(self,'_exec_n',0)}")
        except Exception: pass
        try:
            nome=LAST_EXEC.get("op") or dict(self.menus).get(self.selecionado,"")
            numero=LAST_EXEC.get("menu") if LAST_EXEC.get("dest") else self.selecionado
            self.card_labels["funcao"].configure(text=f"{int(numero or 0):02d} — {nome}")
        except Exception: pass
        try:
            arqs=[a for a in (getattr(self,"last_files",[]) or []) if Path(a).is_file()]
            self.card_labels["arquivos"].configure(text=f"{len(arqs)} arquivo(s)" if arqs else "—")
            self.card_labels["status"].configure(text="●  Concluido" if arqs else "●  Pronto")
            pasta=getattr(self,"last_dest",None)
            if pasta:
                self.footer_op.configure(text="Funcao: "+(LAST_EXEC.get("op") or "—")+(f"  •  {self._ultima_hora}" if getattr(self,"_ultima_hora","") else ""))
                formatos=" + ".join(Path(r).suffix[1:].upper() for r in self.last_reports if Path(r).is_file()) or "nenhum"
                self.footer_stats.configure(text=f"Arquivos: {len(arqs)}  •  PDFs: {sum(1 for a in arqs if str(a).lower().endswith('.pdf'))}  •  {formatos}")
        except Exception: pass
    def logm(self,s,tag=None):
        try:
            if tag or s.startswith("ERRO"): self.log.insert("end", s+"\n", tag) if tag else self.log.insert("end", s+"\n")
        except Exception: pass
        try: self.log.see("end"); self.root.update_idletasks()
        except Exception: pass
        try:
            if s.strip(): self.footer_status.configure(text="●  "+s.split("\n")[0])
        except Exception: pass
        try: self.atualizar_resumo_saida()
        except Exception: pass
    def _limpar_painel(self):
        try:
            import tkinter.font as tkfont
            _f=tkfont.Font(font=(MONO,9)); self.log.tag_config("hang", lmargin1=0, lmargin2=_f.measure("0")*13)
            self.log.configure(wrap="word"); self.log.delete("1.0","end")
            for tag in getattr(self,"_file_tags",[]): self.log.tag_delete(tag)
            self._file_tags=[]; self._file_links={}
            self.log.configure(cursor="xterm")
        except Exception: pass
    def _ins(self, partes, hang=False):
        for texto, tag in partes:
            tags=tuple(t for t in (tag, "hang" if hang else None) if t)
            if tags: self.log.insert("end", texto, tags)
            else: self.log.insert("end", texto)
        self.log.insert("end", "\n")
    def painel_msg(self, titulo, campos):
        self._limpar_painel()
        self._ins([("  ✔  "+titulo,"destaque")]); self._ins([("  "+"─"*62,"separador")])
        for rot,val in campos:
            if val: self._ins([(f"  {rot:<11}","rotulo"),(str(val),"valor")], hang=True)
        self.log.yview_moveto(0)
    def _rounded_panel(self, parent, fill, radius=14, outer_bg=None, outline="#d9dee3", auto_height=True):
        try:
            canvas=tk.Canvas(parent, bg=outer_bg or fill, highlightthickness=0)
            inner=tk.Frame(canvas, bg=fill)
            win=canvas.create_window(radius, radius, window=inner, anchor="nw")
            def _redraw(e=None):
                try:
                    import math
                    w=canvas.winfo_width(); h=canvas.winfo_height()
                    if w<=2*radius or h<=2*radius: return
                    canvas.delete("rr"); pts=[]
                    for cx,cy,a0 in [(radius,radius,180),(w-radius,radius,270),(w-radius,h-radius,0),(radius,h-radius,90)]:
                        for a in range(a0, a0+91, 15):
                            pts += [cx+radius*math.cos(math.radians(a)), cy+radius*math.sin(math.radians(a))]
                    canvas.create_polygon(pts, fill=fill, outline=outline, smooth=True, tags="rr")
                    canvas.coords(win, radius, radius); canvas.itemconfig(win, width=w-2*radius, height=h-2*radius)
                    try: canvas.tag_lower("rr")
                    except Exception: pass
                except Exception: pass
            def _fit(e=None):
                try:
                    rh=inner.winfo_reqheight()+2*radius; rw=inner.winfo_reqwidth()+2*radius
                    if int(canvas.cget("height"))!=rh: canvas.configure(height=rh)
                    if rw>canvas.winfo_width() and canvas.winfo_width()<=1: canvas.configure(width=rw)
                except Exception: pass
            canvas.bind("<Configure>", _redraw)
            if auto_height: inner.bind("<Configure>", _fit)
            return canvas, inner
        except Exception:
            f=tk.Frame(parent, bg=fill); return f, f
    def _rounded_pane(self, paned, fill, radius=16, outer_bg="#0f1115", outline="#d9dee3", minsize=None):
        outer=tk.Frame(paned, bg=outer_bg)
        try:
            if minsize: paned.add(outer, minsize=minsize)
            else: paned.add(outer)
        except Exception:
            try: paned.add(outer)
            except Exception: pass
        canvas, inner=self._rounded_panel(outer, fill, radius=radius, outer_bg=outer_bg, outline=outline, auto_height=False)
        canvas.pack(fill="both", expand=True)
        return canvas, inner, outer
    def _popup_base(self, titulo, w=680, h=500):
        top=tk.Toplevel(self.root); top.title(titulo); top.transient(self.root)
        try:
            sw=self.root.winfo_screenwidth(); sh=self.root.winfo_screenheight()
            w=min(w,max(280,sw-40)); h=min(h,max(220,sh-80))
            top.geometry(f"{w}x{h}+{(sw-w)//2}+{max(10,(sh-h)//3)}"); top.minsize(min(540,w), min(440,h))
        except Exception: top.geometry(f"{w}x{h}")
        try: top.grab_set(); top.lift(); top.focus_set()
        except Exception: pass
        try: top.configure(bg="#ffffff")
        except Exception: pass
        cor="#7c3aed" if self.mode.get()=="ColorMode" else "#01875a"
        hdr=tk.Frame(top, bg=cor); hdr.pack(fill="x")
        tk.Label(hdr, text=titulo, bg=cor, fg="white", font=(UI,13,"bold"), anchor="w", padx=12, pady=8).pack(fill="x")
        tk.Frame(top, bg=cor, height=3).pack(fill="x")
        body=tk.Frame(top, bg="#ffffff"); body.pack(fill="both", expand=True, padx=14, pady=10)
        top.after(60, lambda: self._auto_wrap(top) if top.winfo_exists() else None)
        return top, body
    def _auto_wrap(self, top):
        def ajustar(l):
            def f(e):
                try:
                    w=e.width-6
                    if w>120 and abs(int(l.cget("wraplength"))-w)>3: l.configure(wraplength=w)
                except Exception: pass
            l.bind("<Configure>", f)
        def andar(w):
            for c in w.winfo_children():
                try:
                    if isinstance(c, tk.Label) and int(c.cget("wraplength"))>0: ajustar(c)
                except Exception: pass
                andar(c)
        try: andar(top)
        except Exception: pass
        def crescer():
            try:
                top.update_idletasks(); need=top.winfo_reqheight(); sh=self.root.winfo_screenheight()
                if need>top.winfo_height(): top.geometry(f"{top.winfo_width()}x{min(need+10,sh-60)}")
            except Exception: pass
        top.after(200, crescer)
    def _listbox(self, body, tam=10, altura=6):
        fr=tk.Frame(body, bg="#ffffff", highlightthickness=1, highlightbackground="#d9dee3"); fr.pack(fill="both", expand=True, pady=3)
        sy=tk.Scrollbar(fr, orient="vertical"); sx=tk.Scrollbar(fr, orient="horizontal")
        lb=tk.Listbox(fr, font=(UI,tam), height=altura, relief="flat", borderwidth=0, highlightthickness=0, activestyle="none", exportselection=False, selectbackground="#01875a", selectforeground="#ffffff", yscrollcommand=sy.set, xscrollcommand=sx.set)
        sy.configure(command=lb.yview); sx.configure(command=lb.xview)
        sy.pack(side="right", fill="y"); sx.pack(side="bottom", fill="x"); lb.pack(side="left", fill="both", expand=True)
        return lb

    def _popup_botoes(self, body, ok_text="CONFIRMAR", on_ok=None, on_cancel=None):
        bar=tk.Frame(body, bg="#ffffff"); bar.pack(side="bottom",fill="x", pady=(6,0))
        tk.Button(bar, cursor="hand2", text="CANCELAR", command=on_cancel, bg="#e8eaed", fg="#3c4043", font=(UI,10,"bold"), relief="flat", padx=16, pady=8).pack(side="right", padx=4)
        tk.Button(bar, text=ok_text, command=on_ok, bg="#7c3aed" if self.mode.get()=="ColorMode" else "#01875a", fg="white", font=(UI,10,"bold"), relief="flat", padx=14, pady=6).pack(side="right", padx=4)
        return bar

    def _listar_pasta(self, pasta):
        try:
            todos=sorted([p for p in Path(pasta).iterdir()], key=lambda p: (not p.is_dir(), p.name.lower()))
        except Exception:
            return [], []
        pastas=[p for p in todos if p.is_dir()]
        arquivos=[p for p in todos if p.is_file()]
        return pastas, arquivos

    def _popup_menu_escolha(self, titulo, mensagem, pasta_inicial=None, extensoes=None, modo="arquivo"):
        res={"v": None}
        pasta=[Path(pasta_inicial) if pasta_inicial else find_desktop()]
        top, body=self._popup_base(titulo)
        tk.Label(body, text=mensagem, bg="#ffffff", fg="#3c4043", font=(UI,10), wraplength=480, justify="left", anchor="w").pack(fill="x")
        lbl_pasta=tk.Label(body, text="", bg="#ffffff", fg="#01875a", font=(UI,9,"bold"), anchor="w", wraplength=480, justify="left")
        lbl_pasta.pack(fill="x", pady=(4,2))
        lb=self._listbox(body, 10, 6)
        if modo=="pasta":
            dica="Enter: pasta atual ou numero. Duplo clique: escolher pasta."
        else:
            dica="Duplo clique ou numero + Enter: abrir pasta / escolher PDF."
        tk.Label(body, text=dica, bg="#ffffff", fg="#5f6368", font=(UI,9), wraplength=480, justify="left", anchor="w").pack(fill="x", pady=(2,4))
        linha=tk.Frame(body, bg="#ffffff")
        linha.pack(fill="x")
        tk.Label(linha, text="Numero ou caminho:", bg="#ffffff", fg="#1e293b", font=(UI,10,"bold")).pack(side="left")
        ent=tk.Entry(linha, font=(UI,11), relief="flat", highlightthickness=1, highlightbackground="#c9d1d9", highlightcolor="#01875a", width=18)
        ent.pack(side="left", padx=(6,6), fill="x", expand=True)
        ent.focus_set()
        lbl_erro=tk.Label(body, text="", bg="#ffffff", fg="#c5221f", font=(UI,9,"bold"), anchor="w")
        lbl_erro.pack(fill="x")
        itens={"lista": []}
        def refresh():
            pastas, arquivos=self._listar_pasta(pasta[0])
            lbl_pasta.configure(text="Pasta: " + str(pasta[0]))
            lb.delete(0, "end")
            itens["lista"]=[]
            if modo=="pasta":
                itens["lista"].append((0, "atual", pasta[0]))
                lb.insert("end", "00  [PASTA ATUAL]  Usar esta pasta")
                n=1
                for p in pastas:
                    itens["lista"].append((n, "pasta", p))
                    lb.insert("end", f"{n:02d}  [PASTA]  {p.name}")
                    n+=1
                if arquivos:
                    lb.insert("end", f"— {len(arquivos)} arquivo(s) nesta pasta —")
                    for p in arquivos[:10]:
                        lb.insert("end", "      " + p.name)
            else:
                n=1
                for p in pastas:
                    itens["lista"].append((n, "pasta", p))
                    lb.insert("end", f"{n:02d}  [PASTA]  {p.name}")
                    n+=1
                for p in arquivos:
                    if extensoes and p.suffix.lower() not in extensoes:
                        continue
                    itens["lista"].append((n, "arquivo", p))
                    lb.insert("end", f"{n:02d}  [ARQUIVO]  {p.name}")
                    n+=1
                if n==1:
                    lb.insert("end", "Nenhum PDF ou pasta neste local.")
            try:
                lb.selection_clear(0, "end")
                if len(itens["lista"])>0:
                    lb.selection_set(0)
                    lb.activate(0)
            except Exception:
                pass
            ent.delete(0, "end")
        def confirmar_pasta(p):
            res["v"]=Path(p)
            top.destroy()
        def confirmar_arquivo(p):
            res["v"]=Path(p)
            top.destroy()
        def confirmar_destaque():
            try:
                sel=lb.curselection()
                idx=int(sel[0]) if sel else 0
            except Exception:
                idx=0
            if modo=="pasta":
                confirmar_pasta(pasta[0])
                return
            if not itens["lista"]:
                return
            if idx>=len(itens["lista"]):
                idx=0
            num, kind, p=itens["lista"][idx]
            if kind=="pasta":
                pasta[0]=p
                refresh()
            else:
                confirmar_arquivo(p)
        def on_enter(ev=None):
            txt=(ent.get() or "").strip()
            if not txt:
                if modo=="pasta":
                    confirmar_pasta(pasta[0])
                else:
                    confirmar_destaque()
                return
            if txt.isdigit():
                num=int(txt)
                ach=[it for it in itens["lista"] if it[0]==num]
                if not ach:
                    lbl_erro.configure(text=f"Numero fora da lista: {num}.")
                    return
                _, kind, p=ach[0]
                if kind=="atual":
                    confirmar_pasta(p)
                elif kind=="pasta":
                    if modo=="pasta":
                        confirmar_pasta(p)
                    else:
                        pasta[0]=p
                        refresh()
                else:
                    confirmar_arquivo(p)
                return
            cand=Path(txt)
            if not cand.is_absolute():
                cand=pasta[0]/cand
            if cand.is_dir():
                if modo=="pasta":
                    confirmar_pasta(cand)
                else:
                    pasta[0]=cand
                    refresh()
                return
            if cand.is_file():
                if modo=="arquivo":
                    confirmar_arquivo(cand)
                else:
                    confirmar_pasta(cand.parent)
                return
            lbl_erro.configure(text="Numero ou caminho invalido.")
        def on_duplo(ev=None):
            try:
                sel=lb.curselection()
                if not sel:
                    return
                idx=int(sel[0])
            except Exception:
                return
            if modo=="pasta":
                if idx==0:
                    confirmar_pasta(pasta[0])
                    return
                num, kind, p=itens["lista"][idx] if idx < len(itens["lista"]) else (None, None, None)
                if p is not None:
                    confirmar_pasta(p)
                return
            if idx>=len(itens["lista"]):
                return
            num, kind, p=itens["lista"][idx]
            if kind=="pasta":
                pasta[0]=p
                refresh()
            else:
                confirmar_arquivo(p)
        def subir():
            pai=pasta[0].parent
            if pai!=pasta[0]:
                pasta[0]=pai
                refresh()
        def cancelar():
            res["v"]=None
            top.destroy()
        btns=tk.Frame(body, bg="#ffffff")
        btns.pack(side="bottom",fill="x", pady=(4,0))
        tk.Button(btns, text="↑ Subir", command=subir, bg="#e8eaed", fg="#3c4043", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="left", padx=2)
        tk.Button(btns, text="Atualizar", command=refresh, bg="#e8eaed", fg="#3c4043", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="left", padx=2)
        tk.Button(btns, text="CANCELAR", command=cancelar, bg="#e8eaed", fg="#3c4043", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="right", padx=2)
        tk.Button(btns, text="CONFIRMAR", command=lambda: on_enter(), bg="#01875a", fg="white", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="right", padx=2)
        lb.bind("<Double-Button-1>", on_duplo)
        lb.bind("<Return>", on_duplo)
        lb.bind("<<ListboxSelect>>",lambda e:ent.delete(0,"end"))
        ent.bind("<Return>", on_enter)
        top.bind("<Escape>", lambda e: cancelar())
        refresh()
        top.wait_window()
        return res["v"]

    def _popup_relatorios(self, itens):
        res={"v": None}
        top, body=self._popup_base("18 - Ler relatorios", 720, 510)
        tk.Label(body, text="Selecione a execucao.", bg="#ffffff", fg="#3c4043", font=(UI,10), wraplength=600, justify="left", anchor="w").pack(fill="x")
        lb=self._listbox(body, 10, 8)
        for i,(rotulo,_v) in enumerate(itens,1): lb.insert("end", f"{i:02d}  {rotulo}")
        tk.Label(body, text="Duplo clique ou numero + Enter para selecionar.", bg="#ffffff", fg="#5f6368", font=(UI,9), wraplength=600, justify="left", anchor="w").pack(fill="x", pady=(2,4))
        linha=tk.Frame(body, bg="#ffffff"); linha.pack(fill="x")
        tk.Label(linha, text="Numero:", bg="#ffffff", fg="#1e293b", font=(UI,10,"bold")).pack(side="left")
        ent=tk.Entry(linha, font=(UI,11), relief="flat", highlightthickness=1, highlightbackground="#c9d1d9", highlightcolor="#01875a", width=18)
        ent.pack(side="left", padx=(6,6), fill="x", expand=True); ent.focus_set()
        lbl_msg=tk.Label(body, text="", bg="#ffffff", fg="#c5221f", font=(UI,9,"bold"), anchor="w"); lbl_msg.pack(fill="x")
        box=tk.Frame(body, bg="#f4f6f8", highlightthickness=1, highlightbackground="#d9dee3"); box.pack(fill="x", pady=(6,0))
        tk.Label(box, text="Abrir formato", bg="#f4f6f8", fg="#5f6368", font=(UI,9,"bold"), anchor="w").pack(fill="x", padx=10, pady=(6,2))
        fila=tk.Frame(box, bg="#f4f6f8"); fila.pack(fill="x", padx=8, pady=(0,8))
        def indice():
            txt=(ent.get() or "").strip()
            if txt.isdigit() and 1<=int(txt)<=len(itens): return int(txt)-1
            if txt: return None
            sel=lb.curselection(); return int(sel[0]) if sel else 0
        def abrir(ext):
            i=indice()
            if i is None: lbl_msg.configure(text="Numero invalido.", fg="#c5221f"); return
            alvo=Path(str(itens[i][1])[:-5]+"."+ext)
            if abrir_seguro(alvo):
                res["v"]=(itens[i][1],ext); top.destroy()
            else: lbl_msg.configure(text=f"Nao consegui abrir: {alvo.name}", fg="#c5221f")
        for ext in ["json","html","csv","txt"]:
            b=tk.Button(fila, text=f"Abrir {ext.upper()}", command=lambda e=ext: abrir(e), font=(UI,9,"bold"), bg="#01875a", fg="white", relief="flat", padx=6, pady=4, activebackground="#016a46", activeforeground="white", cursor="hand2")
            b.pack(side="left", fill="x", expand=True, padx=2)
            b.bind("<Enter>", lambda e,b=b: b.configure(bg="#016a46")); b.bind("<Leave>", lambda e,b=b: b.configure(bg="#01875a"))
        def confirmar(_e=None):
            i=indice()
            if i is None: lbl_msg.configure(text="Numero invalido.", fg="#c5221f"); return
            res["v"]=itens[i][1]; top.destroy()
        def cancelar():
            res["v"]=None; top.destroy()
        lb.bind("<<ListboxSelect>>",lambda e: ent.delete(0,"end"))
        lb.bind("<Double-Button-1>", confirmar); lb.bind("<Return>", confirmar); ent.bind("<Return>", confirmar); top.bind("<Escape>", lambda e: cancelar())
        self._popup_botoes(body, "CONFIRMAR", confirmar, cancelar)
        try: lb.selection_set(0); lb.activate(0)
        except Exception: pass
        top.wait_window()
        return res["v"]

    def _popup_escolher_da_lista(self, titulo, mensagem, itens):
        res={"v": None}
        top, body=self._popup_base(titulo)
        tk.Label(body, text=mensagem, bg="#ffffff", fg="#3c4043", font=(UI,10), wraplength=480, justify="left", anchor="w").pack(fill="x")
        lb=self._listbox(body, 10, 6)
        for i, (rotulo, valor) in enumerate(itens, 1):
            lb.insert("end", f"{i:02d}  {rotulo}")
        tk.Label(body, text="Duplo clique ou numero + Enter para selecionar.", bg="#ffffff", fg="#5f6368", font=(UI,9), wraplength=480, justify="left", anchor="w").pack(fill="x", pady=(2,4))
        linha=tk.Frame(body, bg="#ffffff")
        linha.pack(fill="x")
        tk.Label(linha, text="Numero:", bg="#ffffff", fg="#1e293b", font=(UI,10,"bold")).pack(side="left")
        ent=tk.Entry(linha, font=(UI,11), relief="flat", highlightthickness=1, highlightbackground="#c9d1d9", highlightcolor="#01875a", width=18)
        ent.pack(side="left", padx=(6,6), fill="x", expand=True)
        ent.focus_set()
        lbl_erro=tk.Label(body, text="", bg="#ffffff", fg="#c5221f", font=(UI,9,"bold"), anchor="w")
        lbl_erro.pack(fill="x")
        def confirmar():
            txt=(ent.get() or "").strip()
            if not txt:
                if itens:
                    sel=lb.curselection()
                    res["v"]=itens[int(sel[0]) if sel else 0][1]
                    top.destroy()
                return
            if txt.isdigit():
                num=int(txt)
                if 1<=num<=len(itens):
                    res["v"]=itens[num-1][1]
                    top.destroy()
                    return
            lbl_erro.configure(text=f"Numero {txt} nao existe. Digite um numero de 01 a {len(itens):02d}.")
        def on_duplo(ev=None):
            try:
                sel=lb.curselection()
                if not sel:
                    return
                res["v"]=itens[int(sel[0])][1]
                top.destroy()
            except Exception:
                pass
        def cancelar():
            res["v"]=None
            top.destroy()
        lb.bind("<Double-Button-1>", on_duplo)
        lb.bind("<Return>", on_duplo)
        lb.bind("<<ListboxSelect>>",lambda e:ent.delete(0,"end"))
        ent.bind("<Return>", lambda e: confirmar())
        top.bind("<Escape>", lambda e: cancelar())
        self._popup_botoes(body, "CONFIRMAR", confirmar, cancelar)
        try:
            lb.selection_set(0)
            lb.activate(0)
        except Exception:
            pass
        top.wait_window()
        return res["v"]

    def _popup_entrada(self, titulo, mensagem, inicial="", senha=False, numerico=False):
        res={"v": None}
        top,body=self._popup_base(titulo,580,260)
        tk.Label(body,text=mensagem,bg="#ffffff",fg="#1e293b",font=(UI,11,"bold"),wraplength=520,justify="left",anchor="w").pack(fill="x",pady=(0,6))
        ent=tk.Entry(body,font=(UI,12),relief="flat",highlightthickness=1,highlightbackground="#c9d1d9",highlightcolor="#01875a")
        ent.pack(fill="x",ipady=5,pady=(0,4)); ent.insert(0,inicial or "")
        if senha: ent.configure(show="●")
        ent.focus_set(); ent.selection_range(0,"end")
        erro=tk.Label(body,text="",bg="#ffffff",fg="#c5221f",font=(UI,9,"bold"),anchor="w",wraplength=520)
        erro.pack(fill="x")
        ref=tk.Frame(body,bg="#ffffff")
        aberto=[False]; ref_lista=[None]
        def alternar():
            if aberto[0]:
                ref.pack_forget(); aberto[0]=False
                btn_ref.configure(text="Mostrar arquivos e pastas")
                top.geometry(f"{top.winfo_width()}x{min(260,top.winfo_screenheight()-80)}")
                return
            if ref_lista[0] is None:
                lb=self._listbox(ref,9,5); ref_lista[0]=lb
                pastas,arquivos=self._listar_pasta(find_desktop())
                nomes=[]
                for p in pastas[:20]: nomes.append(("[PASTA]",p.name))
                for p in arquivos[:20]: nomes.append(("[ARQUIVO]",p.name))
                for i,(tipo,nome) in enumerate(nomes,1): lb.insert("end",f"{i:02d}  {tipo}  {nome}")
                if not nomes: lb.insert("end","Pasta vazia.")
                def on_duplo(e=None):
                    if numerico or senha: return
                    sel=lb.curselection()
                    if sel and sel[0]<len(nomes):
                        ent.delete(0,"end"); ent.insert(0,nomes[sel[0]][1]); ent.focus_set()
                lb.bind("<Double-Button-1>",on_duplo)
            ref.pack(fill="both",expand=True,before=bar)
            aberto[0]=True; btn_ref.configure(text="Ocultar arquivos e pastas")
            top.geometry(f"{top.winfo_width()}x{min(440,top.winfo_screenheight()-80)}")
        btn_ref=tk.Button(body,text="Mostrar arquivos e pastas",command=alternar,bg="#f1f5f9",fg="#475569",font=(UI,9),relief="flat",cursor="hand2")
        btn_ref.pack(anchor="w",pady=3)
        def ok():
            v=ent.get() or ""
            if numerico:
                try: v=int(v)
                except (TypeError,ValueError): v=0
                if v<1:
                    erro.configure(text="Informe um numero inteiro positivo.")
                    ent.focus_set(); ent.selection_range(0,"end"); return
            res["v"]=v; top.destroy()
        def cancel(): res["v"]=None; top.destroy()
        ent.bind("<Return>",lambda e:ok())
        top.bind("<Escape>",lambda e:cancel())
        bar=self._popup_botoes(body,"CONFIRMAR",ok,cancel)
        top.wait_window()
        return res["v"]

    def _popup_confirmar(self, titulo, mensagem):
        res={"v": False}
        top, body=self._popup_base(titulo,590,260)
        tk.Label(body, text=mensagem, bg="#ffffff", fg="#3c4043", font=(UI,11), wraplength=480, justify="left", anchor="w").pack(fill="x", pady=6)
        def ok():
            res["v"]=True
            top.destroy()
        def cancel():
            res["v"]=False
            top.destroy()
        self._popup_botoes(body, "CONFIRMAR", ok, cancel)
        top.bind("<Return>", lambda e: ok())
        top.bind("<Escape>", lambda e: cancel())
        top.wait_window()
        return res["v"]

    def _popup_aviso(self, titulo, mensagem):
        top, body=self._popup_base(titulo,590,260)
        tk.Label(body, text=mensagem, bg="#ffffff", fg="#3c4043", font=(UI,11), wraplength=480, justify="left", anchor="w").pack(fill="x", pady=6)
        self._popup_botoes(body, "ENTENDI", lambda: top.destroy(), lambda: top.destroy())
        top.bind("<Return>", lambda e: top.destroy())
        top.bind("<Escape>", lambda e: top.destroy())
        top.wait_window()

    def _popup_escolher_pdf(self, titulo="Escolher PDF"):
        return self._popup_menu_escolha(titulo, "Selecione o PDF.", pasta_inicial=find_desktop(), extensoes=(".pdf",), modo="arquivo")

    def _popup_destino(self, n):
        res={"v": None}
        top, body=self._popup_base(f"Pasta de saida  •  Menu {n}",700,530)
        tk.Label(body, text=f"Destino: pasta escolhida / LOG-MENU{n} / data-hora", bg="#ffffff", fg="#3c4043", font=(UI,10), wraplength=480, justify="left", anchor="w").pack(fill="x", pady=(0,8))
        pasta=[find_desktop()]
        lbl_pasta=tk.Label(body, text="", bg="#ffffff", fg="#01875a", font=(UI,9,"bold"), anchor="w", wraplength=480, justify="left")
        lbl_pasta.pack(fill="x", pady=(4,2))
        lb=self._listbox(body, 10, 6)
        tk.Label(body, text="00: pasta atual. Duplo clique: navegar. Numero + Enter: escolher.", bg="#ffffff", fg="#5f6368", font=(UI,9), wraplength=480, justify="left", anchor="w").pack(fill="x", pady=(2,4))
        linha=tk.Frame(body, bg="#ffffff")
        linha.pack(fill="x")
        tk.Label(linha, text="Numero / caminho:", bg="#ffffff", fg="#1e293b", font=(UI,10,"bold")).pack(side="left")
        ent_pasta=tk.Entry(linha, font=(UI,11), relief="flat", highlightthickness=1, highlightbackground="#c9d1d9", highlightcolor="#01875a")
        ent_pasta.pack(side="left", padx=(6,0), fill="x", expand=True)
        ent_pasta.focus_set()
        lbl_erro=tk.Label(body, text="", bg="#ffffff", fg="#c5221f", font=(UI,9,"bold"), anchor="w")
        lbl_erro.pack(fill="x")
        tk.Label(body, text="Prefixo (opcional):", bg="#ffffff", fg="#5f6368", font=(UI,9,"bold"), anchor="w").pack(fill="x", pady=(6,0))
        ent_pref=tk.Entry(body, font=(UI,11), relief="flat", highlightthickness=1, highlightbackground="#c9d1d9", highlightcolor="#01875a")
        ent_pref.pack(fill="x", pady=(2,6))
        tk.Label(body, text="Ex.: TTT0* → TTT01.pdf, TTT02.pdf", bg="#ffffff", fg="#9aa0a6", font=(UI,9), anchor="w").pack(fill="x")
        itens={"lista": []}
        def refresh():
            pastas, arquivos=self._listar_pasta(pasta[0])
            lbl_pasta.configure(text="Pasta: " + str(pasta[0]))
            lb.delete(0, "end")
            itens["lista"]=[]
            itens["lista"].append((0, "atual", pasta[0]))
            lb.insert("end", "00  [PASTA ATUAL]  Usar esta pasta")
            n2=1
            for p in pastas:
                itens["lista"].append((n2, "pasta", p))
                lb.insert("end", f"{n2:02d}  [PASTA]  {p.name}")
                n2+=1
            if arquivos:
                lb.insert("end", f"— {len(arquivos)} arquivo(s) nesta pasta —")
                for p in arquivos[:10]:
                    lb.insert("end", "      " + p.name)
            try:
                lb.selection_clear(0, "end")
                lb.selection_set(0)
                lb.activate(0)
            except Exception:
                pass
            ent_pasta.delete(0, "end")
        def confirmar_com(p):
            res["v"]=((str(p) if p else ""), (ent_pref.get() or "").strip())
            top.destroy()
        def on_enter(ev=None):
            txt=(ent_pasta.get() or "").strip()
            if not txt:
                confirmar_com(pasta[0])
                return
            if txt.isdigit():
                num=int(txt)
                ach=[it for it in itens["lista"] if it[0]==num]
                if not ach:
                    lbl_erro.configure(text=f"Numero {num} nao existe nesta lista.")
                    return
                _, kind, p=ach[0]
                confirmar_com(p)
                return
            cand=Path(txt)
            if not cand.is_absolute():
                cand=pasta[0]/cand
            if cand.is_dir():
                confirmar_com(cand)
                return
            lbl_erro.configure(text="Pasta invalida.")
        def on_duplo(ev=None):
            try:
                sel=lb.curselection()
                if not sel:
                    return
                idx=int(sel[0])
            except Exception:
                return
            if idx==0:
                confirmar_com(pasta[0])
                return
            if idx-1 < len(itens["lista"])-1:
                _, kind, p=itens["lista"][idx]
                if kind=="pasta":
                    pasta[0]=p
                    refresh()
        def subir():
            pai=pasta[0].parent
            if pai!=pasta[0]:
                pasta[0]=pai
                refresh()
        def cancelar():
            res["v"]=None
            top.destroy()
        btns=tk.Frame(body, bg="#ffffff")
        btns.pack(side="bottom",fill="x", pady=(6,0))
        tk.Button(btns, text="↑ Subir", command=subir, bg="#e8eaed", fg="#3c4043", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="left", padx=2)
        tk.Button(btns, text="CANCELAR", command=cancelar, bg="#e8eaed", fg="#3c4043", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="right", padx=2)
        tk.Button(btns, text="CONFIRMAR", command=lambda: on_enter(), bg="#01875a", fg="white", font=(UI,10,"bold"), relief="flat", padx=12, pady=6).pack(side="right", padx=2)
        lb.bind("<Double-Button-1>", on_duplo)
        lb.bind("<Return>", on_duplo)
        lb.bind("<<ListboxSelect>>",lambda e:ent_pasta.delete(0,"end"))
        ent_pasta.bind("<Return>", on_enter)
        ent_pref.bind("<Return>", on_enter)
        top.bind("<Escape>", lambda e: cancelar())
        refresh()
        top.wait_window()
        return res["v"]

    def pick(self, t="Escolher PDF"):
        v=self._popup_escolher_pdf(t)
        if v is None or not v: raise OperacaoCancelada()
        v=Path(v).expanduser().resolve()
        if not v.is_file() or v.suffix.lower()!=".pdf": raise ValueError("Selecione um arquivo PDF valido.")
        CURRENT.setdefault("origens",[]).append(str(v))
        return v
    def askint(self,t,p,df=1):
        v=self._popup_entrada(t, p, inicial=str(df), numerico=True)
        if v is None: raise OperacaoCancelada()
        CURRENT.setdefault("parametros",[]).append({"campo":p,"valor":v})
        return v
    def askstr(self,t,p,df=""):
        v=self._popup_entrada(t,p,inicial=df)
        if v is None: raise OperacaoCancelada()
        return v
    def _mover_selecao(self, delta):
        n=getattr(self,"selecionado",1)+delta
        if n<1: n=24
        if n>24: n=1
        self.selecionar_menu(n); return "break"
    def selecionar_menu(self, n):
        self.selecionado=n; self.atualizar_menus()
        self.menu_frame.focus_set()
        try:
            nome=dict(self.menus).get(n,"")
            if not self.last_dest:
                self.card_labels["funcao"].configure(text=f"{n:02d} — {nome}")
        except Exception: pass
    def _hover_menu(self, n, on):
        if n==getattr(self,"selecionado",1): return
        th=getattr(self,"theme",{}); mono=th.get("fg")=="#000000"
        claro=th.get("panel","#ffffff") in ("#ffffff","#f8fafc","#f0f0f0")
        cor="#fef08a" if self.mode.get()=="ColorMode" else ("#d0d0d0" if mono else ("#D3F0E4" if claro else "#2d3340"))
        if not on: self.atualizar_menus(); return
        for m,row,num,txt in self.menu_rows:
            if m==n:
                try: row.configure(bg=cor); txt.configure(bg=cor)
                except Exception: pass
    def atualizar_menus(self):
        th=getattr(self, "theme", {"panel":"#ffffff","fg":"#1e293b","bg":"#0f1115"})
        base=th.get("panel","#ffffff"); fg=th.get("fg","#1e293b")
        is_mono=(fg=="#000000")
        alt="#E3E3E3" if is_mono else ("#F4F6F8" if base in ("#ffffff","#f8fafc") else "#23262f")
        base="#f0f0f0" if is_mono else base
        for n,row,num,txt in getattr(self, "menu_rows", []):
            sel = (n==getattr(self, "selecionado", 1))
            if self.mode.get()=="ColorMode":
                cor,leve=COLOR_MENU[(n-1)%len(COLOR_MENU)]
                fundo,tfg,nbg=(cor,"#ffffff",cor) if sel else (leve,"#172554",cor)
            elif sel:
                if is_mono: fundo, tfg, nbg = "#000000", "#ffffff", "#000000"
                elif base in ("#ffffff","#f8fafc","#f0f0f0"): fundo, tfg, nbg = "#D3F0E4", "#1e293b", "#016a46"
                else: fundo, tfg, nbg = "#01875a", "#ffffff", "#016a46"
            else:
                fundo = alt if n%2==0 else base; tfg = fg; nbg = ("#000000" if is_mono else CORES_MENU.get(n,"#01875a"))
            try:
                row.configure(bg=fundo); txt.configure(bg=fundo, fg=tfg, font=(UI,getattr(self,"_row_font",-12),"bold"))
                num.configure(bg=nbg, fg="white", font=(UI,getattr(self,"_row_font",-12),"bold"))
            except Exception: pass
    def run(self):
        n=getattr(self, "selecionado", 1)
        self.execute(n)
    def _retornar_menu(self):
        # All modal dialogs have already closed; keep the main screen and history.
        try:
            self.root.deiconify()
            self.root.lift()
            self.menu_frame.focus_set()
        except tk.TclError: pass
    def execute(self,n):
        anterior=dict(LAST_EXEC)
        anterior_current=dict(CURRENT)
        LAST_EXEC.update({"dest":None,"arquivos":[],"relatorios":[],"op":"","detalhe":"","menu":0,"data":""})
        CURRENT.update({"custom_dir":None,"custom_prefix":None,"dest":None,"completed_dest":None,"view_pdf":None,"menu":n,"inicio_monotonic":time.monotonic(),"interface":"CLI" if isinstance(self,AppCLI) else "Desktop","origens":[],"parametros":[]})
        CONTADOR[0]=0
        try:
            if n in (1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,19,20):
                if not self.perguntar_destino(n): raise OperacaoCancelada()
            concluido=getattr(self,f"op{n}")()
        except OperacaoCancelada:
            LAST_EXEC.clear(); LAST_EXEC.update(anterior)
            CURRENT.clear(); CURRENT.update(anterior_current); CURRENT["completed_dest"]=None
            self._retornar_menu()
            return
        except Exception as e:
            LAST_EXEC.clear(); LAST_EXEC.update(anterior)
            CURRENT.clear(); CURRENT.update(anterior_current); CURRENT["completed_dest"]=None
            import traceback; self.logm(f"ERRO: {e}\n{traceback.format_exc()}")
            self._popup_aviso(PROG,str(e)); self._retornar_menu(); return
        if n==24: return
        # Snapshot the output before refreshing history (which may select an old report).
        destino_novo=CURRENT.get("completed_dest"); pdf_view=CURRENT.get("view_pdf")
        CURRENT["completed_dest"]=None; CURRENT["view_pdf"]=None
        if destino_novo or concluido is True and n in (21,22):
            self._exec_n=getattr(self,"_exec_n",0)+1
        if LAST_EXEC.get("dest"):
            self.refresh_history(preferred=next((r for r in LAST_EXEC["relatorios"] if r.endswith(".json")),None))
        else:
            LAST_EXEC.clear(); LAST_EXEC.update(anterior)
            self.refresh_history(preferred=self.history_selected,render=(n not in (21,22,23)))
        self.atualizar_resumo_saida()
        if destino_novo:
            try:
                if not abrir_pasta_execucao(destino_novo):
                    self.logm("Pasta de saida indisponivel: "+str(destino_novo))
            except OSError as e:
                self.logm("Nao foi possivel abrir a pasta: "+str(e))
        if destino_novo and pdf_view:
            try: self.logm(visualizar_pdf_ambiente(pdf_view))
            except Exception as e: self.logm("PDF salvo; visualizacao indisponivel: "+str(e))
    def refresh_history(self,preferred=None,render=True):
        selected=str(preferred or self.history_selected or "")
        self.history_paths=[]; self.history_list.delete(0,"end")
        for p in listar_relatorios():
            try: m=ler_execucao(p)
            except (OSError,ValueError,TypeError): continue
            self.history_paths.append(p)
            self.history_list.insert("end",f'{m["data"]} | {m["menu"]:02d} - {m["op"]}')
        idx=next((i for i,p in enumerate(self.history_paths) if str(p)==selected),None)
        if idx is None:
            self.history_selected=None; self.last_dest=None; self.last_files=[]; self.last_reports=[]
            LAST_EXEC.update({"dest":None,"arquivos":[],"relatorios":[],"op":"","detalhe":"","menu":0,"data":""})
            self.exec_label.configure(text="Nenhuma execucao selecionada")
            for b in self.report_buttons.values(): b.configure(state="disabled")
            self.footer_op.configure(text="Funcao: —"); self.footer_stats.configure(text="Arquivos: 0 • PDFs: 0")
            if render: self._limpar_painel()
            self.atualizar_resumo_saida()
            return
        self.history_list.selection_set(idx); self.history_list.activate(idx); self.history_list.see(idx)
        self.select_history(self.history_paths[idx],render=render)
    def select_history(self,p,render=True):
        try: m=ler_execucao(p)
        except (OSError,ValueError,TypeError):
            self.refresh_history(); return
        self.history_selected=Path(p); LAST_EXEC.update(m); self._ultima_hora=m["data"]
        self.last_dest=m["dest"]; self.last_files=list(m["arquivos"]); self.last_reports=list(m["relatorios"])
        self.exec_label.configure(text=f'{m["menu"]:02d} — {m["op"]}')
        for ext,b in self.report_buttons.items():
            b.configure(state="normal" if Path(p).with_suffix("."+ext).is_file() else "disabled")
        if render: self.exibir_saida()
        else: self.atualizar_resumo_saida()
    def _history_event(self,event=None):
        sel=self.history_list.curselection()
        if sel and sel[0]<len(self.history_paths): self.select_history(self.history_paths[sel[0]])
        return "break"
    def _history_click(self,event):
        # A real click selects that row and opens its formats. Arrow keys only select.
        if not self.history_paths: return "break"
        idx=self.history_list.nearest(event.y)
        if not 0<=idx<len(self.history_paths): return "break"
        box=self.history_list.bbox(idx)
        if not box or not box[1]<=event.y<box[1]+box[3]: return "break"
        self.history_list.focus_set()
        self.history_list.selection_clear(0,"end")
        self.history_list.selection_set(idx); self.history_list.activate(idx); self.history_list.see(idx)
        return self._history_open()
    def _history_open(self,event=None):
        sel=self.history_list.curselection()
        if not sel or sel[0]>=len(self.history_paths): return "break"
        origem=Path(self.history_paths[sel[0]])
        self.select_history(origem)
        self.root.after_idle(lambda p=origem:self._popup_abrir_formatos(None,p))
        return "break"
    def _history_move(self,delta):
        if not self.history_paths: return "break"
        sel=self.history_list.curselection()
        idx=max(0,min(len(self.history_paths)-1,(sel[0] if sel else 0)+delta))
        self.history_list.selection_clear(0,"end"); self.history_list.selection_set(idx)
        self.history_list.activate(idx); self.history_list.see(idx)
        return self._history_event()
    def perguntar_destino(self, n):
        if n in (19,20):
            prefix=self.askstr("Pasta de saida",f"Destino: {find_desktop()}/LOG-MENU{n}/<data-hora>\nPrefixo do nome (vazio = PADRAO):","")
            if prefix is None: return False
            CURRENT["custom_dir"]=str(find_desktop()); CURRENT["custom_prefix"]=prefix.strip() or None
            return True
        res=self._popup_destino(n)
        if res is None: return False
        pasta, prefixo_txt=res
        if pasta:
            CURRENT["custom_dir"]=os.path.expanduser(pasta)
        if prefixo_txt:
            CURRENT["custom_prefix"]=prefixo_txt
        return True
    def exibir_saida(self):
        if not LAST_EXEC.get("dest"): return
        self._ultima_hora=LAST_EXEC.get("data") or datetime.now().strftime("%d/%m %H:%M:%S")
        self.last_dest=LAST_EXEC["dest"]; self.last_files=list(LAST_EXEC["arquivos"]); self.last_reports=list(LAST_EXEC["relatorios"])
        arqs=sorted([a for a in self.last_files if Path(a).exists()], key=lambda x: Path(x).name)
        infos=[arquivo_info(Path(a)) for a in arqs]
        for i,inf in enumerate(infos,1): inf["numero"]=i
        _num=int(LAST_EXEC.get("menu") or CURRENT.get("menu") or 0)
        pdfs=sum(1 for i in infos if i["tipo"]=="PDF"); tam=fmt_tam(sum(i["tamanho_bytes"] for i in infos))
        self._limpar_painel()
        self._ins([("  ✔  EXECUCAO CONCLUIDA" if arqs else "  ⚠  NENHUM ARQUIVO ENCONTRADO", "destaque" if arqs else "rotulo")])
        self._ins([("  "+"─"*62,"separador")])
        for rot,val in [("Funcao",f"{_num:02d} - {LAST_EXEC.get('op','')}"),("Detalhe",LAST_EXEC.get("detalhe","")),("Total",f"{len(infos)} arquivo(s)  •  {pdfs} PDF(s)  •  {tam}"),("Local",curto(self.last_dest))]:
            if val: self._ins([(f"  {rot:<11}","rotulo"),(str(val),"valor")], hang=True)
        self._ins([("  "+"─"*62,"separador")])
        self._ins([("  ONDE FICARAM OS ARQUIVOS","titulo")])
        _tag={"pasta":"titulo","arquivo":"arquivo","relatorio":"rotulo"}
        arquivos=iter(infos)
        for t,k in linhas_arvore(self.last_dest, infos):
            if k=="arquivo":
                inf=next(arquivos)
                t=t.replace(inf["nome"][:55]+"…",inf["nome"]) if len(inf["nome"])>56 else t
                self._ins_link("  "+t,Path(inf["caminho"]))
            elif k=="relatorio": self._ins_link("  "+t,None)
            else: self._ins([("  "+t,_tag[k])])
        self._ins([("  "+"─"*62,"separador")])
        self._ins([("  Clique em um arquivo ou relatorio para abrir as opcoes de formatos.\n  JSON • HTML • CSV • TXT tambem estao disponiveis abaixo do menu.","rotulo")])
        self.log.yview_moveto(0)
        try: self.atualizar_resumo_saida()
        except Exception: pass
    def _ins_link(self,texto,arquivo):
        tag=f"arquivo_link_{len(self._file_tags)}"
        self._file_tags.append(tag)
        origem=Path(self.history_selected) if self.history_selected else None
        if origem is None:
            origem=next((Path(r) for r in LAST_EXEC.get("relatorios",[]) if str(r).lower().endswith(".json")),None)
        self._file_links[tag]=(arquivo,origem)
        # Include the whole logical line, including its final newline.
        self.log.insert("end",texto+"\n",("arquivo_link",tag))
    def _link_saida(self,event):
        try:
            idx=self.log.index(f"@{event.x},{event.y}")
            for pos in (idx,idx+" linestart"):
                for tag in self.log.tag_names(pos):
                    if tag in self._file_links: return self._file_links[tag]
        except (tk.TclError,AttributeError): pass
        return None
    def _hover_saida(self,event):
        self.log.configure(cursor="hand2" if self._link_saida(event) is not None else "xterm")
    def _click_saida(self,event):
        link=self._link_saida(event)
        if link is None: return None
        arquivo,origem=link
        # Run after the Text widget finishes processing the mouse event.
        self.root.after_idle(lambda p=arquivo,r=origem:self._popup_abrir_formatos(p,r))
        return "break"
    def _popup_abrir_formatos(self,arquivo,origem):
        if not origem:
            self._popup_aviso(PROG,"Nenhuma execucao selecionada."); return "break"
        try: registro=ler_execucao(origem)
        except (OSError,ValueError,TypeError):
            self._popup_aviso(PROG,"O relatorio desta execucao nao esta mais disponivel."); return "break"
        atual=getattr(self,"_format_popup",None)
        if atual is not None:
            try:
                if atual.winfo_exists(): atual.lift(); atual.focus_set(); return "break"
            except tk.TclError: pass
        top,body=self._popup_base("Abrir arquivos e relatorios",660,460 if arquivo is None else 380)
        self._format_popup=top
        top.lift(); top.focus_set()
        tk.Label(body,text=f'{registro["menu"]:02d} — {registro["op"]}',bg="#ffffff",fg="#1e293b",font=(UI,11,"bold"),anchor="w",justify="left",wraplength=560).pack(fill="x")
        tk.Label(body,text=curto(registro["dest"]),bg="#ffffff",fg="#607d8b",font=(UI,9),anchor="w",justify="left",wraplength=560).pack(fill="x",pady=(2,8))
        msg=tk.StringVar(value="")
        def abrir(p):
            try:
                if not abrir_seguro(p): msg.set("Arquivo indisponivel: "+p.name); return
                top.destroy()
            except OSError as exc: msg.set("Nao foi possivel abrir: "+str(exc))
        permitidos={".pdf",".doc",".docx",".png",".jpg",".jpeg",".txt",".csv",".json",".html"}
        if arquivo is None:
            tk.Label(body,text="ARQUIVOS DA EXECUCAO",bg="#ffffff",fg="#607d8b",font=(UI,9,"bold"),anchor="w").pack(fill="x")
            candidatos=[Path(p) for p in registro["arquivos"] if Path(p).suffix.lower() in permitidos and Path(p).is_file() and not Path(p).is_symlink()]
            lb=self._listbox(body,9,3)
            for p in candidatos: lb.insert("end",p.name)
            if candidatos: lb.selection_set(0); lb.activate(0)
            else: lb.insert("end","Nenhum arquivo disponivel.")
            def abrir_selecionado(event=None):
                sel=lb.curselection()
                if sel and 0<=sel[0]<len(candidatos): abrir(candidatos[sel[0]])
                return "break"
            lb.bind("<Double-Button-1>",abrir_selecionado); lb.bind("<Return>",abrir_selecionado)
            tk.Button(body,text="Abrir arquivo selecionado",command=abrir_selecionado,state="normal" if candidatos else "disabled",font=(UI,9,"bold"),bg="#1d4ed8",fg="white",relief="flat",pady=4,cursor="hand2").pack(fill="x",pady=(0,8))
        else:
            arquivo=Path(arquivo)
            tk.Label(body,text=arquivo.name,bg="#ffffff",fg="#1e293b",font=(UI,10,"bold"),wraplength=560,justify="left",anchor="w").pack(fill="x",pady=(0,4))
            valido=str(arquivo) in registro["arquivos"] and arquivo.suffix.lower() in permitidos and arquivo.is_file() and not arquivo.is_symlink()
            tk.Button(body,text="Abrir arquivo "+arquivo.suffix.upper().lstrip("."),command=lambda p=arquivo:abrir(p),state="normal" if valido else "disabled",font=(UI,10,"bold"),bg="#1d4ed8",fg="white",relief="flat",pady=6,cursor="hand2").pack(fill="x",pady=(0,10))
        tk.Label(body,text="RELATORIOS",bg="#ffffff",fg="#5b21b6" if self.mode.get()=="ColorMode" else "#607d8b",font=(UI,9,"bold"),anchor="w").pack(fill="x")
        fila=tk.Frame(body,bg="#ffffff"); fila.pack(fill="x",pady=(6,8))
        for ext in ("json","html","csv","txt"):
            p=Path(origem).with_suffix("."+ext)
            cor=COLOR_FORMATOS[ext] if self.mode.get()=="ColorMode" else "#01875a"
            tk.Button(fila,text="Abrir "+ext.upper(),command=lambda p=p:abrir(p),state="normal" if p.is_file() and not p.is_symlink() else "disabled",bg=cor,fg="white",font=(UI,9,"bold"),relief="flat",pady=6,cursor="hand2").pack(side="left",fill="x",expand=True,padx=2)
        tk.Label(body,textvariable=msg,bg="#ffffff",fg="#1e293b",font=(UI,9),anchor="w",justify="left",wraplength=560).pack(fill="x")
        tk.Button(body,text="FECHAR",command=top.destroy,bg="#e8eaed",fg="#3c4043",font=(UI,10,"bold"),relief="flat",padx=14,pady=5).pack(side="bottom",anchor="e",pady=4)
        top.bind("<Escape>",lambda e:top.destroy())
        return "break"
    def abrir_relatorio(self, ext):
        if ext not in ("json","html","csv","txt"): return
        p=self.history_selected
        alvo=Path(p).with_suffix("."+ext) if p else None
        if alvo is None or not alvo.is_file():
            self._popup_aviso(PROG,f"Relatorio {ext.upper()} indisponivel para esta execucao.")
            self.refresh_history(); return
        if abrir_seguro(alvo): self.logm(f"Relatorio aberto: {alvo.name}")
        else: self._popup_aviso(PROG,f"Nao consegui abrir: {alvo}")

    def op1(self):
        src=self.pick();
        if not src: return
        total=paginas(src); d,outs=separar_cli(src,1,total,1); relatorio("Separar todas as paginas", f"{total} paginas", d, outs); self.logm(f"OK - {total} paginas em {d}")
    def op2(self):
        src=self.pick();
        if not src: return
        a=self.askint("Intervalo","Primeira pagina",1); b=self.askint("Intervalo","Ultima pagina",1)
        if not a or not b: return
        d,outs=separar_cli(src,a,b,2); relatorio("Separar intervalo de paginas", f"{a} a {b}", d, outs); self.logm(f"OK em {d}")
    def op3(self):
        src=self.pick();
        if not src: return
        p=self.askint("Pagina","Numero da pagina",1)
        if not p: return
        d,outs=separar_cli(src,p,p,3); relatorio("Extrair uma pagina", f"Pagina {p}", d, outs); self.logm(f"OK em {d}")
    def op4(self):
        src=self.pick();
        if not src: return
        total=paginas(src); d=pasta_menu(4); outs=[]
        for n in range(1,total+1):
            if n%2==0: _,oo=separar_para_pasta(src,n,n,d); outs+=oo
        relatorio("Extrair paginas pares","Pares",d,outs); self.logm(f"OK em {d}")
    def op5(self):
        src=self.pick();
        if not src: return
        total=paginas(src); d=pasta_menu(5); outs=[]
        for n in range(1,total+1):
            if n%2==1: _,oo=separar_para_pasta(src,n,n,d); outs+=oo
        relatorio("Extrair paginas impares","Impares",d,outs); self.logm(f"OK em {d}")
    def op6(self):
        src=self.pick();
        if not src: return
        p=self.askint("Pagina","Numero da pagina",1) or 1; d,outs=texto_cli(src,p,6); relatorio("Extrair texto e criar PDF", f"Pagina {p}", d, outs); self.logm(f"OK em {d}")
    def op7(self):
        src=self.pick();
        if not src: return
        d,outs=imagens_cli(src,7); relatorio("Extrair imagens e criar PDF", f"{len(outs)} imagens", d, outs); self.logm(f"OK - {len(outs)} imagens em {d}")
    def op8(self):
        src=self.pick();
        if not src: return
        p=self.askint("Pagina","Numero da pagina",1) or 1; d,outs=contraste_cli(src,p,p,8); relatorio("Ajustar contraste (uma pagina)", f"Pagina {p}", d, outs); self.logm(f"OK em {d}")
    def op9(self):
        src=self.pick();
        if not src: return
        a=self.askint("Intervalo","Primeira",1) or 1; b=self.askint("Intervalo","Ultima",1) or a; d,outs=contraste_cli(src,a,b,9); relatorio("Ajustar contraste (intervalo)", f"{a} a {b}", d, outs); self.logm(f"OK em {d}")
    def op10(self):
        src=self.pick();
        if not src: return
        p=self.askint("Pagina","Numero da pagina",1) or 1; old=self.askstr("Texto","Texto a trocar",""); new=self.askstr("Texto","Texto novo","")
        if old is None or new is None: return
        d,outs=trocar_texto_cli(src,p,old,new,10)
        if not outs: self._popup_aviso("PDF Easy Desktop", f"Texto nao encontrado na pagina {p}: {old}"); return
        relatorio("Mudar texto (uma pagina)", f"Pagina {p}: {old} -> {new}", d, outs); self.logm(f"OK em {d}")
    def op11(self): self._add("ANTES",11)
    def op12(self): self._add("APOS",12)
    def _add(self,onde,menu):
        a=self.pick("PDF principal");
        if not a: return
        b=self.pick("PDF que fornece a pagina");
        if not b: return
        pg=self.askint("Pagina","Pagina do segundo PDF",1) or 1; alvo=self.askint("Alvo","Antes/apos qual pagina do principal",1) or 1
        d,outs=adicionar_cli(a,b,pg,alvo,onde,menu); relatorio(f"Adicionar pagina {onde} de outra", f"Alvo {alvo}", d, outs); self.logm(f"OK em {d}")
    def op13(self):
        src=self.pick();
        if not src: return
        p=self.askint("Pagina","Pagina a deletar",1) or 1; d,outs=deletar_cli(src,[p],13); relatorio("Deletar pagina", str([p]), d, outs); self.logm(f"OK em {d}")
    def op14(self):
        src=self.pick();
        if not src: return
        a=self.askint("Intervalo","Primeira",1) or 1; b=self.askint("Intervalo","Ultima",1) or a; d,outs=deletar_cli(src,list(range(a,b+1)),14); relatorio("Deletar intervalo de paginas", f"{a} a {b}", d, outs); self.logm(f"OK em {d}")
    def op15(self): self._view(15)
    def op16(self): self._view(16)
    def _view(self,menu):
        src=self.pick()
        fitz=garantir_fitz()
        with fitz.open(str(src)) as doc:
            if doc.needs_pass: raise RuntimeError("PDF protegido: desbloqueie o arquivo antes de visualizar.")
            total=doc.page_count
        if total<1: raise RuntimeError("PDF sem paginas.")
        if menu==15:
            inicio=self.askint("Visualizar uma pagina",f"Numero da pagina (1 a {total}):",1)
            fim=inicio
        else:
            inicio=self.askint("Visualizar intervalo de paginas",f"Primeira pagina (1 a {total}):",1)
            if not 1<=inicio<=total: raise ValueError(f"Primeira pagina invalida. O PDF tem {total} pagina(s).")
            fim=self.askint("Visualizar intervalo de paginas",f"Ultima pagina ({inicio} a {total}):",total)
        if not 1<=inicio<=fim<=total:
            raise ValueError(f"Intervalo invalido. Escolha paginas entre 1 e {total}, em ordem crescente.")
        d,outs=visualizar_cli(src,inicio,fim,menu)
        op=dict(self.menus)[menu]
        detalhe=f"Pagina {inicio} de {total}" if menu==15 else f"Paginas {inicio} a {fim} de {total} ({fim-inicio+1} paginas)"
        relatorio(op,detalhe,d,outs)
        self.logm(f"OK em {d}")
        CURRENT["view_pdf"]=outs[0]
    def op17(self):
        a=self.pick("1o PDF");
        if not a: return
        b=self.pick("2o PDF");
        if not b: return
        d,outs=juntar_cli(a,b,17); relatorio("Juntar 2 PDFs em 1", f"{a.name} + {b.name}", d, outs); self.logm(f"OK em {d}")
    def op18(self):
        files=listar_relatorios()
        if not files: self._popup_aviso("PDF Easy Desktop","Nenhum relatorio criado ainda."); return
        itens=[]
        for f in files:
            try: m=json.loads(f.read_text(encoding="utf-8")); rotulo=f"{m.get('data','')} | {m.get('operacao','')} | {f.parent.name} / {f.parent.parent.name}"
            except Exception: rotulo=f.stem
            itens.append((rotulo, f))
        escolhido=self._popup_relatorios(itens)
        if not escolhido: raise OperacaoCancelada()
        if isinstance(escolhido,tuple):
            self.refresh_history(preferred=escolhido[0]); return
        self.refresh_history(preferred=escolhido)
        self.abrir_relatorio("html")
    def op19(self):
        src=self.pick();
        if not src: return
        d,outs=converter_doc_cli(src,19); relatorio("Converter PDF em .DOC", f"{src.name} -> .DOC ({CURRENT.get('metodo_doc','')})", d, outs); self.logm(f"OK em {d}")
    def op20(self):
        src=self.pick();
        if not src: return
        senha=self._popup_entrada("Senha","Senha do novo PDF",inicial="",senha=True)
        if senha is None: raise OperacaoCancelada()
        d,outs=senha_cli(src,senha,20); relatorio("Criar PDF com senha", src.name, d, outs); self.logm(f"OK em {d}")
    def op21(self):
        url="https://github.com/Everaldo-127/linux-xubuntu/blob/main/Documenta%C3%A7%C3%A3o/PDF-Easy-Desktop-Manual.pdf"
        aberto=abrir_seguro(url)
        resultado="Aberta no navegador detectado" if aberto else url
        self.logm(resultado); self.painel_msg("DOCUMENTACAO", [("Funcao","21 - Abrir DOCUMENTACAO do programa"),("Resultado",resultado)]); return True
    def op22(self):
        files=listar_relatorios()
        if not files: self._popup_aviso(PROG,"Nenhum relatorio para deletar."); return
        itens=[]
        for f in files:
            try:
                m=ler_execucao(f); rotulo=f'{m["data"]} | {m["menu"]:02d} - {m["op"]}'
            except (OSError,ValueError,TypeError): rotulo=f.stem
            itens.append((rotulo,f))
        escolhido=self._popup_escolher_da_lista("22 - Deletar relatorio","Selecione o relatorio para excluir.",itens)
        if not escolhido: raise OperacaoCancelada()
        if not self._popup_confirmar("Confirmar",f"Excluir os formatos JSON, HTML, CSV e TXT deste relatorio?\nOs PDFs e demais arquivos serao preservados."): raise OperacaoCancelada()
        d,detalhe=excluir_relatorios_cli([escolhido],22,dict(self.menus)[22])
        self.logm(detalhe); return True
    def op23(self):
        files=listar_relatorios()
        if not files: self._popup_aviso(PROG,"Nenhum relatorio para deletar."); return
        if not self._popup_confirmar("Confirmar",f"Excluir os {len(files)} relatorios existentes?\nOs PDFs e demais arquivos serao preservados."): raise OperacaoCancelada()
        d,detalhe=excluir_relatorios_cli(files,23,dict(self.menus)[23])
        self.logm(detalhe); return True
    def op24(self): self.root.destroy()
class AppCLI(App):
    def __init__(self):
        self.menus=[(1, 'Separar todas as paginas'), (2, 'Separar intervalo de paginas'), (3, 'Extrair uma pagina'), (4, 'Extrair paginas pares'), (5, 'Extrair paginas impares'), (6, 'Extrair texto e criar PDF'), (7, 'Extrair imagens e criar PDF'), (8, 'Ajustar contraste (uma pagina)'), (9, 'Ajustar contraste (intervalo)'), (10, 'Mudar texto (uma pagina)'), (11, 'Adicionar pagina ANTES de outra'), (12, 'Adicionar pagina APOS outra'), (13, 'Deletar uma pagina'), (14, 'Deletar intervalo de paginas'), (15, 'Visualizar uma pagina'), (16, 'Visualizar intervalo de paginas'), (17, 'Juntar 2 PDFs em 1'), (18, 'Ler relatorios (abrir formatos)'), (19, 'Converter PDF em .DOC'), (20, 'Criar PDF com senha'), (21, 'Abrir DOCUMENTACAO do programa'), (22, 'Deletar relatorio'), (23, 'Deletar todos os relatorios'), (24, 'SAIR')]
        self.history_selected=None; self._exec_n=0; self.sair=False
    def _entrada(self,mensagem,padrao=None,secreto=False):
        import getpass
        try:
            pergunta=mensagem+(" ["+str(padrao)+"]" if padrao is not None and not secreto else "")+" (q cancela): "
            valor=getpass.getpass(pergunta) if secreto else input(pergunta)
        except (EOFError,KeyboardInterrupt): raise OperacaoCancelada()
        if valor.strip().lower()=="q": raise OperacaoCancelada()
        return str(padrao) if valor=="" and padrao is not None else valor
    def pick(self,t="Escolher PDF"):
        while True:
            p=Path(self._entrada(t+" — caminho do PDF")).expanduser().resolve()
            if p.is_file() and p.suffix.lower()==".pdf":
                CURRENT.setdefault("origens",[]).append(str(p)); return p
            print("PDF inexistente ou invalido.")
    def askint(self,t,p,df=1):
        while True:
            try:
                v=int(self._entrada(t+" — "+p,df))
                if v>0:
                    CURRENT.setdefault("parametros",[]).append({"campo":p,"valor":v}); return v
            except ValueError: pass
            print("Informe um numero inteiro positivo.")
    def askstr(self,t,p,df=""): return self._entrada(t+" — "+p,df)
    def _popup_entrada(self,t,p,inicial="",senha=False,numerico=False):
        return self.askint(t,p,int(inicial or 1)) if numerico else self._entrada(t+" — "+p,inicial,secreto=senha)
    def _popup_confirmar(self,t,p): return self._entrada(t+" — "+p+" [s/N]","n").lower() in ("s","sim")
    def _popup_aviso(self,t,p): print(t+": "+p)
    def perguntar_destino(self,n):
        base=find_desktop()
        p=base if n in (19,20) else Path(self._entrada("Pasta base de saida",base)).expanduser().resolve()
        if not p.is_dir(): raise ValueError("Pasta base inexistente.")
        prefixo_txt=self._entrada("Prefixo do nome (vazio = padrao)","")
        CURRENT["custom_dir"]=str(p);CURRENT["custom_prefix"]=prefixo_txt or None
        return True
    def _popup_escolher_da_lista(self,t,m,itens):
        print(t)
        for i,(rot,v) in enumerate(itens,1): print(f"{i:02d} - {rot}")
        while True:
            i=self.askint(t,"Numero",1)
            if i<=len(itens): return itens[i-1][1]
            print("Numero fora da lista.")
    def _popup_relatorios(self,itens): return self._popup_escolher_da_lista("Ler relatorios","",itens)
    def refresh_history(self,preferred=None,render=True):
        paths=listar_relatorios()
        if not paths: self.history_selected=None; return
        p=Path(preferred or self.history_selected or paths[0])
        if p not in paths: p=paths[0]
        try: registro=ler_execucao(p)
        except (OSError,ValueError,TypeError): return
        self.history_selected=p; LAST_EXEC.update(registro)
        if render:
            print(f'{registro["menu"]:02d} - {registro["op"]} | {registro["data"]}')
            print("Pasta: "+registro["dest"])
            for f in registro["arquivos"]: print("  "+f)
            for f in registro["relatorios"]: print("  "+f)
    def abrir_relatorio(self,ext):
        if not self.history_selected: return
        p=self.history_selected.with_suffix("."+ext)
        if p.is_file(): abrir_seguro(p)
        else: print("Relatorio indisponivel: "+str(p))
    def op18(self):
        itens=[]
        for p in listar_relatorios():
            try: m=ler_execucao(p); itens.append((f'{m["data"]} | {m["op"]}',p))
            except (OSError,ValueError,TypeError): pass
        if not itens: print("Nenhum relatorio."); return
        p=self._popup_relatorios(itens)
        self.refresh_history(preferred=p)
        while True:
            ext=self._entrada("Formato JSON / HTML / CSV / TXT","txt").lower()
            if ext in ("json","html","csv","txt"): self.abrir_relatorio(ext); return
            print("Formato invalido.")
    def atualizar_resumo_saida(self): pass
    def logm(self,s,tag=None): print(s)
    def painel_msg(self,titulo,campos):
        print(titulo)
        for k,v in campos: print(f"{k}: {v}")
    def _retornar_menu(self): print("Retornando ao menu principal.")
    def op24(self): self.sair=True
    def iniciar(self):
        print(PROG+" — modo CLI")
        if not sys.stdin.isatty():
            print("Console nao interativo. Execute o launcher em um terminal/SSH com TTY.")
            return
        while not self.sair:
            print("\n"+PROG)
            for n,t in self.menus: print(f"{n:02d} - {t}")
            try: n=int(self._entrada("Opcao"))
            except OperacaoCancelada: break
            except ValueError: continue
            if n==0: break
            if 1<=n<=24: self.execute(n)
def iniciar_programa():
    global GRAFICO_INVALIDO
    if "--cli" not in sys.argv and ambiente_grafico() and tk is not None:
        try: root=tk.Tk()
        except tk.TclError:
            if not os.environ.get("WAYLAND_DISPLAY"): GRAFICO_INVALIDO=True
        else: App(root); root.mainloop(); return
    AppCLI().iniciar()
if __name__=="__main__":
    iniciar_programa()
PYEOF
python3 -I -c 'import sys; p=sys.argv[1]; compile(open(p,"rb").read(),p,"exec")' "$APP_STAGE" || { echo "Sintaxe invalida: instalacao anterior mantida."; exit 1; }
chmod 700 "$APP_STAGE" && mv -f -- "$APP_STAGE" "$APP_DIR/app.py" || exit 1
APP_STAGE=""
echo "      Programa criado e compilado: $APP_DIR/app.py"
wc -l "$APP_DIR/app.py"
echo "[5/5] Criando launcher + icone..."
APP_STAGE=$(mktemp "$APP_DIR/.launcher.XXXXXX") || exit 1
cat > "$APP_STAGE" <<'LAUNCHER'
#!/usr/bin/env bash
umask 077
unset PYTHONPATH PYTHONHOME
APP_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [ -L "$APP_DIR/erro.log" ]; then echo "Log inseguro." >&2; exit 1; fi
PY="$APP_DIR/venv/bin/python"; [ -x "$PY" ] || PY=python3
if [ "${1:-}" = "--cli" ] || [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] || [ -t 0 ]; then
  exec "$PY" -u "$APP_DIR/app.py" "$@"
fi
exec "$PY" -u "$APP_DIR/app.py" "$@" >>"$APP_DIR/erro.log" 2>&1
LAUNCHER
bash -n "$APP_STAGE" && chmod 700 "$APP_STAGE" && mv -f -- "$APP_STAGE" "$APP_DIR/abrir.sh" || exit 1
APP_STAGE=""
python3 - "$APP_DIR/pdf-easy.png" <<'PY' 2>/dev/null || true
import sys
try:
    from PIL import Image, ImageDraw
    im=Image.new("RGB",(256,256),"#0f1115"); d=ImageDraw.Draw(im); d.ellipse([20,20,236,236],fill="#e8b400"); d.text((58,105),"PDF",fill="#111111"); im.save(sys.argv[1])
except Exception: pass
PY
ICON="$APP_DIR/pdf-easy.png"; [ -f "$ICON" ] || ICON="application-pdf"
DESKTOP_DIR="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
if [ -z "$DESKTOP_DIR" ] || [ ! -d "$DESKTOP_DIR" ]; then DESKTOP_DIR=""; fi
for c in "$HOME/Área de trabalho" "$HOME/Área de Trabalho" "$HOME/Area de trabalho" "$HOME/Desktop" "$HOME/desktop"; do
  if [ -z "$DESKTOP_DIR" ] && [ -d "$c" ]; then DESKTOP_DIR="$c"; fi
done
[ -z "$DESKTOP_DIR" ] && DESKTOP_DIR="$HOME/Desktop"
if [ "$AMBIENTE_GRAFICO" -eq 1 ]; then
mkdir -p -- "$DESKTOP_DIR"
if [ -L "$DESKTOP_DIR/PDF-Easy.desktop" ]; then
  echo "Icone existente e link simbolico; mantido sem alteracao."
elif [ -f "$DESKTOP_DIR/PDF-Easy.desktop" ]; then
  echo "Icone ja existe, mantido como esta (nao recriado)."
else
cat > "$DESKTOP_DIR/PDF-Easy.desktop" <<EOF
[Desktop Entry]
Type=Application
Version=1.0.0
Name=PDF Easy Desktop
Comment=PDF Easy Desktop - Everaldo Costa Silva - Licenca MIT
Exec=bash "$APP_DIR/abrir.sh"
Icon=$ICON
Terminal=false
Categories=Office;Graphics;Utility;
StartupNotify=true
EOF
fi
if [ -f "$DESKTOP_DIR/PDF-Easy.desktop" ] && [ ! -L "$DESKTOP_DIR/PDF-Easy.desktop" ]; then chmod u+x "$DESKTOP_DIR/PDF-Easy.desktop"; fi
fi
echo "=== INSTALACAO CONCLUIDA ==="
echo "Programa: $APP_DIR/app.py"
echo "Launcher: $APP_DIR/abrir.sh"
if [ "$AMBIENTE_GRAFICO" -eq 1 ]; then
  echo "Icone: $DESKTOP_DIR/PDF-Easy.desktop"
fi
echo "Modo terminal: bash $APP_DIR/abrir.sh --cli"
echo "=== ABRINDO O PROGRAMA AGORA, AUTOMATICAMENTE ==="
"$PYX" "$APP_DIR/app.py" "$@"
