import re, secrets, sys, time
import gi
gi.require_version("Atspi", "2.0")
from gi.repository import Atspi
def app():
    d = Atspi.get_desktop(0)
    for i in range(d.get_child_count()):
        a = d.get_child_at_index(i)
        if a and "calamares" in (a.get_name() or "").lower(): return a
def nodes(n=None, depth=0):
    n = n or app()
    if n is None: return
    yield n
    if depth > 25: return
    for i in range(min(n.get_child_count(), 60)):
        try: c = n.get_child_at_index(i)
        except Exception: continue
        if c: yield from nodes(c, depth + 1)
def showing(n):
    try: return n.get_state_set().contains(Atspi.StateType.SHOWING)
    except Exception: return False
def has(n, s): return n.get_state_set().contains(s)
def dump(t):
    print("--- PAGE", t)
    for n in nodes():
        try:
            if showing(n) and n.get_role_name() not in ("filler", "panel", "list item", "menu item", "table cell"):
                print("  ", n.get_role_name(), "|", (n.get_name() or "")[:90], "|", "off" if not has(n, Atspi.StateType.ENABLED) else "", "checked" if has(n, Atspi.StateType.CHECKED) else "")
        except Exception as e: print("  ?", e)
    sys.stdout.flush()
def find(rx, roles, enabled=True, t=60):
    end = time.time() + t
    while time.time() < end:
        for n in nodes():
            try:
                if showing(n) and n.get_role_name() in roles and re.search(rx, (n.get_name() or "").replace("&", ""), re.I) and (not enabled or has(n, Atspi.StateType.ENABLED)): return n
            except Exception: pass
        time.sleep(2)
    dump("NOT FOUND " + rx); print("DRIVE FAIL", rx); sys.exit(1)
B = ("push button", "button")
MODE = open("/tmp/mode").read().strip()
def keys(t):
    print("\nHOSTKEYS " + t); sys.stdout.flush(); time.sleep(3 + len(t.split()) * 0.5)
def type_(s): keys(" ".join({" ": "spc", "-": "minus"}.get(c, "shift-" + c.lower() if c.isupper() else c) for c in s))
def full(t):
    print("--- FULL", t)
    for n in nodes():
        try:
            if showing(n) and n.get_role_name() not in ("filler", "panel"): print("  ", n.get_role_name(), "|", (n.get_name() or "")[:110], "| actions", n.get_n_actions(), "focused" if has(n, Atspi.StateType.FOCUSED) else "")
        except Exception as e: print("  ?", e)
    sys.stdout.flush()
def press(n): n.do_action(0) ; time.sleep(5)
def nxt(): press(find(r"^Next$", B))
time.sleep(5)
dump("welcome"); nxt()
dump("location"); nxt()
dump("keyboard"); nxt()
dump("customize"); nxt()
time.sleep(15); dump("partitions")
if MODE == "dual":
    full("choices on a disk with Windows")
    press(find(r"manual partitioning", ("radio button",))); nxt(); time.sleep(8); full("manual")
    for k in ["tab"] * 4 + ["down"] * 8: keys(k)
    full("manual after keys")
    for n in nodes():
        if showing(n) and re.search(r"free space", n.get_name() or "", re.I) and n.get_role_name() != "label":
            print("free space node", n.get_role_name(), n.get_component_iface() and n.grab_focus()); break
    time.sleep(3); full("free space focused")
    press(find(r"^Create$", B, t=15)); full("create dialog")
    for k in ["tab"] * 10: keys(k)
    print("DRIVE DUAL EXPLORED"); sys.exit(0)
press(find(r"erase disk", ("radio button",))); dump("partitions after erase"); nxt()
dump("users")
pw = "hq7-" + secrets.token_hex(4) + "-vk"
type_("Nova"); keys("tab"); keys("tab"); keys("tab"); type_(pw); keys("tab"); type_(pw)
c = find(r"log in automatically", ("check box",))
if not has(c, Atspi.StateType.CHECKED): press(c)
dump("users filled"); nxt()
dump("summary"); press(find(r"^Install$", B))
time.sleep(3); press(find(r"install now|^install$|^yes$", B))
for i in range(90):
    time.sleep(20)
    if any(showing(n) and re.search(r"all done|installation failed", n.get_name() or "", re.I) for n in nodes()): break
    if i % 6 == 0: dump("installing %d" % i)
dump("finished")
ok = any(showing(n) and re.search(r"all done", n.get_name() or "", re.I) for n in nodes())
print("DRIVE INSTALLED" if ok else "DRIVE FAIL install")
