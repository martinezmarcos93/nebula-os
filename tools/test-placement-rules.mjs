import {matches, workspaceFor, monitorFor} from '../extension/nebula-shell@nebula-os/placement-rules.js';
const eq = (a, b, m) => { if (a !== b) throw new Error(`${m}: ${a} != ${b}`); };

const term = {categories: ['GNOME', 'TerminalEmulator'], wmClass: 'Gnome-terminal', appId: 'org.gnome.Terminal.desktop'};
const nav = {categories: ['Network', 'WebBrowser'], wmClass: 'Google-chrome', appId: 'google-chrome.desktop'};
const wine = {categories: [], wmClass: 'Warcraft III.exe', appId: 'window:7'};
const steam = {categories: [], wmClass: 'steam_app_570', appId: ''};
const files = {categories: ['FileManager'], wmClass: 'org.gnome.Nautilus', appId: 'org.gnome.Nautilus.desktop'};
const other = {categories: [], wmClass: 'gow3', appId: ''};

eq(matches(['terminalemulator'], term), true, 'categoria sin distinguir mayusculas');
eq(matches(['google-chrome'], nav), true, 'id sin .desktop');
eq(matches(['org.gnome.Nautilus.desktop'], files), true, 'id con .desktop');
eq(matches(['Game'], wine) && matches(['Game'], steam), true, 'juegos de Wine y Steam');
eq(matches(['Game'], other), false, 'clase desconocida');
eq(matches(['gow3'], other), true, 'por clase de ventana');
eq(matches([], term) || matches([''], {categories: [], wmClass: '', appId: ''}), false, 'sin reglas');

const ws = ['WebBrowser:1', 'Game:2', 'gow3:9', 'roto', 'x:', 'Game:0'];
eq(workspaceFor(ws, nav, 4), 0, 'navegador');
eq(workspaceFor(ws, steam, 4), 1, 'juego');
eq(workspaceFor(ws, other, 4), -1, 'escritorio que no existe');
eq(workspaceFor(ws, term, 4), -1, 'sin regla');

const cfg = {primary: 1, secondary: 0, requested: 0, primaryApps: ['WebBrowser', 'Game'], secondaryApps: ['TerminalEmulator']};
eq(monitorFor(term, cfg), 0, 'terminal');
eq(monitorFor(nav, cfg), 1, 'navegador');
eq(monitorFor(files, cfg), 0, 'carpeta pedida en el 0');
eq(monitorFor(files, {...cfg, requested: 1}), 1, 'carpeta pedida en el 1');
eq(monitorFor(other, cfg), -1, 'las demas no se tocan');
eq(monitorFor(term, {...cfg, secondary: -1}), -1, 'un solo monitor');
print('PLACEMENT_RULES_OK');
