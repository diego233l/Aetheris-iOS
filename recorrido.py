import subprocess, time, re, os, json, urllib.request, xml.etree.ElementTree as ET

OUT = "capturas"
os.makedirs(OUT, exist_ok=True)
PKG = "es.byaetheris.moderna"
n = [0]


def sh(c):
    return subprocess.run(c, shell=True, capture_output=True, text=True).stdout


def adb(c):
    return sh("adb shell " + c)


def shot(name, wait=1.5):
    time.sleep(wait)
    n[0] += 1
    f = f"{OUT}/{n[0]:02d}_{name}.png"
    subprocess.run(f"adb exec-out screencap -p > {f}", shell=True)
    print("captura", f, flush=True)


W, H = 1080, 2400
for _ in range(40):
    m = re.findall(r"(\d+)x(\d+)", adb("wm size"))
    if m:
        W, H = map(int, m[-1]); break
    time.sleep(3)
print("pantalla", W, H, flush=True)
time.sleep(15)


def nodes():
    for _ in range(3):
        x = sh("adb exec-out uiautomator dump /dev/tty 2>/dev/null")
        i, j = x.find("<?xml"), x.rfind("</hierarchy>")
        if i >= 0 and j > 0:
            try:
                return list(ET.fromstring(x[i:j + 12]).iter("node"))
            except Exception:
                pass
        time.sleep(1)
    return []


def box(nd):
    return list(map(int, re.findall(r"\d+", nd.get("bounds"))))


def center(nd):
    a = box(nd)
    return (a[0] + a[2]) // 2, (a[1] + a[3]) // 2


def find(pred):
    for nd in nodes():
        if pred(nd.get("text") or "", nd.get("content-desc") or ""):
            return nd


def tap(x, y):
    adb(f"input tap {int(x)} {int(y)}")


def tap_text(t, exact=True, desc=True):
    if exact:
        nd = find(lambda tx, d: tx == t or (desc and d == t))
    else:
        nd = find(lambda tx, d: t in tx or (desc and t in d))
    if nd is None:
        print("no encontrado:", t, flush=True)
        return False
    tap(*center(nd))
    return True


def swipe_up(frac=0.55):
    adb(f"input swipe {W // 2} {int(H * 0.78)} {W // 2} {int(H * (0.78 - frac))} 450")


def to_top():
    for _ in range(3):
        adb(f"input swipe {W // 2} {int(H * 0.25)} {W // 2} {int(H * 0.95)} 200")
    time.sleep(1)


def back():
    adb("input keyevent 4")
    time.sleep(1.5)


def tab(label, idx):
    if not tap_text(label):
        tap(W * (idx + 0.5) / 5, H - int(H * 0.055))
    time.sleep(2)


def wait_text(t, secs=60):
    end = time.time() + secs
    while time.time() < end:
        if find(lambda tx, d: tx == t or d == t):
            return True
        time.sleep(1.5)
    return False


def step(fn):
    try:
        fn()
    except Exception as e:
        print("fallo en", fn.__name__, e, flush=True)


# barra de estado limpia (modo demo)
adb("settings put global sysui_demo_allowed 1")
for k, extra in [("enter", ""), ("clock", "-e hhmm 0941"), ("battery", "-e level 100 -e plugged false"),
                 ("network", "-e wifi show -e level 4"), ("notifications", "-e visible false")]:
    adb(f"am broadcast -a com.android.systemui.demo -e command {k} {extra}")

adb(f"pm grant {PKG} android.permission.POST_NOTIFICATIONS")
adb(f"monkey -p {PKG} -c android.intent.category.LAUNCHER 1")
for _ in range(3):
    time.sleep(0.5)
    n[0] += 1
    subprocess.run(f"adb exec-out screencap -p > {OUT}/{n[0]:02d}_arranque.png", shell=True)
wait_text("Inicio", 90)
time.sleep(8)


def inicio():
    shot("inicio", 1)
    for i in range(7):
        swipe_up()
        shot(f"inicio_{i + 2}", 2.5)


def explorar():
    tab("Explorar", 1)
    shot("explorar", 3)
    swipe_up()
    shot("explorar_2", 2.5)
    to_top()
    cands = [nd for nd in nodes() if nd.get("clickable") == "true" and H * 0.3 < center(nd)[1] < H * 0.85]
    if cands:
        big = max(cands, key=lambda nd: (box(nd)[2] - box(nd)[0]) * (box(nd)[3] - box(nd)[1]))
        tap(*center(big))
        shot("coleccion", 4)
        swipe_up()
        shot("coleccion_2", 3)
        pr = find(lambda tx, d: "€" in tx)
        if pr:
            tap(*center(pr))
            time.sleep(3)


def producto():
    if not find(lambda tx, d: tx.startswith("Añadir") or tx.startswith("Avísame")):
        req = urllib.request.Request("https://byaetheris.es/products.json?limit=50", headers={"User-Agent": "Mozilla/5.0"})
        prods = json.load(urllib.request.urlopen(req))["products"]
        h = next(p["handle"] for p in prods if any(v["available"] for v in p["variants"]))
        adb(f"am start -n {PKG}/.MainActivity --es product {h}")
        time.sleep(5)
    shot("producto", 3)
    fav = find(lambda tx, d: "avorit" in d.lower())
    if fav:
        tap(*center(fav))
        time.sleep(1)
    if tap_text("Añadir", exact=False, desc=False):
        shot("producto_anadido", 1.2)
    swipe_up(0.5)
    shot("producto_2", 2.5)
    swipe_up(0.5)
    shot("producto_3", 2.5)
    swipe_up(0.5)
    shot("producto_4", 2.5)
    back()
    back()


def pestanas():
    tab("Carrito", 3)
    shot("carrito", 3)
    swipe_up()
    shot("carrito_2", 2)
    tab("Favoritos", 2)
    shot("favoritos", 3)
    tab("Perfil", 4)
    shot("perfil", 2.5)
    swipe_up()
    shot("perfil_2", 2)


def buscar():
    tab("Inicio", 0)
    to_top()
    if tap_text("Buscar en Aetheris", exact=False) or tap_text("Buscar", exact=False):
        shot("buscar", 2.5)
        adb("input text vainilla")
        time.sleep(1)
        adb("input keyevent 66")
        shot("buscar_resultados", 4)
        adb("input keyevent 4")
        back()


def web():
    tab("Perfil", 4)
    to_top()
    swipe_up()
    time.sleep(1)
    if tap_text("Política de privacidad"):
        shot("web_privacidad", 8)
        back()


def sin_conexion():
    adb("cmd connectivity airplane-mode enable")
    adb("svc wifi disable")
    adb("svc data disable")
    shot("sin_conexion_en_uso", 6)
    adb(f"am force-stop {PKG}")
    adb(f"monkey -p {PKG} -c android.intent.category.LAUNCHER 1")
    shot("sin_conexion_al_abrir", 6)
    adb("cmd connectivity airplane-mode disable")
    adb("svc wifi enable")
    adb("svc data enable")
    shot("reconectado", 15)


for f in [inicio, explorar, producto, pestanas, buscar, web, sin_conexion]:
    step(f)
