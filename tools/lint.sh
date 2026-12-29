#!/bin/sh
# luacheck + Lua 5.1 compiler headroom guard over HIVEFarm and tests.
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 2
if command -v luacheck >/dev/null 2>&1; then
    luacheck HIVEFarm tests || exit $?
elif [ -n "${LUACHECK_ROCKS:-}" ]; then
    [ -x "$LUACHECK_ROCKS/bin/luacheck" ] || { echo "no luacheck found in LUACHECK_ROCKS=$LUACHECK_ROCKS"; exit 2; }
    LUA_PATH="$LUACHECK_ROCKS/share/lua/5.1/?.lua;$LUACHECK_ROCKS/share/lua/5.1/?/init.lua;;" \
        LUA_CPATH="$LUACHECK_ROCKS/lib/lua/5.1/?.so;;" "$LUACHECK_ROCKS/bin/luacheck" HIVEFarm tests || exit $?
elif [ -x "$HOME/.luarocks/bin/luacheck" ]; then
    "$HOME/.luarocks/bin/luacheck" HIVEFarm tests || exit $?
else
    ROCKS="$ROOT/.tools/rocks"
    [ -x "$ROCKS/bin/luacheck" ] || { echo "no luacheck found (install it, or set LUACHECK_ROCKS)"; exit 2; }
    LUA_PATH="$ROCKS/share/lua/5.1/?.lua;$ROCKS/share/lua/5.1/?/init.lua;;" \
        LUA_CPATH="$ROCKS/lib/lua/5.1/?.so;;" "$ROCKS/bin/luacheck" HIVEFarm tests || exit $?
fi
command -v luac5.1 >/dev/null 2>&1 || { echo "no luac5.1 found (required for Lua 5.1 headroom check)" >&2; exit 2; }
[ ! -f tools/preview/capture.lua ] || luac5.1 -p tools/preview/capture.lua || exit $?
command -v python3 >/dev/null 2>&1 || { echo "no python3 found (required for Lua 5.1 headroom check)" >&2; exit 2; }
python3 -I - <<'EOF' || exit $?
import glob, re, subprocess, sys
MAX_SLOTS, MAX_UPVALS = 185, 52
bad = []
for path in sorted(glob.glob("HIVEFarm/*.lua")):
    out = subprocess.check_output(["luac5.1", "-l", "-p", path], text=True)
    for m in re.finditer(r"^(main|function) <([^>]+)>.*\n\d+\+? params?, (\d+) slots?, (\d+) upvalues?, (\d+) locals?", out, re.M):
        kind, where, slots, upv = m.group(1), m.group(2), int(m.group(3)), int(m.group(4))
        if slots > MAX_SLOTS or upv > MAX_UPVALS:
            bad.append(f"{path} ({kind} {where}): slots={slots}/{MAX_SLOTS} upvalues={upv}/{MAX_UPVALS}")
if bad:
    print("Lua 5.1 headroom exceeded:\n  " + "\n  ".join(bad), file=sys.stderr)
    sys.exit(1)
EOF
WOWLUA_LS=${WOWLUA_LS:-$(command -v wowlua_ls 2>/dev/null || { [ -x "$HOME/.local/bin/wowlua_ls" ] && echo "$HOME/.local/bin/wowlua_ls"; } || true)}
if [ -z "$WOWLUA_LS" ] || ! command -v "$WOWLUA_LS" >/dev/null 2>&1; then
    echo "wowlua_ls is required for the Forever API and secret checks. Install it or set WOWLUA_LS." >&2
    exit 2
fi
"$WOWLUA_LS" check . || exit $?
echo "lint ok: luacheck, Lua 5.1 headroom and wowlua_ls"
