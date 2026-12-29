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
      expect(c.offsetX, 0);
      c.turn(1);
      settle(c);
      expect(c.offsetX, 0);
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

    test('lift follows the turning sheet and ends at zero', () {
      final c = single(page: 2);
      expect(c.lift.value, 0);
      const start = Offset(300, 300);
      c.pointerDown(1, start, const Offset(0.8, 0));
      var peak = 0.0;
      for (var i = 1; i <= 30; i++) {
        c.pointerMove(
          1,
          start + Offset(-6.0 * i, 0),
          Offset(0.8 - 0.02 * i, 0),
          pixelsPerUnit: _ppu,
        );
        c.tick(1 / 60);
        peak = math.max(peak, c.lift.value);
      }
      expect(peak, greaterThan(0.5));
      c.pointerUp(1);
      settle(c);
      expect(c.page, 3);
      expect(c.lift.value, 0);
    });

    test('a drag back picks the sheet up where it comes into view', () {
      final c = single(page: 2);
      const start = Offset(300, 300);
      c.pointerDown(1, start, const Offset(0.3, 0));
      c.pointerMove(
        1,
        start + const Offset(30, 0),
        const Offset(0.4, 0),
        pixelsPerUnit: _ppu,
      );
      c.tick(1 / 60);
      final progress = c.sheets[1].progress;
      expect(progress, lessThan(PaperBookController.singleEntry));
      expect(progress, greaterThan(0.3));
      c.pointerUp(1, cancel: true);
      settle(c);
      expect(c.page, 2);
      expect(c.sheets[1].progress, 1);
    });

    test('a short slow drag back falls back off the view', () {
      final c = single(page: 2);
      swipe(c, 0.3, 20);
      expect(c.page, 2);
      expect(c.sheets[1].progress, 1);
    });

    test('a turn back from code starts where the sheet comes into view', () {
      final c = single(page: 2);
      expect(c.turn(-1), isTrue);
      c.tick(1 / 60);
      expect(c.sheets[1].progress, lessThan(PaperBookController.singleEntry));
      settle(c);
      expect(c.page, 1);
      expect(c.sheets[1].progress, 0);
    });

    test('a spread turns back all the way from the left pile', () {
      final c = PaperBookController(sheetCount: 5, initialPage: 2);
      const start = Offset(300, 300);
      c.pointerDown(1, start, const Offset(-0.8, 0));
      c.pointerMove(
        1,
        start + const Offset(30, 0),
        const Offset(-0.7, 0),
        pixelsPerUnit: _ppu,
      );
      c.tick(1 / 60);
      expect(c.sheets[1].progress, greaterThan(0.9));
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
    const view = Size(400, 800);
    final rect = BookCamera.defaultPageRect(
      view,
      PaperBookLayout.single,
      kPageAspect,
    );
    final cam = BookCamera(view, rect, layout: PaperBookLayout.single);

    test('the default page rect is centred, keeps the aspect and fits', () {
      expect(rect.center, view.center(Offset.zero));
      expect(rect.height / rect.width, closeTo(kPageAspect, 1e-9));
      expect(rect.height, lessThanOrEqualTo(0.86 * view.height + 1e-9));
      expect(rect.width * 1.12, lessThanOrEqualTo(view.width + 1e-9));
      final spread = BookCamera.defaultPageRect(
        const Size(1200, 800),
        PaperBookLayout.spread,
        kPageAspect,
      );
      expect(spread.height / (spread.width / 2), closeTo(kPageAspect, 1e-9));
    });

    test('page size and aspect follow the page rect', () {
      final r = const Rect.fromLTWH(20, 40, 300, 600);
      final single = BookCamera(view, r, layout: PaperBookLayout.single);
      expect(single.pageSize, const Size(300, 600));
      expect(single.pageAspect, 2);
      final spread = BookCamera(view, r, layout: PaperBookLayout.spread);
      expect(spread.pageSize, const Size(150, 600));
      expect(spread.pageAspect, 4);
      expect(spread.spine, r.center);
      expect(single.spine, r.centerLeft);
    });

    test('toBook puts the spine at the origin with y up', () {
      expect(cam.toBook(rect.centerLeft), Offset.zero);
      final corner = cam.toBook(rect.topRight);
      expect(corner.dx, closeTo(1, 1e-9));
      expect(corner.dy, closeTo(kHalfPageHeight, 1e-9));
      expect(cam.toBook(rect.centerLeft, offsetX: 0.5).dx, -0.5);
    });

    test('project maps a flat page back onto the page rect', () {
      final page = Rect.fromLTRB(0, -kHalfPageHeight, 1, kHalfPageHeight);
      final r = cam.project(page);
      expect(r.left, closeTo(rect.left, 1e-6));
      expect(r.top, closeTo(rect.top, 1e-6));
      expect(r.right, closeTo(rect.right, 1e-6));
      expect(r.bottom, closeTo(rect.bottom, 1e-6));
      // Raised towards the camera it looks larger, around the view centre.
      final raised = cam.project(page, z: 0.1);
      expect(raised.width, greaterThan(r.width));
      // Shifting the book moves it by whole page widths.
      expect(cam.project(page, offsetX: 1).left, closeTo(rect.right, 1e-6));
    });
  });

  group('forward gate', () {
    late int blocked;
    var allowed = false;
    PaperBookController gated({
      int sheets = 4,
      int page = 1,
      PaperBookLayout layout = PaperBookLayout.spread,
    }) {
      blocked = 0;
      allowed = false;
      return PaperBookController(
        sheetCount: sheets,
        initialPage: page,
        layout: layout,
        canTurnForward: () => allowed,
        onForwardBlocked: () => blocked++,
      );
    }

    test('a refused drag lifts at most 22% and falls back', () {
      final c = gated();
      drag(c, -_ppu * 1.4 * 0.8, frames: 60, release: false);
      settle(c, seconds: 1);
      expect(
        c.sheets[1].progress,
        closeTo(PaperBookController.lockedMaxProgress, 0.005),
      );
      c.pointerUp(1);
      expect(c.page, 1);
      expect(blocked, 1);
      settle(c);
      expect(c.sheets[1].progress, 0);
    });

    test('a refused flick never commits but reports the refusal', () {
      final c = gated();
      drag(c, -_ppu * 1.4 * 0.15, frames: 4);
      expect(c.page, 1);
      expect(blocked, 1);
    });

    test('a tiny slow drag is not reported', () {
      final c = gated();
      drag(c, -_ppu * 1.4 * 0.02, frames: 10);
      expect(c.page, 1);
      expect(blocked, 0);
    });

    test('a refused tap nudges the sheet and reports once', () {
      final c = gated();
      c.pointerDown(1, Offset.zero, const Offset(0.5, 0));
      c.pointerUp(1);
      expect(blocked, 1);
      var peak = 0.0;
      for (var i = 0; i < 60; i++) {
        c.tick(1 / 60);
        peak = math.max(peak, c.sheets[1].progress);
      }
      expect(peak, greaterThan(0.05));
      expect(peak, lessThanOrEqualTo(PaperBookController.lockedMaxProgress));
      settle(c);
      expect(c.page, 1);
      expect(c.sheets[1].progress, 0);
    });

    test('a refused hold reports once and turns nothing', () {
      final c = gated(sheets: 6);
      c.pointerDown(1, Offset.zero, const Offset(0.5, 0));
      settle(c, seconds: 1.5);
      c.pointerUp(1);
      settle(c);
      expect(blocked, 1);
      expect(c.page, 1);
    });

    test('turning back, and turning from code, are never gated', () {
      final c = gated(page: 2);
      c.pointerDown(1, Offset.zero, const Offset(-0.5, 0));
      c.pointerUp(1);
      expect(c.page, 1);
      expect(c.turn(1), isTrue);
      expect(c.animateTo(3), isTrue);
      expect(c.page, 3);
      expect(blocked, 0);
    });

    test('the gate is asked at the start of each gesture', () {
      final c = gated(layout: PaperBookLayout.single);
      allowed = true;
      expect(
        c.pointerDown(1, const Offset(300, 300), const Offset(0.8, 0)),
        isTrue,
      );
      c.pointerUp(1);
      expect(c.page, 2);
      allowed = false;
      c.pointerDown(1, const Offset(300, 300), const Offset(0.8, 0));
      c.pointerUp(1);
      expect(c.page, 2);
      expect(blocked, 1);
    });
  });

  group('animateTo', () {
    test('jumps several sheets with one visible turn, both ways', () {
      final c = PaperBookController(sheetCount: 6);
      expect(c.animateTo(4), isTrue);
      expect(c.page, 4);
      // Only the sheet leaving the view animates; the rest are already over.
      expect(c.sheets.map((s) => s.progress).skip(1).take(3), [1, 1, 1]);
      expect(c.sheets[0].progress, lessThan(1));
      settle(c);
      expect(c.sheets.map((s) => s.progress), [1, 1, 1, 1, 0, 0]);
      expect(c.animateTo(4), isFalse);
      expect(c.animateTo(1), isTrue);
      settle(c);
      expect(c.page, 1);
      expect(c.sheets.map((s) => s.progress), [1, 0, 0, 0, 0, 0]);
    });

    test('clamps to the last page and waits for the reader', () {
      final c = PaperBookController(
        sheetCount: 3,
        layout: PaperBookLayout.single,
      );
      expect(c.animateTo(99), isTrue);
      expect(c.page, c.maxPage);
      settle(c);
      c.pointerDown(1, const Offset(300, 300), const Offset(0.1, 0));
      expect(c.animateTo(0), isFalse);
    });
  });

  group('page range', () {
    test('a spread kept open turns neither onto its front nor its back', () {
      final c = PaperBookController(
        sheetCount: 4,
        initialPage: 0,
        minPage: 1,
        maxPage: 3,
      );
      expect(c.page, 1);
      expect(c.offsetX, 0);
      expect(c.pointerDown(1, Offset.zero, const Offset(-0.5, 0)), isFalse);
      expect(c.turn(-1), isFalse);
      expect(c.turn(1), isTrue);
      expect(c.turn(1), isTrue);
      settle(c);
      expect(c.page, 3);
      expect(c.pointerDown(1, Offset.zero, const Offset(0.5, 0)), isFalse);
      expect(c.turn(1), isFalse);
      expect(c.offsetX, 0);
    });

    test('animateTo and jumpTo stay inside the range', () {
      final c = PaperBookController(
        sheetCount: 4,
        initialPage: 2,
        minPage: 1,
        maxPage: 3,
      );
      c.jumpTo(0);
      expect(c.page, 1);
      c.jumpTo(4);
      expect(c.page, 3);
      expect(c.animateTo(0), isTrue);
      expect(c.page, 1);
      settle(c);
      expect(c.animateTo(0), isFalse);
    });
  });

  group('live page support', () {
    test('contains covers the page area with a small margin', () {
      final spread = PaperBookController(sheetCount: 3, initialPage: 1);
      expect(spread.contains(const Offset(0.5, 0)), isTrue);
      expect(spread.contains(const Offset(-0.9, 0.5)), isTrue);
      expect(spread.contains(const Offset(1.2, 0)), isFalse);
      expect(spread.contains(Offset(0.5, spread.halfHeight + 0.1)), isFalse);
      final single = PaperBookController(
        sheetCount: 3,
        layout: PaperBookLayout.single,
      );
      expect(single.contains(const Offset(-0.03, 0)), isTrue);
      expect(single.contains(const Offset(-0.3, 0)), isFalse);
    });

    test('the page aspect sets the page height', () {
      final c = PaperBookController(sheetCount: 3, pageAspect: 2.12);
      expect(c.halfHeight, 1.06);
      expect(c.contains(const Offset(0.5, 1.0)), isTrue);
      c.pageAspect = 1;
      expect(c.contains(const Offset(0.5, 1.0)), isFalse);
    });

    test('restLift 0 lays resting sheets perfectly flat', () {
      expect(sheetPose(SheetState(0), 1, 4, restLift: 0).curl.lift, 0);
      expect(
        sheetPose(SheetState(1), 1, 4, restLift: 0).curl.lift,
        closeTo(0, 1e-12),
      );
      final turning = SheetState(0.5);
      expect(
        sheetPose(turning, 1, 4, restLift: 0).curl.lift,
        closeTo(sheetPose(turning, 1, 4).curl.lift, 1e-12),
      );
    });

    test('isResting turns true before the last damping tail ends', () {
      final c = PaperBookController(sheetCount: 3);
      expect(c.isResting, isTrue);
      c.turn(1);
      expect(c.isResting, isFalse);
      var t = 0.0;
      while (!c.isResting && t < 5) {
        c.tick(1 / 60);
        t += 1 / 60;
      }
      expect(c.isResting, isTrue);
      expect(c.isSettled, isFalse);
      expect(t, lessThan(2));
    });

    test('a hold already seen by the arena starts turning at once', () {
      final c = PaperBookController(sheetCount: 6);
      c.pointerDown(
        1,
        Offset.zero,
        const Offset(0.5, 0),
        heldFor: PaperBookController.holdDelay,
      );
      c.tick(1 / 60);
      expect(c.page, 1);
    });

    test('isRaised follows a sheet from its pile and back', () {
      final c = PaperBookController(sheetCount: 4);
      expect(c.isRaised(0), isFalse);
      c.turn(1);
      expect(c.isRaised(0), isTrue);
      expect(c.isRaised(1), isFalse);
      for (var i = 0; i < 600 && c.tick(1 / 60); i++) {}
      expect(c.isRaised(0), isFalse);
    });

    test('invalidate reports the page, or null for all', () async {
      final c = PaperBookController(sheetCount: 3);
      final seen = <int?>[];
      c.invalidations.listen(seen.add);
      c.invalidate(2);
      c.invalidate();
      expect(seen, [2, null]);
      c.dispose();
    });
  });
}
