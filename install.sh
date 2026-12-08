#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# LCD35 drivers - https://github.com/andrestlm/LCD35-drivers
# install.sh - Instala la pantalla 3,5" SPI (ILI9486 + XPT2046, "MHS35")
# en Raspberry Pi OS o Kali Linux (pensado para Raspberry Pi 5).
#
# Uso:  sudo ./install.sh [opciones]
#   -r, --rotate N     0 | 90 | 180 | 270   (por defecto 90, horizontal)
#   -s, --speed HZ     frecuencia SPI (por defecto la del overlay, 115 MHz)
#   -o, --overlay RUTA usa el overlay de una copia local: el fichero
#                      mhs35-overlay.dtb o la carpeta de goodtft/LCD-show
#       --solo-kernel  solo activa el driver (sin tocar el escritorio X11)
#       --consola      muestra también la consola de texto en la pantalla
#   -n, --dry-run      enseña lo que haría sin cambiar nada
#   -y, --si           no pregunta confirmación
#   -h, --help
#
# A diferencia de los scripts originales (LCD-show), este instalador:
#   - NO sustituye config.txt ni cmdline.txt: solo añade/quita un bloque marcado
#   - hace copia de seguridad de todo lo que toca en /var/backups/lcd35/
#   - no incluye el overlay de goodtft (no tiene licencia publicada): lo toma de
#     tu copia de LCD-show o lo descarga del repositorio original de goodtft
#   - no reinicia solo, y se puede deshacer con ./uninstall.sh

set -euo pipefail
SRC="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=lib/common.sh
. "$SRC/lib/common.sh"

ROTATE=90; SPEED=""; OVERLAY_ARG=""; SOLO_KERNEL=0; CONSOLA=0; YES=0
while [ $# -gt 0 ]; do
    case "$1" in
        -r|--rotate) ROTATE="${2:-}"; shift 2 ;;
        -s|--speed)  SPEED="${2:-}"; shift 2 ;;
        -o|--overlay) OVERLAY_ARG="${2:-}"; shift 2 ;;
        --solo-kernel) SOLO_KERNEL=1; shift ;;
        --consola) CONSOLA=1; shift ;;
        -n|--dry-run) DRY_RUN=1; shift ;;
        -y|--si|--yes) YES=1; shift ;;
        -h|--help) sed -n '4,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) die "Opción desconocida: $1 (usa --help)" ;;
    esac
done
case "$ROTATE" in 0|90|180|270) ;; *) die "La rotación debe ser 0, 90, 180 o 270" ;; esac
if [ -n "$SPEED" ] && ! [[ "$SPEED" =~ ^[0-9]+$ ]]; then die "--speed debe ser un número en Hz"; fi
export DRY_RUN

[ "$DRY_RUN" = "1" ] || need_root
detect_system

echo "== Instalador lcd35 $LCD35_VERSION =="
print_system
echo "  Rotación:       $ROTATE"
echo "  Velocidad SPI:  ${SPEED:-por defecto (115 MHz)}"
echo "  Escritorio:     $([ $SOLO_KERNEL = 1 ] && echo 'no se toca' || echo 'X11 en la pantalla de 3,5"')"
echo

[ -n "$BOOT_DIR" ] || die "No encuentro config.txt ni en /boot/firmware ni en /boot."
[ "$PI_GEN" != 0 ] || c_warn "No parece una Raspberry Pi ($PI_MODEL). Sigo, pero puede no funcionar."
case "$OS_FAMILY" in pios|kali) ;; *) c_warn "Sistema no probado ($OS_NAME). Sigo con la configuración genérica." ;; esac

# ¿Restos de goodtft/LCD-show?
if [ -f "$CONFIG_TXT" ] && grep -Eq '^[[:space:]]*dtoverlay=(mhs35|tft35a|waveshare35)' "$CONFIG_TXT" \
   && ! grep -qF "$LCD35_MARK_BEGIN" "$CONFIG_TXT"; then
    c_warn "config.txt ya tiene un dtoverlay de pantalla SPI fuera de nuestro bloque"
    c_warn "(probablemente de LCD-show). Coméntalo o restaura tu config.txt antes de seguir:"
    grep -nE '^[[:space:]]*dtoverlay=(mhs35|tft35a|waveshare35)' "$CONFIG_TXT" >&2 || true
    [ "$YES" = 1 ] || die "Instalación cancelada para no duplicar el driver."
fi
if [ -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf ]; then
    c_warn "Existe /usr/share/X11/xorg.conf.d/99-fbturbo.conf (de LCD-show). Se moverá a la copia de seguridad."
fi

# Comprobar que el kernel trae los módulos
KVER="$(uname -r)"
for m in fb_ili9486 ads7846; do
    if ! modinfo "$m" >/dev/null 2>&1; then
        c_warn "El kernel $KVER no tiene el módulo '$m'. Sin él la pantalla no funcionará."
        c_warn "En Kali usa el kernel de Raspberry Pi (paquete kalipi-kernel o linux-image-rpi-2712)."
    fi
done

if [ "$YES" != 1 ] && [ "$DRY_RUN" != 1 ]; then
    read -r -p "¿Continuar con la instalación? [s/N] " r
    case "$r" in s|S|si|SI|sí|y|Y) ;; *) echo "Cancelado."; exit 0 ;; esac
fi

# 1) Copias de seguridad
c_info "Haciendo copias de seguridad..."
backup_file "$CONFIG_TXT"
backup_file "$CMDLINE_TXT"
backup_file "$LCD35_XORG"
backup_file "$LCD35_TOUCH"
backup_file /usr/share/X11/xorg.conf.d/99-fbturbo.conf
backup_file /etc/X11/xorg.conf.d/99-calibration.conf
backup_file /etc/X11/xorg.conf.d/40-libinput.conf
[ -n "$BACKUP_DIR" ] && state_set ULTIMA_COPIA "$BACKUP_DIR"

# 2) Overlay (de la copia local, del sistema o descargado de goodtft)
OVL_TMP="$(mktemp)"; trap 'rm -f "$OVL_TMP"' EXIT
if ! obtain_overlay "$OVERLAY_ARG" "$OVL_TMP"; then
    die "No he podido conseguir el overlay. Descarga goodtft/LCD-show y usa: sudo bash install.sh --overlay RUTA/LCD-show"
fi
if [ "$OVERLAY_MD5_OK" != 1 ]; then
    c_warn "El overlay no coincide con la versión conocida de goodtft (puede que la hayan actualizado)."
    if [ "$YES" != 1 ] && [ "$DRY_RUN" != 1 ]; then
        read -r -p "¿Usarlo igualmente? [s/N] " r
        case "$r" in s|S|si|SI|sí|y|Y) ;; *) die "Cancelado." ;; esac
    fi
fi
c_info "Instalando overlay en $OVERLAYS_DIR/mhs35.dtbo"
run mkdir -p "$OVERLAYS_DIR"
if [ -f "$OVERLAYS_DIR/mhs35.dtbo" ] && ! cmp -s "$OVL_TMP" "$OVERLAYS_DIR/mhs35.dtbo"; then
    backup_file "$OVERLAYS_DIR/mhs35.dtbo"
fi
run install -m 0644 "$OVL_TMP" "$OVERLAYS_DIR/mhs35.dtbo"

# 3) config.txt
c_info "Añadiendo bloque lcd35 a $CONFIG_TXT"
config_write_block "$ROTATE" "$SPEED"

# 4) Consola en la pantalla (opcional)
if [ "$CONSOLA" = 1 ] && [ -f "$CMDLINE_TXT" ]; then
    c_info "Activando consola de texto en la pantalla (fbcon=map:1)"
    if ! grep -q 'fbcon=map:' "$CMDLINE_TXT"; then
        run sed -i '1 s/$/ fbcon=map:1/' "$CMDLINE_TXT"
        state_set CONSOLA 1
    fi
fi

# 5) Escritorio X11
state_set ROTACION "$ROTATE"
state_set VELOCIDAD "${SPEED:-}"
state_set BOOT_DIR "$BOOT_DIR"
state_set SISTEMA "$OS_FAMILY"
if [ "$SOLO_KERNEL" = 0 ]; then
    if ! dpkg -s xserver-xorg-video-fbdev >/dev/null 2>&1; then
        c_info "Instalando xserver-xorg-video-fbdev (driver X11 para framebuffer)..."
        run apt-get install -y xserver-xorg-video-fbdev || c_warn "No se pudo instalar. Hazlo a mano: sudo apt install xserver-xorg-video-fbdev"
    fi
    # Restos de LCD-show que chocan con lo nuestro
    if [ -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf ]; then
        run rm -f /usr/share/X11/xorg.conf.d/99-fbturbo.conf
    fi
    for f in /etc/X11/xorg.conf.d/99-calibration.conf /etc/X11/xorg.conf.d/40-libinput.conf; do
        [ -f "$f" ] && run rm -f "$f"
    done
    write_udev_rule
    write_xorg_conf
    write_dm_dropin "$DM"
    write_touch_conf "$ROTATE"
    state_set ESCRITORIO lcd

    # Raspberry Pi OS: el escritorio por defecto es Wayland, que no sabe usar
    # pantallas fbtft. Cambiamos a X11 (se puede deshacer con raspi-config).
    if [ "$OS_FAMILY" = "pios" ] && command -v raspi-config >/dev/null 2>&1; then
        c_info "Cambiando el escritorio de Raspberry Pi OS a X11 (raspi-config)..."
        run raspi-config nonint do_wayland W1 || c_warn "No se pudo cambiar a X11; hazlo en raspi-config > Advanced > Wayland > X11"
        state_set CAMBIADO_A_X11 1
    fi
    if [ "$DM" = "gdm3" ]; then
        c_warn "Usas GDM: desactiva Wayland en /etc/gdm3/daemon.conf (WaylandEnable=false)."
    fi
fi

# 6) Herramienta lcd35
c_info "Instalando el comando 'lcd35' en $LCD35_BIN"
run mkdir -p "$LCD35_LIB"
run install -m 0644 "$SRC/lib/common.sh" "$LCD35_LIB/common.sh"
run install -m 0755 "$SRC/tools/lcd35" "$LCD35_BIN"
run install -m 0755 "$SRC/uninstall.sh" "$LCD35_LIB/uninstall.sh"
if [ ! -e "$LCD35_BIN_LINK" ] || [ "$(readlink -f "$LCD35_BIN_LINK")" = "$LCD35_BIN" ]; then
    run ln -sfn "$LCD35_BIN" "$LCD35_BIN_LINK"
fi

# 7) Panel gráfico (menú Configuración)
if [ "$SOLO_KERNEL" = 0 ]; then
    c_info "Instalando el panel gráfico 'Pantalla LCD 3,5\"'"
    if ! command -v zenity >/dev/null 2>&1; then
        run apt-get install -y zenity || c_warn "No se pudo instalar zenity; el panel no funcionará sin él."
    fi
    if ! command -v pkexec >/dev/null 2>&1; then
        run apt-get install -y pkexec || run apt-get install -y policykit-1 || c_warn "Sin pkexec el panel no podrá hacer cambios que necesitan permisos."
    fi
    run install -m 0755 "$SRC/tools/lcd35-panel" "$LCD35_PANEL"
    run install -m 0644 "$SRC/desktop/lcd35-panel.desktop" "$LCD35_DESKTOP"
    run mkdir -p "$(dirname "$LCD35_POLKIT")"
    run install -m 0644 "$SRC/desktop/io.github.andrestlm.lcd35.policy" "$LCD35_POLKIT"
fi
state_set INSTALADO "$(date -Iseconds)"

echo
c_ok "Instalación terminada."
[ -n "$BACKUP_DIR" ] && echo "   Copias de seguridad en: $BACKUP_DIR"
echo "   Reinicia para aplicar:  sudo reboot"
echo "   Después, comprueba con: lcd35 status"
