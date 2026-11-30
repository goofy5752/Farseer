#!/usr/bin/env bash
# Runs every tests/*_test.lua against the addon with a stubbed WoW API.
cd "$(dirname "$0")" || exit 2
LUA=""
for cand in "$LOCALAPPDATA/Programs/LuaJIT/bin/luajit.exe" luajit lua5.1; do
  if [ -x "$cand" ] || command -v "$cand" >/dev/null 2>&1; then LUA="$cand"; break; fi
done
[ -n "$LUA" ] || { echo "t.sh: no Lua interpreter found" >&2; exit 2; }
rc=0
for t in tests/*_test.lua; do
  echo "== $t"
  "$LUA" "$t" || rc=1
done
exit $rc
