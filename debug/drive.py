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
def press(n): n.do_action(0) ; time.sleep(5)
def nxt(): press(find(r"^Next$", B))
time.sleep(5)
dump("welcome"); nxt()
dump("location"); nxt()
dump("keyboard"); nxt()
dump("customize"); nxt()
time.sleep(15); dump("partitions")
press(find(r"erase disk", ("radio button",))); dump("partitions after erase"); nxt()
dump("users")
pw = secrets.token_hex(3).upper() + "-w7q" + secrets.token_hex(4)
e = [n for n in nodes() if showing(n) and n.get_role_name() in ("text", "password text", "entry")]
print("fields", [(n.get_role_name(), n.get_name()) for n in e])
for n, v in zip(e, ["Nova Test", "nova", "nova-vm", pw, pw]):
    n.set_text_contents(v); time.sleep(1)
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
