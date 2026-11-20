import 'package:fhir_r4/fhir_r4.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/l10n_fhir.dart';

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
    final l10n = context.l10n;
    final name = l10n.patientName(patient);
    final phone = patient.telecom
        ?.where((t) => t.system == ContactPointSystem.phone)
        .firstOrNull
        ?.value
        ?.valueString;

    return ListTile(
      leading: CircleAvatar(
        child: Text(
          patient.displayName?.isNotEmpty ?? false
              ? patient.displayName![0].toUpperCase()
              : '?',
        ),
      ),
      title: Text(name),
      subtitle: _buildSubtitle(l10n, phone),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }

  Widget _buildSubtitle(AppLocalizations l10n, String? phone) {
    final gender = l10n.genderOf(patient);
    final parts = <String>[
      if (patient.birthDateDisplay != null) patient.birthDateDisplay!,
      ?gender,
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
