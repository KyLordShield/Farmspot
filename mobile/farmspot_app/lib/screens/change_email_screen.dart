import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';

class ChangeEmailScreen extends StatefulWidget {
  const ChangeEmailScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ChangeEmailScreen> createState() => _ChangeEmailScreenState();
}

class _ChangeEmailScreenState extends State<ChangeEmailScreen> {
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  final _code = TextEditingController();
  String? _pendingEmail;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final pendingEmail = _pendingEmail;
    final email = _email.text.trim();
    if (pendingEmail == null && (email.isEmpty || _password.text.isEmpty)) {
      setState(() => _error = 'Enter your new email and current password.');
      return;
    }
    if (pendingEmail != null && _code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit verification code.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    if (pendingEmail == null) {
      final error = await AuthService.requestEmailChange(
        email: email,
        password: _password.text,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error;
        if (error == null) {
          _pendingEmail = email;
          _password.clear();
        }
      });
      return;
    }

    final result = await AuthService.confirmEmailChange(_code.text);
    if (!mounted) return;
    if (result.email != null) {
      Navigator.of(context).pop(result.email);
      return;
    }
    setState(() {
      _busy = false;
      _error = result.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pendingEmail = _pendingEmail;
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Change email')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              pendingEmail == null
                  ? 'Confirm your current password. We’ll send a verification code to your new email.'
                  : 'Enter the code sent to $pendingEmail. It expires after 10 minutes.',
            ),
            const SizedBox(height: 16),
            if (pendingEmail == null) ...[
              TextField(
                controller: _email,
                enabled: !_busy,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'New email'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
              ),
            ] else
              TextField(
                controller: _code,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: const InputDecoration(
                  labelText: 'Verification code',
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                  semanticsLabel: error,
                ),
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(
                _busy
                    ? 'Please wait…'
                    : pendingEmail == null
                    ? 'Send verification code'
                    : 'Verify and change email',
              ),
            ),
            if (pendingEmail != null)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _pendingEmail = null;
                        _error = null;
                        _code.clear();
                      }),
                child: const Text('Request a new code or change address'),
              ),
          ],
        ),
      ),
    );
  }
}
