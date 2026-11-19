import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Placeholder for the clinical notes module.
///
/// Phase 2 will implement the full APSO (Assessment/Plan, Subjective, Objective)
/// note editor with problem-linking and auto-save.
@RoutePage()
class NotesListScreen extends ConsumerWidget {
  const NotesListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.note_alt_outlined, size: 48),
            SizedBox(height: 16),
            Text('Clinical Notes'),
            SizedBox(height: 8),
            Text('Coming in Phase 2 — APSO note editor.'),
          ],
        ),
      ),
    );
  }
}
