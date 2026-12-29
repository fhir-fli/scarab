import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/person_id.dart';
import 'package:scarab/l10n/l10n.dart';
import 'package:scarab/shared/widgets/text_menu.dart';

/// A person's code, for adding them to another phone as the same person
/// ([PersonId]; ACCESS-ROLES.md, "One person, one identity, on every
/// phone"). Shown as a QR code to scan, and as text to type.
class PersonCodeScreen extends StatelessWidget {
  const PersonCodeScreen({required this.account, super.key});

  final DeviceAccount account;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final code = account.personId;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.personCodeTitle(account.name))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.personCodeBody(account.name),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  // Dark on white whatever the theme: a scanner reads it best
                  // that way round.
                  ColoredBox(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: QrImageView(
                          key: const ValueKey('person-code-qr'),
                          data: code,
                          semanticsLabel: l10n.personCodeTitle(account.name),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SelectableText(
                    contextMenuBuilder: scarabTextMenu,
                    code,
                    key: const ValueKey('person-code-text'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What reads a code with the camera: calls [onCode] with each code seen,
/// and [onRefused], when given, if the person refused the camera. The
/// phone's camera in the app; a stand-in in tests, which have none.
typedef CodeScannerBuilder = Widget Function(
  void Function(String) onCode, {
  VoidCallback? onRefused,
});

final codeScannerProvider = Provider<CodeScannerBuilder>(
  (ref) =>
      (onCode, {onRefused}) => MobileScanner(
        onDetect: (capture) {
          for (final b in capture.barcodes) {
            final v = b.rawValue;
            if (v != null) onCode(v);
          }
        },
        errorBuilder: (context, error) {
          if (onRefused != null &&
              error.errorCode == MobileScannerErrorCode.permissionDenied) {
            // Said by the screen, not here: told after this frame.
            WidgetsBinding.instance.addPostFrameCallback((_) => onRefused());
            return const SizedBox.shrink();
          }
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                context.l10n.personCodeCameraFailed(error.errorCode.name),
                textAlign: TextAlign.center,
              ),
            ),
          );
        },
      ),
);

/// Takes the code of a person who already signs in on another phone: by
/// the camera, or typed. Returns their person id, or nothing when backed
/// out of.
class ScanPersonCodeScreen extends ConsumerStatefulWidget {
  const ScanPersonCodeScreen({super.key});

  @override
  ConsumerState<ScanPersonCodeScreen> createState() => _ScanState();
}

class _ScanState extends ConsumerState<ScanPersonCodeScreen> {
  final _typed = TextEditingController();
  bool _invalid = false;
  bool _done = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _take(String input, {required bool scanned}) {
    if (_done) return;
    final id = PersonId.parse(input);
    if (id == null) {
      // A scanned code that is not a person's is ignored: the camera may be
      // seeing some other code on the way.
      if (!scanned) setState(() => _invalid = true);
      return;
    }
    _done = true;
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scanner = ref.watch(codeScannerProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.personCodeScanTitle)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(l10n.personCodeScanBody, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  AspectRatio(
                    aspectRatio: 1,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: scanner((v) => _take(v, scanned: true)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    autofillHints: null,
                    contextMenuBuilder: scarabTextMenu,
                    key: const ValueKey('person-code-typed'),
                    controller: _typed,
                    decoration: InputDecoration(
                      labelText: l10n.personCodeTypeLabel,
                      errorText: _invalid ? l10n.personCodeInvalid : null,
                    ),
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) {
                      if (_invalid) setState(() => _invalid = false);
                    },
                    onSubmitted: (v) => _take(v, scanned: false),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const ValueKey('person-code-use'),
                    onPressed: () => _take(_typed.text, scanned: false),
                    child: Text(l10n.personCodeUse),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
