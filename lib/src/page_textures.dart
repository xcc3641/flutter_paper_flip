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
}
