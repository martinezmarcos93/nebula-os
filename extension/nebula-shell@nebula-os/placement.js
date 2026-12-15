// Nebula Shell - cada ventana nueva en su pantalla y en su escritorio.
//
//   secondary-apps / primary-apps   monitor fijo (p. ej. terminales / navegador)
//   app-workspaces                  escritorio fijo en el primario ("Game:2")
//   carpetas                        en la pantalla donde se pidieron
//
// Solo actua al ABRIRSE una ventana: si despues el usuario la mueve, queda
// donde la dejo. Con un solo monitor solo cuentan los escritorios.

import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Shell from 'gi://Shell';

import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import {monitorFor, workspaceFor} from './placement-rules.js';

// Cuanto vale "la carpeta se pidio en esta pantalla": abrir Archivos en frio o
// una unidad de red puede tardar varios segundos.
const REQUEST_US = 8 * 1000 * 1000;

let _settings = null;
let _request = null;   // {monitor, at}

/** Primer monitor que no es el primario, o -1. */
export function secondaryIndex() {
    const {monitors, primaryIndex} = Main.layoutManager;
    return monitors.findIndex((_m, i) => i !== primaryIndex);
}

/** Nebula va a abrir algo: recuerda en que pantalla esta el usuario. */
export function noteLaunch() {
    _request = {monitor: global.display.get_current_monitor(), at: GLib.get_monotonic_time()};
    return _request.monitor;
}

export function describeWindow(window) {
    let app = null;
    try {
        app = Shell.WindowTracker.get_default().get_window_app(window);
    } catch (_e) {
        // sin app asociada: alcanza con la clase de la ventana
    }
    return {
        categories: (app?.get_app_info?.()?.get_categories?.() ?? '').split(';').filter(Boolean),
        wmClass: window.get_wm_class?.() ?? '',
        appId: app?.get_id?.() ?? '',
    };
}

/** La ventana esta en el escritorio que tiene asignado (app-workspaces). */
export function isAtHome(window) {
    if (!_settings || window.is_on_all_workspaces())
        return false;
    const home = workspaceFor(_settings.get_strv('app-workspaces'), describeWindow(window),
        global.workspace_manager.get_n_workspaces());
    return home >= 0 && window.get_workspace()?.index() === home;
}

export class WindowPlacement {
    constructor(settings) {
        _settings = settings;
        this._frames = new Map();   // actor -> id de 'first-frame'
        this._idles = new Set();
        this._createdId = global.display.connect('window-created', (_d, window) => this._watch(window));
    }

    // Antes del primer cuadro Mutter todavia puede reubicar la ventana (y en
    // Wayland no se conoce su clase): se espera a que se dibuje. El cambio va
    // en un idle: nunca tocar ventanas dentro del emisor nativo (BUG-26).
    _watch(window) {
        const actor = window.get_compositor_private();
        if (!actor)
            return;
        const forget = () => {
            actor.disconnect(id);
            actor.disconnect(gone);
            this._frames.delete(actor);
        };
        const id = actor.connect('first-frame', () => {
            forget();
            const idle = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
                this._idles.delete(idle);
                this._place(window);
                return GLib.SOURCE_REMOVE;
            });
            this._idles.add(idle);
        });
        const gone = actor.connect('destroy', forget);
        this._frames.set(actor, forget);
    }

    _place(window) {
        try {
            if (!window.get_compositor_private() || window.get_window_type() !== Meta.WindowType.NORMAL ||
                window.get_transient_for() || window.is_skip_taskbar())
                return;
            // Con el boton apretado se esta arrastrando una pestaña afuera de su
            // ventana: el usuario ya esta eligiendo el lugar.
            if (global.get_pointer()[2] & Clutter.ModifierType.BUTTON1_MASK)
                return;
            const who = describeWindow(window);
            const primary = Main.layoutManager.primaryIndex;
            const fresh = _request && GLib.get_monotonic_time() - _request.at < REQUEST_US;
            const monitor = monitorFor(who, {
                primary,
                secondary: secondaryIndex(),
                requested: fresh ? _request.monitor : global.display.get_current_monitor(),
                primaryApps: _settings.get_strv('primary-apps'),
                secondaryApps: _settings.get_strv('secondary-apps'),
            });
            if (monitor >= 0 && monitor !== window.get_monitor())
                window.move_to_monitor(monitor);
            this._toWorkspace(window, who, monitor >= 0 ? monitor : window.get_monitor());
        } catch (e) {
            console.error(`Nebula Shell: no se pudo ubicar la ventana nueva: ${e}`);
        }
    }

    // El usuario va con la ventana: si no, lo que acaba de abrir desapareceria.
    _toWorkspace(window, who, monitor) {
        if (monitor !== Main.layoutManager.primaryIndex)
            return;
        const wm = global.workspace_manager;
        const home = workspaceFor(_settings.get_strv('app-workspaces'), who, wm.get_n_workspaces());
        if (home < 0)
            return;
        const workspace = wm.get_workspace_by_index(home);
        if (!window.located_on_workspace(workspace))
            window.change_workspace(workspace);
        if (home !== wm.get_active_workspace_index())
            workspace.activate_with_focus(window, global.display.get_current_time_roundtrip());
    }

    destroy() {
        global.display.disconnect(this._createdId);
        for (const forget of [...this._frames.values()])
            forget();
        for (const id of this._idles)
            GLib.source_remove(id);
        this._idles.clear();
        _settings = null;
        _request = null;
    }
}
