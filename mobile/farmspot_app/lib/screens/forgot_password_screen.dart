import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme.dart';
import '../widgets/common_widgets.dart';
import '../widgets/lottie_loader.dart';
import '../services/auth_service.dart';
import 'reset_password_screen.dart';

/// Local Philippine numbers have 11 digits. The API also supports the 12-digit
/// 639... and +639... international forms, but no number can exceed its form.
class _PhilippineMobileInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final value = newValue.text;
    final international = value.startsWith('+63') || value.startsWith('63');
    final maxDigits = international ? 12 : 11;
    if (value.replaceAll(RegExp(r'[^0-9]'), '').length > maxDigits) {
      return oldValue;
    }
    if (value.contains('+') && !value.startsWith('+')) return oldValue;
    return newValue;
  }
}

class ForgotPasswordScreen extends StatefulWidget { const ForgotPasswordScreen({super.key}); @override State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState(); }
class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _mobile = TextEditingController(); bool _loading = false; String? _error;
  @override void dispose() { _mobile.dispose(); super.dispose(); }
  String? _validate() { final value = _mobile.text.replaceAll(RegExp(r'[\s()-]'), ''); return RegExp(r'^(09\d{9}|\+639\d{9}|639\d{9})$').hasMatch(value) ? null : 'Enter a Philippine mobile number, e.g. 09171234567.'; }
  Future<void> _send() async {
    final error = _validate(); if (error != null) { setState(() => _error = error); return; }
    setState(() => _loading = true); showFarmLottieLoading(context, message: 'Sending OTP...');
    final result = await AuthService.requestPasswordResetCode(_mobile.text.trim());
    if (!mounted) return; Navigator.of(context, rootNavigator: true).pop(); setState(() => _loading = false);
    if (result.success) { Navigator.of(context).push(MaterialPageRoute(builder: (_) => ResetPasswordScreen(mobileNumber: _mobile.text.trim()))); return; }
    showFarmAlert(context, type: result.isNetworkError ? FarmAlertType.error : FarmAlertType.warning, icon: result.isNetworkError ? Icons.wifi_off_rounded : Icons.sms_failed_outlined, title: result.isNetworkError ? 'No Connection' : 'Unable to Send OTP', message: result.isNetworkError ? 'Check your internet connection and try again.' : (result.message ?? 'We could not send a reset code right now.'));
  }
  @override Widget build(BuildContext context) => Scaffold(body: SingleChildScrollView(child: Column(children: [const FarmSpotHeader(), const SizedBox(height: 8), const FarmSpotLogo(size: 190), Padding(padding: const EdgeInsets.all(24), child: Column(children: [const Text('Forgot Your Password?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.darkGreen)), const SizedBox(height: 8), const Text('Enter the mobile number registered to your FarmSpot account. We will send a 6-digit OTP by SMS.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, height: 1.4, color: Colors.black54)), const SizedBox(height: 26), FarmSpotTextField(hint: '09171234567', controller: _mobile, keyboardType: TextInputType.phone, errorText: _error, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s()-]')), _PhilippineMobileInputFormatter()], onChanged: (_) { if (_error != null) setState(() => _error = null); }), const SizedBox(height: 26), FarmSpotButton(label: _loading ? 'Sending...' : 'Send OTP', onPressed: _loading ? () {} : _send), const SizedBox(height: 20), FarmSpotSwitchLink(question: '----- Remembered your password? -----', actionLabel: 'Back to Log In', onTap: () => Navigator.of(context).pop())]))])));
}
