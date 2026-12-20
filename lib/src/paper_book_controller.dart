// Interaction and animation logic ported from zjy365/threejs-page-flip
// `src/book.js` (MIT License, Copyright (c) 2026 zjy365). See NOTICE.

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

import 'paper_curl.dart';

double _clamp(double v, double lo, double hi) =>
    v < lo ? lo : (v > hi ? hi : v);

/// Smoothstep on `[0, 1]`.
double smooth01(double t) {
  t = _clamp(t, 0, 1);
  return t * t * (3 - 2 * t);
}

/// Frame-rate independent exponential approach of [a] toward [b].
double damp(double a, double b, double dt, double seconds) =>
    a + (b - a) * (1 - math.exp(-dt / seconds));

/// Release curve: cubic Hermite from 0 to 1 whose start slope is [launch]
/// and end slope is 0, so the drag velocity carries into the release and the
/// sheet lands exactly with no end-frame snap.
double releaseCurve(double t, double launch) {
  t = _clamp(t, 0, 1);
  return (t * t * t - 2 * t * t + t) * launch + smooth01(t);
}

/// Mutable animation state of one sheet.
class SheetState {
  SheetState(this.progress);

  /// 0 = lying on the right pile, 1 = lying on the left pile.
  double progress;
  double angle = 0, angleTarget = 0;
  double arc = 0, arcTarget = 0;
  double direction = 1, directionTarget = 1;
}

/// Deformation of a sheet for one frame: curl parameters plus a tiny `z`
/// offset that keeps the piles ordered.
@immutable
class SheetPose {
  const SheetPose(this.curl, this.z);
  final CurlParams curl;
  final double z;
}

/// Maps a sheet's animation state to its [SheetPose].
///
/// [index] is the sheet index and [count] the number of sheets; they set the
/// spine lift (sheets on top of a pile lift more) and the pile `z` order.
SheetPose sheetPose(SheetState s, int index, int count) {
  final p = s.progress;
  final cos = math.cos(s.angle), sin = math.sin(s.angle);
  final curlLength = 1 - kHalfPageHeight * math.sin(s.angle.abs());
  final curlStart = 1 - curlLength;
  final bend = math.sin(p * math.pi) * math.pi * s.arc;
  final edgeDistance = math.max(
    0.0,
    cos + sin * (kHalfPageHeight * sin.sign) - curlStart,
  );
  final cornerAngle = edgeDistance / curlLength * bend;
  final versine = cornerAngle.abs() < 0.0001
      ? 0.0
      : (1 - math.cos(cornerAngle)) / cornerAngle;
  final rotation = p * math.pi + s.direction * edgeDistance * versine * 0.5;
  final top = count <= 1 ? 1.0 : (count - 1 - index) / (count - 1);
  final bottom = count <= 1 ? 1.0 : index / (count - 1);
  final lift = 0.31 + 0.69 * (top + (bottom - top) * p);
  final order = (count - 1 - index) + ((index) - (count - 1 - index)) * p;
  return SheetPose(
    CurlParams(
      progress: p,
      bend: bend,
      direction: s.direction,
      lift: lift,
      foldCos: cos,
      foldSin: sin,
      curlStart: curlStart,
      curlLength: curlLength,
      rotationCos: math.cos(rotation),
      rotationSin: math.sin(rotation),
    ),
    order * kSheetSpacing,
  );
}

/// Book-space distance between two stacked sheets.
const double kSheetSpacing = 0.0006;

class _Animation {
  _Animation(this.from, this.to, this.duration, this.launch);
  final double from, to, duration, launch;
  double elapsed = 0;
}

class _Gesture {
  _Gesture({
    required this.pointer,
    required this.index,
    required this.forward,
    required this.start,
    required this.startBook,
    required this.base,
  }) : target = base;

  final int pointer;

  /// Sheet being turned; -1 while a single-page press has not yet shown
  /// which way it goes.
  int index;
  bool forward;
  final Offset start;
  final Offset startBook;
  double base;
  double target;
  bool get decided => index >= 0;
  bool moved = false;
  bool held = false;
  double speed = 0;
  double holdCountdown = PaperBookController.holdDelay;
}

/// How a [PaperBookController] lays out its sheets.
enum PaperBookLayout {
  /// Two pages side by side (tablets, desktops): sheets are printed on both
  /// sides, the left pile is visible, and the side pressed picks the sheet.
  spread,

  /// One page at a time (phones in portrait): each sheet is bound at the
  /// left spine and turns away to the left, off the view. Dragging left
  /// turns forward, dragging right pulls the previous sheet back; taps and
  /// holds on the left third of the page go back, elsewhere forward.
  single,
}

/// Drives a paper book: which sheets are turned, drags, releases, taps,
/// hold-to-repeat and hover lift.
///
/// Pure logic with no rendering; call [tick] once per frame and read
/// [sheets] / [poseOf] / [offsetX]. Pointer input is given in two spaces:
/// screen logical pixels (for drag distance and tap slop) and book space
/// (spine at `x = 0`, `y` up, sheet height [kPageAspect]).
class PaperBookController extends ChangeNotifier {
  /// Creates a controller for [sheetCount] sheets with [initialPage] sheets
  /// already turned to the left.
  PaperBookController({
    required this.sheetCount,
    int initialPage = 0,
    this.layout = PaperBookLayout.spread,
    this.curl = 0.83,
    this.speed = 1,
  }) : assert(sheetCount > 0),
       _page = initialPage.clamp(0, _maxPage(sheetCount, layout)),
       _initialPage = initialPage.clamp(0, _maxPage(sheetCount, layout)) {
    sheets = List.generate(
      sheetCount,
      (i) => SheetState(i < _page ? 1.0 : 0.0),
      growable: false,
    );
    offsetX = _targetOffsetX;
  }

  /// Seconds a still press must last before hold-to-repeat starts.
  static const double holdDelay = 0.23;

  /// Logical pixels a press may travel and still count as a tap.
  static const double tapSlop = 6;

  /// Release displacement (fraction of a turn) that commits a drag.
  static const double commitDistance = 0.18;

  /// Release speed (turns per second) that commits a drag.
  static const double commitSpeed = 0.7;

  final int sheetCount;
  final int _initialPage;

  /// Two-page spread or single page.
  final PaperBookLayout layout;

  bool get _single => layout == PaperBookLayout.single;

  static int _maxPage(int sheetCount, PaperBookLayout layout) =>
      layout == PaperBookLayout.single ? sheetCount - 1 : sheetCount;

  /// Largest [page]. A single page book keeps its last page in view, so it
  /// stops one sheet short; a spread can close on its back cover.
  int get maxPage => _maxPage(sheetCount, layout);

  /// In [PaperBookLayout.single], taps left of this book `x` go back.
  static const double backZone = 1 / 3;

  /// Curl strength; 0 turns the sheet as a stiff board.
  double curl;

  /// Animation speed multiplier.
  double speed;

  late final List<SheetState> sheets;
  final Map<int, _Animation> _animations = {};
  _Gesture? _gesture;
  int? _hover;
  int _page;

  /// Horizontal book offset that centres a closed book.
  double offsetX = 0;

  /// Number of sheets lying on the left pile.
  int get page => _page;

  /// Whether a pointer is currently dragging or holding a sheet.
  bool get isInteracting => _gesture != null;

  /// Whether anything still moves; when false the view may stop rendering.
  bool get isSettled => _settled;
  bool _settled = false;

  double get _targetOffsetX =>
      _single ? -0.5 : (_page == 0 ? -0.5 : (_page == sheetCount ? 0.5 : 0.0));

  /// Pose of sheet [index] for the current state.
  SheetPose poseOf(int index) => sheetPose(sheets[index], index, sheetCount);

  /// Distance of sheet [index] from the top of its pile (0 = top).
  int pileDepth(int index) => index < _page ? _page - 1 - index : index - _page;

  /// Whether sheet [index] is being animated or dragged right now.
  bool isActive(int index) =>
      _animations.containsKey(index) || _gesture?.index == index;

  void _setPage(int value) {
    if (value == _page) return;
    _page = value;
    _settled = false;
    notifyListeners();
  }

  void _curve(SheetState sheet, Offset point) {
    // Pulling the upper/lower corner changes the fold axis continuously.
    sheet.angleTarget = _clamp(
      -math.atan2(point.dy, point.dx.abs() + 0.15) * 0.48,
      -0.68,
      0.68,
    );
    sheet.arcTarget = curl * (0.94 + point.dy.abs() * 0.08);
  }

  /// Starts a press at [screen] / [book]. Returns false when the press
  /// misses the book or there is no sheet to turn on that side.
  bool pointerDown(int pointer, Offset screen, Offset book) {
    if (_gesture != null) return false;
    if (book.dy.abs() > kHalfPageHeight + 0.06) return false;
    if (_single) {
      if (book.dx < -0.06 || book.dx > 1.08) return false;
      _hover = null;
      _gesture = _Gesture(
        pointer: pointer,
        index: -1,
        forward: book.dx >= backZone,
        start: screen,
        startBook: book,
        base: 0,
      );
      _settled = false;
      return true;
    }
    if (book.dx.abs() > 1.08) return false;
    final forward = book.dx >= 0;
    final index = forward ? _page : _page - 1;
    if (index < 0 || index >= maxPage) return false;
    _hover = null;
    _gesture = _Gesture(
      pointer: pointer,
      index: -1,
      forward: forward,
      start: screen,
      startBook: book,
      base: 0,
    );
    _grab(_gesture!, index, forward, book);
    _settled = false;
    return true;
  }

  /// Binds the press to sheet [index].
  void _grab(_Gesture g, int index, bool forward, Offset book) {
    final sheet = sheets[index];
    _animations.remove(index);
    _curve(sheet, book);
    sheet.directionTarget = forward ? 1 : -1;
    g
      ..index = index
      ..forward = forward
      ..base = sheet.progress
      ..target = sheet.progress;
  }

  /// Moves the press. [pixelsPerUnit] converts screen pixels to book units
  /// (book height in pixels divided by [kPageAspect]).
  void pointerMove(
    int pointer,
    Offset screen,
    Offset book, {
    required double pixelsPerUnit,
  }) {
    final g = _gesture;
    if (g == null || g.pointer != pointer) return;
    final delta = screen - g.start;
    if (delta.distance > tapSlop) g.moved = true;
    if (g.held) return;
    if (!g.decided) {
      // Single page: the first clear horizontal motion picks the sheet.
      if (!g.moved || delta.dx.abs() < tapSlop) return;
      final forward = delta.dx < 0;
      final index = forward ? _page : _page - 1;
      if (index < 0 || index >= maxPage) return;
      _grab(g, index, forward, book);
    }
    // Dragging a full sheet width (with a little slack) turns it once.
    g.target = _clamp(g.base - delta.dx / (pixelsPerUnit * 1.4), 0, 1);
    _curve(sheets[g.index], book);
    _settled = false;
  }

  /// Ends the press. A tap or a drag released far or fast enough turns the
  /// sheet; otherwise it falls back. [cancel] always falls back.
  void pointerUp(int pointer, {bool cancel = false}) {
    final g = _gesture;
    if (g == null || g.pointer != pointer) return;
    _gesture = null;
    _hover = null;
    if (g.held) return;
    if (!g.decided) {
      // Single page: a tap turns by zone; an undecided drag does nothing.
      if (!g.moved && !cancel) _turn(g.forward ? 1 : -1, holding: false);
      return;
    }
    final displacement = g.forward ? g.target - g.base : g.base - g.target;
    final launch = g.forward ? g.speed : -g.speed;
    final commit =
        !cancel &&
        (!g.moved || displacement > commitDistance || launch > commitSpeed);
    if (commit) _setPage(_page + (g.forward ? 1 : -1));
    _animate(g.index, commit == g.forward ? 1.0 : 0.0, g.speed);
  }

  /// Hover position for a mouse (null when it leaves): lifts the corner of
  /// the sheet under it slightly.
  void hover(Offset? book) {
    if (_gesture != null) return;
    if (book == null) {
      if (_hover != null) _settled = false;
      _hover = null;
      return;
    }
    final index = _single
        ? (book.dx >= backZone ? _page : -1)
        : (book.dx >= 0 ? _page : _page - 1);
    final inside =
        book.dx.abs() < 1.04 && book.dy.abs() < kHalfPageHeight + 0.02;
    final next =
        inside &&
            index >= 0 &&
            index < maxPage &&
            !_animations.containsKey(index)
        ? index
        : null;
    if (next != null) _curve(sheets[next], book);
    if (next != _hover) _settled = false;
    _hover = next;
  }

  /// Turns one sheet forward (`direction > 0`) or back. Returns false at
  /// either end of the book or while a pointer is down.
  bool turn(int direction) => _turn(direction, holding: false);

  bool _turn(int direction, {required bool holding}) {
    if (_gesture != null && !holding) return false;
    final forward = direction > 0;
    final index = forward ? _page : _page - 1;
    if (index < 0 || index >= maxPage) return false;
    final sheet = sheets[index];
    _hover = null;
    sheet.directionTarget = forward ? 1 : -1;
    final held = _gesture;
    _curve(
      sheet,
      Offset(
        0.9,
        holding && held != null && held.decided
            ? sheets[held.index].angleTarget * -1.5
            : -0.25,
      ),
    );
    _setPage(_page + (forward ? 1 : -1));
    _animate(index, forward ? 1.0 : 0.0);
    return true;
  }

  /// Jumps to [page] without animation.
  void jumpTo(int page) {
    _gesture = null;
    _hover = null;
    _animations.clear();
    _page = page.clamp(0, maxPage);
    for (var i = 0; i < sheetCount; i++) {
      final s = sheets[i];
      s.progress = i < _page ? 1 : 0;
      s.arc = s.arcTarget = 0;
      s.angle = s.angleTarget = 0;
    }
    offsetX = _targetOffsetX;
    _settled = false;
    notifyListeners();
  }

  /// Returns to the initial page.
  void reset() => jumpTo(_initialPage);

  void _animate(int index, double target, [double velocity = 0]) {
    final sheet = sheets[index];
    final distance = (target - sheet.progress).abs();
    final duration = math.max(0.22, 1.05 * math.sqrt(distance)) / speed;
    final launch = distance < 0.001
        ? 0.0
        : _clamp(velocity * duration / (target - sheet.progress), 0, 2.3);
    _animations[index] = _Animation(sheet.progress, target, duration, launch);
    _settled = false;
  }

  void _repeatHold() {
    final g = _gesture;
    if (g == null || g.moved) return;
    g.held = true;
    _turn(g.forward ? 1 : -1, holding: true);
    final more = g.forward ? _page < maxPage : _page > 0;
    g.holdCountdown = more ? math.max(0.115, 0.24 / speed) : double.infinity;
  }

  /// Advances the simulation by [dt] seconds. Returns true while anything
  /// moves (the caller should keep rendering).
  bool tick(double dt) {
    dt = _clamp(dt, 0, 0.05);
    var moving = _animations.isNotEmpty || _gesture != null;

    final g = _gesture;
    if (g != null && !g.moved) {
      g.holdCountdown -= dt;
      if (g.holdCountdown <= 0) _repeatHold();
    }

    final done = <int>[];
    _animations.forEach((i, a) {
      a.elapsed += dt;
      final t = a.duration <= 0 ? 1.0 : _clamp(a.elapsed / a.duration, 0, 1);
      sheets[i].progress = a.from + (a.to - a.from) * releaseCurve(t, a.launch);
      if (t >= 1) done.add(i);
    });
    done.forEach(_animations.remove);

    if (g != null && !g.held && g.decided && _gesture == g) {
      final sheet = sheets[g.index];
      final next = damp(sheet.progress, g.target, dt, 0.12);
      g.speed = dt > 0 ? (next - sheet.progress) / dt : 0;
      sheet.progress = next;
    }

    for (var i = 0; i < sheetCount; i++) {
      final s = sheets[i];
      if (!_animations.containsKey(i) && _gesture?.index != i) {
        var rest = i < _page ? 1.0 : 0.0;
        if (i == _hover) rest += (i < _page ? -1 : 1) * 0.025;
        // Keep resting sheets in their pile.
        if ((s.progress - rest).abs() > 0.00005) {
          s.progress = damp(s.progress, rest, dt, 0.28);
          moving = true;
        } else {
          s.progress = rest;
        }
      }
      if ((s.angle - s.angleTarget).abs() > 0.00005) {
        s.angle = damp(s.angle, s.angleTarget, dt, 0.09);
        moving = true;
      } else {
        s.angle = s.angleTarget;
      }
      if ((s.arc - s.arcTarget).abs() > 0.00005) {
        s.arc = damp(s.arc, s.arcTarget, dt, 0.1);
        moving = true;
      } else {
        s.arc = s.arcTarget;
      }
      if ((s.direction - s.directionTarget).abs() > 0.00005) {
        s.direction = damp(s.direction, s.directionTarget, dt, 0.13);
        moving = true;
      } else {
        s.direction = s.directionTarget;
      }
    }

    final targetX = _targetOffsetX;
    if ((offsetX - targetX).abs() > 0.0001) {
      offsetX = damp(offsetX, targetX, dt, 0.25);
      moving = true;
    } else {
      offsetX = targetX;
    }
    _settled = !moving;
    return moving;
  }
}
