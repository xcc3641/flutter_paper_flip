# flutter_paper_flip

Soft, curling page turns for a two-page book, rendered in real 3D with
[flutter_scene](https://pub.dev/packages/flutter_scene) on Flutter GPU.

![Mid-turn on a Pixel 8 Pro](doc/screenshots/mid-turn.png)

- Each sheet is a 64 × 88 subdivided plane curled around a cylinder in a
  rotated fold frame (arc length preserved), then rotated about the spine.
- Drag a sheet (progress follows the finger, the finger height tilts the
  fold), release with velocity, tap to turn one, hold to keep turning,
  mouse hover lifts the corner.
- Physically based paper, a shadow-casting directional light, faint
  show-through of the other side, and spine lift / paper ripple.
- Pages are widgets (rasterized once to `ui.Image`) or images you already
  have (e.g. page screenshots).
- The view renders only while something moves.

## Requirements

- Flutter ≥ 3.47.6 with Impeller (the default on native platforms).
- Flutter GPU enabled in the **app** (off by default):

| Platform | File | Add |
| --- | --- | --- |
| iOS / macOS | `Runner/Info.plist` | `<key>FLTEnableFlutterGPU</key><true/>` |
| Android | `AndroidManifest.xml`, in `<application>` | `<meta-data android:name="io.flutter.embedding.android.EnableFlutterGPU" android:value="true" />` |

or run with `flutter run --enable-flutter-gpu`.

## Usage

```dart
final controller = PaperBookController(sheetCount: 10, initialPage: 5);

PaperBook(
  pages: [for (var i = 0; i < 20; i++) MyPage(i)], // sheet i: front 2i, back 2i+1
  controller: controller,
  pageSize: const Size(300, 300 * kPageAspect),
  onPageChanged: (page) {},
);

controller.turn(1);   // next
controller.turn(-1);  // previous
controller.jumpTo(0); // no animation
```

`PaperBook.images(images: [...])` takes `ui.Image`s directly (the widget does
not dispose them). `PaperBookStyle` tunes paper, light, shadows and
show-through.

The pure parts — `paperPoint` / `PaperGrid` (deformation), `sheetPose`
(state → curl parameters) and `PaperBookController` (piles, drag, release,
hold) — have no rendering dependency and are unit tested.

## Example

```sh
cd example
flutter run            # Flutter GPU is already enabled in the example's platform files
```

## Notes on flutter_scene (0.25.1)

- `SceneView` in `SceneRenderMode.onDemand` passes `deltaSeconds == 0` to
  `onTick` and only renders a few settle frames per wake; calling
  `requestFrame` from inside `onTick` does not extend it. This package
  times its own frames and switches to `continuous` while animating.
- Directional shadows work, but small depth/normal biases (< ~0.02) produce
  visible acne on near-flat paper; with the default 0.02 bias, sheets lying
  in a pile do not shadow each other (only the turning sheet does).
- The sheet surface is deformed on the CPU and streamed with
  `MeshGeometry(storage: GeometryStorage.updatable)`; shadows follow
  automatically. A `.fmat` vertex shader would move this to the GPU.

## Credits

Curl math and interaction logic are ported from
[zjy365/threejs-page-flip](https://github.com/zjy365/threejs-page-flip)
(MIT); see [NOTICE](NOTICE). The effect recreates the desktop magazine at
[paper.design/mono](https://paper.design/mono); none of its code or artwork
is used.
