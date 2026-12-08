import '../../services/google_sign_in_session.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../state/calendar_state.dart';
import '../../theme/app_theme.dart';
import '../../widgets/educational_3d_experience.dart';
import 'student_login_dialog.dart';
import 'google_registration_dialog.dart';
import '../../services/api_service.dart';

class LoginScreen extends StatefulWidget {
  final CalendarState state;
  final VoidCallback onLoginComplete;
  final Future<UserCredential> Function()? googleAuthenticator;
  final ApiService? apiService;

  const LoginScreen({
    super.key,
    required this.state,
    required this.onLoginComplete,
    this.googleAuthenticator,
    this.apiService,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  bool _isLoading = false;
  String? _errorMessage;
  String? _progressMessage;
  late AnimationController _animController;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  Future<void> _initializeGoogleSignIn() => GoogleSignInSession.initialize();

  Future<void> _handleGoogleSignIn() async {
    if (_isLoading) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _progressMessage = 'Opening Google sign-in…';
    });

    try {
      UserCredential userCredential;

      if (widget.googleAuthenticator != null) {
        userCredential = await widget.googleAuthenticator!()
            .timeout(const Duration(seconds: 90));
      } else if (kIsWeb) {
        final provider = GoogleAuthProvider();
        provider.addScope('email');
        userCredential = await FirebaseAuth.instance
            .signInWithPopup(provider)
            .timeout(const Duration(seconds: 90));
        if (!mounted) return;
      } else {
        await _initializeGoogleSignIn();
        if (!mounted) return;
        final account = await GoogleSignIn.instance.authenticate(
            scopeHint: ['email']).timeout(const Duration(seconds: 90));
        if (!mounted) return;
        await GoogleSignInSession.remember(account)
            .timeout(const Duration(seconds: 5));
        final idToken = account.authentication.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw Exception(
            'Google could not complete sign-in. Please try again.',
          );
        }
        final credential = GoogleAuthProvider.credential(idToken: idToken);
        setState(() => _progressMessage = 'Verifying your Google account…');
        userCredential = await FirebaseAuth.instance
            .signInWithCredential(credential)
            .timeout(const Duration(seconds: 30));
      }

      if (!mounted) return;
      final user = userCredential.user;
      if (user == null || user.email == null) {
        throw Exception('Sign-in failed. Please try again.');
      }

      final email = user.email!.toLowerCase();
      final displayName = user.displayName ?? _formatNameFromEmail(email);
      setState(() => _progressMessage =
          'Completing sign-in. The server may take up to a minute to respond…');

      final idToken =
          await user.getIdToken().timeout(const Duration(seconds: 20));
      if (idToken == null) throw Exception('Please sign in with Google again.');
      if (!mounted) return;
      final api = widget.apiService ?? ApiService();
      var session =
          await api.googleSession(idToken).timeout(const Duration(seconds: 60));
      if (!mounted) return;
      if (session['requiresRegistration'] == true) {
        final registered = await showDialog<Map<String, dynamic>>(
          context: context,
          barrierDismissible: false,
          builder: (_) => GoogleRegistrationDialog(
              idToken: idToken,
              email: email,
              displayName: displayName,
              apiService: api),
        );
        if (!mounted) return;
        if (registered == null) {
          setState(() =>
              _errorMessage = 'Complete registration to finish signing in.');
          return;
        }
        session = registered;
      }
      if (session['student'] is! Map || session['token'] is! String) {
        throw Exception(
            'The server could not complete sign-in. Please try again.');
      }
      final profile = Map<String, dynamic>.from(session['student'] as Map);
      widget.state.loginStudent(
          email: profile['email'],
          studentId: profile['studentId'],
          fullName: profile['fullName'],
          department: profile['department']);
      widget.onLoginComplete();
      // Drive permission is requested by the explicit sync action.
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Google sign-in took too long. Check your connection and try again.';
      });
    } on FirebaseAuthException catch (e) {
      debugPrint('Firebase Google sign-in failed (${e.code}): ${e.message}');
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message ?? 'Authentication failed. Please try again.';
      });
    } on GoogleSignInException catch (e) {
      // Android can report configuration failures as cancellation, even after
      // an account is selected. Always show feedback instead of returning silently.
      debugPrint('Google sign-in failed (${e.code}): ${e.description}');
      if (!mounted) return;
      setState(() {
        _errorMessage = e.code == GoogleSignInExceptionCode.canceled
            ? 'Google sign-in did not finish. Please try again or use email sign-in.'
            : e.description ?? 'Google sign-in failed. Please try again.';
      });
    } catch (e) {
      debugPrint('Google sign-in failed: $e');
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _progressMessage = null;
        });
      }
    }
  }

  void _openEmailLogin() {
    showDialog(
      context: context,
      builder: (_) => StudentLoginDialog(state: widget.state),
    ).then((_) {
      if (widget.state.isLoggedIn) {
        widget.onLoginComplete();
      }
    });
  }

  String _formatNameFromEmail(String email) {
    final handle = email.split('@').first;
    final parts = handle.split(RegExp(r'[._-]'));
    return parts
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase() + p.substring(1).toLowerCase())
        .join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? AppTheme.surfaceDark : const Color(0xFFF8FAFC),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: Educational3DBackground(opacity: 0.24),
          ),
          SafeArea(
            child: FadeTransition(
              opacity: _fadeAnim,
              child: Center(
                child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(height: 40),

                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFEA580C), Color(0xFFF97316)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFEA580C).withValues(alpha: 0.3),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.school_rounded,
                        color: Colors.white, size: 40),
                  ),
                  const SizedBox(height: 24),

                  Text(
                    'Edutools',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'United International University',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.white54 : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Academic Calendar, Routine & Tools',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 48),

                  // UIU email recommendation
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C).withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color:
                              const Color(0xFFEA580C).withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded,
                            size: 18, color: Color(0xFFEA580C)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Use your UIU student email for the best experience\n(e.g. student@bscse.uiu.ac.bd)',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? const Color(0xFFFDBA74)
                                  : const Color(0xFF9A3412),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Google Sign-In button
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _isLoading ? null : _handleGoogleSignIn,
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            isDark ? const Color(0xFF1E293B) : Colors.white,
                        foregroundColor:
                            isDark ? Colors.white : const Color(0xFF0F172A),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.5),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  padding: const EdgeInsets.all(2),
                                  child: const Text(
                                    'G',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF4285F4),
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Text(
                                  'Continue with Google',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  if (_isLoading && _progressMessage != null) ...[
                    Text(_progressMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 16),
                  ],

                  Row(
                    children: [
                      Expanded(
                          child: Divider(
                              color: isDark
                                  ? Colors.white24
                                  : const Color(0xFFE2E8F0))),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          'or',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.white38
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                      Expanded(
                          child: Divider(
                              color: isDark
                                  ? Colors.white24
                                  : const Color(0xFFE2E8F0))),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Email/Password sign-in button
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: _isLoading ? null : _openEmailLogin,
                      icon: const Icon(Icons.email_outlined, size: 20),
                      label: const Text(
                        'Sign in with UIU Email',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEA580C),
                        side: BorderSide(
                            color:
                                const Color(0xFFEA580C).withValues(alpha: 0.4)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),

                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              size: 16, color: Color(0xFFEF4444)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(
                                  color: Color(0xFFEF4444), fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 48),

                  Text(
                    'By signing in, you agree to use this app\nfor academic purposes only.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.5,
                      color: isDark ? Colors.white30 : const Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
        ],
      ),
    );
  }
}
