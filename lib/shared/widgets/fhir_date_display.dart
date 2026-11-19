import 'package:material_ui/material_ui.dart';

/// Renders a FHIR date/dateTime string in a human-friendly format.
class FhirDateDisplay extends StatelessWidget {
  const FhirDateDisplay({required this.date, this.style, super.key});

  final String? date;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (date == null || date!.isEmpty) {
      return Text('—', style: style);
    }
    return Text(date!, style: style);
  }
}
