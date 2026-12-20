import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_paper_flip/flutter_paper_flip.dart';

import 'story_demo.dart';

void main() => runApp(const DemoApp());

class DemoApp extends StatelessWidget {
  const DemoApp({super.key});

  @override
  Widget build(BuildContext context) =>
      const MaterialApp(debugShowCheckedModeBanner: false, home: DemoPage());
}

const int _sides = 20;

/// Generated printed sides: a solid colour and a page number. Stand-ins for
/// real page screenshots.
List<Widget> _buildPages() => [
  for (var i = 0; i < _sides; i++)
    _DemoPageSide(
      number: i + 1,
      color: HSLColor.fromAHSL(1, (i * 37) % 360, 0.45, 0.78).toColor(),
    ),
];

class _DemoPageSide extends StatelessWidget {
  const _DemoPageSide({required this.number, required this.color});
  final int number;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final left = number.isEven;
    return ColoredBox(
      color: const Color(0xFFFBF9F4),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: left
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Center(
                  child: Text(
                    '$number',
                    style: const TextStyle(
                      fontSize: 120,
                      fontWeight: FontWeight.w800,
                      color: Color(0xCC1F1F1F),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'PAPER FLIP · $number',
              style: const TextStyle(
                fontSize: 13,
                letterSpacing: 2,
                color: Color(0xFF555555),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DemoPage extends StatefulWidget {
  const DemoPage({super.key});

  @override
  State<DemoPage> createState() => _DemoPageState();
}

/// Show the frame-time readout on screen (it is always logged).
const _showStats = bool.fromEnvironment('PAPER_FLIP_STATS');

class _DemoPageState extends State<DemoPage> {
  final _pages = _buildPages();
  PaperBookLayout _layout = PaperBookLayout.single;
  late PaperBookController _controller = _controllerFor(_layout);

  /// Shows the reading-app demo (live pages, gate, page styling) instead.
  bool _story = false;

  PaperBookController _controllerFor(PaperBookLayout layout) =>
      PaperBookController(
        sheetCount: PaperBook.sheetCountFor(_sides, layout),
        initialPage: layout == PaperBookLayout.single ? 0 : 5,
        layout: layout,
      );

  // Phones read one page at a time in portrait; tablets show the spread.
  void _applyOrientation() => SystemChrome.setPreferredOrientations(
    _story || _layout == PaperBookLayout.single
        ? const [DeviceOrientation.portraitUp]
        : const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ],
  );

  void _setMode(String mode) {
    final story = mode == 'story';
    if (story != _story) {
      setState(() => _story = story);
      _applyOrientation();
    }
    if (!story) {
      _setLayout(
        mode == 'single' ? PaperBookLayout.single : PaperBookLayout.spread,
      );
    }
  }

  void _setLayout(PaperBookLayout layout) {
    if (layout == _layout) return;
    final old = _controller;
    setState(() {
      _layout = layout;
      _controller = _controllerFor(layout);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _applyOrientation();
  }

  final List<FrameTiming> _timings = [];
  String _perf = '';

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _applyOrientation();
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _controller.dispose();
    super.dispose();
  }

  void _onTimings(List<FrameTiming> timings) {
    _timings.addAll(timings);
    if (_timings.length < 60) return;
    double ms(Duration d) => d.inMicroseconds / 1000;
    final build = _timings.map((t) => ms(t.buildDuration)).toList()..sort();
    final raster = _timings.map((t) => ms(t.rasterDuration)).toList()..sort();
    // Average interval between consecutive frames, skipping idle gaps (the
    // book stops rendering when nothing moves).
    final gaps = <double>[];
    for (var i = 1; i < _timings.length; i++) {
      final gap =
          (_timings[i].timestampInMicroseconds(FramePhase.vsyncStart) -
              _timings[i - 1].timestampInMicroseconds(FramePhase.vsyncStart)) /
          1000;
      if (gap < 100) gaps.add(gap);
    }
    final fps = gaps.isEmpty
        ? 0
        : 1000 / (gaps.reduce((a, b) => a + b) / gaps.length);
    double p(List<double> v, double q) =>
        v[(v.length * q).floor().clamp(0, v.length - 1)];
    final line =
        'frames ${_timings.length}  ~${fps.toStringAsFixed(0)} fps  '
        'build p50 ${p(build, .5).toStringAsFixed(1)} / p90 ${p(build, .9).toStringAsFixed(1)} ms  '
        'raster p50 ${p(raster, .5).toStringAsFixed(1)} / p90 ${p(raster, .9).toStringAsFixed(1)} ms';
    debugPrint('[paper_flip perf] $line');
    _timings.clear();
    if (mounted && _showStats) setState(() => _perf = line);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFE4E7E1),
      body: Stack(
        children: [
          if (_story)
            const Positioned.fill(child: StoryDemo())
          else
            Positioned.fill(
              child: PaperBook(
                key: ValueKey(_layout),
                pages: _pages,
                layout: _layout,
                controller: _controller,
                onPageChanged: (_, _) => setState(() {}),
              ),
            ),
          Positioned(
            top: 0,
            right: 16,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'single', label: Text('Single')),
                    ButtonSegment(value: 'spread', label: Text('Spread')),
                    ButtonSegment(value: 'story', label: Text('Story')),
                  ],
                  selected: {
                    _story
                        ? 'story'
                        : _layout == PaperBookLayout.single
                        ? 'single'
                        : 'spread',
                  },
                  onSelectionChanged: (v) => _setMode(v.first),
                ),
              ),
            ),
          ),
          if (!_story)
            Positioned(
              left: 16,
              right: 16,
              bottom: 8,
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => _controller.turn(-1),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Text(
                      _layout == PaperBookLayout.single
                          ? '${_controller.page + 1} / ${_controller.sheetCount}'
                          : '${_controller.page} / ${_controller.sheetCount}',
                    ),
                    IconButton(
                      onPressed: () => _controller.turn(1),
                      icon: const Icon(Icons.chevron_right),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _perf,
                        style: const TextStyle(
                          fontSize: 11,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
