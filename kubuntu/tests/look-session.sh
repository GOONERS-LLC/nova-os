#!/bin/bash
# Runs inside the test desktop: makes the panels, opens apps, takes pictures, reads the accessibility tree.
out=/out; exec > "$out/session.log" 2>&1; set -x
bad=0; check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "BAD: $1"; bad=1; fi; }
until_ok() { local n=$1; shift; for _ in $(seq "$((n * 2))"); do "$@" >/dev/null 2>&1 && return 0; sleep 0.5; done; return 1; }
shot() { rm -f "$out/$1.png"; spectacle -b -n -f -o "$out/$1.png"; until_ok 20 test -s "$out/$1.png"; }
plasma() { plasmashell --no-respawn >> "$out/plasmashell.log" 2>&1 & pid=$!; }
shell() { gdbus call --session --dest org.kde.plasmashell --object-path /PlasmaShell --method org.kde.PlasmaShell.evaluateScript "$1"; }
panels() { shell "panels().forEach(function (p) { print(p.location + ' ' + p.widgets().map(function (w) { return w.type; }).join(' ') + '; '); })"; }
tree() { timeout 60 python3 - <<'PY'
import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
def walk(n, d=0):
    if n is None or d > 25:
        return
    try:
        if n.get_name() or n.get_description():
            print("  " * d + f"{n.get_role_name()} | {n.get_name()} | {n.get_description()}")
        for i in range(n.get_child_count()):
            walk(n.get_child_at_index(i), d + 1)
    except Exception as e:
        print("  " * d + f"({e})")
root = Atspi.get_desktop(0)
for i in range(root.get_child_count()):
    a = root.get_child_at_index(i)
    if a and "plasmashell" in a.get_name():
        walk(a)
PY
}
kbuildsycoca6 >/dev/null 2>&1
# The session start normally copies the theme's defaults; here that is done by hand.
plasma-apply-lookandfeel -a org.novaos.desktop; check "the Nova OS look applies" $?
gdbus call --session --dest org.kde.KWin --object-path /KWin --method org.kde.KWin.reconfigure
plasma; until_ok 60 sh -c 'gdbus introspect --session --dest org.kde.plasmashell --object-path /PlasmaShell | grep -q evaluateScript'
nova-desktop     # ends with a restart of Plasma through systemd, which is not here
[ -e "$HOME/.config/nova-os/desktop-made" ]; check "nova-desktop makes the panels" $?
kill "$pid"; wait "$pid"; plasma        # no systemd here to restart it
made() { panels | grep -q 'top org.kde.plasma.kickoff org.novaos.appname org.kde.plasma.appmenu' && panels | grep -q 'bottom org.novaos.dock'; }
until_ok 60 made; check "menu bar and dock are there" $?; panels
dolphin & kate & 
until_ok 60 sh -c "pgrep -x kate && pgrep -x dolphin"; until_ok 5 false
shot first
has() { tree 2>/dev/null | grep -q -- "$1"; }
until_ok 60 has "push button | Dolphin | .*open\|button | Dolphin"; check "the dock says Dolphin is open" $?
until_ok 60 has "Bin"; check "the Bin is in the dock" $?
until_ok 60 has "File"; check "the menu bar shows the app's menus" $?
tree > "$out/accessible.txt"
until_ok 10 false                       # window animations, for the picture only
shot desktop; check "picture of the desktop" $?
grep -nE 'novaos|aurorae' "$out/plasmashell.log" | grep -iE 'error|undefined|not a type|unavailable|cannot' ; [ $? != 0 ]; check "no errors from the Nova widgets" $?
kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme
[ $bad = 0 ] && touch "$out/PASS"
kill "$pid"; exit 0
