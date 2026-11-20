import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/resource_list.dart';

void main() {
  group('ResourceListSection', () {
    testWidgets('shows title', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ResourceListSection<String>(
              title: 'Test Section',
              items: const [],
              itemBuilder: (_, item) => Text(item),
            ),
          ),
        ),
      );

      expect(find.text('Test Section'), findsOneWidget);
    });

    testWidgets('shows empty message when no items', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ResourceListSection<String>(
              title: 'Empty',
              items: const [],
              itemBuilder: (_, item) => Text(item),
              emptyMessage: 'Nothing here',
            ),
          ),
        ),
      );

      expect(find.text('Nothing here'), findsOneWidget);
    });

    testWidgets('renders items with builder', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ResourceListSection<String>(
              title: 'Items',
              items: const ['Alpha', 'Beta'],
              itemBuilder: (_, item) => Text(item),
            ),
          ),
        ),
      );

      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
    });

    testWidgets('shows add button when onAdd provided', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ResourceListSection<String>(
              title: 'With Add',
              items: const [],
              itemBuilder: (_, item) => Text(item),
              onAdd: () {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.add), findsOneWidget);
    });

    testWidgets('hides add button when onAdd is null', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ResourceListSection<String>(
              title: 'No Add',
              items: const [],
              itemBuilder: (_, item) => Text(item),
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.add), findsNothing);
    });
  });
}
