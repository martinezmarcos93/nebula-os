// Nebula Shell - que sesiones de Claude Code esperan al usuario (logica pura:
// se prueba con `gjs -m tools/test-claude-sessions.mjs`).

/** Datos utiles de un archivo de sesion, o null si no es una terminal con Claude. */
export function parseSession(text) {
    try {
        const d = JSON.parse(text);
        if (d.kind !== 'interactive' || d.entrypoint !== 'cli' || typeof d.status !== 'string')
            return null;
        return {id: String(d.sessionId), name: String(d.name ?? ''), busy: d.status === 'busy'};
    } catch (_e) {
        return null;   // a medio escribir: lo corrige el proximo cambio
    }
}

/**
 * Pasa de `before` a `now` (Map id -> sesion) y devuelve las pendientes nuevas
 * (Map id -> nombre). Queda pendiente la que estaba trabajando y paro (termino
 * o pregunta algo); deja de estarlo si vuelve a trabajar o se cierra.
 */
export function nextPending(pending, before, now) {
    const out = new Map();
    for (const [id, s] of now) {
        if (!s.busy && (pending.has(id) || before.get(id)?.busy))
            out.set(id, s.name);
    }
    return out;
}

const shows = (title, name) => !!name && title.includes(name);

/**
 * Indices de las terminales a resaltar. La terminal solo muestra el titulo de
 * su pestaña activa: si la sesion no esta a la vista en ninguna, esta en una
 * pestaña de atras y se resaltan todas.
 */
export function terminalsToFlag(titles, pending) {
    const out = new Set();
    for (const name of pending.values()) {
        const visible = titles.flatMap((t, i) => shows(t, name) ? [i] : []);
        (visible.length ? visible : titles.map((_t, i) => i)).forEach(i => out.add(i));
    }
    return out;
}

/** Sesiones que el usuario ya esta viendo: la terminal con foco muestra su pestaña. */
export function seenIn(title, pending) {
    return [...pending].filter(([, name]) => shows(title, name)).map(([id]) => id);
}
