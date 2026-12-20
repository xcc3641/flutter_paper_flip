## Unreleased

* Live pages: at rest the page in view is the real widget (scrolls, taps,
  overlays); 3D snapshots are used only while a sheet moves, and are
  retaken after the page repaints or on `controller.invalidate`.
* Forward gate: `canTurnForward` / `onForwardBlocked`. A refused turn lifts
  at most 22% and springs back.
* Gesture arena: the book claims horizontal drags only, so vertical scrolls
  and taps inside a page keep working. `pressToTurn` turns tap and hold off.
* `pageRect`, per-corner `PaperBookStyle.borderRadius`, `paperColor` and a
  transparent `background`.
* `controller.animateTo`, and `onPageChanged` now reports the direction.
* Breaking: `pageSize` is gone (pages are laid out at the `pageRect` size).

## 0.1.0

* First replica of the soft desktop page curl: CPU-deformed sheets in
  flutter_scene, drag / tap / hold-to-repeat turns, velocity-aware release,
  PBR lighting and a shadow-casting key light.
* `PaperBookLayout.single`: one page bound at the left spine for phones,
  next to the two-page `spread` for tablets.
* Lower GPU memory and frame cost: render target at texture density,
  shared blank backs in single layout, 1024² shadow map, buried sheets
  skipped, precomputed curl terms. `PaperBookStyle.renderScale` and
  `antiAliasing`.
