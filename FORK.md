# Why this fork exists

The crate is published to crates.io as `ignit-winit`; the library name stays
`winit` so consumers can use `winit = { package = "ignit-winit", version = "..." }`.

**Ignit-Winit** is a fork of [iced-rs/winit](https://github.com/iced-rs/winit)
(itself upstream `rust-windowing/winit`'s counterpart for iced), forked from rev
`05b8ff17` ("Define `handleUrl` method outside `NSApplicationDelegate`",
2025-09-15) — the exact revision Ignit's root `Cargo.toml` pinned from
`github.com/iced-rs/winit.git` before this fork existed. Commit `7b3d60be` in
[Ignit](https://forgejo.sakul-flee.de/SakulFlee/Ignit) repointed the
dependency here (HTTPS because cargo's libssh cannot authenticate unattended;
the repo is public, so anonymous HTTPS works in dev and CI alike).

Ignit needs mouse, joystick, and gamepad events on Android and iOS. Upstream
neither routes them (Android funnels every `MotionEvent` into touch events —
`// TODO mouse events` is still present in `src/platform_impl/android/mod.rs`
on upstream's active `v0.30.x` branch as of 2026-10-23 — and iOS turns every
touch, including the indirect-pointer events mice and trackpads deliver, into
`WindowEvent::Touch`) nor reports `KeyEvent::text` on Android. Those raw
events cannot be reconstructed engine-side, so the gaps are closed here.

This file exists so we don't forget *why* the fork happened and what to check
before going back.

## The complete delta

The entire fork is `git log base-05b8ff1..main` — four commits, and it should
stay that small.

### `af2218c9` — Android: route mouse, joystick, and gamepad input events

Upstream funneled every `MotionEvent` into touch events (`// TODO mouse
events`), leaked gamepad keys into the keyboard queue as `Key::Unidentified`,
and never filled `KeyEvent::text`. The fork:

- routes motion events by device kind: mouse pointers →
  `CursorMoved`/`CursorEntered`/`CursorLeft`/`MouseInput`/`MouseWheel`,
  joystick reports → `DeviceEvent::Motion` with SDL-style axis codes (sticks
  and triggers, Y axes negated so +Y is up); touch/stylus pointers keep the
  legacy touch path;
- flows relative `DeviceEvent::MouseMotion` only while the primary button is
  held — drag-to-look works, hover stays free for the UI;
- reports `KEYCODE_BUTTON_*` and `DPAD_*` as `DeviceEvent::Button` with
  SDL-style codes instead of `Key::Unidentified`;
- fills `KeyEvent::text` from the `KeyCharacterMap` lookup already performed
  for `logical_key` (dead-key combining included);
- gives `listen_device_events` a real `DeviceEvents` cell (default
  `WhenFocused`, like the desktop backends) and gates delivery on it plus
  focus.

### `13ed4eaa` — iOS: route pointer touches as mouse events

Upstream funnelled every touch into `WindowEvent::Touch`, so a connected
pointer could only ever act as a finger. The fork partitions
indirect-pointer touches out of the touch path and reports them through the
mouse vocabulary:

- `CursorMoved` on press, so a tap without a preceding move still carries its
  click position for UI hit-testing;
- `MouseInput` press/release for the primary button, with a release
  synthesised when UIKit cancels the gesture;
- relative `DeviceEvent::MouseMotion` only while the button is held —
  drag-to-look works, hover stays free for the UI.

Direct touches and Apple Pencil keep the legacy touch path.
**Known scope cut:** hover position and scroll-wheel deltas are not delivered
to plain UIKit views, so `CursorEntered`/`CursorLeft` and `MouseWheel`
deliberately remain absent (future work if UIKit gains the API).

### `8badc682` — CI

`.forgejo/workflows/check.yml` (host + Android + iOS `cargo check`) shadows
upstream's `.github/workflows` on Forgejo.

### Backport — Wayland pointer-constraint crash fix

`rust-windowing/winit` fixed a fatal Wayland crash in 0.30.10
([#4073](https://github.com/rust-windowing/winit/issues/4073), commit
`6c214e7`): `set_cursor_grab` marked a grab as applied even when no pointer was
over the surface, so a later re-apply could send `confine_pointer` while the
previous constraint was still active. The compositor then raises
`already_constrained` (error 1) and drops the client connection. The
`iced-rs/winit` `v0.30.x` branch Ignit is based on never picked this up, so
the fix is backported here (`set_cursor_grab_inner` in
`src/platform_impl/linux/wayland/window/state.rs`). Remove it only once the
base revision contains the equivalent logic.

## Rules for changes in this fork

- **Dumb routing only.** This fork reports platform events; it must never grow
  engine/game semantics (input mappings, camera logic, UI behavior). All
  translation into actions lives in Ignit (`Crates/orbital_input`,
  `Crates/orbital_app`).
- Keep the delta rebases-clean: every fork commit should be a routing fix or
  feature that could plausibly be contributed upstream.

## Branches

- `main` — the living fork. Ignit tracks it via `branch = "main"` in its
  `Cargo.toml` and pins the resolved revision in `Cargo.lock`.
- `base-05b8ff1` — pristine anchor at upstream rev `05b8ff17`. Diff every fork
  change against it: `git diff base-05b8ff1..main`.
- (`orbital-input` was deleted remotely after `main` took over.)

## How to un-fork

Re-checked against upstream `v0.30.x` on 2026-10-23 (our base is that
branch's tip minus one CI-only commit, `2e288202 "Disable outdated CI
stuff"`; the branch has not moved since 2025-09-15):

- [ ] Android: upstream routes mouse events (TODO still open)
- [ ] Android: joystick/gamepad device events + button codes surfaced
- [ ] Android: `KeyEvent::text` filled
- [ ] iOS: indirect-pointer touches produce mouse events (or an equivalent
      upstream API exists); decide hover/wheel scope
- [ ] Wayland pointer-constraints crash fix (`rust-windowing` 0.30.10) present
      in the base revision
- [ ] Refresh the check:
      `git fetch https://github.com/iced-rs/winit.git v0.30.x && git log base-05b8ff1..FETCH_HEAD`

When the boxes tick: rebase the fork's commits onto the upstream tip (they
should shrink to nothing or trivial conflicts), repoint Ignit's `winit` git
dependency back to `github.com/iced-rs/winit.git`, delete this fork. The
alternative path is contributing the two commits as PRs upstream and un-forking
once merged.

*Last reviewed: 2026-10-23.*
