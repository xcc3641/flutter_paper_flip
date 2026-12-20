/// Which sheet snapshots are stale and which to capture next.
///
/// Pure bookkeeping for `PaperBook`: a sheet becomes dirty when its page
/// content may have changed, is captured once it has been quiet for
/// [quietSeconds] (or right away when urgent), and stays dirty if it changed
/// again while the capture was running.
class SnapshotTracker {
  SnapshotTracker(this.count, {this.quietSeconds = 0.25})
    : _dirty = List.filled(count, true),
      _again = List.filled(count, false),
      _capturing = List.filled(count, false),
      _since = List.filled(count, double.negativeInfinity);

  final int count;

  /// How long a sheet must stay unchanged before a background capture.
  final double quietSeconds;

  final List<bool> _dirty, _again, _capturing;
  final List<double> _since;

  /// Whether sheet [i] has an up-to-date snapshot.
  bool isClean(int i) => !_dirty[i];

  /// Whether a capture of sheet [i] is running.
  bool isCapturing(int i) => _capturing[i];

  /// Whether every sheet has an up-to-date snapshot.
  bool get allClean => !_dirty.contains(true);

  /// Marks sheet [i] stale at time [now] (seconds).
  void markDirty(int i, double now) {
    _dirty[i] = true;
    _since[i] = now;
    if (_capturing[i]) _again[i] = true;
  }

  /// Marks every sheet stale.
  void markAllDirty(double now) {
    for (var i = 0; i < count; i++) {
      markDirty(i, now);
    }
  }

  /// The first sheet in [order] that is stale, not being captured, and quiet
  /// (or listed in [urgent]); it is marked as capturing. Null when none.
  int? take(Iterable<int> order, double now, {Set<int> urgent = const {}}) {
    for (final i in order) {
      if (i < 0 || i >= count || !_dirty[i] || _capturing[i]) continue;
      if (!urgent.contains(i) && now - _since[i] < quietSeconds) continue;
      _capturing[i] = true;
      _again[i] = false;
      return i;
    }
    return null;
  }

  /// Ends the capture of sheet [i]. The sheet is clean when the capture
  /// succeeded and nothing changed meanwhile.
  void finish(int i, {required bool ok}) {
    _capturing[i] = false;
    if (ok && !_again[i]) _dirty[i] = false;
    _again[i] = false;
  }
}
