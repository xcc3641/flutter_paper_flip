<h1 align="center">flutter_paper_flip</h1>

<p align="center">
Soft, curling paper page turns rendered in real 3D with
<a href="https://pub.dev/packages/flutter_scene">flutter_scene</a> on Flutter GPU.
</p>

<p align="center">
<a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
<img src="https://img.shields.io/badge/platform-android%20%7C%20ios-blue.svg" alt="Platform">
</p>

<p align="center">English | <a href="README.zh-CN.md">简体中文</a></p>

---

```dart
PaperBook(pages: myPages, layout: PaperBookLayout.single)
```

| Single page (phones) | Two-page spread (tablets) |
| :---: | :---: |
| <img src="doc/demo-single.gif" width="240" alt="Single page: drag, tap and hold to turn"> | <img src="doc/demo-spread.gif" width="460" alt="Spread: drag, tap and hold to turn"> |

Recorded on a Pixel 8 Pro: drag, drag back, tap forward, tap back, hold to keep turning.

## Features

- **Real 3D paper**: each sheet is a 64 × 88 mesh that curls around a moving cylinder, lit by a shadow-casting light, with spine lift and a faint ripple.
- **Two layouts, one parameter**: `single` binds one page at the left spine (phones, portrait); `spread` shows two facing pages (tablets, landscape).
- **Hands-on turning**: the sheet follows your finger and its height tilts the fold. Releasing keeps your velocity. Tap to turn one page; hold to keep turning.
- **Live pages**: at rest the page is your real widget. It scrolls, takes taps and hosts overlays. Only while a sheet moves does the book show 3D sheets textured with snapshots, and a snapshot is retaken whenever the page repaints.
- **Plays well with page content**: the book claims horizontal drags only. Vertical scrolling and taps inside the page keep working.
- **Forward gate**: `canTurnForward` can refuse a forward turn. The page then lifts at most 22% and springs back, and `onForwardBlocked` fires so you can show a hint.
- **Page area and look**: place the page anywhere with `pageRect`, round each corner, and use a transparent background.
- **Pages from images too**: pass `ui.Image`s you already have.
- **Renders only while something moves**: the view goes idle when the book is still.

## Requirements

- Flutter ≥ 3.47.6 with Impeller, which is the default on iOS and Android.
- Flutter GPU must be enabled in the **app**. It is off by default:

| Platform | File | Add |
| --- | --- | --- |
| iOS | `ios/Runner/Info.plist` | `<key>FLTEnableFlutterGPU</key><true/>` |
| Android | `AndroidManifest.xml`, inside `<application>` | `<meta-data android:name="io.flutter.embedding.android.EnableFlutterGPU" android:value="true" />` |

Where Flutter GPU cannot start (the flag is missing, Impeller is off, or in widget tests) the book still works: it shows the live pages and changes page without a turn animation. A debug message says so once.

## Install

```yaml
dependencies:
  flutter_paper_flip: # not on pub.dev yet
    git:
      url: https://github.com/xcc3641/flutter_paper_flip.git
      ref: main # pin a commit hash for reproducible builds
```

## Usage

```dart
// Phone: one page at a time, bound at the left spine.
PaperBook(
  pages: [for (var i = 0; i < 12; i++) StoryPage(i)],
  layout: PaperBookLayout.single,
  onPageChanged: (page, direction) {}, // direction: +1 forward, -1 back
);

// Tablet: two facing pages; sheet i carries page 2i (front) and 2i + 1 (back).
PaperBook(
  pages: pages,
  layout: PaperBookLayout.spread,
  controller: controller,
);
```

Drive it from code with a controller. Its `layout` and `sheetCount` must match the book:

```dart
final controller = PaperBookController(
  sheetCount: PaperBook.sheetCountFor(pages.length, PaperBookLayout.single),
  layout: PaperBookLayout.single,
);

controller.turn(1);      // next page
controller.turn(-1);     // previous page
controller.animateTo(5); // several pages with one visible turn
controller.jumpTo(0);    // no animation
controller.page;         // pages turned so far (a ChangeNotifier)
controller.invalidate(3); // retake page 3's snapshot (no argument: all pages)
controller.lift;          // 0 flat to 1 upright (a ValueListenable): fade a toolbar with it
```

### Live pages

Page widgets are laid out at the page size and stay mounted. The ones in view are interactive, and the others are kept off screen. Pages up to two turns away keep animating there, so their images load and their entrance animations end before a turn shows them; pages further away have their tickers paused. A page that changes while a sheet is turning does not interrupt the turn: the sheets in view take a fresh snapshot and the turn goes on, so an animation keeps moving on the paper. The book retakes a page's snapshot by itself after the page repaints or a scroll ends, once the page has been quiet for 250 ms. If the page changes in a way that does not repaint it, call `controller.invalidate(page)`. Wrap a part of a page in `PaperBookLiveOnly` to keep it out of the snapshots: a scroll cue, or a button that should not turn with the paper.

Use `pressToTurn: false` when pages are full of tappable content and only dragging should turn. With the default `true`, a tap that no widget inside the page takes turns the page, and holding still keeps turning.

### Gating forward turns

```dart
PaperBook(
  pages: pages,
  layout: PaperBookLayout.single,
  canTurnForward: () => audioFinished,             // asked at each attempt
  onForwardBlocked: () => showToast('Listen first'), // drag, flick, tap or hold
);
```

Turning back, and turning from code (`turn`, `animateTo`), are never gated.

### Page area, corners and background

```dart
PaperBook(
  pages: pages,
  layout: PaperBookLayout.single,
  pageRect: const Rect.fromLTWH(20, 120, 372, 790), // in the widget's box
  style: const PaperBookStyle(
    background: Color(0x00000000), // transparent: your backdrop shows through
    paperColor: Color(0xFFFFFBF2),  // blank sheet backs
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(20),
      topRight: Radius.circular(42),
    ),
  ),
);
```

`pageRect` is the page (single) or both facing pages (spread) at rest, and its shape sets the page shape. Make the widget larger than `pageRect` so the curl has room to rise; a full-screen book with a page rect in the middle is typical. Without `pageRect` the book is centred with that room left around it. Corner radii are as seen on the front, with the spine on the left. A transparent background has no floor, so the book casts no ground shadow.

| Gesture | Single | Spread |
| --- | --- | --- |
| Drag left / right | next / previous page | next / previous sheet |
| Tap | right two thirds: next, left third: previous | right page: next, left page: previous |
| Hold still | keeps turning in that direction | keeps turning in that direction |

`PaperBook.images(images: [...])` takes `ui.Image`s directly; the widget does not dispose them. `PaperBookStyle` tunes the paper, light, shadows, show-through and render quality.

### Warming up shaders

The first frame a book draws compiles its shaders, which stalls that frame for a few hundred milliseconds. Compile them ahead of time where a stall does not show, such as behind a splash or loading screen, with the style the book will use:

```dart
await PaperBook.warmUp(style: myStyle);
```

## Performance and memory

Measured with profile builds on 120 Hz phones:

| | |
| --- | --- |
| Frame rate while turning | 120 fps, quick back-and-forth flicks included (iPhone 13 Pro, a full-screen single-layout book at `pixelRatio` 2) |
| GPU memory (`GL mtrack`) | 270 MB single, 240 MB spread (Pixel 8 Pro, the example's 20 pages of 300 × 413, an earlier release) |
| Total PSS | 566 MB single, 535 MB spread (same run) |

The frame rate counts only frames the scene rendered. When the GPU falls behind, flutter_scene shows its previous image again and Flutter's frame timings still count that frame, so a plain FPS reading runs high: subtract `Scene.pacedFrameCount`.

What costs what:

- **Page textures**: each page costs about `width × height × pixelRatio² × 4` bytes, or about 2 MB at 300 × 413 and `pixelRatio` 2; the spread layout keeps mipmaps, a third more. Every texture stays on the GPU for the life of the book. In the single layout on iOS and macOS a snapshot becomes a texture without a copy; elsewhere it is read back and uploaded.
- **3D render target**: drawn at the same density as the textures (`pixelRatio`, by default the device ratio capped at 2), with 4× MSAA. `PaperBookStyle.renderScale` scales it further. The work per frame grows with `pixelRatio²`: an iPhone 13 Pro turns at 120 fps at 2 and at 30 to 60 fps at 3.
- **Shadows**: a 1024² map by default (`shadowMapResolution`), softened by `shadowFilter`. The default filter is cheap. flutter_scene's own default, `rotatedPoisson`, looks much the same on paper and turned at about 93 fps in the measurement above.
- **CPU per frame**: about 1 ms to deform each moving sheet. Only sheets in motion and the top two of each pile are drawn; with live pages, the second only while the top one is lifted.

To spend less: use fewer or smaller pages, a lower `pixelRatio`, `renderScale` < 1, or `shadows: false`.

## Limitations

- While a sheet moves, its pages are snapshots. A page that keeps changing is snapshotted again as the turn goes on, so an animation moves on the paper in steps rather than every frame. The 3D paper is lit, so it is a shade off the live page (the two cross-fade).
- The single layout uses the same cylindrical curl as the spread. It does not yet do the cone-shaped curl of paper.design's mobile version.
- Run on iOS (iPhone 13 Pro, 0.1.3) and on Android (Pixel 8 Pro, earlier releases).

## Notes on flutter_scene (0.25.1)

- `SceneView` in `SceneRenderMode.onDemand` passes `deltaSeconds == 0` to `onTick` and renders only a few frames per wake. Calling `requestFrame` from inside `onTick` does not extend that. This package times its own frames and switches to `continuous` while animating.
- Directional shadows work, but depth/normal biases below about 0.02 produce acne on near-flat paper. With the default 0.02 bias, resting sheets in a pile do not shadow each other; only moving sheets do.
- `DirectionalLight.shadowFilter` defaults to `rotatedPoisson`, which costs most of a 120 Hz frame on a phone at full screen. This package defaults to `bilinearPcf`.
- Opaque meshes are drawn in material order, not front to back. This package sets `Node.renderOrder` so nearer sheets are drawn first and the ones behind fail the depth test before they are shaded.
- Sheets are deformed on the CPU and streamed with `GeometryStorage.updatable`. A `.fmat` vertex shader could move this work to the GPU.

## Example

```sh
cd example
flutter run --profile   # Flutter GPU is already enabled in the example
```

The example switches between Single (portrait), Spread (landscape) and Story. Story is a reading-app page with scrolling text, tappable words, rounded corners on a transparent background, and a "Lock forward" switch that shows a SnackBar when a turn is refused. Frame timings are logged as `[paper_flip perf]`.

## Credits

The curl math and interaction model are ported from [zjy365/threejs-page-flip](https://github.com/zjy365/threejs-page-flip) (MIT); see [NOTICE](NOTICE). The effect recreates the magazine at [paper.design/mono](https://paper.design/mono). None of its code or artwork is used, and all demo pages are generated.

## License

MIT, see [LICENSE](LICENSE).
