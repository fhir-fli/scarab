import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';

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
      title: Text(context.l10n.addAllergyTitle),
      content: TextField(
        controller: _controller,
        decoration: InputDecoration(
          labelText: context.l10n.addAllergyLabel,
          hintText: context.l10n.addAllergyHint,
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
