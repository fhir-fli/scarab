import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';

/// A simple dialog for adding a new problem by entering a text description.
///
/// In a future phase this will integrate with a terminology search (SNOMED CT)
/// to provide coded values.
class AddProblemDialog extends StatefulWidget {
  const AddProblemDialog({super.key});

  @override
  State<AddProblemDialog> createState() => _AddProblemDialogState();
}

class _AddProblemDialogState extends State<AddProblemDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.l10n.addProblemTitle),
      content: TextField(
        controller: _controller,
        decoration: InputDecoration(
          labelText: context.l10n.addProblemLabel,
          hintText: context.l10n.addProblemHint,
        ),
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(context.l10n.add),
        ),
      ],
    );
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    Navigator.of(context).pop(
      CodeableConcept(text: FhirString(text)),
    );
  }
}
