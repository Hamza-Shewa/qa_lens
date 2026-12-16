import 'package:material_ui/material_ui.dart';

import '../l10n/qa_strings.dart';
import '../text_direction_of.dart';
import '../theme/qa_colors.dart';

/// A department, typed freely or picked from [departments] with the arrow at
/// the end of the field. What is typed need not be on the list.
class DepartmentField extends StatelessWidget {
  const DepartmentField({
    super.key,
    required this.controller,
    required this.departments,
    required this.label,
    this.helper,
    this.unset,
    this.textInputAction,
  });

  final TextEditingController controller;

  /// The suggestions, in this order. Without any, the field is only typed in.
  final List<String> departments;
  final String label;
  final String? helper;

  /// The value that stands for no department, such as "Unknown". It is offered
  /// first, and a tap selects it so that typing replaces it.
  final String? unset;
  final TextInputAction? textInputAction;

  /// Long enough for a team's full name, short enough for a chip.
  static const maxLength = 40;

  @override
  Widget build(BuildContext context) {
    final strings = QaStrings.of(context);
    final screen = Directionality.of(context);
    return ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onTap: value.text == unset ? _selectAll : null,
        // An Arabic department reads right to left on an English screen too,
        // but stays under its label, away from the arrow.
        textDirection: textDirectionOf(value.text) ?? screen,
        textAlign: _startOf(screen),
        textCapitalization: TextCapitalization.words,
        textInputAction: textInputAction,
        maxLength: maxLength,
        decoration: InputDecoration(
          labelText: label,
          hintText: strings.departmentHint,
          helperText: helper,
          helperMaxLines: 2,
          // The limit is a guard, not something to count down to.
          counterText: '',
          suffixIcon: departments.isEmpty ? null : _menu(context, strings, value.text.trim()),
        ),
      ),
    );
  }

  void _selectAll() => controller.selection = TextSelection(baseOffset: 0, extentOffset: controller.text.length);

  static TextAlign _startOf(TextDirection screen) => screen == TextDirection.rtl ? TextAlign.right : TextAlign.left;

  /// A route, not an overlay: back closes the menu and not the form under it.
  Widget _menu(BuildContext context, QaStrings strings, String current) => PopupMenuButton<String>(
    tooltip: strings.chooseDepartment,
    icon: const Icon(Icons.arrow_drop_down),
    position: PopupMenuPosition.under,
    onSelected: (picked) => controller.value = TextEditingValue(
      text: picked,
      selection: TextSelection.collapsed(offset: picked.length),
    ),
    itemBuilder: (context) => [
      for (final department in [?unset, ...departments])
        PopupMenuItem(
          value: department,
          child: Semantics(
            selected: department == current,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    department,
                    textDirection: textDirectionOf(department),
                    textAlign: _startOf(Directionality.of(context)),
                  ),
                ),
                if (department == current) Icon(Icons.check, size: 20, color: QaColors.of(context).accent),
              ],
            ),
          ),
        ),
    ],
  );
}
