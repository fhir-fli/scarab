// The app's Android window with one text box that does not turn autofill
// off itself, as a search bar and the note editor's link and colour boxes
// do not (hipaa-program REQUEST-scarab item 18). It runs in Scarab's own
// activity and view, so what the phone's autofill service is handed here
// is what ScarabFlutterView alone lets through.
//
// Built by run_autofill_probe.sh in its "view" mode:
//   flutter build apk --debug -t tool/device_tests/autofill_view_main.dart
import 'package:material_ui/material_ui.dart';

void main() => runApp(const _ViewOnly());

class _ViewOnly extends StatefulWidget {
  const _ViewOnly();

  @override
  State<_ViewOnly> createState() => _ViewOnlyState();
}

class _ViewOnlyState extends State<_ViewOnly> {
  bool _done = false;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _done
              ? const Text('Done')
              : Column(
                  children: [
                    // No autofillHints: Flutter's default, autofill on.
                    const TextField(
                      autofocus: true,
                      decoration: InputDecoration(labelText: 'Your name'),
                    ),
                    FilledButton(
                      onPressed: () => setState(() => _done = true),
                      child: const Text('Next'),
                    ),
                  ],
                ),
        ),
      ),
    ),
  );
}
