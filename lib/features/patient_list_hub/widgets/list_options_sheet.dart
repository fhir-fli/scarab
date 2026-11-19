import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

class ListOptionsSheet extends ConsumerWidget {
  const ListOptionsSheet({required this.list, super.key});

  final FhirList list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = list.title?.valueString ?? 'Untitled';
    final listId = list.id?.valueString;

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          ListTile(
            leading: const Icon(Icons.edit),
            title: const Text('Rename'),
            onTap: () async {
              Navigator.pop(context);
              if (listId == null) return;
              final newName = await _showRenameDialog(context, title);
              if (newName != null && newName.isNotEmpty) {
                await ref
                    .read(patientListServiceProvider)
                    .renameList(
                      listId: listId,
                      newName: newName,
                    );
              }
            },
          ),
          ListTile(
            leading: Icon(
              Icons.delete,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              'Delete',
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
            onTap: () async {
              Navigator.pop(context);
              if (listId == null) return;
              final confirmed = await _showDeleteConfirmation(context, title);
              if (confirmed ?? false) {
                await ref
                    .read(patientListServiceProvider)
                    .deleteList(listId: listId);
              }
            },
          ),
        ],
      ),
    );
  }

  Future<String?> _showRenameDialog(
    BuildContext context,
    String currentName,
  ) {
    final controller = TextEditingController(text: currentName);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename List'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'New name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  Future<bool?> _showDeleteConfirmation(
    BuildContext context,
    String title,
  ) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete List'),
        content: Text('Delete "$title"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
