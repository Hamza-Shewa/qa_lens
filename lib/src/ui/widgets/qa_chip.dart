import 'package:material_ui/material_ui.dart';

import '../../domain/capture.dart';
import '../l10n/qa_strings.dart';
import '../theme/qa_colors.dart';

/// A small status label: text and an optional icon on a tint, radius 6.
/// Colour never carries the meaning alone; the label always says it.
class QaChip extends StatelessWidget {
  const QaChip({
    super.key,
    required this.label,
    required this.color,
    required this.tint,
    this.icon,
    this.outlined = false,
  });

  factory QaChip.failed(BuildContext context, String label) {
    final c = QaColors.of(context);
    return QaChip(label: label, color: c.status5xx, tint: c.status5xxTint);
  }

  factory QaChip.warning(BuildContext context, String label, {IconData? icon}) {
    final c = QaColors.of(context);
    return QaChip(label: label, color: c.status4xx, tint: c.status4xxTint, icon: icon);
  }

  factory QaChip.duplicate(BuildContext context, String label) => QaChip.warning(context, label, icon: Icons.repeat);

  factory QaChip.blocker(BuildContext context, String label) {
    final c = QaColors.of(context);
    return QaChip(label: label, color: c.onBlocker, tint: c.blockerFill, icon: Icons.flag_outlined);
  }

  /// The departments that should fix a capture, in neutral colours: they are
  /// names, not a state. Outlined, as the tint is the page's own in the dark.
  factory QaChip.responsible(BuildContext context, List<String> departments) {
    final c = QaColors.of(context);
    final strings = QaStrings.of(context);
    // A department may be in the other script than the screen.
    final names = strings.responsibleNames(departments).map((name) => '\u2068$name\u2069').join(' · ');
    return QaChip(
      label: '${strings.responsible}: $names',
      color: c.muted,
      tint: c.sunken,
      outlined: true,
      icon: Icons.group_outlined,
    );
  }

  factory QaChip.status(BuildContext context, int? code, String label) {
    final s = QaColors.of(context).status(code);
    return QaChip(label: label, color: s.text, tint: s.tint);
  }

  final String label;
  final Color color;
  final Color tint;
  final IconData? icon;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium!.copyWith(color: color);
    return Container(
      constraints: const BoxConstraints(minHeight: 24),
      padding: EdgeInsetsDirectional.only(start: icon == null ? 8 : 6, end: 8, top: 2, bottom: 2),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(6),
        border: outlined ? Border.all(color: color) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[ExcludeSemantics(child: Icon(icon, size: 16, color: color)), const SizedBox(width: 4)],
          Flexible(child: Text(label, style: style)),
        ],
      ),
    );
  }
}

/// One response rule's verdict on a call: the rule's name (or `type = 3`)
/// and what it means, in the outcome's colour with its own icon.
class WatcherChip extends StatelessWidget {
  const WatcherChip({super.key, required this.verdict});

  final CallVerdict verdict;

  static IconData iconFor(QaOutcome outcome) => switch (outcome) {
    QaOutcome.success => Icons.check_circle_outline,
    QaOutcome.info => Icons.info_outline,
    QaOutcome.warning => Icons.warning_amber_rounded,
    QaOutcome.error => Icons.error_outline,
    QaOutcome.serverError => Icons.dns_outlined,
  };

  /// The status whose colour an outcome takes.
  static int toneOf(QaOutcome outcome) => switch (outcome) {
    QaOutcome.success => 200,
    QaOutcome.info => 300,
    QaOutcome.warning => 400,
    QaOutcome.error || QaOutcome.serverError => 500,
  };

  @override
  Widget build(BuildContext context) {
    final tone = QaColors.of(context).status(toneOf(verdict.outcome));
    final word = QaStrings.of(context).outcomeWord(verdict.outcome);
    return QaChip(
      // The rule's own text (a field name, `type = 3`) runs left to right.
      label: '\u2068${verdict.label}\u2069 · $word',
      color: tone.text,
      tint: tone.tint,
      icon: iconFor(verdict.outcome),
    );
  }
}

/// Which side most likely caused a failed call: app, backend or network.
class IssueChip extends StatelessWidget {
  const IssueChip({super.key, required this.call});

  /// A failed call: the chip shows its [CapturedCall.issue], and says so when
  /// the tester picked it.
  final CapturedCall call;

  @override
  Widget build(BuildContext context) {
    final c = QaColors.of(context);
    final origin = call.issue ?? QaIssueOrigin.unknown;
    final unknown = origin == QaIssueOrigin.unknown;
    return QaChip(
      label: QaStrings.of(context).causeLabel(call),
      // No blame without a cause: grey, not red.
      color: unknown ? c.muted : c.status5xx,
      tint: unknown ? c.sunken : c.status5xxTint,
      outlined: true,
      icon: switch (origin) {
        QaIssueOrigin.app => Icons.smartphone,
        QaIssueOrigin.backend => Icons.dns_outlined,
        QaIssueOrigin.network => Icons.wifi_off,
        QaIssueOrigin.unknown => Icons.help_outline,
      },
    );
  }
}

/// The persistent "Secrets visible" chip shown while redaction is off. It is
/// a status, not a button, and cannot be dismissed.
class SecretsVisibleChip extends StatelessWidget {
  const SecretsVisibleChip({super.key, required this.label, required this.description});

  final String label;
  final String description;

  @override
  Widget build(BuildContext context) {
    final c = QaColors.of(context);
    return Semantics(
      container: true,
      label: description,
      child: ExcludeSemantics(
        child: QaChip(
          label: label,
          color: c.status4xx,
          tint: c.status4xxTint,
          icon: Icons.visibility_outlined,
          outlined: true,
        ),
      ),
    );
  }
}

/// A route, URL or file:line: monospace, left to right even in an Arabic
/// page, on the sunken colour.
class CodeBox extends StatelessWidget {
  const CodeBox({super.key, required this.text, this.color, this.size = 13});

  final String text;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = QaColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: c.sunken, borderRadius: BorderRadius.circular(8)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Text(
          text,
          textAlign: Directionality.of(context) == TextDirection.rtl ? TextAlign.right : TextAlign.left,
          style: TextStyle(
            fontFamily: 'JetBrainsMono',
            package: 'qa_lens',
            fontSize: size,
            height: 20 / size,
            color: color ?? c.text,
          ),
        ),
      ),
    );
  }
}
