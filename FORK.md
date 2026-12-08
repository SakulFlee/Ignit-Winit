# Why this fork exists

The crate is published to crates.io as `ignit-winit`; the library name stays
`winit` so consumers can use `winit = { package = "ignit-winit", version = "..." }`.

**Ignit-Winit** is a fork of [rust-windowing/winit](https://github.com/rust-windowing/winit),
based on the `v0.30.13` tag (2026-03-02). It started as a fork of
[iced-rs/winit](https://github.com/iced-rs/winit) at rev `05b8ff17`
("Define `handleUrl` method outside `NSApplicationDelegate`", 2025-09-15) —
the revision Ignit's root `Cargo.toml` pinned from `github.com/iced-rs/winit.git`
before this fork existed. The fork was rebased onto `rust-windowing/winit`
`v0.30.13` for Ignit issue #1567; the iced-only macOS `handleUrl` delta was
dropped because Ignit never consumed it, and the `iced-rs/winit` `v0.30.x`
branch has not moved since 2025-09-15.

Ignit needs mouse, joystick, and gamepad events on Android and iOS. Upstream
neither routes them (Android funnels every `MotionEvent` into touch events —
`// TODO mouse events` is still present in `src/platform_impl/android/mod.rs`
on upstream's active `v0.30.x` branch and on `master` as of 2026-12-08 — and
iOS turns every touch, including the indirect-pointer events mice and trackpads
deliver, into `WindowEvent::Touch`). Those raw events cannot be reconstructed
engine-side, so the gaps are closed here.

This file exists so we don't forget *why* the fork happened and what to check
before going back.

## The complete delta

The full delta against upstream is `git diff base-0.30.13..main`. `main`
receives merge requests as merge commits, so the applied fork commits are the
ones in `git log --oneline base-0.30.13..pr-1567` rather than everything that
`git log base-0.30.13..main` walks. Keep it small.

### Android: route mouse, joystick, and gamepad input events

Upstream funnels every `MotionEvent` into touch events (`// TODO mouse
events`), leaks gamepad keys into the keyboard queue as `Key::Unidentified`,
and has no `DeviceEvents` policy on Android. The fork:

- routes motion events by device kind: mouse pointers →
  `CursorMoved`/`CursorEntered`/`CursorLeft`/`MouseInput`/`MouseWheel`,
  joystick reports → `DeviceEvent::Motion` with SDL-style axis codes (sticks
  and triggers, Y axes negated so +Y is up); touch/stylus pointers keep the
  legacy touch path;
- flows relative `DeviceEvent::MouseMotion` only while the primary button is
  held — drag-to-look works, hover stays free for the UI;
- reports `KEYCODE_BUTTON_*` and `DPAD_*` as `DeviceEvent::Button` with
  SDL-style codes instead of `Key::Unidentified`;
- gives `listen_device_events` a real `DeviceEvents` cell (default
  `WhenFocused`, like the desktop backends) and gates delivery on it plus
  focus.

`KeyEvent::text` is no longer part of this patch: upstream 0.30.13 fills it via
`Key::to_text()`.

### iOS: route pointer touches as mouse events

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

### CI and dependency automation

`.gitlab-ci.yml` runs host, Android, and iOS `cargo check` on GitLab, verifies
the crate package on merge requests and tags, and publishes releases to
crates.io from `v*` tags. `renovate.json` keeps the fork's dependency updates
separate from upstream.

### Packaging

`ignit-winit` keeps the `winit` library name, drops the `dpi` path dependency,
and publishes the version as `<upstream>-ignit.<n>`.

## Rules for changes in this fork

- **Dumb routing only.** This fork reports platform events; it must never grow
  engine/game semantics (input mappings, camera logic, UI behavior). All
  translation into actions lives in Ignit (`Crates/input`, `Crates/app`).
- Keep the delta rebases-clean: every fork commit should be a routing fix or
  feature that could plausibly be contributed upstream.

## Branches

- `main` — the living fork, published to crates.io from the merge commit.
- `base-0.30.13` — pristine anchor at upstream tag `v0.30.13`. Diff every fork
  change against it: `git diff base-0.30.13..main`.

## Releasing

Publishing is automated by `.ci/publish-crate.sh`:

1. Set `version` in `Cargo.toml` to `<upstream>-ignit.<n>` and commit it.
2. Tag the commit `v<version>` (for example `v0.30.13-ignit.1`) and push the
   tag.
3. The tag pipeline dry-runs the package, then publishes with the protected
   `CARGO_REGISTRY_TOKEN` variable. Re-running a failed pipeline is safe:
   versions already on crates.io are skipped.

The pipeline refuses to publish unless the tag is exactly `v<Cargo.toml
version>` and the checkout is at that tag.

Project setup, done once in **Settings → CI/CD → Variables** and **Settings →
Repository → Protected tags**:

- add `CARGO_REGISTRY_TOKEN` as a **protected** and **masked** variable with
  the crates.io token that owns `ignit-winit`;
- protect the `v*` tag pattern so tag pipelines can read the variable.

`cargo publish --dry-run` locally performs the same packaging check without
touching crates.io.

## How to un-fork

Re-checked against upstream `v0.30.x` at `v0.30.13` on 2026-12-08:

- [ ] Android: upstream routes mouse events (TODO still open)
- [ ] Android: joystick/gamepad device events + button codes surfaced
- [x] Android: `KeyEvent::text` filled (upstream 0.30.13)
- [ ] iOS: indirect-pointer touches produce mouse events (or an equivalent
      upstream API exists); decide hover/wheel scope
- [x] Wayland pointer-constraints crash fix (upstream 0.30.10) present in the
      base revision
- [ ] Refresh the check:
      `git fetch https://github.com/rust-windowing/winit.git v0.30.x && git log base-0.30.13..FETCH_HEAD`

When the boxes tick: rebase the fork's commits onto the upstream tip (they
should shrink to nothing or trivial conflicts), repoint Ignit's `winit`
dependency back to upstream, and delete this fork. The alternative path is
contributing the two routing commits as PRs upstream and un-forking once
merged.

*Last reviewed: 2026-12-08.*
