import 'package:auto_route/auto_route.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/features/chart/screens/chart_screen.dart';
import 'package:scarab/l10n/l10n.dart';

/// A chart page that has a place in the menu but no design built yet.
@RoutePage()
class NotBuiltScreen extends StatelessWidget {
  const NotBuiltScreen({
    @PathParam('section') required this.section,
    super.key,
  });

  final String section;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final s = ChartSection.values.asNameMap()[section];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          s == null ? section : sectionLabel(l, s),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(l.notBuilt),
      ],
    );
  }
}
