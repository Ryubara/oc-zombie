"""The web build on a phone: real touches in a phone-sized browser drive the stick, the look drag and the buttons.

Serves the exported game (`build/web`), opens it with `?probe&play` (the game, not the menu) in Chromium with mobile emulation (844 x 390 CSS px at a
pixel ratio of 2, touch events sent through the DevTools protocol, `Input.dispatchTouchEvent`) and reads what the
game's `WebProbe` writes to `window.gdprobe`:

- the layer shows at once on a touch screen and no console message is an error;
- a look drag turns the camera by the designed angle (the layer's `look_sensitivity` times the drag in canvas pixels)
  and moves nothing else;
- the stick moves the character along the camera's heading and turns nothing;
- a tap on the jump button jumps;
- the crouch button crouches, the aim button aims, and the fire button shoots for as long as it is
  held (the pistol is an automatic) with the shots stopped when the buttons are lifted;
- the use, melee and reload buttons press their actions while the fingers are down and let them go on the
  lift — their effects are invisible at the spawn (a reload at a full magazine, a blow at air, an interact
  with nothing near), so the smoke reads the actions the buttons press;
- with two fingers down at once (the stick and a look drag) each does only its own job, and lifting one leaves the
  other working.

The button set is the twin-stick-minimal one Noah approved on 2026-12-23 (seven buttons: jump, use, fire, aim,
crouch, melee, reload — the child order the probe's `button<N>` places follow); lean L/R, prone and swap are cut
from the touch layer.

The horde walks in while the checks run, so the run they read can end under them — the probe says so (`dead`), and
the smoke taps the game-over screen's Restart button (the places of every screen's buttons are the probe's own
fields, `btn_restart_x`/`_y`) and runs the section again on the restarted run, so every check reads a player who is
still alive. The checks and their order are the smoke's; the restart is recovery, not a new flow, and a clean run
never restarts.

The movement sections read a *fresh* run: Cinderfield's markers stand inside the compound, so the horde closes on
the player in seconds, and a player it has reached is body-blocked — a stick check on an old run would read a
stopped player and fail for a reason that is not the touch layer's. A movement section on a run older than the
grace therefore stands the player still until the horde ends it, takes the Restart, and reads the fresh run's
first seconds (the same recovery the death already gets, done before the horde arrives). For the same reason the
two-finger section's backwards drag is short: backwards from a fresh spawn is the start room's back wall a few
metres off, and a long drag spends that clearance before the reading after the lift.

    uv run --project <kit>/python gds quiet -- \\
        uv run --with playwright==1.64.1 python tools/web_smoke/touch_smoke.py build/web build/smoke

Screenshots and `result.json` go to the second argument. Exits 1 on any check that fails. Run it under `gds quiet`.

`--no-shots` leaves the pictures out (each costs seconds on CI's software renderer; a failure still leaves `failed.png`).
`--ratio 1` renders the page at one pixel per CSS pixel, a quarter of the pixels of the phone's 2: CI's software
renderer draws the game too slowly at 2 for the checks that measure a distance in a few seconds, and every check reads
the canvas's own scale, so it passes at either.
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
from collections.abc import Callable
from pathlib import Path

from playwright.sync_api import Page, sync_playwright

PAGE_W = 844
PAGE_H = 390
RATIO = 2
READY_TIMEOUT_S = 120.0
LOOK_SENSITIVITY_DEG_PER_PX = 0.1  # TouchControls.look_sensitivity, the scene's value.
LOOK_TOLERANCE = 0.2
STEPS = 12
PHYSICS_FPS = 60  # the project's physics ticks a second, which the probe's `ticks` counts
STEP_PERIOD_S = 0.03
JUMP_WAIT_S = 30.0  # wall seconds to see the jump counted after the press, however late the game gets the touch
JUMP_MIN_RISE_M = 0.3
JUMP_WATCH_TICKS = 90  # ticks after the jump to see it rise (the apex is about 30 ticks in)
RESTART_SHOW_S = 15.0  # wall seconds to see the game-over screen's Restart button after the death
RESTART_WAIT_S = 60.0  # wall seconds for the restarted run's probe to say the player is live again
RESTARTS_PER_SECTION = 3  # runs of one section: a fresh run gives the player the horde's whole walk back (~50 s of game), so one restart should suffice
SETTLING_BUDGET_S = 10.0  # wall seconds to see the touch layer's places stop moving before a finger lands on them
HOLD_ATTEMPTS = (
    2  # presses of one held-verb button: a touch that a stalled page never got to never reads, and the retry reads it
)
FRESH_GRACE_S = 8.0  # seconds into a run the horde is still walking in from the markers; a
# movement section on an older run reads a player the horde has reached (body-blocked or chewed)
DEATH_WAIT_S = 90.0  # wall seconds for an idle player in the hall to end under the horde


class QuietHandler(http.server.SimpleHTTPRequestHandler):
    """Serves the export without a log line a request."""

    def log_message(self, *_args: object) -> None:  # noqa: D102
        return


def serve(folder: Path) -> tuple[http.server.ThreadingHTTPServer, int]:
    handler = functools.partial(QuietHandler, directory=str(folder))
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server, server.server_address[1]


class Finger:
    """A touch point driven through the DevTools protocol."""

    def __init__(self, cdp, ident: int, x: float, y: float) -> None:
        self.cdp = cdp
        self.ident = ident
        self.x = x
        self.y = y

    def point(self) -> dict:
        return {"x": self.x, "y": self.y, "id": self.ident}


class Hand:
    """Every finger down at once: a touch event carries all of them."""

    def __init__(self, page: Page) -> None:
        self.cdp = page.context.new_cdp_session(page)
        self.fingers: dict[int, Finger] = {}

    def _send(self, kind: str) -> None:
        points = [finger.point() for finger in self.fingers.values()]
        self.cdp.send("Input.dispatchTouchEvent", {"type": kind, "touchPoints": points})

    def down(self, ident: int, x: float, y: float) -> None:
        self.fingers[ident] = Finger(self.cdp, ident, x, y)
        self._send("touchStart")

    def move(self, ident: int, x: float, y: float) -> None:
        self.fingers[ident].x = x
        self.fingers[ident].y = y
        self._send("touchMove")

    def drag(self, moves: dict[int, tuple[float, float]], steps: int = STEPS) -> None:
        """Moves several fingers together, in `steps` equal steps."""
        starts = {i: (self.fingers[i].x, self.fingers[i].y) for i in moves}
        for step in range(1, steps + 1):
            share = step / steps
            for ident, (x, y) in moves.items():
                self.fingers[ident].x = starts[ident][0] + (x - starts[ident][0]) * share
                self.fingers[ident].y = starts[ident][1] + (y - starts[ident][1]) * share
            self._send("touchMove")
            time.sleep(STEP_PERIOD_S)

    def up(self, ident: int) -> None:
        """Lifts one finger: `touchEnd` carries the finger that lifts, the others stay down."""
        finger = self.fingers.pop(ident)
        self.cdp.send("Input.dispatchTouchEvent", {"type": "touchEnd", "touchPoints": [finger.point()]})


def probe(page: Page) -> dict:
    return page.evaluate("Object.assign({}, window.gdprobe || {})")


def wait_for(page: Page, test, seconds: float) -> dict:
    """Polls the probe until `test(state)` holds or the time is up; returns the last state. A dead
    player ends the wait at once: the game-over screen pauses the tree, so it answers nothing more,
    and the section runs again on a restarted run instead of reading the frozen state."""
    end = time.time() + seconds
    state = probe(page)
    while time.time() < end:
        state = probe(page)
        if test(state) or state.get("dead"):
            break
        time.sleep(0.1)
    return state


def wait_for_ticks(page: Page, test, game_s: float) -> dict:
    """Waits in the game's own time until `test(state)` holds or the game budget is up; returns the
    last state. A fixed window can come up short on a page that draws a few frames a second (the
    reading happens per frame, and a window counted in wall seconds expires between frames), so the
    windows that only need a state to arrive grow in game time until it does."""
    end = time.time() + game_s * 20 + 5
    state = probe(page)
    while time.time() < end:
        state = probe(page)
        if test(state) or state.get("dead"):
            break
        sim_wait(page, 0.2)
    return state


def sim_wait(page: Page, seconds: float) -> None:
    """Waits `seconds` of the game's own time (60 physics ticks a second), however slowly the page draws.

    A check that measures a distance or a turn in a duration reads the game's clock (`ticks` in the probe), not the
    wall's: a software renderer draws a few frames a second and the character walks a share of the distance in the
    same wall seconds. Falls back to the wall clock for a probe without `ticks`, and gives up after 20 times as long.
    A dead player ends the wait at once: the paused tree stops ticking."""
    start = probe(page).get("ticks")
    if start is None:
        time.sleep(seconds)
        return
    end = time.time() + seconds * 20 + 5
    while time.time() < end:
        state = probe(page)
        if state.get("dead") or state.get("ticks", start) - start >= seconds * PHYSICS_FPS:
            return
        time.sleep(0.02)


def angle_between(a: float, b: float) -> float:
    return (b - a + 180.0) % 360.0 - 180.0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("build", type=Path, help="the web export's folder (build/web)")
    parser.add_argument("out", type=Path, help="where the screenshots and result.json go")
    parser.add_argument(
        "--no-shots", dest="shots", action="store_false", help="take no pictures but one after a failure"
    )
    parser.add_argument(
        "--ratio", type=float, default=RATIO, help="the page's device pixel ratio (default %(default)s)"
    )
    parser.add_argument(
        "--throttle",
        type=float,
        default=1.0,
        help="slow the page's CPU by this factor through the DevTools protocol (default %(default)s)",
    )
    parser.add_argument(
        "--stall-jump",
        type=float,
        default=0.0,
        help="busy the page for this many seconds as the jump finger lands (a self-test of the jump check)",
    )
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    server, port = serve(args.build)
    checks: dict[str, dict] = {}
    problems: list[str] = []
    console_errors: list[str] = []

    started = time.time()

    # The ticks of the live run's latest probe: a run's age is read against them. None before
    # the first live probe, and refreshed whenever a run is confirmed live (a restart).
    run_started: int | None = None

    def note_run() -> None:
        nonlocal run_started
        run_started = probe(page).get("ticks")

    def run_age_s() -> float:
        if run_started is None:
            return 0.0
        return (probe(page).get("ticks", 0) - run_started) / PHYSICS_FPS

    def shot(name: str) -> None:
        """A picture of the page; `--no-shots` keeps only the one a failure leaves, since each costs seconds on CI."""
        if args.shots:
            page.screenshot(path=str(args.out / f"{name}.png"))

    def check(name: str, ok: bool, detail: str) -> None:
        checks[name] = {"ok": bool(ok), "detail": detail, "at_s": round(time.time() - started, 1)}
        if not ok:
            problems.append(f"{name}: {detail}")

    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(
            args=["--use-gl=angle", "--use-angle=swiftshader", "--enable-unsafe-swiftshader"]
        )
        context = browser.new_context(
            viewport={"width": PAGE_W, "height": PAGE_H},
            device_scale_factor=args.ratio,
            is_mobile=True,
            has_touch=True,
        )
        page = context.new_page()
        if args.throttle > 1.0:
            page.context.new_cdp_session(page).send("Emulation.setCPUThrottlingRate", {"rate": args.throttle})
        page.on("console", lambda m: console_errors.append(m.text) if m.type == "error" else None)
        page.on("pageerror", lambda e: console_errors.append(str(e)))
        page.goto(f"http://127.0.0.1:{port}/index.html?probe&play", wait_until="load")
        state = wait_for(page, lambda s: s.get("ready") is True and s.get("touch_shown") is not None, READY_TIMEOUT_S)
        if not state.get("ready"):
            print("the game never reported ready", file=sys.stderr)
            return 1
        scale = 0.0  # the canvas-over-CSS factor; refresh() reads it fresh with the places

        def refresh() -> dict:
            """Reads the touch layer's places and the canvas scale fresh, once they have stopped
            moving: a slow page can still be laying the layer out when ready fires, and a finger
            pressed on ready-time places lands off its button. Two probe reads that agree on every
            button place (and in which ticks advanced) are the settled layout; the budget is the
            ceiling, not the wait."""
            nonlocal state, scale
            end = time.time() + SETTLING_BUDGET_S
            state = probe(page)
            while time.time() < end:
                settled = state
                time.sleep(0.2)
                state = probe(page)
                places = [k for k in state if k.endswith(("_x", "_y")) and ("button" in k or k.startswith("home"))]
                if state.get("ticks", 0) > settled.get("ticks", 0) and all(
                    state.get(k) == settled.get(k) for k in places
                ):
                    break
            scale = state["canvas_h"] / PAGE_H
            return state

        refresh()
        note_run()
        css = lambda key: state[key] / scale  # noqa: E731 - a canvas pixel in CSS pixels
        check("shown at once on a touch screen", state["touch_shown"] is True, f"touch_shown={state['touch_shown']}")
        shot("phone_idle")
        hand = Hand(page)

        def look_drag() -> None:
            # 1. A look drag turns the camera by the designed angle and moves nothing else.
            refresh()
            before = probe(page)
            hand.down(1, 600, 200)
            hand.drag({1: (600 + 120, 200)})
            sim_wait(page, 0.8)
            hand.up(1)
            sim_wait(page, 0.8)
            after = probe(page)
            want = -120.0 * scale * LOOK_SENSITIVITY_DEG_PER_PX
            got = angle_between(before["yaw"], after["yaw"])
            moved = math.dist((before["x"], before["z"]), (after["x"], after["z"]))
            check(
                "a look drag turns by the designed angle",
                abs(got - want) <= abs(want) * LOOK_TOLERANCE,
                f"turned {got:.1f} deg, designed {want:.1f}",
            )
            check("a look drag moves nothing", moved < 0.05, f"moved {moved:.3f} m")

        def stick() -> None:
            # 2. The stick moves the character along the camera and turns nothing.
            refresh()
            sx, sy = css("home_x"), css("home_y")
            before = probe(page)
            hand.down(2, sx, sy)
            hand.drag({2: (sx, sy - 40)}, steps=6)
            sim_wait(page, 0.6)
            mid = probe(page)
            shot("phone_stick_down")
            hand.up(2)
            # The walk is waited for in game time until the reading's distance is seen, not in a
            # fixed window: a page that draws a few frames a second covers a share of the ground in
            # the same wall seconds, and the window must not be the thing that ends the walk.
            wait_for_ticks(page, lambda s: math.dist((before["x"], before["z"]), (s["x"], s["z"])) >= 1.5, 3.0)
            sim_wait(page, 0.8)
            after = probe(page)
            travelled = math.dist((before["x"], before["z"]), (after["x"], after["z"]))
            forward = (-math.sin(math.radians(before["yaw"])), -math.cos(math.radians(before["yaw"])))
            along = (after["x"] - before["x"]) * forward[0] + (after["z"] - before["z"]) * forward[1]
            heading_ok = along > travelled * 0.8
            check(
                "the stick moves the character",
                travelled > 1.5,
                f"travelled {travelled:.2f} m, speed {mid['speed']:.1f} m/s",
            )
            check(
                "the stick moves it along the camera's heading",
                heading_ok,
                f"{along:.2f} m of {travelled:.2f} m along it",
            )
            check(
                "the stick turns nothing",
                abs(angle_between(before["yaw"], after["yaw"])) < 0.5,
                f"yaw {before['yaw']:.1f} to {after['yaw']:.1f}",
            )
            check("the stick stops when the thumb lifts", after["speed"] < 0.3, f"speed {after['speed']:.2f} m/s")

        def jump() -> None:
            # 3. A tap on the jump button jumps.
            refresh()
            before = probe(page)
            if args.stall_jump > 0:
                # A self-test of the wait: the page's main thread is busy as the finger lands, so the game sees the press late.
                page.evaluate(
                    f"setTimeout(() => {{ const end = performance.now() + {args.stall_jump * 1000}; while (performance.now() < end); }}, 0)"
                )
            hand.down(3, css("button0_x"), css("button0_y"))
            jumped_state = wait_for(page, lambda s: s["jumps"] > before["jumps"], JUMP_WAIT_S)
            peak = jumped_state["y"]
            jumped_tick = jumped_state["ticks"]
            # The rise is read in the ticks after the game says it jumped, not in a window counted from the press.
            # A dead player ends the watch: the paused tree's ticks stand still.
            while peak - before["y"] <= JUMP_MIN_RISE_M:
                now = probe(page)
                if now.get("dead") or now["ticks"] - jumped_tick >= JUMP_WATCH_TICKS:
                    break
                peak = max(peak, now["y"])
                time.sleep(0.02)
            hand.up(3)
            sim_wait(page, 1.0)
            after = probe(page)
            check(
                "the jump button jumps",
                after["jumps"] == before["jumps"] + 1 and peak - before["y"] > JUMP_MIN_RISE_M,
                f"jumps {before['jumps']} to {after['jumps']}, rose {peak - before['y']:.2f} m",
            )

        def two_fingers() -> None:
            # 4. Two fingers at once: the stick and a look drag, each only its own job.
            refresh()
            sx, sy = css("home_x"), css("home_y")
            before = probe(page)
            hand.down(4, sx, sy)
            hand.down(5, 600, 200)
            # Backwards, the way the character came from — and only a short way: the drag walks
            # the character a few metres, and the run this section reads is a fresh one at the
            # spawn, where backwards is the start room's back wall about six metres off. A long
            # drag spends that clearance and the reading after the lift walks into the wall.
            hand.drag({4: (sx, sy + 30), 5: (600 + 90, 200)}, steps=10)
            sim_wait(page, 0.4)
            shot("phone_two_fingers")
            both = probe(page)
            hand.up(5)
            sim_wait(page, 0.3)
            mid_state = probe(page)
            # The walk after the lift is waited for in game time until the reading's distance is
            # seen: a slow page gets the ground the check asks for instead of a fixed window's share.
            after_lift = wait_for_ticks(
                page,
                lambda s: math.dist((mid_state["x"], mid_state["z"]), (s["x"], s["z"])) >= 0.8,
                2.0,
            )
            hand.up(4)
            sim_wait(page, 0.6)
            turned = angle_between(before["yaw"], both["yaw"])
            want = -90.0 * scale * LOOK_SENSITIVITY_DEG_PER_PX
            check(
                "two fingers: the look finger still turns by the designed angle",
                abs(turned - want) <= abs(want) * LOOK_TOLERANCE,
                f"turned {turned:.1f} deg, designed {want:.1f}",
            )
            check(
                "two fingers: the stick finger still moves the character",
                math.dist((before["x"], before["z"]), (both["x"], both["z"])) > 0.5,
                f"moved {math.dist((before['x'], before['z']), (both['x'], both['z'])):.2f} m",
            )
            check(
                "two fingers: lifting the look finger keeps the character moving and the view still",
                math.dist((mid_state["x"], mid_state["z"]), (after_lift["x"], after_lift["z"])) > 0.8
                and abs(angle_between(mid_state["yaw"], after_lift["yaw"])) < 1.0,
                f"moved {math.dist((mid_state['x'], mid_state['z']), (after_lift['x'], after_lift['z'])):.2f} m, turned {angle_between(mid_state['yaw'], after_lift['yaw']):.2f} deg",
            )

        def buttons() -> None:
            # 5. The crouch, aim and fire buttons: a finger on each does its own job.
            refresh()
            hand.down(6, css("button4_x"), css("button4_y"))
            state = wait_for_ticks(page, lambda s: s.get("crouching") is True, 0.6)
            shot("phone_crouch")
            check("the crouch button crouches", state.get("crouching") is True, f"crouching={state.get('crouching')}")
            hand.up(6)
            state = wait_for_ticks(page, lambda s: s.get("crouching") is False, 0.6)
            check(
                "lifting the crouch button stands up",
                state.get("crouching") is False,
                f"crouching={state.get('crouching')}",
            )
            hand.down(7, css("button3_x"), css("button3_y"))
            state = wait_for_ticks(page, lambda s: s.get("aiming") is True, 0.6)
            check("the aim button aims", state.get("aiming") is True, f"aiming={state.get('aiming')}")
            sim_wait(page, 1.0)
            shot("phone_aim")
            # The pistol is an automatic (Noah's directive, 2026-12-23): holding the fire button
            # fires its rate for as long as it is held — the picture and the wait are seconds of
            # game time, so the climb is read as "the shots went up", not as one shot per press
            # (the rate itself is pinned by the gameplay suites). The aim's own trigger feeds the
            # same gate, so the climb stays the weapon's rate however the horde walks.
            before = probe(page)
            hand.down(8, css("button2_x"), css("button2_y"))
            shot("phone_fire")
            sim_wait(page, 0.5)
            held = probe(page)
            hand.up(8)
            hand.up(7)
            # Both buttons up: the hold and the aim's trigger are both let go. A short settle so
            # the releases reach the game before the reading, then a wait that must add nothing.
            sim_wait(page, 0.2)
            released = probe(page)
            check(
                "the fire button shoots",
                released.get("shots", 0) > before.get("shots", 0),
                f"shots {before.get('shots')} to {released.get('shots')}",
            )
            check(
                "the fire button holds while the finger is down and lets go on the lift",
                held.get("fire_held") is True and released.get("fire_held") is False,
                f"held fire_held={held.get('fire_held')}, released fire_held={released.get('fire_held')}",
            )
            sim_wait(page, 0.5)
            after = probe(page)
            check(
                "lifting the buttons stops the shots",
                after.get("shots", 0) == released.get("shots", 0),
                f"shots {released.get('shots')} to {after.get('shots')}",
            )
            state = wait_for_ticks(page, lambda s: s.get("aiming") is False, 0.8)
            check(
                "lifting the aim button lowers the arm", state.get("aiming") is False, f"aiming={state.get('aiming')}"
            )

        def other_buttons() -> None:
            # 6. The use, melee and reload buttons: a finger on each presses its action while it
            # is down and lets it go on the lift. The effects are invisible at the spawn (a
            # reload at a full magazine, a blow at air, an interact with nothing near), so the
            # smoke reads the actions the buttons press — the same reading the fire check's hold
            # gets, and the gameplay effects stay pinned by the GdUnit suites.
            refresh()
            for finger, button, held_field, name in [
                (10, "button1", "use_held", "use"),
                (11, "button5", "melee_held", "melee"),
                (12, "button6", "reload_held", "reload"),
            ]:
                held: dict = {}
                released: dict = {}
                notes: list[str] = []
                # A bounded retry, and a diagnostic with it: a touch the page never got to (a
                # stalled main thread, a place still moving under the finger) reads as no hold at
                # all, and the second press is the one that reads — CI's 2026-12-24 run lost the
                # melee hold this way, on a page that drew a few frames a second.
                for attempt in range(1, HOLD_ATTEMPTS + 1):
                    fx, fy = css(button + "_x"), css(button + "_y")
                    hand.down(finger, fx, fy)
                    # The hold is read in the game's own time, the fire check's way: a software
                    # renderer at the phone's 2:1 ratio draws a few frames a second and the probe
                    # answers per frame, so a wall-clock cap can expire between two frames.
                    sim_wait(page, 0.5)
                    held = probe(page)
                    if held.get(held_field) is True:
                        hand.up(finger)
                        sim_wait(page, 0.2)
                        released = probe(page)
                        if released.get(held_field) is False:
                            break
                    hand.up(finger)
                    sim_wait(page, 0.2)
                    notes.append(
                        f"attempt {attempt}: finger ({fx:.0f}, {fy:.0f}) css against the probe's "
                        f"centre ({held.get(button + '_x')}, {held.get(button + '_y')}) canvas, "
                        f"scale {scale:.2f}, ticks {held.get('ticks')}"
                    )
                check(
                    f"the {name} button presses its action",
                    held.get(held_field) is True and released.get(held_field) is False,
                    f"held {held_field}={held.get(held_field)}, released {released.get(held_field)}"
                    + ("; " + "; ".join(notes) if notes else ""),
                )

        def revive() -> bool:
            """The horde got the player: the game-over screen holds the run. Taps the screen's
            Restart button — the probe says where it is (`btn_restart_x`/`_y`, the places it writes
            for the buttons of every screen), the way every other button is found — and waits for
            the restarted run's probe to say the player is live again, so the checks that follow
            read a run still going. True when a live run is back."""
            nonlocal state, scale
            # The screen arrives a moment after the death (the fade, the stack, the probe's tick),
            # so this wait does not end at the death it is reviving from.
            end = time.time() + RESTART_SHOW_S
            found = probe(page)
            while time.time() < end and found.get("btn_restart_x") is None:
                time.sleep(0.1)
                found = probe(page)
            if found.get("btn_restart_x") is None:
                check("the restarted run comes back", False, "the game-over screen never showed its Restart button")
                return False
            # The screen's button is not in the run's own snapshot (it was not up then), so the
            # tap reads the place from the probe read just now: a canvas pixel over the scale.
            hand.down(9, found["btn_restart_x"] / scale, found["btn_restart_y"] / scale)
            time.sleep(0.1)
            hand.up(9)
            end = time.time() + RESTART_WAIT_S
            live = probe(page)
            while time.time() < end:
                live = probe(page)
                if not live.get("dead") and live.get("ready") and live.get("touch_shown") is True:
                    break
                time.sleep(0.1)
            if live.get("dead") or not live.get("ready") or live.get("touch_shown") is not True:
                check(
                    "the restarted run comes back",
                    False,
                    f"dead={live.get('dead')} ready={live.get('ready')} touch_shown={live.get('touch_shown')}",
                )
                return False
            # The restarted run's own places, read back so the checks that follow tap where this run puts them.
            state = probe(page)
            scale = state["canvas_h"] / PAGE_H
            note_run()
            return True

        def ensure_fresh(body: Callable[[], None]) -> None:
            """Runs `body` on a run the horde has not reached yet. The movement checks read a
            player who can walk, and Cinderfield's markers stand inside the compound: the horde
            closes in seconds and a player it has reached is body-blocked (or chewed), so a
            movement section on an old run reads a stopped player. On an old run this stands the
            player still until the horde ends it, takes the game-over screen's Restart, and runs
            `body` on the fresh run's first seconds — the run the section would read anyway when
            it dies under it; the difference is that the fresh run's readings are the ones kept.
            A player the horde does not end in `DEATH_WAIT_S` runs the body as before."""
            if run_age_s() > FRESH_GRACE_S:
                wait_for(page, lambda s: s.get("dead"), DEATH_WAIT_S)
                if probe(page).get("dead"):
                    revive()
            body()

        def section(names: tuple[str, ...], body: Callable[[], None]) -> None:
            """One section of checks, on a run that is still going. The horde can get the player
            mid-section: the tree pauses, the readings are the dead run's. A section that ends on a
            dead run is cleared, the run is restarted through the game-over screen and the section
            runs again — the checks and their order are the smoke's; only the run under them
            changes. A section that passes on a live run is never run again."""
            for _attempt in range(RESTARTS_PER_SECTION):
                for name in names:
                    checks.pop(name, None)
                problems[:] = [p for p in problems if not any(p.startswith(n + ": ") for n in names)]
                if probe(page).get("dead"):
                    if not revive():
                        return
                body()
                if not probe(page).get("dead"):
                    return

        section(("a look drag turns by the designed angle", "a look drag moves nothing"), look_drag)
        section(
            (
                "the stick moves the character",
                "the stick moves it along the camera's heading",
                "the stick turns nothing",
                "the stick stops when the thumb lifts",
            ),
            lambda: ensure_fresh(stick),
        )
        section(("the jump button jumps",), jump)
        section(
            (
                "two fingers: the look finger still turns by the designed angle",
                "two fingers: the stick finger still moves the character",
                "two fingers: lifting the look finger keeps the character moving and the view still",
            ),
            lambda: ensure_fresh(two_fingers),
        )
        # The three held verbs first, while the horde is still far and the phone's 2:1 page draws
        # fast: their hold reads a probe tick per frame, and the late run (horde close, software
        # renderer at its slowest) once let a frame outlast the hold window.
        section(
            (
                "the use button presses its action",
                "the melee button presses its action",
                "the reload button presses its action",
            ),
            other_buttons,
        )
        section(
            (
                "the crouch button crouches",
                "lifting the crouch button stands up",
                "the aim button aims",
                "the fire button shoots",
                "the fire button holds while the finger is down and lets go on the lift",
                "lifting the buttons stops the shots",
                "lifting the aim button lowers the arm",
            ),
            buttons,
        )

        check("no console error or page error", not console_errors, "; ".join(console_errors[:5]) or "none")
        if problems and not args.shots:
            page.screenshot(path=str(args.out / "failed.png"))
        browser.close()
    server.shutdown()
    result = {"checks": checks, "problems": problems, "scale": scale}
    (args.out / "result.json").write_text(json.dumps(result, indent=2), encoding="utf-8")
    for name, entry in checks.items():
        print(("ok   " if entry["ok"] else "FAIL ") + name + " (" + entry["detail"] + f") at {entry['at_s']:.0f} s")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
