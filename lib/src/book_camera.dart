import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'paper_book_controller.dart' show PaperBookLayout;

/// Front-facing perspective framing of the book plane `z = 0`, in which a
/// sheet is one unit wide.
///
/// [pageRect] is where the page (single layout) or both facing pages
/// (spread layout) lie at rest, in logical pixels of the [viewport]. The
/// spine sits on its left edge (single) or centre line (spread).
class BookCamera {
  BookCamera(this.viewport, this.pageRect, {required this.layout})
    : assert(viewport.width > 0 && viewport.height > 0),
      assert(pageRect.width > 0 && pageRect.height > 0);

  /// A centred [pageRect] for sheets of [aspect] (height / width) that
  /// leaves room around the book for the curl.
  static Rect defaultPageRect(
    Size viewport,
    PaperBookLayout layout,
    double aspect,
  ) {
    final single = layout == PaperBookLayout.single;
    // Fraction of the height a sheet may take, and the book width (in sheet
    // widths, margins included) that must fit across.
    final fill = single ? 0.86 : 0.8;
    final across = single ? 1.12 : 2.3;
    final unit = math.min(
      fill * viewport.height / aspect,
      viewport.width / across,
    );
    return Rect.fromCenter(
      center: viewport.center(Offset.zero),
      width: unit * (single ? 1 : 2),
      height: unit * aspect,
    );
  }

  /// Camera distance from the book plane along `+z`, in sheet widths.
  static const double distance = 3.1;

  final Size viewport;
  final Rect pageRect;
  final PaperBookLayout layout;

  bool get _single => layout == PaperBookLayout.single;

  /// Logical pixels per sheet width at the book plane.
  double get pixelsPerUnit => _single ? pageRect.width : pageRect.width / 2;

  /// Logical size of one page.
  Size get pageSize => Size(pixelsPerUnit, pageRect.height);

  /// Sheet height divided by sheet width.
  double get pageAspect => pageRect.height / pixelsPerUnit;

  /// Spine centre, in logical pixels.
  Offset get spine => _single ? pageRect.centerLeft : pageRect.center;

  /// Spine centre in world units relative to the view centre (`y` up).
  Offset get spineWorld => Offset(
    (spine.dx - viewport.width / 2) / pixelsPerUnit,
    (viewport.height / 2 - spine.dy) / pixelsPerUnit,
  );

  /// World height visible at the book plane.
  double get viewHeight => viewport.height / pixelsPerUnit;

  /// Vertical field of view, radians.
  double get fovY => 2 * math.atan(viewHeight / 2 / distance);

  /// Book-plane point under the logical pixel [local], with the book
  /// shifted horizontally by [offsetX] sheet widths.
  Offset toBook(Offset local, {double offsetX = 0}) => Offset(
    (local.dx - spine.dx) / pixelsPerUnit - offsetX,
    (spine.dy - local.dy) / pixelsPerUnit,
  );

  /// Logical-pixel rectangle covered by the flat book-space rectangle
  /// [book] (`y` up) lying at height [z] above the book plane, with the
  /// book shifted by [offsetX].
  Rect project(Rect book, {double offsetX = 0, double z = 0}) {
    final k = distance / (distance - z) * pixelsPerUnit;
    final cx = viewport.width / 2, cy = viewport.height / 2;
    final ox = spineWorld.dx + offsetX, oy = spineWorld.dy;
    return Rect.fromLTRB(
      cx + (ox + book.left) * k,
      cy - (oy + book.bottom) * k,
      cx + (ox + book.right) * k,
      cy - (oy + book.top) * k,
    );
  }
}
