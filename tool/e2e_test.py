"""End-to-end smoke test of the Flutter web build in headless Chromium (iPad-sized).

  python3 -m http.server 8090 --bind 127.0.0.1 -d build/web &
  uv run --with playwright python tool/e2e_test.py <out_dir> <photo.jpg>
"""
import sys
import time
import pathlib
from playwright.sync_api import sync_playwright

OUT = pathlib.Path(sys.argv[1])
PHOTO = sys.argv[2]
URL = sys.argv[3] if len(sys.argv) > 3 else "http://127.0.0.1:8090/"
OUT.mkdir(parents=True, exist_ok=True)
logs = []


def shot(page, name):
    page.screenshot(path=str(OUT / f"{name}.png"))


def find(page, locator, tries=25):
    """Flutter draws on a canvas and builds lists lazily, so Playwright can't
    scroll to an element: wheel-scroll until it exists AND is on screen."""
    for _ in range(tries):
        if locator.count() > 0:
            box = locator.first.bounding_box()
            if box and 70 <= box["y"] and box["y"] + box["height"] <= 800:
                return locator.first
            if box:
                page.mouse.move(590, 450)
                page.mouse.wheel(0, max(-400, min(400, box["y"] - 400)))
                time.sleep(0.4)
                continue
        page.mouse.move(590, 450)
        page.mouse.wheel(0, 350)
        time.sleep(0.4)
    raise AssertionError(f"not found on screen: {locator}")


def listed(page, text):
    """How many accessibility nodes show this text (as text or as a label)."""
    return page.get_by_text(text).count() + page.locator(f'flt-semantics[aria-label*="{text}"]').count()


def enable_semantics(page):
    page.wait_for_selector("flt-semantics-placeholder", state="attached", timeout=60000)
    time.sleep(2)
    # Turn on Flutter's accessibility tree so widgets can be found by role/label.
    page.evaluate("document.querySelector('flt-semantics-placeholder').click()")
    time.sleep(1)


def run(page):
    enable_semantics(page)
    shot(page, "01_list")

    page.get_by_role("button", name="New report").click()
    time.sleep(1)
    # First run: the inspector profile dialog appears.
    shot(page, "01b_profile_dialog")
    page.get_by_role("textbox", name="Your name").click()
    page.keyboard.type("A. Inspector")
    page.get_by_role("button", name="Save").click()
    time.sleep(1.5)
    shot(page, "02_editor_new")
    assert page.get_by_text("A. Inspector").count() > 0 or page.get_by_role("textbox", name="Prepared by").count() > 0

    def fill(label, text, nth=0, need=None):
        """Type into the nth textbox with this label, once at least `need` exist."""
        need = need or nth + 1
        loc = page.get_by_role("textbox", name=label)
        for _ in range(15):
            if loc.count() >= need:
                break
            page.mouse.move(590, 450)
            page.mouse.wheel(0, 350)
            time.sleep(0.4)
        box = find(page, loc.nth(nth))
        box.click()
        time.sleep(0.3)
        page.keyboard.type(text)
        time.sleep(0.3)

    # Documentation & traceability: at the top, expanded by default.
    fill("EDMS N°", "3531721")
    fill("Distribution", "EP-SO")

    def pick(text):
        """Choose an entry in an open dropdown menu."""
        time.sleep(0.8)
        for loc in (page.get_by_role("option", name=text), page.get_by_role("menuitem", name=text),
                    page.get_by_role("button", name=text), page.get_by_text(text, exact=True)):
            if loc.count() > 0:
                find(page, loc.last).click()
                time.sleep(0.8)
                return
        raise AssertionError(f"menu entry not found: {text}")

    # Safety rules: pick by domain, remove one, add free-text standards.
    find(page, page.get_by_text("All domains")).click()
    pick("Electrical Safety (EL)")
    find(page, page.get_by_text("Choose…")).click()
    pick("Code C-1 – Electrical Safety Code (1990)")
    find(page, page.get_by_text("Electrical Safety (EL)")).click()
    pick("Chemical Safety (C)")
    find(page, page.get_by_text("Choose…")).click()
    pick("SR-C – Chemical Agents")
    shot(page, "02c_safety_rules")
    find(page, page.get_by_role("button", name="Remove SR-C – Chemical Agents")).click()
    time.sleep(0.5)
    fill("Other standards", "IEC 60204-1")
    shot(page, "02b_traceability")
    fill("Experiment / Lab / equipment", "ALICE ITS lab")
    fill("Location", "Building 1 Room 001")
    fill("Participants", "A. Martin, B. Dupont")
    page.get_by_role("button", name="Follow-up visit").click()
    fill("Context", "Follow-up of the June visit.")
    fill("Notes", "Cabling tidy, covers installed.", nth=0)  # first section notes

    with page.expect_file_chooser(timeout=10000) as fc:
        find(page, page.get_by_role("button", name="Add from library")).click()
    fc.value.set_files(PHOTO)
    time.sleep(3)
    fill("Description", "Rack with IP2X covers installed.")
    shot(page, "03_observation")

    # Draw on the photo.
    find(page, page.get_by_role("button", name="Draw")).click()
    time.sleep(2)
    page.mouse.move(400, 300)
    page.mouse.down()
    for i in range(30):
        page.mouse.move(400 + i * 10, 300 + i * 5)
    page.mouse.up()
    page.get_by_role("button", name="Save").click()
    time.sleep(3)

    # Add an Electrical section.
    find(page, page.get_by_role("button", name="Add observation section")).click()
    time.sleep(0.8)
    shot(page, "04_add_section_menu")
    page.get_by_text("Electrical", exact=True).last.click()
    time.sleep(1)
    # Several "Notes" boxes exist and Flutter's accessibility order isn't screen
    # order. The new section is the last card, directly above the
    # "Add observation section" button: pick the Notes box just above it.
    button = find(page, page.get_by_role("button", name="Add observation section"))
    by = button.bounding_box()["y"]
    notes = page.get_by_role("textbox", name="Notes")
    above = sorted((b["y"], i) for i in range(notes.count())
                   if (b := notes.nth(i).bounding_box()) and b["y"] < by)
    notes.nth(above[-1][1]).click()
    time.sleep(0.3)
    page.keyboard.type("Emergency stop not labelled.")
    time.sleep(0.3)

    # Add an action with the "+ 2 weeks" deadline.
    find(page, page.get_by_role("button", name="Add action")).click()
    time.sleep(1)
    fill("Action", "Label the emergency stop")
    fill("Responsible", "B. Dupont")
    find(page, page.get_by_text("Before operation")).click()
    time.sleep(0.8)
    for loc in (page.get_by_role("option", name="Inspection date + 2 weeks"),
                page.get_by_role("menuitem", name="Inspection date + 2 weeks"),
                page.get_by_role("button", name="Inspection date + 2 weeks"),
                page.get_by_text("Inspection date + 2 weeks")):
        if loc.count() > 0:
            loc.last.click()
            break
    else:
        raise AssertionError("deadline option not found")
    time.sleep(0.8)
    shot(page, "05_actions")


    page.get_by_role("button", name="Export & email").click()
    page.get_by_role("button", name="Send by email").wait_for(timeout=30000)
    shot(page, "07_report_ready")
    with page.expect_download(timeout=30000) as dl:
        page.get_by_role("button", name="Send by email").click()
    d = dl.value
    d.save_as(str(OUT / d.suggested_filename))
    print("DOWNLOADED", d.suggested_filename)
    import zipfile
    xml = zipfile.ZipFile(OUT / d.suggested_filename).read("word/document.xml").decode()
    for expected in ("ALICE ITS lab: safety visit SUMMARY", "A. Inspector (EP-DI-SO)", "General observations",
                     "Electrical observations", "Emergency stop not labelled.", "Label the emergency stop", "3531721",
                     "Code C-1 – Electrical Safety Code (1990)", "IEC 60204-1"):
        assert expected in xml, f"missing in docx: {expected}"
    assert "SR-C – Chemical Agents" not in xml, "removed rule still in docx"
    print("DOCX CONTENT OK")
    time.sleep(1)

    page.reload()
    enable_semantics(page)
    shot(page, "08_list_after_reload")
    assert listed(page, "ALICE ITS lab") > 0, "report missing after reload"
    print("LIST CONTAINS REPORT: True")

    # Delete with the row's delete button: Cancel keeps it, Delete removes it
    # (and its photos: no image records left in IndexedDB).
    page.get_by_role("button", name="Delete report").first.click()
    time.sleep(0.8)
    page.get_by_role("button", name="Cancel").click()
    time.sleep(0.8)
    assert listed(page, "ALICE ITS lab") > 0, "Cancel deleted the report"
    page.get_by_role("button", name="Delete report").first.click()
    time.sleep(0.8)
    shot(page, "09_delete_confirm")
    page.get_by_role("button", name="Delete", exact=True).click()
    time.sleep(1.5)
    assert listed(page, "ALICE ITS lab") == 0, "report still listed after delete"
    counts = page.evaluate("""() => new Promise((ok, fail) => {
        const r = indexedDB.open('inspection_reports');
        r.onerror = fail;
        r.onsuccess = () => {
          const t = r.result.transaction(['reports', 'images']);
          const a = t.objectStore('reports').count(), b = t.objectStore('images').count();
          t.oncomplete = () => ok([a.result, b.result]);
        };
    })""")
    assert counts == [0, 0], f"left in storage (reports, images): {counts}"
    page.reload()
    enable_semantics(page)
    assert listed(page, "ALICE ITS lab") == 0, "report back after reload"
    print("DELETE OK")


with sync_playwright() as p:
    b = p.chromium.launch()
    # ignore_https_errors: lets the test use the private CA's server cert.
    ctx = b.new_context(viewport={"width": 1180, "height": 820}, accept_downloads=True, ignore_https_errors=True)
    page = ctx.new_page()
    page.on("console", lambda m: logs.append(f"{m.type}: {m.text}"))
    page.on("pageerror", lambda e: logs.append(f"PAGEERROR: {e}"))
    page.goto(URL)
    try:
        run(page)
    except Exception:
        shot(page, "zz_failure")
        raise
    finally:
        b.close()
        errs = [l for l in logs if any(w in l.lower() for w in ("error", "exception", "content security policy", "refused"))]
        print("CONSOLE ERRORS:", errs[:10])
