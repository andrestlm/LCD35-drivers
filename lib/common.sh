#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# LCD35 drivers - https://github.com/andrestlm/LCD35-drivers
# lib/common.sh - funciones compartidas por install.sh, uninstall.sh y lcd35
# Pantalla 3,5" SPI ILI9486 + XPT2046 (MHS35) en Raspberry Pi (probado para Pi 5)
# Sistemas: Raspberry Pi OS (Bookworm/Trixie) y Kali Linux ARM.

LCD35_VERSION="1.1.1"
LCD35_ETC="/etc/lcd35"
LCD35_STATE="$LCD35_ETC/estado.conf"
LCD35_BACKUPS="/var/backups/lcd35"
LCD35_MARK_BEGIN="# >>> lcd35 (no editar este bloque a mano: usa 'sudo lcd35 rotate') >>>"
LCD35_MARK_END="# <<< lcd35 <<<"
LCD35_XORG="/etc/X11/xorg.conf.d/99-lcd35.conf"
LCD35_XORG_OFF="/etc/X11/xorg.conf.d/99-lcd35.conf.desactivado"
LCD35_TOUCH="/etc/X11/xorg.conf.d/99-lcd35-touch.conf"
LCD35_UDEV="/etc/udev/rules.d/99-lcd35.rules"
LCD35_AUTOSTART="/etc/xdg/autostart/lcd35-blank.desktop"
LCD35_BIN="/usr/local/sbin/lcd35"
# Enlace en /usr/bin: sudo en Kali no busca en /usr/local/sbin (secure_path)
LCD35_BIN_LINK="/usr/bin/lcd35"
LCD35_PANEL="/usr/local/bin/lcd35-panel"
LCD35_DESKTOP="/usr/share/applications/lcd35-panel.desktop"
LCD35_POLKIT="/usr/share/polkit-1/actions/io.github.andrestlm.lcd35.policy"
LCD35_LIB="/usr/local/lib/lcd35"
LCD35_FBLINK="/dev/fb_lcd35"

# Overlay del fabricante (goodtft/LCD-show). No se redistribuye en este
# repositorio porque goodtft no publica licencia: se obtiene en la instalación.
LCD35_OVERLAY_URL="https://raw.githubusercontent.com/goodtft/LCD-show/master/usr/mhs35-overlay.dtb"
LCD35_OVERLAY_MD5="51d480cc3a6bc060c18da2a5b140dcb2"

DRY_RUN=${DRY_RUN:-0}

c_ok()   { printf '\033[32m[OK]\033[0m %s\n' "$*"; }
c_info() { printf '\033[36m[..]\033[0m %s\n' "$*"; }
c_warn() { printf '\033[33m[!!]\033[0m %s\n' "$*" >&2; }
c_err()  { printf '\033[31m[ERROR]\033[0m %s\n' "$*" >&2; }
die()    { c_err "$*"; exit 1; }

# Ejecuta un comando, o solo lo muestra si DRY_RUN=1
run() {
    if [ "$DRY_RUN" = "1" ]; then
        printf '   (simulación) %s\n' "$*"
    else
        "$@"
    fi
}

need_root() {
    [ "$(id -u)" -eq 0 ] || die "Ejecuta este comando con sudo."
}

# ---------- Detección del sistema ----------
detect_system() {
    OS_ID="desconocido"; OS_NAME="desconocido"
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        OS_ID="${ID:-desconocido}"; OS_NAME="${PRETTY_NAME:-$OS_ID}"
    fi
    case "$OS_ID" in
        kali) OS_FAMILY="kali" ;;
        raspbian|debian)
            if [ -f /etc/rpi-issue ] || command -v raspi-config >/dev/null 2>&1; then
                OS_FAMILY="pios"
            else
                OS_FAMILY="debian"
            fi ;;
        *) OS_FAMILY="otro" ;;
    esac

    PI_MODEL="$( (tr -d '\0' < /proc/device-tree/model) 2>/dev/null || echo desconocido)"
    case "$PI_MODEL" in
        *"Raspberry Pi 5"*|*"Compute Module 5"*|*"Raspberry Pi 500"*) PI_GEN=5 ;;
        *"Raspberry Pi 4"*|*"Raspberry Pi 400"*|*"Compute Module 4"*) PI_GEN=4 ;;
        *"Raspberry Pi 3"*) PI_GEN=3 ;;
        *"Raspberry Pi"*) PI_GEN=2 ;;
        *) PI_GEN=0 ;;
    esac

    # Partición de arranque: Pi OS Bookworm+ usa /boot/firmware; Kali y
    # sistemas antiguos usan /boot. Si /boot/config.txt es un enlace (lo crean
    # los scripts de goodtft), seguimos el enlace.
    if [ -f /boot/firmware/config.txt ]; then
        BOOT_DIR="/boot/firmware"
    elif [ -f /boot/config.txt ]; then
        BOOT_DIR="$(dirname "$(readlink -f /boot/config.txt)")"
    else
        BOOT_DIR=""
    fi
    CONFIG_TXT="${BOOT_DIR:+$BOOT_DIR/config.txt}"
    CMDLINE_TXT="${BOOT_DIR:+$BOOT_DIR/cmdline.txt}"
    OVERLAYS_DIR="${BOOT_DIR:+$BOOT_DIR/overlays}"

    # Escritorio: X11 o Wayland
    DM="ninguno"
    if systemctl is-enabled lightdm >/dev/null 2>&1; then DM="lightdm"
    elif systemctl is-enabled gdm3 >/dev/null 2>&1; then DM="gdm3"
    elif systemctl is-enabled sddm >/dev/null 2>&1; then DM="sddm"
    fi
}

print_system() {
    echo "  Sistema:        $OS_NAME ($OS_FAMILY)"
    echo "  Placa:          $PI_MODEL"
    echo "  Partición boot: ${BOOT_DIR:-NO ENCONTRADA}"
    echo "  Gestor gráfico: $DM"
}

# ---------- Estado guardado ----------
state_get() { # clave
    [ -f "$LCD35_STATE" ] && sed -n "s/^$1=//p" "$LCD35_STATE" | tail -n1
}
state_set() { # clave valor
    [ "$DRY_RUN" = "1" ] && { echo "   (simulación) estado: $1=$2"; return; }
    mkdir -p "$LCD35_ETC"
    touch "$LCD35_STATE"
    if grep -q "^$1=" "$LCD35_STATE"; then
        sed -i "s|^$1=.*|$1=$2|" "$LCD35_STATE"
    else
        echo "$1=$2" >> "$LCD35_STATE"
    fi
}

# ---------- Copias de seguridad ----------
BACKUP_DIR=""
backup_file() { # ruta
    local f="$1"
    [ -e "$f" ] || return 0
    if [ -z "$BACKUP_DIR" ]; then
        BACKUP_DIR="$LCD35_BACKUPS/$(date +%Y%m%d-%H%M%S)"
        run mkdir -p "$BACKUP_DIR"
    fi
    run cp -a --parents "$f" "$BACKUP_DIR/"
    c_info "Copia de seguridad: $f -> $BACKUP_DIR$f"
}

# ---------- Overlay ----------
# obtain_overlay ARG DESTINO
#   ARG vacío -> reutiliza $OVERLAYS_DIR/mhs35.dtbo si existe, si no lo descarga
#   ARG fichero -> lo usa; ARG carpeta -> busca mhs35-overlay.dtb dentro
# Deja OVERLAY_MD5_OK=1 si coincide con la versión conocida de goodtft.
obtain_overlay() {
    local arg="$1" dst="$2" src=""
    OVERLAY_MD5_OK=0
    if [ -n "$arg" ]; then
        if [ -d "$arg" ]; then
            src="$(find "$arg" -maxdepth 4 -type f -name 'mhs35-overlay.dtb' 2>/dev/null | head -n1)"
            [ -n "$src" ] || { c_err "No encuentro mhs35-overlay.dtb dentro de $arg"; return 1; }
        elif [ -f "$arg" ]; then
            src="$arg"
        else
            c_err "No existe: $arg"; return 1
        fi
        c_info "Overlay tomado de: $src"
        cp -f "$src" "$dst"
    elif [ -n "$OVERLAYS_DIR" ] && [ -f "$OVERLAYS_DIR/mhs35.dtbo" ]; then
        c_info "Reutilizando el overlay ya instalado: $OVERLAYS_DIR/mhs35.dtbo"
        cp -f "$OVERLAYS_DIR/mhs35.dtbo" "$dst"
    else
        c_info "Descargando el overlay de goodtft: $LCD35_OVERLAY_URL"
        if command -v curl >/dev/null 2>&1; then
            curl -fsSL --max-time 30 -o "$dst" "$LCD35_OVERLAY_URL" || { c_err "Fallo al descargar (¿hay internet?)"; return 1; }
        elif command -v wget >/dev/null 2>&1; then
            wget -q -T 30 -O "$dst" "$LCD35_OVERLAY_URL" || { c_err "Fallo al descargar (¿hay internet?)"; return 1; }
        else
            c_err "No hay curl ni wget para descargar"; return 1
        fi
    fi
    # Comprobar que es un device tree (cabecera d00dfeed)
    if [ "$(head -c4 "$dst" | od -An -tx1 | tr -d ' \n')" != "d00dfeed" ]; then
        c_err "El fichero no es un overlay válido (.dtb/.dtbo)"; return 1
    fi
    if [ "$(md5sum "$dst" | cut -d' ' -f1)" = "$LCD35_OVERLAY_MD5" ]; then
        OVERLAY_MD5_OK=1
    fi
    return 0
}

# ---------- config.txt ----------
# Quita nuestro bloque (si existe) de config.txt
config_remove_block() {
    [ -f "$CONFIG_TXT" ] || return 0
    grep -qF "$LCD35_MARK_BEGIN" "$CONFIG_TXT" || return 0
    if [ "$DRY_RUN" = "1" ]; then
        echo "   (simulación) quitar bloque lcd35 de $CONFIG_TXT"; return
    fi
    local tmp; tmp="$(mktemp)"
    awk -v b="$LCD35_MARK_BEGIN" -v e="$LCD35_MARK_END" '
        $0==b {skip=1; next}
        $0==e {skip=0; next}
        !skip {print}' "$CONFIG_TXT" > "$tmp"
    # quitar línea en blanco final sobrante
    sed -i -e :a -e '/^\n*$/{$d;N;ba' -e '}' "$tmp"
    cat "$tmp" > "$CONFIG_TXT"; rm -f "$tmp"
}

# Escribe nuestro bloque al final de config.txt (dentro de [all])
config_write_block() { # rotate speed
    local rot="$1" speed="$2" extra=""
    [ -n "$speed" ] && extra=",speed=$speed"
    config_remove_block
    if [ "$DRY_RUN" = "1" ]; then
        echo "   (simulación) añadir a $CONFIG_TXT: dtparam=spi=on / dtoverlay=mhs35,rotate=$rot$extra"; return
    fi
    {
        echo ""
        echo "$LCD35_MARK_BEGIN"
        echo "[all]"
        echo "dtparam=spi=on"
        echo "dtoverlay=mhs35,rotate=$rot$extra"
        echo "$LCD35_MARK_END"
    } >> "$CONFIG_TXT"
}

# ---------- Táctil (X11 / libinput) ----------
# Matrices calculadas a partir de los valores de calibración oficiales de
# goodtft para la MHS35 (99-calibration.conf-mhs35-*). Ver README.
touch_matrix() { # rotación
    case "$1" in
        0)   echo "1.1337 0 -0.0742 0 1.1041 -0.0612 0 0 1" ;;
        90)  echo "0 -1.1041 1.0612 1.1337 0 -0.0742 0 0 1" ;;
        180) echo "-1.1337 0 1.0742 0 -1.1041 1.0612 0 0 1" ;;
        270) echo "0 1.1041 -0.0612 -1.1337 0 1.0742 0 0 1" ;;
        *)   return 1 ;;
    esac
}

write_touch_conf() { # rotación [matriz personalizada]
    local rot="$1" m="${2:-}"
    [ -n "$m" ] || m="$(touch_matrix "$rot")" || die "Rotación no válida: $rot"
    if [ "$DRY_RUN" = "1" ]; then
        echo "   (simulación) escribir $LCD35_TOUCH con matriz: $m"; return
    fi
    mkdir -p /etc/X11/xorg.conf.d
    cat > "$LCD35_TOUCH" <<CONF
# Generado por lcd35 $LCD35_VERSION - táctil XPT2046 (ADS7846) - rotación $rot
# Para recalibrar: sudo lcd35 calibrate
Section "InputClass"
        Identifier      "lcd35 touchscreen"
        MatchProduct    "ADS7846 Touchscreen"
        MatchDevicePath "/dev/input/event*"
        Driver          "libinput"
        Option          "CalibrationMatrix" "$m"
EndSection
CONF
}

# ---------- Xorg en la pantalla SPI ----------
# OJO: el driver fbdev de Xorg NO acepta enlaces como /dev/fb_lcd35 (busca
# /sys/class/graphics/<nombre> y falla con "No devices detected"). Por eso se
# escribe el /dev/fbN real, y se actualiza en cada arranque (lcd35 sync-xorg,
# lanzado por el drop-in del gestor gráfico) por si cambia de número.
write_xorg_conf() { # [fichero destino]
    local dst="${1:-$LCD35_XORG}" fb
    fb="$(find_lcd_fb || true)"
    if [ -z "$fb" ]; then
        if [ -e "$LCD35_FBLINK" ]; then fb="$(readlink -f "$LCD35_FBLINK")"; else fb="/dev/fb0"; fi
    fi
    if [ "$DRY_RUN" = "1" ]; then
        echo "   (simulación) escribir $dst (Xorg -> $fb)"; return
    fi
    mkdir -p /etc/X11/xorg.conf.d
    cat > "$dst" <<CONF
# Generado por lcd35 $LCD35_VERSION
# Hace que el escritorio X11 salga por la pantalla SPI de 3,5".
# $fb es el framebuffer del driver fb_ili9486; se actualiza solo en cada
# arranque (lcd35 sync-xorg) por si cambia de número.
# Para volver a HDMI: lcd35 hdmi
Section "Device"
        Identifier      "lcd35"
        Driver          "fbdev"
        Option          "fbdev" "$fb"
        Option          "SwapbuffersWait" "true"
EndSection

Section "Screen"
        Identifier      "lcd35-screen"
        Device          "lcd35"
EndSection

Section "ServerLayout"
        Identifier      "lcd35-layout"
        Screen          "lcd35-screen"
EndSection
CONF
}

write_udev_rule() {
    if [ "$DRY_RUN" = "1" ]; then
        echo "   (simulación) escribir $LCD35_UDEV"; return
    fi
    cat > "$LCD35_UDEV" <<'RULE'
# Generado por lcd35: nombre fijo para el framebuffer de la pantalla SPI
SUBSYSTEM=="graphics", KERNEL=="fb[0-9]*", ATTR{name}=="fb_ili9486", SYMLINK+="fb_lcd35", GROUP="video", MODE="0660", TAG+="systemd"
RULE
}

# El driver de la pantalla es un módulo que se carga durante el arranque y a
# veces el escritorio (lightdm) arranca antes: Xorg no encuentra /dev/fb_lcd35
# y la pantalla se queda en negro. Este "drop-in" hace que el gestor gráfico
# espere hasta 15 s a que aparezca la pantalla (si no aparece, arranca igual).
dm_dropin_path() { # gestor
    echo "/etc/systemd/system/$1.service.d/lcd35.conf"
}
write_dm_dropin() { # gestor
    local dm="$1" f
    [ -n "$dm" ] && [ "$dm" != "ninguno" ] || return 0
    f="$(dm_dropin_path "$dm")"
    if [ "$DRY_RUN" = "1" ]; then echo "   (simulación) escribir $f"; return; fi
    mkdir -p "$(dirname "$f")"
    cat > "$f" <<'UNIT'
# Generado por lcd35: esperar a la pantalla SPI antes de arrancar el escritorio
[Service]
ExecStartPre=-/bin/sh -c 'i=0; while [ ! -e /dev/fb_lcd35 ] && [ $$i -lt 30 ]; do sleep 0.5; i=$$((i+1)); done'
ExecStartPre=-/usr/local/sbin/lcd35 sync-xorg
UNIT
    systemctl daemon-reload 2>/dev/null || true
}
remove_dm_dropins() {
    local f
    for f in /etc/systemd/system/*.service.d/lcd35.conf; do
        [ -f "$f" ] || continue
        run rm -f "$f"
        run rmdir "$(dirname "$f")" 2>/dev/null || true
    done
    [ "$DRY_RUN" = "1" ] || systemctl daemon-reload 2>/dev/null || true
}

# Devuelve /dev/fbN de la pantalla (vacío si no está cargada)
find_lcd_fb() {
    local d
    for d in /sys/class/graphics/fb*; do
        [ -r "$d/name" ] || continue
        if [ "$(cat "$d/name")" = "fb_ili9486" ]; then
            echo "/dev/$(basename "$d")"; return 0
        fi
    done
    return 1
}

# ---------- Ejecutar algo en la sesión gráfica del usuario ----------
# Busca el DISPLAY :0 y su XAUTHORITY para poder usar xset desde root/ssh.
x_run() {
    local disp=":0" user xauth
    if [ -n "${DISPLAY:-}" ] && [ "$(id -u)" -ne 0 ]; then
        "$@"; return
    fi
    user="$(who | awk '$NF ~ /\(:0\)/ || $2 ~ /^:0$/ {print $1; exit}')"
    [ -z "$user" ] && user="$(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $3}' | head -n1)"
    if [ -n "$user" ] && [ -f "/home/$user/.Xauthority" ]; then
        xauth="/home/$user/.Xauthority"
    elif [ -f /var/run/lightdm/root/:0 ]; then
        xauth="/var/run/lightdm/root/:0"
    fi
    if [ -n "$user" ] && [ "$(id -u)" -eq 0 ]; then
        sudo -u "$user" env DISPLAY="$disp" XAUTHORITY="${xauth:-/home/$user/.Xauthority}" "$@"
    else
        env DISPLAY="$disp" ${xauth:+XAUTHORITY="$xauth"} "$@"
    fi
}
