# Cambios

## 1.1.0 - 2026-12-08
- Arreglado: Xorg fallaba con "No devices detected" (pantalla en negro) porque el
  driver fbdev no acepta el enlace `/dev/fb_lcd35`. Ahora se usa el `/dev/fbN`
  real y se actualiza en cada arranque (`lcd35 sync-xorg`).
- El gestor gráfico espera a que aparezca la pantalla antes de arrancar Xorg.
- Arreglado: `sudo lcd35` daba "command not found" en Kali (enlace en `/usr/bin`).
- Las órdenes que necesitan permisos piden la contraseña solas (sudo o pkexec).
- Panel gráfico «Pantalla LCD 3,5"» en el menú Configuración (zenity + polkit).
- `lcd35 rotate N --reiniciar`; `lcd35 status` muestra el estado de lightdm y
  los errores reales de Xorg.

## 1.0.0 - 2026-12-08
- Primera versión.
- Instalador y desinstalador reversibles para Raspberry Pi OS y Kali Linux (Pi 5).
- El overlay `mhs35` de goodtft no se incluye: el instalador lo descarga de su repositorio original o lo toma de una copia local (`--overlay`), y verifica su MD5.
- Comando `lcd35`: status, rotate, off/on, timeout, hdmi/lcd, test, calibrate, matrix, uninstall.
