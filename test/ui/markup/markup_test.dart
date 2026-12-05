import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:qa_lens/src/ui/markup/markup.dart';

import 'markup_harness.dart';

void main() {
  group('MarkupFit', () {
    test('a tall image fits the height, centred, with bars at the sides', () {
      final fit = MarkupFit(const Size(300, 900), const Size(400, 600));

      expect(fit.scale, closeTo(600 / 900, 1e-9));
      expect(fit.rect, const Rect.fromLTWH(100, 0, 200, 600));
    });

    test('a wide image fits the width, with bars above and below', () {
      final fit = MarkupFit(const Size(1000, 500), const Size(400, 600));

      expect(fit.rect, const Rect.fromLTWH(0, 200, 400, 200));
    });

    test('screen points map to image pixels and are kept inside the image', () {
      final fit = MarkupFit(const Size(300, 900), const Size(400, 600));

      expect(fit.toImage(const Offset(100, 0)), Offset.zero);
      expect(fit.toImage(const Offset(200, 300)), const Offset(150, 450));
      expect(fit.toImage(const Offset(300, 600)), const Offset(300, 900));
      expect(fit.toImage(const Offset(10, -50)), Offset.zero, reason: 'in the bar, outside the image');
      expect(fit.toImage(const Offset(390, 700)), const Offset(300, 900));
    });
  });

  group('MarkupController', () {
    MarkupController draw(MarkupController c, Offset a, Offset b) {
      c
        ..start(a)
        ..update(b)
        ..end();
      return c;
    }

    test('a mark is added on release, in the picked colour', () {
      final c = MarkupController(imageSize: const Size(300, 900))..color = MarkupPalette.blue;
      c.start(const Offset(10, 10));
      c.update(const Offset(50, 50));
      expect(c.marks, isEmpty, reason: 'still drawing');
      expect(c.current, isNotNull);

      c.end();

      expect(c.current, isNull);
      expect(c.marks.single.color, MarkupPalette.blue);
      expect(c.marks.single.points, [const Offset(10, 10), const Offset(50, 50)]);
    });

    test('Hide is always black, whatever colour is picked', () {
      final c = MarkupController(imageSize: const Size(300, 900))
        ..color = MarkupPalette.yellow
        ..tool = MarkupTool.hide;

      draw(c, const Offset(10, 10), const Offset(50, 50));

      expect(c.marks.single.color, MarkupPalette.hide);
    });

    test('a mark too small to see is dropped', () {
      final c = draw(MarkupController(imageSize: const Size(300, 900)), const Offset(10, 10), const Offset(11, 10));

      expect(c.marks, isEmpty);
      expect(c.canUndo, isFalse);
    });

    test('undo steps back through adds and a clear', () {
      final c = MarkupController(imageSize: const Size(300, 900));
      draw(c, const Offset(10, 10), const Offset(50, 50));
      draw(c, const Offset(60, 60), const Offset(90, 90));
      c.clear();
      expect(c.hasMarks, isFalse);

      c.undo();
      expect(c.marks, hasLength(2), reason: 'the clear is undone');
      c.undo();
      expect(c.marks.single.points.first, const Offset(10, 10));
      c.undo();
      expect(c.marks, isEmpty);
      expect(c.canUndo, isFalse);
    });

    test('marks from an earlier visit can be undone one by one', () {
      final earlier = draw(
        draw(MarkupController(imageSize: const Size(300, 900)), const Offset(10, 10), const Offset(50, 50)),
        const Offset(60, 60),
        const Offset(90, 90),
      ).marks;
      final c = MarkupController(imageSize: const Size(300, 900), marks: earlier);

      expect(c.canUndo, isTrue);
      c.undo();
      expect(c.marks.single.points.first, const Offset(10, 10));
      c.undo();
      expect(c.marks, isEmpty);
      expect(c.canUndo, isFalse);
    });

    test('the stroke grows with the image', () {
      expect(MarkupController.strokeWidthFor(const Size(1080, 2400)), 9);
      expect(MarkupController.strokeWidthFor(const Size(100, 100)), 2, reason: 'never thinner than 2 px');
    });
  });

  test('a Hide box covers every pixel it touches', () {
    expect(hideRect(const Offset(10.6, 20.2), const Offset(5.4, 30.9)), const Rect.fromLTRB(5, 20, 11, 31));
  });

  group('pngSize', () {
    test('reads the size from the header', () {
      expect(pngSize(screenshotPng()), Size(imageWidth.toDouble(), imageHeight.toDouble()));
    });

    test('is null for anything that is not a PNG', () {
      expect(pngSize(Uint8List.fromList(List.filled(40, 0))), isNull);
      expect(pngSize(Uint8List(8)), isNull);
    });
  });
}
