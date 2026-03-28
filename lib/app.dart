import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/routing/router.dart';
import 'package:scarab/core/theme/scarab_theme.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

class ScarabApp extends ConsumerStatefulWidget {
  const ScarabApp({super.key});

  @override
  ConsumerState<ScarabApp> createState() => _ScarabAppState();
}

class _ScarabAppState extends ConsumerState<ScarabApp> {
  late final AppRouter _router;

  @override
  void initState() {
    super.initState();
    _router = AppRouter(authService: ref.read(authServiceProvider));
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Scarab',
      theme: ScarabTheme.light(),
      darkTheme: ScarabTheme.dark(),
      routerConfig: _router.config(),
      debugShowCheckedModeBanner: false,
    );
  }
}
