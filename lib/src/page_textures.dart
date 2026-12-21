import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Composes the two printed sides of a sheet into the textures the sheet
/// samples: each side gets a faint, mirrored show-through of the other side
/// (ink seen through thin paper), baked once so the material stays a plain
/// physically based one. Transparent pixels of a side (rounded corners)
/// stay transparent.
///
/// Returns `(front, back)`; the caller owns the returned images.
(ui.Image, ui.Image) composeSheetSides(
  ui.Image front,
  ui.Image back, {
  double showThrough = 0.035,
}) {
  ui.Image bake(ui.Image side, ui.Image through) {
    final w = side.width, h = side.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final dst = Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
    final paint = Paint()..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(side, _bounds(side), dst, paint);
    if (showThrough > 0) {
      canvas.save();
      canvas.translate(w.toDouble(), 0);
      canvas.scale(-1, 1);
      // Modulate multiplies colour and alpha, so the side keeps its shape.
      canvas.saveLayer(dst, Paint()..blendMode = BlendMode.modulate);
      canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      canvas.drawImageRect(through, _bounds(through), dst, paint);
      // Fade the ink toward white: mix(1, ink, showThrough).
      canvas.drawRect(
        dst,
        Paint()..color = Color.fromRGBO(255, 255, 255, 1 - showThrough),
      );
      canvas.restore();
      canvas.restore();
    }
    return _finish(recorder, w, h);
  }

  return (bake(front, back), bake(back, front));
}

/// A blank sheet side of [color] with corners rounded by [radius] (in
/// pixels of the image).
ui.Image paperSide(
  int width,
  int height,
  Color color, {
  BorderRadius radius = BorderRadius.zero,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  canvas.drawRRect(radius.toRRect(rect), Paint()..color = color);
  return _finish(recorder, width, height);
}

/// [image] with its corners cut to [radius] (in pixels of the image).
ui.Image roundCorners(ui.Image image, BorderRadius radius) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = _bounds(image);
  canvas.clipRRect(radius.toRRect(rect));
  canvas.drawImage(image, Offset.zero, Paint());
  return _finish(recorder, image.width, image.height);
}

/// [radius] seen from the other side of the sheet (left and right swap).
BorderRadius mirrorRadius(BorderRadius radius) => BorderRadius.only(
  topLeft: radius.topRight,
  topRight: radius.topLeft,
  bottomLeft: radius.bottomRight,
  bottomRight: radius.bottomLeft,
);

Rect _bounds(ui.Image image) =>
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());

ui.Image _finish(ui.PictureRecorder recorder, int width, int height) {
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return image;
}

/// Shows [child] on the live page but leaves it out of the snapshot the page
/// turns with, so it does not ride on the sheet. For hints and other chrome
/// laid over a page, such as a scroll cue that keeps animating.
class PaperBookLiveOnly extends StatelessWidget {
  const PaperBookLiveOnly({super.key, this.child});

  final Widget? child;

  // The boundary keeps the child's repaints off the page: what the snapshot
  // leaves out must not make the page look changed.
  @override
  Widget build(BuildContext context) =>
      _LiveOnly(child: RepaintBoundary(child: child));
}

class _LiveOnly extends SingleChildRenderObjectWidget {
  const _LiveOnly({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLiveOnly();
}

class _RenderLiveOnly extends RenderProxyBox {
  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) {
      layer = null;
      return;
    }
    final own = (layer as _LiveOnlyLayer?) ?? _LiveOnlyLayer();
    layer = own;
    context.pushLayer(own, super.paint, offset);
  }
}

/// Skipped while a snapshot's scene is built. It is added to every scene
/// anew (never retained), so the screen and a snapshot each get their own.
class _LiveOnlyLayer extends ContainerLayer {
  static bool snapshotting = false;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (snapshotting) return;
    addChildrenToScene(builder);
  }
}

/// A picture of [boundary] without its [PaperBookLiveOnly] parts.
Future<ui.Image> snapshotBoundary(
  RenderRepaintBoundary boundary,
  double pixelRatio,
) {
  // toImage builds its scene before its first await, so the flag only has
  // to hold for the call itself.
  _LiveOnlyLayer.snapshotting = true;
  try {
    return boundary.toImage(pixelRatio: pixelRatio);
  } finally {
    _LiveOnlyLayer.snapshotting = false;
  }
}

/// A [RepaintBoundary] that reports each time it paints, so the book knows
/// the page's snapshot may be stale.
class SnapshotBoundary extends SingleChildRenderObjectWidget {
  const SnapshotBoundary({super.key, required this.onPaint, super.child});

  final VoidCallback onPaint;

  @override
  RenderSnapshotBoundary createRenderObject(BuildContext context) =>
      RenderSnapshotBoundary(onPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSnapshotBoundary renderObject,
  ) => renderObject.onPaint = onPaint;
}

class RenderSnapshotBoundary extends RenderRepaintBoundary {
  RenderSnapshotBoundary(this.onPaint);

  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPaint();
  }

  /// Identifies what a snapshot would show. It differs once anything under
  /// this boundary has changed, also what changes without this boundary
  /// painting again: a boundary of its own that repaints, a layer that only
  /// moves or fades. Null while a texture or platform view is among them,
  /// whose frames arrive without any repaint.
  int? get contentStamp {
    var stamp = 0;
    final pending = <Layer?>[layer];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      if (node == null || node is _LiveOnlyLayer) continue;
      if (node is TextureLayer || node is PlatformViewLayer) return null;
      if (node is PictureLayer) {
        stamp = Object.hash(stamp, identityHashCode(node.picture));
        continue;
      }
      if (node is OffsetLayer) stamp = Object.hash(stamp, node.offset);
      if (node is OpacityLayer) stamp = Object.hash(stamp, node.alpha);
      if (node is TransformLayer) stamp = Object.hash(stamp, node.transform);
      if (node is ContainerLayer) {
        for (var c = node.firstChild; c != null; c = c.nextSibling) {
          pending.add(c);
        }
      }
    }
    return stamp;
  }
}
