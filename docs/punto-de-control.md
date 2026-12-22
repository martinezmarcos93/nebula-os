# Punto de control
<!-- PUNTO-DE-CONTROL -->
- Tarea actual: ninguna en curso. Multimonitor cerrado: integrado a `main` el 15/12/2026 (hora UTC) por el PR #8 (`243a2ec`, CI en verde; última corrida programada de `main` en verde el 21/12). Cada monitor según su uso: Samsung 1920x1080 (izquierda) para terminales con Claude; Philips 1360x768 (derecha, primario) para Chrome y juegos; carpetas en los dos.
- Instaladas las dos tandas en la PC de Marcos el 14/12. Validadas por Marcos en uso real («fue un éxito»); Dante's Inferno abrió en el Philips. Respaldo y vuelta atrás: `~/nebula-respaldo-20261214/volver-atras.sh` (conservarlo unos días).
- Inicio de sesión: GDM salía en el Samsung. Se instaló `/var/lib/gdm3/.config/monitors.xml` con `sudo ~/.local/bin/inicio-sesion-philips.sh` (fuera del repo; `deshacer` lo quita). Falta verlo al encender.
- Segunda tanda:
  - `placement.js`: terminales, navegador y juegos en su monitor; navegador en el escritorio 1 y juegos en el 2; carpetas donde se piden. Claves vacías por defecto.
  - `claude-attention.js`: resalta la terminal que espera.
  - `desktop-icons.js`: capa fija de iconos en el secundario, arrastre entre pantallas, «Pegar como acceso directo» y «Abrir Claude acá» (`bin/nebula-claude`).
  - Menú de ventana: «Mover al otro monitor».
  - Avisos durante un juego: GNOME ya los silencia con el primario en pantalla completa; solo se agregó el test.
- Gate del cierre (14/12): test-multimonitor 75/0, sidebar-core 262/0, test-extension 50/0, reglas puras y persistencia OK.
- Sin confirmar uno por uno: apagar y prender el Samsung, aviso de Claude en la terminal que espera.
- Próximo paso: preguntar a Marcos si la pantalla de contraseña salió en el Philips; después, lo que él decida.
- Fuera del alcance de Claude: R-406 (branch protection), R-004 (reescribe historia: force-push y OK explícito, no tocar), VM limpia. Congeladas por D1: R-501/503/504 y KNOWN-05.
<!-- /PUNTO-DE-CONTROL -->
