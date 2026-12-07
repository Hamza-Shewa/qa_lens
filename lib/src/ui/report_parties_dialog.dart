import 'package:material_ui/material_ui.dart';

import '../domain/report_parties.dart';
import '../qa_lens_config.dart';
import 'l10n/qa_strings.dart';
import 'text_direction_of.dart';
import 'theme/qa_colors.dart';

/// Asks who a report is from and who it is for. Null when the tester
/// cancels. [initial] fills the fields in; a department that is not in
/// [departments] (any more) has to be picked again.
Future<ReportParties?> askReportParties(
  BuildContext context, {
  required List<String> departments,
  ReportParties? initial,
}) => showDialog<ReportParties>(
  context: context,
  builder: (_) => ReportPartiesDialog(
    // An empty list could never be answered; the config asserts against it.
    departments: departments.isEmpty ? QaLensConfig.defaultReportDepartments : departments,
    initial: initial,
  ),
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
  late String? _fromDepartment = _offered(widget.initial?.from.department);
  late String? _toDepartment = _offered(widget.initial?.to.department);

  String? _offered(String? department) => widget.departments.contains(department) ? department : null;

  @override
  void initState() {
    super.initState();
    // Continue follows what is typed, and each name its own direction.
    _fromName.addListener(_changed);
    _toName.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _fromName.dispose();
    _toName.dispose();
    super.dispose();
  }

  ReportParty? _party(TextEditingController name, String? department) {
    final typed = name.text.trim();
    return typed.isEmpty || department == null ? null : ReportParty(name: typed, department: department);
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
            onDepartment: (value) => setState(() => _fromDepartment = value),
            nameAction: TextInputAction.next,
          ),
          const SizedBox(height: 24),
          _PartyFields(
            title: strings.reportTo,
            name: _toName,
            department: _toDepartment,
            departments: widget.departments,
            onDepartment: (value) => setState(() => _toDepartment = value),
            nameAction: TextInputAction.done,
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
    required this.onDepartment,
    required this.nameAction,
  });

  final String title;
  final TextEditingController name;
  final String? department;
  final List<String> departments;
  final ValueChanged<String?> onDepartment;
  final TextInputAction nameAction;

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
          // An Arabic name reads right to left on an English screen too.
          textDirection: textDirectionOf(name.text) ?? Directionality.of(context),
          textCapitalization: TextCapitalization.words,
          textInputAction: nameAction,
          autofillHints: const [AutofillHints.name],
          decoration: InputDecoration(labelText: strings.partyName),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: department,
          isExpanded: true,
          decoration: InputDecoration(labelText: strings.partyDepartment),
          items: [for (final d in departments) DropdownMenuItem(value: d, child: Text(d))],
          onChanged: onDepartment,
        ),
      ],
    );
  }
}
