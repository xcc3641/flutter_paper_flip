## Unreleased

* `PaperBookController` takes `minPage` and `maxPage`: a spread that must
  stay open (no cover to close on) sets them, and drags, taps, holds,
  `turn`, `animateTo` and `jumpTo` all stop there.

## 0.1.3

* A page that repaints while a sheet is turning no longer brings the live
  pages back mid-turn (a flash with the lifted sheet still behind them).
* In `PaperBookLayout.single` a sheet turning back starts where it comes into
  view, so a drag, a tap or `animateTo` shows the previous page at once
  rather than after the part of the turn that is off the view.
* Pages up to two turns away keep their tickers running, so a page is loaded
  before a quick second turn shows it.
* `PaperBookController.lift` reports how far the turning sheet stands off the
  page, for fading a toolbar the sheet passes over.
* `PaperBookLiveOnly` keeps a part of a page (a scroll cue, say) out of the
  snapshot the page turns with.
* Pages in view are captured again during a turn as they change, so an
  animation keeps moving on the paper and an image that finishes loading
  under a turning sheet shows up at once.
* Page snapshots in the single layout skip the mipmap chain, and on iOS and
  macOS become textures without a copy: a book is ready sooner and a turn
  never waits for a snapshot.
* Turning holds 120 fps on an iPhone 13 Pro, quick back-and-forth flicks
  included (about 93 before): the shadow uses a cheaper filter that looks
  much the same on paper, sheets are drawn nearest first, and a live page
  lying flat hides the sheet under it and throws no shadow.
* `PaperBookStyle.shadowFilter` picks the shadow filter. It defaults to
  `DirectionalShadowFilter.bilinearPcf`; pass `rotatedPoisson` for the
  kernel earlier versions used.
* The scene no longer applies a tone curve, which rolled off the paper's
  whites: a sheet now keeps the colours of the live page it stands in for.
  Tune `PaperBookStyle.exposure` if a flat sheet looks brighter than its page.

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
