#!/usr/bin/env bash
# tools/test-multimonitor.sh - Nebula con dos pantallas, en un GNOME Shell 46
# REAL headless (dos monitores virtuales de distinto tamano, HOME temporal).
# Cambia el primario y "desconecta" un monitor por D-Bus (DisplayConfig), como
# lo haria Configuracion > Pantallas. No toca la sesion del usuario.
#
# Requisitos: los de tools/test-sidebar-core.sh. Sale 0 si todo pasa.
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
for c in gnome-shell gjs gdbus dbus-run-session; do
  command -v "$c" >/dev/null 2>&1 || { echo "falta $c" >&2; exit 2; }
done
T="$(mktemp -d)"; export T
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" XDG_RUNTIME_DIR="$T/run" XDG_CONFIG_HOME="$T/home/.config" \
       XDG_DATA_HOME="$T/home/.local/share" XDG_CACHE_HOME="$T/home/.cache" XDG_SESSION_TYPE=wayland
mkdir -p "$HOME" "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
bash "$REPO/extension/build.sh" --install >/dev/null || { echo "build.sh fallo" >&2; exit 1; }
HX="$XDG_DATA_HOME/gnome-shell/extensions/nebula-harness@test"; mkdir -p "$HX"
echo '{"uuid":"nebula-harness@test","name":"test harness","description":"tests","shell-version":["46"]}' > "$HX/metadata.json"
cat > "$HX/extension.js" <<'EOF'
import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
export default class Harness extends Extension { enable(){ global.context.unsafe_mode=true; } disable(){} }
EOF

cat > "$T/ventanas.js" <<'EOF'
imports.gi.versions.Gtk = '4.0';
const {Gtk, GLib} = imports.gi;
Gtk.init();
for (const t of ['mm-a', 'mm-b'])
    new Gtk.Window({title: t, default_width: 300, default_height: 200}).present();
GLib.MainLoop.new(null, false).run();
EOF

# app.js ID TITULO: una app con su .desktop, para las reglas por categoria.
cat > "$T/app.js" <<'EOF'
imports.gi.versions.Gtk = '4.0';
const {Gtk, GLib} = imports.gi;
const app = new Gtk.Application({application_id: ARGV[0]});
app.connect('activate', () => {
    const w = new Gtk.ApplicationWindow({application: app, title: ARGV[1], default_width: 300, default_height: 200});
    w.present();
    GLib.timeout_add(GLib.PRIORITY_DEFAULT, 200, () => {
        const f = `${GLib.getenv('T')}/${ARGV[0]}.titulo`;
        if (GLib.file_test(f, GLib.FileTest.EXISTS))
            w.title = new TextDecoder().decode(GLib.file_get_contents(f)[1]).trim();
        w[GLib.file_test(`${f}.fs`, GLib.FileTest.EXISTS) ? 'fullscreen' : 'unfullscreen']();
        return GLib.SOURCE_CONTINUE;
    });
});
app.run([]);
EOF
mkdir -p "$XDG_DATA_HOME/applications" "$HOME/.claude/sessions" "$HOME/.local/bin" "$HOME/Desktop" "$T/destino"
for a in Term:TerminalEmulator Nav:WebBrowser Juego:Game Carpetas:FileManager; do
  printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\nCategories=%s;\n' "${a%%:*}" "${a##*:}" \
    > "$XDG_DATA_HOME/applications/org.nebula.${a%%:*}.desktop"
done
# Un "claude" y un "nebula-claude" de mentira que dejan rastro.
printf '#!/bin/sh\nexit 0\n' > "$HOME/.local/bin/claude"
# shellcheck disable=SC2016  # $1 es del script generado
printf '#!/bin/sh\necho "$1" > "%s/claude-en"\n' "$T" > "$HOME/.local/bin/nebula-claude"
chmod +x "$HOME/.local/bin/"*
export PATH="$HOME/.local/bin:$PATH"  # que no gane el nebula-claude instalado en la PC

# pantallas.js PRIMARIO CANTIDAD: aplica la disposicion (metodo 1: temporal).
cat > "$T/pantallas.js" <<'EOF'
const {Gio, GLib} = imports.gi;
const [primario, cantidad] = ARGV.map(Number);
const call = (m, p) => Gio.DBus.session.call_sync('org.gnome.Mutter.DisplayConfig',
    '/org/gnome/Mutter/DisplayConfig', 'org.gnome.Mutter.DisplayConfig', m, p, null, 0, -1, null);
const [serial, monitores] = call('GetCurrentState', null).recursiveUnpack();
let x = 0;
const logicos = monitores.slice(0, cantidad).map(([[conector], modos], i) => {
    const modo = modos.find(m => m[6]['is-current']) ?? modos[0];
    const l = [x, 0, 1.0, 0, i === primario, [[conector, modo[0], {}]]];
    x += modo[1];
    return l;
});
call('ApplyMonitorsConfig', new GLib.Variant('(uua(iiduba(ssa{sv}))a{sv})', [serial, 1, logicos, {}]));
EOF

cat > "$T/escenario.sh" <<'EOF'
ok(){ printf '  OK   %s\n' "$*"; }
bad(){ printf '  FAIL %s\n' "$*"; }
e(){ gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell --method org.gnome.Shell.Eval "$1" 2>/dev/null | sed -E "s/^\(true, '(.*)'\)$/\1/; s/^\(false, .*/__EVAL_ERROR__ &/"; }
X="const X=Main.extensionManager.lookup('nebula-shell@nebula-os').stateObj; const LM=Main.layoutManager; const P=LM.primaryIndex; const O=1-P; const BP=X._bottomBars[P]; const BO=X._bottomBars[O]; const SP=X._sidebars[P]; const SO=X._sidebars[O]; const W=t=>global.get_window_actors().map(a=>a.meta_window).find(w=>w.get_title()===t); const en=(w,i)=>{ if (!w || w.get_monitor()!==i) return false; const f=w.get_frame_rect(), m=LM.monitors[i]; return f.width>0 && f.x>=m.x && f.x<m.x+m.width && (f.x-m.x)+(f.y-m.y)>0; }; const tiene=(b,t)=>[...b._windowItems.keys()].includes(W(t));"
check(){ local r i; for i in $(seq 1 14); do r="$(e "$X ($2) ? 'SI' : 'NO'")"; [[ "$r" == *SI* ]] && { ok "$1"; return; }; sleep .3; done; bad "$1 (obtuve: $r)"; }
en_monitor(){ echo "(() => { const m = LM.monitors[$2], [x, y] = $1.get_position(); return x >= m.x && x + $1.width <= m.x + m.width && y >= m.y && y + $1.height <= m.y + m.height; })()"; }
for _ in $(seq 1 80); do [[ "$(e '1+1')" == 2 ]] && break; sleep .5; done
[[ "$(e '1+1')" == 2 ]] || { bad 'GNOME Shell no responde por D-Bus'; exit 1; }
sleep 1; e 'Main.overview.hide(); 1' >/dev/null
gjs "$T/ventanas.js" >/dev/null 2>&1 & VENTANAS=$!

for primario in 0 1; do
  echo "  -- primario: monitor $primario"
  gjs "$T/pantallas.js" "$primario" 2 || bad 'no se pudo cambiar la disposicion'
  check "dos monitores, primario $primario" "LM.monitors.length === 2 && P === $primario"
  check 'una barra y una sidebar por monitor' "X._bottomBars.length === 2 && X._sidebars.length === 2"
  check 'cada barra ocupa el ancho de su pantalla' "X._bottomBars.every((b, i) => b._bar.x === LM.monitors[i].x && b._bar.width === LM.monitors[i].width)"
  check 'el atajo es de la sidebar del primario' "SP._ownsKeybinding && !SO._ownsKeybinding && X._sidebar === SP && X._bottomBar === BP"
  check 'barra del primario: con escritorios' "BP._wsBox.visible && BP._wsButtons.length === global.workspace_manager.n_workspaces && BP._nameWatchId !== 0"
  check 'barra secundaria: sin escritorios, musica ni ancladas' "!BO._wsBox.visible && BO._wsButtons.length === 0 && !BO._mprisBox.visible && BO._nameWatchId === 0 && !BO._pinnedBox.visible"
  check 'barra secundaria: con sistema y reloj' "BO._metersButton.visible && BO._systemButton.visible && BO._clockLabel.text.length > 0"
  check 'aparecen las dos ventanas de prueba' "['mm-a', 'mm-b'].every(t => W(t)?.get_frame_rect().width > 0 && W(t).get_compositor_private()?.mapped)"
  sleep .5   # recien mapeada, Mutter todavia puede reubicarla
  e "$X W('mm-a').move_to_monitor(P); W('mm-b').move_to_monitor(O); 1" >/dev/null
  check 'cada ventana figura solo en la barra de su pantalla' "tiene(BP, 'mm-a') && !tiene(BO, 'mm-a') && tiene(BO, 'mm-b') && !tiene(BP, 'mm-b')"
  e "$X W('mm-a').move_to_monitor(O); 1" >/dev/null
  check 'al mover la ventana de pantalla cambia de barra' "!tiene(BP, 'mm-a') && tiene(BO, 'mm-a')"
  e "$X W('mm-b').minimize(); 1" >/dev/null
  check 'minimizada: sigue en la barra de su pantalla' "W('mm-b').minimized && tiene(BO, 'mm-b') && !tiene(BP, 'mm-b')"
  e "$X W('mm-b').unminimize(); 1" >/dev/null
  for b in BP BO; do   # con pausas, como un usuario: abrir, mirar, cerrar
    e "$X $b._openWindowMenu($b._clockButton, W('mm-b')); globalThis.__$b = $b._windowMenu._getMenuItems().length; 1" >/dev/null; sleep .6
    e "$X $b._windowMenu.close(1); 1" >/dev/null; sleep .6
  done
  check 'menu de ventana: "Mover a escritorio" solo en el primario' "globalThis.__BP === globalThis.__BO + 1"
  e "$X SO._expand(); SO._onCategory(0); 1" >/dev/null
  check 'sidebar secundaria: el lanzador abre en SU pantalla' "SO._launcher._isOpen && $(en_monitor SO._launcher._panel O)"
  e "$X SO._launcher.close('test'); SP._expand(); SP._onCategory(0); 1" >/dev/null
  check 'sidebar primaria: el lanzador abre en el primario' "SP._launcher._isOpen && $(en_monitor SP._launcher._panel P)"
  e "$X SP._launcher.close('test'); SP._collapse(); SO._collapse(); 1" >/dev/null
  check 'sin holds de unredirect al cerrar' "X._unredirect._count === 0"
done

set_key(){ e "$X X._settings.set_$1('$2', $3); 1" >/dev/null; }
# Puntero virtual: mueve y hace clic de verdad, por el mismo camino que un mouse.
PT="globalThis.__pt ??= imports.gi.Clutter.get_default_backend().get_default_seat().create_virtual_device(imports.gi.Clutter.InputDeviceType.POINTER_DEVICE); const pt=globalThis.__pt; const now=()=>imports.gi.GLib.get_monotonic_time();"
mover(){ e "$X $PT const [x,y]=$1; pt.notify_absolute_motion(now(), x, y); 1" >/dev/null; sleep .15; }
boton(){ e "$X $PT pt.notify_button(now(), $1, imports.gi.Clutter.ButtonState.$2); 1" >/dev/null; sleep .15; }
centro(){ echo "(m => [m.x + m.width / 2, m.y + m.height / 2])(LM.monitors[$1])"; }
# Se cierra por PID, nunca con pkill -f: ese busca en toda la maquina.
declare -A APP
abrir(){ gjs "$T/app.js" "org.nebula.$1" "$2" >/dev/null 2>&1 & APP[$1]=$!; }
cerrar(){ local a; for a in "$@"; do kill "${APP[$a]}" 2>/dev/null; unset "APP[$a]"; done; }
ws(){ echo "global.workspace_manager.get_active_workspace_index()"; }
kill "$VENTANAS"; sleep .5

echo '  -- cada app en su pantalla y escritorio (primario: monitor 1)'
set_key strv secondary-apps "['TerminalEmulator']"
set_key strv primary-apps "['WebBrowser', 'Game']"
set_key strv app-workspaces "['WebBrowser:1', 'Game:2']"
e "global.workspace_manager.get_workspace_by_index(2)?.activate(0); 1" >/dev/null
check 'se empieza en el escritorio 3' "$(ws) === 2"
mover "$(centro P)"; abrir Term t-term
check 'terminal pedida desde el primario: abre en el secundario' "en(W('t-term'), O) && tiene(BO, 't-term')"
check 'y no cambia de escritorio' "$(ws) === 2"
mover "$(centro O)"; abrir Nav t-nav
check 'navegador pedido desde el secundario: abre en el primario' "en(W('t-nav'), P) && tiene(BP, 't-nav')"
check 'navegador: va a su escritorio y el usuario con el' "W('t-nav').get_workspace().index() === 0 && $(ws) === 0"
abrir Juego t-juego
check 'juego: primario, escritorio 2' "en(W('t-juego'), P) && W('t-juego').get_workspace().index() === 1 && $(ws) === 1"
e "$X BP._windowItems.get(W('t-nav')).button.emit('clicked', 1); 1" >/dev/null
check 'pedir el navegador desde otro escritorio lleva hasta el, sin sacarlo' "$(ws) === 0 && W('t-nav').get_workspace().index() === 0"
mover "$(centro O)"; abrir Carpetas t-carp
check 'carpeta pedida en el secundario: abre ahi' "en(W('t-carp'), O)"
cerrar Carpetas; check 'carpeta cerrada' "!W('t-carp')"
mover "$(centro P)"; abrir Carpetas t-carp
check 'carpeta pedida en el primario: abre ahi' "en(W('t-carp'), P)"
e "$X BP._openWindowMenu(BP._clockButton, W('t-carp')); 1" >/dev/null; sleep .6
e "$X BP._windowMenu._getMenuItems().find(i => i.label?.text === 'Mover al otro monitor').activate(null); 1" >/dev/null
check 'menu "Mover al otro monitor"' "en(W('t-carp'), O) && tiene(BO, 't-carp')"
if command -v nautilus >/dev/null 2>&1; then
  NAU="global.get_window_actors().map(a => a.meta_window).filter(w => /nautilus/i.test(w.get_wm_class() ?? ''))"
  mover "$(centro O)"; e "$X SO._launcher._openUri('file://$T/destino'); 1" >/dev/null
  check 'Archivos real: la carpeta abre en el secundario' "$NAU.length === 1 && en($NAU[0], O)"
  mover "$(centro P)"; e "$X SP._launcher._openUri('file://$T'); 1" >/dev/null
  check 'Archivos real: con una ventana alla, aca abre otra' "$NAU.length === 2 && $NAU.some(w => en(w, P))"
  e "$NAU.forEach(w => w.delete(0)); 1" >/dev/null
fi

echo '  -- aviso de Claude'
sesion(){ printf '{"kind":"interactive","entrypoint":"cli","sessionId":"%s","name":"%s","status":"%s"}' "$2" "$3" "$4" > "$HOME/.claude/sessions/$1.json"; }
AT="nebula-window-btn-attention"
res(){ echo "($1._windowItems.get(W($2))?.button.has_style_class_name('$AT') === $3)"; }
e "$X W('t-nav').activate(global.display.get_current_time_roundtrip()); 1" >/dev/null
echo '◐ Tarea uno' > "$T/org.nebula.Term.titulo"; sesion 11 s1 'Tarea uno' busy; sleep .8
check 'Claude trabajando: sin resaltar' "$(res BO "'◐ Tarea uno'" false)"
echo '✳ Tarea uno' > "$T/org.nebula.Term.titulo"; sesion 11 s1 'Tarea uno' idle
check 'Claude termino: la terminal se resalta' "$(res BO "'✳ Tarea uno'" true)"
check 'solo la terminal' "$(res BP "'t-nav'" false)"
e "$X W('✳ Tarea uno').activate(global.display.get_current_time_roundtrip()); 1" >/dev/null
check 'al mirar la terminal se apaga' "$(res BO "'✳ Tarea uno'" false)"
sesion 12 s2 'Otra pestaña' busy; sleep .6; sesion 12 s2 'Otra pestaña' waiting
check 'pestaña de atras que pregunta algo: se resalta aunque la terminal tenga el foco' "$(res BO "'✳ Tarea uno'" true)"
sesion 12 s2 'Otra pestaña' busy
check 'si vuelve a trabajar se apaga' "$(res BO "'✳ Tarea uno'" false)"
rm "$HOME/.claude/sessions/"*.json

echo '  -- pantalla completa'
touch "$T/org.nebula.Juego.titulo.fs"
e "$X W('t-juego').activate(global.display.get_current_time_roundtrip()); global.workspace_manager.get_workspace_by_index(1).activate(0); 1" >/dev/null
check 'juego en pantalla completa: se va la barra del primario' "LM.monitors[P].inFullscreen && !BP._bar.visible"
check 'la barra del secundario sigue' "!LM.monitors[O].inFullscreen && BO._bar.visible && BO._bar.mapped"
e "Main.notify('prueba', 'no molestar'); 1" >/dev/null; sleep 1.5
check 'el juego no recibe avisos emergentes (lo hace GNOME)' "LM.monitors[P].inFullscreen && !Main.messageTray._banner"
rm "$T/org.nebula.Juego.titulo.fs"
check 'al salir vuelve la barra' "!LM.monitors[P].inFullscreen && BP._bar.visible"
cerrar "${!APP[@]}"; sleep .8

echo '  -- iconos en las dos pantallas'
# Tras cada cambio la capa se redibuja (200 ms): se apunta cuando esta quieta.
mkdir -p "$XDG_DATA_HOME/nebula/escritorios/lateral"
ln -s "$T/destino" "$XDG_DATA_HOME/nebula/escritorios/lateral/Enlace"; echo hola > "$HOME/Desktop/nota.txt"
set_key boolean workspace-icons true; e "global.workspace_manager.get_workspace_by_index(0).activate(0); 1" >/dev/null
D="const DP=X._desktopIcons, DS=X._sideIcons;"
dc(){ check "$1" "(() => { $D return $2; })()"; }
punto(){ echo "(() => { $D const b = $1._boxes.get('$2'); const [x, y] = b.get_transformed_position(); return [x + b.width / 2, y + 30]; })()"; }
dc 'una capa de iconos por pantalla' "!!DP && !!DS && DP.contains(LM.monitors[P].x + 5, 5) && DS.contains(LM.monitors[O].x + 5, 5)"
dc 'cada una con lo suyo' "DP._boxes.has('nota.txt') && !DS._boxes.has('nota.txt') && DS._boxes.has('Enlace') && DS._boxes.has('/personal')"
dc 'la capa lateral cubre su pantalla' "DS._layer.x === LM.monitors[O].x && DS._layer.width === LM.monitors[O].width"
e "global.workspace_manager.get_workspace_by_index(1).activate(0); 1" >/dev/null
dc 'al cambiar de escritorio la lateral no cambia' "DS._boxes.has('Enlace') && !DP._boxes.has('nota.txt')"
e "global.workspace_manager.get_workspace_by_index(0).activate(0); 1" >/dev/null; dc 'de vuelta en el 1' "DP._boxes.has('nota.txt')"
sleep .8; mover "$(punto DP nota.txt)"; boton 1 PRESSED
for n in 1 2 3; do mover "(m => [m.x + m.width / 2 + $n * 10, m.y + 400])(LM.monitors[O])"; done
boton 1 RELEASED
dc 'arrastrar un icono a la otra pantalla lo muda' "DS._boxes.has('nota.txt') && !DP._boxes.has('nota.txt')"
[[ -f "$XDG_DATA_HOME/nebula/escritorios/lateral/nota.txt" && ! -e "$HOME/Desktop/nota.txt" ]] && ok 'el archivo esta en la carpeta lateral' || bad 'el archivo no se movio'
dc 'cruzar de pantalla no cambio de escritorio' "$(ws) === 0"
sleep .8; mover "$(punto DS nota.txt)"; boton 1 PRESSED
for n in 1 2 3; do mover "(m => [m.x + m.width / 2 + $n * 10, m.y + 300])(LM.monitors[P])"; done
boton 1 RELEASED
dc 'y vuelve' "DP._boxes.has('nota.txt') && !DS._boxes.has('nota.txt')"
e "$X $D DS._openMenu(DS._boxes.get('Enlace'), DS._items.find(i => i.name === 'Enlace')); 1" >/dev/null; sleep .6
e "$X $D const it = DS._menu._getMenuItems().find(i => i.label?.text === 'Abrir Claude acá'); it?.activate(null); 1" >/dev/null; sleep .8
[[ "$(cat "$T/claude-en" 2>/dev/null)" == "$T/destino" ]] && ok '"Abrir Claude acá" usa la carpeta real del enlace' || bad "Abrir Claude acá: $(cat "$T/claude-en" 2>&1)"
e "$X $D DS._pasteLinks(['file://$T/bin', 'file://$HOME/Desktop/nota.txt']); 1" >/dev/null
dc 'pegar como acceso directo' "DS._boxes.has('nota.txt') && DP._boxes.has('nota.txt')"
[[ -L "$XDG_DATA_HOME/nebula/escritorios/lateral/nota.txt" ]] && ok 'es un enlace, no una copia' || bad 'no es un enlace'
gjs "$T/ventanas.js" >/dev/null 2>&1 &
check 'ventanas de prueba de vuelta' "['mm-a', 'mm-b'].every(t => W(t)?.get_frame_rect().width > 0 && W(t).get_compositor_private()?.mapped)"

echo '  -- se desconecta el segundo monitor'
gjs "$T/pantallas.js" 0 1 || bad 'no se pudo quitar el monitor'
check 'queda una barra completa y una sidebar' "LM.monitors.length === 1 && X._bottomBars.length === 1 && X._sidebars.length === 1 && BP._wsBox.visible && SP._ownsKeybinding"
check 'ninguna ventana queda fuera de la barra' "tiene(BP, 'mm-a') && tiene(BP, 'mm-b')"
gjs "$T/pantallas.js" 1 2 || bad 'no se pudo volver a conectar'
check 'al reconectar vuelven las dos barras' "LM.monitors.length === 2 && X._bottomBars.length === 2 && BP._wsBox.visible && !BO._wsBox.visible"
e "Main.extensionManager.disableExtension('nebula-shell@nebula-os'); 1" >/dev/null; sleep 1
r="$(e "const X=Main.extensionManager.lookup('nebula-shell@nebula-os').stateObj; X._bottomBars.length + X._sidebars.length === 0 && !X._desktopIcons && !X._sideIcons && !X._placement && !X._claude ? 'SI' : 'NO'")"
[[ "$r" == *SI* ]] && ok 'disable() limpia las dos pantallas' || bad "disable() ($r)"
EOF

# shellcheck disable=SC2016
dbus-run-session -- bash -c '
  gsettings set org.gnome.shell disable-user-extensions false
  gsettings set org.gnome.shell enabled-extensions "[\"nebula-harness@test\", \"nebula-shell@nebula-os\"]"
  gsettings set org.gnome.shell disabled-extensions "[\"ding@rastersoft.com\"]"
  gsettings set org.gnome.mutter dynamic-workspaces false
  gsettings set org.gnome.desktop.wm.preferences num-workspaces 4
  gsettings set org.gnome.mutter workspaces-only-on-primary true
  gnome-shell --headless --wayland --no-x11 --virtual-monitor 1920x1080 --virtual-monitor 1360x768 >> "$T/shell.log" 2>&1 &
  S=$!
  export WAYLAND_DISPLAY=wayland-0 GDK_BACKEND=wayland
  bash "$T/escenario.sh"
  kill $S; wait $S 2>/dev/null
' > "$T/results.txt" 2>"$T/err.txt"

# Fase X11 (la sesion de la maquina de referencia). Xvfb da un solo monitor:
# se comprueba que las reglas se disparan con ventanas X11 reales.
cat > "$T/x11.sh" <<'EOF'
eval "$(sed '/^for primario/,$d; /ventanas.js/d' "$T/escenario.sh")"
e "$X X._settings.set_strv('secondary-apps', ['XTerm']); X._settings.set_strv('app-workspaces', ['XTerm:3']); 1" >/dev/null
xterm -T x-term & XT=$!
check 'X11: un solo monitor, sin capa ni barra de mas' "LM.monitors.length === 1 && X._bottomBars.length === 1 && !X._sideIcons"
check 'X11: la ventana va a su escritorio y el usuario con ella' "W('x-term')?.get_workspace().index() === 2 && global.workspace_manager.get_active_workspace_index() === 2"
check 'X11: con un monitor no se la mueve de pantalla' "en(W('x-term'), 0) && tiene(BP, 'x-term')"
e "$X BP._openWindowMenu(BP._clockButton, W('x-term')); globalThis.__it = BP._windowMenu._getMenuItems().map(i => i.label?.text); 1" >/dev/null; sleep .6
check 'X11: con un monitor no se ofrece "Mover al otro monitor"' "globalThis.__it.includes('Mover a escritorio') && !globalThis.__it.includes('Mover al otro monitor')"
e "$X BP._windowMenu.close(1); 1" >/dev/null; sleep .6
kill "$XT"
EOF
if command -v xvfb-run >/dev/null 2>&1 && command -v xterm >/dev/null 2>&1; then
  echo '  -- X11' >> "$T/results.txt"
  # shellcheck disable=SC2016
  XDG_SESSION_TYPE=x11 xvfb-run -a -s '-screen 0 1280x800x24 +extension Composite' dbus-run-session -- bash -c '
    gsettings set org.gnome.shell enabled-extensions "[\"nebula-harness@test\", \"nebula-shell@nebula-os\"]"
    gsettings set org.gnome.shell disabled-extensions "[\"ding@rastersoft.com\"]"
    gnome-shell --x11 >> "$T/shell.log" 2>&1 &
    S=$!
    bash "$T/x11.sh"
    kill $S; wait $S 2>/dev/null
  ' >> "$T/results.txt" 2>>"$T/err.txt"
else
  echo '  INFO X11 omitido: faltan xvfb-run o xterm' >> "$T/results.txt"
fi
cat "$T/results.txt"
JS="$(grep -E 'JS ERROR|Nebula Shell:' "$T/shell.log" | grep -v 'nebula-harness' | sort | uniq -c | head -5)"
[[ -z "$JS" ]] && echo '  OK   sin errores de JS en el Shell' | tee -a "$T/results.txt" \
  || { echo "  FAIL errores de JS en el Shell:" | tee -a "$T/results.txt"; echo "$JS"; grep -A6 'JS ERROR' "$T/shell.log" | head -"${LINEAS:-20}"; }
P=$(grep -c '^  OK' "$T/results.txt"); F=$(grep -c '^  FAIL' "$T/results.txt")
[[ "$F" != 0 ]] && { echo '--- stderr / shell'; tail -5 "$T/err.txt"; tail -15 "$T/shell.log"; }
echo "MULTIMONITOR: $P OK / $F FAIL"
[[ "$F" == 0 && "$P" -gt 70 ]]
