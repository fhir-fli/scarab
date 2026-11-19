import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';

/// A row displaying patient summary info: name, DOB/age, sex, MRN, phone.
///
/// Used in patient lists, search results, and recent patients.
class PatientRow extends StatelessWidget {
  const PatientRow({
    required this.patient,
    required this.onTap,
    this.trailing,
    super.key,
  });

  final Patient patient;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final phone = patient.telecom
        ?.where((t) => t.system == ContactPointSystem.phone)
        .firstOrNull
        ?.value
        ?.valueString;

    return ListTile(
      leading: CircleAvatar(
        child: Text(
          patient.displayName.isNotEmpty
              ? patient.displayName[0].toUpperCase()
              : '?',
        ),
      ),
      title: Text(patient.displayName),
      subtitle: _buildSubtitle(phone),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  Widget _buildSubtitle(String? phone) {
    final parts = <String>[
      if (patient.birthDateDisplay != null) patient.birthDateDisplay!,
      if (patient.genderDisplay.isNotEmpty) patient.genderDisplay,
      if (patient.mrn != null) patient.mrn!,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (parts.isNotEmpty) Text(parts.join(' · ')),
        if (phone != null) Text(phone),
      ],
    );
  }
}
