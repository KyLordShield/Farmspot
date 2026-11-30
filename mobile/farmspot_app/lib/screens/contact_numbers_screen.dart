import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../services/auth_service.dart';
import '../theme.dart';
import '../utils/mobile_number.dart';
import '../widgets/lottie_loader.dart';

class ContactNumbersScreen extends StatefulWidget {
  const ContactNumbersScreen({super.key});

  @override
  State<ContactNumbersScreen> createState() => _ContactNumbersScreenState();
}

class _ContactNumbersScreenState extends State<ContactNumbersScreen> {
  final _number = TextEditingController();
  final _password = TextEditingController();
  final _digits = List.generate(6, (_) => TextEditingController());
  final _focus = List.generate(6, (_) => FocusNode());
  Map<String, dynamic>? _contacts;
  String? _pendingNumber;
  String? _error;
  String? _loading = 'Loading contact numbers...';
  bool _addingBackup = false;
  ({int id, String number})? _primaryChoice;
  DateTime? _resendAt;
  Timer? _timer;

  String get _code => _digits.map((field) => field.text).join();
  int get _remaining {
    final milliseconds =
        _resendAt?.difference(DateTime.now()).inMilliseconds ?? 0;
    return milliseconds > 0 ? (milliseconds + 999) ~/ 1000 : 0;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _number.dispose();
    _password.dispose();
    for (final controller in _digits) {
      controller.dispose();
    }
    for (final node in _focus) {
      node.dispose();
    }
    super.dispose();
  }

  Future<Map<String, dynamic>> _request(
    String method, [
    String suffix = '',
    Map<String, String>? data,
  ]) async {
    final token = await AuthService.getToken();
    if (token == null) {
      throw const FormatException('Sign in to manage your contacts.');
    }
    final uri = Uri.parse('${AuthService.baseUrl}/user/contact-numbers$suffix');
    final headers = {
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };
    final response = await switch (method) {
      'POST' =>
        http
            .post(uri, headers: headers, body: data)
            .timeout(const Duration(seconds: 22)),
      'DELETE' =>
        http.delete(uri, headers: headers).timeout(const Duration(seconds: 22)),
      _ => http.get(uri, headers: headers).timeout(const Duration(seconds: 22)),
    };
    if (response.statusCode == 204) return {};
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 400) {
      throw FormatException(
        payload['message'] as String? ?? 'Could not update your contacts.',
      );
    }
    return payload;
  }

  Future<void> _run(String message, Future<void> Function() action) async {
    if (_loading != null) return;
    setState(() {
      _loading = message;
      _error = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not reach FarmSpot. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = null);
    }
  }

  Future<void> _load() async {
    _loading = null;
    await _run('Loading contact numbers...', () async {
      final contacts = await _request('GET');
      if (mounted) setState(() => _contacts = contacts);
    });
  }

  void _startBackup() {
    _number.clear();
    _password.clear();
    for (final digit in _digits) {
      digit.clear();
    }
    setState(() {
      _addingBackup = true;
      _pendingNumber = null;
      _error = null;
    });
  }

  Future<void> _send() async {
    if (_remaining > 0 || !_addingBackup || _loading != null) return;
    if (_pendingNumber == null) {
      final error = MobileNumber.validate(_number.text);
      if (error != null) {
        setState(() => _error = error);
        return;
      }
    }
    await _run(
      _pendingNumber == null ? 'Sending OTP...' : 'Resending OTP...',
      () async {
        final result = await _request('POST', '/otp', {
          'mobile_number': _pendingNumber ?? _number.text.trim(),
          'primary_change': '0',
        });
        if (!mounted) return;
        for (final digit in _digits) {
          digit.clear();
        }
        setState(() {
          _pendingNumber = result['mobile_number'] as String;
          _resendAt = DateTime.now().add(
            Duration(seconds: result['resend_after'] as int),
          );
        });
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
          if (_remaining == 0) timer.cancel();
          if (mounted) setState(() {});
        });
      },
    );
  }

  void _digitChanged(int index, String value) {
    if (_loading != null) return;
    if (value.length == 6) {
      for (var i = 0; i < 6; i++) {
        _digits[i].text = value[i];
      }
    } else if (value.isNotEmpty) {
      _digits[index].value = TextEditingValue(
        text: value[value.length - 1],
        selection: const TextSelection.collapsed(offset: 1),
      );
      if (index < 5) _focus[index + 1].requestFocus();
    }
    setState(() => _error = null);
    if (_code.length == 6) unawaited(_verify());
  }

  Future<void> _verify() async {
    final number = _pendingNumber;
    if (_loading != null || number == null || _code.length != 6) return;
    FocusScope.of(context).unfocus();
    await _run('Verifying and saving contact...', () async {
      await _request('POST', '/verify', {
        'mobile_number': number,
        'code': _code,
        'primary_change': '0',
      });
      if (!mounted) return;
      setState(() {
        _addingBackup = false;
        _pendingNumber = null;
        _contacts = null;
      });
      final contacts = await _request('GET');
      if (mounted) setState(() => _contacts = contacts);
    });
  }

  Future<void> _makePrimary() async {
    final choice = _primaryChoice;
    if (choice == null || _loading != null) return;
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your current password.');
      return;
    }

    await _run('Updating primary contact...', () async {
      await _request('POST', '/${choice.id}/primary', {
        'current_password': _password.text,
      });
      if (!mounted) return;
      _password.clear();
      setState(() {
        _primaryChoice = null;
        _contacts = null;
      });
      await AuthService.fetchUser();
      final contacts = await _request('GET');
      if (mounted) setState(() => _contacts = contacts);
    });
  }

  Future<void> _remove(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove backup contact?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run('Removing backup contact...', () async {
      await _request('DELETE', '/$id');
      if (!mounted) return;
      setState(() => _contacts = null);
      final contacts = await _request('GET');
      if (mounted) setState(() => _contacts = contacts);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Contact Numbers')),
      body: _loading != null
          ? Center(child: FarmLottieLoading(message: _loading))
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (_primaryChoice case final choice?) ...[
                  Text(
                    'Make ${choice.number} your primary contact? Your current primary will become a backup.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Current password',
                    ),
                  ),
                  FilledButton(
                    onPressed: _makePrimary,
                    child: const Text('Confirm Swap'),
                  ),
                  TextButton(
                    onPressed: () {
                      _password.clear();
                      setState(() {
                        _primaryChoice = null;
                        _error = null;
                      });
                    },
                    child: const Text('Cancel'),
                  ),
                ] else if (_addingBackup)
                  ..._verificationFields()
                else if (_contacts == null)
                  TextButton(onPressed: _load, child: const Text('Retry'))
                else ...[
                  ListTile(
                    leading: const Icon(Icons.phone_outlined),
                    title: const Text('Primary Contact'),
                    subtitle: Text(_contacts!['primary'] as String? ?? ''),
                  ),
                  for (final contact
                      in (_contacts!['backups'] as List).cast<Map>())
                    ListTile(
                      leading: const Icon(Icons.phone_outlined),
                      title: const Text('Backup Contact'),
                      subtitle: Text(contact['mobile_number'] as String),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Backup contact options',
                        onSelected: (action) {
                          final id = contact['id'] as int;
                          if (action == 'primary') {
                            _password.clear();
                            setState(() {
                              _primaryChoice = (
                                id: id,
                                number: contact['mobile_number'] as String,
                              );
                              _error = null;
                            });
                          } else {
                            _remove(id);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'primary',
                            child: Text('Make Primary'),
                          ),
                          PopupMenuItem(
                            value: 'remove',
                            child: Text('Remove Backup'),
                          ),
                        ],
                      ),
                    ),
                  FilledButton(
                    onPressed: _startBackup,
                    child: const Text('Add Backup Contact'),
                  ),
                ],
              ],
            ),
    );
  }

  List<Widget> _verificationFields() => [
    if (_pendingNumber == null) ...[
      TextField(
        controller: _number,
        keyboardType: TextInputType.phone,
        maxLength: 11,
        inputFormatters: MobileNumber.formatters,
        decoration: const InputDecoration(
          hintText: '09XXXXXXXXX',
          labelText: 'Backup mobile number',
        ),
      ),
      FilledButton(
        onPressed: _remaining > 0 ? null : _send,
        child: Text(_remaining > 0 ? 'Send OTP in ${_remaining}s' : 'Send OTP'),
      ),
    ] else ...[
      Text('Enter the six-digit code sent to $_pendingNumber.'),
      const SizedBox(height: 16),
      Row(
        children: List.generate(
          6,
          (index) => Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Semantics(
                label: 'OTP digit ${index + 1}',
                child: TextField(
                  controller: _digits[index],
                  focusNode: _focus[index],
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.darkGreen),
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                  onChanged: (value) => _digitChanged(index, value),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _code.length == 6 ? _verify : null,
        child: const Text('Verify OTP'),
      ),
      TextButton(
        onPressed: _remaining > 0 ? null : _send,
        child: Text(_remaining > 0 ? 'Resend in ${_remaining}s' : 'Resend OTP'),
      ),
    ],
    TextButton(
      onPressed: () => setState(() {
        _addingBackup = false;
        _pendingNumber = null;
        _error = null;
      }),
      child: const Text('Cancel'),
    ),
  ];
}
