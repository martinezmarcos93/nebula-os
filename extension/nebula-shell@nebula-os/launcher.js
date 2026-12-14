// Nebula Shell - lanzador con busqueda (incremento 2). Reemplaza al drawer:
// panel flotante a la derecha de la sidebar con un campo de busqueda y una
// lista plana de apps (icono + nombre + descripcion), como en la imagen
// objetivo ("Buscar aplicaciones...").
//
//   - clic en una categoria de la sidebar  -> abre filtrado a esa categoria
//   - escribir en el campo                  -> filtra sobre TODAS las apps
//   - Enter                                 -> lanza la primera de la lista
//   - clic en una fila                      -> lanza esa
//   - Esc (con foco en el panel) / Super+B  -> cierra
//
// "Clic afuera cierra" (R-303): un clic fuera del panel y de la sidebar, Esc
// o abrir el Overview cierran el lanzador, sin consumir el clic. Ver
// _installOutsideWatch().
//
// No reserva espacio (sin struts): las ventanas no se reacomodan.

import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import St from 'gi://St';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';
import * as BoxPointer from 'resource:///org/gnome/shell/ui/boxpointer.js';

import {flatApps, filterApps, hiddenApps, createDesktopShortcut} from './model.js';
import {runWithConfirmation} from './system-actions.js';
import {debug} from './debug.js';
import {isFavorite, toggleFavorite, setHidden, setCategoryOverride, categoryOverride, isTaskbarPinned, toggleTaskbarPinned, displayName, setDisplayName, moveApp, moveAppTo} from './state.js';
import {buildModel, launchEntry} from './model.js';
import {searchFiles} from './file-search.js';

const PANEL_WIDTH = 380;
const MAX_HEIGHT = 560;
const TOP_INSET = 118;
const PICKER_WIDTH = 240;       // panel lateral "Mover a categoria"
const DRAG_THRESHOLD = 6;       // px antes de que un clic pase a ser arrastre
const DRAG_EDGE = 36;           // px del borde de la lista que autodesplazan
const DRAG_SCROLL_STEP = 14;
const DRAG_SCROLL_MS = 30;
// Categorias cuyo orden no es del usuario (se calculan solas).
const FIXED_ORDER = new Set(['Recientes', 'Mis discos y nubes', 'Accesos rapidos']);
// No son destino valido de "Mover a categoria": se llenan solas.
const DYNAMIC_CATEGORIES = new Set(['Favoritos', 'Recientes', 'Mis discos y nubes', 'Accesos rapidos', 'Otras aplicaciones']);

const SAFE_ACTIONS = [
    ['Captura de pantalla', 'captura screenshot pantalla', 'nebula-screenshot full', 'camera-photo-symbolic', 'Capturar la pantalla completa'],
    ['Red y Wi-Fi', 'wifi red internet network', 'gnome-control-center network', 'network-wireless-symbolic', 'Configurar red y Wi-Fi'],
    ['Sonido', 'audio volumen sonido', 'gnome-control-center sound', 'audio-volume-high-symbolic', 'Configurar volumen y dispositivos de audio'],
    ['Bluetooth', 'bluetooth dispositivos', 'gnome-control-center bluetooth', 'bluetooth-active-symbolic', 'Configurar dispositivos Bluetooth'],
    ['Pantalla y brillo', 'pantalla monitor brillo display', 'gnome-control-center display', 'display-brightness-symbolic', 'Configurar monitores y brillo'],
    ['Fondo de escritorio', 'fondo wallpaper escritorio apariencia background', 'gnome-control-center background', 'preferences-desktop-wallpaper-symbolic', 'Cambiar el fondo de escritorio'],
    ['Archivos', 'archivos carpetas home documentos nautilus', 'nautilus', 'system-file-manager-symbolic', 'Abrir el gestor de archivos'],
    ['Papelera', 'papelera basura trash reciclaje', 'gio open trash:///', 'user-trash-symbolic', 'Abrir la papelera del sistema'],
    ['Configuración', 'configuracion ajustes settings', 'gnome-control-center', 'preferences-system-symbolic', 'Abrir la configuración de GNOME'],
    ['Aplicaciones ocultas', 'ocultas restaurar recuperar aplicaciones escondidas', '', 'view-reveal-symbolic', 'Restaurar aplicaciones ocultas'],
    ['Suspender', 'suspender suspensión sleep', 'systemctl suspend', 'media-playback-pause-symbolic', 'Suspender la sesión'],
    ['Cerrar sesión', 'cerrar sesion logout salir', 'gnome-session-quit --logout', 'system-log-out-symbolic', 'Cerrar la sesión actual'],
    ['Reiniciar', 'reiniciar reboot reinicio', 'gnome-session-quit --reboot', 'system-reboot-symbolic', 'Reiniciar el sistema'],
    ['Apagar', 'apagar shutdown poweroff apagar equipo', 'gnome-session-quit --power-off', 'system-shutdown-symbolic', 'Apagar el sistema'],
];

function safeActions(query) {
    const q = String(query ?? '').trim().toLowerCase();
    return SAFE_ACTIONS
        .filter(a => !q || (a[0] + ' ' + a[1] + ' ' + a[4]).toLowerCase().includes(q))
        .map(a => ({
            nombre: a[0],
            exec: a[2],
            icono: new Gio.ThemedIcon({name: a[3]}),
            desc: a[4],
            accion: true,
            destructiva: a[2].startsWith('gnome-session-quit'),
            ocultas: a[0] === 'Aplicaciones ocultas',
        }));
}

export class NebulaLauncher {
    constructor(extension, leftInset, onClose, getGuardActor, unredirect, getMonitor) {
        this._ext = extension;
        this._leftInset = leftInset;
        this._onClose = onClose ?? (() => {});
        // Devuelve un actor (la sidebar) cuyos clics NO deben cerrar el panel:
        // asi cambiar de categoria no lo cierra-y-reabre con parpadeo.
        this._getGuardActor = getGuardActor ?? (() => null);
        this._unredirect = unredirect;
        // Monitor de la sidebar duena: el panel se abre en esa pantalla, no
        // siempre en la primaria.
        this._getMonitor = getMonitor ?? (() => null);
        this._unredirectSignalId = 0;
        this._signalIds = [];
        this._model = [];
        this._flat = [];
        this._rows = [];
        this._firstApp = null;
        this._filterIndex = -1;
        this._stageCaptureId = 0;
        this._isOpen = false;   // estado explicito: NO depender de this._panel.visible
        this._lastMonitorLabel = 'n/a';
        this._toggleIdleId = 0;             // BUG-26: hide()+show() diferido de _present()
        this._focusGuard = false;           // true mientras el toggle mueve el foco (BUG-28)
        this._focusGuardId = 0;
        this._focusCheckId = 0;
        this._focusWindowId = 0;
        this._overviewId = 0;
        this._fileSearchProcess = null;
        this._fileSearchSerial = 0;
        this._fileResults = [];
        this._rowApps = [];                 // entrada de cada fila de _rows, en el mismo orden
        this._drag = null;                  // arrastre en curso (reordenar con el puntero)
        this._suppressClick = false;        // el clic que cierra un arrastre no lanza la app
        this._picker = null;                // panel lateral "Mover a categoria"
        this._pickerIdleId = 0;

        this._build();
    }

    _build() {
        this._panel = new St.BoxLayout({
            vertical: true,
            style_class: 'nebula-launcher',
            reactive: true,
            track_hover: true,
            width: PANEL_WIDTH,
            visible: false,
        });

        this._entry = new St.Entry({
            style_class: 'nebula-search',
            hint_text: 'Buscar aplicaciones...',
            can_focus: true,
            x_expand: true,
        });
        this._panel.add_child(this._entry);

        this._scroll = new St.ScrollView({
            style_class: 'nebula-results-scroll',
            x_expand: true,
            y_expand: true,
        });
        this._scroll.set_policy(St.PolicyType.NEVER, St.PolicyType.AUTOMATIC);
        this._results = new St.BoxLayout({vertical: true, style_class: 'nebula-results'});
        this._scroll.add_child(this._results);
        this._panel.add_child(this._scroll);

        // SIN trackFullscreen (R-301, FS-20): LayoutManager._updateVisibility()
        // hace `actor.visible = true` en cada apertura/cierre del Overview y en
        // cada cambio de pantalla completa, AUNQUE el lanzador este cerrado.
        // Medido en GNOME Shell 46 real: tras cerrar el Overview (que GNOME
        // muestra al iniciar cada sesion) el lanzador cerrado quedaba visible,
        // capturando clics, y reteniendo el unredirect. La pantalla completa la
        // maneja la sidebar (ver _syncFullscreen), que cierra el lanzador.
        Main.layoutManager.addChrome(this._panel, {
            affectsStruts: false,
            affectsInputRegion: true,
        });
        // El hold/release del unredirect de mutter queda atado a la visibilidad
        // real del panel (ver unredirect.js): cubre open()/close() y cualquier
        // show()/hide() que dispare GNOME por su cuenta.
        this._unredirectSignalId = this._unredirect.track(this._panel);

        const ct = this._entry.clutter_text;
        this._connect(ct, 'text-changed', () => this._rebuild());
        this._connect(ct, 'activate', () => {
            if (this._firstApp) {
                if (this._firstApp.archivo)
                    this._openUri(this._firstApp.uri);
                else if (this._firstApp.ocultas)
                    this._openHiddenAppsMenu(this._entry);
                else
                    launchEntry(this._firstApp);
                this.close('app-launch-enter');
            }
        });
        this._connect(this._panel, 'key-press-event', (_a, ev) => {
            if (ev.get_key_symbol() === Clutter.KEY_Escape) {
                this.close('escape-panel');
                return Clutter.EVENT_STOP;
            }
            return Clutter.EVENT_PROPAGATE;
        });
    }

    // --- API -----------------------------------------------------------
    //
    // Maquina de estados con UNA sola fuente de verdad: (_isOpen, _filterIndex).
    // Ningun metodo decide en base a this._panel.visible; el actor puede quedar
    // oculto por fuera (minimizar todo, grabador de pantalla, cambios de sesion)
    // sin que eso corrompa el estado logico.
    //
    //   toggle(i):  cerrado            -> open(i)
    //               abierto, i == filtro actual -> close()
    //               abierto, i != filtro actual -> recambiar contenido (sigue abierto)

    setModel(model) {
        this._model = model ?? [];
        this._flat = flatApps(this._model);
        if (this._isOpen)
            this._rebuild();
    }

    get visible() {
        return this._isOpen;
    }

    get filterIndex() {
        return this._isOpen ? this._filterIndex : -1;
    }

    toggle(categoryIndex = -1) {
        if (!this._isOpen) {
            this.open(categoryIndex);
            return;
        }
        if (this._filterIndex === categoryIndex) {
            this.close('category-toggle');
            return;
        }
        // Abierto + otra categoria: seguir abierto, recambiar el filtro/contenido.
        this._filterIndex = categoryIndex;
        this._entry.set_text('');
        this._relayout();
        this._rebuild();
        this._present();
        this._installOutsideWatch();
        debug(`SWITCH category=${categoryIndex} ` +
            `isOpen=${this._isOpen} visible=${this._panel?.visible} mapped=${this._panel?.mapped} ` +
            `pos=${JSON.stringify(this._panel?.get_position())} size=${JSON.stringify(this._panel?.get_size())} ` +
            `mon=${this._lastMonitorLabel}`);
    }

    open(categoryIndex = -1) {
        this._isOpen = true;
        this._filterIndex = categoryIndex;
        this._entry.set_text('');
        this._relayout();
        this._present();
        this._rebuild();
        this._entry.grab_key_focus();
        this._installOutsideWatch();
        debug(
            `OPEN category=${categoryIndex} ` +
            `isOpen=${this._isOpen} ` +
            `visible=${this._panel?.visible} mapped=${this._panel?.mapped} ` +
            `parent=${!!this._panel?.get_parent()} ` +
            `pos=${JSON.stringify(this._panel?.get_position())} ` +
            `size=${JSON.stringify(this._panel?.get_size())} ` +
            `mon=${this._lastMonitorLabel}`
        );
    }

    close(reason = 'unknown') {
        debug(
            `CLOSE reason=${reason} ` +
            `isOpen=${this._isOpen} ` +
            `filter=${this._filterIndex} ` +
            `visible=${this._panel?.visible}`
        );
        this._removeOutsideWatch();
        this._closeCategoryPicker();
        this._dragEnd(false);
        const wasOpen = this._isOpen;
        // El estado logico se sincroniza SIEMPRE, pase lo que pase con el actor.
        this._isOpen = false;
        this._filterIndex = -1;
        if (this._panel) {
            this._panel.hide();
            Main.layoutManager._queueUpdateRegions?.();
        }
        if (wasOpen)
            this._onClose();
    }

    // Deja el panel efectivamente presente y al frente. Reparo defensivo para
    // "se minimizo todo / grabador activo": el chrome puede quedar sin parent o
    // por detras. NO es la solucion al bug de estado, es un seguro.
    _present() {
        if (this._panel && !this._panel.get_parent()) {
            Main.layoutManager.addChrome(this._panel, {
                affectsStruts: false,
                affectsInputRegion: true,
            });
        }
        this._panel.show();
        this._panel.opacity = 255;
        this._panel.reactive = true;
        const parent = this._panel.get_parent();
        if (parent)
            parent.set_child_above_sibling(this._panel, null);   // raise_top() fue removido en GNOME 46
        // BUG-24 (docs/BUGS.md): forzar el recalculo de la region de input.
        // Sin esto, un clic que llega muy pronto despues de abrir puede
        // seguir pasando a la ventana de atras (mismo fix que usa
        // dash-to-dock para este problema conocido de layout.js).
        Main.layoutManager._queueUpdateRegions?.();
        // Toggle de visibilidad: la señal real que espera LayoutManager para
        // recalcular la region (no alcanza con _queueUpdateRegions sola en
        // ciclos repetidos de abrir/cerrar).
        //
        // BUG-26 (docs/BUGS.md): este hide()+show() causo un segfault
        // nativo real en mutter cuando corria sincronicamente desde un
        // contexto de evento/frame nativo (confirmado con gdb sobre el
        // coredump). Diferido a GLib.idle_add corre ya fuera de ese contexto.
        if (this._toggleIdleId)
            GLib.source_remove(this._toggleIdleId);
        this._toggleIdleId = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this._toggleIdleId = 0;
            if (!this._isOpen || !this._panel)
                return GLib.SOURCE_REMOVE;
            // BUG-28: ocultar el panel le saca el foco al buscador y mutter
            // se lo devuelve a la ventana de atras. Se recupera tras el
            // toggle; mientras tanto ese cambio de foco no cuenta como "clic
            // afuera" (ver _installOutsideWatch).
            this._focusGuard = true;
            this._panel.hide();
            this._panel.show();
            this._entry?.grab_key_focus();
            if (this._focusGuardId)
                GLib.source_remove(this._focusGuardId);
            this._focusGuardId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 250, () => {
                this._focusGuardId = 0;
                this._focusGuard = false;
                return GLib.SOURCE_REMOVE;
            });
            return GLib.SOURCE_REMOVE;
        });
    }

    // Cierra al hacer clic fuera del panel (y fuera de la sidebar), con Esc o
    // al abrir el Overview, sin depender del foco de teclado (R-303).
    //   - captured-event del stage: clics sobre el chrome del Shell y Esc.
    //   - notify::focus-window: en X11 el stage NO ve los clics sobre ventanas
    //     normales; lo que se ve es que una ventana toma el foco. Se evalua
    //     diferido, para no cerrar por el paso transitorio del foco al abrir.
    //   - overview showing: el Overview tapa el panel.
    _installOutsideWatch() {
        this._installStageCapture();
        if (!this._focusWindowId) {
            this._focusWindowId = global.display.connect('notify::focus-window', () => {
                if (!this._isOpen || this._focusGuard || this._focusCheckId)
                    return;
                this._focusCheckId = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
                    this._focusCheckId = 0;
                    if (this._isOpen && !this._focusGuard && global.display.focus_window)
                        this.close('focus-window');
                    return GLib.SOURCE_REMOVE;
                });
            });
        }
        if (!this._overviewId)
            this._overviewId = Main.overview.connect('showing', () => this.close('overview'));
    }

    _removeOutsideWatch() {
        this._removeStageCapture();
        if (this._focusWindowId) {
            global.display.disconnect(this._focusWindowId);
            this._focusWindowId = 0;
        }
        if (this._overviewId) {
            Main.overview.disconnect(this._overviewId);
            this._overviewId = 0;
        }
        for (const key of ['_focusCheckId', '_focusGuardId']) {
            if (this[key]) {
                GLib.source_remove(this[key]);
                this[key] = 0;
            }
        }
        this._focusGuard = false;
    }

    _installStageCapture() {
        if (this._stageCaptureId)
            return;
        this._stageCaptureId = global.stage.connect('captured-event', (_a, ev) => {
            const t = ev.type();
            if (t === Clutter.EventType.KEY_PRESS &&
                ev.get_key_symbol() === Clutter.KEY_Escape) {
                if (this._picker) {
                    this._closeCategoryPicker();
                    return Clutter.EVENT_STOP;
                }
                this.close('escape-stage');
                return Clutter.EVENT_STOP;
            }
            if (t !== Clutter.EventType.BUTTON_PRESS &&
                t !== Clutter.EventType.TOUCH_BEGIN)
                return Clutter.EVENT_PROPAGATE;

            const target = global.stage.get_event_actor
                ? global.stage.get_event_actor(ev)
                : ev.get_source();
            if (this._picker && !this._isDescendant(this._picker, target))
                this._closeCategoryPicker();
            if (this._isDescendant(this._picker, target) ||
                this._isDescendant(this._panel, target) ||
                this._isDescendant(this._getGuardActor(), target))
                return Clutter.EVENT_PROPAGATE;

            this.close('outside-click');
            return Clutter.EVENT_PROPAGATE;   // no nos comemos el clic de afuera
        });
    }

    _removeStageCapture() {
        if (this._stageCaptureId) {
            global.stage.disconnect(this._stageCaptureId);
            this._stageCaptureId = 0;
        }
    }

    _isDescendant(ancestor, actor) {
        if (!ancestor || !actor)
            return false;
        for (let a = actor; a; a = a.get_parent()) {
            if (a === ancestor)
                return true;
        }
        return false;
    }

    relayoutIfVisible() {
        if (this._isOpen)
            this._relayout();
    }

    // --- interno ------------------------------------------------

    _monitor() {
        const lm = Main.layoutManager;
        return this._getMonitor() ?? lm.primaryMonitor ?? lm.monitors?.[lm.primaryIndex] ??
            lm.monitors?.[0] ?? null;
    }

    _relayout() {
        // Igual que la sidebar: fallback en cadena, NUNCA salir sin posicionar.
        // Un primaryMonitor null (reconfiguracion de pantallas al minimizar todo
        // o al arrancar el grabador) dejaba el panel clavado en (0,0), tapado
        // por la sidebar -> "el submenu no aparece".
        const m = this._monitor();
        const mx = m?.x ?? 0;
        const my = m?.y ?? 0;
        const mh = m?.height ?? 720;
        const h = Math.min(MAX_HEIGHT, Math.floor(mh * 0.7));
        this._panel.set_position(mx + this._leftInset + 14, my + TOP_INSET);
        this._panel.set_height(h);
        this._lastMonitorLabel = m ? `${mx},${my} ${m.width}x${mh}` : 'FALLBACK(none)';
    }

    _baseList() {
        if (this._entry.get_text().trim())
            return this._flat;
        if (this._filterIndex >= 0 && this._filterIndex < this._model.length)
            return this._model[this._filterIndex].apps;
        return this._flat;
    }

    _cancelFileSearch() {
        this._fileSearchSerial++;
        if (this._fileSearchProcess) {
            try { this._fileSearchProcess.force_exit(); } catch (_e) {}
            this._fileSearchProcess = null;
        }
    }

    _fileEntries(uris) {
        return uris.map(uri => {
            let nombre = uri;
            let icono = new Gio.ThemedIcon({name: 'text-x-generic-symbolic'});
            try {
                const file = Gio.File.new_for_uri(uri);
                nombre = file.get_basename() || uri;
                const info = file.query_info('standard::type,standard::content-type', Gio.FileQueryInfoFlags.NONE, null);
                if (info.get_file_type() === Gio.FileType.DIRECTORY)
                    icono = new Gio.ThemedIcon({name: 'folder-symbolic'});
                else
                    icono = new Gio.ThemedIcon({name: 'text-x-generic-symbolic'});
            } catch (_e) {}
            return {
                nombre,
                exec: '',
                uri,
                icono,
                desc: uri,
                archivo: true,
                categoria: 'Archivos',
            };
        });
    }

    _openUri(uri) {
        if (!uri)
            return;
        try {
            Gio.AppInfo.launch_default_for_uri(uri, global.create_app_launch_context(0, -1));
        } catch (e) {
            console.error(`Nebula Shell: no se pudo abrir ${uri}: ${e}`);
        }
    }

    _openHiddenAppsMenu(source) {
        const menu = new PopupMenu.PopupMenu(source, 0.5, St.Side.TOP);
        Main.uiGroup.add_child(menu.actor);
        menu.actor.hide();
        Main.panel.menuManager.addMenu(menu);

        const apps = hiddenApps(this._ext.path);
        if (apps.length === 0) {
            const empty = new PopupMenu.PopupMenuItem('No hay aplicaciones ocultas');
            empty.setSensitive(false);
            menu.addMenuItem(empty);
        } else {
            for (const app of apps) {
                const item = new PopupMenu.PopupImageMenuItem(app.nombre, app.icono);
                item.connect('activate', () => {
                    setHidden(app.exec, false);
                    this.setModel(buildModel(this._ext.path));
                });
                menu.addMenuItem(item);
            }
        }
        menu.connect('open-state-changed', (_menu, isOpen) => {
            if (!isOpen)
                menu.destroy();
        });
        menu.open(BoxPointer.PopupAnimation.FULL);
    }

    _rebuild(fromFileCallback = false) {
        if (!fromFileCallback) {
            this._cancelFileSearch();
            this._fileResults = [];
        }
        this._results.destroy_all_children();
        this._dragEnd(false);
        this._suppressClick = false;
        this._rows = [];
        this._rowApps = [];
        this._firstApp = null;

        const query = this._entry.get_text();
        const appResults = filterApps(this._baseList(), query);
        const actionResults = this._filterIndex < 0 ? safeActions(query) : [];
        const list = [...actionResults, ...this._fileResults, ...appResults];
        if (list.length === 0) {
            this._results.add_child(new St.Label({
                text: query.trim().length >= 2 ? 'Sin resultados' : 'Sin resultados',
                style_class: 'nebula-result-empty',
            }));
        } else {
            this._firstApp = list[0];
            for (const app of list) {
                const btn = new St.Button({
                    style_class: 'nebula-result',
                    can_focus: true,
                    x_expand: true,
                });
                const box = new St.BoxLayout({
                    style_class: 'nebula-result-box',
                    x_expand: true,
                    x_align: Clutter.ActorAlign.FILL,
                });
                // Columna fija para todos los iconos: no dejar que el tamano
                // natural del GIcon desplace el inicio del texto de cada fila.
                const iconSlot = new St.Widget({
                    style_class: 'nebula-result-icon-slot',
                    width: 36,
                    x_expand: false,
                    y_expand: false,
                    layout_manager: new Clutter.BinLayout(),
                });
                iconSlot.add_child(new St.Icon({
                    gicon: app.icono,
                    icon_size: 28,
                    style_class: 'nebula-result-icon',
                    x_align: Clutter.ActorAlign.CENTER,
                    y_align: Clutter.ActorAlign.CENTER,
                }));
                box.add_child(iconSlot);
                const txt = new St.BoxLayout({
                    vertical: true,
                    y_align: Clutter.ActorAlign.CENTER,
                    x_expand: true,
                    x_align: Clutter.ActorAlign.FILL,
                });
                txt.add_child(new St.Label({text: app.nombre, style_class: 'nebula-result-name'}));
                if (app.desc) {
                    txt.add_child(new St.Label({
                        text: app.desc,
                        style_class: 'nebula-result-desc',
                    }));
                }
                box.add_child(txt);
                btn.set_child(box);
                btn.connect('clicked', () => {
                    if (this._suppressClick) {
                        this._suppressClick = false;
                        return;
                    }
                    if (app.archivo)
                        this._openUri(app.uri);
                    else if (app.ocultas)
                        this._openHiddenAppsMenu(btn);
                    else if (app.accion)
                        runWithConfirmation(app.nombre, app.exec);
                    else
                        launchEntry(app);
                    this.close(app.archivo ? 'file-open' : 'app-launch');
                });
                btn.connect('button-press-event', (_actor, event) => {
                    if (app.accion || app.archivo || app.ocultas)
                        return Clutter.EVENT_PROPAGATE;
                    if (event.get_button() === 1 && this._canReorder()) {
                        this._dragArm(btn, event);
                        return Clutter.EVENT_PROPAGATE;   // el clic simple sigue lanzando la app
                    }
                    if (event.get_button() !== 3)
                        return Clutter.EVENT_PROPAGATE;
                    this._openAppMenu(btn, app);
                    return Clutter.EVENT_STOP;
                });
                this._results.add_child(btn);
                this._rows.push(btn);
                this._rowApps.push(app);
            }
        }

        // Solo el modo global consulta archivos. Las categorias siguen siendo
        // rapidas y deterministas, sin disparar consultas al indice por cada
        // submenu abierto.
        if (!fromFileCallback && this._filterIndex < 0 && query.trim().length >= 2) {
            const serial = this._fileSearchSerial;
            this._fileSearchProcess = searchFiles(query, uris => {
                this._fileSearchProcess = null;
                if (serial !== this._fileSearchSerial || !this._isOpen)
                    return;
                this._fileResults = this._fileEntries(uris);
                this._rebuild(true);
            });
        }
    }

    // --- panel lateral "Mover a categoria" ------------------------------

    _addPickerIdle(cb) {
        if (this._pickerIdleId)
            GLib.source_remove(this._pickerIdleId);
        this._pickerIdleId = GLib.idle_add(GLib.PRIORITY_DEFAULT_IDLE, () => {
            this._pickerIdleId = 0;
            if (this._isOpen)
                cb();
            return GLib.SOURCE_REMOVE;
        });
    }

    _openCategoryPicker(source, app) {
        this._closeCategoryPicker();
        const picker = new St.BoxLayout({
            vertical: true,
            style_class: 'nebula-launcher nebula-picker',
            reactive: true,
            track_hover: true,
            width: PICKER_WIDTH,
        });
        picker.add_child(new St.Label({
            text: `Mover «${app.nombre}» a`,
            style_class: 'nebula-picker-title',
        }));
        const scroll = new St.ScrollView({
            style_class: 'nebula-results-scroll',
            x_expand: true,
            y_expand: true,
        });
        scroll.set_policy(St.PolicyType.NEVER, St.PolicyType.AUTOMATIC);
        const list = new St.BoxLayout({vertical: true, style_class: 'nebula-results'});
        scroll.add_child(list);
        picker.add_child(scroll);

        const choose = categoryName => this._addPickerIdle(() => {
            this._closeCategoryPicker();
            setCategoryOverride(app.exec, categoryName);
            this.setModel(buildModel(this._ext.path));
        });
        const addRow = (text, current, onClick) => {
            const row = new St.Button({
                style_class: 'nebula-result nebula-picker-row',
                can_focus: true,
                x_expand: true,
                label: current ? `✓  ${text}` : text,
            });
            row.connect('clicked', onClick);
            list.add_child(row);
        };
        for (const category of this._model) {
            if (DYNAMIC_CATEGORIES.has(category.nombre))
                continue;
            addRow(category.nombre, app.categoria === category.nombre,
                () => choose(category.nombre));
        }
        if (categoryOverride(app.exec))
            addRow('Restaurar categoría original', false, () => choose(null));

        // A la derecha del lanzador, a la altura de la fila; si no entra hacia
        // abajo se sube hasta que entre. Nunca se sale del monitor.
        const m = this._monitor();
        const [panelX, panelY] = this._panel.get_position();
        const panelH = this._panel.height;
        const [, rowY] = source.get_transformed_position();
        const monBottom = (m?.y ?? 0) + (m?.height ?? 720) - 12;
        const [, natural] = picker.get_preferred_height(PICKER_WIDTH);
        const height = Math.min(natural, panelH, monBottom - panelY);
        const y = Math.max(panelY, Math.min(rowY, monBottom - height));
        picker.set_position(panelX + PANEL_WIDTH + 10, y);
        picker.set_height(height);

        Main.layoutManager.addChrome(picker, {
            affectsStruts: false,
            affectsInputRegion: true,
        });
        this._picker = picker;
        const parent = picker.get_parent();
        if (parent)
            parent.set_child_above_sibling(picker, null);
        Main.layoutManager._queueUpdateRegions?.();
    }

    _closeCategoryPicker() {
        if (!this._picker)
            return;
        const picker = this._picker;
        this._picker = null;
        Main.layoutManager.removeChrome(picker);
        picker.destroy();
        Main.layoutManager._queueUpdateRegions?.();
    }

    // --- reordenar con el puntero ---------------------------------------
    //
    // Se arma al presionar el boton 1 sobre una fila y pasa a ser arrastre al
    // moverse mas de DRAG_THRESHOLD px. Mientras dura, la fila sigue al puntero
    // y las demas se corren para abrirle el hueco. Al soltar se guarda el orden
    // (state.js, moveAppTo) en un idle: reconstruir la lista destruye las filas
    // y no debe pasar dentro del evento (BUG-26).

    _canReorder() {
        if (!this._isOpen || this._entry.get_text().trim() || this._filterIndex < 0)
            return false;
        const cat = this._model[this._filterIndex];
        return !!cat && !FIXED_ORDER.has(cat.nombre) && cat.apps.length > 1;
    }

    _dragArm(btn, event) {
        this._dragEnd(false);
        this._suppressClick = false;
        const index = this._rows.indexOf(btn);
        if (index < 0 || this._rows.length < 2)
            return;
        const adj = this._scroll.vadjustment ?? this._scroll.vscroll?.adjustment ?? null;
        const [, y] = event.get_coords();
        this._drag = {
            btn, index, target: index, active: false,
            startY: y, lastY: y,
            startScroll: adj?.value ?? 0,
            adj,
            step: this._rows.length > 1
                ? this._rows[1].get_y() - this._rows[0].get_y()
                : btn.get_height(),
            scrollId: 0,
            captureId: global.stage.connect('captured-event', (_a, ev) => this._dragEvent(ev)),
        };
    }

    _dragEvent(ev) {
        const d = this._drag;
        if (!d)
            return Clutter.EVENT_PROPAGATE;
        const t = ev.type();
        if (t === Clutter.EventType.MOTION) {
            d.lastY = ev.get_coords()[1];
            this._dragMove();
        } else if (t === Clutter.EventType.BUTTON_RELEASE) {
            this._dragEnd(true);
        }
        return Clutter.EVENT_PROPAGATE;
    }

    _dragMove() {
        const d = this._drag;
        const scrolled = (d.adj?.value ?? 0) - d.startScroll;
        const dy = d.lastY - d.startY + scrolled;
        if (!d.active) {
            if (Math.abs(dy) < DRAG_THRESHOLD)
                return;
            d.active = true;
            d.btn.add_style_class_name('nebula-result-dragging');
            d.scrollId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, DRAG_SCROLL_MS, () => {
                if (!this._drag)
                    return GLib.SOURCE_REMOVE;
                this._dragAutoScroll();
                return GLib.SOURCE_CONTINUE;
            });
        }
        const last = this._rows.length - 1;
        // Posicion de la fila arrastrada, acotada a la lista.
        const lo = -d.index * d.step;
        const hi = (last - d.index) * d.step;
        const shift = Math.max(lo, Math.min(hi, dy));
        d.btn.translation_y = shift;
        const target = Math.max(0, Math.min(last, d.index + Math.round(shift / d.step)));
        d.target = target;
        this._rows.forEach((row, i) => {
            if (row === d.btn)
                return;
            let offset = 0;
            if (d.target > d.index && i > d.index && i <= d.target)
                offset = -d.step;
            else if (d.target < d.index && i < d.index && i >= d.target)
                offset = d.step;
            row.ease({translation_y: offset, duration: 120, mode: Clutter.AnimationMode.EASE_OUT_QUAD});
        });
    }

    // Arrastrando cerca del borde de la lista, la desplaza (sino no se puede
    // llevar una app mas alla de lo que se ve).
    _dragAutoScroll() {
        const d = this._drag;
        if (!d?.active || !d.adj)
            return;
        const [, top] = this._scroll.get_transformed_position();
        const bottom = top + this._scroll.height;
        let delta = 0;
        if (d.lastY < top + DRAG_EDGE)
            delta = -DRAG_SCROLL_STEP;
        else if (d.lastY > bottom - DRAG_EDGE)
            delta = DRAG_SCROLL_STEP;
        if (!delta)
            return;
        const next = Math.max(d.adj.lower, Math.min(d.adj.upper - d.adj.page_size, d.adj.value + delta));
        if (next === d.adj.value)
            return;
        d.adj.value = next;
        this._dragMove();
    }

    /** Termina el arrastre. Con `commit`, si hubo movimiento guarda el orden. */
    _dragEnd(commit) {
        const d = this._drag;
        if (!d)
            return;
        this._drag = null;
        if (d.captureId)
            global.stage.disconnect(d.captureId);
        if (d.scrollId)
            GLib.source_remove(d.scrollId);
        if (!d.active)
            return;
        this._suppressClick = true;   // el soltar emite 'clicked' en la fila: no lanzar la app
        for (const row of this._rows) {
            if (row === d.btn)
                row.remove_style_class_name('nebula-result-dragging');
            row.remove_all_transitions();
            row.translation_y = 0;
        }
        const app = this._rowApps[d.index];
        const cat = this._model[this._filterIndex];
        if (!commit || !app || !cat || d.target === d.index)
            return;
        const visible = cat.apps.map(a => a.exec);
        this._addPickerIdle(() => {
            if (moveAppTo(cat.nombre, app.exec, d.target, visible))
                this.setModel(buildModel(this._ext.path));
        });
    }

    _openAppMenu(source, app) {
        const menu = new PopupMenu.PopupMenu(source, 0.5, St.Side.TOP);
        Main.uiGroup.add_child(menu.actor);
        menu.actor.hide();
        Main.panel.menuManager.addMenu(menu);
        const favorite = new PopupMenu.PopupMenuItem(
            isFavorite(app.exec) ? 'Quitar de favoritos' : 'Agregar a favoritos',
        );
        favorite.connect('activate', () => {
            toggleFavorite(app.exec);
            this.setModel(buildModel(this._ext.path));
        });
        menu.addMenuItem(favorite);

        // Las categorias van en un panel al costado (no en un submenu que se
        // despliega hacia abajo y se sale de la pantalla).
        const move = new PopupMenu.PopupMenuItem('Mover a categoría  ›');
        move.connect('activate', () => {
            this._addPickerIdle(() => this._openCategoryPicker(source, app));
        });
        menu.addMenuItem(move);

        const hide = new PopupMenu.PopupMenuItem('Ocultar aplicación');
        hide.connect('activate', () => {
            setHidden(app.exec, true);
            this.setModel(buildModel(this._ext.path));
            if (this._isOpen)
                this._rebuild();
        });
        menu.addMenuItem(hide);
        menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        const launchItem = new PopupMenu.PopupMenuItem('Abrir nueva ventana');
        launchItem.connect('activate', () => launchEntry(app, true));
        menu.addMenuItem(launchItem);

        if (app.categoria && !['Favoritos','Recientes'].includes(app.categoria)) {
            const visible = () => (this._model.find(c => c.nombre === app.categoria)?.apps ?? []).map(a => a.exec);
            const up = new PopupMenu.PopupMenuItem('Subir en la categoría');
            up.connect('activate', () => {
                moveApp(app.categoria, app.exec, -1, visible());
                this.setModel(buildModel(this._ext.path));
            });
            menu.addMenuItem(up);
            const down = new PopupMenu.PopupMenuItem('Bajar en la categoría');
            down.connect('activate', () => {
                moveApp(app.categoria, app.exec, 1, visible());
                this.setModel(buildModel(this._ext.path));
            });
            menu.addMenuItem(down);
        }

        const pin = new PopupMenu.PopupMenuItem(
            isTaskbarPinned(app.exec) ? 'Quitar de la taskbar' : 'Anclar a la taskbar',
        );
        pin.connect('activate', () => toggleTaskbarPinned(app.exec));
        menu.addMenuItem(pin);

        const renameRow = new PopupMenu.PopupBaseMenuItem({activate: false});
        const renameEntry = new St.Entry({
            text: displayName(app.exec) ?? app.nombre,
            hint_text: 'Nombre visual',
            can_focus: true,
            x_expand: true,
        });
        const saveName = new St.Button({
            label: 'Guardar',
            can_focus: true,
            style_class: 'nebula-rename-save',
        });
        renameRow.add_child(renameEntry);
        renameRow.add_child(saveName);
        const save = () => {
            const value = renameEntry.get_text().trim();
            if (value) {
                setDisplayName(app.exec, value);
                this.setModel(buildModel(this._ext.path));
            }
            menu.close();
        };
        saveName.connect('clicked', save);
        renameEntry.clutter_text.connect('activate', save);
        menu.addMenuItem(renameRow);

        const rename = new PopupMenu.PopupMenuItem('Restaurar nombre original');
        rename.setSensitive(Boolean(displayName(app.exec)));
        rename.connect('activate', () => {
            setDisplayName(app.exec, null);
            this.setModel(buildModel(this._ext.path));
        });
        menu.addMenuItem(rename);

        const shortcut = new PopupMenu.PopupMenuItem('Crear acceso directo en el escritorio');
        shortcut.connect('activate', () => {
            createDesktopShortcut(app.exec);
        });
        menu.addMenuItem(shortcut);
        menu.connect('open-state-changed', (_menu, isOpen) => {
            if (!isOpen)
                menu.destroy();
        });
        menu.open(BoxPointer.PopupAnimation.FULL);
    }

    _connect(target, signal, cb) {
        const cid = target.connect(signal, cb);
        this._signalIds.push([target, cid]);
        return cid;
    }

    destroy() {
        this._isOpen = false;
        this._cancelFileSearch();
        this._fileResults = [];
        if (this._toggleIdleId) {
            GLib.source_remove(this._toggleIdleId);
            this._toggleIdleId = 0;
        }
        this._removeOutsideWatch();
        this._closeCategoryPicker();
        this._dragEnd(false);
        if (this._pickerIdleId) {
            GLib.source_remove(this._pickerIdleId);
            this._pickerIdleId = 0;
        }
        for (const [target, id] of this._signalIds)
            target.disconnect(id);
        this._signalIds = [];
        if (this._panel) {
            // Desconectar y liberar el unredirect ANTES de destruir el actor:
            // untrack() necesita leerle `visible` todavia vivo.
            this._unredirect?.untrack(this._panel, this._unredirectSignalId);
            Main.layoutManager.removeChrome(this._panel);
            this._panel.destroy();
            this._panel = null;
        }
        this._unredirect = null;
        this._model = [];
        this._flat = [];
        this._rows = [];
        this._firstApp = null;
        this._entry = null;
        this._ext = null;
    }
}
