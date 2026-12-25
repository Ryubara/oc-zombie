"""The move stick under the iOS identifier shapes, through the real deployed shell.

Godot 4.7.2 hands `InputEventScreen*.index` the raw iOS `touch.identifier`, i32-cast, with no
remapping (godot#95941), and WebKit seeds that identifier from `arc4random()` exposed as signed
32-bit — about half of iOS sessions emit NEGATIVE identifiers for every touch (deckhand#304),
and some sessions report it incrementing per event regardless of finger. This probe forges
those shapes in Chromium at the exact conversion point — `Touch.prototype.identifier` is
redefined in an init script, so every touch event the deployed shell reads carries the forged
id — and drives real fingers through CDP `Input.dispatchTouchEvent` (the deadnight discipline:
every event carries every finger down; a `touchEnd` names only the finger that lifts).

Shapes (one fresh page each, 844x390 CSS at ratio 1, has_touch, `?probe&play`):

  stick_stable_huge  — id 1738566069 stable per finger: the stick walks (the control; stable
                       ids could never kill it before the fix either).
  stick_stable_neg   — id -1738566069 stable (the i32 wrap): RED before the fix — the `-1`
                       sentinel read it as "no finger": stick (0,0), speed 0, the ring faint at
                       rest while the finger drags on it (Noah's incident, engine shape N).
  stick_churn_slow   — id = base + one per event, slow drags inside the leash: the stick walks
                       (position attribution rescued it; the control).
  stick_churn_fast   — churn + the first move past the 150-canvas-px (54.2 CSS px) leash: RED
                       before the fix — the drag was dropped and the ring froze at the
                       touchdown (engine shape D).
  look_stable        — a look drag on a stable id: the view turns (the control).
  twin_neg_stable    — the twin-stick posture of the incident (the first dispatch's P6): the
                       stick finger on a negative id while a stable-id look finger turns the
                       view. RED before the fix: stick FROZEN (0,0) with the ring faint, look
                       ALIVE. GREEN after: the stick TRACKS (bright ring, knob out, walking)
                       while the look keeps turning.

Every check prints ok/FAIL; screenshots of the ring state go to the output folder. The
pointermove-count pin (#470: touch pointermoves reaching the engine as mouse motion) is parked
with the page-hardening lane; the counts here are informational only.

    uv run --project <kit>/python gds quiet -- \\
        uv run --with playwright==1.64.1 python tools/web_smoke/touch_ios_ids.py build/web <out>

Exits 1 on any check that fails. Run it under `gds quiet`.
"""

from __future__ import annotations

import argparse
import functools
import http.server
import json
import math
import sys
import threading
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

PAGE_W = 844
PAGE_H = 390
RATIO = 1
READY_TIMEOUT_S = 150.0
STEP_PERIOD_S = 0.03
IOS_ID = 1738566069  # psoul-art's observed value, godot#95941, iPhone 13 Pro, Godot 4.7.
LOOK_SENSITIVITY_DEG_PER_PX = 0.1  # TouchControls.look_sensitivity, the scene's value.

FORGE_JS = """
(() => {
  const mode = new URLSearchParams(location.search).get('idmode') || 'off';
  window.__idmode = mode;
  window.__idcount = 0;
  window.__pointer = {touchMoves: 0, touchMoveAbsX: 0, mouseMoves: 0};
  window.addEventListener('pointermove', (e) => {
    if (e.pointerType === 'touch') {
      window.__pointer.touchMoves += 1;
      window.__pointer.touchMoveAbsX += Math.abs(e.movementX || 0);
    } else {
      window.__pointer.mouseMoves += 1;
    }
  }, true);
  const base = __IOS_ID__;
  // The native getter, so the twin shape can tell the fingers apart: CDP dispatches them on
  // distinct touch ids (stick 1, look 2) and the shell reads each one's real identifier.
  const native = Object.getOwnPropertyDescriptor(Touch.prototype, 'identifier');
  window.__forgeNative = !!(native && native.get);
  try {
    Object.defineProperty(Touch.prototype, 'identifier', {
      configurable: true,
      get() {
        const real = window.__forgeNative ? native.get.call(this) : 0;
        if (mode === 'churn') return base + (window.__idcount++);
        if (mode === 'stable_neg') return -base;
        if (mode === 'stable_huge') return base;
        if (mode === 'twin_neg_stable') return real === 2 ? base : -base;
        return 0;
      },
    });
    window.__forgeOk = true;
  } catch (e) {
    window.__forgeOk = false;
    window.__forgeError = String(e);
  }
})();
""".replace("__IOS_ID__", str(IOS_ID))


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *_args: object) -> None:
        return


def serve(folder: Path) -> tuple[http.server.ThreadingHTTPServer, int]:
    handler = functools.partial(QuietHandler, directory=str(folder))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, server.server_address[1]


class Hand:
    """Every finger down at once: a touch event carries all of them (the deadnight discipline —
    a touchEnd that lists only the second releases only it; a touchMove without it releases
    nothing). Copied from touch_smoke.py's proven discipline."""

    def __init__(self, page) -> None:
        self.cdp = page.context.new_cdp_session(page)
        self.fingers: dict[int, dict] = {}

    def _send(self, kind: str, only: int | None = None) -> None:
        points = (
            [self.fingers[only]] if only is not None else [f for f in self.fingers.values()]
        )
        self.cdp.send("Input.dispatchTouchEvent", {"type": kind, "touchPoints": points})

    def down(self, ident: int, x: float, y: float) -> None:
        self.fingers[ident] = {"x": x, "y": y, "id": ident}
        self._send("touchStart")

    def move(self, ident: int, x: float, y: float) -> None:
        self.fingers[ident]["x"] = x
        self.fingers[ident]["y"] = y
        self._send("touchMove")

    def up(self, ident: int) -> None:
        finger = self.fingers.pop(ident)
        self.cdp.send(
            "Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": [finger]}
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("build", type=Path, help="the web export's folder (build/web)")
    parser.add_argument("out", type=Path, help="where the screenshots and result.json go")
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    server, port = serve(args.build)
    checks: dict[str, dict] = {}
    problems: list[str] = []

    def check(name: str, ok: bool, detail: str) -> None:
        checks[name] = {"ok": bool(ok), "detail": detail}
        if not ok:
            problems.append(f"{name}: {detail}")
        print(("ok   " if ok else "FAIL ") + name + " (" + detail + ")", flush=True)

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(
            args=["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"]
        )

        def open_page(idmode: str):
            context = browser.new_context(
                viewport={"width": PAGE_W, "height": PAGE_H},
                device_scale_factor=RATIO,
                is_mobile=True,
                has_touch=True,
            )
            context.add_init_script(FORGE_JS)  # the mode comes from the page's own ?idmode= param
            page = context.new_page()
            console: list[str] = []
            page.on("console", lambda m: console.append(m.text) if m.type == "error" else None)
            page.on("pageerror", lambda e: console.append(str(e)))
            page.goto(
                f"http://127.0.0.1:{port}/index.html?probe&play&idmode={idmode}",
                wait_until="load",
            )
            page.wait_for_function(
                "window.gdprobe && window.gdprobe.ready === true",
                timeout=READY_TIMEOUT_S * 1000,
            )
            return context, page, console

        def probe(page) -> dict:
            return page.evaluate("Object.assign({}, window.gdprobe || {})")

        def settle(seconds: float = 0.35) -> None:
            time.sleep(seconds)

        def sim_wait(page, seconds: float) -> None:
            """Waits `seconds` of the game's own time (60 physics ticks a second), however
            slowly the page draws — touch_smoke.py's proven discipline: a software renderer
            draws a few frames a second and a wall-clock window expires between frames, so
            the walk-down after a lift is read in the game's clock, not the wall's."""
            start = probe(page).get("ticks")
            if start is None:
                time.sleep(seconds)
                return
            end = time.time() + seconds * 20 + 5
            while time.time() < end:
                state = probe(page)
                if state.get("dead") or state.get("ticks", start) - start >= seconds * 60:
                    return
                time.sleep(0.02)

        def stick_shape(name: str, idmode: str, first_jump_css: float) -> None:
            """One finger on the ring: a 12-step drag of 4.5 CSS px up (54 CSS px ~ the full
            150-canvas-px push), except the first move when `first_jump_css` is larger (the
            churn-fast shape: past the 54.2 CSS px leash)."""
            context, page, console = open_page(idmode)
            try:
                state = probe(page)
                canvas_w = float(state.get("canvas_w") or 2337)
                inner_w = page.evaluate("window.innerWidth")
                scale = canvas_w / max(inner_w, 1.0)
                x = float(state["home_x"]) / scale
                y = float(state["home_y"]) / scale
                hand = Hand(page)
                before = probe(page)
                hand.down(1, x, y)
                settle(0.1)
                jump = first_jump_css
                for step in range(1, 13):
                    hand.move(1, x, y - jump * step if step == 1 else y - first_jump_css - 4.5 * (step - 1))
                    time.sleep(STEP_PERIOD_S)
                settle()
                mid = probe(page)
                page.screenshot(path=str(args.out / f"{name}_mid.png"))
                hand.up(1)
                sim_wait(page, 0.8)
                after = probe(page)
                ptr = page.evaluate("window.__pointer")
                forge = page.evaluate(
                    "[window.__forgeOk, window.__forgeNative, window.__idmode]"
                )
                detail = (
                    f"idmode={idmode} forge={forge} scale={scale:.3f} home_css=({x:.1f},{y:.1f}) "
                    f"stick_mid=({mid.get('stick_x')},{mid.get('stick_y')}) "
                    f"speed_mid={mid.get('speed')} stick_after=({after.get('stick_x')},{after.get('stick_y')}) "
                    f"speed_after={after.get('speed')} "
                    f"moved={math.dist((before['x'], before['z']), (after['x'], after['z'])):.2f} "
                    f"touch_pointermoves={ptr['touchMoves']} errors={console[:3]}"
                )
                check(
                    f"{name}: the stick walks",
                    mid.get("stick_y", 0) < -0.8 and mid.get("speed", 0) > 3.0,
                    detail,
                )
                check(
                    f"{name}: the stick stops when the thumb lifts",
                    after.get("speed", 99) < 0.3,
                    f"speed_after={after.get('speed')}",
                )
            finally:
                context.close()

        def look_shape(name: str, idmode: str) -> None:
            context, page, console = open_page(idmode)
            try:
                state = probe(page)
                canvas_w = float(state.get("canvas_w") or 2337)
                inner_w = page.evaluate("window.innerWidth")
                scale = canvas_w / max(inner_w, 1.0)
                x, y = PAGE_W * 0.62, PAGE_H * 0.35
                hand = Hand(page)
                hand.down(1, x, y)
                settle(0.1)
                before = probe(page)
                for step in range(1, 13):
                    hand.move(1, x + 8 * step, y)
                    time.sleep(STEP_PERIOD_S)
                settle()
                mid = probe(page)
                page.screenshot(path=str(args.out / f"{name}_mid.png"))
                hand.up(1)
                settle(0.4)
                after = probe(page)
                want = -96.0 * scale * LOOK_SENSITIVITY_DEG_PER_PX
                got = (mid.get("yaw", 0) - before.get("yaw", 0) + 180.0) % 360.0 - 180.0
                moved = math.dist((before["x"], before["z"]), (after["x"], after["z"]))
                detail = (
                    f"idmode={idmode} turned {got:.2f} deg, designed {want:.2f}, "
                    f"moved {moved:.3f} m, errors={console[:3]}"
                )
                check(f"{name}: the look drag turns the view", abs(got - want) <= abs(want) * 0.3, detail)
                check(f"{name}: the look drag moves nothing", moved < 0.05, f"moved {moved:.3f} m")
            finally:
                context.close()

        def twin_shape(name: str, idmode: str) -> None:
            """The twin-stick posture of the incident: the stick finger on a negative id, a
            stable-id look finger turning the view. Both fingers are listed in every event."""
            context, page, console = open_page(idmode)
            try:
                state = probe(page)
                canvas_w = float(state.get("canvas_w") or 2337)
                inner_w = page.evaluate("window.innerWidth")
                scale = canvas_w / max(inner_w, 1.0)
                sx = float(state["home_x"]) / scale
                sy = float(state["home_y"]) / scale
                lx, ly = PAGE_W * 0.62, PAGE_H * 0.35
                hand = Hand(page)
                before = probe(page)
                hand.down(1, sx, sy)  # the stick finger: forged -base
                settle(0.1)
                hand.down(2, lx, ly)  # the look finger: forged +base (stable)
                settle(0.1)
                for step in range(1, 13):
                    hand.move(1, sx, sy - 4.5 * step)
                    hand.move(2, lx + 8 * step, ly)
                    time.sleep(STEP_PERIOD_S)
                settle()
                mid = probe(page)
                page.screenshot(path=str(args.out / f"{name}_mid.png"))
                hand.up(1)  # the stick finger lifts; the look finger stays down
                sim_wait(page, 0.8)
                after_stick = probe(page)
                hand.up(2)
                sim_wait(page, 0.4)
                after = probe(page)
                yaw_delta = (mid.get("yaw", 0) - before.get("yaw", 0) + 180.0) % 360.0 - 180.0
                forge = page.evaluate("[window.__forgeOk, window.__forgeNative, window.__idmode]")
                detail = (
                    f"idmode={idmode} forge={forge} scale={scale:.3f} "
                    f"stick_mid=({mid.get('stick_x')},{mid.get('stick_y')}) speed_mid={mid.get('speed')} "
                    f"yaw_mid_delta={yaw_delta:.2f} speed_after_stick_lift={after_stick.get('speed')} "
                    f"speed_after={after.get('speed')} errors={console[:3]}"
                )
                check(
                    f"{name}: the negative-id stick tracks while the look finger turns",
                    mid.get("stick_y", 0) < -0.8
                    and mid.get("speed", 0) > 3.0
                    and yaw_delta < -5.0,
                    detail,
                )
                check(
                    f"{name}: lifting the stick finger stops the walk, the look finger lives on",
                    after_stick.get("speed", 99) < 0.3 and after.get("speed", 99) < 0.3,
                    f"speed_after_stick_lift={after_stick.get('speed')} speed_after={after.get('speed')}",
                )
            finally:
                context.close()

        stick_shape("stick_stable_huge", "stable_huge", 4.5)
        stick_shape("stick_stable_neg", "stable_neg", 4.5)
        stick_shape("stick_churn_slow", "churn", 4.5)
        stick_shape("stick_churn_fast", "churn", 60.0)
        look_shape("look_stable", "stable_huge")
        twin_shape("twin_neg_stable", "twin_neg_stable")

        browser.close()

    server.shutdown()
    result = {"checks": checks, "problems": problems}
    (args.out / "touch_ios_ids.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    print(f"\n{len(checks) - len(problems)}/{len(checks)} checks passed", flush=True)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
