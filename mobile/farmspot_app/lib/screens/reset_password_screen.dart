import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets/common_widgets.dart';
import '../widgets/farmspot_loader.dart';
import '../widgets/lottie_loader.dart';
import 'set_new_password_screen.dart';

/// OTP verification step. A password screen is unreachable until this succeeds.
class ResetPasswordScreen extends StatefulWidget {
  final String mobileNumber;

  const ResetPasswordScreen({super.key, required this.mobileNumber});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _codeControllers = List.generate(6, (_) => TextEditingController());
  final _codeFocusNodes = List.generate(6, (_) => FocusNode());

  bool _loading = false;
  int _seconds = 60;
  Timer? _timer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _codeFocusNodes.first.requestFocus();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final controller in _codeControllers) {
      controller.dispose();
    }
    for (final focusNode in _codeFocusNodes) {
      focusNode.dispose();
    }
    super.dispose();
  }

  String get _code =>
      _codeControllers.map((controller) => controller.text).join();

  void _startTimer() {
    _timer?.cancel();
    setState(() => _seconds = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _seconds <= 1) {
        timer.cancel();
        if (mounted) setState(() => _seconds = 0);
        return;
      }
      setState(() => _seconds--);
    });
  }

  void _handleDigitChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');

    // A six-digit code copied from the SMS can be pasted into any box.
    if (digits.length > 1) {
      for (var i = 0; i < _codeControllers.length; i++) {
        _codeControllers[i].text = i < digits.length ? digits[i] : '';
      }
      final lastFilledIndex = digits.length > 6 ? 5 : digits.length - 1;
      _codeFocusNodes[lastFilledIndex].requestFocus();
      setState(() {});
      _verifyWhenComplete();
      return;
    }

    _codeControllers[index].text = digits;
    _codeControllers[index].selection = TextSelection.collapsed(
      offset: _codeControllers[index].text.length,
    );

    if (digits.isNotEmpty && index < _codeFocusNodes.length - 1) {
      _codeFocusNodes[index + 1].requestFocus();
    }
    setState(() => _error = null);
    _verifyWhenComplete();
  }

  void _handleKey(int index, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.backspace &&
        _codeControllers[index].text.isEmpty &&
        index > 0) {
      _codeFocusNodes[index - 1].requestFocus();
    }
  }

  void _verifyWhenComplete() {
    if (!_loading && _code.length == 6) {
      _verify();
    }
  }

  Future<void> _verify() async {
    if (_loading || _code.length != 6) return;

    FocusScope.of(context).unfocus();
    setState(() => _loading = true);
    // Use the same branded intro/loading Lottie while the verified user moves
    // into the password-reset step.
    showFarmLottieLoading(context, message: 'Verifying OTP...');

    final result = await AuthService.verifyPasswordResetCode(
      mobileNumber: widget.mobileNumber,
      code: _code,
    );

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    setState(() => _loading = false);

    if (result.success && result.resetToken != null) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => SetNewPasswordScreen(
            mobileNumber: widget.mobileNumber,
            resetToken: result.resetToken!,
          ),
        ),
      );
      return;
    }

    final message = result.isNetworkError
        ? 'Check your internet connection and try again.'
        : (result.message ?? 'We could not verify that OTP.');
    setState(() => _error = message);
    showFarmAlert(
      context,
      type: FarmAlertType.warning,
      title: result.isNetworkError ? 'No Connection' : 'Check Your OTP',
      message: message,
    );
  }

  Future<void> _resend() async {
    if (_seconds > 0 || _loading) return;

    setState(() => _loading = true);
    showFarmLottieLoading(context, message: 'Sending a new OTP...');
    final result = await AuthService.requestPasswordResetCode(
      widget.mobileNumber,
    );

    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    setState(() => _loading = false);

    if (!result.success) {
      showFarmAlert(
        context,
        type: FarmAlertType.warning,
        title: 'Unable to Send OTP',
        message: result.message ?? 'Please try again later.',
      );
      return;
    }

    for (final controller in _codeControllers) {
      controller.clear();
    }
    setState(() => _error = null);
    _codeFocusNodes.first.requestFocus();
    _startTimer();
    showFarmAlert(
      context,
      type: FarmAlertType.success,
      title: 'OTP Sent',
      message:
          'If the number belongs to a FarmSpot account, a new OTP is on its way.',
    );
  }

  Widget _buildOtpBox(int index) {
    return SizedBox(
      width: 46,
      child: Focus(
        onKeyEvent: (_, event) {
          _handleKey(index, event);
          return KeyEventResult.ignored;
        },
        child: TextField(
          controller: _codeControllers[index],
          focusNode: _codeFocusNodes[index],
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.darkGreen,
          ),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (value) => _handleDigitChanged(index, value),
          decoration: InputDecoration(
            counterText: '',
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: _error == null
                    ? AppColors.primaryGreen
                    : Colors.red.shade400,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: AppColors.primaryGreen,
                width: 2,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          children: [
            const FarmSpotHeader(),
            const SizedBox(height: 8),
            const FarmSpotLogo(size: 190),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const Text(
                    'Verify Your OTP',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: AppColors.darkGreen,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Enter the 6-digit code sent by SMS to ${widget.mobileNumber}.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(6, _buildOtpBox),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.red.shade700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Text(
                    'Verification starts automatically after the last digit. You can also use the button below.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 20),
                  FarmSpotButton(
                    label: _loading ? 'Verifying...' : 'Verify OTP',
                    onPressed: _loading || _code.length != 6 ? () {} : _verify,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _seconds > 0 || _loading ? null : _resend,
                    child: Text(
                      _seconds > 0
                          ? 'Resend available in $_seconds seconds'
                          : "Didn't get it? Send a new OTP",
                      style: const TextStyle(
                        color: AppColors.primaryGreen,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FarmSpotSwitchLink(
                    question: '----- Changed your mind? -----',
                    actionLabel: 'Back to Log In',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
