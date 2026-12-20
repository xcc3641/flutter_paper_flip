import 'package:flutter_paper_flip/src/book_gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const slop = 18.0;

  test('motion within the slop is undecided', () {
    expect(dragIntent(Offset.zero, slop), DragIntent.undecided);
    expect(dragIntent(const Offset(12, -12), slop), DragIntent.undecided);
  });

  test('mostly sideways past the slop is a page turn, either way', () {
    expect(dragIntent(const Offset(-30, 10), slop), DragIntent.horizontal);
    expect(dragIntent(const Offset(25, -20), slop), DragIntent.horizontal);
  });

  test('mostly up or down past the slop is left to scrolling', () {
    expect(dragIntent(const Offset(5, 40), slop), DragIntent.vertical);
    expect(dragIntent(const Offset(-20, -21), slop), DragIntent.vertical);
  });

  test('an exact diagonal goes to scrolling', () {
    expect(dragIntent(const Offset(30, 30), slop), DragIntent.vertical);
  });
}
