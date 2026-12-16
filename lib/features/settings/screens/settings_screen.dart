import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scarab/core/security/account_registry.dart';
import 'package:scarab/core/security/session.dart';
import 'package:scarab/features/auth/screens/sign_in_screens.dart';
import 'package:scarab/features/settings/screens/join_main_server_screen.dart';
import 'package:scarab/l10n/l10n.dart';

/// Scarab's Settings (the-tinkering join-v2; SCREEN-JOIN section 5): the
/// main server this phone syncs with, for someone who can add people on
/// this phone, and the people on it. Centred, as the rest of the app's
/// lists (Grey 2026-12-06).
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<SettingsScreen> {
  late Future<String?> _server = _readServer();
  late Future<List<DeviceAccount>> _accounts = _readAccounts();

  Future<String?> _readServer() =>
      ref.read(sessionProvider.notifier).mainServer();

  Future<List<DeviceAccount>> _readAccounts() =>
      ref.read(accountRegistryProvider).read();

  void _reload() => setState(() {
    _server = _readServer();
    _accounts = _readAccounts();
  });

  Future<void> _join() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const JoinMainServerScreen()),
    );
    if (mounted) _reload();
  }

  Future<void> _people() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const PeopleScreen()));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(sessionProvider);
    final addsPeople = session is SessionUnlocked && session.account.addsPeople;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            children: [
              if (addsPeople)
                FutureBuilder(
                  future: _server,
                  builder: (context, snap) {
                    final server = snap.data;
                    return ListTile(
                      key: const ValueKey('settings-main-server'),
                      leading: const Icon(Icons.dns_outlined),
                      title: Text(l10n.settingsMainServer),
                      subtitle: Text(server ?? l10n.settingsNotJoined),
                      // Joined: moving to another main server keeps each
                      // server's records in a store of its own (SCREEN-JOIN
                      // section 5), built next; until then a joined phone
                      // stays where it is.
                      onTap:
                          snap.connectionState == ConnectionState.done &&
                              server == null
                          ? _join
                          : null,
                    );
                  },
                ),
              FutureBuilder(
                future: _accounts,
                builder: (context, snap) => ListTile(
                  key: const ValueKey('settings-people'),
                  leading: const Icon(Icons.people_outline),
                  title: Text(l10n.settingsPeople),
                  subtitle: snap.data == null
                      ? null
                      : Text(l10n.settingsPeopleCount(snap.data!.length)),
                  onTap: _people,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
