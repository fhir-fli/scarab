import 'package:material_ui/material_ui.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// New list (patients-v15): a name, with an example; no name, or the name
/// of a list there already is, says so under the box.
class CreateListDialog extends StatefulWidget {
  const CreateListDialog({this.taken = const [], super.key});

  /// The names of the lists there are.
  final List<String> taken;

  @override
  State<CreateListDialog> createState() => _CreateListDialogState();
}

class _CreateListDialogState extends State<CreateListDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: Text(l.ptNewList),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.ptListExample),
          const SizedBox(height: 16),
          TextField(
            autofillHints: null,
            contextMenuBuilder: scarabTextMenu,
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: l.ptListName,
              errorText: _error,
              errorMaxLines: 3,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l.cancel),
        ),
        TextButton(onPressed: _submit, child: Text(l.create)),
      ],
    );
  }

  void _submit() {
    final l = context.l10n;
    final name = _controller.text.trim();
    final error = name.isEmpty
        ? l.ptListNameNeeded
        : widget.taken.any((t) => _sameName(t, name))
        ? l.ptListExists(name)
        : null;
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, name);
  }
}

/// Two list names are the same list when they differ only in letter case
/// or spacing. Not the search's fold: that merges "Ward 1" and "Ward 11".
bool _sameName(String a, String b) {
  String key(String s) =>
      s.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  return key(a) == key(b);
}
