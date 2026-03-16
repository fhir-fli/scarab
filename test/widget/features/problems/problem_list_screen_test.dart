import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scarab/features/problems/providers/problems_provider.dart';
import 'package:scarab/features/problems/screens/problem_list_screen.dart';

import '../../../helpers/helpers.dart';

void main() {
  group('ProblemListScreen', () {
    Widget buildScreen({List<Condition> problems = const []}) {
      return ProviderScope(
        overrides: [
          allProblemsProvider.overrideWith((_) async => problems),
        ],
        child: const MaterialApp(home: ProblemListScreen()),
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
              displayText: 'Hypertension',
              patientId: 'p1',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active'), findsOneWidget);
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

      expect(find.text('Resolved'), findsOneWidget);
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

      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Active One'), findsOneWidget);
      expect(find.text('Resolved'), findsOneWidget);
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
