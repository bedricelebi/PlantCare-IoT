import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/config.dart';
import '../../../core/theme.dart';
import '../../../core/widgets.dart';
import '../../devices/application/plant_controller.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});
  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(), _password = TextEditingController();
  bool _signup = false, _busy = false, _obscure = true;
  String? _message;
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final c = ref.read(plantControllerProvider);
    try {
      if (c.recoveringPassword) {
        await c.updatePassword(_password.text);
      } else {
        await c.authenticate(_email.text, _password.text, signUp: _signup);
        if (_signup && mounted) {
          setState(
            () => _message =
                'Check your email to confirm your account, then sign in.',
          );
        }
      }
    } catch (e) {
      if (mounted) setState(() => _message = PlantController.readableError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    if (!_email.text.contains('@')) {
      setState(() => _message = 'Enter your email address first.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(plantControllerProvider).resetPassword(_email.text);
      if (mounted) {
        setState(
          () => _message =
              'If an account exists, a password reset link has been sent.',
        );
      }
    } catch (e) {
      if (mounted) setState(() => _message = PlantController.readableError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(plantControllerProvider);
    final recovery = c.recoveringPassword;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      LucideIcons.sprout,
                      size: 48,
                      color: Palette.green,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'A little closer to nature.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      recovery
                          ? 'Choose a new password for your workspace.'
                          : 'Sign in to your PlantCare workspace.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 36),
                    if (c.error != null) Notice(c.error!, warning: true),
                    if (_message != null) Notice(_message!),
                    if (!recovery) ...[
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                        ),
                        validator: (v) =>
                            v == null ||
                                !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                    .hasMatch(v.trim())
                            ? 'Enter a valid email.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      autofillHints: [
                        recovery || _signup
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      decoration: InputDecoration(
                        labelText: 'Password',
                        suffixIcon: IconButton(
                          tooltip: 'Show or hide password',
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                            size: 18,
                          ),
                        ),
                      ),
                      validator: (v) {
                          if (v == null || v.isEmpty) {
                            return 'Enter your password.';
                          }
                        if ((_signup || recovery) && v.length < 12) {
                          return 'Use at least 12 characters.';
                        }
                        return null;
                      },
                      onFieldSubmitted: (_) {
                        if (!_busy) _submit();
                      },
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed:
                          _busy || !AppConfig.configured || c.error != null
                          ? null
                          : _submit,
                      child: Text(
                        _busy
                            ? 'Please wait…'
                            : recovery
                            ? 'Save new password'
                            : _signup
                            ? 'Create account'
                            : 'Sign in',
                      ),
                    ),
                    if (!recovery) ...[
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _busy ? null : _reset,
                        child: const Text('Forgot password?'),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _signup = !_signup;
                                _message = null;
                              }),
                        child: Text(
                          _signup
                              ? 'Already have an account? Sign in'
                              : 'New here? Create an account',
                        ),
                      ),
                    ],
                    const SizedBox(height: 32),
                    const Text(
                      'PlantCare · Team 24\nIstanbul Atlas University',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.8,
                        color: Palette.muted,
                      ),
                    ),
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
