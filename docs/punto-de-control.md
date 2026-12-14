# Punto de control
<!-- PUNTO-DE-CONTROL -->
- Tarea actual: rama `feat/multimonitor` (14/12/2026). Cada monitor según su uso: Samsung 1920x1080 (izquierda) para terminales con Claude; Philips 1360x768 (derecha, primario) para Chrome y juegos; carpetas en los dos.
- Instalado en la PC de Marcos: solo la primera tanda (barra, lanzador y atajo por monitor), sin reiniciar todavía. Respaldo y vuelta atrás: `~/nebula-respaldo-20261214/volver-atras.sh`.
- Segunda tanda, hecha y **sin instalar**:
  - `placement.js`: terminales, navegador y juegos en su monitor; navegador en el escritorio 1 y juegos en el 2; carpetas donde se piden. Claves vacías por defecto.
  - `claude-attention.js`: resalta la terminal que espera.
  - `desktop-icons.js`: capa fija de iconos en el secundario, arrastre entre pantallas, «Pegar como acceso directo» y «Abrir Claude acá» (`bin/nebula-claude`).
  - Menú de ventana: «Mover al otro monitor».
  - Avisos durante un juego: GNOME ya los silencia con el primario en pantalla completa; solo se agregó el test.
- Gate: test-multimonitor 75/0 (Wayland con dos monitores y X11 con uno), sidebar-core 262/0, test-extension 50/0, reglas puras OK.
- Sin probar: dos monitores en X11 (Xvfb da uno solo). Se valida en la PC real.
- Próximo paso (con OK de Marcos):
  1. Instalar: extensión, `nebula-claude`, script de Archivos, claves de gsettings, accesos en `escritorios/lateral`, y retirar el icono provisorio (`~/.local/bin/icono-claude.py` y su autostart).
  2. Reiniciar y probar. Después PR y merge con CI en verde.
- Fuera del alcance de Claude: R-406 (branch protection), R-004 (reescribe historia: force-push y OK explícito, no tocar), VM limpia. Congeladas por D1: R-501/503/504 y KNOWN-05.
<!-- /PUNTO-DE-CONTROL -->
