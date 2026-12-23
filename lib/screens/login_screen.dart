import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/auth_model.dart';
import '../providers/app_providers.dart';
import '../services/user_api_service.dart';
import '../theme/app_colors.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  static const Color _otpAccent = Color(0xFF25D366);
  static const Color _otpButtonColor = Color(0xFF128C7E);

  int _selectedTabIndex = 0; // 0 for LOGIN, 1 for SIGN UP
  bool _otpSent = false;
  bool _isLoading = false;
  String? _otpChannel;
  bool _masterOtpEnabled = true;
  int _resendCooldown = 0;
  Timer? _resendTimer;

  // Single synchronized phone controller for consistency across tabs (Fix for Bug 04)
  final TextEditingController _phoneController = TextEditingController();

  // Controllers for Sign Up
  final TextEditingController _signUpNameController = TextEditingController();

  // Common OTP controller
  final TextEditingController _otpController = TextEditingController();

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneController.dispose();
    _signUpNameController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _startResendCooldown([int seconds = 60]) {
    _resendTimer?.cancel();
    final safeSeconds = seconds > 0 ? seconds : 60;
    setState(() => _resendCooldown = safeSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        timer.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  String get _cleanPhone {
    String p = _phoneController.text.trim().replaceAll(RegExp(r'\D'), '');
    if (p.startsWith('91') && p.length == 12) return p.substring(2);
    return p;
  }

  bool _isValidName(String name) {
    return name.trim().length >= 2;
  }

  void _showTermsModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Terms of Service', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
              const Divider(),
              const SizedBox(height: 10),
              const Text(
                'Welcome to Parindey Foods. By placing orders or creating an account, you agree to comply with our delivery terms, fair use policy, and customer guidelines.',
                style: TextStyle(color: Colors.black87, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  void _showPrivacyModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Privacy Policy', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
                ],
              ),
              const Divider(),
              const SizedBox(height: 10),
              const Text(
                'Parindey Foods respects your privacy. We collect your phone number and delivery location exclusively to process and deliver your food orders safely.',
                style: TextStyle(color: Colors.black87, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendOTP({bool isResend = false}) async {
    final phone = _cleanPhone;

    // 1. Phone number validation
    if (phone.length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 10-digit mobile number'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mobile number must start with 6, 7, 8, or 9'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    // 2. Sign Up validations if on Sign Up tab (Tab 1)
    if (_selectedTabIndex == 1) {
      final name = _signUpNameController.text;

      if (!_isValidName(name)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter your full name (at least 2 characters)'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

    }

    setState(() => _isLoading = true);

    try {
      final api = ref.read(userApiServiceProvider);
      _otpController.clear();

      OtpDispatchResult dispatchResult;
      if (_selectedTabIndex == 1) {
        // Sign-Up Tab -> Send Signup OTP
        dispatchResult = await api.sendSignupOtp(phone);
      } else {
        // Login Tab -> Send Login OTP
        try {
          dispatchResult = await api.sendOtp(phone);
        } catch (e) {
          // If HTTP 404 (User is a new user, please sign up first), redirect automatically to Sign-Up!
          if (e is UserApiException && (e.statusCode == 404 || e.message.toLowerCase().contains('sign up') || e.message.toLowerCase().contains('new user'))) {
            setState(() {
              _selectedTabIndex = 1;
              _isLoading = false;
            });

            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Looks like you're new here! Please enter your full name to sign up."),
                  backgroundColor: Color(0xFFfc8019),
                  duration: Duration(seconds: 4),
                ),
              );
            }
            return;
          } else {
            rethrow;
          }
        }
      }

      setState(() {
        _otpSent = true;
        _isLoading = false;
        _otpChannel = dispatchResult.channel;
        _masterOtpEnabled = dispatchResult.masterOtpEnabled;
      });
      _startResendCooldown(dispatchResult.cooldownSeconds);

      if (mounted) {
        final snackMsg = dispatchResult.channel == 'SMS'
            ? (isResend
                ? 'SMS code resent to +91 $phone'
                : 'SMS code requested for +91 $phone')
            : 'OTP ready for +91 $phone';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(snackMsg),
            backgroundColor: dispatchResult.channel == 'SMS' ? _otpButtonColor : const Color(0xFF60b246),
          ),
        );
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        String msg = e is UserApiException ? e.message : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _verifyOTP() async {
    final otp = _otpController.text.trim();

    if (otp.length != 6 || !RegExp(r'^\d{6}$').hasMatch(otp)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 6-digit OTP.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final phone = _cleanPhone;
      final api = ref.read(userApiServiceProvider);
      AuthResponse authResponse;

      if (_selectedTabIndex == 1) {
        // Sign-Up flow -> POST /api/v1/auth/signup
        final name = _signUpNameController.text.trim();
        authResponse = await api.signup(phone: phone, otp: otp, fullName: name);


        ref.read(authProvider.notifier).setLoggedIn(
              authResponse,
              name: name,
            );
      } else {
        // Login flow -> POST /api/v1/auth/verify-otp
        authResponse = await api.verifyOtp(phone, otp, requestedRole: 'ROLE_CUSTOMER');

        ref.read(authProvider.notifier).setLoggedIn(
              authResponse,
              name: authResponse.fullName,
            );
      }

      try {
        final fcmToken = await FirebaseMessaging.instance.getToken();
        if (fcmToken != null) {
          api.registerFcmToken(fcmToken);
        }
      } catch (_) {}

      ref.invalidate(savedAddressesProvider);
      ref.invalidate(customerOrdersProvider);

      setState(() => _isLoading = false);

      final bool isNew = authResponse.isNewUser == true ||
          authResponse.fullName == null ||
          authResponse.fullName!.trim().isEmpty ||
          authResponse.fullName == 'null';

      if (mounted) {
        if (isNew && _selectedTabIndex != 1) {
          Navigator.pushReplacementNamed(context, '/signup-profile');
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Welcome to Parindey Foods!'),
              backgroundColor: Color(0xFF60b246),
            ),
          );
          Navigator.pushReplacementNamed(context, '/home');
        }
      }
    } catch (e) {
      setState(() => _isLoading = false);
      if (mounted) {
        String msg = e is UserApiException ? e.message : e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Verification failed: $msg'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Widget _buildToggleBar(Color themeColor) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey[300]!),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _selectedTabIndex = 0;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedTabIndex == 0 ? themeColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _selectedTabIndex == 0
                      ? [
                          BoxShadow(
                            color: themeColor.withValues(alpha: 0.3),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  'LOGIN',
                  style: TextStyle(
                    color: _selectedTabIndex == 0 ? Colors.white : Colors.grey[700],
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _selectedTabIndex = 1;
                });
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _selectedTabIndex == 1 ? themeColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: _selectedTabIndex == 1
                      ? [
                          BoxShadow(
                            color: themeColor.withValues(alpha: 0.3),
                            blurRadius: 6,
                            offset: const Offset(0, 2),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  'SIGN UP',
                  style: TextStyle(
                    color: _selectedTabIndex == 1 ? Colors.white : Colors.grey[700],
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const themeColor = AppColors.royalNavy;
    final heroHeight = MediaQuery.of(context).size.height * 0.22;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          children: [
            // Responsive Hero Banner
            Stack(
              children: [
                Container(
                  height: heroHeight < 160 ? 160 : heroHeight,
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    image: DecorationImage(
                      image: NetworkImage('https://images.unsplash.com/photo-1504674900247-0877df9cc836?ixlib=rb-4.0.3&auto=format&fit=crop&w=800&q=80'),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Container(
                  height: heroHeight < 160 ? 160 : heroHeight,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        AppColors.royalNavy.withValues(alpha: 0.8),
                        AppColors.royalNavy,
                      ],
                    ),
                  ),
                ),
                Positioned.fill(
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 12.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))
                              ],
                            ),
                            child: ClipOval(
                              child: Image.asset(
                                'assets/logo.png',
                                width: 64,
                                height: 64,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(Icons.restaurant_menu, size: 36, color: themeColor),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'PARINDEY',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Card Container for Login & Sign Up / OTP
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Card(
                elevation: 4,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Segmented Toggle Switcher (LOGIN / SIGN UP)
                      if (!_otpSent) ...[
                        _buildToggleBar(themeColor),

                        const SizedBox(height: 20),

                        // Form Body
                        AnimatedCrossFade(
                          duration: const Duration(milliseconds: 250),
                          crossFadeState: _selectedTabIndex == 0
                              ? CrossFadeState.showFirst
                              : CrossFadeState.showSecond,
                          firstChild: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Login to your account', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE8F8EE),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: _otpAccent.withValues(alpha: 0.4)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.sms_outlined, color: _otpButtonColor, size: 15),
                                    SizedBox(width: 6),
                                    Text(
                                      'Verify your mobile number',
                                      style: TextStyle(
                                        color: _otpButtonColor,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              TextField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                maxLength: 10,
                                enabled: !_isLoading,
                                decoration: InputDecoration(
                                  labelText: '10-Digit Mobile Number',
                                  prefixIcon: const Icon(Icons.phone_android, color: themeColor),
                                  prefixText: '+91 ',
                                  prefixStyle: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87, fontSize: 16),
                                  filled: true,
                                  fillColor: Colors.grey[50],
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: themeColor, width: 2),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          secondChild: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Create a new account', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.black87)),
                              const SizedBox(height: 4),
                              const Text('Fill out your details to verify your mobile number', style: TextStyle(color: Colors.grey, fontSize: 13)),
                              const SizedBox(height: 16),
                              TextField(
                                controller: _signUpNameController,
                                enabled: !_isLoading,
                                decoration: InputDecoration(
                                  labelText: 'Full Name *',
                                  prefixIcon: const Icon(Icons.person_outline, color: themeColor),
                                  filled: true,
                                  fillColor: Colors.grey[50],
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: themeColor, width: 2),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                maxLength: 10,
                                enabled: !_isLoading,
                                decoration: InputDecoration(
                                  labelText: 'Mobile Number *',
                                  prefixIcon: const Icon(Icons.phone_android, color: themeColor),
                                  prefixText: '+91 ',
                                  prefixStyle: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87, fontSize: 16),
                                  filled: true,
                                  fillColor: Colors.grey[50],
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: const BorderSide(color: themeColor, width: 2),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        // GET OTP Button
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: themeColor,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              elevation: 2,
                            ),
                            onPressed: _isLoading ? null : () => _sendOTP(),
                            icon: _isLoading
                                ? const SizedBox.shrink()
                                : const Icon(Icons.chat_rounded, color: Colors.white, size: 19),
                            label: _isLoading
                                ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                                : Text(
                                    _selectedTabIndex == 0 ? 'GET OTP' : 'CREATE ACCOUNT & GET OTP',
                                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.5),
                                  ),
                          ),
                        ),
                      ] else ...[
                        // OTP verification
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Expanded(
                                  child: Text(
                                    'MOBILE VERIFICATION',
                                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: 0.4),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: themeColor,
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                  ),
                                  icon: const Icon(Icons.edit, size: 14),
                                  label: const Text('Edit Phone', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                  onPressed: _isLoading
                                      ? null
                                      : () {
                                          _resendTimer?.cancel();
                                          setState(() {
                                            _otpSent = false;
                                            _resendCooldown = 0;
                                            _otpController.clear();
                                          });
                                        },
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.sms_outlined,
                                  color: Colors.grey[700],
                                  size: 16,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _otpChannel == 'SMS'
                                        ? 'Enter the 6-digit SMS code for +91 $_cleanPhone'
                                        : 'Enter the 6-digit OTP for +91 $_cleanPhone',
                                    style: TextStyle(color: Colors.grey[700], fontSize: 13, height: 1.3),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),

                            TextField(
                              controller: _otpController,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              enabled: !_isLoading,
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 8),
                              decoration: InputDecoration(
                                labelText: 'Enter 6-digit OTP',
                                hintText: '123456',
                                hintStyle: TextStyle(color: Colors.grey[400], letterSpacing: 8),
                                prefixIcon: const Icon(Icons.lock_outline, color: themeColor),
                                filled: true,
                                fillColor: Colors.grey[50],
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(color: themeColor, width: 2),
                                ),
                              ),
                            ),

                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    _resendCooldown > 0
                                        ? 'Resend OTP in ${_resendCooldown}s'
                                        : "Didn't receive a code?",
                                    style: TextStyle(color: Colors.grey[600], fontSize: 12),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: _otpButtonColor,
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  ),
                                  onPressed: (_isLoading || _resendCooldown > 0)
                                      ? null
                                      : () => _sendOTP(isResend: true),
                                  icon: const Icon(Icons.refresh, size: 15),
                                  label: const Text(
                                    'Resend OTP',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                                  ),
                                ),
                              ],
                            ),

                            if (_masterOtpEnabled) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.orange[50],
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.orange[200]!),
                                ),
                                child: const Row(
                                  children: [
                                    Icon(Icons.info_outline, color: Color(0xFFe65100), size: 18),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Master OTP active: Use 123456 or 000000',
                                        style: TextStyle(color: Color(0xFFe65100), fontWeight: FontWeight.bold, fontSize: 12),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 20),

                            SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: themeColor,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                  elevation: 2,
                                ),
                                onPressed: _isLoading ? null : _verifyOTP,
                                child: _isLoading
                                    ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                                    : const Text('VERIFY & PROCEED', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.5)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 16),

            // Continue as Guest Option
            if (!_otpSent)
              TextButton(
                onPressed: () {
                  Navigator.pushReplacementNamed(context, '/home');
                },
                child: const Text(
                  'Continue as Guest',
                  style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),

            const SizedBox(height: 12),

            // Fix for Bug 01: Interactive, Clickable Terms of Service & Privacy Policy Links
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('By continuing, you agree to Parindey\'s ', style: TextStyle(color: Colors.grey, fontSize: 12)),
                  InkWell(
                    onTap: () => _showTermsModal(context),
                    child: const Text(
                      'Terms of Service',
                      style: TextStyle(color: themeColor, fontWeight: FontWeight.bold, fontSize: 12, decoration: TextDecoration.underline),
                    ),
                  ),
                  const Text(' & ', style: TextStyle(color: Colors.grey, fontSize: 12)),
                  InkWell(
                    onTap: () => _showPrivacyModal(context),
                    child: const Text(
                      'Privacy Policy',
                      style: TextStyle(color: themeColor, fontWeight: FontWeight.bold, fontSize: 12, decoration: TextDecoration.underline),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
