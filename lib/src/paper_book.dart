import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'book_camera.dart';
import 'page_textures.dart';
import 'paper_book_controller.dart';
import 'paper_curl.dart';

/// Look of the paper, the light and the surface the book rests on.
@immutable
class PaperBookStyle {
  const PaperBookStyle({
    this.background = const Color(0xFFE4E7E1),
    this.paperRoughness = 0.5,
    this.paperMetallic = 0.17,
    this.lightIntensity = 2.8,
    this.ambient = 0.8,
    this.shadows = true,
    this.shadowStrength = 0.5,
    this.shadowSoftness = 0.25,
    this.shadowMapResolution = 1024,
    this.showThrough = 0.025,
    this.exposure = 1.0,
    this.renderScale = 1.0,
    this.antiAliasing = AntiAliasingMode.auto,
  });

  /// Colour of the surface under the book.
  final Color background;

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

  /// Strength of the mirrored ink seen through each sheet.
  final double showThrough;

  /// Scene exposure.
  final double exposure;

  /// Resolution of the 3D render target relative to the screen. Lower
  /// values save GPU memory and fill rate at the cost of sharpness.
  final double renderScale;

  /// Edge anti-aliasing of the 3D view. [AntiAliasingMode.msaa] keeps
  /// four samples per pixel in every render target.
  final AntiAliasingMode antiAliasing;
}

/// A book whose sheets curl softly when turned, rendered in 3D with
/// flutter_scene.
///
/// With [PaperBookLayout.spread] (the default, for tablets and desktops)
/// two pages show side by side: sheet `i` prints `pages[2 * i]` on its front
/// (seen on the right) and `pages[2 * i + 1]` on its back (seen on the left
/// once turned). With [PaperBookLayout.single] (phones) one page shows at a
/// time: sheet `i` prints `pages[i]` and has a blank back.
///
/// Drag a sheet to turn it, tap to turn one, hold to keep turning.
///
/// Requires Flutter GPU (see the package README).
class PaperBook extends StatefulWidget {
  /// A book whose pages are widgets, rasterized once at [pageSize] ×
  /// [pixelRatio] before the book appears.
  const PaperBook({
    super.key,
    required List<Widget> this.pages,
    this.controller,
    this.initialPage = 0,
    this.pageSize = const Size(320, 320 * kPageAspect),
    this.pixelRatio,
    this.style = const PaperBookStyle(),
    this.segmentsX = 64,
    this.segmentsY = 88,
    this.layout = PaperBookLayout.spread,
    this.placeholder,
    this.onPageChanged,
  }) : images = null;

  /// A book whose pages are already images (for example page screenshots).
  /// The widget does not take ownership of [images].
  const PaperBook.images({
    super.key,
    required List<ui.Image> this.images,
    this.controller,
    this.initialPage = 0,
    this.style = const PaperBookStyle(),
    this.segmentsX = 64,
    this.segmentsY = 88,
    this.layout = PaperBookLayout.spread,
    this.placeholder,
    this.onPageChanged,
  }) : pages = null,
       pageSize = Size.zero,
       pixelRatio = null;

  final List<Widget>? pages;
  final List<ui.Image>? images;

  /// Two pages side by side, or one page at a time.
  final PaperBookLayout layout;

  /// External controller; when null the widget owns one built from
  /// [initialPage]. Its `layout` must match [layout] and its `sheetCount`
  /// must be [sheetCountFor] the pages.
  final PaperBookController? controller;

  /// Sheets already turned when the book opens (ignored with [controller]).
  final int initialPage;

  /// Logical size each page widget is laid out at.
  final Size pageSize;

  /// Pixel density of the page textures and of the 3D render target;
  /// defaults to the device pixel ratio capped at 2. Raise it for sharper
  /// small text at the cost of GPU memory (both scale with its square).
  final double? pixelRatio;

  final PaperBookStyle style;

  /// Sheet mesh subdivision.
  final int segmentsX, segmentsY;

  /// Shown while pages are rasterized and textures upload.
  final Widget? placeholder;

  /// Called with the number of turned sheets after each turn.
  final ValueChanged<int>? onPageChanged;

  int get _sideCount => pages?.length ?? images!.length;

  /// Number of sheets [pageCount] pages make in [layout].
  static int sheetCountFor(int pageCount, PaperBookLayout layout) =>
      layout == PaperBookLayout.single ? pageCount : (pageCount + 1) ~/ 2;

  @override
  State<PaperBook> createState() => _PaperBookState();
}

class _SheetRender {
  _SheetRender(
    this.grid,
    this.front,
    this.back,
    this.node,
    this.frontNode,
    this.backNode,
  );
  final PaperGrid grid;
  final MeshGeometry front, back;
  final Node node, frontNode, backNode;
  CurlParams? last;
  double lastZ = double.nan;
}

class _PaperBookState extends State<PaperBook> {
  late PaperBookController _controller;
  bool _ownsController = false;
  final SceneViewController _view = SceneViewController();
  final Scene _scene = Scene();
  final Node _book = Node(name: 'book');
  final List<_SheetRender> _sheets = [];
  bool _ready = false;
  Object? _error;
  BookCamera? _camera;
  int _lastPage = -1;

  @override
  void initState() {
    super.initState();
    _bindController();
    if (widget.images != null) {
      unawaited(_build(widget.images!, owned: false));
    }
  }

  void _bindController() {
    final sheets = PaperBook.sheetCountFor(widget._sideCount, widget.layout);
    if (widget.controller != null) {
      _controller = widget.controller!;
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
    _lastPage = _controller.page;
    _controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(PaperBook oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _controller.removeListener(_onControllerChanged);
      if (_ownsController) _controller.dispose();
      _ownsController = false;
      _bindController();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (_controller.page != _lastPage) {
      _lastPage = _controller.page;
      widget.onPageChanged?.call(_lastPage);
    }
    _wake();
  }

  /// Renders continuously while anything moves, on demand otherwise.
  /// (An on-demand wake only renders a few settle frames, and requesting
  /// more from inside `onTick` does not extend it.)
  bool _animating = false;

  void _wake() {
    if (!_animating && mounted && _ready) setState(() => _animating = true);
    if (_view.isAttached) _view.requestFrame();
  }

  Future<void> _build(List<ui.Image> sides, {required bool owned}) async {
    try {
      await Scene.initializeStaticResources();
      final style = widget.style;
      final single = widget.layout == PaperBookLayout.single;
      final count = PaperBook.sheetCountFor(sides.length, widget.layout);
      final textures = <(Texture2D, Texture2D)>[];
      if (single) {
        // Every back is blank paper, so the sheets share one tiny texture
        // and the fronts need no show-through pass.
        final blank = blankSide(4, 4, const Color(0xFFFBF9F4));
        final back = await Texture2D.fromImage(blank, opaque: true);
        blank.dispose();
        for (var i = 0; i < count; i++) {
          textures.add((
            await Texture2D.fromImage(sides[i], opaque: true),
            back,
          ));
        }
      } else {
        for (var i = 0; i < count; i++) {
          final front = sides[2 * i];
          final hasBack = 2 * i + 1 < sides.length;
          final back = hasBack
              ? sides[2 * i + 1]
              : blankSide(front.width, front.height, const Color(0xFFFBF9F4));
          final (f, b) = composeSheetSides(
            front,
            back,
            showThrough: style.showThrough,
          );
          if (!hasBack) back.dispose();
          textures.add((
            await Texture2D.fromImage(f, opaque: true),
            await Texture2D.fromImage(b, opaque: true),
          ));
          f.dispose();
          b.dispose();
        }
      }
      if (owned) {
        for (final s in sides) {
          s.dispose();
        }
      }
      if (!mounted) return;
      _setUpScene(textures);
      setState(() => _ready = true);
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

  void _setUpScene(List<(Texture2D, Texture2D)> textures) {
    final style = widget.style;
    _scene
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
        shadowSoftness: style.shadowSoftness,
        shadowDepthBias: 0.02,
        shadowNormalBias: 0.02,
      );

    final floorMaterial = PhysicallyBasedMaterial()
      ..setBaseColor(style.background.toRgba())
      ..metallicFactor = 0
      ..roughnessFactor = 1;
    final floor =
        Node(
            name: 'floor',
            mesh: Mesh(PlaneGeometry(width: 14, depth: 14), floorMaterial),
          )
          ..rotation = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), math.pi / 2)
          ..position = vm.Vector3(0, 0, -0.05)
          ..shadowCastingMode = ShadowCastingMode.off;
    _scene.add(floor);
    _scene.add(_book);

    for (var i = 0; i < textures.length; i++) {
      final grid = PaperGrid(
        segmentsX: widget.segmentsX,
        segmentsY: widget.segmentsY,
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
      PhysicallyBasedMaterial paper(Texture2D t) =>
          PhysicallyBasedMaterial(baseColorTexture: t)
            ..metallicFactor = style.paperMetallic
            ..roughnessFactor = style.paperRoughness;
      final frontNode = Node(
        name: 'sheet$i.front',
        mesh: Mesh(front, paper(textures[i].$1)),
      )..frustumCulled = false;
      final backNode =
          Node(name: 'sheet$i.back', mesh: Mesh(back, paper(textures[i].$2)))
            ..frustumCulled = false
            ..shadowCastingMode = ShadowCastingMode.off;
      final node = Node(name: 'sheet$i')
        ..add(frontNode)
        ..add(backNode);
      _book.add(node);
      _sheets.add(_SheetRender(grid, front, back, node, frontNode, backNode));
    }
    _syncScene();
  }

  /// Pushes the controller state into the scene graph.
  void _syncScene() {
    final c = _controller;
    _book.position = vm.Vector3(c.offsetX, 0, 0);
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
      // two of each pile and moving sheets are drawn and throw shadows.
      final visible = c.isActive(i) || c.pileDepth(i) < 2;
      if (s.node.visible != visible) s.node.visible = visible;
      final mode = visible
          ? ShadowCastingMode.doubleSided
          : ShadowCastingMode.off;
      if (s.frontNode.shadowCastingMode != mode) {
        s.frontNode.shadowCastingMode = mode;
      }
    }
  }

  // SceneView's own delta is 0 on every frame of an on-demand wake, so time
  // the controller with a stopwatch instead.
  final Stopwatch _clock = Stopwatch()..start();
  int _lastTickMicros = -1;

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
  }

  // ── input ────────────────────────────────────────────────────────────

  Offset _toBook(Offset local) =>
      _camera!.toBook(local, offsetX: _controller.offsetX);

  void _down(PointerDownEvent e) {
    if (_camera == null || !_ready) return;
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryMouseButton) {
      return;
    }
    if (_controller.pointerDown(
      e.pointer,
      e.localPosition,
      _toBook(e.localPosition),
    )) {
      _wake();
    }
  }

  void _move(PointerMoveEvent e) {
    if (_camera == null) return;
    _controller.pointerMove(
      e.pointer,
      e.localPosition,
      _toBook(e.localPosition),
      pixelsPerUnit: _camera!.pixelsPerUnit,
    );
    _wake();
  }

  void _up(PointerEvent e) {
    _controller.pointerUp(e.pointer, cancel: e is PointerCancelEvent);
    _wake();
  }

  void _hover(PointerHoverEvent e) {
    if (_camera == null) return;
    _controller.hover(_toBook(e.localPosition));
    _wake();
  }

  @override
  Widget build(BuildContext context) {
    final placeholder =
        widget.placeholder ?? ColoredBox(color: widget.style.background);
    if (_error != null) {
      return ColoredBox(
        color: widget.style.background,
        child: Center(child: Text('PaperBook failed: $_error')),
      );
    }
    // Page textures and the 3D render target share one density: rendering
    // finer than the textures adds memory and fill cost but no detail.
    final density =
        widget.pixelRatio ??
        math.min(MediaQuery.devicePixelRatioOf(context), 2.0);
    if (!_ready) {
      if (widget.pages != null) {
        return PageRasterizer(
          pages: widget.pages!,
          logicalSize: widget.pageSize,
          pixelRatio: density,
          cover: placeholder,
          onCaptured: (images) => _build(images, owned: true),
          onError: (error, stack) => setState(() => _error = error),
        );
      }
      return placeholder;
    }
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final camera = _camera = size.isEmpty
            ? null
            : (widget.layout == PaperBookLayout.single
                  ? BookCamera(size, fill: 0.86, width: 1.12)
                  : BookCamera(size));
        if (camera == null) return const SizedBox.shrink();
        return MouseRegion(
          onExit: (_) {
            _controller.hover(null);
            _wake();
          },
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            onPointerHover: _hover,
            child: SceneView(
              _scene,
              controller: _view,
              renderMode: _animating
                  ? SceneRenderMode.continuous
                  : SceneRenderMode.onDemand,
              onTick: _onTick,
              pixelRatio: density,
              camera: PerspectiveCamera(
                position: vm.Vector3(0, 0, BookCamera.distance),
                target: vm.Vector3.zero(),
                fovRadiansY: camera.fovY,
              ),
            ),
          ),
        );
      },
    );
  }
}
