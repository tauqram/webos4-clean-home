#!/bin/sh
# lghome.sh on | off | status | boot  - "LG Home mode": keep LG's own Home and interface, apply only the privacy / ad / telemetry part of the project.
#   Made for a TV that is fully powered off every time (Quick Start+ off): every power-on is then a cold boot, and in this mode nothing visible
#   happens at boot (no boot cover, no compositor restart, no Home swap, no screensaver swap: LG's power service is never touched).
#   Flag: state/lghome. While it exists:
#     - debloat.sh apply / sweep skip the items that only make sense with our Home (LGHOME_SKIP below), and lift the admanager stub (LG's Home needs it);
#     - home-on.sh refuses to start (so nothing can swap Home behind the owner's back);
#     - boot.sh calls `lghome.sh boot` instead of the normal start-up.
#   on   = create the flag, give LG's Home back now (home-off.sh), undo the Home-only items; the compositor patch and the invisible pointer are undone too
#          (that restarts the display once, about 10 s of black screen) so the gear key and the pointer are LG's again right away.
#   off  = remove the flag, apply every switched-on item and start our Home again (home-on.sh).
#   boot = what boot.sh runs in this mode: apply, reset the crash-loop counter, refresh the block lists, then sweep every 20 s for 5 minutes
#          and every 5 minutes after that (LG starts some services late or again).
# Undo the whole project as always: ./revert.sh (PC) or sh revert.sh on the TV.
. /media/developer/tv-debloat/common.sh
FLAG=$STATE/lghome
LGHOME_SKIP="admanager cursorclear qspatch lgmenus memguard bootcover"
case ${1:-status} in
  on)
    touch "$FLAG"; log "lghome: on (LG's Home kept, privacy items only)"
    is_mounted $HOME_EXE && sh "$D/home-off.sh" temp >/dev/null 2>&1
    sh "$D/debloat.sh" undo admanager lgmenus memguard >/dev/null 2>&1
    sh "$D/cursorclear.sh" off >/dev/null 2>&1
    is_mounted /usr/lib/qt5/qml/KeyFilters/appLaunch.js && sh "$D/qspatch.sh" undo >/dev/null 2>&1
    sh "$D/debloat.sh" apply >/dev/null 2>&1
    echo "LG Home mode ON: LG's Home and interface, ads / tracking / telemetry blocked"
    sh "$D/debloat.sh" status 2>/dev/null;;
  off)
    rm -f "$FLAG"; log "lghome: off (our Home again)"
    sh "$D/debloat.sh" apply >/dev/null 2>&1
    sh "$D/home-on.sh"
    echo "LG Home mode OFF: our Home is back (the compositor patch and the invisible pointer come back at the next start of the TV)";;
  status)
    [ -e "$FLAG" ] && echo "lghome: ON (LG's Home, privacy items only)" || echo "lghome: off (our Home)";;
  skip)   # used by debloat.sh: prints the items this mode leaves out
    echo "$LGHOME_SKIP";;
  boot)
    [ -e "$D/DISABLE" ] && { log "lghome boot: DISABLE flag present, doing nothing"; exit 0; }
    sh "$D/debloat.sh" apply >/dev/null 2>&1
    echo 0 > "$STATE/boot-count"; log "lghome boot: privacy items applied, boot-count reset"
    ( sh "$D/blocklist.sh" maybe-update >/dev/null 2>&1 ) </dev/null >/dev/null 2>&1 &
    i=0; while [ $i -lt 15 ]; do sleep 20; [ -e "$FLAG" ] || exit 0; sh "$D/debloat.sh" sweep >/dev/null 2>&1; i=$((i+1)); done
    log "lghome boot: done, sweeping every 5 minutes"
    while [ -e "$FLAG" ] && [ ! -e "$D/DISABLE" ]; do sleep 300; sh "$D/debloat.sh" sweep >/dev/null 2>&1; done
    log "lghome boot: sweep loop ended (flag removed or DISABLE)";;
  *) echo "usage: lghome.sh on|off|status"; exit 2;;
esac
