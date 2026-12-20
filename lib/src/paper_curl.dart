// The curl math below is a Dart port of the vertex deformation in
// zjy365/threejs-page-flip `src/paper-material.js` (MIT License,
// Copyright (c) 2026 zjy365). See NOTICE in this package.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show immutable;

/// Height of a sheet divided by its width.
const double kPageAspect = 1.377;

/// Half of [kPageAspect]: a sheet spans `y` in `[-kHalfPageHeight, kHalfPageHeight]`.
const double kHalfPageHeight = kPageAspect / 2;

/// Shape of one sheet for one frame.
///
/// The sheet lives in book space: the spine is the `y` axis, an unturned
/// sheet covers `x` in `[0, 1]` on the `z = 0` plane and faces `+z`.
///
/// The paper is curled around a cylinder in a fold frame rotated by
/// ([foldCos], [foldSin]); only the part of the sheet past [curlStart]
/// (measured along the fold axis) bends, keeping its arc length. The curled
/// sheet is then rotated rigidly around the spine by ([rotationCos],
/// [rotationSin]).
@immutable
class CurlParams {
  /// Creates curl parameters. The defaults describe a flat, unturned sheet.
  const CurlParams({
    this.progress = 0,
    this.bend = 0,
    this.direction = 1,
    this.lift = 1,
    this.foldCos = 1,
    this.foldSin = 0,
    this.curlStart = 0,
    this.curlLength = 1,
    this.rotationCos = 1,
    this.rotationSin = 0,
  });

  /// Turn progress, 0 (lying right) to 1 (lying left).
  final double progress;

  /// Total bend angle (radians) reached at the end of the curl.
  final double bend;

  /// +1 when the sheet turns right-to-left, -1 for left-to-right.
  final double direction;

  /// Scale of the spine lift and paper ripple (top sheets lift more).
  final double lift;

  /// Fold axis direction.
  final double foldCos, foldSin;

  /// Where the curl begins along the fold axis, and over what length the
  /// bend angle builds up.
  final double curlStart, curlLength;

  /// Rigid rotation around the spine.
  final double rotationCos, rotationSin;

  @override
  bool operator ==(Object other) =>
      other is CurlParams &&
      other.progress == progress &&
      other.bend == bend &&
      other.direction == direction &&
      other.lift == lift &&
      other.foldCos == foldCos &&
      other.foldSin == foldSin &&
      other.curlStart == curlStart &&
      other.curlLength == curlLength &&
      other.rotationCos == rotationCos &&
      other.rotationSin == rotationSin;

  @override
  int get hashCode => Object.hash(
    progress,
    bend,
    direction,
    lift,
    foldCos,
    foldSin,
    curlStart,
    curlLength,
    rotationCos,
    rotationSin,
  );

  @override
  String toString() =>
      'CurlParams(progress: $progress, bend: $bend, direction: $direction, '
      'lift: $lift, fold: ($foldCos, $foldSin), curl: ($curlStart, '
      '$curlLength), rotation: ($rotationCos, $rotationSin))';
}

double _smoothstep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _ripple(double x, double y) =>
    (math.sin(x * 7.2 + y * 2.7 + 0.8) * 0.4 +
        math.sin(x * 3.1 - y * 4.9) * 0.35 +
        math.cos(x * 13.4 + y * 8.1) * 0.12) *
    0.012;

/// Spine lift profile across the sheet width (independent of [CurlParams]).
double spineLift(double x) {
  var lift = 0.039 * math.sin(math.min(x / 0.145, 1.0) * (math.pi / 2));
  lift -= 0.006 * _smoothstep(0.145, 0.56, x);
  lift += 0.006 * _smoothstep(0.56, 0.73, x);
  lift -= 0.012 * _smoothstep(0.73, 1.0, x);
  return lift;
}

/// Writes the deformed book-space position of the flat sheet point
/// (`x`, `y`) into `out[offset..offset + 2]`.
///
/// `x` runs from the spine (0) to the free edge (1); `y` is the vertical
/// coordinate in `[-kHalfPageHeight, kHalfPageHeight]`.
void paperPoint(
  CurlParams c,
  double x,
  double y,
  List<double> out, [
  int offset = 0,
]) {
  final along = x * c.foldCos + y * c.foldSin;
  final across = -x * c.foldSin + y * c.foldCos;
  final distance = math.max(0.0, along - c.curlStart);
  final angle = distance / math.max(c.curlLength, 0.001) * c.bend;
  // Stable near zero, including a perfectly flat page.
  final small = angle.abs() < 0.0001;
  final sinc = small ? 1.0 : math.sin(angle) / angle;
  final versine = small ? 0.0 : (1 - math.cos(angle)) / angle;
  final curved = along - distance + distance * sinc;
  final sx = curved * c.foldCos - across * c.foldSin;
  final sy = curved * c.foldSin + across * c.foldCos;
  final sz = -c.direction * distance * versine;
  final rx = sx * c.rotationCos - sz * c.rotationSin;
  var rz = sx * c.rotationSin + sz * c.rotationCos;
  rz +=
      (spineLift(x) +
          _ripple(x, y) *
              _smoothstep(0, 0.35, x) *
              -math.cos(c.progress * math.pi)) *
      c.lift;
  out[offset] = rx;
  out[offset + 1] = sy;
  out[offset + 2] = rz;
}

/// A subdivided sheet whose vertices are deformed on the CPU.
///
/// Holds two surfaces that share positions: the front (printed side seen
/// while the sheet lies right) and the back (seen once it lies left), with
/// opposite winding, opposite normals and a mirrored texture `u`.
///
/// Texture coordinates use the top-left origin: `v = 0` is the top edge.
class PaperGrid {
  /// Creates a grid with [segmentsX] × [segmentsY] quads, flat and unturned.
  PaperGrid({
    this.segmentsX = 64,
    this.segmentsY = 88,
    this.aspect = kPageAspect,
  }) : assert(segmentsX > 0 && segmentsY > 0),
       assert((segmentsX + 1) * (segmentsY + 1) <= 65536) {
    final cols = segmentsX + 1, rows = segmentsY + 1;
    positions = Float32List(cols * rows * 3);
    frontNormals = Float32List(cols * rows * 3);
    backNormals = Float32List(cols * rows * 3);
    frontTexCoords = Float32List(cols * rows * 2);
    backTexCoords = Float32List(cols * rows * 2);
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        final k = (j * cols + i) * 2;
        final u = i / segmentsX, v = j / segmentsY;
        frontTexCoords[k] = u;
        frontTexCoords[k + 1] = v;
        backTexCoords[k] = 1 - u;
        backTexCoords[k + 1] = v;
      }
    }
    final front = <int>[], back = <int>[];
    for (var j = 0; j < segmentsY; j++) {
      for (var i = 0; i < segmentsX; i++) {
        final a = j * cols + i; // top-left
        final b = a + cols; // bottom-left
        final c = b + 1; // bottom-right
        final d = a + 1; // top-right
        front.addAll([a, b, c, a, c, d]);
        back.addAll([a, c, b, a, d, c]);
      }
    }
    frontIndices = List.unmodifiable(front);
    backIndices = List.unmodifiable(back);
    // Terms of [paperPoint] that depend only on the flat position.
    _flatX = Float32List(cols);
    _spine = Float32List(cols);
    for (var i = 0; i < cols; i++) {
      _flatX[i] = xAt(i);
      _spine[i] = spineLift(_flatX[i]);
    }
    _flatY = Float32List(rows);
    for (var j = 0; j < rows; j++) {
      _flatY[j] = yAt(j);
    }
    _ripples = Float32List(cols * rows);
    for (var j = 0; j < rows; j++) {
      for (var i = 0; i < cols; i++) {
        _ripples[j * cols + i] =
            _ripple(_flatX[i], _flatY[j]) * _smoothstep(0, 0.35, _flatX[i]);
      }
    }
    deform(const CurlParams());
  }

  late final Float32List _flatX, _flatY, _spine, _ripples;

  /// Quads across the width and the height.
  final int segmentsX, segmentsY;

  /// Sheet height divided by sheet width.
  final double aspect;

  /// Vertices per row and number of rows.
  int get columns => segmentsX + 1;
  int get rows => segmentsY + 1;
  int get vertexCount => columns * rows;

  /// Shared vertex positions, xyz per vertex.
  late final Float32List positions;

  /// Per-surface normals, xyz per vertex.
  late final Float32List frontNormals, backNormals;

  /// Per-surface texture coordinates, uv per vertex.
  late final Float32List frontTexCoords, backTexCoords;

  /// Per-surface triangle indices, counter-clockwise around the normal.
  late final List<int> frontIndices, backIndices;

  /// Flat sheet x for column [i].
  double xAt(int i) => i / segmentsX;

  /// Flat sheet y for row [j] (row 0 is the top edge).
  double yAt(int j) => (0.5 - j / segmentsY) * aspect;

  /// Recomputes [positions] and both normal arrays for [params].
  void deform(CurlParams params) {
    final cols = columns, rws = rows;
    final c = params, out = positions;
    final fc = c.foldCos,
        fs = c.foldSin,
        rc = c.rotationCos,
        rs = c.rotationSin;
    final bendPerUnit = c.bend / math.max(c.curlLength, 0.001);
    final ripple = -math.cos(c.progress * math.pi);
    // Same math as [paperPoint], with the flat-only terms precomputed.
    for (var j = 0; j < rws; j++) {
      final y = _flatY[j];
      for (var i = 0; i < cols; i++) {
        final x = _flatX[i];
        final along = x * fc + y * fs;
        final across = -x * fs + y * fc;
        final distance = math.max(0.0, along - c.curlStart);
        final angle = distance * bendPerUnit;
        var curved = along, sz = 0.0;
        if (angle.abs() >= 0.0001) {
          curved = along - distance + distance * math.sin(angle) / angle;
          sz = -c.direction * distance * (1 - math.cos(angle)) / angle;
        }
        final sx = curved * fc - across * fs;
        final k = (j * cols + i) * 3;
        out[k] = sx * rc - sz * rs;
        out[k + 1] = curved * fs + across * fc;
        out[k + 2] =
            sx * rs +
            sz * rc +
            (_spine[i] + _ripples[j * cols + i] * ripple) * c.lift;
      }
    }
    // Normals from grid neighbours (central differences in the interior).
    final p = positions;
    for (var j = 0; j < rws; j++) {
      final up = j == 0 ? j : j - 1; // higher y
      final down = j == rws - 1 ? j : j + 1; // lower y
      for (var i = 0; i < cols; i++) {
        final left = i == 0 ? i : i - 1;
        final right = i == cols - 1 ? i : i + 1;
        final r = (j * cols + right) * 3, l = (j * cols + left) * 3;
        final u = (up * cols + i) * 3, d = (down * cols + i) * 3;
        final ax = p[r] - p[l],
            ay = p[r + 1] - p[l + 1],
            az = p[r + 2] - p[l + 2];
        final bx = p[u] - p[d],
            by = p[u + 1] - p[d + 1],
            bz = p[u + 2] - p[d + 2];
        var nx = ay * bz - az * by;
        var ny = az * bx - ax * bz;
        var nz = ax * by - ay * bx;
        final len = math.sqrt(nx * nx + ny * ny + nz * nz);
        if (len > 1e-12) {
          nx /= len;
          ny /= len;
          nz /= len;
        } else {
          nx = 0;
          ny = 0;
          nz = 1;
        }
        final k = (j * cols + i) * 3;
        frontNormals[k] = nx;
        frontNormals[k + 1] = ny;
        frontNormals[k + 2] = nz;
        backNormals[k] = -nx;
        backNormals[k + 1] = -ny;
        backNormals[k + 2] = -nz;
      }
    }
  }
}
