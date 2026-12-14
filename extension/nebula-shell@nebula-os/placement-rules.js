// Nebula Shell - reglas de "cada app en su lugar" (logica pura, sin gi://: se
// prueba con `gjs -m tools/test-placement-rules.mjs`).
//
// Una ventana se describe con {categories, wmClass, appId}. Las reglas son
// listas de texto que el usuario edita en gsettings; cada una es una categoria
// del .desktop ("TerminalEmulator", "WebBrowser", "Game"), un id de aplicacion
// ("org.gnome.Nautilus") o una clase de ventana ("gow3"), sin distinguir
// mayusculas.

// Los juegos de Steam y de Wine no traen un .desktop con categorias.
const GAME_CLASS = /^steam_app_|\.exe$/i;

export function matches(rules, who) {
    const names = new Set([...(who.categories ?? []), who.wmClass, who.appId]
        .filter(Boolean).map(s => s.toLowerCase().replace(/\.desktop$/, '')));
    if (GAME_CLASS.test(who.wmClass ?? ''))
        names.add('game');
    return rules.some(r => names.has(r.trim().toLowerCase().replace(/\.desktop$/, '')));
}

/** Escritorio (desde 0) de una lista "Regla:N" (N desde 1), o -1. */
export function workspaceFor(rules, who, count) {
    for (const rule of rules) {
        const cut = rule.lastIndexOf(':');
        const n = Number(rule.slice(cut + 1));
        if (cut > 0 && Number.isInteger(n) && n >= 1 && n <= count && matches([rule.slice(0, cut)], who))
            return n - 1;
    }
    return -1;
}

/**
 * Monitor que le toca a una ventana nueva, o -1 para dejarla donde esta.
 * Las carpetas van a la pantalla donde se pidieron.
 */
export function monitorFor(who, {primary, secondary, requested, primaryApps, secondaryApps}) {
    if (secondary < 0)
        return -1;
    if (matches(secondaryApps, who))
        return secondary;
    if (matches(primaryApps, who))
        return primary;
    return matches(['FileManager'], who) ? requested : -1;
}
