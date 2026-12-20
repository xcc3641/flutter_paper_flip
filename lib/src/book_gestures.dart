import 'dart:async';

import 'package:flutter/gestures.dart';

/// What a press's motion so far says about the reader's intent.
enum DragIntent {
  /// Still within the slop.
  undecided,

  /// Mostly sideways past the slop: a page turn.
  horizontal,

  /// Mostly up or down past the slop: scrolling the page, not ours.
  vertical,
}

/// Classifies the motion [delta] of a press against [slop] logical pixels.
DragIntent dragIntent(Offset delta, double slop) {
  final dx = delta.dx.abs(), dy = delta.dy.abs();
  if (dx > slop && dx > dy) return DragIntent.horizontal;
  if (dy > slop && dy >= dx) return DragIntent.vertical;
  return DragIntent.undecided;
}

enum _Phase { idle, possible, dragging, holding }

/// Recognizes page turns inside the gesture arena so they coexist with the
/// page's own gestures: it claims only horizontal drags (vertical motion is
/// left to scroll views), a press held still for [holdDelay] (hold to keep
/// turning), and taps nothing inside the page wanted (a tap recognizer on
/// the page, nearer in the hit test, wins the tap).
class BookGestureRecognizer extends OneSequenceGestureRecognizer {
  BookGestureRecognizer({super.debugOwner});

  /// Whether a press at this local position may turn a sheet.
  bool Function(Offset local)? accepts;

  /// A horizontal drag started at [down] and is now at [local].
  void Function(int pointer, Offset down, Offset local)? onDragStart;

  /// The drag or hold moved to [local].
  void Function(int pointer, Offset local)? onDragUpdate;

  /// The press at [down] stayed still for [heldFor] seconds.
  void Function(int pointer, Offset down, double heldFor)? onHold;

  /// A tap at [local] that no other recognizer took.
  void Function(int pointer, Offset local)? onTap;

  /// The drag or hold ended (cancelled when [cancel]).
  void Function(int pointer, bool cancel)? onEnd;

  /// Whether taps and holds turn pages.
  bool pressToTurn = true;

  Duration holdDelay = const Duration(milliseconds: 230);

  _Phase _phase = _Phase.idle;
  int? _pointer;
  Offset _downLocal = Offset.zero, _downGlobal = Offset.zero;
  Offset? _upLocal;
  bool _won = false;
  Timer? _holdTimer;

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (_phase != _Phase.idle) return false;
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryMouseButton) {
      return false;
    }
    return super.isPointerAllowed(event) &&
        (accepts?.call(event.localPosition) ?? true);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _phase = _Phase.possible;
    _pointer = event.pointer;
    _downLocal = event.localPosition;
    _downGlobal = event.position;
    _upLocal = null;
    _won = false;
    if (pressToTurn) _holdTimer = Timer(holdDelay, _held);
  }

  void _held() {
    _holdTimer = null;
    if (_phase != _Phase.possible) return;
    _phase = _Phase.holding;
    resolve(GestureDisposition.accepted);
    onHold?.call(_pointer!, _downLocal, holdDelay.inMicroseconds / 1e6);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      switch (_phase) {
        case _Phase.possible:
          final slop = computeHitSlop(event.kind, gestureSettings);
          switch (dragIntent(event.position - _downGlobal, slop)) {
            case DragIntent.horizontal:
              _cancelHold();
              _phase = _Phase.dragging;
              resolve(GestureDisposition.accepted);
              onDragStart?.call(event.pointer, _downLocal, event.localPosition);
            case DragIntent.vertical:
              _giveUp();
            case DragIntent.undecided:
              break;
          }
        case _Phase.dragging:
        case _Phase.holding:
          onDragUpdate?.call(event.pointer, event.localPosition);
        case _Phase.idle:
          break;
      }
    } else if (event is PointerUpEvent) {
      switch (_phase) {
        case _Phase.dragging:
        case _Phase.holding:
          onEnd?.call(event.pointer, false);
          _finish();
        case _Phase.possible:
          _cancelHold();
          if (!pressToTurn) {
            _giveUp();
          } else if (_won) {
            onTap?.call(event.pointer, event.localPosition);
            _finish();
          } else {
            // Wait for the arena: a tap recognizer inside the page may win.
            _upLocal = event.localPosition;
            stopTrackingPointer(event.pointer);
          }
        case _Phase.idle:
          break;
      }
    } else if (event is PointerCancelEvent) {
      if (_phase == _Phase.dragging || _phase == _Phase.holding) {
        onEnd?.call(event.pointer, true);
        _finish();
      } else {
        _giveUp();
      }
    }
  }

  @override
  void acceptGesture(int pointer) {
    _won = true;
    final up = _upLocal;
    if (up != null && _phase == _Phase.possible) {
      onTap?.call(pointer, up);
      _reset();
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (_phase == _Phase.possible) {
      _cancelHold();
      if (_upLocal != null) {
        _reset();
      } else {
        stopTrackingPointer(pointer);
      }
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    // After a lifted press we still wait for the arena (see handleEvent).
    if (_upLocal == null) _reset();
  }

  void _giveUp() {
    _cancelHold();
    resolve(GestureDisposition.rejected);
    if (_pointer != null) stopTrackingPointer(_pointer!);
    _reset();
  }

  void _finish() {
    if (_pointer != null) stopTrackingPointer(_pointer!);
    _reset();
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
  }

  void _reset() {
    _cancelHold();
    _phase = _Phase.idle;
    _pointer = null;
    _upLocal = null;
    _won = false;
  }

  @override
  void dispose() {
    _cancelHold();
    super.dispose();
  }

  @override
  String get debugDescription => 'page turn';
}
