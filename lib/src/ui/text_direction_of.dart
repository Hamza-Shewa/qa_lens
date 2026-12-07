import 'dart:ui' show TextDirection;

final _letter = RegExp(r'\p{L}', unicode: true);

// The tatweel stretches Arabic words but belongs to no script of its own.
final _rightToLeft = RegExp(
  r'[\p{Script=Arabic}\p{Script=Hebrew}\p{Script=Syriac}\p{Script=Thaana}\p{Script=Nko}ـ]',
  unicode: true,
);

/// The direction of [text] a tester typed, taken from its first letter, as
/// `dir="auto"` does in the HTML report. The screen's language does not
/// matter: an English note in an Arabic app still reads left to right.
///
/// Null when there is no letter yet, so the screen's own direction applies.
TextDirection? textDirectionOf(String text) {
  final letter = _letter.firstMatch(text)?.group(0);
  if (letter == null) return null;
  return _rightToLeft.hasMatch(letter) ? TextDirection.rtl : TextDirection.ltr;
}
