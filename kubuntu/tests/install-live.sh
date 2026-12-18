#!/bin/bash
# Runs as root in the live system of the test machine, in place of nova-selftest: installs Nova OS into
# the blank partition beside "Windows", pressing the installer's controls the way a screen reader does.
out=/dev/ttyS0
say() { echo "NOVA: $*" > "$out"; }
finish() { echo "NOVA-INSTALL-$1" > "$out"; sync; sleep 2; systemctl poweroff; exit 0; }
user=""
for _ in $(seq 120); do
  user=$(loginctl list-sessions --no-legend 2>/dev/null | awk '$3 != "sddm" && $3 != "root" && $3 != "" {print $3; exit}')
  [ -n "$user" ] && pgrep -u "$user" -x plasmashell >/dev/null && break
  sleep 2
done
[ -n "$user" ] || { say "no desktop"; finish FAIL; }
uid=$(id -u "$user"); home=$(getent passwd "$user" | cut -d: -f6)
mapfile -d '' -t envs < <(grep -zE '^(DISPLAY|WAYLAND_DISPLAY|XAUTHORITY|DBUS_SESSION_BUS_ADDRESS|LANG|PATH|XDG_[A-Z_]+)=' \
  "/proc/$(pgrep -u "$user" -x plasmashell | head -1)/environ")
as_user() { runuser -u "$user" -- env "${envs[@]}" HOME="$home" "$@"; }
for _ in $(seq 60); do a11y=$(as_user gdbus call --session --dest org.a11y.Bus --object-path /org/a11y/bus --method org.a11y.Bus.GetAddress 2>/dev/null | sed -E "s/^\('(.*)',\)\$/\1/"); [ -n "$a11y" ] && break; sleep 1; done
say "user $user, accessibility bus: ${a11y:+found}"
lsblk -o NAME,SIZE,FSTYPE,PARTLABEL > "$out"
sleep 15        # the first sign-in restarts Plasma once
as_user sh -c "$(sed -n 's/^Exec=//p' /usr/share/applications/kubuntu-calamares.desktop)" > /tmp/nova-install.log 2>&1 &
cat > /tmp/drive.py <<'PY'
import os, sys, time, gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
S = Atspi.StateType
PASSWORD = "Teapot-Harbour-81"      # only for the test machine
tty = open("/dev/ttyS0", "w")
def say(*a): print("NOVA:", *a, file=tty, flush=True)
def keys(k): print("HOSTKEYS", k, file=tty, flush=True); time.sleep(0.6 * len(k.split()) + 0.6)
def app():
    d = Atspi.get_desktop(0)
    for i in range(d.get_child_count()):
        a = d.get_child_at_index(i)
        if a and "calamares" in (a.get_name() or "").lower(): return a
def walk(n, depth=0):
    if n is None or depth > 30: return
    try:
        n.clear_cache_single()
        st = n.get_state_set()
        if depth > 1 and not st.contains(S.SHOWING): return
        yield n, depth
        for i in range(min(n.get_child_count(), 300)): yield from walk(n.get_child_at_index(i), depth + 1)
    except Exception: return
def nodes(): return [n for n, _ in walk(app())]
def name(n): return (n.get_name() or "").replace("&", "")
def role(n): return n.get_role_name()
def on(n): return n.get_state_set().contains(S.ENABLED)
def dump(title):
    say("----- " + title)
    for n, d in walk(app()):
        try: say("  " * d + f"{role(n)} | {name(n)[:90]}" + ("" if on(n) else " | off") + (" | checked" if n.get_state_set().contains(S.CHECKED) else ""))
        except Exception as e: say("  " * d + f"({e})")
def find(text, *roles, exact=False):
    for n in nodes():
        t = name(n).lower()
        if (t == text.lower() if exact else text.lower() in t) and (not roles or role(n) in roles): return n
BUTTON = ("push button", "button"); RADIO = ("radio button",); BOX = ("check box",)
def press(n):
    say("press", role(n), name(n))
    return n.do_action(0)
def text(n, value):
    n.grab_focus(); n.set_text_contents(value); time.sleep(0.3)
def wait(what, seconds=60):
    end = time.time() + seconds
    while time.time() < end:
        r = what()
        if r: return r
        time.sleep(0.5)
def next_button():
    n = find("Next", *BUTTON, exact=True)
    return n if n and on(n) else None
def fail(why):
    dump("stopped: " + why); sys.exit(1)

wait(lambda: app(), 90) or fail("the installer did not open")
seen = ""
def page():     # what is on the page, without the side bar that never changes
    return "|".join(role(n) + name(n) for n in nodes() if role(n) not in BUTTON and "list item" not in role(n))[:4000]
for step in range(12):
    wait(lambda: next_button() or find("Install", *BUTTON, exact=True) or find("Replace a partition", *RADIO) or find("password", "label"), 120) or fail("no Next button")
    time.sleep(1)
    dump(f"page {step}")
    replace = find("Replace a partition", *RADIO)
    if replace:
        press(replace); time.sleep(2); dump("after Replace a partition")
        # The partitions are in a bar and a list. Reach one with the keyboard, then pick the blank one.
        views = [n for n in nodes() if role(n) in ("list", "table", "tree", "tree table", "layered pane", "filler") and n.get_child_count()]
        for v in views:
            say("view", role(v), name(v), v.get_child_count(), [name(v.get_child_at_index(i))[:40] for i in range(min(v.get_child_count(), 12))])
        for v in views:
            if next_button(): break
            for i in range(v.get_child_count()):
                c = v.get_child_at_index(i)
                try:
                    c.grab_focus(); sel = v.get_selection_iface()
                    if sel: sel.select_child(i)
                    if c.get_n_actions(): c.do_action(0)
                except Exception as e: say("item", i, e)
                time.sleep(0.5)
                say("item", i, name(c)[:60], "Next:", bool(next_button()))
            if next_button(): break
            v.grab_focus(); time.sleep(0.3)
            for k in ("home", "right", "right", "right", "right", "down", "down", "down"):
                keys(k)
                if next_button(): say("chosen with key", k)
        if not next_button(): fail("no partition could be chosen")
        dump("partition chosen")
    elif [n for n in nodes() if role(n) == "password text"]:
        edits = [n for n in nodes() if role(n) in ("text", "entry", "password text") and n.get_state_set().contains(S.EDITABLE)]
        say("fields", [(role(n), name(n)) for n in edits])
        plain = [n for n in edits if role(n) != "password text"]; secret = [n for n in edits if role(n) == "password text"]
        for n, v in zip(plain, ("Test Owner", "owner", "nova-test")): text(n, v)
        for n in secret[:2]: text(n, PASSWORD)
        time.sleep(1); dump("account filled in")
        wait(next_button, 10) or fail("the account page does not accept the account")
    b = find("Install", *BUTTON, exact=True)
    if b:
        press(b); break
    before = page(); n = next_button() or fail("Next is off"); press(n)
    wait(lambda: page() != before, 20) or fail("the page did not change")
ask = wait(lambda: find("Install now", *BUTTON) or find("Continue", *BUTTON), 20)
if not ask: fail("no question before the installation")
dump("the last question"); press(ask)
start = time.time(); shown = ""
while time.time() - start < 2400:
    bad = find("Installation Failed") or find("Boost.Python error") or find("Error", "dialog", "alert")
    if bad: fail("the installation failed")
    if find("All done") or find("has been installed"): dump("finished"); say(f"installed in {int(time.time() - start)} seconds"); sys.exit(0)
    now = next((name(n) for n in nodes() if "%" in name(n) or role(n) == "progress bar"), "")
    if now != shown: say("progress:", now); shown = now
    time.sleep(5)
fail("the installation took more than 40 minutes")
PY
AT_SPI_BUS_ADDRESS="$a11y" timeout 3000 python3 /tmp/drive.py 2> "$out"; r=$?
log=$(find /root /home /tmp -name 'session.log' -path '*alamares*' 2>/dev/null | head -1)
echo "----- installer log -----" > "$out"; grep -vE 'DEBUG.*(style|font)' "${log:-/tmp/nova-install.log}" | tail -n "$([ $r = 0 ] && echo 25 || echo 120)" | cut -c1-300 > "$out"
lsblk -o NAME,SIZE,FSTYPE,PARTLABEL,LABEL > "$out"
[ $r = 0 ] && finish PASS
finish FAIL
