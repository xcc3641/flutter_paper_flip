## 0.1.2

* `PaperBook.warmUp` compiles a book's shaders ahead of time, so its first
  frame does not stall.
* Pages one turn away keep their tickers running off screen, so their images
  load and their entrance animations end before a turn shows them.

## 0.1.1

* Without Flutter GPU (flag missing, Impeller off, widget tests) the book no
  longer throws: it shows the live pages flat and changes page without a turn
  animation. Gestures, the controller and the forward gate keep working.

## 0.1.0

First release.

* Soft paper page curl rendered in real 3D with flutter_scene: CPU-deformed
  sheets curling around a moving cylinder, PBR lighting, a shadow-casting
  key light, spine lift and a faint ripple.
* Two layouts: `PaperBookLayout.single` binds one page at the left spine
  (phones), `PaperBookLayout.spread` shows two facing pages (tablets).
* Hands-on turning: drag with velocity-aware release, tap to turn, hold to
  keep turning. `PaperBookController` drives it from code with `turn`,
  `animateTo` and `jumpTo`. `onPageChanged` reports the page and direction.
* Live pages: at rest the page in view is the real widget (it scrolls, takes
  taps, hosts overlays). 3D snapshots are used only while a sheet moves, and
  are retaken after the page repaints or on `controller.invalidate`.
* Gesture arbitration: the book claims horizontal drags only, so vertical
  scrolls and taps inside a page keep working. `pressToTurn` turns tap and
  hold turning off.
* Forward gate: `canTurnForward` / `onForwardBlocked`. A refused turn lifts at
  most 22% and springs back.
* Page area and look: `pageRect`, per-corner `PaperBookStyle.borderRadius`,
  `paperColor`, a transparent `background`, and render quality controls
  (`renderScale`, `antiAliasing`, shadow settings).
* `PaperBook.images` for pages you already have as `ui.Image`s.
