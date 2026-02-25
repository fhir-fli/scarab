import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:scarab/core/fhir/fhir_extensions.dart';

class PatientCard extends StatelessWidget {
  const PatientCard({required this.patient, this.onTap, super.key});

  final Patient patient;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          child: Text(
            patient.displayName.isNotEmpty
                ? patient.displayName[0].toUpperCase()
                : '?',
          ),
        ),
        title: Text(patient.displayName),
        subtitle: Text(
          [
            if (patient.birthDateDisplay != null)
              'DOB: ${patient.birthDateDisplay}',
            patient.genderDisplay,
            if (patient.mrn != null) 'MRN: ${patient.mrn}',
          ].where((s) => s.isNotEmpty).join(' · '),
          style: theme.textTheme.bodySmall,
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}
