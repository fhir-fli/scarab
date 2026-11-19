import 'package:material_ui/material_ui.dart';

/// A generic list widget for displaying FHIR resources with a header,
/// optional empty state, and item builder.
class ResourceListSection<T> extends StatelessWidget {
  const ResourceListSection({
    required this.title,
    required this.items,
    required this.itemBuilder,
    this.emptyMessage = 'None recorded',
    this.onAdd,
    super.key,
  });

  final String title;
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final String emptyMessage;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (onAdd != null)
              IconButton(
                icon: const Icon(Icons.add, size: 20),
                onPressed: onAdd,
                visualDensity: VisualDensity.compact,
                tooltip: 'Add $title',
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              emptyMessage,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ...items.map((item) => itemBuilder(context, item)),
      ],
    );
  }
}
