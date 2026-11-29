import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../theme.dart';

class AccountAppealScreen extends StatefulWidget {
  final String email;
  final String appealToken;
  final String? takedownReason;
  final DateTime? deadline;

  const AccountAppealScreen({
    super.key,
    required this.email,
    required this.appealToken,
    this.takedownReason,
    this.deadline,
  });

  @override
  State<AccountAppealScreen> createState() => _AccountAppealScreenState();
}

class _AccountAppealScreenState extends State<AccountAppealScreen> {
  static const _maxReasonLength = 2000;
  static const _philippineOffset = Duration(hours: 8);
  final _reasonController = TextEditingController();
  bool _sending = false;
  String? _error;
  ({String title, String message})? _outcome;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final reason = _reasonController.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'Explain why your account should be restored.');
      return;
    }
    if (reason.runes.length > _maxReasonLength) {
      setState(() => _error = 'Keep your explanation within 2,000 characters.');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    final result = await AuthService.submitAccountAppeal(
      appealToken: widget.appealToken,
      reason: reason,
    );

    if (!mounted) return;
    setState(() {
      _sending = false;
      if (result.success || result.isAppealPending) {
        _outcome = (
          title: 'Appeal under review',
          message:
              'The Association will review your appeal. Your account stays suspended until it is approved.',
        );
      } else if (result.isAppealLocked || result.statusCode == 401) {
        _outcome = (
          title: result.isAppealLocked ? 'Account locked' : 'Sign in again',
          message:
              result.message ??
              'Return to sign-in to check your appeal status.',
        );
      } else {
        _error = result.isNetworkError
            ? 'Check your connection and try again.'
            : result.message ?? 'Could not send your appeal. Try again.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    final deadline = widget.deadline?.toUtc().add(_philippineOffset);
    final suspensionReason = widget.takedownReason?.trim() ?? '';
    final outcome = _outcome;

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.darkGreen,
        surfaceTintColor: Colors.transparent,
        title: const Text('Account appeal'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    outcome?.title ?? 'Request a review',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: AppColors.darkGreen,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    outcome?.message ??
                        'Tell the Association why your suspended account should be restored.',
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  if (outcome == null) ...[
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F7F2),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Account', style: theme.textTheme.labelLarge),
                          const SizedBox(height: 3),
                          Text(widget.email),
                          if (suspensionReason.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Text(
                              'Suspension reason',
                              style: theme.textTheme.labelLarge,
                            ),
                            const SizedBox(height: 3),
                            Text(suspensionReason),
                          ],
                          if (deadline != null) ...[
                            const SizedBox(height: 14),
                            Text(
                              'Submit by',
                              style: theme.textTheme.labelLarge,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${localizations.formatFullDate(deadline)} at '
                              '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(deadline))} '
                              'Philippine time.',
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      controller: _reasonController,
                      enabled: !_sending,
                      minLines: 4,
                      maxLines: 7,
                      maxLength: _maxReasonLength,
                      maxLengthEnforcement:
                          MaxLengthEnforcement.truncateAfterCompositionEnds,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                      decoration: InputDecoration(
                        alignLabelWithHint: true,
                        border: const OutlineInputBorder(),
                        labelText: 'Your explanation',
                        hintText:
                            'Include details that may help with the review.',
                        errorText: _error,
                        errorMaxLines: 3,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  FilledButton(
                    onPressed: _sending
                        ? null
                        : outcome == null
                        ? _submit
                        : () => Navigator.of(context).pop(),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: AppColors.primaryGreen,
                      foregroundColor: Colors.white,
                    ),
                    child: Text(
                      outcome != null
                          ? 'Back to sign in'
                          : _sending
                          ? 'Submitting…'
                          : 'Submit appeal',
                    ),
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
