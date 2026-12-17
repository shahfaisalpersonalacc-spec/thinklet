import 'package:flutter/material.dart';

import 'api.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// Sign-in screen for the one account (set on the server).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.api, required this.onSignedIn});

  final ApiClient api;
  final void Function(String token, DateTime expiresAt) onSignedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _passFocus = FocusNode();
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    _passFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Enter your username and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.api.login(_user.text.trim(), _pass.text);
      widget.onSignedIn(r.token, r.expiresAt);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The design's pill field: card, 1.5 px line, berry when focused.
  InputDecoration _field({Widget? suffix}) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(26),
      borderSide: BorderSide(color: c, width: 1.5),
    );
    return InputDecoration(
      filled: true,
      fillColor: TC.card,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      suffixIcon: suffix,
      border: border(TC.line),
      enabledBorder: border(TC.line),
      focusedBorder: border(TC.berry),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: ExcludeSemantics(
      child: Text(text, style: inter(size: 13, weight: FontWeight.w500)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TC.bg,
      body: SafeArea(
        child: Stack(
          children: [
            const Positioned(top: 20, right: 20, child: ThemeToggle()),
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(28, 72, 28, 90),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Rise(
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Center(child: ThinkletLogo(size: 72)),
                          const SizedBox(height: 14),
                          Semantics(
                            header: true,
                            child: Text(
                              'Welcome back',
                              textAlign: TextAlign.center,
                              style: grotesk(size: 28, spacing: -0.5),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Sign in to Thinklet',
                            textAlign: TextAlign.center,
                            style: inter(size: 15, color: TC.muted),
                          ),
                          const SizedBox(height: 28),
                          _label('Username'),
                          Semantics(
                            label: 'Username',
                            child: TextField(
                              magnifierConfiguration: webMagnifier,
                              controller: _user,
                              autofillHints: const [AutofillHints.username],
                              textInputAction: TextInputAction.next,
                              onSubmitted: (_) => _passFocus.requestFocus(),
                              style: inter(size: 16),
                              cursorColor: TC.berry,
                              decoration: _field(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          _label('Password'),
                          Semantics(
                            label: 'Password',
                            child: TextField(
                              magnifierConfiguration: webMagnifier,
                              controller: _pass,
                              focusNode: _passFocus,
                              obscureText: !_show,
                              autofillHints: const [AutofillHints.password],
                              textInputAction: TextInputAction.go,
                              onSubmitted: (_) => _submit(),
                              style: inter(size: 16),
                              cursorColor: TC.berry,
                              decoration: _field(
                                suffix: Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: IconButton(
                                    tooltip: _show
                                        ? 'Hide password'
                                        : 'Show password',
                                    onPressed: () =>
                                        setState(() => _show = !_show),
                                    icon: Icon(
                                      _show
                                          ? Icons.visibility_off_outlined
                                          : Icons.visibility_outlined,
                                      size: 19,
                                      color: TC.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 200),
                            child: _error == null
                                ? const SizedBox(width: double.infinity)
                                : Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: Semantics(
                                      liveRegion: true,
                                      child: Text(
                                        _error!,
                                        style: inter(size: 14, color: TC.roseD),
                                      ),
                                    ),
                                  ),
                          ),
                          const SizedBox(height: 20),
                          PillButton(
                            label: 'Sign in',
                            busy: _busy,
                            onTap: _submit,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
