import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/shared/l10n_fhir.dart';

import '../../helpers/helpers.dart';

void main() {
  test('active, recurrence and relapse are active; the rest are not', () {
    // CodeSystem condition-clinical (R4B): recurrence and relapse are
    // children of active; inactive, remission and resolved are not.
    final got = {
      for (final s in [
        'active',
        'recurrence',
        'relapse',
        'inactive',
        'remission',
        'resolved',
      ])
        s: isActiveCondition(
          buildCondition(clinicalStatus: s, patientId: 'p1'),
        ),
    };
    expect(got, {
      'active': true,
      'recurrence': true,
      'relapse': true,
      'inactive': false,
      'remission': false,
      'resolved': false,
    });
  });
}
