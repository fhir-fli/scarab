import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/language/language_choice.dart';
import 'package:scarab/l10n/l10n.dart';

/// Every language the app has, each named in itself first, so a reader
/// who cannot read the language on screen still finds their own (bumblebee
/// ADR-015), then in the language now shown.
class LanguageList extends ConsumerWidget {
  const LanguageList({this.onChosen, super.key});

  /// Called after a language is chosen.
  final VoidCallback? onChosen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = Localizations.localeOf(context);
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final locale in AppLocalizations.supportedLocales)
          Card(
            child: ListTile(
              key: ValueKey('language-${locale.toLanguageTag()}'),
              minVerticalPadding: 16,
              selected: locale.languageCode == shown.languageCode,
              // Each name in its own language.
              title: Text(
                lookupAppLocalizations(locale).languageName,
                locale: locale,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              subtitle: Text(l10n.languageNameOf(locale.languageCode)),
              onTap: () {
                ref.read(languageChoiceProvider.notifier).choose(locale);
                onChosen?.call();
              },
            ),
          ),
      ],
    );
  }
}

/// The language list as a page of its own.
class LanguageScreen extends StatelessWidget {
  const LanguageScreen({this.onChosen, super.key});

  final VoidCallback? onChosen;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.languageTitle)),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: LanguageList(onChosen: onChosen),
          ),
        ),
      ),
    ),
  );
}

/// Opens the language list; shown on the sign-in screens and People.
class LanguageButton extends StatelessWidget {
  const LanguageButton({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerEnd,
    child: IconButton(
      key: const ValueKey('language-button'),
      icon: const Icon(Icons.translate),
      tooltip: context.l10n.languageTitle,
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (route) =>
              LanguageScreen(onChosen: () => Navigator.of(route).pop()),
        ),
      ),
    ),
  );
}
