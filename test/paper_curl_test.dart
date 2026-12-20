import 'dart:math' as math;

import 'package:flutter_paper_flip/flutter_paper_flip.dart';
import 'package:flutter_test/flutter_test.dart';

List<double> point(CurlParams c, double x, double y) {
  final out = List<double>.filled(3, 0);
  paperPoint(c, x, y, out);
  return out;
}

void main() {
  group('paperPoint', () {
    test('flat unturned sheet without lift stays on the z = 0 plane', () {
      const c = CurlParams(lift: 0);
      for (final (x, y) in [(0.0, 0.0), (0.5, 0.3), (1.0, -kHalfPageHeight)]) {
        final p = point(c, x, y);
        expect(p[0], closeTo(x, 1e-12));
        expect(p[1], closeTo(y, 1e-12));
        expect(p[2], closeTo(0, 1e-12));
      }
    });

    test('lift raises the sheet near the spine, not at the spine itself', () {
      const c = CurlParams(lift: 1);
      expect(spineLift(0), 0);
      expect(point(c, 0, 0)[2], closeTo(0, 1e-12));
      expect(spineLift(0.145), greaterThan(0.03));
    });

    test('a half rotation lays the sheet on the left side', () {
      const c = CurlParams(
        progress: 1,
        lift: 0,
        rotationCos: -1,
        rotationSin: 0,
      );
      final p = point(c, 0.7, 0.2);
      expect(p[0], closeTo(-0.7, 1e-12));
      expect(p[1], closeTo(0.2, 1e-12));
      expect(p[2], closeTo(0, 1e-12));
    });

    test('the curl keeps the arc length of the paper', () {
      const c = CurlParams(
        lift: 0,
        bend: math.pi,
        curlStart: 0.2,
        curlLength: 0.8,
      );
      const n = 2000;
      var length = 0.0;
      var prev = point(c, 0, 0);
      for (var i = 1; i <= n; i++) {
        final p = point(c, i / n, 0);
        length += math.sqrt(
          math.pow(p[0] - prev[0], 2) +
              math.pow(p[1] - prev[1], 2) +
              math.pow(p[2] - prev[2], 2),
        );
        prev = p;
      }
      expect(length, closeTo(1.0, 1e-4));
      // The free edge has curled back toward the spine and away from +z.
      final edge = point(c, 1, 0);
      expect(edge[0], lessThan(0.6));
      expect(edge[2], lessThan(-0.3));
    });

    test('the part before curlStart is untouched', () {
      const c = CurlParams(lift: 0, bend: 2, curlStart: 0.5, curlLength: 0.5);
      final p = point(c, 0.4, 0.1);
      expect(p, [closeTo(0.4, 1e-12), closeTo(0.1, 1e-12), closeTo(0, 1e-12)]);
    });

    test('a tilted fold axis curls one corner more than the other', () {
      final angle = -0.4;
      const curlLength = 1 - kHalfPageHeight * 0.389; // ~sin(0.4)
      final c = CurlParams(
        lift: 0,
        bend: 2,
        foldCos: math.cos(angle),
        foldSin: math.sin(angle),
        curlStart: 1 - curlLength,
        curlLength: curlLength,
      );
      final top = point(c, 1, kHalfPageHeight);
      final bottom = point(c, 1, -kHalfPageHeight);
      expect(bottom[2].abs(), greaterThan(top[2].abs()));
    });
  });

  group('PaperGrid', () {
    test('deform matches paperPoint at every vertex', () {
      final g = PaperGrid(segmentsX: 16, segmentsY: 22);
      final out = List<double>.filled(3, 0);
      for (final s in [SheetState(0.3), SheetState(0.5), SheetState(0.85)]) {
        s
          ..angle = 0.4
          ..arc = 0.83
          ..direction = -1;
        final c = sheetPose(s, 2, 5).curl;
        g.deform(c);
        for (var j = 0; j < g.rows; j++) {
          for (var i = 0; i < g.columns; i++) {
            paperPoint(c, g.xAt(i), g.yAt(j), out);
            final k = (j * g.columns + i) * 3;
            for (var a = 0; a < 3; a++) {
              expect(g.positions[k + a], closeTo(out[a], 1e-5));
            }
          }
        }
      }
    });

    test('sizes and index ranges', () {
      final g = PaperGrid(segmentsX: 4, segmentsY: 6);
      expect(g.vertexCount, 5 * 7);
      expect(g.positions.length, g.vertexCount * 3);
      expect(g.frontIndices.length, 4 * 6 * 6);
      expect(g.frontIndices.every((i) => i >= 0 && i < g.vertexCount), isTrue);
      expect(g.backIndices.length, g.frontIndices.length);
    });

    test('front faces +z and back faces -z on a flat sheet', () {
      final g = PaperGrid(segmentsX: 8, segmentsY: 8)
        ..deform(const CurlParams(lift: 0));
      for (var v = 0; v < g.vertexCount; v++) {
        expect(g.frontNormals[v * 3 + 2], closeTo(1, 1e-9));
        expect(g.backNormals[v * 3 + 2], closeTo(-1, 1e-9));
      }
      double windingZ(List<int> idx) {
        final p = g.positions;
        final a = idx[0] * 3, b = idx[1] * 3, c = idx[2] * 3;
        final ux = p[b] - p[a], uy = p[b + 1] - p[a + 1];
        final vx = p[c] - p[a], vy = p[c + 1] - p[a + 1];
        return ux * vy - uy * vx;
      }

      expect(windingZ(g.frontIndices.sublist(0, 3)), greaterThan(0));
      expect(windingZ(g.frontIndices.sublist(3, 6)), greaterThan(0));
      expect(windingZ(g.backIndices.sublist(0, 3)), lessThan(0));
    });

    test('row 0 is the top edge and texture v grows downward', () {
      final g = PaperGrid(segmentsX: 2, segmentsY: 2);
      expect(g.yAt(0), closeTo(kHalfPageHeight, 1e-12));
      expect(g.yAt(2), closeTo(-kHalfPageHeight, 1e-12));
      expect(g.frontTexCoords[1], 0); // v of vertex 0
      expect(g.backTexCoords[0], 1); // back u is mirrored
    });

    test('normals follow the curl and stay unit length', () {
      final g = PaperGrid(segmentsX: 16, segmentsY: 16)
        ..deform(
          const CurlParams(lift: 0, bend: math.pi, curlStart: 0, curlLength: 1),
        );
      for (var v = 0; v < g.vertexCount; v++) {
        final x = g.frontNormals[v * 3],
            y = g.frontNormals[v * 3 + 1],
            z = g.frontNormals[v * 3 + 2];
        expect(math.sqrt(x * x + y * y + z * z), closeTo(1, 1e-6));
      }
      // At the free edge the paper has turned over: its front faces -z.
      final edge = g.columns - 1 + 8 * g.columns;
      expect(g.frontNormals[edge * 3 + 2], lessThan(-0.9));
    });
  });
}
