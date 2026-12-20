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
- **页面是活的**：静止时显示的就是你的 Widget，能滚动、能点、能挂浮层。只有纸在动的时候才换成贴了截图的 3D 纸，页面重绘后会自动重截。
- **不抢页面手势**：书只认水平拖动，页面里的竖向滚动和点击照常可用。
- **前翻门控**：`canTurnForward` 可以不让往前翻。这时纸最多掀起 22% 就弹回，并回调 `onForwardBlocked`，方便弹提示。
- **页面区域和外观可调**：`pageRect` 决定页面放在哪，每个角可以单独设圆角，背景可以透明。
- **也能传图片**：直接传已有的 `ui.Image`。
- **静止不渲染**：书不动时视图停止出帧。

## 要求

- Flutter ≥ 3.47.6，需要 Impeller（iOS / Android 默认开启）。
- 在 **App** 里打开 Flutter GPU，它默认是关的：

| 平台 | 文件 | 添加 |
| --- | --- | --- |
| iOS | `ios/Runner/Info.plist` | `<key>FLTEnableFlutterGPU</key><true/>` |
| Android | `AndroidManifest.xml` 的 `<application>` 内 | `<meta-data android:name="io.flutter.embedding.android.EnableFlutterGPU" android:value="true" />` |

Flutter GPU 起不来的环境（没加开关、Impeller 关闭、widget 测试）书仍然可用：直接显示实时页面，翻页没有动画、直接切换，并在调试输出里提示一次。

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
  onPageChanged: (page, direction) {}, // direction：+1 前翻，-1 后翻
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

controller.turn(1);       // 下一页
controller.turn(-1);      // 上一页
controller.animateTo(5);  // 跳多页，只播一次翻页动画
controller.jumpTo(0);     // 无动画跳转
controller.page;          // 已翻过的页数（ChangeNotifier）
controller.invalidate(3); // 让第 3 页重新截图（不传参数＝全部）
```

### 活页面

页面 Widget 按页面尺寸布局，并且一直挂在树上。在视野里的页面可以交互，其余页面放在屏幕外。翻一页就会露出的相邻页在屏幕外继续跑动画，这样图片能加载完、入场动画能播完，翻页时贴图才是对的；更远的页面 ticker 暂停。页面重绘或滚动结束后，书会在页面安静 250 ms 后自动重截。如果页面变了却没有重绘，就调 `controller.invalidate(page)`。

页面里可点的东西很多、只想靠拖动翻页时，设 `pressToTurn: false`。默认是 `true`：页面里没有 Widget 接的点击会翻页，按住不动会连续翻。

### 前翻门控

```dart
PaperBook(
  pages: pages,
  layout: PaperBookLayout.single,
  canTurnForward: () => audioFinished,         // 每次尝试前翻时问一次
  onForwardBlocked: () => showToast('先听完'), // 拖动、甩动、点击、按住都会回调
);
```

往回翻，以及代码里的 `turn`、`animateTo`，都不受门控。

### 页面区域、圆角、背景

```dart
PaperBook(
  pages: pages,
  layout: PaperBookLayout.single,
  pageRect: const Rect.fromLTWH(20, 120, 372, 790), // 组件自身坐标
  style: const PaperBookStyle(
    background: Color(0x00000000), // 透明：露出你自己的背景
    paperColor: Color(0xFFFFFBF2),  // 空白纸背的颜色
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(20),
      topRight: Radius.circular(42),
    ),
  ),
);
```

`pageRect` 是静止时页面所在的位置：单页指这一页，双页指左右两页合起来。它的宽高比就是页面比例。组件要比 `pageRect` 大，给卷起的纸留空间，常见做法是书铺满全屏、`pageRect` 放在中间。不传 `pageRect` 时，书居中并自动留出这块空间。圆角按正面看（书脊在左）。背景透明时没有地面，也就没有书在地上的投影。

| 手势 | 单页 | 双页 |
| --- | --- | --- |
| 左 / 右拖 | 下一页 / 上一页 | 下一张 / 上一张 |
| 点击 | 右侧 2/3 下一页，左侧 1/3 上一页 | 点右页下一张，点左页上一张 |
| 按住不动 | 按方向连续翻 | 按方向连续翻 |

`PaperBook.images(images: [...])` 直接接收 `ui.Image`，组件不会释放它们。`PaperBookStyle` 用来调纸张、光照、阴影、透印和渲染质量。

### 预热着色器

书第一次绘制时要编译着色器，那一帧会卡几百毫秒。可以在看不出卡顿的地方（比如启动页、加载页）提前编译，传入书要用的样式：

```dart
await PaperBook.warmUp(style: myStyle);
```

## 性能与内存

Pixel 8 Pro（120 Hz），example 的 profile 包，20 页，每页逻辑尺寸 300 × 413：

| | 单页 | 双页 |
| --- | --- | --- |
| 翻页时帧率 | ~110–120 fps | ~110–120 fps |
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

- 纸在动的时候，页面是截图：页面里的动画在翻页期间暂停；3D 纸有光照，颜色比活页面略深一点（两者之间交叉淡入淡出）。
- 页面安静 250 ms 才会截图，所以一直在动的页面，翻页时用的是开始翻页那一刻的截图。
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

示例可以在单页（竖屏）、双页（横屏）和 Story 之间切换。Story 模拟阅读类 App 的页面：正文可滚动、单词可点、圆角页面配透明背景，还有一个「Lock forward」开关，被拦下时弹 SnackBar。帧耗时以 `[paper_flip perf]` 打印。

## 致谢

卷曲数学和交互模型移植自 [zjy365/threejs-page-flip](https://github.com/zjy365/threejs-page-flip)（MIT），见 [NOTICE](NOTICE)。效果参照 [paper.design/mono](https://paper.design/mono) 的杂志，没有使用它的任何代码或素材，演示页面全部是程序生成的。

## License

MIT，见 [LICENSE](LICENSE)。
