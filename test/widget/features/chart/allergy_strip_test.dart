import 'dart:io';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/core/security/sign_in_audit.dart';
import 'package:scarab/features/chart/note_writer.dart';
import 'package:scarab/features/chart/screens/allergies_screen.dart';
import 'package:scarab/features/chart/widgets/allergy_form.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/store_provider.dart';

import '../../../helpers/chart_log_helpers.dart';
import '../../../helpers/fhir_builders.dart';
import '../../../helpers/store_helpers.dart';

/// Always has a half-filled form.
class _Keep implements AllergyKeep {
  @override
  Future<void> write(String json) async {}

  @override
  Future<({String json, DateTime typedAt})?> read() async {
    final d = AllergyDraft()..substance.text = 'Egg';
    final json = d.toJson();
    d.dispose();
    return (json: json, typedAt: DateTime(2026, 12, 30, 14, 5));
  }

  @override
  Future<void> delete() async {}
}

/// Apart from the other tests of the form: a font loaded for one test stays
/// for every test after it in the file, and theirs are measured with the
/// wider test font.
void main() {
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
  });

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('the strip for a form brought back leaves the chart its room '
        'on a small phone at twice the text, in $locale', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      tester.view.physicalSize = const Size(320, 568) * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final store = (await tester.runAsync(
        () => memoryStore(seed: [buildPatient(id: 'p1')]),
      ))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fhirStoreProvider.overrideWithValue(store),
            chartLogProvider.overrideWithValue(RecordingChartLog()),
            noteAuthorProvider.overrideWithValue(
              const AuditPerson(
                practitionerId: 'pr-osei',
                personId: testPersonId,
                name: 'Dr. B. Osei',
              ),
            ),
            allergyKeepProvider.overrideWith((ref, _) => _Keep()),
          ],
          child: MaterialApp.router(
            locale: locale,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: AppRouter().config(
              deepLinkBuilder: (_) =>
                  const DeepLink.path('/patient/p1/allergies'),
            ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
      final l = lookupAppLocalizations(locale);
      expect(find.text(l.allergyContinue).hitTestable(), findsOneWidget);
      final page = tester.getSize(find.byType(AllergiesScreen)).height;
      expect(page, greaterThan(80));
    });
  }
}
