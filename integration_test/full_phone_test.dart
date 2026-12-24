// How fast records from the main server reach the screens on a full phone
// (Miami screens' condition on the store watch, 2026-12-23): about 200
// patients, and an open chart with 100 notes, 300 lab results and 50
// medicines. Run by tool/device_tests/run_live.sh with
// TEST=integration_test/full_phone_test.dart.
//
// Measured, each written to full_steps.tsv as it ends:
// - the first sync of the full phone;
// - a patient written at the main server, to the frame it shows on the
//   patient list, 5 times;
// - with the big chart open, a lab result, a note and a medicine written
//   at the main server, to the chart's records holding it, 3 times each;
// - the patient list scrolled for 5 s with nothing arriving, then while 20
//   patients arrive 100 ms apart: the frame times of each
//   (IntegrationTestWidgetsFlutterBinding.watchPerformance).
import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/features/chart/chart_data.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/features/chart/studies_data.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import 'device_steps.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a full phone: records from the main server reach the open '
      'screens, and scrolling during a burst', (tester) async {
    await startSteps('full_steps.tsv');
    step('seed', await post(tester, '/seed'));
    final (container, _) = await joinedPhone(tester);

    // The first sync of the full phone.
    final t = Stopwatch()..start();
    var n = 0;
    while (t.elapsed.inSeconds < 300) {
      n = await patientsInStore(tester, container);
      if (n >= 201) break;
      await idle(tester, 1);
    }
    step('first sync', '$n patients in ${t.elapsedMilliseconds / 1000}s');

    // Patients, to the frame they show on the list. The family name sorts
    // first, so the row is on screen.
    // When the store tells of the write: the part that is the network and
    // the sync, apart from the part that is the screen.
    final clock = Stopwatch()..start();
    double? reached;
    final arrivals = container.read(fhirStoreProvider).changes.listen((types) {
      if (types.contains('Patient')) {
        reached ??= clock.elapsedMilliseconds / 1000;
      }
    });
    final listTimes = <double?>[];
    for (var i = 0; i < 5; i++) {
      await idle(tester, 1);
      reached = null;
      clock.reset();
      await post(tester, '/patient?id=timing-$i&family=Aatiming$i');
      final shown = await waitShown(
        tester,
        find.textContaining('Aatiming$i'),
        15,
      );
      listTimes.add(shown);
      step(
        'patient $i on the list',
        shown == null
            ? 'not in 15 s'
            : '${shown}s after the write; in the store at ${reached}s',
      );
    }
    await arrivals.cancel();

    // The big chart, open.
    final open = Stopwatch()..start();
    // As the patient list opens one (its _openChart).
    unawaited(
      tester
          .element(find.byType(PatientListHubScreen))
          .router
          .push(ChartRoute(patientId: 'big')),
    );

    await pumpUntilValue(tester, container, chartPatientProvider('big'));
    step('big chart open', '${open.elapsedMilliseconds / 1000}s');
    // Its records, as the chart's pages read them, kept open.
    container
      ..listen(studiesProvider('big'), (_, _) {})
      ..listen(notesProvider('big'), (_, _) {})
      ..listen(medicinesProvider('big'), (_, _) {});
    final labs = await tester.runAsync(
      () => container.read(studiesProvider('big').future),
    );
    final notes = await tester.runAsync(
      () => container.read(notesProvider('big').future),
    );
    final meds = await tester.runAsync(
      () => container.read(medicinesProvider('big').future),
    );
    step(
      'big chart holds',
      '${labs!.labs.length} labs, ${notes!.length} notes, '
          '${meds!.current.length + meds.past.length} medicines',
    );

    for (var i = 0; i < 3; i++) {
      await post(
        tester,
        '/put',
        body: jsonEncode(_lab('timing-lab-$i', 'big', 999 + i)),
      );
      final s = await waitValue(
        tester,
        () => (container.read(studiesProvider('big')).value?.labs ?? []).any(
          (o) => o.id?.valueString == 'timing-lab-$i',
        ),
        15,
      );
      step('lab $i in the open chart', s == null ? 'not in 15 s' : '${s}s');

      await post(
        tester,
        '/put',
        body: jsonEncode(_note('timing-note-$i', 'big')),
      );
      final sn = await waitValue(
        tester,
        () => (container.read(notesProvider('big')).value ?? []).any(
          (d) => d.id?.valueString == 'timing-note-$i',
        ),
        15,
      );
      step('note $i in the open chart', sn == null ? 'not in 15 s' : '${sn}s');

      await post(
        tester,
        '/put',
        body: jsonEncode(_med('timing-med-$i', 'big')),
      );
      final sm = await waitValue(tester, () {
        final m = container.read(medicinesProvider('big')).value;
        return m != null &&
            [...m.current, ...m.past].any(
              (r) => r.order?.id?.valueString == 'timing-med-$i',
            );
      }, 15);
      step(
        'medicine $i in the open chart',
        sm == null ? 'not in 15 s' : '${sm}s',
      );
    }

    // Back to the list: scrolling, without and then with a burst.
    await tester.element(find.byType(ChartScreen)).router.maybePop();
    await pumpUntilValue(tester, container, allPatientsProvider);
    await idle(tester, 2);
    final list = find.byType(CustomScrollView).first;
    Future<void> scroll() async {
      final until = DateTime.now().add(const Duration(seconds: 5));
      var down = true;
      while (DateTime.now().isBefore(until)) {
        await tester.fling(list, Offset(0, down ? -800 : 800), 3000);
        await tester.pumpAndSettle();
        down = !down;
      }
    }

    await binding.watchPerformance(scroll, reportKey: 'scroll_quiet');
    step(
      'scroll, nothing arriving',
      jsonEncode(binding.reportData?['scroll_quiet']),
    );
    await post(tester, '/burst?n=20&gap=100&tag=b');
    await binding.watchPerformance(scroll, reportKey: 'scroll_burst');
    step(
      'scroll, 20 arriving',
      jsonEncode(binding.reportData?['scroll_burst']),
    );
    final arrived = await waitValue(
      tester,
      () => (container.read(allPatientsProvider).value ?? []).any(
        (p) => p.id == 'b-19',
      ),
      30,
    );
    step('burst all on the list', arrived == null ? 'not in 30 s' : 'yes');

    expect(listTimes.every((s) => s != null), isTrue);
  }, timeout: const Timeout(Duration(minutes: 20)));
}

/// Pumps until [provider] has a value.
Future<void> pumpUntilValue(
  WidgetTester tester,
  ProviderContainer container,
  ProviderListenable<AsyncValue<Object?>> provider,
) async {
  final s = await waitValue(
    tester,
    () => container.read<AsyncValue<Object?>>(provider).hasValue,
    60,
  );
  if (s == null) fail('Never had a value: $provider');
}

/// Seconds until [test] holds, checked at each frame, or null.
Future<double?> waitValue(
  WidgetTester tester,
  bool Function() test,
  int limit,
) async {
  final t = Stopwatch()..start();
  while (t.elapsed.inSeconds < limit) {
    if (test()) return t.elapsedMilliseconds / 1000;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await tester.pump();
  }
  return null;
}

Map<String, dynamic> _lab(String id, String patient, int i) => {
  'resourceType': 'Observation',
  'id': id,
  'status': 'final',
  'category': [
    {
      'coding': [
        {
          'system':
              'http://terminology.hl7.org/CodeSystem/observation-category',
          'code': 'laboratory',
        },
      ],
    },
  ],
  'code': {
    'coding': [
      {'system': 'http://loinc.org', 'code': '2345-7', 'display': 'Glucose'},
    ],
    'text': 'Glucose',
  },
  'subject': {'reference': 'Patient/$patient'},
  'effectiveDateTime': DateTime.now().toUtc().toIso8601String(),
  'valueQuantity': {
    'value': 90 + i % 10,
    'unit': 'mg/dL',
    'system': 'http://unitsofmeasure.org',
    'code': 'mg/dL',
  },
};

Map<String, dynamic> _note(String id, String patient) => {
  'resourceType': 'DocumentReference',
  'id': id,
  'status': 'current',
  'docStatus': 'final',
  'type': {
    'coding': [
      {
        'system': 'http://loinc.org',
        'code': '11506-3',
        'display': 'Progress note',
      },
    ],
  },
  'subject': {'reference': 'Patient/$patient'},
  'date': DateTime.now().toUtc().toIso8601String(),
  'content': [
    {
      'attachment': {
        'contentType': 'text/plain',
        'data': base64Encode(utf8.encode('Timing note.')),
      },
    },
  ],
};

Map<String, dynamic> _med(String id, String patient) => {
  'resourceType': 'MedicationRequest',
  'id': id,
  'status': 'active',
  'intent': 'order',
  'medicationCodeableConcept': {'text': 'Timing medicine 250 mg'},
  'subject': {'reference': 'Patient/$patient'},
  'authoredOn': DateTime.now().toUtc().toIso8601String(),
};
