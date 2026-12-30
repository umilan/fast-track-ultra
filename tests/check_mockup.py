"""Browser checks for the mockup. Needs: pip install playwright && playwright install chromium"""
from pathlib import Path
from playwright.sync_api import sync_playwright

PAGE = (Path(__file__).resolve().parent.parent / "mockup" / "index.html").as_uri()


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

    assert not errors, errors
    browser.close()
print("All checks passed")
