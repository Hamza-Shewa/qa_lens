import 'package:flutter/widgets.dart';

/// Gives a control the ID by which automated tests find it. A screen reader
/// does not read it out.
extension WithSemanticId on Widget {
  Widget withId(String semanticId) => MergeSemantics(
    child: Semantics(identifier: semanticId, child: this),
  );

  /// For a control that holds others, which stay controls of their own.
  Widget withGroupId(String semanticId) =>
      Semantics(identifier: semanticId, child: this);

  /// For the `leading` of an AppBar, which stretches all but a bare IconButton.
  Widget asLeading(String semanticId) => Center(child: withId(semanticId));
}
