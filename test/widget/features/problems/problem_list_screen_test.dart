import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/problems/providers/problems_provider.dart';
import 'package:scarab/features/problems/screens/problem_list_screen.dart';
import 'package:scarab/l10n/l10n.dart';

import '../../../helpers/helpers.dart';

void main() {
  group('ProblemListScreen', () {
    Widget buildScreen({List<Condition> problems = const []}) {
      return ProviderScope(
        overrides: [
          allProblemsProvider.overrideWith((_) async => problems),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProblemListScreen(),
        ),
      );
    }

    testWidgets('shows empty message when no problems', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.text('No problems recorded.'), findsOneWidget);
    });

    testWidgets('shows active problems section', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          problems: [
            buildCondition(
              id: 'c1',
              patientId: 'p1',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // The section heading, and the problem's own clinical status.
      expect(find.text('Active'), findsNWidgets(2));
      expect(find.text('Hypertension'), findsOneWidget);
    });

    testWidgets('shows resolved problems section', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          problems: [
            buildCondition(
              id: 'c1',
              displayText: 'Old Issue',
              clinicalStatus: 'resolved',
              patientId: 'p1',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // The section heading, and the problem's own clinical status.
      expect(find.text('Resolved'), findsNWidgets(2));
      expect(find.text('Old Issue'), findsOneWidget);
    });

    testWidgets('separates active and resolved', (tester) async {
      await tester.pumpWidget(
        buildScreen(
          problems: [
            buildCondition(
              id: 'c1',
              displayText: 'Active One',
              patientId: 'p1',
            ),
            buildCondition(
              id: 'c2',
              displayText: 'Resolved One',
              clinicalStatus: 'resolved',
              patientId: 'p1',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // The section heading, and the problem's own clinical status.
      expect(find.text('Active'), findsNWidgets(2));
      expect(find.text('Active One'), findsOneWidget);
      // The section heading, and the problem's own clinical status.
      expect(find.text('Resolved'), findsNWidgets(2));
      expect(find.text('Resolved One'), findsOneWidget);
    });

    testWidgets('has FAB to add problem', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('tapping FAB opens add dialog', (tester) async {
      await tester.pumpWidget(buildScreen());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();

      expect(find.text('Add Problem'), findsOneWidget);
    });
  });
}
