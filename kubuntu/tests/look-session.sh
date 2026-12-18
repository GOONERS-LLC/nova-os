#!/bin/bash
# Runs inside the test desktop: makes the panels, opens apps, takes pictures, reads the accessibility tree.
out=/out; exec > "$out/session.log" 2>&1; set -x
bad=0; check() { if [ "$2" = 0 ]; then echo "ok: $1"; else echo "BAD: $1"; bad=1; fi; }
until_ok() { local n=$1; shift; for _ in $(seq "$((n * 2))"); do "$@" >/dev/null 2>&1 && return 0; sleep 0.5; done; return 1; }
# The test desktop is a window on the virtual screen :99, so its picture needs nothing from KWin.
shot() { DISPLAY=:99 import -window root "$out/$1.png"; }
look() { DISPLAY=:99 import -window root rgb:- | md5sum; }
# Waits until nothing moves any more, then takes the picture.
still() { local a=1 b=2 i; for i in $(seq 30); do a=$b; b=$(look); [ "$a" = "$b" ] && break; sleep 0.7; done; shot "$1"; }
pointer() { DISPLAY=:99 xdotool mousemove "$1" "$2"; }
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
[ "$(kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key theme)" = __aurorae__svg__NovaOS ]; check "the Nova OS look applies" $?
plasma; until_ok 60 sh -c 'gdbus introspect --session --dest org.kde.plasmashell --object-path /PlasmaShell | grep -q evaluateScript'
nova-desktop     # ends with a restart of Plasma through systemd, which is not here
[ -e "$HOME/.config/nova-os/desktop-made" ]; check "nova-desktop makes the panels" $?
kill "$pid"; wait "$pid"; plasma        # no systemd here to restart it
made() { panels | grep -q 'top org.kde.plasma.kickoff org.novaos.appname org.kde.plasma.appmenu' && panels | grep -q 'bottom org.novaos.dock'; }
until_ok 60 made; check "menu bar and dock are there" $?; panels
dolphin & kate & 
until_ok 60 sh -c "pgrep -x kate && pgrep -x dolphin"; sleep 2; still first
pointer 960 1150; still dock-pointer; pointer 960 500
# What has the keyboard in the panels, as Linda would hear it.
focus() { timeout 30 python3 - <<"PY"
import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
def walk(n, d=0):
    if n is None or d > 25: return
    try:
        if n.get_state_set().contains(Atspi.StateType.FOCUSED) and n.get_name():
            print(n.get_role_name(), "|", n.get_name(), "|", n.get_description())
        for i in range(n.get_child_count()): walk(n.get_child_at_index(i), d + 1)
    except Exception as e: print("error", e)
root = Atspi.get_desktop(0)
for i in range(root.get_child_count()):
    a = root.get_child_at_index(i)
    if a and "plasmashell" in a.get_name(): walk(a)
PY
}
press() { DISPLAY=:99 xdotool key "$1"; }
focused() { focus > "$out/focus.txt" 2>&1; cat "$out/focus.txt"; grep -qE -- "$1" "$out/focus.txt"; }
has() { tree 2>/dev/null > "$out/accessible.txt"; grep -q -- "$1" "$out/accessible.txt"; }
until_ok 12 has "push button | Dolphin | .*open\|button | Dolphin"; check "the dock says Dolphin is open" $?
until_ok 12 has "Bin"; check "the Bin is in the dock" $?
until_ok 12 has "File"; check "the menu bar shows the app's menus" $?
tree > "$out/accessible.txt"
press super+t; until_ok 8 focused "Launcher"; check "Win+T goes to the menu bar" $?; cat "$out/focus.txt"
press Escape; sleep 1
press super+b; until_ok 8 focused "^(push )?button \\| Dolphin"; check "Win+B goes to the dock" $?; cat "$out/focus.txt"; still dock-keyboard
press Right; until_ok 8 focused "^(push )?button \\| Kate"; check "Right goes to the next app" $?; cat "$out/focus.txt"
press Left; press Left; until_ok 8 focused "^(push )?button \\| Bin"; check "Left goes round to the Bin" $?; cat "$out/focus.txt"
press Escape; sleep 1; focus > "$out/focus.txt"; [ ! -s "$out/focus.txt" ]; check "Escape leaves the dock" $?; cat "$out/focus.txt"
still desktop; check "picture of the desktop" $?
convert "$out/desktop.png" -crop 1920x160+0+1040 "$out/dock.png"; convert "$out/desktop.png" -crop 1920x60+0+0 "$out/menu-bar.png"
# The icon under the pointer reaches above the plate, where there is only wallpaper otherwise.
[ "$(convert "$out/dock-pointer.png" -format "%[fx:p{953,1123}.intensity>0.6]" info:)" = 1 ]; check "icons grow under the pointer" $?
convert "$out/desktop.png" -crop 240x90+560+300 +repage "$out/window-corner.png"
convert "$out/window-corner.png" -fuzz 6% -fill "#010203" -opaque "#ff5f57" txt:- | grep -qi "#010203"; check "the window buttons are on the left" $?
convert "$out/dock-pointer.png" -crop 1920x200+0+1000 "$out/dock-pointer.png"
grep -nE 'novaos|aurorae' "$out/plasmashell.log" | grep -iE 'error|undefined|not a type|unavailable|cannot' ; [ $? != 0 ]; check "no errors from the Nova widgets" $?
[ $bad = 0 ] && touch "$out/PASS"
kill "$pid"; exit 0
