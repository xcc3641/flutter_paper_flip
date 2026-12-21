import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' hide RenderView;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_gpu/gpu.dart' as fg;
import 'package:flutter_scene/gpu.dart' as gpu;
import 'package:flutter_scene/scene.dart' hide Animation;
import 'package:vector_math/vector_math.dart' as vm;

import 'book_camera.dart';
import 'book_gestures.dart';
import 'page_textures.dart';
import 'paper_book_controller.dart';
import 'paper_curl.dart';
import 'snapshot_tracker.dart';

/// Look of the paper, the light and the surface the book rests on.
@immutable
class PaperBookStyle {
  const PaperBookStyle({
    this.background = const Color(0xFFE4E7E1),
    this.paperColor = const Color(0xFFFBF9F4),
    this.borderRadius = BorderRadius.zero,
    this.paperRoughness = 0.5,
    this.paperMetallic = 0.17,
    this.lightIntensity = 2.8,
    this.ambient = 0.8,
    this.shadows = true,
    this.shadowStrength = 0.5,
    this.shadowSoftness = 0.25,
    this.shadowMapResolution = 1024,
    this.shadowFilter = DirectionalShadowFilter.bilinearPcf,
    this.showThrough = 0.025,
    this.exposure = 1.0,
    this.renderScale = 1.0,
    this.antiAliasing = AntiAliasingMode.auto,
  });

  /// Colour of the surface under the book. A transparent colour shows
  /// whatever is behind the widget instead (and drops the shadow the book
  /// casts on that surface).
  final Color background;

  /// Colour of blank sheet sides: the backs in the single layout and the
  /// back of an odd last page.
  final Color paperColor;

  /// Corner radii of a page, in logical pixels, as seen on the front (the
  /// spine is on the left). The back of the sheet mirrors them.
  final BorderRadius borderRadius;

  /// Paper material.
  final double paperRoughness, paperMetallic;

  /// Directional key light intensity.
  final double lightIntensity;

  /// Uniform ambient (fill) radiance.
  final double ambient;

  /// Whether the key light casts realtime shadows.
  final bool shadows;

  /// Shadow darkness (0..1) and penumbra softness.
  final double shadowStrength, shadowSoftness;
  final int shadowMapResolution;

  /// How the shadow edge is softened. The default reads the shadow map a
  /// few times per pixel. [DirectionalShadowFilter.rotatedPoisson], the
  /// renderer's own default, looks much the same on paper but reads it many
  /// more times: on an iPhone 13 Pro a turn then runs at about 93 fps
  /// instead of 120.
  final DirectionalShadowFilter shadowFilter;

  /// Strength of the mirrored ink seen through each sheet (spread only).
  final double showThrough;

  /// Scene exposure.
  final double exposure;

  /// Resolution of the 3D render target relative to the screen. Lower
  /// values save GPU memory and fill rate at the cost of sharpness.
  final double renderScale;

  /// Edge anti-aliasing of the 3D view. [AntiAliasingMode.msaa] keeps
  /// four samples per pixel in every render target.
  final AntiAliasingMode antiAliasing;

  bool get _rounded => borderRadius != BorderRadius.zero;

  bool _sameTextures(PaperBookStyle other) =>
      paperColor == other.paperColor &&
      borderRadius == other.borderRadius &&
      showThrough == other.showThrough;
}

/// Called after each committed turn with the new page and the direction it
/// turned (+1 forward, -1 back).
typedef PaperBookPageChanged = void Function(int page, int direction);

/// A book whose sheets curl softly when turned, rendered in 3D with
/// flutter_scene.
///
/// With [PaperBookLayout.single] (phones) one page shows at a time: sheet `i`
/// prints `pages[i]` and has a blank back. With [PaperBookLayout.spread]
/// (tablets) two pages show side by side: sheet `i` prints `pages[2 * i]` on
/// its front and `pages[2 * i + 1]` on its back.
///
/// Page widgets stay live: while the book rests, the page(s) in view are the
/// real widgets (they scroll, take taps and host overlays), and only while a
/// sheet moves does the book show 3D sheets textured with snapshots of them.
/// The book takes horizontal drags only, so vertical scrolling and taps inside
/// a page keep working.
///
/// Requires Flutter GPU (see the package README).
class PaperBook extends StatefulWidget {
  /// A book whose pages are live widgets.
  const PaperBook({
    super.key,
    required List<Widget> this.pages,
    this.layout = PaperBookLayout.spread,
    this.controller,
    this.initialPage = 0,
    this.pageRect,
    this.pixelRatio,
    this.style = const PaperBookStyle(),
    this.canTurnForward,
    this.onForwardBlocked,
    this.onPageChanged,
    this.pressToTurn = true,
    this.segmentsX = 64,
    this.segmentsY = 88,
    this.placeholder,
  }) : images = null;

  /// A book whose pages are images (for example page screenshots). The
  /// widget does not take ownership of [images].
  const PaperBook.images({
    super.key,
    required List<ui.Image> this.images,
    this.layout = PaperBookLayout.spread,
    this.controller,
    this.initialPage = 0,
    this.pageRect,
    this.style = const PaperBookStyle(),
    this.canTurnForward,
    this.onForwardBlocked,
    this.onPageChanged,
    this.pressToTurn = true,
    this.segmentsX = 64,
    this.segmentsY = 88,
    this.placeholder,
  }) : pages = null,
       pixelRatio = null;

  final List<Widget>? pages;
  final List<ui.Image>? images;

  /// One page at a time, or two pages side by side.
  final PaperBookLayout layout;

  /// External controller; when null the widget owns one built from
  /// [initialPage]. Its `layout` must match [layout] and its `sheetCount`
  /// must be [sheetCountFor] the pages.
  final PaperBookController? controller;

  /// Sheets already turned when the book opens (ignored with [controller]).
  final int initialPage;

  /// Where the page (single) or both facing pages (spread) lie at rest, in
  /// this widget's coordinates. Its shape sets the page shape, and page
  /// widgets are laid out at that size. The widget's own box is the 3D view:
  /// leave room around [pageRect] for the curl to rise into. When null, the
  /// book is centred with such room around it.
  final Rect? pageRect;

  /// Pixel density of the page snapshots and of the 3D render target;
  /// defaults to the device pixel ratio capped at 2. Raising it sharpens
  /// small text while turning, but GPU memory and the work per frame both
  /// grow with its square: at 3 an iPhone 13 Pro turns at 30 to 60 fps
  /// instead of 120.
  final double? pixelRatio;

  final PaperBookStyle style;

  /// Whether the reader may turn forward now. While it returns false a
  /// forward drag lifts the page at most 22% and falls back, and forward
  /// taps and holds only nudge it; [onForwardBlocked] reports each refusal.
  /// Turning back, and turning from code, are never gated.
  final bool Function()? canTurnForward;

  /// The reader tried to turn forward while [canTurnForward] refused.
  final VoidCallback? onForwardBlocked;

  /// Called after each committed turn.
  final PaperBookPageChanged? onPageChanged;

  /// Whether taps turn a page and holding still keeps turning. Turn it off
  /// when pages are full of tappable content; dragging always turns.
  final bool pressToTurn;

  /// Sheet mesh subdivision.
  final int segmentsX, segmentsY;

  /// Shown in place of the 3D view until the first snapshots are ready.
  final Widget? placeholder;

  int get _sideCount => pages?.length ?? images!.length;

  /// Number of sheets [pageCount] pages make in [layout].
  static int sheetCountFor(int pageCount, PaperBookLayout layout) =>
      layout == PaperBookLayout.single ? pageCount : (pageCount + 1) ~/ 2;

  /// Compiles the shaders a book with [style] draws with, ahead of time.
  ///
  /// The first frame a book draws otherwise stalls while they compile (a few
  /// hundred milliseconds). Call it once where a stall does not show, such
  /// as behind a splash or loading screen, with the style the book will use.
  /// Does nothing where Flutter GPU is unavailable.
  static Future<void> warmUp({PaperBookStyle style = const PaperBookStyle()}) =>
      _warmUp(style);

  @override
  State<PaperBook> createState() => _PaperBookState();
}

bool _gpuMissing = false;

/// A scene to draw sheets in, or null where Flutter GPU cannot start.
Scene? _newScene() {
  if (_gpuMissing) return null;
  try {
    return Scene();
  } catch (error) {
    _gpuMissing = true;
    debugPrint(
      'flutter_paper_flip: Flutter GPU is unavailable, so pages change '
      'without a turn. ($error)',
    );
    return null;
  }
}

/// Lights [scene] for [style], with a floor when the background is opaque.
void _lightScene(Scene scene, PaperBookStyle style) {
  scene
    // The sheets carry what the pages look like on screen already: any tone
    // curve would shift them away from the live pages they stand in for.
    ..toneMapping = ToneMappingMode.linear
    ..exposure = style.exposure
    ..renderScale = style.renderScale
    ..antiAliasingMode = Scene.isAntiAliasingModeSupported(style.antiAliasing)
        ? style.antiAliasing
        : AntiAliasingMode.auto
    ..environment = EnvironmentMap.constantDiffuse(
      vm.Vector3.all(style.ambient),
    )
    ..directionalLight = DirectionalLight(
      direction: vm.Vector3(3.5, -1.3, -4.1).normalized(),
      intensity: style.lightIntensity,
      castsShadow: style.shadows,
      shadowCascadeCount: 1,
      shadowStrength: style.shadowStrength,
      shadowMaxDistance: 5,
      shadowMapResolution: style.shadowMapResolution,
      shadowFilter: style.shadowFilter,
      shadowSoftness: style.shadowSoftness,
      shadowDepthBias: 0.02,
      shadowNormalBias: 0.02,
    );
  if (style.background.a >= 1) {
    // A floor to catch the book's shadow; a transparent background has
    // none, so the content behind the widget shows instead.
    final floorMaterial = PhysicallyBasedMaterial()
      ..setBaseColor(style.background.toRgba())
      ..metallicFactor = 0
      ..roughnessFactor = 1;
    scene.add(
      Node(
          name: 'floor',
          mesh: Mesh(PlaneGeometry(width: 40, depth: 40), floorMaterial),
        )
        ..rotation = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), math.pi / 2)
        ..position = vm.Vector3(0, 0, -0.05)
        ..shadowCastingMode = ShadowCastingMode.off,
    );
  }
}

PhysicallyBasedMaterial _paperMaterial(
  PaperBookStyle style,
  TextureSource texture,
) {
  final material = PhysicallyBasedMaterial(baseColorTexture: texture)
    ..metallicFactor = style.paperMetallic
    ..roughnessFactor = style.paperRoughness;
  if (style._rounded) {
    // Snapshot corners are transparent black, so filtered edge texels
    // darken towards the default cutoff; a high cutoff keeps only texels
    // close to the paper colour (no dark fringe along rounded corners).
    material
      ..alphaMode = AlphaMode.mask
      ..alphaCutoff = 0.9;
  }
  return material;
}

/// Sheet [i] with [textures] on its front and back, not yet in a scene.
_SheetRender _newSheet(
  PaperBookStyle style,
  int i,
  (TextureSource, TextureSource) textures, {
  required int segmentsX,
  required int segmentsY,
  required double aspect,
}) {
  final grid = PaperGrid(
    segmentsX: segmentsX,
    segmentsY: segmentsY,
    aspect: aspect,
  );
  final front = MeshGeometry.fromArrays(
    positions: grid.positions,
    normals: grid.frontNormals,
    texCoords: grid.frontTexCoords,
    indices: grid.frontIndices,
    storage: GeometryStorage.updatable,
  );
  final back = MeshGeometry.fromArrays(
    positions: grid.positions,
    normals: grid.backNormals,
    texCoords: grid.backTexCoords,
    indices: grid.backIndices,
    storage: GeometryStorage.updatable,
  );
  final frontMaterial = _paperMaterial(style, textures.$1);
  final backMaterial = _paperMaterial(style, textures.$2);
  final frontNode = Node(
    name: 'sheet$i.front',
    mesh: Mesh(front, frontMaterial),
  )..frustumCulled = false;
  final backNode = Node(name: 'sheet$i.back', mesh: Mesh(back, backMaterial))
    ..frustumCulled = false
    ..shadowCastingMode = ShadowCastingMode.off;
  final node = Node(name: 'sheet$i')
    ..add(frontNode)
    ..add(backNode);
  return _SheetRender(
    grid,
    front,
    back,
    node,
    frontNode,
    backNode,
    frontMaterial,
    backMaterial,
  );
}

Future<void> _warmUp(PaperBookStyle style) async {
  final scene = _newScene();
  if (scene == null) return;
  try {
    await Scene.initializeStaticResources();
    _lightScene(scene, style);
    final side = paperSide(4, 4, style.paperColor);
    final texture = await Texture2D.fromImage(side, opaque: !style._rounded);
    side.dispose();
    final sheet = _newSheet(
      style,
      0,
      (texture, texture),
      segmentsX: 2,
      segmentsY: 2,
      aspect: kPageAspect,
    );
    sheet.frontNode.shadowCastingMode = ShadowCastingMode.doubleSided;
    scene.add(sheet.node);
    await scene.warmUp([
      RenderView(
        camera: PerspectiveCamera(
          position: vm.Vector3(0, 0, BookCamera.distance),
          target: vm.Vector3.zero(),
          fovRadiansY: 0.6,
        ),
      ),
    ], sliceBudget: const Duration(milliseconds: 50));
  } finally {
    scene.dispose();
  }
}

class _SheetRender {
  _SheetRender(
    this.grid,
    this.front,
    this.back,
    this.node,
    this.frontNode,
    this.backNode,
    this.frontMaterial,
    this.backMaterial,
  );
  final PaperGrid grid;
  final MeshGeometry front, back;
  final Node node, frontNode, backNode;
  final PhysicallyBasedMaterial frontMaterial, backMaterial;
  CurlParams? last;
  double lastZ = double.nan;
}

class _PaperBookState extends State<PaperBook> with TickerProviderStateMixin {
  late PaperBookController _controller;
  bool _ownsController = false;
  StreamSubscription<int?>? _invalidations;
  int _lastPage = 0;

  late final SceneViewController _view = SceneViewController();
  late final Scene _scene;
  late final Node _book = Node(name: 'book');

  // Without Flutter GPU nothing can draw the turning sheets: the book then
  // shows its pages flat and changes page without a turn.
  bool _flat = false;
  Ticker? _flatTicker;
  Duration _flatLast = Duration.zero;
  double _flatOffsetX = 0;
  bool _lit = false;
  final List<_SheetRender> _sheets = [];
  List<(TextureSource, TextureSource)?> _textures = [];
  Texture2D? _blankBack;
  bool _ready = false;
  Object? _error;

  BookCamera? _camera;
  Size? _builtFor;
  int _generation = 0;
  double _density = 2;

  // Live pages and their snapshots.
  List<GlobalKey> _keys = [];
  SnapshotTracker? _tracker;
  final Set<int> _urgent = {};
  final Set<int> _grabbed = {};
  bool _interacting = false;
  bool _pumping = false;
  // What each page showed when its snapshot was taken, and when each sheet
  // was last captured.
  List<int?> _stamps = [];
  List<double> _shotAt = [];
  bool _watching = false;
  // Pages whose animations run: the ones near the open page while the book
  // rests, only the ones in view while it turns.
  Set<int> _ticking = const {};

  Timer? _pumpTimer;
  bool _showLive = true;
  int _livePage = 0;
  // The lit 3D paper is a shade off the live page, so the two cross-fade
  // instead of swapping in one frame.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
    reverseDuration: const Duration(milliseconds: 120),
    value: 1,
  )..addStatusListener(_onFadeStatus);

  void _onFadeStatus(AnimationStatus status) {
    // Faded out: move the live pages off screen.
    if (status == AnimationStatus.dismissed && mounted) setState(() {});
  }

  final Stopwatch _clock = Stopwatch()..start();
  int _lastTickMicros = -1;

  /// Renders continuously while anything moves, on demand otherwise.
  /// (An on-demand wake only renders a few settle frames, and requesting
  /// more from inside `onTick` does not extend it.)
  bool _animating = false;

  bool get _live => widget.pages != null;
  bool get _single => widget.layout == PaperBookLayout.single;
  int get _sheetCount =>
      PaperBook.sheetCountFor(widget._sideCount, widget.layout);
  double get _now => _clock.elapsedMicroseconds / 1e6;

  @override
  void initState() {
    super.initState();
    final scene = _newScene();
    if (scene == null) {
      _flat = true;
    } else {
      _scene = scene;
    }
    _bindController();
    _resetPages();
  }

  void _bindController() {
    final sheets = _sheetCount;
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
      assert(
        _controller.sheetCount == sheets,
        'controller.sheetCount must be $sheets',
      );
      assert(
        _controller.layout == widget.layout,
        'controller.layout must be ${widget.layout}',
      );
    } else {
      _controller = PaperBookController(
        sheetCount: sheets,
        initialPage: widget.initialPage,
        layout: widget.layout,
      );
      _ownsController = true;
    }
    _controller.flatAtRest = _live;
    _applyGate();
    _lastPage = _livePage = _controller.page;
    _controller.addListener(_onControllerChanged);
    _invalidations = _controller.invalidations.listen(_onInvalidate);
  }

  void _applyGate() {
    if (_ownsController || widget.canTurnForward != null) {
      _controller.canTurnForward = widget.canTurnForward;
    }
    if (_ownsController || widget.onForwardBlocked != null) {
      _controller.onForwardBlocked = widget.onForwardBlocked;
    }
  }

  void _unbindController() {
    _controller.removeListener(_onControllerChanged);
    _invalidations?.cancel();
    if (_ownsController) _controller.dispose();
  }

  void _resetPages() {
    if (!_live) return;
    final n = widget.pages!.length;
    if (_keys.length != n) _keys = List.generate(n, (_) => GlobalKey());
    _tracker = SnapshotTracker(_sheetCount);
    _stamps = List.filled(n, null);
    _shotAt = List.filled(_sheetCount, 0);
    _urgent.clear();
    _grabbed.clear();
    _interacting = false;
  }

  @override
  void didUpdateWidget(PaperBook oldWidget) {
    super.didUpdateWidget(oldWidget);
    final countChanged = oldWidget._sideCount != widget._sideCount;
    if (oldWidget.controller != widget.controller || countChanged) {
      _unbindController();
      _bindController();
    } else {
      _applyGate();
    }
    final imagesChanged = !identical(oldWidget.images, widget.images);
    if (countChanged ||
        imagesChanged ||
        oldWidget.layout != widget.layout ||
        !oldWidget.style._sameTextures(widget.style) ||
        oldWidget.pixelRatio != widget.pixelRatio) {
      _builtFor = null; // rebuilt at the next layout
    }
  }

  @override
  void dispose() {
    _unbindController();
    _pumpTimer?.cancel();
    _flatTicker?.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final page = _controller.page;
    if (page != _lastPage) {
      final direction = page > _lastPage ? 1 : -1;
      _lastPage = page;
      widget.onPageChanged?.call(page, direction);
    }
    _wake();
  }

  void _wake() {
    if (_flat) {
      if (!mounted) return;
      final ticker = _flatTicker ??= createTicker(_onFlatTick);
      if (!ticker.isActive) {
        _flatLast = Duration.zero;
        ticker.start();
      }
      _updateLive();
      return;
    }
    if (!_animating && mounted && _ready) setState(() => _animating = true);
    if (_view.isAttached) _view.requestFrame();
    _updateLive();
  }

  // ── pages and sheets ────────────────────────────────────────────────

  int _sheetOf(int page) => _single ? page : page ~/ 2;

  /// Pages in view when [page] sheets are turned.
  List<int> _pagesAt(int page) {
    final n = widget._sideCount;
    if (page < 0) return const [];
    if (_single) return [if (page < n) page];
    return [
      if (page > 0 && 2 * page - 1 < n) 2 * page - 1,
      if (2 * page < n) 2 * page,
    ];
  }

  /// Book-space rectangle of page [i] at rest (`y` up).
  Rect _bookRectOf(int i) {
    final h = _controller.halfHeight;
    final left = !_single && i.isOdd;
    return Rect.fromLTRB(left ? -1 : 0, -h, left ? 0 : 1, h);
  }

  BorderRadius _radiusOf(int i) => !_single && i.isOdd
      ? mirrorRadius(widget.style.borderRadius)
      : widget.style.borderRadius;

  /// Sheets nearest to the current page first.
  List<int> _captureOrder() {
    final p = _single ? _controller.page : _controller.page - 0.5;
    return List.generate(_sheetCount, (i) => i)
      ..sort((a, b) => (a - p).abs().compareTo((b - p).abs()));
  }

  // ── layout ──────────────────────────────────────────────────────────

  double get _defaultAspect {
    final first = widget.images?.firstOrNull;
    return first == null ? kPageAspect : first.height / first.width;
  }

  void _configure(BookCamera camera) {
    _camera = camera;
    _controller.pageAspect = camera.pageAspect;
    if (_flat) return;
    final size = camera.pageSize;
    final built = _builtFor;
    if (built != null &&
        (built.width - size.width).abs() < 0.5 &&
        (built.height - size.height).abs() < 0.5) {
      return;
    }
    _builtFor = size;
    final generation = ++_generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && generation == _generation) _rebuild();
    });
  }

  /// Starts over for a new page size, style or page set: drops the sheets
  /// and captures (or uploads) every page again.
  void _rebuild() {
    _book.removeAll();
    _sheets.clear();
    _textures = List.filled(_sheetCount, null);
    _blankBack = null;
    if (_ready) setState(() => _ready = false);
    if (_live) {
      _resetPages();
      _schedulePump();
    } else {
      unawaited(_uploadImages(_generation));
    }
  }

  // ── snapshots ───────────────────────────────────────────────────────

  void _onInvalidate(int? page) {
    final tracker = _tracker;
    if (tracker == null) return;
    if (page == null) {
      tracker.markAllDirty(_now);
    } else if (page >= 0 && page < widget._sideCount) {
      tracker.markDirty(_sheetOf(page), _now);
    }
    _schedulePump();
  }

  /// A page repainted or scrolled: its snapshot may be stale.
  void _pageChanged(int page) {
    _tracker?.markDirty(_sheetOf(page), _now);
    _schedulePump();
  }

  void _schedulePump() {
    if (_pumping || !_live || _flat) return;
    scheduleMicrotask(_pump);
  }

  /// Whether the reader can see [sheet] while the book turns: a sheet in
  /// the air, the top of a pile, or the one under a top that is lifted.
  bool _inView(int sheet) {
    final c = _controller;
    if (c.isActive(sheet)) return true;
    if (_single && sheet < c.page) return false;
    final depth = c.pileDepth(sheet);
    if (depth == 0) return true;
    return depth == 1 && c.isActive(sheet < c.page ? sheet + 1 : sheet - 1);
  }

  List<int> _sidesOf(int sheet) => _single
      ? [sheet]
      : [2 * sheet, if (2 * sheet + 1 < widget._sideCount) 2 * sheet + 1];

  int? _stampOf(int page) {
    final object = _keys[page].currentContext?.findRenderObject();
    return object is RenderSnapshotBoundary ? object.contentStamp : null;
  }

  /// Marks the [sheets] stale whose pages no longer show what their
  /// snapshots do. A page repainting reports itself; this also finds what
  /// changes without that, such as an animation with a layer of its own.
  void _noteChanges(Iterable<int> sheets) {
    final tracker = _tracker!;
    var changed = false;
    for (final sheet in sheets) {
      final stale = _sidesOf(sheet).any((page) {
        final stamp = _stampOf(page);
        return stamp == null || stamp != _stamps[page];
      });
      if (!stale) continue;
      tracker.markDirty(sheet, _now);
      changed = true;
    }
    if (changed) _schedulePump();
  }

  /// While the book turns, looks after every frame for sheets in view whose
  /// pages changed, so their textures follow the pages. It only rides on
  /// frames something else asked for: with nothing moving, nothing changes.
  void _watch() {
    if (_watching) return;
    _watching = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      if (!mounted || !_interacting || _tracker == null) return;
      _noteChanges([
        for (var sheet = 0; sheet < _sheetCount; sheet++)
          if (_inView(sheet)) sheet,
      ]);
      _watch();
    });
  }

  Future<void> _pump() async {
    if (_pumping || !mounted || !_live) return;
    _pumping = true;
    try {
      while (mounted && _camera != null) {
        final tracker = _tracker!;
        final generation = _generation;
        // Background captures wait until the book rests and the page is
        // quiet. While it turns, only the sheets the reader sees (and the
        // urgent ones) are captured, right away and the longest waiting
        // first, so their textures keep up with pages that move.
        final resting = !_ready || !_busy;
        final order = resting
            ? _captureOrder()
            : ([
                for (var s = 0; s < _sheetCount; s++)
                  if (_urgent.contains(s) || _inView(s)) s,
              ]..sort((a, b) => _shotAt[a].compareTo(_shotAt[b])));
        final sheet = tracker.take(
          order,
          _now,
          urgent: _ready && resting ? _urgent : order.toSet(),
        );
        if (sheet == null) {
          if (!tracker.allClean) {
            _pumpTimer?.cancel();
            _pumpTimer = Timer(
              Duration(milliseconds: (tracker.quietSeconds * 1000).ceil() + 20),
              _schedulePump,
            );
          }
          break;
        }
        final ok = await _capture(sheet, generation);
        if (generation != _generation) continue;
        tracker.finish(sheet, ok: ok);
        // A failed urgent capture still lets the turn go ahead (on the old
        // snapshot) rather than hold it up.
        if (_urgent.remove(sheet)) _grabbed.add(sheet);
        if (!_ready && tracker.allClean) _buildSheets();
        _updateLive();
      }
    } finally {
      _pumping = false;
    }
  }

  Future<bool> _capture(int sheet, int generation) async {
    try {
      // Let the pages lay out and paint first.
      await SchedulerBinding.instance.endOfFrame;
      if (!mounted || generation != _generation) return false;
      final frontPage = _single ? sheet : 2 * sheet;
      final backPage = _single || 2 * sheet + 1 >= widget._sideCount
          ? null
          : 2 * sheet + 1;
      final stamps = [for (final page in _sidesOf(sheet)) _stampOf(page)];
      final front = await _snapshot(frontPage);
      if (front == null) return false;
      final back = backPage == null ? null : await _snapshot(backPage);
      final textures = await _sheetTextures(front, back);
      if (!mounted || generation != _generation) return false;
      _setTextures(sheet, textures);
      final sides = _sidesOf(sheet);
      for (var i = 0; i < sides.length; i++) {
        _stamps[sides[i]] = stamps[i];
      }
      _shotAt[sheet] = _now;
      return true;
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'flutter_paper_flip',
          context: ErrorDescription('capturing sheet $sheet'),
        ),
      );
      return false;
    }
  }

  Future<ui.Image?> _snapshot(int page) async {
    final object = _keys[page].currentContext?.findRenderObject();
    if (object is! RenderRepaintBoundary || !object.attached) return null;
    return snapshotBoundary(object, _density);
  }

  /// Textures for a sheet from its printed sides; disposes the images.
  Future<(TextureSource, TextureSource)> _sheetTextures(
    ui.Image front,
    ui.Image? back,
  ) async {
    final style = widget.style;
    final opaque = !style._rounded;
    if (_single) {
      // No mip chain: building one takes several frames' worth of time,
      // and a page is drawn about as large as its snapshot.
      final texture =
          _wrap(front) ??
          await Texture2D.fromImage(
            front,
            opaque: opaque,
            sampling: TextureSampling.data,
          );
      front.dispose();
      return (texture, _blankBack ??= await _paperBack());
    }
    final scale = front.width / _camera!.pageSize.width;
    final backSide =
        back ??
        paperSide(
          front.width,
          front.height,
          style.paperColor,
          radius: mirrorRadius(style.borderRadius) * scale,
        );
    final (f, b) = composeSheetSides(
      front,
      backSide,
      showThrough: style.showThrough,
    );
    front.dispose();
    backSide.dispose();
    final textures = (
      await Texture2D.fromImage(f, opaque: opaque),
      await Texture2D.fromImage(b, opaque: opaque),
    );
    f.dispose();
    b.dispose();
    return textures;
  }

  /// [image]'s own GPU texture as a page texture, with no copy, or null
  /// where that is not known to be safe.
  ///
  /// flutter_scene wraps images itself only on engines that report compute
  /// support (Flutter 3.52), its way to rule out OpenGL ES, where a wrapped
  /// image leaks. Apple platforms draw with Metal alone, so the same engine
  /// call is safe there on older engines too. The texture is premultiplied:
  /// it agrees with a read back one wherever the page is opaque, and a
  /// rounded corner's edge is cut by the alpha mask either way.
  static TextureSource? _wrap(ui.Image image) {
    if (defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS) {
      return null;
    }
    try {
      return GpuTextureSource(
        gpu.adoptBackendTexture(fg.Texture.fromImage(fg.gpuContext, image)),
        sampler: TextureSampling.data.toSamplerOptions(),
      );
    } on Exception {
      return null;
    }
  }

  /// The shared blank back of single-layout sheets: flat colour, so a small
  /// texture does.
  Future<Texture2D> _paperBack() async {
    final style = widget.style;
    final size = _camera!.pageSize;
    const width = 256;
    final height = (width * size.height / size.width).round();
    final image = paperSide(
      width,
      height,
      style.paperColor,
      radius: mirrorRadius(style.borderRadius) * (width / size.width),
    );
    final texture = await Texture2D.fromImage(image, opaque: !style._rounded);
    image.dispose();
    return texture;
  }

  void _setTextures(int sheet, (TextureSource, TextureSource) textures) {
    _textures[sheet] = textures;
    if (sheet < _sheets.length) {
      _sheets[sheet].frontMaterial.baseColorTexture = textures.$1;
      _sheets[sheet].backMaterial.baseColorTexture = textures.$2;
      if (_view.isAttached) _view.requestFrame();
    }
  }

  Future<void> _uploadImages(int generation) async {
    try {
      await Scene.initializeStaticResources();
      final images = widget.images!;
      final style = widget.style;
      final count = _sheetCount;
      for (var i = 0; i < count; i++) {
        ui.Image side(int page) {
          final image = images[page];
          if (!style._rounded) return image.clone();
          final scale = image.width / _camera!.pageSize.width;
          final r = (!_single && page.isOdd)
              ? mirrorRadius(style.borderRadius)
              : style.borderRadius;
          return roundCorners(image, r * scale);
        }

        final front = side(_single ? i : 2 * i);
        final back = _single || 2 * i + 1 >= images.length
            ? null
            : side(2 * i + 1);
        final textures = await _sheetTextures(front, back);
        if (!mounted || generation != _generation) return;
        _textures[i] = textures;
      }
      _buildSheets();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'flutter_paper_flip',
        ),
      );
      if (mounted) setState(() => _error = error);
    }
  }

  // ── scene ───────────────────────────────────────────────────────────

  void _light() {
    if (_lit) return;
    _lit = true;
    _lightScene(_scene, widget.style);
    _scene.add(_book);
  }

  void _buildSheets() {
    if (!mounted || _textures.any((t) => t == null)) return;
    _light();
    for (var i = 0; i < _textures.length; i++) {
      final sheet = _newSheet(
        widget.style,
        i,
        _textures[i]!,
        segmentsX: widget.segmentsX,
        segmentsY: widget.segmentsY,
        aspect: _controller.pageAspect,
      );
      _book.add(sheet.node);
      _sheets.add(sheet);
    }
    _syncScene();
    setState(() => _ready = true);
    _updateLive();
  }

  /// Pushes the controller state into the scene graph.
  void _syncScene() {
    final c = _controller;
    final camera = _camera;
    if (camera == null) return;
    final spine = camera.spineWorld;
    _book.position = vm.Vector3(spine.dx + c.offsetX, spine.dy, 0);
    for (var i = 0; i < _sheets.length; i++) {
      final s = _sheets[i];
      final pose = c.poseOf(i);
      if (pose.curl != s.last) {
        s.last = pose.curl;
        s.grid.deform(pose.curl);
        s.front
          ..updatePositions(s.grid.positions)
          ..updateNormals(s.grid.frontNormals);
        s.back
          ..updatePositions(s.grid.positions)
          ..updateNormals(s.grid.backNormals);
      }
      if (pose.z != s.lastZ) {
        s.lastZ = pose.z;
        s.node.position = vm.Vector3(0, 0, pose.z);
      }
      // Sheets buried in a pile are hidden by the ones above: only the top
      // two of each pile and moving sheets are drawn. A single-page book
      // shows no left pile at all. Sheets that rest flat cover the one below
      // exactly, so that one is drawn only while the top is off the pile,
      // and only sheets off their pile throw shadows.
      final depth = c.pileDepth(i);
      final active = c.isActive(i);
      final exact = c.flatAtRest;
      final visible =
          active ||
          (!(_single && i < c.page) &&
              (depth == 0 ||
                  (depth == 1 &&
                      (!exact || c.isRaised(i < c.page ? i + 1 : i - 1)))));
      if (s.node.visible != visible) s.node.visible = visible;
      final mode = visible && (!exact || c.isRaised(i))
          ? ShadowCastingMode.doubleSided
          : ShadowCastingMode.off;
      if (s.frontNode.shadowCastingMode != mode) {
        s.frontNode.shadowCastingMode = mode;
      }
      // Nearest first: the sheets behind then fail the depth test before
      // they are shaded, which the renderer's own order does not ensure.
      final order = (active ? -1.0 : 0.0) - pose.z;
      if (s.frontNode.renderOrder != order) {
        s.frontNode.renderOrder = order;
        s.backNode.renderOrder = order;
      }
    }
  }

  // SceneView's own delta is 0 on every frame of an on-demand wake, so time
  // the controller with a stopwatch instead.
  void _onTick(Duration elapsed, double _) {
    if (!_ready) return;
    final now = _clock.elapsedMicroseconds;
    var dt = _lastTickMicros < 0 ? 0.0 : (now - _lastTickMicros) / 1e6;
    _lastTickMicros = now;
    // Waking from idle: advance one nominal frame, not the idle time.
    if (dt > 0.1) dt = 1 / 60;
    final moving = _controller.tick(dt);
    _syncScene();
    if (!moving && _animating) setState(() => _animating = false);
    _updateLive();
  }

  /// Stands in for the scene view's tick while the book is flat.
  void _onFlatTick(Duration elapsed) {
    final dt = (elapsed - _flatLast).inMicroseconds / 1e6;
    _flatLast = elapsed;
    if (!_controller.tick(dt)) _flatTicker?.stop();
    if (_controller.offsetX != _flatOffsetX) {
      setState(() => _flatOffsetX = _controller.offsetX);
    }
    _updateLive();
  }

  // ── live pages ──────────────────────────────────────────────────────

  bool get _busy => !_controller.isResting;

  /// Shows the live pages while the book rests, and keeps them up while a
  /// turn waits for a fresh snapshot of them.
  void _updateLive() {
    if (!mounted) return;
    if (_flat) {
      if (_livePage != _controller.page) {
        setState(() => _livePage = _controller.page);
      }
      if (_live) _tick(_nearPages());
      return;
    }
    if (!_live) return;
    final tracker = _tracker!;
    final busy = _ready && _busy;
    // A page that never stops repainting (say, an animation) is never clean:
    // one capture taken for this interaction is fresh enough. Nor does a
    // page that changes once the turn began bring the live pages back: the
    // snapshot the turn began with stays until the book rests.
    bool fresh(int sheet) => tracker.isClean(sheet) || _grabbed.contains(sheet);
    if (!busy) {
      _interacting = false;
      _grabbed.clear();
    } else if (!_interacting) {
      _interacting = true;
      // Capture what the reader is about to see first: the pages in view and
      // the ones a turn reveals.
      final p = _livePage;
      final sheets = {
        for (final page in [
          ..._pagesAt(p),
          ..._pagesAt(p - 1),
          ..._pagesAt(p + 1),
        ])
          _sheetOf(page),
      };
      _noteChanges(sheets);
      for (final sheet in sheets) {
        if (fresh(sheet)) {
          _grabbed.add(sheet);
        } else {
          _urgent.add(sheet);
        }
      }
      _schedulePump();
      _watch();
    }
    final ready = _pagesAt(_livePage).map(_sheetOf).every(fresh);
    _tick(
      busy
          ? {
              for (var sheet = 0; sheet < _sheetCount; sheet++)
                if (_inView(sheet)) ..._sidesOf(sheet),
            }
          : _nearPages(),
    );
    final show = !busy || !ready;
    if (show == _showLive) return;
    final turned = show && _livePage != _controller.page;
    setState(() {
      _showLive = show;
      if (show) _livePage = _controller.page;
    });
    if (show) {
      // New pages fade in from nothing; the same ones resume their fade.
      _fade.forward(from: turned ? 0 : null);
      _schedulePump();
    } else {
      _fade.reverse();
    }
  }

  Set<int> _nearPages() => {
    for (final turns in const [-2, -1, 0, 1, 2])
      ..._pagesAt(_controller.page + turns),
  };

  void _tick(Set<int> pages) {
    if (!setEquals(pages, _ticking)) setState(() => _ticking = pages);
  }

  Widget _host(int i, BookCamera camera, bool shown) {
    final interactive = shown && _showLive;
    final size = camera.pageSize;
    var rect = Rect.fromLTWH(-size.width - 100, 0, size.width, size.height);
    var scale = 1.0;
    if (shown) {
      rect = camera.project(
        _bookRectOf(i),
        offsetX: _controller.offsetX,
        z: _flat ? 0 : _controller.poseOf(_sheetOf(i)).z,
      );
      scale = rect.width / size.width;
    }
    return Positioned(
      key: ValueKey(i),
      left: rect.left,
      top: rect.top,
      width: size.width,
      height: size.height,
      child: Transform.scale(
        scale: scale,
        alignment: Alignment.topLeft,
        child: IgnorePointer(
          ignoring: !interactive,
          // Pages up to two turns away keep animating while the book rests:
          // their images load and their entrance animations end out of
          // sight, so a page is ready when a turn shows it. While it turns,
          // only the pages in view do, and their textures follow them.
          child: TickerMode(
            enabled: shown || _ticking.contains(i),
            child: FadeTransition(
              opacity: shown ? _fade : kAlwaysCompleteAnimation,
              child: SnapshotBoundary(
                key: _keys[i],
                onPaint: () => _pageChanged(i),
                child: NotificationListener<ScrollEndNotification>(
                  onNotification: (_) {
                    _pageChanged(i);
                    return false;
                  },
                  child: ClipRRect(
                    borderRadius: _radiusOf(i),
                    child: widget.pages![i],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Page [i] of an image book, drawn flat.
  Widget _flatImage(int i, BookCamera camera) => Positioned.fromRect(
    key: ValueKey(i),
    rect: camera.project(_bookRectOf(i), offsetX: _controller.offsetX),
    child: ClipRRect(
      borderRadius: _radiusOf(i),
      child: RawImage(image: widget.images![i], fit: BoxFit.fill),
    ),
  );

  // ── input ───────────────────────────────────────────────────────────

  Offset _toBook(Offset local) =>
      _camera!.toBook(local, offsetX: _controller.offsetX);

  bool _accepts(Offset local) =>
      (_ready || _flat) &&
      _camera != null &&
      _controller.contains(_toBook(local));

  void _dragStart(int pointer, Offset down, Offset local) {
    if (!_controller.pointerDown(pointer, down, _toBook(down))) return;
    _controller.pointerMove(
      pointer,
      local,
      _toBook(local),
      pixelsPerUnit: _camera!.pixelsPerUnit,
    );
    _wake();
  }

  void _dragUpdate(int pointer, Offset local) {
    _controller.pointerMove(
      pointer,
      local,
      _toBook(local),
      pixelsPerUnit: _camera!.pixelsPerUnit,
    );
    _wake();
  }

  void _hold(int pointer, Offset down, double heldFor) {
    if (_controller.pointerDown(
      pointer,
      down,
      _toBook(down),
      heldFor: heldFor,
    )) {
      _wake();
    }
  }

  void _tap(int pointer, Offset local) {
    if (_controller.pointerDown(pointer, local, _toBook(local))) {
      _controller.pointerUp(pointer);
      _wake();
    }
  }

  void _end(int pointer, bool cancel) {
    _controller.pointerUp(pointer, cancel: cancel);
    _wake();
  }

  void _hover(PointerHoverEvent e) {
    if (_camera == null || !(_ready || _flat)) return;
    _controller.hover(_toBook(e.localPosition));
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    if (_error != null) {
      return Center(child: Text('PaperBook failed: $_error'));
    }
    // Snapshots and the 3D render target share one density: rendering finer
    // than the snapshots adds memory and fill cost but no detail.
    _density =
        widget.pixelRatio ??
        math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        if (size.isEmpty || !size.isFinite) return const SizedBox.shrink();
        final camera = BookCamera(
          size,
          widget.pageRect ??
              BookCamera.defaultPageRect(size, widget.layout, _defaultAspect),
          layout: widget.layout,
        );
        _configure(camera);
        final view = _ready
            ? SceneView(
                _scene,
                controller: _view,
                renderMode: _animating
                    ? SceneRenderMode.continuous
                    : SceneRenderMode.onDemand,
                onTick: _onTick,
                pixelRatio: _density,
                camera: PerspectiveCamera(
                  position: vm.Vector3(0, 0, BookCamera.distance),
                  target: vm.Vector3.zero(),
                  fovRadiansY: camera.fovY,
                ),
              )
            : (widget.placeholder ??
                  (style.background.a >= 1
                      ? ColoredBox(color: style.background)
                      : const SizedBox.expand()));
        final shown = (_live || _flat) && (_showLive || !_fade.isDismissed)
            ? _pagesAt(_livePage)
            : const <int>[];
        Widget book = RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            BookGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<BookGestureRecognizer>(
                  () => BookGestureRecognizer(debugOwner: this),
                  (r) => r
                    ..pressToTurn = widget.pressToTurn
                    ..accepts = _accepts
                    ..onDragStart = _dragStart
                    ..onDragUpdate = _dragUpdate
                    ..onHold = _hold
                    ..onTap = _tap
                    ..onEnd = _end,
                ),
          },
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(child: view),
              if (_live)
                for (var i = 0; i < widget.pages!.length; i++)
                  _host(i, camera, shown.contains(i))
              else if (_flat)
                for (final i in shown) _flatImage(i, camera),
            ],
          ),
        );
        if (!_live) {
          book = MouseRegion(
            onExit: (_) {
              _controller.hover(null);
              _wake();
            },
            child: Listener(onPointerHover: _hover, child: book),
          );
        }
        return book;
      },
    );
  }
}
