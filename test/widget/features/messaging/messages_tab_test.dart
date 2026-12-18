import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/fhir/fhir_store.dart';
import 'package:scarab/core/fhir/patient_list_service.dart';
import 'package:scarab/core/security/access.dart';
import 'package:scarab/core/security/roles.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/messaging/conversations.dart';
import 'package:scarab/features/patient_list_hub/screens/patient_list_hub_screen.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/helpers.dart';

/// The Messages tab of the-tinkering messages-v1 (Grey chose a third
/// destination 2026-12-18; Miami screens agreed the layout the same day;
/// scarab SCREEN-MESSAGING.md), against the prototype's seven
/// conversations and the ten demo patients.
const _small = Size(360, 640);
const _phone = Size(412, 915);
const _tablet = Size(820, 1180);
const _laptop = Size(1440, 900);

final _today = DateTime(2026, 11, 22, 9);

List<Resource> _demo() {
  final b = Bundle.fromJson(
    jsonDecode(File('assets/demo_patients.json').readAsStringSync())
        as Map<String, dynamic>,
  );
  return [for (final e in b.entry!) e.resource!];
}

// Demo patients (assets/demo_patients.json).
const _marie = '1a08072b-5429-5d96-9b64-94518c80b4ae'; // 00-731-9689-8
const _mari = '99c8c7b4-c41a-5058-8162-74085ffe16f6'; // 00-301-5522-8
const _esther = '17936561-f042-598d-9b5f-3337eca59737'; // 00-173-8015-1
const _samuel = '3222af48-bf4e-5bfb-a495-e965317cddce'; // 00-979-6614-T

/// The prototype's seven conversations (make-messages-v1.py CONVOS).
final _convos = [
  ConversationSummary(
    id: 'c1',
    who: 'Cardiology consults',
    group: true,
    patientId: _esther,
    patientName: 'Esther Louis',
    patientNumber: '00-173-8015-1',
    last: 'Chest pain since last night, troponin pending',
    at: DateTime(2026, 11, 22, 8, 18),
    unread: 1,
    consultRequest: true,
  ),
  ConversationSummary(
    id: 'c2',
    who: 'Night team, Delmas 33',
    group: true,
    last: 'Paul: handing over, two admissions waiting for beds',
    at: DateTime(2026, 11, 22, 6, 55),
    pinned: true,
  ),
  ConversationSummary(
    id: 'c3',
    who: 'Paul Etienne',
    patientId: _marie,
    patientName: 'Marie Jean-Baptiste',
    patientNumber: '00-731-9689-8',
    last: 'Potassium 6.1 this morning. Repeat sample sent.',
    at: DateTime(2026, 11, 22, 8, 26),
    unread: 2,
  ),
  ConversationSummary(
    id: 'c4',
    who: 'Sarah Kim',
    patientId: _samuel,
    patientName: 'Samuel Joseph',
    patientNumber: '00-979-6614-T',
    last: 'You: Weight 6.2 kg today, feeding well',
    at: DateTime(2026, 11, 22, 7, 38),
  ),
  ConversationSummary(
    id: 'c5',
    who: 'Delmas 33 outreach',
    group: true,
    last: 'Nadia: the van leaves at 9',
    at: DateTime(2026, 11, 22, 7, 20),
    unread: 1,
  ),
  ConversationSummary(
    id: 'c6',
    who: 'Paul Etienne',
    patientId: _mari,
    patientName: 'Mari Jean Baptiste',
    patientNumber: '00-301-5522-8',
    last: 'You: Seen, BP 150/95, restarted amlodipine',
    at: DateTime(2026, 11, 21, 16),
  ),
  ConversationSummary(
    id: 'c7',
    who: 'Nadia Celestin',
    last: 'Can you cover clinic Thursday?',
    at: DateTime(2026, 11, 18, 12),
  ),
];

Future<void> _pump(
  WidgetTester tester, {
  Size size = _phone,
  Set<ScarabRole> roles = const {ScarabRole.clinician},
  List<ConversationSummary>? convos,
  double textScale = 1,
}) async {
  late FhirStore store;
  await tester.runAsync(() async {
    store = await memoryStore(seed: _demo(), access: Access.of(roles));
  });
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fhirStoreProvider.overrideWithValue(store),
        patientListServiceProvider.overrideWithValue(
          PatientListService(store: store),
        ),
        currentPractitionerIdProvider.overrideWithValue('pr1'),
        chartLogProvider.overrideWithValue(RecordingChartLog()),
        clockProvider.overrideWithValue(() => _today),
        opensChartsProvider.overrideWithValue(
          roles.contains(ScarabRole.clinician),
        ),
        signedInNameProvider.overrideWithValue('Achieng Rose'),
        navigationLogProvider.overrideWithValue(NavigationLog()),
        conversationsProvider.overrideWithValue(convos ?? _convos),
      ],
      child: MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const PatientListHubScreen(),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// The destinations' labels, in order, from the bar or the rail.
List<String> _destinations(WidgetTester tester) {
  final bar = find.byType(NavigationBar);
  if (bar.evaluate().isNotEmpty) {
    return [
      for (final d in tester.widgetList<NavigationDestination>(
        find.byType(NavigationDestination),
      ))
        d.label,
    ];
  }
  final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
  return [
    for (final d in rail.destinations)
      switch (d.label) {
        final Text t => t.data!,
        _ => '?',
      },
  ];
}

Future<void> _openMessages(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('open-messaging')));
  await _settle(tester);
}

Finder get _rows => find.byKey(const ValueKey('conversation-row'));

/// Each row's conversation id, top to bottom.
List<String> _order(WidgetTester tester) => [
  for (final e in _rows.evaluate())
    ((e.widget as KeyedSubtree).child as Semantics).properties.identifier!,
];

Finder _row(String id) => find.byWidgetPredicate(
  (w) =>
      w is KeyedSubtree &&
      w.key == const ValueKey('conversation-row') &&
      ((w.child as Semantics).properties.identifier == id),
);

/// The height of row [id].
Future<double> _height(WidgetTester tester, String id) async =>
    tester.getSize(_row(id)).height;

String _rowLabel(WidgetTester tester, String id) =>
    tester.getSemantics(_row(id)).label;

void main() {
  // Widths and row heights measured in the font a phone draws them in
  // (Roboto), not the test font's square glyphs, as the hub's test does.
  setUpAll(() async {
    final fonts =
        '${Platform.environment['FLUTTER_ROOT']}'
        '/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final w in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(
        File('$fonts/Roboto-$w.ttf').readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
    final mono = FontLoader('monospace')
      ..addFont(
        File(
          '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    await mono.load();
  });

  test('order: consult requests, then pinned, then newest', () {
    expect(
      [for (final c in ordered(_convos)) c.id],
      [
        'c1',
        'c2',
        'c3',
        'c4',
        'c5',
        'c6',
        'c7',
      ],
    );
    expect(unreadTotal(_convos), 4);
  });

  group('who sees Messages', () {
    for (final (label, size) in [('phone', _phone), ('tablet', _tablet)]) {
      testWidgets('$label: a clinician has Patients, Lists, Messages', (
        tester,
      ) async {
        await _pump(tester, size: size);
        expect(_destinations(tester), ['Patients', 'Lists', 'Messages']);
      });
    }

    testWidgets('registration, who may not read Communication, does not', (
      tester,
    ) async {
      await _pump(tester, roles: {ScarabRole.registration});
      expect(_destinations(tester), ['Patients', 'Lists']);
      expect(find.byKey(const ValueKey('open-messaging')), findsNothing);
    });

    testWidgets('roles add up: registration and clinician sees it', (
      tester,
    ) async {
      await _pump(
        tester,
        roles: {ScarabRole.registration, ScarabRole.clinician},
      );
      expect(_destinations(tester), ['Patients', 'Lists', 'Messages']);
    });
  });

  group('the unread count on the tab', () {
    testWidgets('shows 4, and is hidden while Messages is open', (
      tester,
    ) async {
      await _pump(tester);
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('4'),
        ),
        findsOneWidget,
      );
      await _openMessages(tester);
      expect(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('4'),
        ),
        findsNothing,
      );
    });

    for (final (label, size) in [('phone', _phone), ('tablet', _tablet)]) {
      testWidgets('$label: a screen reader hears "Messages, 4 unread"', (
        tester,
      ) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, size: size);
        // Said once, then its place: not "Messages" twice.
        expect(
          find.bySemanticsLabel('Messages, 4 unread\nTab 3 of 3'),
          findsOneWidget,
        );
        handle.dispose();
      });
    }

    testWidgets('no unread: no count, and the tab says only Messages', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        convos: [
          for (final c in _convos)
            ConversationSummary(
              id: c.id,
              who: c.who,
              last: c.last,
              at: c.at,
              group: c.group,
              patientId: c.patientId,
              patientName: c.patientName,
              patientNumber: c.patientNumber,
              pinned: c.pinned,
            ),
        ],
      );
      expect(find.bySemanticsLabel(RegExp('unread')), findsNothing);
      handle.dispose();
    });
  });

  group('the list', () {
    testWidgets('in order: consult request, pinned, then newest', (
      tester,
    ) async {
      await _pump(tester);
      await _openMessages(tester);
      expect(find.byKey(const ValueKey('conversation-list')), findsOneWidget);
      expect(_order(tester), ['c1', 'c2', 'c3', 'c4', 'c5', 'c6', 'c7']);
    });

    testWidgets('a row about a patient shows their name and number; '
        'Similar name only on the two Jean-Baptistes', (tester) async {
      await _pump(tester);
      await _openMessages(tester);
      expect(
        find.descendant(
          of: _row('c3'),
          matching: find.textContaining('Marie Jean-Baptiste'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _row('c3'),
          matching: find.textContaining('00\u2011731\u20119689\u20118'),
        ),
        findsOneWidget,
      );
      for (final id in ['c3', 'c6']) {
        expect(
          find.descendant(
            of: _row(id),
            matching: find.textContaining(
              RegExp('Similar.name'),
              findRichText: true,
            ),
          ),
          findsOneWidget,
          reason: id,
        );
      }
      for (final id in ['c1', 'c2', 'c4', 'c5', 'c7']) {
        expect(
          find.descendant(
            of: _row(id),
            matching: find.textContaining(
              RegExp('Similar.name'),
              findRichText: true,
            ),
          ),
          findsNothing,
          reason: id,
        );
      }
      expect(
        find.descendant(
          of: _row('c1'),
          matching: find.text('Consult request'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('what a screen reader hears is everything the row shows', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester);
      await _openMessages(tester);
      final c3 = _rowLabel(tester, 'c3');
      for (final part in [
        'Paul Etienne',
        '2 unread',
        'Marie Jean-Baptiste',
        '00-731-9689-8',
        'Similar name',
        'Potassium 6.1',
      ]) {
        expect(c3, contains(part));
      }
      expect(_rowLabel(tester, 'c2'), contains('Pinned'));
      expect(_rowLabel(tester, 'c1'), contains('Consult request'));
      handle.dispose();
    });

    testWidgets('unread rows bold, read rows not', (tester) async {
      await _pump(tester);
      await _openMessages(tester);
      FontWeight? weight(String id, String who) => tester
          .widget<Text>(
            find.descendant(of: _row(id), matching: find.text(who)),
          )
          .style
          ?.fontWeight;
      expect(weight('c3', 'Paul Etienne'), FontWeight.bold);
      expect(weight('c7', 'Nadia Celestin'), isNot(FontWeight.bold));
    });

    testWidgets('times: today, Yesterday, then the date with its year', (
      tester,
    ) async {
      await _pump(tester);
      await _openMessages(tester);
      expect(
        find.descendant(of: _row('c3'), matching: find.text('08:26')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _row('c6'), matching: find.text('Yesterday')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _row('c7'), matching: find.text('Nov 18, 2026')),
        findsOneWidget,
      );
    });

    // A row's height depends on the width only: the 360 phone is drawn
    // tall enough to hold all seven rows at once.
    for (final (label, size) in [
      ('360', const Size(360, 1000)),
      ('412', _phone),
    ]) {
      testWidgets('$label: rows 72 high without a patient, 88 with one; '
          'the last message on one line', (tester) async {
        await _pump(tester, size: size);
        await _openMessages(tester);
        for (final id in ['c2', 'c5', 'c7']) {
          expect(await _height(tester, id), 72, reason: id);
        }
        for (final id in ['c1', 'c4']) {
          expect(await _height(tester, id), 88, reason: id);
        }
        for (final id in ['c3', 'c6']) {
          expect(await _height(tester, id), greaterThanOrEqualTo(88));
        }
        final last = tester.widget<Text>(
          find.descendant(
            of: _row('c3'),
            matching: find.textContaining('Potassium'),
          ),
        );
        expect(last.maxLines, 1);
        expect(last.overflow, TextOverflow.ellipsis);
      });
    }

    for (final (label, size) in [('360', _small), ('412', _phone)]) {
      testWidgets('$label at 200% text: nothing overflows, names wrap '
          'rather than cut off', (tester) async {
        await _pump(tester, size: size, textScale: 2);
        // Patients' own rows overflow at 200% text (patient_views.dart, not
        // this change; reported to Miami screens): cleared before Messages.
        tester.takeException();
        await _openMessages(tester);
        expect(tester.takeException(), isNull);
        final who = tester.widget<Text>(
          find.descendant(
            of: _row('c1'),
            matching: find.text('Cardiology consults'),
          ),
        );
        expect(who.maxLines, isNull);
        expect(who.overflow, isNot(TextOverflow.ellipsis));
      });
    }

    testWidgets('search finds by patient, person or message', (tester) async {
      await _pump(tester);
      await _openMessages(tester);
      await tester.enterText(
        find.byKey(const ValueKey('conversation-search')),
        'Jean',
      );
      await _settle(tester);
      expect(_order(tester), ['c3', 'c6']);
      await tester.enterText(
        find.byKey(const ValueKey('conversation-search')),
        'van leaves',
      );
      await _settle(tester);
      expect(_order(tester), ['c5']);
    });

    testWidgets('empty: says so, with no rows', (tester) async {
      await _pump(tester, convos: const []);
      await _openMessages(tester);
      expect(find.byKey(const ValueKey('conversation-list')), findsOneWidget);
      expect(_rows, findsNothing);
      expect(find.text('No conversations yet'), findsOneWidget);
    });
  });

  group('opening a conversation', () {
    testWidgets('laptop: list and conversation side by side', (tester) async {
      await _pump(tester, size: _laptop);
      await _openMessages(tester);
      expect(find.text('Pick a conversation'), findsOneWidget);
      await tester.tap(_row('c3'));
      await _settle(tester);
      expect(_rows, findsNWidgets(7));
      final pane = find.byKey(const ValueKey('conversation-pane'));
      expect(
        find.descendant(of: pane, matching: find.text('Paul Etienne')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: pane,
          matching: find.textContaining('00\u2011731\u20119689\u20118'),
        ),
        findsOneWidget,
      );
      expect(find.byType(BackButton), findsNothing);
    });

    testWidgets('phone: the conversation replaces the list, with a back '
        'button and no bottom bar', (tester) async {
      await _pump(tester);
      await _openMessages(tester);
      await tester.tap(_row('c3'));
      await _settle(tester);
      expect(_rows, findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.tap(find.byType(BackButton));
      await _settle(tester);
      expect(_rows, findsNWidgets(7));
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    for (final (label, size) in [('tablet', _tablet), ('laptop', _laptop)]) {
      testWidgets('$label: an open conversation and the search survive a '
          'trip to Patients (Material 3: preserve state)', (tester) async {
        await _pump(tester, size: size);
        await _openMessages(tester);
        await tester.enterText(
          find.byKey(const ValueKey('conversation-search')),
          'Jean',
        );
        await _settle(tester);
        await tester.tap(_row('c3'));
        await _settle(tester);
        await tester.tap(find.text('Patients'));
        await _settle(tester);
        expect(find.byKey(const ValueKey('conversation-pane')), findsNothing);
        await tester.tap(find.text('Messages'));
        await _settle(tester);
        final pane = find.byKey(const ValueKey('conversation-pane'));
        expect(
          find.descendant(
            of: pane,
            matching: find.textContaining('Marie Jean-Baptiste'),
          ),
          findsOneWidget,
        );
        if (size == _tablet) {
          await tester.tap(find.byType(BackButton));
          await _settle(tester);
        }
        {
          expect(
            tester
                .widget<TextField>(
                  find.descendant(
                    of: find.byKey(const ValueKey('conversation-search')),
                    matching: find.byType(TextField),
                  ),
                )
                .controller!
                .text,
            'Jean',
          );
        }
      });
    }
  });

  group('a patient not on this phone, or with no number', () {
    testWidgets('the row shows the name and number the conversation '
        'carries', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        convos: [
          ConversationSummary(
            id: 'x1',
            who: 'Paul Etienne',
            patientId: 'not-on-this-phone',
            patientName: 'Rose Dorvil',
            patientNumber: '00-555-1234-5',
            last: 'K 6.1',
            at: DateTime(2026, 11, 22, 8),
          ),
        ],
      );
      await _openMessages(tester);
      expect(
        find.descendant(
          of: _row('x1'),
          matching: find.textContaining(
            'Rose Dorvil · 00‑555‑1234‑5',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(await _height(tester, 'x1'), 88);
      expect(_rowLabel(tester, 'x1'), contains('00-555-1234-5'));
      handle.dispose();
    });

    testWidgets('no record number: the date of birth, with its year', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        convos: [
          ConversationSummary(
            id: 'x2',
            who: 'Paul Etienne',
            patientId: 'not-on-this-phone',
            patientName: 'Rose Dorvil',
            patientBorn: DateTime(1988, 3, 4),
            last: 'Seen',
            at: DateTime(2026, 11, 22, 8),
          ),
        ],
      );
      await _openMessages(tester);
      expect(
        find.descendant(
          of: _row('x2'),
          matching: find.textContaining(
            'Rose Dorvil · Mar 4, 1988',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(_rowLabel(tester, 'x2'), contains('born Mar 4, 1988'));
      handle.dispose();
    });

    test('a conversation about a patient without a second identifier is '
        'refused', () {
      expect(
        () => ConversationSummary(
          id: 'x3',
          who: 'A',
          patientId: 'p',
          patientName: 'Rose Dorvil',
          last: '',
          at: DateTime(2026),
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('layout and navigation', () {
    testWidgets('839 wide: one pane, the list only', (tester) async {
      await _pump(tester, size: const Size(839, 900));
      await _openMessages(tester);
      expect(find.text('Pick a conversation'), findsNothing);
      expect(find.byKey(const ValueKey('conversation-list')), findsOneWidget);
    });

    testWidgets('840 wide: a 360 list beside the conversation', (
      tester,
    ) async {
      await _pump(tester, size: const Size(840, 900));
      await _openMessages(tester);
      expect(find.text('Pick a conversation'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('conversation-list'))).width,
        360,
      );
    });

    testWidgets('tapping Messages while on it scrolls to the top', (
      tester,
    ) async {
      await _pump(tester, size: _small);
      await _openMessages(tester);
      ScrollPosition pos() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('conversation-list')),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      await tester.drag(
        find.byKey(const ValueKey('conversation-list')),
        const Offset(0, -300),
      );
      await _settle(tester);
      expect(pos().pixels, greaterThan(0));
      await tester.tap(find.text('Messages'));
      await _settle(tester);
      expect(pos().pixels, 0);
    });

    testWidgets("phone: the phone's own back closes the conversation", (
      tester,
    ) async {
      await _pump(tester);
      await _openMessages(tester);
      await tester.tap(_row('c3'));
      await _settle(tester);
      expect(_rows, findsNothing);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(_rows, findsNWidgets(7));
    });

    testWidgets('360 at 200% text: the consult label and count move under '
        'the last message', (tester) async {
      await _pump(tester, size: _small, textScale: 2);
      tester.takeException();
      await _openMessages(tester);
      final last = tester.getRect(
        find.descendant(
          of: _row('c1'),
          matching: find.textContaining('Chest pain'),
        ),
      );
      final tag = tester.getRect(
        find.descendant(
          of: _row('c1'),
          matching: find.text('Consult request'),
        ),
      );
      expect(tag.top, greaterThanOrEqualTo(last.bottom));
    });

    testWidgets('412 at normal text: they sit after the last message', (
      tester,
    ) async {
      await _pump(tester);
      await _openMessages(tester);
      final last = tester.getRect(
        find.descendant(
          of: _row('c1'),
          matching: find.textContaining('Chest pain'),
        ),
      );
      final tag = tester.getRect(
        find.descendant(
          of: _row('c1'),
          matching: find.text('Consult request'),
        ),
      );
      expect(tag.left, greaterThan(last.right));
    });
  });
}
