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
X="const X=Main.extensionManager.lookup('nebula-shell@nebula-os').stateObj; const LM=Main.layoutManager; const P=LM.primaryIndex; const O=1-P; const BP=X._bottomBars[P]; const BO=X._bottomBars[O]; const SP=X._sidebars[P]; const SO=X._sidebars[O]; const W=t=>global.get_window_actors().map(a=>a.meta_window).find(w=>w.get_title()===t); const tiene=(b,t)=>[...b._windowItems.keys()].includes(W(t));"
check(){ local r i; for i in $(seq 1 14); do r="$(e "$X ($2) ? 'SI' : 'NO'")"; [[ "$r" == *SI* ]] && { ok "$1"; return; }; sleep .3; done; bad "$1 (obtuve: $r)"; }
en_monitor(){ echo "(() => { const m = LM.monitors[$2], [x, y] = $1.get_position(); return x >= m.x && x + $1.width <= m.x + m.width && y >= m.y && y + $1.height <= m.y + m.height; })()"; }
for _ in $(seq 1 80); do [[ "$(e '1+1')" == 2 ]] && break; sleep .5; done
[[ "$(e '1+1')" == 2 ]] || { bad 'GNOME Shell no responde por D-Bus'; exit 1; }
sleep 1; e 'Main.overview.hide(); 1' >/dev/null
gjs "$T/ventanas.js" >/dev/null 2>&1 &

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

echo '  -- se desconecta el segundo monitor'
gjs "$T/pantallas.js" 0 1 || bad 'no se pudo quitar el monitor'
check 'queda una barra completa y una sidebar' "LM.monitors.length === 1 && X._bottomBars.length === 1 && X._sidebars.length === 1 && BP._wsBox.visible && SP._ownsKeybinding"
check 'ninguna ventana queda fuera de la barra' "tiene(BP, 'mm-a') && tiene(BP, 'mm-b')"
gjs "$T/pantallas.js" 1 2 || bad 'no se pudo volver a conectar'
check 'al reconectar vuelven las dos barras' "LM.monitors.length === 2 && X._bottomBars.length === 2 && BP._wsBox.visible && !BO._wsBox.visible"
e "Main.extensionManager.disableExtension('nebula-shell@nebula-os'); 1" >/dev/null; sleep 1
r="$(e "const X=Main.extensionManager.lookup('nebula-shell@nebula-os').stateObj; X._bottomBars.length + X._sidebars.length === 0 ? 'SI' : 'NO'")"
[[ "$r" == *SI* ]] && ok 'disable() limpia las dos pantallas' || bad "disable() ($r)"
EOF

# shellcheck disable=SC2016
dbus-run-session -- bash -c '
  gsettings set org.gnome.shell disable-user-extensions false
  gsettings set org.gnome.shell enabled-extensions "[\"nebula-harness@test\", \"nebula-shell@nebula-os\"]"
  gsettings set org.gnome.shell disabled-extensions "[\"ding@rastersoft.com\"]"
  gsettings set org.gnome.mutter workspaces-only-on-primary true
  gnome-shell --headless --wayland --no-x11 --virtual-monitor 1920x1080 --virtual-monitor 1360x768 >> "$T/shell.log" 2>&1 &
  S=$!
  export WAYLAND_DISPLAY=wayland-0 GDK_BACKEND=wayland
  bash "$T/escenario.sh"
  kill $S; wait $S 2>/dev/null
' > "$T/results.txt" 2>"$T/err.txt"
cat "$T/results.txt"
JS="$(grep -E 'JS ERROR|Nebula Shell:' "$T/shell.log" | grep -v 'nebula-harness' | sort | uniq -c | head -5)"
[[ -z "$JS" ]] && echo '  OK   sin errores de JS en el Shell' | tee -a "$T/results.txt" \
  || { echo "  FAIL errores de JS en el Shell:" | tee -a "$T/results.txt"; echo "$JS"; grep -A6 'JS ERROR' "$T/shell.log" | head -"${LINEAS:-20}"; }
P=$(grep -c '^  OK' "$T/results.txt"); F=$(grep -c '^  FAIL' "$T/results.txt")
[[ "$F" != 0 ]] && { echo '--- stderr / shell'; tail -5 "$T/err.txt"; tail -15 "$T/shell.log"; }
echo "MULTIMONITOR: $P OK / $F FAIL"
[[ "$F" == 0 && "$P" -gt 30 ]]
