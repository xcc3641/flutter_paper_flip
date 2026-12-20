<h1 align="center">flutter_paper_flip</h1>

<p align="center">
用 <a href="https://pub.dev/packages/flutter_scene">flutter_scene</a>（Flutter GPU）实时 3D 渲染的柔软卷纸翻页。
</p>

<p align="center">
<a href="https://opensource.org/licenses/MIT"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
<img src="https://img.shields.io/badge/platform-android%20%7C%20ios-blue.svg" alt="Platform">
</p>

<p align="center"><a href="README.md">English</a> | 简体中文</p>

---

```dart
PaperBook(pages: myPages, layout: PaperBookLayout.single)
```

| 单页（手机） | 双页（平板） |
| :---: | :---: |
| <img src="doc/demo-single.gif" width="240" alt="单页：拖动、点击、按住翻页"> | <img src="doc/demo-spread.gif" width="460" alt="双页：拖动、点击、按住翻页"> |

Pixel 8 Pro 实录：拖动翻页、拖回、点击前进、点击后退、按住连翻。

## 特性

- **真 3D 纸张**：每张纸是 64 × 88 的网格，绕移动的圆柱卷曲。有投影光源、书脊抬起和细微纸面起伏。
- **一个参数切两种布局**：`single` 是一页绑在左侧书脊，用于手机竖屏；`spread` 是左右对开，用于平板横屏。
- **手感**：纸跟着手指走，手指高低会改变折角。松手带速度落下，点一下翻一页，按住不放连续翻。
- **页面来源**：可以传 Widget，会截图一次当贴图；也可以直接传已有的 `ui.Image`。
- **静止不渲染**：书不动时视图停止出帧。

## 要求

- Flutter ≥ 3.47.6，需要 Impeller（iOS / Android 默认开启）。
- 在 **App** 里打开 Flutter GPU，它默认是关的：

| 平台 | 文件 | 添加 |
| --- | --- | --- |
| iOS | `ios/Runner/Info.plist` | `<key>FLTEnableFlutterGPU</key><true/>` |
| Android | `AndroidManifest.xml` 的 `<application>` 内 | `<meta-data android:name="io.flutter.embedding.android.EnableFlutterGPU" android:value="true" />` |

## 安装

```yaml
dependencies:
  flutter_paper_flip:
    path: ../flutter_paper_flip # 尚未发布到 pub.dev
```

## 用法

```dart
// 手机：一次一页，左侧书脊装订
PaperBook(
  pages: [for (var i = 0; i < 12; i++) StoryPage(i)],
  layout: PaperBookLayout.single,
  pageSize: const Size(300, 300 * kPageAspect),
  onPageChanged: (page) {},
);

// 平板：左右对开；第 i 张纸正面是第 2i 页，背面是第 2i+1 页
PaperBook(
  pages: pages,
  layout: PaperBookLayout.spread,
  controller: controller,
);
```

代码控制用 controller，它的 `layout` 和 `sheetCount` 要和书一致：

```dart
final controller = PaperBookController(
  sheetCount: PaperBook.sheetCountFor(pages.length, PaperBookLayout.single),
  layout: PaperBookLayout.single,
);

controller.turn(1);   // 下一页
controller.turn(-1);  // 上一页
controller.jumpTo(0); // 无动画跳转
controller.page;      // 已翻过的页数（ChangeNotifier）
```

| 手势 | 单页 | 双页 |
| --- | --- | --- |
| 左 / 右拖 | 下一页 / 上一页 | 下一张 / 上一张 |
| 点击 | 右侧 2/3 下一页，左侧 1/3 上一页 | 点右页下一张，点左页上一张 |
| 按住不动 | 按方向连续翻 | 按方向连续翻 |

`PaperBook.images(images: [...])` 直接接收 `ui.Image`，组件不会释放它们。`PaperBookStyle` 用来调纸张、光照、阴影、透印和渲染质量。

## 性能与内存

Pixel 8 Pro（120 Hz），example 的 profile 包，20 页，每页逻辑尺寸 300 × 413：

| | 单页 | 双页 |
| --- | --- | --- |
| 翻页时帧率 | ~110 fps | ~110 fps |
| UI 线程 build p50 / p90 | 2.8 / 6.5 ms | 2.6 / 6.0 ms |
| raster p50 / p90 | 1.9 / 9 ms | 1.9 / 9 ms |
| GPU 内存（`GL mtrack`） | 270 MB | 240 MB |
| 总 PSS | 566 MB | 535 MB |

开销都在哪：

- **页面贴图**：每页约占 `宽 × 高 × pixelRatio² × 4 × 1.33` 字节，300 × 413、pixelRatio 2 时约 3.5 MB。书存在期间全部常驻 GPU。
- **3D 渲染目标**：和贴图用同一密度（`pixelRatio`，默认是设备像素比，最高 2），开 4× MSAA。`PaperBookStyle.renderScale` 可以再缩放。
- **阴影贴图**：默认 1024²（`shadowMapResolution`）。
- **每帧 CPU**：每张正在动的纸，变形约 1 ms。每堆只画最上面两张和正在动的纸。

想更省：减少页数或缩小页面、降低 `pixelRatio`、`renderScale` 设到 1 以下，或者 `shadows: false`。

## 限制

- 页面是**快照**：Widget 只在建书时截一次图，书里的页面不能交互，之后内容变了也不会更新。
- 单页布局用的是和双页一样的圆柱卷曲，还没做 paper.design 手机版那种圆锥卷曲。
- 只在 Android（Pixel 8 Pro）上验过，iOS 还没跑。

## flutter_scene（0.25.1）踩坑

- `SceneRenderMode.onDemand` 下，`onTick` 收到的 `deltaSeconds` 恒为 0，每次唤醒只渲染几帧，在 `onTick` 里调 `requestFrame` 也延长不了。本包自己计时，动画期间切到 `continuous`。
- 方向光阴影可用，但深度 / 法线偏移小于约 0.02 时，近乎平的纸面会出现阴影粉刺。用默认的 0.02，静止叠放的纸之间没有阴影，只有在动的纸投影。
- 纸面在 CPU 上变形，通过 `GeometryStorage.updatable` 上传。以后可以改用 `.fmat` 顶点着色器挪到 GPU。

## 示例

```sh
cd example
flutter run --profile   # example 已打开 Flutter GPU
```

示例可以在单页（竖屏）和双页（横屏）之间切换，并以 `[paper_flip perf]` 打印帧耗时。

## 致谢

卷曲数学和交互模型移植自 [zjy365/threejs-page-flip](https://github.com/zjy365/threejs-page-flip)（MIT），见 [NOTICE](NOTICE)。效果参照 [paper.design/mono](https://paper.design/mono) 的杂志，没有使用它的任何代码或素材，演示页面全部是程序生成的。

## License

MIT，见 [LICENSE](LICENSE)。
