import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/notes/screens/notes_list_screen.dart';

void main() {
  group('NotesListScreen', () {
    testWidgets('shows placeholder text', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: NotesListScreen()),
        ),
      );

      expect(find.text('Clinical Notes'), findsOneWidget);
      expect(find.textContaining('Phase 2'), findsOneWidget);
    });
  });
}
