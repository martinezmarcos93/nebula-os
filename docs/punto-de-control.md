# Punto de control
<!-- PUNTO-DE-CONTROL -->
- Tarea actual: rama `feat/multimonitor` (14/12/2026), commits locales, sin push. **Instalada el 14/12** en la PC de Marcos; falta reiniciar y validar (respaldo y vuelta atrás: `~/nebula-respaldo-20261214/volver-atras.sh`). Marcos ya usa dos pantallas: Samsung 1920x1080 a la izquierda y Philips 1360x768 a la derecha, primario.
- Hecho:
  - El lanzador se abre en la pantalla de la sidebar donde se hizo clic.
  - Cada barra lista solo las ventanas de su monitor.
  - Barra del secundario reducida: ventanas, sistema y reloj.
  - `Super+B` y la superficie principal siguen al monitor primario, aunque no sea el índice 0.
- Gate: test-multimonitor 35/0 (con el código de `main`: 14 fallas), sidebar-core 262/0, test-extension 50/0, window-list, desktop-grid y file-ops OK. ESLint no corrió: no está instalado en la PC.
- Próximo paso (con OK de Marcos):
  1. Instalación hecha (sumó también los arreglos del 10-11/11 que la copia anterior no tenía).
  2. Reiniciar la PC y probar: las dos barras, pantalla completa en cada monitor, apagar o desconectar uno.
  3. Push, PR y CI en verde antes del merge.
- Después: iconos del escritorio en el secundario (`desktop-icons.js` asume el primario en posición, arrastre y menú). Hoy el icono de Claude del Samsung es un programa aparte (`~/.local/bin/icono-claude.py`).
- Abierto: en sidebar-core, "estado inicial coherente" falló 2 de 8 corridas en noviembre; si vuelve a fallar, el test imprime el estado.
- Fuera del alcance de Claude: R-406 (branch protection), R-004 (reescribe historia: force-push y OK explícito, no tocar), VM limpia. Congeladas por D1: R-501/503/504 y KNOWN-05.
<!-- /PUNTO-DE-CONTROL -->
