import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';

/// Renders a CodeableConcept as a chip or text.
class CodingChip extends StatelessWidget {
  const CodingChip({required this.concept, super.key});

  final CodeableConcept concept;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(concept.display),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );
  }
}

/// Renders a CodeableConcept as inline text.
class CodingText extends StatelessWidget {
  const CodingText({required this.concept, this.style, super.key});

  final CodeableConcept concept;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Text(concept.display, style: style);
  }
}
