import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';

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
      title: const Text('Add Problem'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          labelText: 'Problem description',
          hintText: 'e.g. Type 2 Diabetes Mellitus',
        ),
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Add'),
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
