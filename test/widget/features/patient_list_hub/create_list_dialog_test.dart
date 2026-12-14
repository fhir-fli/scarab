import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/patient_list_hub/widgets/create_list_dialog.dart';
import 'package:scarab/l10n/l10n.dart';

void main() {
  group('CreateListDialog', () {
    testWidgets('shows title and input', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: CreateListDialog()),
        ),
      );

      expect(find.text('New list'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, 'List name'),
        findsOneWidget,
      );
    });

    testWidgets('has cancel and create buttons', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: CreateListDialog()),
        ),
      );

      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
    });

    testWidgets('does not submit on empty input', (tester) async {
      String? result;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => const CreateListDialog(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      // Dialog stays open, and says why.
      expect(find.text('New list'), findsOneWidget);
      expect(find.text('Enter a name for the list'), findsOneWidget);
      expect(result, isNull);
    });

    testWidgets('returns name on submit', (tester) async {
      String? result;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => const CreateListDialog(),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'List name'),
        'Monday Clinic',
      );
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();

      expect(result, 'Monday Clinic');
    });

    for (final (taken, typed, refused) in [
      ('Ward 1', 'ward  1 ', true),
      ('Ward 1', 'Ward 11', false),
      ('Room 10', 'Room 100', false),
      ('عيادة الاثنين', 'عيادة الثلاثاء', false),
      ('عيادة الاثنين', 'عيادة الاثنين', true),
    ]) {
      testWidgets('"$typed" with "$taken" taken: '
          '${refused ? 'refused' : 'made'}', (tester) async {
        String? result;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    result = await showDialog<String>(
                      context: context,
                      builder: (_) => CreateListDialog(taken: [taken]),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'List name'),
          typed,
        );
        await tester.tap(find.text('Create'));
        await tester.pumpAndSettle();
        expect(result, refused ? isNull : typed.trim());
        expect(
          find.textContaining('There is already a list called'),
          refused ? findsOneWidget : findsNothing,
        );
      });
    }
  });
}
