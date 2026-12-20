import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_paper_flip/flutter_paper_flip.dart';
import 'package:flutter_test/flutter_test.dart';

const _ppu = 300.0; // logical pixels per book unit

/// Runs the controller until it settles (or [seconds] pass).
void settle(PaperBookController c, {double seconds = 5, double dt = 1 / 60}) {
  for (var t = 0.0; t < seconds; t += dt) {
    if (!c.tick(dt)) return;
  }
}

/// Simulates a drag on the right page from book x = 0.8, moving [dxPixels]
/// over [frames] frames, then releasing.
void drag(
  PaperBookController c,
  double dxPixels, {
  int frames = 30,
  double dt = 1 / 60,
  bool release = true,
  double y = 0,
}) {
  const start = Offset(500, 200);
  expect(c.pointerDown(1, start, Offset(0.8, y)), isTrue);
  for (var i = 1; i <= frames; i++) {
    final screen = start + Offset(dxPixels * i / frames, 0);
    final book = Offset(0.8 + dxPixels * i / frames / _ppu, y);
    c.pointerMove(1, screen, book, pixelsPerUnit: _ppu);
    c.tick(dt);
  }
  if (release) c.pointerUp(1);
}

void main() {
  group('curves', () {
    test('releaseCurve lands exactly and starts with the launch slope', () {
      for (final launch in [0.0, 1.0, 2.3]) {
        expect(releaseCurve(0, launch), 0);
        expect(releaseCurve(1, launch), closeTo(1, 1e-12));
        const h = 1e-6;
        expect((releaseCurve(h, launch) - 0) / h, closeTo(launch, 1e-3));
        final end = (releaseCurve(1, launch) - releaseCurve(1 - h, launch)) / h;
        expect(end, closeTo(0, 1e-3));
      }
    });

    test('damp is frame-rate independent', () {
      var a = 0.0, b = 0.0;
      for (var i = 0; i < 60; i++) {
        a = damp(a, 1, 1 / 60, 0.2);
      }
      for (var i = 0; i < 120; i++) {
        b = damp(b, 1, 1 / 120, 0.2);
      }
      expect(a, closeTo(b, 1e-9));
    });
  });

  group('sheetPose', () {
    test('resting sheets are flat and lie on their side', () {
      final right = sheetPose(SheetState(0), 3, 10).curl;
      expect(right.bend, 0);
      expect(right.rotationCos, closeTo(1, 1e-12));
      final left = sheetPose(SheetState(1), 3, 10).curl;
      expect(left.bend, closeTo(0, 1e-12));
      expect(left.rotationCos, closeTo(-1, 1e-12));
    });

    test('bend peaks mid-turn', () {
      final s = SheetState(0.5)..arc = 0.83;
      expect(sheetPose(s, 0, 4).curl.bend, closeTo(math.pi * 0.83, 1e-12));
    });

    test('piles stack the top sheet highest on both sides', () {
      // Right pile, page 3 open: sheet 3 is on top of 4.
      expect(
        sheetPose(SheetState(0), 3, 10).z,
        greaterThan(sheetPose(SheetState(0), 4, 10).z),
      );
      // Left pile: sheet 2 is on top of sheet 1.
      expect(
        sheetPose(SheetState(1), 2, 10).z,
        greaterThan(sheetPose(SheetState(1), 1, 10).z),
      );
    });

    test('a tilted fold shortens the curl', () {
      final s = SheetState(0.5)..angle = 0.5;
      final c = sheetPose(s, 0, 2).curl;
      expect(c.curlLength, closeTo(1 - kHalfPageHeight * math.sin(0.5), 1e-12));
      expect(c.curlStart + c.curlLength, closeTo(1, 1e-12));
    });
  });

  group('PaperBookController', () {
    test('initial state and closed-book centring', () {
      final c = PaperBookController(sheetCount: 4, initialPage: 2);
      expect(c.page, 2);
      expect(c.sheets.map((s) => s.progress), [1, 1, 0, 0]);
      expect(c.offsetX, 0);
      expect(PaperBookController(sheetCount: 4).offsetX, -0.5);
      expect(PaperBookController(sheetCount: 4, initialPage: 9).offsetX, 0.5);
    });

    test('a tap on the right page turns one sheet forward', () {
      final c = PaperBookController(sheetCount: 4, initialPage: 1);
      var notified = 0;
      c.addListener(() => notified++);
      expect(
        c.pointerDown(1, const Offset(10, 10), const Offset(0.5, 0)),
        isTrue,
      );
      c.pointerUp(1);
      expect(c.page, 2);
      expect(notified, 1);
      settle(c);
      expect(c.sheets[1].progress, 1);
      expect(c.isSettled, isTrue);
    });

    test('a tap on the left page turns one sheet back', () {
      final c = PaperBookController(sheetCount: 4, initialPage: 2);
      c.pointerDown(1, const Offset(10, 10), const Offset(-0.5, 0));
      c.pointerUp(1);
      expect(c.page, 1);
      settle(c);
      expect(c.sheets[1].progress, 0);
    });

    test('presses outside the book or past the last sheet are ignored', () {
      final c = PaperBookController(sheetCount: 2, initialPage: 2);
      expect(c.pointerDown(1, Offset.zero, const Offset(1.5, 0)), isFalse);
      expect(c.pointerDown(1, Offset.zero, const Offset(0.5, 0)), isFalse);
      expect(c.pointerDown(1, Offset.zero, const Offset(-0.5, 0)), isTrue);
    });

    test('dragging follows the finger: progress = distance / sheet width', () {
      final c = PaperBookController(sheetCount: 3);
      drag(c, -_ppu * 1.4 * 0.5, frames: 60, release: false);
      settle(c, seconds: 1); // let the smoothing catch up; still held
      expect(c.sheets[0].progress, closeTo(0.5, 0.01));
      expect(c.page, 0);
    });

    test('a short slow drag falls back', () {
      final c = PaperBookController(sheetCount: 3);
      drag(c, -_ppu * 1.4 * 0.1, frames: 30);
      expect(c.page, 0);
      settle(c);
      expect(c.sheets[0].progress, 0);
    });

    test('a drag past the commit distance turns the sheet', () {
      final c = PaperBookController(sheetCount: 3);
      drag(c, -_ppu * 1.4 * 0.4, frames: 120);
      // Let the smoothed progress catch up before the release.
      expect(c.page, 1);
      settle(c);
      expect(c.sheets[0].progress, 1);
    });

    test('a short fast flick commits on speed', () {
      final c = PaperBookController(sheetCount: 3);
      drag(c, -_ppu * 1.4 * 0.15, frames: 4);
      expect(c.page, 1);
    });

    test('a cancelled drag always falls back', () {
      final c = PaperBookController(sheetCount: 3);
      drag(c, -_ppu * 1.4 * 0.8, frames: 60, release: false);
      c.pointerUp(1, cancel: true);
      expect(c.page, 0);
      settle(c);
      expect(c.sheets[0].progress, 0);
    });

    test('release keeps the drag velocity (no stall at the release frame)', () {
      final c = PaperBookController(sheetCount: 3);
      drag(c, -_ppu * 1.4 * 0.5, frames: 20);
      final before = c.sheets[0].progress;
      c.tick(1 / 60);
      final firstStep = c.sheets[0].progress - before;
      expect(firstStep, greaterThan(0.01));
    });

    test('holding still keeps turning sheets', () {
      final c = PaperBookController(sheetCount: 6);
      c.pointerDown(1, const Offset(10, 10), const Offset(0.5, 0));
      for (var t = 0.0; t < 1.0; t += 1 / 60) {
        c.tick(1 / 60);
      }
      expect(c.page, greaterThanOrEqualTo(3));
      c.pointerUp(1);
      final page = c.page;
      settle(c);
      expect(c.page, page);
    });

    test('turn() stops at both ends', () {
      final c = PaperBookController(sheetCount: 2);
      expect(c.turn(-1), isFalse);
      expect(c.turn(1), isTrue);
      expect(c.turn(1), isTrue);
      expect(c.turn(1), isFalse);
      expect(c.page, 2);
      settle(c);
      expect(c.offsetX, 0.5);
    });

    test('pulling a corner tilts the fold axis', () {
      final c = PaperBookController(sheetCount: 2);
      // Checked before the hold delay, which would start repeat turns.
      c.pointerDown(1, Offset.zero, const Offset(0.9, 0.6));
      settle(c, seconds: 0.2);
      expect(c.sheets[0].angle, lessThan(-0.18));
      c.pointerUp(1, cancel: true);
      c.pointerDown(2, Offset.zero, const Offset(0.9, -0.6));
      settle(c, seconds: 0.2);
      expect(c.sheets[0].angle, greaterThan(0.18));
    });

    test('jumpTo resets every sheet', () {
      final c = PaperBookController(sheetCount: 4)..turn(1);
      c.jumpTo(3);
      expect(c.sheets.map((s) => s.progress), [1, 1, 1, 0]);
      expect(c.tick(1 / 60), isFalse);
    });
  });

  group('single layout', () {
    PaperBookController single({int sheets = 5, int page = 0}) =>
        PaperBookController(
          sheetCount: sheets,
          initialPage: page,
          layout: PaperBookLayout.single,
        );

    void tap(PaperBookController c, double x) {
      expect(c.pointerDown(1, const Offset(300, 300), Offset(x, 0)), isTrue);
      c.pointerUp(1);
      settle(c);
    }

    void swipe(PaperBookController c, double fromX, double dxPixels) {
      const start = Offset(300, 300);
      expect(c.pointerDown(1, start, Offset(fromX, 0)), isTrue);
      for (var i = 1; i <= 30; i++) {
        final dx = dxPixels * i / 30;
        c.pointerMove(
          1,
          start + Offset(dx, 0),
          Offset(fromX + dx / _ppu, 0),
          pixelsPerUnit: _ppu,
        );
        c.tick(1 / 60);
      }
      c.pointerUp(1);
      settle(c);
    }

    test('one sheet per page and the page stays centred', () {
      expect(PaperBook.sheetCountFor(7, PaperBookLayout.single), 7);
      expect(PaperBook.sheetCountFor(7, PaperBookLayout.spread), 4);
      final c = single(page: 2);
      expect(c.offsetX, -0.5);
      c.turn(1);
      settle(c);
      expect(c.offsetX, -0.5);
    });

    test('taps turn forward on the right, back on the left third', () {
      final c = single(page: 2);
      tap(c, 0.8);
      expect(c.page, 3);
      tap(c, 0.1);
      expect(c.page, 2);
    });

    test('the swipe direction picks the sheet, wherever it starts', () {
      final c = single(page: 2);
      swipe(c, 0.1, -250); // starts in the back zone, still goes forward
      expect(c.page, 3);
      expect(c.sheets[2].progress, 1);
      swipe(c, 0.8, 250);
      expect(c.page, 2);
      expect(c.sheets[2].progress, 0);
    });

    test('a vertical wobble does not grab a sheet', () {
      final c = single(page: 2);
      const start = Offset(300, 300);
      c.pointerDown(1, start, const Offset(0.8, 0));
      c.pointerMove(
        1,
        start + const Offset(2, 40),
        const Offset(0.8, 0.1),
        pixelsPerUnit: _ppu,
      );
      c.tick(1 / 60);
      expect(c.sheets.every((s) => s.progress == 0 || s.progress == 1), isTrue);
      c.pointerUp(1);
      settle(c);
      expect(c.page, 2);
    });

    test('the last page stays in view', () {
      final c = single(sheets: 3, page: 1);
      expect(c.maxPage, 2);
      expect(c.turn(1), isTrue);
      settle(c);
      expect(c.turn(1), isFalse);
      tap(c, 0.8);
      swipe(c, 0.8, -250);
      expect(c.page, 2);
      expect(c.sheets[2].progress, 0);
      c.jumpTo(9);
      expect(c.page, 2);
    });

    test('holding the left third keeps turning back', () {
      final c = single(sheets: 10, page: 8);
      c.pointerDown(1, const Offset(300, 300), const Offset(0.1, 0));
      for (var i = 0; i < 60; i++) {
        c.tick(1 / 60);
      }
      c.pointerUp(1);
      settle(c);
      expect(c.page, lessThan(6));
    });
  });

  group('BookCamera', () {
    test('maps the view centre to the spine and edges to the view extent', () {
      final cam = BookCamera(const Size(800, 400));
      expect(cam.toBook(const Offset(400, 200)), Offset.zero);
      final top = cam.toBook(const Offset(400, 0));
      expect(top.dy, closeTo(cam.viewHeight / 2, 1e-9));
      expect(cam.pixelsPerUnit, closeTo(400 / cam.viewHeight, 1e-9));
      expect(cam.toBook(const Offset(400, 200), offsetX: 0.5).dx, -0.5);
    });

    test('keeps the sheet within the fill fraction of the height', () {
      final wide = BookCamera(const Size(2000, 600));
      expect(kPageAspect / wide.viewHeight, closeTo(0.8, 1e-9));
      final tall = BookCamera(const Size(400, 800));
      expect(tall.viewHeight * 0.5, greaterThanOrEqualTo(2.3 - 1e-9));
    });
  });
}
