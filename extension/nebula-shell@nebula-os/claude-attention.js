// Nebula Shell - resalta en la barra la terminal donde Claude Code termino o
// espera una respuesta.
//
// Solo LEE ~/.claude/sessions/<pid>.json, donde Claude Code anota el estado de
// cada sesion. Es un formato interno, no documentado: si cambia o la carpeta no
// existe, no se resalta nada y el resto de la barra sigue igual.

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import {listWindows} from './window-manager.js';
import {describeWindow} from './placement.js';
import {matches} from './placement-rules.js';
import {parseSession, nextPending, terminalsToFlag, seenIn} from './claude-sessions.js';

const DEBOUNCE_MS = 250;

const isTerminal = window => matches(['TerminalEmulator'], describeWindow(window));

export class ClaudeAttention {
    constructor(folder = GLib.build_filenamev([GLib.get_home_dir(), '.claude', 'sessions'])) {
        this._folder = folder;
        this._sessions = new Map();
        this._pending = new Map();
        this._listeners = new Set();
        this._timer = 0;
        if (!GLib.file_test(folder, GLib.FileTest.IS_DIR))
            return;
        this._sessions = this._read();
        this._watch = Gio.File.new_for_path(folder).monitor_directory(Gio.FileMonitorFlags.NONE, null);
        this._watch.connect('changed', (_m, file) => {
            if (file.get_basename().endsWith('.json'))
                this._schedule();
        });
    }

    _schedule() {
        this._timer ||= GLib.timeout_add(GLib.PRIORITY_DEFAULT, DEBOUNCE_MS, () => {
            this._timer = 0;
            const now = this._read();
            this._set(nextPending(this._pending, this._sessions, now));
            this._sessions = now;
            return GLib.SOURCE_REMOVE;
        });
    }

    _read() {
        const out = new Map();
        try {
            const en = Gio.File.new_for_path(this._folder)
                .enumerate_children('standard::name', Gio.FileQueryInfoFlags.NONE, null);
            let info;
            while ((info = en.next_file(null))) {
                const name = info.get_name();
                if (!/^\d+\.json$/.test(name))
                    continue;   // al lado hay claves (*.key): no se tocan
                const [ok, bytes] = GLib.file_get_contents(`${this._folder}/${name}`);
                const session = ok ? parseSession(new TextDecoder().decode(bytes)) : null;
                if (session)
                    out.set(session.id, session);
            }
            en.close(null);
        } catch (e) {
            // Un archivo puede desaparecer entre listarlo y leerlo.
            console.debug?.(`Nebula: sesiones de Claude: ${e}`);
        }
        return out;
    }

    _set(pending) {
        const key = m => JSON.stringify([...m]);
        if (key(pending) === key(this._pending))
            return;
        this._pending = pending;
        this._listeners.forEach(cb => cb());
    }

    subscribe(cb) {
        this._listeners.add(cb);
        return () => this._listeners.delete(cb);
    }

    /** Ventanas a resaltar. De paso olvida la sesion que el usuario ya tiene a la vista. */
    flagged() {
        if (this._pending.size === 0)
            return new Set();
        const focus = global.display.focus_window;
        if (focus && isTerminal(focus))
            seenIn(focus.get_title() ?? '', this._pending).forEach(id => this._pending.delete(id));
        const terminals = listWindows().filter(isTerminal);
        const hits = terminalsToFlag(terminals.map(w => w.get_title() ?? ''), this._pending);
        return new Set(terminals.filter((_w, i) => hits.has(i)));
    }

    /** Clic en el boton resaltado: el aviso ya cumplio. */
    dismiss(window) {
        if (this.flagged().has(window))
            this._set(new Map());
    }

    destroy() {
        this._watch?.cancel();
        this._watch = null;
        if (this._timer)
            GLib.source_remove(this._timer);
        this._timer = 0;
        this._listeners.clear();
    }
}
