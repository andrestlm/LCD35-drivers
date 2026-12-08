# LCD35 drivers

Instalador limpio, seguro y reversible para las pantallas táctiles de **3,5" SPI
(ILI9486 + XPT2046)** en **Raspberry Pi 5** (y Pi 3/4), con **Raspberry Pi OS** y
**Kali Linux ARM**.

> **English summary:** clean, reversible installer for the common 3.5" SPI
> ILI9486/XPT2046 touchscreen ("MHS-3.5inch RPi Display", goodtft `MHS35`) on
> Raspberry Pi 5 with Raspberry Pi OS or Kali Linux. It never overwrites
> `config.txt`/`cmdline.txt`, backs up everything, and ships an `lcd35` tool for
> rotation (display + touch), blanking and HDMI/LCD switching. Docs in Spanish.

## ¿Es mi pantalla?

Probablemente sí si es una pantalla de 3,5" que se pincha en los 26 primeros
pines del GPIO, con resolución 480×320 y táctil resistivo, y el fabricante te
manda a instalar `MHS35-show` o `LCD35-show` de goodtft/lcdwiki (muchas vienen
en cajas para Raspberry Pi 5 con ventilador). Datos técnicos:

| Dato | Valor |
|---|---|
| Controlador LCD | ILI9486 (driver del kernel `fb_ili9486`, fbtft) |
| Táctil | XPT2046 resistivo (driver del kernel `ads7846`) |
| Resolución | 480×320 (horizontal) / 320×480 (vertical) |
| Bus | SPI0 (CE0 pantalla, CE1 táctil) |
| Pines BCM | GPIO24 = DC, GPIO25 = RESET, GPIO17 = interrupción táctil |
| Retroiluminación | Siempre encendida (no va a ningún GPIO) |

## ¿Por qué no usar `MHS35-show` de goodtft?

Los scripts originales (`goodtft/LCD-show` y `lcdwiki/LCD-show-kali`):

- **sustituyen tu `config.txt` entero** por una plantilla suya (pierdes tus
  ajustes) y añaden líneas `hdmi_*` que en la Pi 5 no sirven;
- en Kali **sustituyen también `cmdline.txt`**, que contiene el `root=` del
  sistema: si no coincide, la Pi no arranca;
- instalan paquetes `.deb` antiguos y compilan `fbcp`, que en la Pi 5 no funciona;
- **reinician solos** y no tienen desinstalador real.

Este paquete usa **el mismo overlay del fabricante** (`mhs35`), pero:

- solo **añade un bloque marcado** al final de `config.txt` y lo quita al desinstalar;
- hace **copia de seguridad** de todo lo que toca en `/var/backups/lcd35/<fecha>/`;
- detecta solo si el arranque está en `/boot/firmware` (Pi OS) o `/boot` (Kali);
- tiene **modo simulación** (`--dry-run`) para ver qué haría sin tocar nada;
- no reinicia por su cuenta;
- instala un comando `lcd35` para rotar, poner en negro, cambiar a HDMI, etc.

## Contenido

```
LCD35-drivers/
├── LICENSE                 GPL-2.0
├── CHANGELOG.md
├── install.sh              instalador
├── uninstall.sh            desinstalador
├── tools/lcd35             comando de gestión (se instala en /usr/local/sbin)
├── tools/lcd35-panel       panel gráfico (menú Configuración)
├── desktop/                entrada de menú y permiso polkit del panel
├── lib/common.sh           funciones compartidas
└── docs/
    └── overlay-mhs35.md    qué describe el overlay (pines, parámetros)
```

## Antes de empezar

1. **Haz una copia de la tarjeta SD** (imagen completa con Win32DiskImager,
   Raspberry Pi Imager o `dd`). El instalador es reversible, pero la copia es
   la red de seguridad de verdad.
2. Si ya ejecutaste `MHS35-show` o `LCD35-show`, restaura antes tu `config.txt`
   (o comenta su línea `dtoverlay=mhs35...`). El instalador lo detecta y avisa.
3. Conecta la pantalla con la Pi **apagada**, en los 26 primeros pines del
   GPIO (las "7 filas restantes" del manual quedan libres).

## Instalación

### 1. Descargar en la Pi

Con internet en la Pi:

```bash
git clone https://github.com/andrestlm/LCD35-drivers.git
cd LCD35-drivers
```

Sin internet en la Pi, descarga el ZIP desde GitHub (*Code → Download ZIP*) en
otro ordenador y pásalo:

- **Por red (scp)**: `scp -r LCD35-drivers usuario@IP_DE_LA_PI:~/`
  (en Windows funciona igual desde PowerShell).
- **Por USB**: copia la carpeta a un pendrive y de ahí a tu carpeta personal.
- **Desde la tarjeta SD**: la partición de arranque (`bootfs`) se ve desde
  Windows/Mac; copia ahí la carpeta y en la Pi estará en `/boot/firmware/` (o
  `/boot/`). Muévela a tu home antes de instalar.

> Si la carpeta ha pasado por Windows, puede perder los permisos de ejecución;
> por eso los comandos de abajo usan `bash install.sh`. Si ves errores con
> `$'\r'`, el fichero se guardó con finales de línea de Windows:
> `sed -i 's/\r$//' install.sh uninstall.sh tools/lcd35 lib/common.sh`

### 2. El overlay del fabricante

Este repositorio **no incluye** el overlay `mhs35` porque goodtft no publica
licencia para sus ficheros. El instalador lo consigue así, por orden:

1. Si le pasas `--overlay RUTA`, lo toma de ahí. `RUTA` puede ser el fichero
   `mhs35-overlay.dtb` o la carpeta de [goodtft/LCD-show](https://github.com/goodtft/LCD-show)
   descargada (útil si la Pi no tiene internet).
2. Si ya existe `overlays/mhs35.dtbo` en la partición de arranque, lo reutiliza.
3. Si no, lo descarga del repositorio original de goodtft.

En todos los casos comprueba que es un overlay válido y que coincide con la
versión conocida (MD5 `51d480cc3a6bc060c18da2a5b140dcb2`); si no coincide, avisa.

### 3. Simular y luego instalar

```bash
cd ~/LCD35-drivers
sudo bash install.sh --dry-run      # enseña lo que va a hacer, sin cambiar nada
sudo bash install.sh                # instala (horizontal, rotate=90)
# sin internet:  sudo bash install.sh --overlay ~/LCD-show
sudo reboot
```

Opciones del instalador:

| Opción | Qué hace |
|---|---|
| `-r 0\|90\|180\|270` | Rotación inicial (por defecto 90, horizontal) |
| `-s 32000000` | Velocidad SPI en Hz (bájala si ves basura o parpadeos) |
| `-o RUTA` | Overlay desde una copia local de LCD-show o del `.dtb` |
| `--solo-kernel` | Solo activa el driver, sin tocar el escritorio |
| `--consola` | Muestra también la consola de texto en la pantalla |
| `-n`, `--dry-run` | Simulación |
| `-y` | No pide confirmación |

### 4. Comprobar

```bash
lcd35 status         # módulos, framebuffer, táctil, escritorio, errores de Xorg...
lcd35 test           # pinta "nieve" de colores 3 segundos
```

## Panel gráfico

El instalador añade **"Pantalla LCD 3,5\""** al menú de aplicaciones, dentro de
**Configuración** (en Kali/Xfce también aparece en el *Gestor de
configuración*). Desde ahí puedes rotar (te ofrece reiniciar), poner en negro,
programar el negro automático, cambiar entre HDMI y la pantalla, calibrar el
táctil y ver el estado. Lo que necesita permisos te pide la contraseña con una
ventana. También se abre con `lcd35 panel`.

## Uso diario: el comando `lcd35`

No hace falta escribir `sudo`: las órdenes que lo necesitan piden la contraseña
solas.

| Orden | Qué hace |
|---|---|
| `lcd35 status` | Diagnóstico completo |
| `lcd35 rotate 0\|90\|180\|270 [--reiniciar]` | Gira imagen **y** táctil; se aplica al reiniciar |
| `lcd35 off` / `lcd35 on` | Pone la pantalla en negro / la recupera |
| `lcd35 timeout 60` | Negro automático tras 60 s sin uso (`0` = nunca) |
| `lcd35 hdmi` | El escritorio vuelve a salir por HDMI |
| `lcd35 lcd` | El escritorio vuelve a la pantalla de 3,5" |
| `lcd35 calibrate` | Calibrar el táctil con `xinput_calibrator` (experimental) |
| `lcd35 matrix "a b c d e f 0 0 1"` | Matriz de táctil a mano |
| `lcd35 uninstall` | Desinstala todo |

| `lcd35 panel` | Abre el panel gráfico |

**¿Por qué rotar necesita reiniciar?** El driver de la pantalla fija la
orientación al cargarse durante el arranque y no permite cambiarla en caliente.

Rotaciones: `90` y `270` son horizontales (480×320), `0` y `180` verticales
(320×480). Las matrices del táctil para cada rotación se han calculado a partir
de los valores de calibración oficiales de goodtft para esta pantalla
(`99-calibration.conf-mhs35-*`), pasados del driver antiguo `evdev` al actual
`libinput`.

### ¿Se puede apagar la pantalla?

**La luz de fondo no se puede apagar por software**: en esta placa la
retroiluminación va directa a la alimentación y no a un GPIO (el overlay solo
usa GPIO17, 24 y 25), y el driver `fb_ili9486` no implementa el apagado.
Lo que sí se puede hacer:

- `lcd35 off` → la imagen se queda **en negro** (con la luz encendida). Se
  recupera tocando la pantalla, con el ratón o con `lcd35 on`.
- `lcd35 timeout N` → lo mismo pero automático tras N segundos.
- `lcd35 hdmi` → el escritorio sale por HDMI y la pantalla deja de usarse.
- Para que la pantalla quede **apagada del todo** hay que quitarle la corriente
  (desconectarla con la Pi apagada) o hacer una modificación de hardware
  (un transistor en la línea del LED controlado por un GPIO libre).

## Cómo funciona por dentro

1. **Overlay** `mhs35.dtbo` en `overlays/` (ver `docs/overlay-mhs35.md`): describe en el *device tree* que en
   SPI0 hay un ILI9486 y un XPT2046. El kernel carga `fb_ili9486` (crea un
   framebuffer `/dev/fbN`) y `ads7846` (crea el dispositivo táctil).
2. **config.txt**: bloque con `dtparam=spi=on` y `dtoverlay=mhs35,rotate=N`.
3. **udev** (`/etc/udev/rules.d/99-lcd35.rules`): en la Pi 5 la salida HDMI
   también crea un framebuffer, así que el de la pantalla puede ser `fb0` o
   `fb1` según el arranque. La regla crea siempre el enlace `/dev/fb_lcd35`.
4. **Xorg** (`/etc/X11/xorg.conf.d/99-lcd35.conf`): el escritorio usa el driver
   `fbdev` sobre el `/dev/fbN` real de la pantalla (el driver fbdev de Xorg no
   acepta enlaces como `/dev/fb_lcd35`). Se actualiza solo en cada arranque. Como el driver se carga durante el arranque,
   un *drop-in* de systemd hace que el gestor gráfico (lightdm) espere hasta
   15 s a que aparezca la pantalla.
5. **Táctil** (`/etc/X11/xorg.conf.d/99-lcd35-touch.conf`): matriz de
   calibración de `libinput` según la rotación.
6. **Wayland vs X11**: los escritorios Wayland (labwc/Wayfire, por defecto en
   Raspberry Pi OS para la Pi 5) no saben usar pantallas fbtft, por eso el
   instalador cambia Pi OS a **X11** con `raspi-config`. Kali usa Xfce sobre X11,
   así que ahí no hace falta cambiar nada.

### Diferencias Raspberry Pi OS / Kali

| | Raspberry Pi OS | Kali Linux ARM |
|---|---|---|
| Arranque | `/boot/firmware/config.txt` | `/boot/config.txt` (o `/boot/firmware`) |
| Escritorio | Wayland → se cambia a X11 | Xfce en X11 (sin cambios) |
| Kernel con fbtft | Sí, de serie | Sí con el kernel de Raspberry Pi de Kali; el instalador y `lcd35 status` lo comprueban |

## Desinstalar

```bash
lcd35 uninstall               # o: sudo bash uninstall.sh
sudo reboot
```

Quita el bloque de `config.txt` (lo demás queda exactamente igual), los
ficheros de Xorg/udev y el comando `lcd35`. Las copias de seguridad de
`/var/backups/lcd35/` se conservan. Si quieres volver a Wayland en Pi OS:
`sudo raspi-config` → *Advanced Options* → *Wayland*.

## Problemas frecuentes

| Síntoma | Qué mirar |
|---|---|
| Pantalla en negro tras reiniciar (pero `lcd35 status` OK) | Prueba `lcd35 test`: si ves nieve, el hardware va bien y el problema es el escritorio. Mira `journalctl -b -u lightdm` y `grep EE /var/log/Xorg.0.log`. Prueba `sudo systemctl restart lightdm` |
| `sudo: lcd35: command not found` | Versión antigua: reinstala (ahora hay enlace en `/usr/bin`) o usa `lcd35` sin sudo |
| Pantalla blanca | El overlay no se cargó: `lcd35 status`, `dmesg \| grep -i -E 'fbtft\|ili9486\|spi'` |
| Imagen con basura o parpadeos | Baja la velocidad: `sudo bash install.sh -y -s 32000000` |
| El táctil va al revés | `lcd35 rotate` con la misma rotación, o `lcd35 calibrate` |
| El escritorio sale en HDMI | ¿Sesión Wayland? `echo $XDG_SESSION_TYPE` debe decir `x11` |
| No arranca el escritorio | Por SSH: `lcd35 hdmi` y revisa `/var/log/Xorg.0.log` |
| Módulo `fb_ili9486` no existe | El kernel no trae fbtft: en Kali usa el kernel de Raspberry Pi (`kalipi-kernel` o `linux-image-rpi-2712`) |

## Contribuir

Se aceptan *issues* y *pull requests*, sobre todo:

- pruebas en otros modelos de Pi o sistemas (indica modelo, SO y `lcd35 status`);
- matrices de táctil mejores para alguna rotación;
- otras pantallas SPI parecidas (MHS35B, MHS35 IPS, MPI3508...).

Antes de enviar cambios en los scripts, pruébalos con `--dry-run` y con
`shellcheck`.

## Licencia y créditos

- Todo el contenido de este repositorio es obra propia y se distribuye bajo
  **GPL-2.0** (ver `LICENSE`).
- El repositorio **no contiene ficheros de terceros**. El overlay `mhs35` es de
  [goodtft/LCD-show](https://github.com/goodtft/LCD-show) y el instalador lo
  obtiene de su fuente original (o de tu copia) en el momento de instalar.
- Las matrices de calibración del táctil se han calculado a partir de los
  valores de calibración publicados por goodtft para esta pantalla.
- Gracias a goodtft y lcdwiki por el driver original.
- Proyecto no oficial: no tiene relación con Raspberry Pi Ltd, OffSec (Kali)
  ni goodtft/lcdwiki.
