import 'package:material_ui/material_ui.dart';

import '../domain/report_parties.dart';
import 'l10n/qa_strings.dart';
import 'text_direction_of.dart';
import 'theme/qa_colors.dart';
import 'widgets/department_field.dart';

/// Asks who a report is from and who it is for. Null when the tester
/// cancels. [departments] are suggestions: any other can be typed. [initial]
/// fills the fields in.
Future<ReportParties?> askReportParties(
  BuildContext context, {
  required List<String> departments,
  ReportParties? initial,
}) => showDialog<ReportParties>(
  context: context,
  builder: (_) => ReportPartiesDialog(departments: departments, initial: initial),
);

/// The question before a report: From (name, department) and To (name,
/// department), all four needed.
class ReportPartiesDialog extends StatefulWidget {
  const ReportPartiesDialog({super.key, required this.departments, this.initial});

  final List<String> departments;
  final ReportParties? initial;

  @override
  State<ReportPartiesDialog> createState() => _ReportPartiesDialogState();
}

class _ReportPartiesDialogState extends State<ReportPartiesDialog> {
  late final _fromName = TextEditingController(text: widget.initial?.from.name);
  late final _toName = TextEditingController(text: widget.initial?.to.name);
  late final _fromDepartment = TextEditingController(text: widget.initial?.from.department);
  late final _toDepartment = TextEditingController(text: widget.initial?.to.department);

  final _toNameFocus = FocusNode();

  late final _fields = [_fromName, _fromDepartment, _toName, _toDepartment];

  @override
  void initState() {
    super.initState();
    // Continue follows what is typed, and each name its own direction.
    for (final field in _fields) {
      field.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    _toNameFocus.dispose();
    super.dispose();
  }

  ReportParty? _party(TextEditingController name, TextEditingController department) {
    final party = ReportParty(name: name.text, department: department.text).trimmed;
    return party.name.isEmpty || party.department.isEmpty ? null : party;
  }

  ReportParties? get _parties {
    final from = _party(_fromName, _fromDepartment);
    final to = _party(_toName, _toDepartment);
    return from == null || to == null ? null : ReportParties(from: from, to: to);
  }

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final parties = _parties;
    return AlertDialog(
      scrollable: true,
      title: Text(strings.reportPartiesTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PartyFields(
            title: strings.reportFrom,
            name: _fromName,
            department: _fromDepartment,
            departments: widget.departments,
            lastAction: TextInputAction.next,
            next: _toNameFocus,
          ),
          const SizedBox(height: 24),
          _PartyFields(
            title: strings.reportTo,
            name: _toName,
            nameFocus: _toNameFocus,
            department: _toDepartment,
            departments: widget.departments,
            lastAction: TextInputAction.done,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(strings.cancel)),
        FilledButton(
          onPressed: parties == null ? null : () => Navigator.pop(context, parties),
          child: Text(strings.continueAction),
        ),
      ],
    );
  }
}

/// A heading, a name and a department.
class _PartyFields extends StatelessWidget {
  const _PartyFields({
    required this.title,
    required this.name,
    required this.department,
    required this.departments,
    required this.lastAction,
    this.nameFocus,
    this.next,
  });

  final String title;
  final TextEditingController name;
  final TextEditingController department;
  final List<String> departments;

  /// The keyboard's action on the department, the last field here.
  final TextInputAction lastAction;
  final FocusNode? nameFocus;

  /// The field after the department, if any.
  final FocusNode? next;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: text.titleSmall!.copyWith(color: QaColors.of(context).muted)),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: name,
          focusNode: nameFocus,
          // An Arabic name reads right to left on an English screen too.
          textDirection: textDirectionOf(name.text) ?? Directionality.of(context),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.name],
          decoration: InputDecoration(labelText: strings.partyName),
        ),
        const SizedBox(height: 12),
        DepartmentField(
          controller: department,
          departments: departments,
          label: strings.partyDepartment,
          textInputAction: lastAction,
          next: next,
        ),
      ],
    );
  }
}
