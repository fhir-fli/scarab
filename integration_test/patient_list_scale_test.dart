// How the Patients screen copes with many patients on a phone (Grey
// 2026-12-24: "test with different ranges of patients, 20, 200, 2000,
// 20000 ... to make sure we could handle that if necessary"). Run on a
// device, profile build:
//
//   flutter drive --profile -d SERIAL \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/patient_list_scale_test.dart
//
// For each count, a new encrypted store on the phone (the store the app
// opens, DeviceStore.openFile) holding that many fake patients, one in
// five with a caregiver, then the Patients screen as the phone draws it
// (a list) and as a tablet does (a table, the window set to the phone
// held sideways). Each measure is written as it ends, to the log and to
// scale_steps.tsv (device_steps.dart):
// - open: the screen put up, to the frame that shows the patient count;
// - scroll: five flings down the list;
// - search: "m", "ma", "mar" typed one letter at a time;
// - tap: a patient opened in place, and closed;
// each with the wall time to the last frame, the frames drawn in it
// (build and raster times, from the engine's FrameTiming), and the
// longest the app's main thread was held (a timer that should tick every
// 2 ms: a gap is work the screen waited on, inside a frame or not, which
// FrameTiming does not see). A 200 ms hold is timed first, to show the
// timer catches one. Then, for each count, how long each part of opening
// the list takes on its own, as the app does it: reading the stored text,
// making the list on another isolate, and searching it for everyone and
// for "m".
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/rendering.dart'
    show debugProfileLayoutsEnabled, debugProfilePaintsEnabled;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_facts.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/features/patient_list_hub/widgets/cell_measurer.dart';
import 'package:scarab/features/patient_list_hub/widgets/patient_views.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../test/helpers/chart_log_helpers.dart';
import '../test/helpers/kerning_corpus.dart';
import 'device_steps.dart';

/// The counts, unless --dart-define=SCALE_COUNTS=20,200 names others.
final List<int> _counts = [
  for (final c in const String.fromEnvironment(
    'SCALE_COUNTS',
    defaultValue: '20,200,2000,20000',
  ).split(','))
    int.parse(c),
];

const _given = [
  'Marie',
  'Jean',
  'Rose',
  'Pierre',
  'Esther',
  'Joseph',
  'Wisline',
  'Marc',
  'Nadège',
  'Samuel',
  'Achieng',
  'Okello',
  'Akello',
  'Opio',
  'Grace',
  'Moses',
  'Florence',
  'Denis',
  'Sarah',
  'Patrick',
  'Mariana',
  'José',
  'Ana',
  'Luis',
  'Carmen',
  'Mari',
  'Jhon',
  'Roseline',
  'Daniel',
  'Fabiola',
  'Kenson',
  'Mirlande',
  'Agnes',
  'Brian',
  'Doreen',
  'Emmanuel',
  'Juliet',
  'Ronald',
  'Stella',
  'Wilson',
];
const _family = [
  'Jean-Baptiste',
  'Pierre',
  'Louis',
  'Joseph',
  'Charles',
  'Saint-Fleur',
  'Desir',
  'Etienne',
  'Augustin',
  'Michel',
  'Okot',
  'Ocen',
  'Akello',
  'Apio',
  'Odoki',
  'Lakwo',
  'Oryema',
  'Atim',
  'Komakech',
  'Laker',
  'Hernández',
  'López',
  'Martínez',
  'Rodríguez',
  'García',
  'Mejía',
  'Jean Baptiste',
  'Pierr',
  'Louys',
  'Dorvil',
  'Celestin',
  'Toussaint',
  'Opiyo',
  'Ochola',
  'Auma',
  'Aciro',
  'Flores',
  'Castillo',
  'Reyes',
  'Morales',
];
const _places = [
  'Delmas 33',
  'Pétion-Ville',
  'Carrefour',
  'Cité Soleil',
  'Gulu town',
  'Laroo',
  'Bardege',
  'Pece',
  'Layibi',
  'Tegucigalpa',
  'Comayagüela',
  'San Pedro Sula',
  'Choluteca',
  'Lacor',
  'Awach',
];

/// [n] fake patients, the same each run, one in five with a caregiver.
List<Resource> _fakes(int n) {
  final r = Random(n);
  final out = <Resource>[];
  for (var i = 0; i < n; i++) {
    final id = 'scale-$n-$i';
    final y = 1940 + r.nextInt(86);
    final m = 1 + r.nextInt(12);
    final d = 1 + r.nextInt(28);
    String two(int v) => v.toString().padLeft(2, '0');
    // Some write only a year or a month, as people do.
    final born = switch (r.nextInt(10)) {
      0 => '$y',
      1 => '$y-${two(m)}',
      _ => '$y-${two(m)}-${two(d)}',
    };
    out.add(
      Patient(
        id: id.toFhirString,
        identifier: [
          Identifier(
            system: 'http://fhir-fli.dev/bumblebee/mrn'.toFhirUri,
            value:
                '${two(r.nextInt(100))}-${r.nextInt(900) + 100}-'
                        '${r.nextInt(9000) + 1000}-${r.nextInt(10)}'
                    .toFhirString,
          ),
        ],
        name: [
          HumanName(
            family: _family[r.nextInt(_family.length)].toFhirString,
            given: [_given[r.nextInt(_given.length)].toFhirString],
          ),
        ],
        gender: r.nextBool()
            ? AdministrativeGender.female
            : AdministrativeGender.male,
        birthDate: FhirDate.fromString(born),
        telecom: [
          if (r.nextInt(4) > 0)
            ContactPoint(
              system: ContactPointSystem.phone,
              value: '${r.nextInt(9000) + 1000} ${r.nextInt(9000) + 1000}'
                  .toFhirString,
            ),
        ],
        address: [
          Address(text: _places[r.nextInt(_places.length)].toFhirString),
        ],
      ),
    );
    if (i % 5 == 0) {
      out.add(
        RelatedPerson(
          id: 'carer-$id'.toFhirString,
          patient: Reference(reference: 'Patient/$id'.toFhirString),
          name: [
            HumanName(
              family: _family[r.nextInt(_family.length)].toFhirString,
              given: [_given[r.nextInt(_given.length)].toFhirString],
            ),
          ],
        ),
      );
    }
  }
  return out;
}

/// [action]'s result, its wall milliseconds, and the longest the main
/// thread was held while it ran, in milliseconds.
Future<(T, int, double)> _held<T>(Future<T> Function() action) async {
  const tick = Duration(milliseconds: 2);
  final since = Stopwatch()..start();
  var last = 0;
  var held = 0;
  final ticker = Timer.periodic(tick, (_) {
    final now = since.elapsedMicroseconds;
    held = max(held, now - last - tick.inMicroseconds);
    last = now;
  });
  final wall = Stopwatch()..start();
  final value = await action();
  final ms = wall.elapsedMilliseconds;
  await Future<void>.delayed(const Duration(milliseconds: 20));
  ticker.cancel();
  return (value, ms, held / 1000);
}

/// The longest main-thread hold the last [_frames] saw, in milliseconds.
double _lastHeldMs = 0;

/// The frames the engine reports while [action] runs: wall milliseconds,
/// the longest the main thread was held, frame count, worst and
/// 90th-centile build and raster milliseconds.
Future<String> _frames(Future<void> Function() action) async {
  final timings = <FrameTiming>[];
  void take(List<FrameTiming> t) => timings.addAll(t);
  SchedulerBinding.instance.addTimingsCallback(take);
  final (_, ms, held) = await _held(action);
  _lastHeldMs = held;
  // The engine hands timings over in batches; let the last batch come.
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  SchedulerBinding.instance.removeTimingsCallback(take);
  double at(List<double> xs, double q) {
    if (xs.isEmpty) return 0;
    final s = [...xs]..sort();
    return s[min(s.length - 1, (q * s.length).floor())];
  }

  final build = [
    for (final t in timings) t.buildDuration.inMicroseconds / 1000,
  ];
  final raster = [
    for (final t in timings) t.rasterDuration.inMicroseconds / 1000,
  ];
  final total = [
    for (final t in timings) t.totalSpan.inMicroseconds / 1000,
  ];
  String f(double v) => v.toStringAsFixed(1);
  return '${ms}ms\theld max ${f(_lastHeldMs)}\tframes ${timings.length}\t'
      'build max ${f(at(build, 1))} p90 ${f(at(build, 0.9))}\t'
      'raster max ${f(at(raster, 1))} p90 ${f(at(raster, 0.9))}\t'
      'total max ${f(at(total, 1))} p90 ${f(at(total, 0.9))}';
}

/// With --dart-define=SCALE_TRACE=true, the first Patients screen opened
/// is traced, each widget's build and each layout named, into
/// build/integration_response_data.json (key first_open), to find what
/// the first open does that later ones do not. Its timings are then not
/// the app's: tracing every build slows it.
const _trace = bool.fromEnvironment('SCALE_TRACE');

Future<void> _traced(
  IntegrationTestWidgetsFlutterBinding binding,
  Future<void> Function() action,
) async {
  debugProfileBuildsEnabled = true;
  debugProfileLayoutsEnabled = true;
  debugProfilePaintsEnabled = true;
  try {
    await binding.traceAction(action, reportKey: 'first_open');
  } finally {
    debugProfileBuildsEnabled = false;
    debugProfileLayoutsEnabled = false;
    debugProfilePaintsEnabled = false;
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final en = lookupAppLocalizations(const Locale('en'));

  testWidgets('the Patients screen with 20 to 20,000 patients', (
    tester,
  ) async {
    await startSteps('scale_steps.tsv');
    // Typing goes to the test's own text input, not the phone's keyboard:
    // a keyboard taking half the screen would change what is measured, and
    // could scroll the search box away.
    tester.testTextInput.register();
    final dir = await getApplicationSupportDirectory();
    final phone = tester.view.physicalSize;

    // The timer must see a hold it is shown: 200 ms of work, no frame.
    step(
      'held 200ms',
      await _frames(() async {
        final busy = Stopwatch()..start();
        while (busy.elapsedMilliseconds < 200) {}
      }),
    );
    expect(_lastHeldMs, inInclusiveRange(195, 260));

    // The app's first screen, as at launch, before any Patients screen:
    // the first frame of a process does work no later frame repeats
    // (2026-12-25: the first Patients screen held 150-190 ms with 20
    // patients, the next 19 ms). Timed on its own, so the opens below
    // time only the Patients screen, as a person reaches it after
    // signing in.
    step(
      'first screen of the app',
      await _frames(() async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Center(child: Text('Scarab'))),
          ),
        );
        await tester.pump();
      }),
    );
    await tester.pumpWidget(const SizedBox());

    for (final n in _counts) {
      final file = File('${dir.path}/scale-$n.db');
      if (file.existsSync()) file.deleteSync();
      final key = Uint8List.fromList(
        List<int>.generate(32, (_) => Random.secure().nextInt(256)),
      );
      late FhirStore store;
      late DeviceStore device;
      final seed = Stopwatch()..start();
      await tester.runAsync(() async {
        device = await DeviceStore.openFile(file, key);
        final all = _fakes(n);
        for (var i = 0; i < all.length; i += 1000) {
          await device.addAllUnlessHeld(
            all.sublist(i, min(i + 1000, all.length)),
          );
        }
        store = FhirStore(
          device: device,
          personId: 'urn:uuid:00000000-0000-4000-8000-000000000001',
          access: Access.of({ScarabRole.clinician}),
          onRefused: (_) {},
        );
      });
      step('$n seed', '${seed.elapsedMilliseconds}ms');

      // Opening the list, part by part as the app does it, each timed
      // alone, wall time and the main thread's longest hold.
      await tester.runAsync(() async {
        final (texts, readMs, readHeld) = await _held(() async {
          return (
            patients: await store.searchText('Patient'),
            carers: await store.searchText('RelatedPerson'),
          );
        });
        final (list, buildMs, buildHeld) = await _held(
          () => compute(buildPatientList, texts),
        );
        final (hits, allMs, _) = await _held(
          () async => searchPatients(list.facts, '', DateTime.now()),
        );
        final (_, mMs, _) = await _held(
          () async => searchPatients(list.facts, 'm', DateTime.now()),
        );
        String f(double v) => v.toStringAsFixed(1);
        step(
          '$n open parts',
          'read text ${readMs}ms held ${f(readHeld)}\t'
              'build elsewhere ${buildMs}ms held ${f(buildHeld)}\t'
              'everyone ${allMs}ms\tsearch "m" ${mMs}ms\t'
              '${hits.length} patients',
        );
      });

      for (final (label, size) in [
        ('list', phone),
        ('table', Size(phone.height, phone.width)),
      ]) {
        tester.view.physicalSize = size;
        final count = find.text(en.ptOnPhone(n));
        Future<void> open() async {
          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                fhirStoreProvider.overrideWithValue(store),
                patientListServiceProvider.overrideWithValue(
                  PatientListService(store: store),
                ),
                currentPractitionerIdProvider.overrideWithValue('pr1'),
                chartLogProvider.overrideWithValue(RecordingChartLog()),
                // The real clock, as the app reads it.
                clockProvider.overrideWithValue(DateTime.now),
                opensChartsProvider.overrideWithValue(true),
                signedInNameProvider.overrideWithValue('Test Clinician'),
                navigationLogProvider.overrideWithValue(NavigationLog()),
              ],
              child: MaterialApp(
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: const PatientListHubScreen(),
              ),
            ),
          );
          final until = DateTime.now().add(const Duration(seconds: 120));
          while (count.evaluate().isEmpty && DateTime.now().isBefore(until)) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        }

        final traced = _trace && n == _counts.first && label == 'list';
        step(
          '$n $label open${traced ? ' (traced)' : ''}',
          await _frames(() => traced ? _traced(binding, open) : open()),
        );
        expect(count, findsOneWidget);
        await tester.pumpAndSettle();

        final list = find.byType(CustomScrollView).first;
        step(
          '$n $label scroll',
          await _frames(() async {
            for (var i = 0; i < 5; i++) {
              await tester.fling(list, const Offset(0, -900), 4000);
              await tester.pumpAndSettle();
            }
          }),
        );
        await tester.drag(list, const Offset(0, 100000));
        await tester.pumpAndSettle();

        for (final q in ['m', 'ma', 'mar']) {
          step(
            '$n $label search "$q"',
            await _frames(() async {
              await tester.enterText(find.byType(TextField).first, q);
              await tester.pumpAndSettle();
            }),
          );
        }

        // The first patient's row: the first tap target in the list, as
        // a list or a table (which draws a list when it is too narrow).
        final row = find
            .descendant(
              of: find
                  .byWidgetPredicate(
                    (w) => w is PatientTiles || w is PatientTable,
                  )
                  .first,
              matching: find.byType(InkWell),
            )
            .first;
        step(
          '$n $label tap open',
          await _frames(() async {
            await tester.tap(row);
            await tester.pumpAndSettle();
          }),
        );
        step(
          '$n $label tap close',
          await _frames(() async {
            await tester.tap(row);
            await tester.pumpAndSettle();
          }),
        );
        await tester.enterText(find.byType(TextField).first, '');
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = phone;
      await tester.runAsync(device.close);
      file.deleteSync();
    }
    tester.view.reset();
  });

  testWidgets("table widths estimated in the phone's own font", (
    tester,
  ) async {
    await startSteps('font_steps.tsv');
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    final theme = Theme.of(context);
    for (final (name, style) in [
      ('bodyMedium', theme.textTheme.bodyMedium),
      ('titleSmall', theme.textTheme.titleSmall),
    ]) {
      final m = CellMeasurer.of(
        body: style,
        scaler: MediaQuery.textScalerOf(context),
        direction: TextDirection.ltr,
        depends: 'device font $name',
      );
      var worst = 0.0;
      var worstText = '';
      for (final s in kerningCorpus) {
        final err = (m.exact(TextSpan(text: s)) - m.estimate(TextSpan(text: s)))
            .abs();
        if (err > worst) {
          worst = err;
          worstText = s;
        }
      }
      step(
        '$name estimate',
        'max error ${worst.toStringAsFixed(4)} px over '
            '${kerningCorpus.length} strings ("$worstText")',
      );
      expect(worst, lessThan(CellMeasurer.slack));
    }
  });
}
