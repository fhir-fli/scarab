import 'package:auto_route/auto_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';

/// Placeholder for the clinical notes module.
///
/// Phase 2 will implement the full APSO (Assessment/Plan, Subjective, Objective)
/// note editor with problem-linking and auto-save.
@RoutePage()
class NotesListScreen extends ConsumerWidget {
  const NotesListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.note_alt_outlined, size: 48),
            const SizedBox(height: 16),
            Text(context.l10n.notesTitle),
            const SizedBox(height: 8),
            Text(context.l10n.notesComing),
          ],
        ),
      ),
    );
  }
}
