# Nebula Shell — prototipo de viabilidad

> ⚠️ **Al probar cambios de código, `Alt+F2` → `r` no alcanza.** En esta
> máquina ni `Alt+F2` → `r` ni un logout/login reinician el proceso de
> `gnome-shell` — el código de una extensión ya cargada puede quedar
> cacheado en memoria pese a reinstalarla. Usar `gnome-shell --replace &`
> (o un reboot) antes de sacar conclusiones sobre si un fix funcionó. Ver
> `docs/BUGS.md` BUG-24 para el detalle de cómo se descubrió esto.

Extensión de **GNOME Shell 46** que agrega **solo** el sidebar de Nebula sobre un
GNOME normal. No restilea el resto del Shell, no reemplaza servicios, no toca
`install.sh`. La sesión bspwm sigue registrada en GDM como fallback.

Objetivo: comprobar si el sidebar por categorías se puede llevar a GNOME
conservando gratis todo el comportamiento normal del escritorio (ventanas, red,
audio, Bluetooth, discos, sesión). Si funciona, se planifica la migración.

## Qué hace (y qué no)

Estado: **incrementos 1-3 y 5 de la migración** (el 4, "botones de energía
afinados", quedó cubierto por el 1: ya muestran el diálogo de GNOME). Ver el plan
en la memoria del proyecto / los commits `feat(extension): ...`.

Hace:

- **Sidebar ancha** (~236 px) en el borde izquierdo del monitor primario, con
  **auto-colapso**: se retrae sola 1.6 s después de iniciar si el puntero no
  está encima (`FIRST_COLLAPSE_MS`), y de nuevo 350 ms después de que el
  puntero se aleja (`AUTO_COLLAPSE_MS`); se revela con un **clic en una
  flechita** (`›`, `EDGE_ARROW_W`×`EDGE_ARROW_H`) pegada al borde izquierdo,
  visible solo con la sidebar retraída. Acercar el puntero al borde ya no la
  despliega (antes era una franja *hot edge* de 6 px).
  Se superpone al escritorio **sin reservar espacio** (sin `struts`, BUG-33):
  desplegarla no cambia el área de trabajo, así que ni los iconos del
  escritorio ni las ventanas maximizadas se reacomodan. Contenido:
  - cabecera: marca (`brand-mark.png`) + "NEBULA OS" + "cosmic minimalism";
  - reloj en vivo (fecha en español + hora grande);
  - lista de categorías (icono de línea simbólico + nombre); clic → abre el
    lanzador filtrado a esa categoría. Es lo último de la sidebar: el recuadro
    de búsqueda y el indicador de batería del pie se quitaron (en la pantalla de
    768 px nunca llegaban a verse; el buscador es `Super+B` o escribir en el
    lanzador, la batería está en el menú de sistema de GNOME).
  La fila de botones de energía se quitó: apagar, reiniciar y cerrar sesión
  están en el menú de sistema de GNOME que abre la barra de Nebula.
- **Bloque SISTEMA** (`meters.js`), desplegable desde un botón de la barra de
  Nebula: barras en vivo CPU (`/proc/stat`), RAM y SWAP (`/proc/meminfo`), GPU
  (`nvidia-smi`, se oculta si no está), Disco (clave `disk-path`), fila Red
  (↓/↑ desde `/proc/net/dev`) y una sparkline de red (Cairo). Poll cada 2 s,
  solo mientras el bloque está abierto.
- **Lanzador con búsqueda** (`launcher.js`), panel flotante a la derecha de la
  sidebar (no reserva espacio): campo "Buscar aplicaciones..." + lista de apps
  (icono + nombre + descripción). Clic en categoría → filtrado a esa categoría;
  escribir → filtra sobre todas las apps; `Enter` lanza la primera; `Esc` (con
  foco en el panel) o `Super+B` cierra, igual que **un clic afuera del panel**
  (sin consumirlo: llega a la ventana de atrás) o abrir el Overview (R-303,
  `_installOutsideWatch()` en `launcher.js`). La descripción sale de
  `Gio.AppInfo` cuando se puede resolver el `exec`.
  **Reordenar con el puntero:** en una categoría (sin texto en el buscador) se
  arrastra una fila; las demás se corren para abrirle el hueco y al soltar queda
  guardado (`state.js`, `moveAppTo`). Cerca del borde de la lista se desplaza
  sola. **Mover a categoría** (clic derecho sobre una app) abre un panel a la
  derecha del lanzador, no un submenú hacia abajo que se salía de la pantalla.
- **Barra de Nebula** (`bottombar.js`), franja full-width **arriba**, en el lugar
  de la barra superior de GNOME, que se oculta (clave `bar-position`; `bottom`
  la manda al pie y vuelve a mostrar la de GNOME). Reserva su alto con
  struts. Contenido: indicador de escritorios (`global.workspace_manager`, clic para
  cambiar), now-playing MPRIS (título + artista + `Previous`/`PlayPause`/`Next`
  vía DBus `org.mpris.MediaPlayer2.Player`), botón de **meters**, botón de **sistema** y reloj con
  el día, que al clic despliega el calendario de GNOME. El botón de sistema no duplica nada: abre el **mismo menú de Quick
  Settings de GNOME** (wifi, bluetooth, volumen, brillo, apagar) anclado sobre
  esta barra; desde el indicador de la barra superior sigue abriendo arriba.
  Los escritorios de GNOME separan **ventanas**, no iconos: los iconos del
  escritorio (DING) son los mismos en todos; para tener iconos propios en cada
  uno ver **Iconos por escritorio** más abajo. Una ventana de la lista se
  arrastra hasta el botón de otro escritorio y se va para allá sin llevarte.
  La bandeja real (StatusNotifier)
  la sigue mostrando `ubuntu-appindicators` en la barra superior.
- **Iconos por escritorio** (`desktop-icons.js`, clave `workspace-icons`,
  apagada por defecto): cada escritorio virtual muestra los archivos de su
  propia carpeta, como las pantallas de un celular. El 1 usa el Escritorio del
  usuario; el N usa `~/.local/share/nebula/escritorios/N`. Los iconos se
  arrastran para acomodarlos en la grilla (se recuerda por escritorio) o hasta el
  botón de otro escritorio de la barra para pasarlos a su carpeta; doble clic
  abre, clic derecho ofrece abrir / mover a escritorio / papelera. La capa vive
  en el fondo del Shell, bajo las ventanas y sin struts (BUG-33). **Reemplaza a
  DING**: con los dos activos se ven duplicados, así que `bin/nebula-escritorios
  on|off|status` los cambia juntos (solo reactiva DING si lo apagó él). Con dos
  pantallas, la secundaria tiene un conjunto fijo en
  `~/.local/share/nebula/escritorios/lateral` que no cambia de escritorio; los
  iconos se arrastran de una pantalla a la otra. «Pegar como acceso directo»
  (clic derecho en el fondo) deja un enlace a lo copiado y, con `nebula-claude`
  instalado, las carpetas ofrecen «Abrir Claude acá». Mientras Mutter anima el cambio de escritorio los iconos no
  se ven y aparecen con un fundido al terminar. La **Carpeta personal** es un
  icono virtual (no un archivo): aparece en los cuatro escritorios, abre siempre
  `$HOME`, se acomoda en la grilla como cualquier otro y no se puede mover a otro
  escritorio ni mandar a la papelera (DING lo mostraba con `show-home`).
- **Cada app en su pantalla** (`placement.js`): `secondary-apps` y
  `primary-apps` fijan el monitor donde se abre una app y `app-workspaces` su
  escritorio, por categoría del `.desktop`, id o clase de ventana. Vacías por
  defecto. Las carpetas se abren en la pantalla donde se piden. Solo actúa al
  abrirse la ventana: si después la movés, queda donde la dejaste. Ejemplo:

  ```sh
  gsettings set org.gnome.shell.extensions.nebula-shell secondary-apps "['TerminalEmulator']"
  gsettings set org.gnome.shell.extensions.nebula-shell primary-apps "['WebBrowser', 'Game']"
  gsettings set org.gnome.shell.extensions.nebula-shell app-workspaces "['WebBrowser:1', 'Game:2']"
  ```

  (con `--schemadir` apuntando a la carpeta `schemas/` de la extensión instalada)
- **Aviso de Claude** (`claude-attention.js`, clave `claude-attention`): resalta
  en la barra la terminal donde Claude Code terminó o espera una respuesta. Solo
  lee `~/.claude/sessions/<pid>.json`, un formato interno de Claude Code que
  puede cambiar: si cambia, deja de resaltar y nada más.
- **Acento violeta del Shell** (`accent.js`, clave `violet-accent`): carga la
  variante `Yaru-purple` del tema de GNOME Shell en lugar del naranja de Ubuntu
  (interruptores, deslizadores, Quick Settings, calendario, dock). No toca el
  tema GTK de las aplicaciones.
- Lee `categories.json` (generado desde `dotfiles/nebula/categories.toml`),
  oculta apps no instaladas y categorías vacías, lanza al clic.
- **Otras aplicaciones**: última categoría, armada sola en cada reconstrucción
  del modelo con las apps que muestra el grid de GNOME (`Gio.AppInfo`,
  `should_show()`) y que ninguna entrada del `.toml` nombra (se reconocen por
  ejecutable, programa tras `-e` o id de Flatpak). Así nada instalado queda
  fuera de Nebula. Respeta apps ocultas y movidas por el usuario.
- Estética Cosmic Dark en sus propios widgets (`stylesheet.css`).

No hace todavía: wallpaper / tema GTK / iconos morados (6), stage de instalador
que reemplaza el stack Xorg/bspwm (7). Nunca: restyle del resto del Shell salvo
que se decida un *shell theme*.

## Archivos

| Archivo | Rol |
|---|---|
| `nebula-shell@nebula-os/metadata.json` | UUID, `shell-version: ["46"]`, schema de settings |
| `nebula-shell@nebula-os/extension.js` | `enable()` / `disable()` — solo instancia y destruye el sidebar |
| `nebula-shell@nebula-os/sidebar.js` | Sidebar ancha (cabecera + reloj + categorías + búsqueda) + atajo + ciclo de vida (superpuesta, sin struts) |
| `nebula-shell@nebula-os/launcher.js` | Panel "Buscar aplicaciones...": búsqueda + lista plana icono/nombre/descripción |
| `nebula-shell@nebula-os/meters.js` | Bloque SISTEMA: CPU/RAM/SWAP/GPU/Disco/Red en vivo + sparkline (Cairo); lo despliega un botón de la barra |
| `nebula-shell@nebula-os/bottombar.js` | Barra de Nebula (arriba o al pie): escritorios + taskbar + MPRIS (DBus) + menú de sistema de GNOME + reloj |
| `nebula-shell@nebula-os/desktop-icons.js` / `desktop-grid.js` | Iconos por escritorio virtual (capa en el fondo del Shell) y su grilla (lógica pura, probada con gjs) |
| `nebula-shell@nebula-os/pointer-drag.js` | Arrastre con el puntero (captured-event del stage) y copia flotante |
| `nebula-shell@nebula-os/accent.js` | Acento violeta del Shell (hoja de tema `Yaru-purple`) |
| `nebula-shell@nebula-os/model.js` | Carga `categories.json`, detección `GLib.find_program_in_path`, lanzamiento, iconos + descripciones (`Gio.AppInfo`), `flatApps`/`filterApps` |
| `nebula-shell@nebula-os/stylesheet.css` | Paleta Cosmic Dark, scopeada a `.nebula-*` |
| `nebula-shell@nebula-os/schemas/*.gschema.xml` | Tecla `toggle-sidebar` (`<Super>b`) |
| `nebula-shell@nebula-os/categories.json` | **generado** por `build.sh` (no editar a mano) |
| `nebula-shell@nebula-os/icons/*.png` | **copiados** por `build.sh` desde `dotfiles/nebula/icons/` |
| `build.sh` | Genera `categories.json`, copia iconos, compila el schema; `--install` enlaza en `~/.local/share/...` |

## Uso

```bash
# Requisitos: python3 (>= 3.11, trae tomllib), glib-compile-schemas
#   sudo apt install libglib2.0-dev-bin   # si falta glib-compile-schemas

bash extension/build.sh --install     # genera artefactos y COPIA la extension (BUG-21)
gnome-extensions enable nebula-shell@nebula-os

# Recargar GNOME Shell para que tome el codigo nuevo. En la maquina de
# referencia Alt+F2 -> r y logout/login NO reinician el proceso (BUG-24):
#   X11     -> gnome-shell --replace &   (o reiniciar)
#   Wayland -> cerrar sesion y volver a entrar

# Logs de la extension:
journalctl --user -f -o cat /usr/bin/gnome-shell
```

Quitarla:

```bash
bash extension/build.sh --uninstall
```

### Configuracion (en vivo, sin tocar codigo)

Los componentes se prenden y apagan con gsettings; el cambio se aplica al
instante (la extension se reconstruye sola):

```bash
S="gsettings --schemadir $HOME/.local/share/gnome-shell/extensions/nebula-shell@nebula-os/schemas"
$S set org.gnome.shell.extensions.nebula-shell enable-meters false     # botón y bloque SISTEMA en la barra (def. true)
$S set org.gnome.shell.extensions.nebula-shell enable-launcher true    # lanzador (def. true)
$S set org.gnome.shell.extensions.nebula-shell enable-bottombar false  # barra de Nebula (def. true)
$S set org.gnome.shell.extensions.nebula-shell sidebar-pinned true      # sidebar fija, sin retraerse (def. false)
$S set org.gnome.shell.extensions.nebula-shell bar-position bottom     # barra al pie + barra de GNOME visible (def. top)
$S set org.gnome.shell.extensions.nebula-shell violet-accent false     # acento violeta del Shell (def. true)
$S set org.gnome.shell.extensions.nebula-shell debug true              # logs de diagnostico (def. false)
```

**Ubuntu Dock:** en Ubuntu 24.04 viene anclado a la izquierda, el mismo borde
que la sidebar. Al activar Nebula se pasa abajo y al desactivarla vuelve a la
izquierda (no al bloquear la pantalla). Para no tocarlo:
`$S set org.gnome.shell.extensions.nebula-shell move-ubuntu-dock false`.

Los meters solo sondean mientras su bloque está desplegado (no lanzan
`nvidia-smi` mientras no se ven).

### Pruebas automaticas

`tools/test-extension.sh` levanta un **GNOME Shell 46 real headless** en un
HOME temporal, instala la extension y verifica su comportamiento por D-Bus
(Overview, pantalla completa con una ventana GTK4 real, flags en vivo,
disable/enable limpio, estado corrupto, cero errores JS). Corre en CI
(`.github/workflows/extension.yml`). Localmente necesita `gnome-shell`,
`gjs` y un bus de sistema con logind (ver la cabecera del script).

### Cursor y tema Cosmic Dark (opcional)

`build.sh` **no** instala ni activa el cursor Bibata, el tema GTK ni los
iconos Papirus-Dark — solo construye la extensión en sí. Esa parte ya existe
y funciona en `install/40-tema.sh` (parte del instalador del núcleo bspwm,
pero sin ninguna dependencia real de bspwm): descarga el cursor, lo deja en
`~/.icons/`
(ruta estándar que GNOME también resuelve) y aplica todo por `gsettings`
(`org.gnome.desktop.interface` `cursor-theme` / `gtk-theme` / `icon-theme`),
que es exactamente el mecanismo que usa una sesión GNOME normal (lo mismo
que hace GNOME Tweaks por debajo). No hace falta reimplementar nada de eso
para la extensión: alcanza con correr ese stage suelto, sin tocar bspwm ni
el resto de la instalación:

```bash
# Desde la raíz del repo. --only 40 corre SOLO el stage de tema (no toca
# Xorg/bspwm/eww); --yes evita la confirmación interactiva.
# NEBULA_GNOME_THEME=1 es obligatorio: sin él, con GNOME instalado, el stage
# 40 deja el tema de GNOME intacto a propósito (ver docs/ROADMAP-REPARACION.md, D4).
NEBULA_GNOME_THEME=1 ./install.sh --only 40 --yes
```

Después de correrlo: `gsettings get org.gnome.desktop.interface cursor-theme`
debería devolver `'Bibata-Modern-Ice'` (o `'Adwaita'` si `NEBULA_CURSOR=0` o
falló la descarga por red). Variables de control:
`NEBULA_THEME=nordic|fluent`, `NEBULA_CURSOR=0|1` (ver tabla en el
[`README.md`](../README.md) raíz, sección "Variables de entorno de control").

## Checklist

Revisado el 2026-10-04 (`v0.3.0`). Tres marcas:

- `[x]` = cubierto por un gate automático en GNOME Shell 46
  (`tools/test-sidebar-core.sh` y `tools/test-extension.sh`, en CI, Wayland y X11).
- `[v]` = sin gate, pero **visto por el autor** en sesión real el 2026-10-04
  (`docs/handoffs/2026-10-04.md`).
- `[ ]` = solo se puede confirmar mirando una sesión real y todavía no se recorrió.

Sidebar y lanzador:

- [v] la sidebar se ve con la estética Cosmic Dark, en el borde izquierdo, debajo de la barra de Nebula;
- [v] cabecera (marca + textos) y reloj en vivo (fecha en español + hora) correctos;
- [x] todas las categorías entran completas, también en 768 px de alto; los
      recuadro de búsqueda del pie se muestra entero o se oculta;
- [ ] cada categoría muestra **solo** apps instaladas;
- [x] clic en una categoría abre el lanzador filtrado a esa categoría;
- [x] escribir en "Buscar aplicaciones..." filtra sobre todas las apps (y en X11 lo tipeado llega al buscador);
- [v] `Enter` lanza la primera app;
- [ ] clic en una fila lanza la app y el lanzador se cierra;
- [x] `Esc`, un clic afuera o el Overview cierran el lanzador;
- [v] `Super+B` abre (todas las apps) / cierra el lanzador;
- [x] relanzar una app ya abierta la trae al frente en vez de abrir otra ventana (BUG-34);
- [v] "Mis discos y nubes" lista los discos y las cuentas de Google Drive, y
      las monta al primer clic (el montaje simulado está en el gate, BUG-41);
- [x] la sidebar se **superpone** (sin struts): desplegarla o colapsarla no
      cambia el área de trabajo, así que ni los iconos del escritorio ni las
      ventanas maximizadas se mueven (BUG-33).

Bloque SISTEMA (botón de la barra de Nebula):

- [x] el botón despliega el bloque debajo de la barra y el segundo clic lo cierra;
- [x] los meters sondean solo mientras el bloque está abierto;
- [ ] CPU/RAM/SWAP/Disco se mueven; GPU aparece con nombre y % (o no aparece
      si no hay `nvidia-smi`); Red muestra ↓/↑ y la sparkline dibuja;
- [ ] el bloque se ve bien dentro del menú desplegable (ancho, colores, legibilidad).

Barra de Nebula (`bar-position`: arriba por defecto):

- [x] va arriba y la barra superior de GNOME queda oculta, también después del
      Overview; con `bar-position bottom` baja al pie y la de GNOME vuelve;
- [x] un botón por escritorio y uno por ventana; clic en una ventana la
      minimiza/restaura;
- [x] el botón de sistema abre el menú Quick Settings nativo de GNOME anclado a
      la barra (hacia abajo con la barra arriba, hacia arriba con la barra al pie);
- [v] desde ese menú funcionan wifi, bluetooth, volumen, brillo y apagar;
- [x] el reloj muestra día y hora, y el clic despliega el calendario nativo de GNOME;
- [x] se engancha al reproductor MPRIS;
- [v] con música sonando aparece "Artista - Título" y los controles funcionan;
- [v] una ventana maximizada no queda debajo de la barra;
- [v] menú contextual de una ventana (clic derecho): maximizar, minimizar,
      mover a otro escritorio, cerrar.

Aspecto y convivencia con GNOME:

- [x] acento violeta del Shell (`violet-accent`): carga la variante `Yaru-purple`
      y se apaga en vivo;
- [v] interruptores, deslizadores y botones activos se ven en violeta, no en naranja;
- [x] con la barra de Nebula al pie, la barra superior de GNOME toma la estética
      de Nebula (`style-top-panel`);
- [x] el Ubuntu Dock deja el borde izquierdo (abajo, o a la derecha si la barra
      de Nebula está al pie) y vuelve al deshabilitar; no salta al bloquear;
- [ ] iconos por escritorio (`nebula-escritorios on`): doble clic abre, arrastrar acomoda, soltar sobre el botón de otro escritorio lo pasa, y DING no queda duplicando;
- [ ] seleccion multiple: rectangulo sobre el fondo, Ctrl+clic suma/quita, Shift+clic elige un rango, clic en el fondo deselecciona, y con una ventana encima el rectangulo no arranca;
- [ ] arrastre de grupos: elegir 3 iconos y arrastrar uno mueve los tres manteniendo la forma; soltar sobre el boton 2 los pasa; clic derecho > Papelera actua sobre los tres;
- [ ] borde: arrastrar un icono contra el borde derecho de la pantalla, esperar un instante (franja violeta), pasa al escritorio 2; soltar lo deja alli; el borde izquierdo vuelve;
- [ ] teclado: clic en un icono y Supr lo manda a la papelera, F2 lo renombra, flechas y Ctrl+A cambian la seleccion, Ctrl+C/Ctrl+V copia entre escritorios, y con una ventana con foco nada de esto la molesta; clic derecho en el fondo abre el menu con Carpeta nueva;
- [ ] la Carpeta personal aparece en los 4 escritorios, abre `$HOME` con doble clic, su clic derecho solo ofrece Abrir y arrastrarla al botón de otro escritorio la deja en su lugar;
- [ ] arrastrar una app del lanzador para reordenarla, y "Mover a categoría" con el panel al costado (probado en el Shell headless, falta a mano real);
- [x] multi-monitor en pantallas virtuales: barra, sidebar y lanzador por
  monitor, primario en cualquier posicion, quitar y volver a poner una pantalla
  (`tools/test-multimonitor.sh`)
- [ ] multi-monitor en hardware real: enchufar/desenchufar una segunda pantalla y pantalla completa
      (la máquina de referencia usa una sola pantalla: no se puede validar ahí);
- [v] los discos externos funcionan;
- [ ] notificaciones y bloqueo de pantalla siguen 100% normales;
- [x] `gnome-extensions disable` + bloquear/desbloquear no deja actores, clases
      CSS ni errores JS en el journal, y devuelve la barra y el tema de GNOME;
- [x] `tools/nebula-gnome-emergency.sh` desactiva Nebula y deja GNOME con su
      configuración base (nivel básico; `--full` y el uso desde un TTY, sin ensayar).

Limitaciones conocidas con la barra de GNOME oculta: no se ven los iconos de
bandeja de las aplicaciones (AppIndicators) ni el botón de Actividades (la
tecla Super sigue abriendo la vista general).

## Puntos sensibles a versión de GNOME

### Compatibilidad (R-311, decidido el 2026-11-10)

| GNOME Shell | Ubuntu | Estado | Cómo se verifica |
|---|---|---|---|
| **46** | 24.04 LTS | **Soportado** | CI: `test-sidebar-core.sh`, `test-extension.sh` (Shell 46 real headless), ESLint; uso diario en la máquina de referencia |
| 47 | 24.10 | No soportado | Sin validar: no se declara en `shell-version` |
| 48 | 25.04 | No soportado | Sin validar: no se declara en `shell-version` |

`metadata.json` declara **solo `"46"`**. Agregar 47/48 exige antes correr los
gates en esa versión (VM o runner con ese Shell) y revisar los puntos de abajo.
Con `"46"` solo, GNOME 47+ se niega a activar la extensión en vez de cargarla y
fallar a medias.

- `metadata.json` fija `shell-version: ["46"]` (Ubuntu 24.04 LTS se queda en 46
  hasta 26.04).
- El lanzador usa `St.ScrollView` con `add_child` + `set_policy(NEVER, AUTOMATIC)`
  (API de GNOME 46; `add_actor` y el `set_policy` de 3 args ya no existen).
- El reloj usa `Date.toLocaleDateString('es-ES', …)` (Intl de GJS/SpiderMonkey),
  no `GLib.DateTime.format`, para no depender del `LANG` de la sesión.
- `meters.js` importa `cairo` (módulo especial de GJS, sin `gi://`) para la
  sparkline; el `repaint` está en try/catch (Cairo puede fallar en captura de
  thumbnail). El disco que mide se elige con la clave `disk-path` (def. `/`).

## Siguiente paso si el prototipo convence

Migración: portar `nebula-gen-panel` (lógica categoría→apps) al build, decidir qué
hacer con `ubuntu-dock` (mover/desactivar), añadir clave opcional `desktop=` en el
TOML para bindear a `Shell.App` (icono temático, instancia única, Flatpak/Snap),
y recién entonces evaluar un shell theme para el resto de la estética.

## Próxima ola de funciones (2026-09-13)

Tecla Super, buscador en la sidebar, auditoría de categorización (incluye el
mismo problema de Flatpak/Snap que ya señalaba el párrafo de arriba, con
datos concretos de esta máquina), menú contextual, panel de accesos a
discos/unidades y una lista de ventanas para `bottombar.js`. Plan completo,
decisiones de diseño y preguntas abiertas en
[`docs/EXTENSION-ROADMAP.md`](../docs/EXTENSION-ROADMAP.md).
