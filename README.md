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
- **Pages from widgets or images**: widgets are rasterized once to textures. You can also pass `ui.Image`s you already have.
- **Renders only while something moves**: the view goes idle when the book is still.

## Requirements

- Flutter ≥ 3.47.6 with Impeller, which is the default on iOS and Android.
- Flutter GPU must be enabled in the **app**. It is off by default:

| Platform | File | Add |
| --- | --- | --- |
| iOS | `ios/Runner/Info.plist` | `<key>FLTEnableFlutterGPU</key><true/>` |
| Android | `AndroidManifest.xml`, inside `<application>` | `<meta-data android:name="io.flutter.embedding.android.EnableFlutterGPU" android:value="true" />` |

## Install

```yaml
dependencies:
  flutter_paper_flip:
    path: ../flutter_paper_flip # not on pub.dev yet
```

## Usage

```dart
// Phone: one page at a time, bound at the left spine.
PaperBook(
  pages: [for (var i = 0; i < 12; i++) StoryPage(i)],
  layout: PaperBookLayout.single,
  pageSize: const Size(300, 300 * kPageAspect),
  onPageChanged: (page) {},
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

controller.turn(1);   // next page
controller.turn(-1);  // previous page
controller.jumpTo(0); // no animation
controller.page;      // pages turned so far (a ChangeNotifier)
```

| Gesture | Single | Spread |
| --- | --- | --- |
| Drag left / right | next / previous page | next / previous sheet |
| Tap | right two thirds: next, left third: previous | right page: next, left page: previous |
| Hold still | keeps turning in that direction | keeps turning in that direction |

`PaperBook.images(images: [...])` takes `ui.Image`s directly; the widget does not dispose them. `PaperBookStyle` tunes the paper, light, shadows, show-through and render quality.

## Performance and memory

Measured on a Pixel 8 Pro (120 Hz screen) with a profile build of the example, which has 20 pages of 300 × 413 logical size:

| | Single | Spread |
| --- | --- | --- |
| Frame rate while turning | ~110 fps | ~110 fps |
| UI thread build p50 / p90 | 2.8 / 6.5 ms | 2.6 / 6.0 ms |
| Raster p50 / p90 | 1.9 / 9 ms | 1.9 / 9 ms |
| GPU memory (`GL mtrack`) | 270 MB | 240 MB |
| Total PSS | 566 MB | 535 MB |

What costs what:

- **Page textures**: each page costs about `width × height × pixelRatio² × 4 × 1.33` bytes, or about 3.5 MB at 300 × 413 and `pixelRatio` 2. Every texture stays on the GPU for the life of the book.
- **3D render target**: drawn at the same density as the textures (`pixelRatio`, by default the device ratio capped at 2), with 4× MSAA. `PaperBookStyle.renderScale` scales it further.
- **Shadow map**: 1024² by default (`shadowMapResolution`).
- **CPU per frame**: about 1 ms to deform each moving sheet. Only the top two sheets of each pile, plus sheets in motion, are drawn.

To spend less: use fewer or smaller pages, a lower `pixelRatio`, `renderScale` < 1, or `shadows: false`.

## Limitations

- Pages are **snapshots**. Widgets are captured once when the book builds, so they are not interactive inside the book and later changes do not show up.
- The single layout uses the same cylindrical curl as the spread. It does not yet do the cone-shaped curl of paper.design's mobile version.
- Verified on Android (Pixel 8 Pro). iOS has not been run yet.

## Notes on flutter_scene (0.25.1)

- `SceneView` in `SceneRenderMode.onDemand` passes `deltaSeconds == 0` to `onTick` and renders only a few frames per wake. Calling `requestFrame` from inside `onTick` does not extend that. This package times its own frames and switches to `continuous` while animating.
- Directional shadows work, but depth/normal biases below about 0.02 produce acne on near-flat paper. With the default 0.02 bias, resting sheets in a pile do not shadow each other; only moving sheets do.
- Sheets are deformed on the CPU and streamed with `GeometryStorage.updatable`. A `.fmat` vertex shader could move this work to the GPU.

## Example

```sh
cd example
flutter run --profile   # Flutter GPU is already enabled in the example
```

The example switches between Single (portrait) and Spread (landscape) and logs frame timings as `[paper_flip perf]`.

## Credits

The curl math and interaction model are ported from [zjy365/threejs-page-flip](https://github.com/zjy365/threejs-page-flip) (MIT); see [NOTICE](NOTICE). The effect recreates the magazine at [paper.design/mono](https://paper.design/mono). None of its code or artwork is used, and all demo pages are generated.

## License

MIT, see [LICENSE](LICENSE).
