#!/bin/bash
# install.sh <tv-ip> [--check] [--yes] [--auto-update] [--lg-home]   - guided install of the clean Home + debloat on a ROOTED LG webOS TV, from this PC.
#   --check   only look (writes tv.conf, tests SSH, prints the read-only compatibility report) - changes nothing on the TV
#   --yes     do not ask before each stage
#   --lg-home  keep LG's own Home and interface, install only the privacy part (ads, tracking, telemetry, firmware-update lock): see tv/lghome.sh.
#              Made for a TV that is fully switched off every time (Quick Start+ off): nothing visible happens at boot. Stage 6 is skipped.
#   --auto-update  set Settings -> Software updates to "Install by itself" (default: "Tell me"): good for a TV you set up once for someone else
# Stages: 1 TV address -> 2 SSH key login -> 3 compatibility report -> 4 copy the files -> 5 debloat one item at a time (check after each)
#         -> 6 launcher (stand-in Home) -> 7 optional boot hook. Every stage prints how to undo it. Safe to re-run.
# Not rooted? Use the rootless pack instead: rootless/README.md
set -u
cd "$(dirname "$0")" || exit 1
CHECK=0; YES=0; AUTOUP=0; LGHOME=0; IP=""
for a in "$@"; do case $a in --check) CHECK=1;; --yes) YES=1;; --auto-update) AUTOUP=1;; --lg-home) LGHOME=1;; -h|--help) sed -n 2,11p "$0"; exit 0;; *) IP=$a;; esac; done
ask() { [ $YES = 1 ] && return 0; read -r -p "$1 [y/N] " r; r=$(printf '%s' "$r" | tr -d '\r ' | tr 'A-Z' 'a-z'); case $r in y|yes|o|oui) return 0;; esac; return 1; }   # tolerant of a Windows console CR
step() { echo; echo "=== $*"; }
if [ -n "$IP" ]; then printf 'TV_IP=%s\nTV_USER=root\n' "$IP" > tv.conf; echo "wrote tv.conf (TV_IP=$IP)"; fi
[ -f tv.conf ] || { echo "usage: ./install.sh <tv-ip> [--check] [--yes]"; exit 2; }
. ./tv-env.sh

step "1/7 SSH key login to $TV_TARGET"
if ! ./tv.sh 'echo connected as $(id -un)' 2>/dev/null; then
  echo "No key login yet. On the TV: Homebrew Channel -> Settings (or rootmy.tv guide) enables SSH; the default root password is 'alpine'."
  echo "Create a key if you have none:  ssh-keygen -t ed25519    then install it:  ssh-copy-id $TV_TARGET"
  echo "(Homebrew also offers 'Add SSH key' in its settings.) Then run ./install.sh again."; exit 1
fi

step "2/7 compatibility report (read-only)"
./tv.sh -s < tools/diagnose.sh | tee /tmp/tv-diagnose.txt
if grep -q '\[NO\]' /tmp/tv-diagnose.txt; then echo; echo "A required piece is missing (see [NO] above). Stopping. Rootless TV? -> rootless/README.md"; exit 1; fi
[ $CHECK = 1 ] && { echo; echo "--check: nothing was changed."; exit 0; }
grep -q '\[WARN\]' /tmp/tv-diagnose.txt && { echo; echo "There are [WARN] lines: this TV differs from the tested one. Read AGENTS.md section 8 first."; ask "Continue anyway?" || exit 1; }

step "2b/7 does our remote emulator (key injection) work on this TV? (presses Home once; the Back-key features and the tests depend on it)"
if ask "Run tools/emulator-probe.sh --effect now?"; then ./tools/emulator-probe.sh --effect | tail -12; else echo "skipped: run  ./tools/emulator-probe.sh --effect  any time"; fi

step "3/7 keep a way back: Telnet or SSH must stay enabled, and the undo script is ./revert.sh"
ask "Continue?" || exit 1

step "4/7 copy the files (only writes /media/developer/tv-debloat; undo: delete that folder)"
sh tools/deploy.sh || exit 1
./tv.sh 'test -f /media/developer/tv-debloat/revert.sh && echo "undo script is on the TV (do NOT run it unless you want everything removed)"'

echo; echo "What this TV supports (decided from facts about it, saved in state/caps.conf):"
./tv.sh 'sh /media/developer/tv-debloat/caps.sh write | grep "^feature_"'

if [ $LGHOME = 1 ]; then
  echo; echo "LG Home mode: LG's Home and interface stay; only ads, tracking, telemetry and the firmware-update lock are applied (undo: sh lghome.sh off, or ./revert.sh)"
  ./tv.sh 'mkdir -p /media/developer/tv-debloat/state && touch /media/developer/tv-debloat/state/lghome && echo "LG Home mode flag set"'
fi

step "5/7 debloat, one item at a time (undo: ./revert.sh, or sh debloat.sh undo <item>)"
# only the items switched ON (state/svc.conf, else the default column of services.tsv), the same rule debloat.sh apply uses at boot
ITEMS=$(./tv.sh 'cd /media/developer/tv-debloat; for i in $(grep -v "^#" services.tsv | cut -d"|" -f1); do v=$(sed -n "s/^$i=//p" state/svc.conf 2>/dev/null | tail -1); [ -z "$v" ] && v=$(awk -F"|" -v id="$i" "\$1==id{print \$3}" services.tsv); [ "$i" = updates ] && v=on; [ -e state/lghome ] && case " $(sh lghome.sh skip) " in *" $i "*) v=off;; esac; [ "$v" = on ] && echo $i; done' | tr '\n' ' ')
echo "items: $ITEMS"
ask "Apply them with the default switches?" && for i in $ITEMS; do
  ./tv.sh "sh /media/developer/tv-debloat/debloat.sh apply $i" 2>&1 | head -2
  ./tv.sh -s < tools/check.sh 2>&1 | grep -E "FAIL|RESULT" | head -3
done

if [ $LGHOME = 1 ]; then step "6/7 the launcher: skipped (LG Home mode)"; else
step "6/7 the launcher (replaces LG's Home until the next reboot; LG's Home comes back by itself if it fails to start in 30 s)"
if ask "Start it now?"; then ./tv.sh 'sh /media/developer/tv-debloat/home-on.sh'; ./tv.sh -s < tools/check.sh 2>&1 | tail -4; fi
fi

step "7/7 boot hook (makes it survive reboots). Undo: ./revert.sh renames it, or delete /var/lib/webosbrew/init.d/zz-debloat"
if ask "Install the hook?"; then
  if [ $LGHOME = 1 ]; then echo "(safety test skipped: it tests our Home's fallbacks, not used in LG Home mode; the crash-loop guard and DISABLE flag still apply)"; else ./tv.sh -s < tools/safety-test.sh 2>&1 | tail -6; fi
  ./tv.sh 'cp /media/developer/tv-debloat/zz-debloat /var/lib/webosbrew/init.d/ && chmod 755 /var/lib/webosbrew/init.d/zz-debloat && echo "hook installed"'
fi
[ $AUTOUP = 1 ] && ./tv.sh 'sh /media/developer/tv-debloat/selfupdate.sh conf mode auto'
echo; echo "Updates: this TV checks GitHub for new versions of the project (Settings -> Software updates; mode: $([ $AUTOUP = 1 ] && echo 'install by itself' || echo 'tell me'))"
echo; echo "Done. Add your photos:  node tools/prep-photos.js <folder> && sh tools/deploy.sh   (or scan the QR code in Settings -> Photo gallery)"
