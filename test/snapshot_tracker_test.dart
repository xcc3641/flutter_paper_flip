import 'package:flutter_paper_flip/src/snapshot_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every sheet starts dirty and is taken in the given order', () {
    final t = SnapshotTracker(3);
    expect(t.allClean, isFalse);
    expect(t.take([2, 0, 1], 0), 2);
    expect(t.isCapturing(2), isTrue);
    expect(t.take([2, 0, 1], 0), 0);
    t.finish(2, ok: true);
    expect(t.isClean(2), isTrue);
  });

  test('a changed sheet waits until it has been quiet', () {
    final t = SnapshotTracker(1, quietSeconds: 0.25);
    t.finish(t.take([0], 0)!, ok: true);
    t.markDirty(0, 10);
    expect(t.take([0], 10.1), isNull);
    expect(t.take([0], 10.3), 0);
  });

  test('urgent sheets skip the quiet wait', () {
    final t = SnapshotTracker(1);
    t.finish(t.take([0], 0)!, ok: true);
    t.markDirty(0, 10);
    expect(t.take([0], 10, urgent: {0}), 0);
  });

  test('a change during a capture keeps the sheet dirty', () {
    final t = SnapshotTracker(1);
    expect(t.take([0], 0), 0);
    t.markDirty(0, 0.1);
    t.finish(0, ok: true);
    expect(t.isClean(0), isFalse);
    expect(t.take([0], 1), 0);
    t.finish(0, ok: true);
    expect(t.isClean(0), isTrue);
  });

  test('a failed capture leaves the sheet dirty', () {
    final t = SnapshotTracker(1);
    t.finish(t.take([0], 0)!, ok: false);
    expect(t.isClean(0), isFalse);
    expect(t.isCapturing(0), isFalse);
  });

  test('markAllDirty and out-of-range orders', () {
    final t = SnapshotTracker(2);
    for (final i in [0, 1]) {
      t.take([i], 0);
      t.finish(i, ok: true);
    }
    expect(t.allClean, isTrue);
    t.markAllDirty(5);
    expect(t.allClean, isFalse);
    expect(t.take([-1, 7, 1], 6), 1);
  });
}
