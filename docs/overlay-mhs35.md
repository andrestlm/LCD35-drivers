# El overlay `mhs35`

El overlay no se incluye en este repositorio (ver *Licencia y créditos* en el
README). Este documento explica qué hace, para entender la instalación.

Un *device tree overlay* le dice al kernel qué hardware hay conectado y en qué
pines. El de goodtft (`usr/mhs35-overlay.dtb` en goodtft/LCD-show) declara:

| Dispositivo | Bus | Driver del kernel | Pines BCM |
|---|---|---|---|
| LCD ILI9486 | SPI0, CE0 | `fb_ili9486` (fbtft) | GPIO24 = DC, GPIO25 = RESET |
| Táctil XPT2046 | SPI0, CE1 | `ads7846` | GPIO17 = interrupción (PENIRQ) |

También desactiva los `spidev` de SPI0, porque los dos chip-select quedan
ocupados por la pantalla y el táctil.

## Parámetros

Se usan en `config.txt` así: `dtoverlay=mhs35,rotate=90,speed=32000000`

| Parámetro | Significado | Por defecto |
|---|---|---|
| `rotate` | 0, 90, 180, 270 | 90 |
| `speed` | Frecuencia SPI del LCD en Hz | 115000000 |
| `fps` | Refrescos por segundo | 30 |
| `bgr` | 1 = intercambia rojo y azul | 0 |
| `txbuflen` | Búfer de transmisión | 32768 |
| `debug` | Nivel de depuración de fbtft | 0 |
| `swapxy` | Intercambia X/Y del táctil en el kernel | no |

## Ver su contenido

Con `device-tree-compiler` instalado puedes descompilarlo en la Pi:

```bash
sudo apt install device-tree-compiler
dtc -I dtb -O dts /boot/firmware/overlays/mhs35.dtbo   # o /boot/overlays en Kali
```

## La retroiluminación

El overlay no declara ningún pin para el LED de fondo: en esta placa va
directo a la alimentación. Por eso no se puede apagar por software y
`lcd35 off` lo que hace es dejar la imagen en negro.
