import 'package:fhir_r4/fhir_r4.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/providers/patient_list_providers.dart';

class ListOptionsSheet extends ConsumerWidget {
  const ListOptionsSheet({required this.list, super.key});

  final FhirList list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = list.title?.valueString ?? context.l10n.untitled;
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
            title: Text(context.l10n.rename),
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
              context.l10n.delete,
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
        title: Text(ctx.l10n.renameListTitle),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: ctx.l10n.renameListLabel,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: Text(ctx.l10n.rename),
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
        title: Text(ctx.l10n.deleteListTitle),
        content: Text(ctx.l10n.deleteListBody(title)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ctx.l10n.delete),
          ),
        ],
      ),
    );
  }
}
