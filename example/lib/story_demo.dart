import 'package:flutter/material.dart';
import 'package:flutter_paper_flip/flutter_paper_flip.dart';

/// Reading-app style book: live pages that scroll and take taps, rounded
/// page corners on a transparent background, and a lock that refuses to turn
/// forward until the reader unlocks it.
class StoryDemo extends StatefulWidget {
  const StoryDemo({super.key});

  @override
  State<StoryDemo> createState() => _StoryDemoState();
}

const _paper = Color(0xFFFFFBF2);

class _StoryDemoState extends State<StoryDemo> {
  bool _locked = false;
  int _page = 0;

  late final List<Widget> _pages = [
    for (var i = 0; i < _chapters.length; i++)
      _StoryPage(number: i + 1, chapter: _chapters[i]),
  ];

  void _blocked() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Locked: unlock to turn forward'),
          duration: Duration(milliseconds: 1200),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFBFD9E8), Color(0xFFF1E2C8)],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          // The page sits between the top and bottom bars; the book widget
          // fills the screen so the curl has room to rise.
          final top = padding.top + 64;
          final bottom = padding.bottom + 64;
          final width = (box.maxWidth - 40).clamp(0.0, 520.0);
          final height = (box.maxHeight - top - bottom).clamp(
            0.0,
            width * 2.12,
          );
          final rect = Rect.fromLTWH(
            (box.maxWidth - width) / 2,
            top,
            width,
            height,
          );
          return Stack(
            children: [
              Positioned.fill(
                child: PaperBook(
                  pages: _pages,
                  layout: PaperBookLayout.single,
                  pageRect: rect,
                  style: const PaperBookStyle(
                    background: Color(0x00000000),
                    paperColor: _paper,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(20),
                      topRight: Radius.circular(42),
                      bottomLeft: Radius.circular(12),
                      bottomRight: Radius.circular(12),
                    ),
                  ),
                  canTurnForward: () => !_locked,
                  onForwardBlocked: _blocked,
                  onPageChanged: (page, _) => setState(() => _page = page),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: padding.bottom + 8,
                child: Row(
                  children: [
                    Text('${_page + 1} / ${_pages.length}'),
                    const Spacer(),
                    const Text('Lock forward'),
                    Switch(
                      value: _locked,
                      onChanged: (v) => setState(() => _locked = v),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StoryPage extends StatefulWidget {
  const _StoryPage({required this.number, required this.chapter});
  final int number;
  final String chapter;

  @override
  State<_StoryPage> createState() => _StoryPageState();
}

class _StoryPageState extends State<_StoryPage> {
  String? _word;

  @override
  Widget build(BuildContext context) {
    final words = widget.chapter.split(' ');
    return ColoredBox(
      color: _paper,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(26, 30, 26, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chapter ${widget.number}',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: Color(0xFF2B2A28),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _word == null ? 'Tap a word' : 'You tapped “$_word”',
              style: const TextStyle(fontSize: 13, color: Color(0xFF8A847A)),
            ),
            const SizedBox(height: 18),
            for (var paragraph = 0; paragraph < 7; paragraph++) ...[
              Wrap(
                runSpacing: 4,
                children: [
                  for (final w in words)
                    GestureDetector(
                      onTap: () => setState(() => _word = w),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: w == _word
                              ? const Color(0xFFFFE08A)
                              : const Color(0x00000000),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '$w ',
                          style: const TextStyle(
                            fontSize: 19,
                            height: 1.5,
                            color: Color(0xFF3A3834),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ],
        ),
      ),
    );
  }
}

const _chapters = [
  'The lighthouse keeper counted the boats every evening and wrote their '
      'names in a small blue book.',
  'One night a boat came in with no name at all, only a lantern swinging '
      'from its mast.',
  'Its captain was a girl who said she had sailed from the edge of the map '
      'to ask for directions.',
  'The keeper opened his blue book and found that every page was already '
      'full of her questions.',
  'So they drew a new map together, island by island, until the lantern '
      'burned down to a glow.',
  'In the morning the boat was gone, and the last page of the book had a '
      'name on it at last.',
];
