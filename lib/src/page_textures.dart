import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Composes the two printed sides of a sheet into the textures the sheet
/// samples: each side gets a faint, mirrored show-through of the other side
/// (ink seen through thin paper), baked once so the material stays a plain
/// physically based one.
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
    canvas.drawImageRect(
      side,
      Rect.fromLTWH(0, 0, side.width.toDouble(), side.height.toDouble()),
      dst,
      paint,
    );
    if (showThrough > 0) {
      canvas.save();
      canvas.translate(w.toDouble(), 0);
      canvas.scale(-1, 1);
      canvas.saveLayer(dst, Paint()..blendMode = BlendMode.multiply);
      canvas.drawImageRect(
        through,
        Rect.fromLTWH(
          0,
          0,
          through.width.toDouble(),
          through.height.toDouble(),
        ),
        dst,
        paint,
      );
      // Fade the multiply toward white: mix(1, ink, showThrough).
      canvas.drawRect(
        dst,
        Paint()
          ..color = Color.fromRGBO(255, 255, 255, 1 - showThrough)
          ..blendMode = BlendMode.srcOver,
      );
      canvas.restore();
      canvas.restore();
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(w, h);
    picture.dispose();
    return image;
  }

  return (bake(front, back), bake(back, front));
}

/// A blank sheet side, used for the back of an odd last page.
ui.Image blankSide(int width, int height, Color color) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return image;
}

/// Lays out [pages] at [logicalSize] inside the live tree (so they inherit
/// [Directionality], [MediaQuery], theme and fonts), paints them under
/// [cover], and captures each with [RenderRepaintBoundary.toImage] once
/// painted.
///
/// The pages must paint to be captured, which is why they sit under an
/// opaque cover instead of inside an `Offstage` or a zero `Opacity` (both
/// skip painting). Approach after `book_page_flip`'s widget rasterizer (MIT).
class PageRasterizer extends StatefulWidget {
  const PageRasterizer({
    super.key,
    required this.pages,
    required this.logicalSize,
    required this.pixelRatio,
    required this.onCaptured,
    this.onError,
    this.cover = const SizedBox.expand(),
  });

  final List<Widget> pages;
  final Size logicalSize;
  final double pixelRatio;

  /// Receives the images in page order; the receiver owns them.
  final ValueChanged<List<ui.Image>> onCaptured;
  final void Function(Object error, StackTrace stack)? onError;
  final Widget cover;

  @override
  State<PageRasterizer> createState() => _PageRasterizerState();
}

class _PageRasterizerState extends State<PageRasterizer> {
  late final List<GlobalKey> _keys = List.generate(
    widget.pages.length,
    (_) => GlobalKey(),
  );
  bool _done = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
  }

  Future<void> _capture([int attempt = 0]) async {
    if (_done || !mounted) return;
    final boundaries = <RenderRepaintBoundary>[];
    for (final key in _keys) {
      final object = key.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary) {
        if (attempt < 10) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _capture(attempt + 1),
          );
          WidgetsBinding.instance.scheduleFrame();
        }
        return;
      }
      boundaries.add(object);
    }
    final images = <ui.Image>[];
    try {
      for (final boundary in boundaries) {
        images.add(await boundary.toImage(pixelRatio: widget.pixelRatio));
      }
    } catch (error, stack) {
      for (final image in images) {
        image.dispose();
      }
      if (widget.onError != null) {
        widget.onError!(error, stack);
        return;
      }
      rethrow;
    }
    if (!mounted) {
      for (final image in images) {
        image.dispose();
      }
      return;
    }
    _done = true;
    widget.onCaptured(images);
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.logicalSize;
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.pages.length; i++)
          Positioned(
            left: 0,
            top: 0,
            width: size.width,
            height: size.height,
            child: RepaintBoundary(key: _keys[i], child: widget.pages[i]),
          ),
        widget.cover,
      ],
    );
  }
}
