import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'paper_curl.dart';

/// Front-facing perspective framing of an open book (two sheets side by
/// side, `x` in `[-1, 1]`) on the `z = 0` plane.
class BookCamera {
  /// Frames a view of [viewport] logical pixels. [fill] is the fraction of
  /// the view height the sheet height may take; [width] is the book width
  /// (with margins) that must fit horizontally.
  BookCamera(this.viewport, {this.fill = 0.8, this.width = 2.3})
      : assert(viewport.width > 0 && viewport.height > 0) {
    final aspect = viewport.width / viewport.height;
    viewHeight = math.max(kPageAspect / fill, width / aspect);
    fovY = 2 * math.atan(viewHeight / 2 / distance);
  }

  /// Camera distance from the book plane along `+z`.
  static const double distance = 3.1;

  final Size viewport;
  final double fill;
  final double width;

  /// World height visible at the book plane.
  late final double viewHeight;

  /// Vertical field of view, radians.
  late final double fovY;

  /// Logical pixels per book unit at the book plane.
  double get pixelsPerUnit => viewport.height / viewHeight;

  /// Book-plane point under the logical pixel [local], with the book
  /// shifted horizontally by [offsetX].
  Offset toBook(Offset local, {double offsetX = 0}) {
    final half = viewHeight / 2;
    final aspect = viewport.width / viewport.height;
    final nx = local.dx / viewport.width * 2 - 1;
    final ny = 1 - local.dy / viewport.height * 2;
    return Offset(nx * half * aspect - offsetX, ny * half);
  }
}
