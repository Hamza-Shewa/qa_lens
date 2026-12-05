import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// The mark-up tools. [hide] covers an area with an opaque box, to keep
/// personal data out of a shared report.
enum MarkupTool { pen, box, arrow, hide }

/// The colours a tester can draw with. They are part of the image, so they
/// do not follow the light or dark theme.
abstract final class MarkupPalette {
  static const red = ui.Color(0xFFDC2626);
  static const yellow = ui.Color(0xFFFACC15);
  static const blue = ui.Color(0xFF2563EB);
  static const black = ui.Color(0xFF000000);

  static const colours = [red, yellow, blue, black];

  /// What [MarkupTool.hide] fills with, whatever colour is picked. A solid
  /// fill, not a blur: a blur can be reversed.
  static const hide = ui.Color(0xFF000000);
}

/// One mark, in the screenshot's own pixels: [points] is the whole stroke
/// for the pen, and the start and end for the other tools.
@immutable
class Mark {
  Mark({required this.tool, required this.color, required List<ui.Offset> points}) : points = List.unmodifiable(points);

  final MarkupTool tool;
  final ui.Color color;
  final List<ui.Offset> points;

  Mark _extend(ui.Offset p) =>
      Mark(tool: tool, color: color, points: tool == MarkupTool.pen ? [...points, p] : [points.first, p]);
}

/// What the editor returns from Done: the marked-up PNG and the marks, so
/// the editor can be opened again with them.
@immutable
class MarkupResult {
  MarkupResult({required this.png, required List<Mark> marks}) : marks = List.unmodifiable(marks);

  final Uint8List png;
  final List<Mark> marks;
}

/// Where a screenshot of [image] size sits when it is shown as large as it
/// fits in [viewport], centred, without changing its shape.
@immutable
class MarkupFit {
  factory MarkupFit(ui.Size image, ui.Size viewport) {
    final scale = math.min(viewport.width / image.width, viewport.height / image.height);
    final width = image.width * scale;
    final height = image.height * scale;
    return MarkupFit._(
      image,
      scale,
      ui.Rect.fromLTWH((viewport.width - width) / 2, (viewport.height - height) / 2, width, height),
    );
  }

  const MarkupFit._(this.image, this.scale, this.rect);

  final ui.Size image;

  /// Screen units per image pixel.
  final double scale;

  /// The image on screen, in the viewport's coordinates.
  final ui.Rect rect;

  /// A point on screen, in image pixels, kept inside the image.
  ui.Offset toImage(ui.Offset screen) => ui.Offset(
    ((screen.dx - rect.left) / scale).clamp(0, image.width),
    ((screen.dy - rect.top) / scale).clamp(0, image.height),
  );
}

/// The marks being drawn, and the undo history.
class MarkupController extends ChangeNotifier {
  /// [marks] come from an earlier visit; each of them can be undone too.
  MarkupController({required this.imageSize, List<Mark> marks = const []}) : _marks = List.unmodifiable(marks) {
    for (var i = 0; i < marks.length; i++) {
      _history.add(List.unmodifiable(marks.take(i)));
    }
  }

  final ui.Size imageSize;

  List<Mark> get marks => _marks;
  List<Mark> _marks;

  /// The mark under the finger, not yet added.
  Mark? get current => _current;
  Mark? _current;

  /// Earlier states of [marks]: each add and each clear can be undone.
  final _history = <List<Mark>>[];

  MarkupTool get tool => _tool;
  MarkupTool _tool = MarkupTool.pen;
  set tool(MarkupTool value) {
    if (value == _tool) return;
    _tool = value;
    notifyListeners();
  }

  ui.Color get color => _color;
  ui.Color _color = MarkupPalette.red;
  set color(ui.Color value) {
    if (value == _color) return;
    _color = value;
    notifyListeners();
  }

  bool get hasMarks => _marks.isNotEmpty;
  bool get canUndo => _history.isNotEmpty;

  /// Pen strokes and outlines, in image pixels: thick enough to see in a
  /// report, the same on screen and in the saved image.
  double get strokeWidth => strokeWidthFor(imageSize);

  static double strokeWidthFor(ui.Size image) => math.max(2, image.shortestSide / 120);

  void start(ui.Offset point) {
    _current = Mark(tool: _tool, color: _tool == MarkupTool.hide ? MarkupPalette.hide : _color, points: [point]);
    notifyListeners();
  }

  void update(ui.Offset point) {
    final current = _current;
    if (current == null) return;
    _current = current._extend(point);
    notifyListeners();
  }

  /// Adds the mark being drawn, unless it is too small to see.
  void end() {
    final current = _current;
    if (current == null) return;
    _current = null;
    if (_visible(current)) _set([..._marks, current]);
    notifyListeners();
  }

  void cancel() {
    if (_current == null) return;
    _current = null;
    notifyListeners();
  }

  void undo() {
    if (_history.isEmpty) return;
    _marks = _history.removeLast();
    notifyListeners();
  }

  void clear() {
    if (_marks.isEmpty) return;
    _set(const []);
    notifyListeners();
  }

  void _set(List<Mark> marks) {
    _history.add(_marks);
    _marks = List.unmodifiable(marks);
  }

  bool _visible(Mark mark) {
    if (mark.points.length < 2) return false;
    final bounds = mark.points.skip(1).fold(ui.Rect.fromPoints(mark.points.first, mark.points.first), _expand);
    return bounds.longestSide >= 2;
  }

  static ui.Rect _expand(ui.Rect r, ui.Offset p) => r.expandToInclude(ui.Rect.fromPoints(p, p));
}

/// Paints [marks] in image pixels on [canvas]; used both for the editor and
/// for the saved image, so they always match.
void paintMarks(ui.Canvas canvas, ui.Size image, Iterable<Mark> marks) {
  final width = MarkupController.strokeWidthFor(image);
  for (final mark in marks) {
    final points = mark.points;
    if (points.length < 2) continue;
    final stroke = ui.Paint()
      ..color = mark.color
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round;
    switch (mark.tool) {
      case MarkupTool.pen:
        final path = ui.Path()..moveTo(points.first.dx, points.first.dy);
        for (final p in points.skip(1)) {
          path.lineTo(p.dx, p.dy);
        }
        canvas.drawPath(path, stroke);
      case MarkupTool.box:
        canvas.drawRect(ui.Rect.fromPoints(points.first, points.last), stroke..strokeJoin = ui.StrokeJoin.miter);
      case MarkupTool.arrow:
        _paintArrow(canvas, points.first, points.last, width, mark.color);
      case MarkupTool.hide:
        canvas.drawRect(
          hideRect(points.first, points.last),
          ui.Paint()
            ..color = mark.color
            ..isAntiAlias = false,
        );
    }
  }
}

/// A Hide box grown to whole pixels, so no pixel at its edge stays partly
/// visible.
ui.Rect hideRect(ui.Offset a, ui.Offset b) {
  final r = ui.Rect.fromPoints(a, b);
  return ui.Rect.fromLTRB(
    r.left.floorToDouble(),
    r.top.floorToDouble(),
    r.right.ceilToDouble(),
    r.bottom.ceilToDouble(),
  );
}

void _paintArrow(ui.Canvas canvas, ui.Offset from, ui.Offset to, double width, ui.Color color) {
  final delta = to - from;
  final length = delta.distance;
  if (length == 0) return;
  final direction = delta / length;
  final head = math.min(width * 4.5, length * 0.6);
  final normal = ui.Offset(-direction.dy, direction.dx);
  final base = to - direction * head;
  canvas.drawLine(
    from,
    base + direction * (width / 2),
    ui.Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = ui.StrokeCap.round,
  );
  final half = head * 0.55;
  canvas.drawPath(
    ui.Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo(base.dx + normal.dx * half, base.dy + normal.dy * half)
      ..lineTo(base.dx - normal.dx * half, base.dy - normal.dy * half)
      ..close(),
    ui.Paint()..color = color,
  );
}

/// The width and height in a PNG's header, or null when [bytes] is not a
/// PNG. Read without decoding the image, so the editor opens at once.
ui.Size? pngSize(Uint8List bytes) {
  const signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52];
  if (bytes.length < 24) return null;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[i] != signature[i]) return null;
  }
  final data = ByteData.sublistView(bytes);
  final width = data.getUint32(16);
  final height = data.getUint32(20);
  if (width == 0 || height == 0) return null;
  return ui.Size(width.toDouble(), height.toDouble());
}

/// Draws [marks] over [png] at its full pixel size and encodes the result as
/// a PNG. With no marks, [png] itself comes back, unchanged.
Future<Uint8List> renderMarkup(Uint8List png, List<Mark> marks) async {
  if (marks.isEmpty) return png;
  final codec = await ui.instantiateImageCodec(png);
  final ui.Image source;
  try {
    source = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  final size = ui.Size(source.width.toDouble(), source.height.toDouble());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Offset.zero & size);
  canvas.drawImage(source, ui.Offset.zero, ui.Paint()..filterQuality = ui.FilterQuality.none);
  paintMarks(canvas, size, marks);
  final picture = recorder.endRecording();
  final ui.Image result;
  try {
    result = await picture.toImage(source.width, source.height);
  } finally {
    picture.dispose();
    source.dispose();
  }
  try {
    final data = await result.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw StateError('The marked-up screenshot could not be encoded');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    result.dispose();
  }
}
