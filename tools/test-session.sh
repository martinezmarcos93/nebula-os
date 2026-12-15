#!/usr/bin/env bash
# tools/test-session.sh - Bateria de pruebas de la sesion Nebula OS.
#
# NO interactiva. Dos bloques:
#   ESTATICO   - sintaxis / estructura de scripts y dotfiles (no necesita X).
#   SANDBOX    - integracion real en un Xephyr efimero (bspwm + sxhkd + config
#                del repo): que arranque, que sxhkd cargue sin errores, que la
#                regla flotante este activa, que un atajo dispare de verdad.
#
# El bloque SANDBOX se salta (WARN, no FAIL) si falta Xephyr o si no hay un
# DISPLAY donde anidar. La validacion VISUAL (cursor, textos, composicion)
# sigue siendo manual: ver docs/DESIGN.md seccion 14.1.
#
# Uso:  tools/test-session.sh          (todo)
#       tools/test-session.sh --static (solo el bloque estatico)
# Sale con codigo != 0 si hubo algun FAIL.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ONLY_STATIC=0
[[ "${1:-}" == "--static" ]] && ONLY_STATIC=1

PASS=0 WARN=0 FAIL=0
ok()   { PASS=$((PASS+1)); printf '  \033[32mOK\033[0m   %s\n' "$1"; }
warn() { WARN=$((WARN+1)); printf '  \033[33mWARN\033[0m %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; }
hdr()  { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }

# ===========================================================================
hdr "ESTATICO - scripts"
# ===========================================================================
if command -v shellcheck >/dev/null 2>&1; then
    if ( cd "$REPO" && make -s lint >/dev/null 2>&1 ); then
        ok "make lint (shellcheck) sin hallazgos"
    else
        bad "make lint (shellcheck) reporta problemas -> 'make lint' para verlos"
    fi
else
    warn "shellcheck no instalado: no corro 'make lint'"
fi

synbad=0
for f in "$REPO"/bin/nebula-* "$REPO"/extras/nebula-* "$REPO"/install/*.sh "$REPO"/lib/*.sh "$REPO"/tools/*.sh; do
    [[ -f "$f" ]] || continue
    # Solo scripts bash (bin/nebula-categories es Python: lo cubre pytest).
    head -n1 "$f" | grep -q bash || continue
    bash -n "$f" 2>/dev/null || { bad "bash -n falla: ${f#"$REPO"/}"; synbad=1; }
done
[[ "$synbad" -eq 0 ]] && ok "bash -n sobre todos los scripts"

# Todos los bin/nebula-* bash (AUD-005: antes faltaban 7). Cada --help corre
# con un HOME temporal: algunos crean su carpeta de estado antes de parsear.
help_home="$(mktemp -d)"
for b in nebula-gpu-stat nebula-screenrecord nebula-screenshot nebula-powermenu nebula-edge-sidebar nebula-rescue \
         nebula-window-switcher nebula-gen-panel nebula-sync nebula-taskbar \
         nebula-ai-chat nebula-claude nebula-escritorios nebula-focus-mode nebula-game-mode nebula-resource-hud \
         nebula-sidebar nebula-streaming-profile \
         ../extras/nebula-mount-datos; do
    s="$REPO/bin/$b"
    [[ -x "$s" ]] || { bad "no ejecutable: bin/$b"; continue; }
    if env -u XDG_CONFIG_HOME -u XDG_DATA_HOME -u XDG_CACHE_HOME -u XDG_STATE_HOME HOME="$help_home" \
        timeout 5 "$s" --help >/dev/null 2>&1; then ok "bin/$b --help -> 0"
    else bad "bin/$b --help sale != 0"; fi
done
rm -rf "$help_home"

# nebula-taskbar sin bspwm: debe emitir un array JSON vacio y salir, no colgarse.
tb_out="$(timeout 3 "$REPO/bin/nebula-taskbar" 2>/dev/null | head -n1)"
[[ "$tb_out" == "[]" || "$tb_out" == \[* ]] \
    && ok "nebula-taskbar: emite JSON de arranque ('$tb_out')" \
    || bad "nebula-taskbar: primera linea no es JSON ('$tb_out')"

# nebula-mount-datos --fstab: linea de fstab bien formada, sin tocar nada.
fs_out="$(NEBULA_DATOS_UUID=0123456789ABCDEF "$REPO/extras/nebula-mount-datos" --fstab 2>/dev/null | grep -E '^UUID=')"
[[ "$fs_out" == *"ntfs-3g"*"nofail"*"x-systemd.automount"* ]] \
    && ok "nebula-mount-datos --fstab: linea con ntfs-3g/nofail/automount" \
    || bad "nebula-mount-datos --fstab: linea inesperada ('$fs_out')"

# ===========================================================================
hdr "ESTATICO - dotfiles"
# ===========================================================================
YUCK="$REPO/dotfiles/eww/eww.yuck"
depth="$(awk '{for(i=1;i<=length($0);i++){c=substr($0,i,1);if(c=="(")d++;else if(c==")")d--}}END{print d+0}' "$YUCK")"
[[ "$depth" -eq 0 ]] && ok "eww.yuck: parentesis balanceados" || bad "eww.yuck: parentesis desbalanceados (depth=$depth)"

nb="$(grep -cF ';; --- nebula:autogen BEGIN' "$YUCK")"
ne="$(grep -cF ';; --- nebula:autogen END'   "$YUCK")"
[[ "$nb" == "1" && "$ne" == "1" ]] && ok "eww.yuck: marcadores autogen unicos (BEGIN=$nb END=$ne)" \
    || bad "eww.yuck: marcadores autogen BEGIN=$nb END=$ne (deben ser 1/1 o nebula-gen-panel aborta)"

grep -q '(defwindow nebula-bar' "$YUCK"     && ok "eww.yuck: define nebula-bar"     || bad "eww.yuck: falta defwindow nebula-bar"
grep -q '(defwindow nebula-sidebar' "$YUCK" && ok "eww.yuck: define nebula-sidebar" || bad "eww.yuck: falta defwindow nebula-sidebar"
grep -q '(deflisten TASKWINS' "$YUCK" && grep -q 'nebula-taskbar' "$YUCK" \
    && ok "eww.yuck: taskbar cableado (deflisten TASKWINS -> nebula-taskbar)" \
    || bad "eww.yuck: falta el deflisten TASKWINS del taskbar"

# eww abre ventanas de verdad: se usa un Xvfb propio y nunca el DISPLAY de la
# sesion (antes las abria en el escritorio del usuario, y una ventana que
# sobrevivia a la corrida anterior hacia fallar la siguiente a veces).
eww_x=""; eww_xpid=""; eww_saved_display="${DISPLAY:-}"
if command -v eww >/dev/null 2>&1 && command -v Xvfb >/dev/null 2>&1; then
    eww_dfile="$(mktemp)"
    Xvfb -displayfd 3 -screen 0 1280x800x24 -nolisten tcp 3>"$eww_dfile" >/dev/null 2>&1 &
    eww_xpid=$!
    for _ in $(seq 1 25); do [[ -s "$eww_dfile" ]] && break; sleep 0.2; done
    [[ -s "$eww_dfile" ]] && eww_x=":$(tr -d '[:space:]' <"$eww_dfile")"
    rm -f "$eww_dfile"
fi
if command -v eww >/dev/null 2>&1 && [[ -z "$eww_x" ]]; then
    warn "eww instalado pero sin Xvfb: no valido la carga del .yuck (apt install xvfb)"
elif command -v eww >/dev/null 2>&1; then
    export DISPLAY="$eww_x"
    # Los polls del .yuck llaman a nebula-* (gpu-stat, taskbar): del repo.
    export PATH="$REPO/bin:$PATH"
    d="$REPO/dotfiles/eww"; sock=""
    eww -c "$d" daemon --no-daemonize >/tmp/nebula-eww-test.$$ 2>&1 &
    epid=$!
    for _ in $(seq 1 30); do sleep 0.5; eww -c "$d" ping >/dev/null 2>&1 && { sock=1; break; }; done
    if [[ -n "$sock" ]]; then
        wins="$(eww -c "$d" list-windows 2>/dev/null)"
        grep -q nebula-bar     <<<"$wins" && ok "eww: carga la config y lista nebula-bar"     || bad "eww: no lista nebula-bar"
        grep -q nebula-sidebar <<<"$wins" && ok "eww: lista nebula-sidebar"                    || bad "eww: no lista nebula-sidebar"
        # Abrir de verdad las dos ventanas: evalua widgets, expresiones y
        # polls. Un atributo desconocido o una expresion rota solo aparecen
        # aca (ej. :preserve-aspect-ratio, que eww 0.6 no conoce).
        eww -c "$d" open nebula-bar >/dev/null 2>&1
        eww -c "$d" open nebula-sidebar >/dev/null 2>&1
        # Esperar (hasta 15 s) en vez de un sleep fijo: en el runner de CI
        # 3 s no alcanzaban y la barra, ya mapeada, aun no figuraba.
        act=""
        for _ in $(seq 1 30); do
            act="$(eww -c "$d" active-windows 2>/dev/null)"
            [[ "$act" == *nebula-bar* && "$act" == *nebula-sidebar* ]] && break
            sleep 0.5
        done
        [[ "$act" == *nebula-bar* && "$act" == *nebula-sidebar* ]] \
            && ok "eww: abre nebula-bar y nebula-sidebar" \
            || bad "eww: no pudo abrir las ventanas (activas: '$(tr '\n' ';' <<<"$act")'; X: '$(xwininfo -root -children 2>/dev/null | grep -o '"Eww - [^"]*"' | tr '\n' ' ')')"
        # nebula-bar debe reservar su franja en X11 (_NET_WM_STRUT_PARTIAL
        # top = 26). Con :exclusive (solo Wayland) quedaba en 0 y las
        # ventanas maximizadas se metian debajo de la barra (FS-21).
        if command -v xprop >/dev/null 2>&1 && command -v xwininfo >/dev/null 2>&1; then
            bar_id="$(xwininfo -root -children 2>/dev/null | awk '/"Eww - nebula-bar"/ {print $1; exit}')"
            strut="$(xprop -id "$bar_id" _NET_WM_STRUT_PARTIAL 2>/dev/null | awk -F'= ' '{split($2,a,", "); print a[3]}')"
            [[ "$strut" == "26" ]] \
                && ok "eww: nebula-bar reserva 26px arriba (strut X11)" \
                || bad "eww: nebula-bar no reserva su franja (strut top='$strut', esperado 26)"
        fi
        probs="$(sed 's/\x1b\[[0-9;]*m//g' /tmp/nebula-eww-test.$$ | grep -iE '^(warning|error)' | sort -u | head -3)"
        [[ -z "$probs" ]] \
            && ok "eww: sin warnings ni errores al evaluar los widgets" \
            || bad "eww: problemas al evaluar -> $(tr '\n' ';' <<<"$probs")"
    else
        if grep -qiE 'error|unexpected|expected' /tmp/nebula-eww-test.$$; then
            bad "eww: la config no carga -> $(grep -iE 'error|unexpected|expected' /tmp/nebula-eww-test.$$ | head -1)"
        else
            warn "eww: el daemon no respondio a tiempo (no pude validar la carga)"
        fi
    fi
    eww -c "$d" kill >/dev/null 2>&1 || true
    kill -9 "$epid" 2>/dev/null || true
    rm -f /tmp/nebula-eww-test.$$
    if [[ -n "$eww_saved_display" ]]; then export DISPLAY="$eww_saved_display"; else unset DISPLAY; fi
else
    warn "eww no instalado: no valido la carga del .yuck"
fi
[[ -n "$eww_xpid" ]] && { kill "$eww_xpid" 2>/dev/null; wait "$eww_xpid" 2>/dev/null; } || true

# Seguridad: eww reemplaza {} CRUDO dentro de /bin/sh -c (sin escapar). En
# un .yuck solo se permite {} solo en su linea (dentro de un heredoc).
raw_ph="$(grep -n '{}' "$YUCK" | grep -vE '^[0-9]+:\{\}$|^[0-9]+: *;;' || true)"
[[ -z "$raw_ph" ]] && ok "eww.yuck: sin {} crudo en comandos (inyeccion de shell)" \
    || bad "eww.yuck: {} crudo en un comando (usar heredoc) -> $raw_ph"

# categories.toml -> el lector UNICO (bin/nebula-categories): valida el
# archivo y exige que el bloque autogen del eww.yuck versionado sea
# exactamente lo que genera (D9): desincronizarlos hace fallar CI (BUG-001).
TOML="$REPO/dotfiles/nebula/categories.toml"
if cat_out="$("$REPO/bin/nebula-categories" check --toml "$TOML" 2>&1)"; then
    ok "categories.toml: ${cat_out%%$'\n'*}"
    grep -q '^AVISO' <<<"$cat_out" && warn "categories.toml: $(grep '^AVISO' <<<"$cat_out" | head -1)"
else
    bad "categories.toml invalido: $cat_out"
fi
if "$REPO/bin/nebula-categories" render-yuck "$YUCK" --all --toml "$TOML" --check >/dev/null 2>&1; then
    ok "eww.yuck: bloque autogen == lo que genera categories.toml"
else
    bad "eww.yuck desincronizado de categories.toml -> bin/nebula-categories render-yuck $YUCK --all --toml $TOML"
fi

# sxhkdrc: colisiones de atajos (misma combinacion dos veces)
dups="$(grep -E '^[^# ]' "$REPO/dotfiles/sxhkd/sxhkdrc" | grep -vE '^\s' | sort | uniq -d)"
[[ -z "$dups" ]] && ok "sxhkdrc: sin atajos duplicados" || bad "sxhkdrc: atajos duplicados -> $dups"

# install/pkgs-base.list: las deps declaradas de las features nuevas
missing_pkg=0
for p in alttab copyq maim xdotool x11-xkb-utils libnotify-bin git unzip curl ca-certificates xclip python3 x11-utils ffmpeg slop; do
    sed 's/#.*//' "$REPO/install/pkgs-base.list" | grep -qw -- "$p" || { bad "install/pkgs-base.list: falta '$p'"; missing_pkg=1; }
done
[[ "$missing_pkg" -eq 0 ]] && ok "install/pkgs-base.list: deps de las features nuevas declaradas"

# ===========================================================================
if [[ "$ONLY_STATIC" -eq 1 ]]; then
    hdr "RESUMEN (solo estatico)"
    printf '  OK=%d  WARN=%d  FAIL=%d\n' "$PASS" "$WARN" "$FAIL"
    [[ "$FAIL" -eq 0 ]] || exit 1
    exit 0
fi

hdr "SANDBOX - integracion en Xephyr"
# ===========================================================================
if ! command -v Xephyr >/dev/null 2>&1 || [[ -z "${DISPLAY:-}" ]]; then
    warn "sin Xephyr o sin DISPLAY: se salta el bloque de integracion"
    hdr "RESUMEN"
    printf '  OK=%d  WARN=%d  FAIL=%d\n' "$PASS" "$WARN" "$FAIL"
    [[ "$FAIL" -eq 0 ]] || exit 1
    exit 0
fi
for c in bspwm sxhkd bspc; do
    command -v "$c" >/dev/null 2>&1 || { bad "sandbox: falta '$c'"; }
done

DPY=""
for n in {8..40}; do [[ -e "/tmp/.X11-unix/X$n" ]] || { DPY="$n"; break; }; done
[[ -n "$DPY" ]] || { bad "sandbox: sin display X libre"; DPY=""; }

if [[ -n "$DPY" ]]; then
    tmprc="$(mktemp)"; sxhkderr="$(mktemp)"
    {
        echo '#!/usr/bin/env bash'
        grep -E '^[[:space:]]*bspc (config|rule|monitor)' "$REPO/dotfiles/bspwm/bspwmrc"
        printf 'sxhkd -c %q 2> %q &\n' "$REPO/dotfiles/sxhkd/sxhkdrc" "$sxhkderr"
    } > "$tmprc"; chmod +x "$tmprc"

    xpid=""; bpid=""
    cleanup_sb() {
        [[ -n "$bpid" ]] && kill "$bpid" 2>/dev/null || true
        [[ -n "$xpid" ]] && kill "$xpid" 2>/dev/null || true
        rm -f "$tmprc" "$sxhkderr"
    }
    trap cleanup_sb EXIT

    Xephyr ":$DPY" -screen 1024x700 -ac -br -noreset >/dev/null 2>&1 &
    xpid=$!; sleep 1.5
    if ! kill -0 "$xpid" 2>/dev/null; then
        bad "sandbox: Xephyr no arranco"
    else
        ok "sandbox: Xephyr en :$DPY"
        DISPLAY=":$DPY" bspwm -c "$tmprc" & bpid=$!
        sleep 1.2

        if DISPLAY=":$DPY" bspc query -T -d >/dev/null 2>&1; then
            ok "sandbox: bspwm responde a bspc"
        else
            bad "sandbox: bspwm no responde a bspc"
        fi

        if DISPLAY=":$DPY" bspc rule -l 2>/dev/null | grep -q 'state=floating'; then
            ok "sandbox: regla flotante global activa"
        else
            bad "sandbox: no veo 'state=floating' en bspc rule -l"
        fi

        [[ "$(DISPLAY=":$DPY" bspc config focus_follows_pointer 2>/dev/null)" == "false" ]] \
            && ok "sandbox: focus_follows_pointer=false" \
            || warn "sandbox: focus_follows_pointer != false"

        sleep 0.5
        if [[ -s "$sxhkderr" ]]; then
            bad "sandbox: sxhkd reporto errores al cargar -> $(head -1 "$sxhkderr")"
        else
            pgrep -x sxhkd >/dev/null 2>&1 && ok "sandbox: sxhkd cargo el rc sin errores" \
                || bad "sandbox: sxhkd no quedo corriendo"
        fi

        # atajo real: Super+Return abre alacritty segun el bind -> debe aparecer
        # una ventana nueva. Confirma que sxhkd recibe y ejecuta los atajos.
        if command -v xdotool >/dev/null 2>&1 && command -v alacritty >/dev/null 2>&1; then
            before="$(DISPLAY=":$DPY" bspc query -N -n .window 2>/dev/null | wc -l)"
            DISPLAY=":$DPY" xdotool key --clearmodifiers super+Return
            sleep 2
            after="$(DISPLAY=":$DPY" bspc query -N -n .window 2>/dev/null | wc -l)"
            if (( after > before )); then
                ok "sandbox: Super+Return abrio una ventana (sxhkd recibe y ejecuta atajos)"
            else
                bad "sandbox: Super+Return no abrio ventana (sxhkd no dispara el atajo)"
            fi
        else
            warn "sandbox: sin xdotool o alacritty: no pruebo el disparo real de un atajo"
        fi
    fi
    cleanup_sb; trap - EXIT
fi

hdr "RESUMEN"
printf '  OK=%d  WARN=%d  FAIL=%d\n' "$PASS" "$WARN" "$FAIL"
printf '  (la validacion VISUAL - cursor, textos, composicion - es manual: docs/DESIGN.md 14.1)\n'
[[ "$FAIL" -eq 0 ]] || exit 1
exit 0
