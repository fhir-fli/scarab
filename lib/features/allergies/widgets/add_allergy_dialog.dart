import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';

class AddAllergyDialog extends StatefulWidget {
  const AddAllergyDialog({super.key});

  @override
  State<AddAllergyDialog> createState() => _AddAllergyDialogState();
}

class _AddAllergyDialogState extends State<AddAllergyDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add Allergy'),
      content: TextField(
        controller: _controller,
        decoration: const InputDecoration(
          labelText: 'Allergen',
          hintText: 'e.g. Penicillin',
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
