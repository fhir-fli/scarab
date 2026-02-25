import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:scarab/core/routing/router.gr.dart';
import 'package:scarab/shared/providers/auth_provider.dart';

@RoutePage()
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isRegistering = false;

  @override
  void initState() {
    super.initState();
    unawaited(_checkFirstUser());
  }

  Future<void> _checkFirstUser() async {
    final authService = ref.read(authServiceProvider);
    final isFirst = await authService.isFirstUser();
    if (isFirst && mounted) {
      setState(() => _isRegistering = true);
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final notifier = ref.read(authStateProvider.notifier);
    if (_isRegistering) {
      await notifier.register(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
    } else {
      await notifier.login(
        username: _usernameController.text.trim(),
        password: _passwordController.text,
      );
    }

    final authState = ref.read(authStateProvider);
    if (authState.hasValue && authState.value != null && mounted) {
      await context.router
          .replaceAll([const PatientListRoute()]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authStateProvider);
    final isLoading = authState.isLoading;
    final error = authState.error;

    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _isRegistering
                          ? 'Create First Account'
                          : 'Sign In',
                      style:
                          Theme.of(context).textTheme.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                    if (_isRegistering) ...[
                      const SizedBox(height: 8),
                      Text(
                        'No users exist yet. '
                        'Create the first account.',
                        style:
                            Theme.of(context).textTheme.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    ],
                    const SizedBox(height: 24),
                    TextFormField(
                      controller: _usernameController,
                      decoration: const InputDecoration(
                        labelText: 'Username',
                      ),
                      textInputAction: TextInputAction.next,
                      autofocus: true,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty)
                              ? 'Required'
                              : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _passwordController,
                      decoration: const InputDecoration(
                        labelText: 'Password',
                      ),
                      obscureText: true,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _submit(),
                      validator: (v) =>
                          (v == null || v.isEmpty)
                              ? 'Required'
                              : null,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        error.toString(),
                        style: TextStyle(
                          color:
                              Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: isLoading ? null : _submit,
                      child: isLoading
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : Text(
                              _isRegistering
                                  ? 'Create Account'
                                  : 'Sign In',
                            ),
                    ),
                    if (!_isRegistering) ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => setState(
                          () => _isRegistering = true,
                        ),
                        child: const Text('Register new account'),
                      ),
                    ] else ...[
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => setState(
                          () => _isRegistering = false,
                        ),
                        child: const Text('Back to sign in'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
