"""Browser checks for the interface, as a demo and connected to a stand-in for the Mac app. Needs: pip install playwright && playwright install chromium"""
import json
from pathlib import Path
from playwright.sync_api import sync_playwright

PAGE = (Path(__file__).resolve().parent.parent / "ui" / "index.html").as_uri()


def drag(page, selector, dx, dy):
    b = page.locator(selector).bounding_box()
    x, y = b["x"] + b["width"] / 2, b["y"] + b["height"] / 2
    page.mouse.move(x, y)
    page.mouse.down()
    page.mouse.move(x + dx, y + dy)
    page.mouse.up()


def value(page, selector):
    return page.get_attribute(selector, "aria-valuetext")


with sync_playwright() as p:
    browser = p.chromium.launch()
    errors = []

    # Layout: no script errors, no sideways scroll, even panels on wide windows
    for width, height in ((1512, 890), (1180, 860), (720, 900), (390, 800)):
        page = browser.new_page(viewport={"width": width, "height": height})
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.goto(PAGE)
        page.wait_for_timeout(300)
        assert page.evaluate("document.documentElement.scrollWidth") <= width, f"sideways scroll at {width}"
        if width >= 1040:
            assert page.evaluate("document.documentElement.scrollHeight") <= height, f"not one screen at {width}"
            t = page.evaluate("[...document.querySelectorAll('.panel')].map(e => Math.round(e.getBoundingClientRect().top))")
            assert t[0] == t[2] and t[1] == t[3], f"panels not aligned: {t}"

    page = browser.new_page(viewport={"width": 1512, "height": 890})
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.goto(PAGE)

    # Faders, pan and double-click reset
    before = value(page, "#fd2")
    drag(page, "#fd2", 0, -60)
    assert value(page, "#fd2") != before
    drag(page, "#pan4", 25, 0)
    assert value(page, "#pan4").startswith("R")
    page.dblclick("#pan4")
    assert value(page, "#pan4") == "C"

    # A linked pair shares one fader and one level
    page.click("#link2")
    assert not page.is_visible("#fd3")
    assert value(page, "#fd2") == value(page, "#fd3")
    assert (value(page, "#pan2"), value(page, "#pan3")) == ("L100", "R100")

    # Group mute, solo and clear solo
    page.click("#muteDaw")
    assert page.get_attribute("#mute8", "aria-pressed") == "true"
    assert page.get_attribute("#mute0", "aria-pressed") == "false"
    page.click("#muteDaw")
    page.click("#solo1")
    page.click("#clr")
    assert page.get_attribute("#solo1", "aria-pressed") == "false"

    # Reset and undo
    level = value(page, "#fd2")
    page.click("#gear")
    page.click("#reset")
    assert value(page, "#fd2") != level
    page.click("#undo")
    assert value(page, "#fd2") == level

    # Effects can't go to Out 5/6, and an unplugged interface shows the warning
    page.click("#tab2")
    assert page.is_visible("#noret")
    page.click("text=Show as connected")
    assert page.is_visible("#alert")

    # Themes: the looks differ, are remembered, and Auto follows the system
    page = browser.new_page(viewport={"width": 1280, "height": 820}, color_scheme="light")
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.goto(PAGE)
    back = lambda: page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--page')+getComputedStyle(document.body).color")
    seen = set()
    for theme in ("dark", "light", "flat"):
        for _ in range(2):
            page.click("#gear")
            page.select_option("#theme", theme)
            page.click("#contrast")
            page.keyboard.press("Escape")
            seen.add(back())
            assert page.evaluate("document.documentElement.scrollHeight") <= 860
    assert len(seen) == 5, seen  # with high contrast, both dark themes use the same colours
    colored = lambda: page.evaluate("document.getElementById('color').checked")
    assert not colored(), "Flat dark starts with grey meters"
    page.click("#gear")
    page.select_option("#theme", "auto")
    assert colored(), "the other themes keep their colored meters"
    page.click("#contrast")
    page.reload()
    assert page.evaluate("[look.theme,look.contrast,document.documentElement.dataset.mode]") == ["auto", True, "light"]
    page.emulate_media(color_scheme="dark")
    page.wait_for_function("document.documentElement.dataset.mode==='dark'")

    # MIDI mapping in the demo, which plays the controller: map, undo removing, remember
    page = browser.new_page(viewport={"width": 1280, "height": 820})
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.goto(PAGE)
    page.click("#midi")
    page.click("#mapstart")
    page.click(".spot[data-id=fd0]")
    page.wait_for_selector(".spot[data-id=fd0].mapped")
    page.click("#mapdone")
    page.reload()
    page.click("#midi")
    assert page.inner_text("#mapcount") == "1 mapped"
    page.click("#mapclear")
    assert page.inner_text("#mapcount") == "Nothing mapped yet"
    page.click("#undo")
    assert page.inner_text("#mapcount") == "1 mapped"

    # The page inside the app: a stand-in for the Swift side records what the page sends
    page = browser.new_page(viewport={"width": 1280, "height": 820})
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.add_init_script("window.sent=[];window.webkit={messageHandlers:{ftu:{postMessage:m=>sent.push(JSON.parse(m))}}}")
    page.goto(PAGE)
    take = lambda: page.evaluate("sent.splice(0)")
    look = {"theme": "dark", "contrast": False, "color": True, "flatColor": False, "bg": "#14171c"}
    assert take() == [{"t": "ready", "look": look}]
    assert not page.is_visible("#m0 u") and page.inner_text("#pk16") == "pk −∞", "meters start empty"
    page.click("#tab1")
    page.wait_for_timeout(80)
    assert take() == [], "nothing may be sent before the app has given its state"

    strip = lambda db=-999, pan=0: {"db": db, "pan": pan, "mute": False, "solo": False}
    mix = {"s": [strip() for _ in range(16)], "l": [False] * 8,
           "m": {"db": 0, "bal": 0, "w": 1, "L": False, "R": False, "swap": False}}
    mix["s"][8] = strip(-12, -1)
    state = {"ui": {"pair": 0, "mix": [mix] * 4, "send": [-999] * 16, "prog": 2, "fx": [100, 64, 64], "ret": [-999, -999]},
             "connected": True, "released": 0, "clock": 0, "locked": False, "rate": 44100, "buffer": 7, "always": False,
             "macvol": True, "presets": ["Band"], "preset": None, "edited": False, "force": True, "error": None,
             "done": None, "undo": False}
    show = lambda **k: page.evaluate("t=>ftu.state(JSON.parse(t))", json.dumps({**state, **k}))
    show()
    page.wait_for_timeout(80)
    assert take() == [], "showing the state must not send anything back"
    assert value(page, "#fd8") == "−12.0 dB" and page.input_value("#rate") == "44.1 kHz" and page.input_value("#buffer") == "7"
    page.click("#mute8")
    page.wait_for_timeout(80)
    m = take()
    assert len(m) == 1 and m[0]["t"] == "ui" and m[0]["ui"]["mix"][0]["s"][8]["mute"] is True
    assert m[0]["ui"]["mix"][1]["s"][8]["mute"] is False
    show(force=False)
    assert page.get_attribute("#mute8", "aria-pressed") == "true", "a late update must not undo an edit"
    page.click("#gear")
    page.select_option("#buffer", "9")
    page.keyboard.press("Escape")
    page.select_option("#preset", "p:Band")
    assert take() == [{"t": "set", "k": "buffer", "v": 9}, {"t": "load", "name": "Band"}]
    page.evaluate("ftu.meters([...Array(16).fill(0),.5,1])")
    page.set_viewport_size({"width": 1280, "height": 1000})
    page.wait_for_timeout(100)
    off = page.evaluate("(()=>{const s=document.getElementById('m16'),v=s.style.getPropertyValue('--v')*s.style.getPropertyValue('--n');return Math.abs(v-Math.round(v))})()")
    assert off < 1e-6, "the lit part must end between two dots after a resize"
    page.set_viewport_size({"width": 1280, "height": 820})
    page.evaluate("ftu.midi([{k:'note',n:38,v:100,ch:10},{k:'note',n:60,v:9,ch:1}])")
    page.click("#midi")
    page.wait_for_selector(".mrow")
    rows = page.inner_text("#mrows")
    assert "Snare" in rows and "C3" in rows
    page.keyboard.press("Escape")
    page.click("#gear")
    page.select_option("#theme", "light")
    assert take() == [{"t": "look", "look": {**look, "theme": "light", "bg": "#eceef2"}}]
    page.keyboard.press("Escape")

    # MIDI control inside the app
    midi = lambda k, n, v, ch=1: page.evaluate("e=>ftu.midi([e])", {"k": k, "n": n, "v": v, "ch": ch})
    pressed = lambda s: page.get_attribute(s, "aria-pressed") == "true"
    show(presets=["Band", "Solo <b>"], preset=None)
    page.click("#midi")
    page.click("#mapstart")
    ids = page.evaluate("[...document.querySelectorAll('#map .spot[data-id]')].map(b=>b.dataset.id)")
    assert len(ids) == 16 * 5 + 8 + 7 + 6 + 8 + 4 and len(set(ids)) == len(ids), len(ids)
    assert page.evaluate("document.documentElement.scrollHeight") <= 820, "mapping mode must fit too"

    def learn(target, *message):
        page.click(f".spot[data-id={target}]")
        midi(*message)
        assert page.locator(f".spot[data-id={target}].mapped").count() == 1, target

    learn("fd8", "cc", 7, 90)
    learn("pan8", "bend", 0, 64)
    learn("mute8", "note", 36, 100, 10)
    learn("solo8", "cc", 20, 127)
    learn("swap", "cc", 21, 127)
    learn("prog6", "pc", 3, 0)
    learn("tab1", "note", 40, 100)
    page.click(".spot[data-id=mf]")
    midi("press", 0, 50)
    midi("note", 50, 100)
    assert "Move a knob" in page.inner_text("#maphint"), "a pad can't move a fader"
    midi("cc", 7, 91)
    assert page.locator(".spot[data-id=fd8].mapped").count() == 0, "one message moves one control"
    learn("fd8", "cc", 7, 5)
    page.click("#pspot")
    page.click(".prow[data-id=next]")
    midi("note", 41, 100)
    page.click(".prow >> text=Solo <b>")
    midi("pc", 9, 0)
    page.keyboard.press("Escape")
    page.click(".spot[data-id=mf]")
    midi("cc", 8, 1)
    page.click(".spot[data-id=mf]")
    page.click("#mapdel")
    page.keyboard.press("Escape")
    assert not page.is_visible("#mapbar") and page.evaluate("!document.getElementById('main').inert")
    saved = [m for m in take() if m["t"] == "map"][-1]["map"]
    assert saved == {"soft": True, "items": {"fd8": "cc:7:1", "pan8": "bend:0:1", "mute8": "note:36:10", "solo8": "cc:20:1",
                                             "swap": "cc:21:1", "prog6": "pc:3:1", "tab1": "note:40:1", "next": "note:41:1",
                                             "p:Solo <b>": "pc:9:1"}}, saved

    show(presets=["Band", "Solo <b>"])
    take()
    before = value(page, "#fd8")
    midi("cc", 7, 10)
    assert value(page, "#fd8") == before and take() == [], "a knob far from the value on screen must not jump"
    assert "take over" in page.inner_text("#tip")
    midi("cc", 7, 100)
    midi("cc", 7, 127)
    assert value(page, "#fd8") == "0.0 dB", "it takes over after passing the value"
    assert take()[-1]["ui"]["mix"][0]["s"][8]["db"] == 0, "sent right away, without waiting for a timer"
    page.evaluate("document.getElementById('soft').click()")
    midi("cc", 7, 0)
    assert value(page, "#fd8") == "−∞ dB", "without the switch it jumps"
    midi("note", 36, 100, 10)
    assert pressed("#mute8")
    midi("note", 36, 100, 9)
    assert pressed("#mute8"), "another channel does nothing"
    midi("cc", 20, 0)
    midi("cc", 20, 127)
    midi("cc", 20, 0)
    assert pressed("#solo8"), "press and release count once"
    midi("cc", 21, 0)
    midi("cc", 21, 127)
    midi("cc", 21, 127)
    midi("cc", 21, 127)
    assert pressed("#swap"), "a button that never sends 0 toggles on every press"
    midi("pc", 3, 0)
    assert pressed("#prog6") and not pressed("#prog2")
    take()
    midi("note", 41, 100)
    midi("note", 41, 100)
    midi("pc", 9, 0)
    assert [m["name"] for m in take()] == ["Band", "Solo <b>", "Solo <b>"]
    midi("note", 40, 100)
    assert page.get_attribute("#tab1", "aria-selected") == "true"
    take()
    show(connected=False, released=0)
    midi("note", 36, 100, 10)
    assert take() == [], "nothing moves while the interface is missing"

    show(connected=False, released=None)
    assert "Driver not found" in page.inner_text("#alert") and page.is_disabled("#preset")

    assert not errors, errors
    browser.close()
print("All checks passed")
