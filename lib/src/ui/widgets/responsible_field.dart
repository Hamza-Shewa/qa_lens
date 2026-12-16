import 'package:material_ui/material_ui.dart';

import '../l10n/qa_strings.dart';
import '../text_direction_of.dart';
import '../theme/qa_colors.dart';
import 'department_field.dart';

/// Who is responsible for a capture: a checkbox for each department, as more
/// than one may have to fix it, and a field to add one that is not listed.
/// With none ticked it is unknown.
class ResponsibleField extends StatelessWidget {
  const ResponsibleField({
    super.key,
    required this.departments,
    required this.ticked,
    required this.onToggle,
    required this.other,
    required this.onAdd,
  });

  /// The checkboxes, in this order.
  final List<String> departments;

  /// Those of [departments] that are ticked.
  final Set<String> ticked;
  final ValueChanged<String> onToggle;

  /// The department being typed, if any.
  final TextEditingController other;

  /// Adds what [other] holds to the list, ticked.
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The heading of the group: the boxes alone only say a name.
        Semantics(header: true, child: Text(strings.responsible, style: text.labelLarge)),
        const SizedBox(height: 4),
        Text(strings.responsibleHelper, style: text.bodySmall),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final department in departments)
              _DepartmentBox(
                department: department,
                ticked: ticked.contains(department),
                onTap: () => onToggle(department),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ValueListenableBuilder(valueListenable: other, builder: (context, value, _) => _other(context, value.text)),
      ],
    );
  }

  Widget _other(BuildContext context, String typed) {
    final strings = QaStrings.of(context);
    final screen = Directionality.of(context);
    return TextField(
      controller: other,
      onSubmitted: (_) => onAdd(),
      // As in DepartmentField: the name's own direction, under its label.
      textDirection: textDirectionOf(typed) ?? screen,
      textAlign: screen == TextDirection.rtl ? TextAlign.right : TextAlign.left,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      maxLength: DepartmentField.maxLength,
      decoration: InputDecoration(
        labelText: strings.otherDepartment,
        hintText: strings.otherDepartmentHint,
        counterText: '',
        suffixIcon: IconButton(
          tooltip: strings.addDepartment,
          style: IconButton.styleFrom(disabledForegroundColor: QaColors.of(context).text.withValues(alpha: 0.38)),
          onPressed: QaStrings.namedDepartment(typed) == null ? null : onAdd,
          icon: const Icon(Icons.add),
        ),
      ),
    );
  }
}

/// A checkbox and its department, 48 dp high; all of it toggles.
class _DepartmentBox extends StatelessWidget {
  const _DepartmentBox({required this.department, required this.ticked, required this.onTap});

  final String department;
  final bool ticked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // The keyboard stops once, on the whole of it.
              ExcludeFocus(
                // The row is the touch target, so the box itself can line up
                // with the heading.
                child: SizedBox.square(
                  dimension: 24,
                  child: Checkbox(
                    value: ticked,
                    onChanged: (_) => onTap(),
                    side: ticked ? null : BorderSide(color: QaColors.of(context).control, width: 2),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  department,
                  textDirection: textDirectionOf(department),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
