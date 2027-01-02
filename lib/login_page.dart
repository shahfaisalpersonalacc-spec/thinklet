import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'phone_text.dart';
import 'planner/art.dart';
import 'planner/ui.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// The steps of signing in: sign in, create an account, confirm the email
/// with its 6-digit code, forgot password, and set a new one.
enum _Step { signIn, signUp, verify, forgot, reset }

/// Sign-in, sign-up and password reset (codes arrive by email).
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.api, required this.onSignedIn});

  final ApiClient api;
  final void Function(String token, DateTime expiresAt) onSignedIn;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _pass = TextEditingController();
  final _pass2 = TextEditingController();
  final _code = TextEditingController();
  final _passFocus = FocusNode();

  _Step _step = _Step.signIn;
  bool _busy = false;
  bool _show = false;
  String? _error;
  String? _info; // e.g. "New code sent."

  // "Send again" waits a minute between codes (the server does too).
  int _resendIn = 0;
  Timer? _resendTimer;

  @override
  void dispose() {
    _email.dispose();
    _username.dispose();
    _pass.dispose();
    _pass2.dispose();
    _code.dispose();
    _passFocus.dispose();
    _resendTimer?.cancel();
    super.dispose();
  }

  String get _emailText => _email.text.trim();

  void _go(_Step step, {String? info}) {
    setState(() {
      _step = step;
      _error = null;
      _info = info;
      _code.clear();
      _pass2.clear();
    });
  }

  void _startResendWait() {
    _resendTimer?.cancel();
    setState(() => _resendIn = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  /// Runs [task] with the busy spinner; shows its error message on failure.
  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await task();
    } on NeedsVerification catch (e) {
      if (e.email != null) _email.text = e.email!; // signed in by username
      _startResendWait();
      _go(_Step.verify, info: e.message);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _signedIn(({String token, DateTime expiresAt}) r) =>
      widget.onSignedIn(r.token, r.expiresAt);

  String? _checkNewPassword() {
    if (_pass.text.length < 8) {
      return 'Use at least 8 characters for the password.';
    }
    if (_pass.text != _pass2.text) return "The two passwords don't match.";
    return null;
  }

  Future<void> _submit() async {
    final missing = switch (_step) {
      _Step.signIn => _emailText.isEmpty || _pass.text.isEmpty,
      _Step.signUp =>
        _username.text.trim().isEmpty ||
            _emailText.isEmpty ||
            _pass.text.isEmpty,
      _Step.verify => _code.text.trim().length != 6,
      _Step.forgot => _emailText.isEmpty,
      _Step.reset => _code.text.trim().length != 6 || _pass.text.isEmpty,
    };
    if (missing) {
      setState(
        () => _error = switch (_step) {
          _Step.signIn => 'Enter your username or email, and password.',
          _Step.signUp => 'Enter a username, your email and a password.',
          _Step.verify ||
          _Step.reset => 'Enter the 6-digit code from the email.',
          _Step.forgot => 'Enter your email.',
        },
      );
      return;
    }
    if (_step == _Step.signUp || _step == _Step.reset) {
      final bad = _checkNewPassword();
      if (bad != null) return setState(() => _error = bad);
    }
    final api = widget.api;
    final code = _code.text.trim();
    await _run(() async {
      switch (_step) {
        case _Step.signIn:
          _signedIn(await api.login(_emailText, _pass.text));
        case _Step.signUp:
          await api.register(_username.text.trim(), _emailText, _pass.text);
          _startResendWait();
          _go(_Step.verify);
        case _Step.verify:
          _signedIn(await api.verifyEmail(_emailText, code));
        case _Step.forgot:
          await api.forgotPassword(_emailText);
          _startResendWait();
          _pass.clear();
          _go(_Step.reset);
        case _Step.reset:
          _signedIn(await api.resetPassword(_emailText, code, _pass.text));
      }
    });
  }

  Future<void> _resend() => _run(() async {
    await widget.api.resendCode(
      _emailText,
      _step == _Step.reset ? 'reset' : 'verify',
    );
    _startResendWait();
    setState(() => _info = 'New code sent. Check your inbox (and spam).');
  });

  // ------------------------------------------------------------------ build

  /// The design's field: card, 1 px line, accent when focused.
  InputDecoration _field({Widget? suffix, String? hint}) {
    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide(color: c),
    );
    return InputDecoration(
      filled: true,
      fillColor: TC.card,
      isDense: true,
      hintText: hint,
      hintStyle: inter(size: 16, color: TC.muted),
      counterText: '',
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      suffixIcon: suffix,
      border: border(TC.line),
      enabledBorder: border(TC.line),
      focusedBorder: border(TC.berry),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 6, top: 14),
    child: ExcludeSemantics(
      child: Text(text, style: inter(size: 13, weight: FontWeight.w500)),
    ),
  );

  Widget _usernameField() => Semantics(
    label: 'Username',
    child: TextField(
      contextMenuBuilder: textMenu,
      controller: _username,
      autofillHints: const [AutofillHints.newUsername],
      textInputAction: TextInputAction.next,
      maxLength: 20,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]')),
      ],
      style: inter(size: 16),
      cursorColor: TC.berry,
      decoration: _field(hint: 'e.g. shah_dev').copyWith(counterText: ''),
    ),
  );

  Widget _emailField() => Semantics(
    label: _step == _Step.signIn ? 'Username or email' : 'Email',
    child: TextField(
      contextMenuBuilder: textMenu,
      controller: _email,
      keyboardType: _step == _Step.signIn
          ? TextInputType.text
          : TextInputType.emailAddress,
      autofillHints: const [AutofillHints.email, AutofillHints.username],
      textInputAction: _step == _Step.forgot
          ? TextInputAction.go
          : TextInputAction.next,
      onSubmitted: (_) =>
          _step == _Step.forgot ? _submit() : _passFocus.requestFocus(),
      style: inter(size: 16),
      cursorColor: TC.berry,
      decoration: _field(),
    ),
  );

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    bool newPassword = false,
    FocusNode? focus,
    bool last = true,
  }) => Semantics(
    label: label,
    child: TextField(
      contextMenuBuilder: textMenu,
      // A fresh field each time the eye is toggled. On the web, switching
      // an existing field between hidden and shown left its browser input
      // detached: it looked focused but ignored typing (after an error,
      // the password couldn't be fixed). Same controller, so text is kept.
      key: ValueKey('$label-$_show'),
      controller: controller,
      focusNode: focus,
      obscureText: !_show,
      autofillHints: [
        newPassword ? AutofillHints.newPassword : AutofillHints.password,
      ],
      textInputAction: last ? TextInputAction.go : TextInputAction.next,
      onSubmitted: last ? (_) => _submit() : null,
      style: inter(size: 16),
      cursorColor: TC.berry,
      decoration: _field(
        suffix: Padding(
          padding: const EdgeInsets.only(right: 4),
          child: IconButton(
            tooltip: _show ? 'Hide password' : 'Show password',
            onPressed: () {
              // Let go of the old field cleanly before it's replaced.
              FocusManager.instance.primaryFocus?.unfocus();
              setState(() => _show = !_show);
            },
            icon: Icon(
              _show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              size: 19,
              color: TC.muted,
            ),
          ),
        ),
      ),
    ),
  );

  Widget _codeField() => Semantics(
    label: 'Code from the email',
    child: TextField(
      contextMenuBuilder: textMenu,
      controller: _code,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 6,
      textAlign: TextAlign.center,
      textInputAction: _step == _Step.verify
          ? TextInputAction.go
          : TextInputAction.next,
      onSubmitted: (_) => _step == _Step.verify ? _submit() : null,
      // Confirming: the 6th digit sends it.
      onChanged: (v) {
        if (_step == _Step.verify && v.length == 6) _submit();
      },
      style: grotesk(size: 26, spacing: 8),
      cursorColor: TC.berry,
      decoration: _field(hint: '••••••'),
    ),
  );

  Widget _textLink(String text, VoidCallback? onTap, {String? label}) =>
      Pressable(
        onTap: onTap,
        label: label ?? text,
        radius: 12,
        lift: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          child: ExcludeSemantics(
            child: Text(
              text,
              style: inter(
                size: 14,
                weight: FontWeight.w800,
                color: onTap == null ? TC.muted : TC.berryD,
              ),
            ),
          ),
        ),
      );

  Widget _linkRow(
    String lead,
    String link,
    VoidCallback onTap, {
    String? label,
  }) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(lead, style: inter(size: 14, color: TC.muted)),
      const SizedBox(width: 4),
      _textLink(link, onTap, label: label),
    ],
  );

  /// "Didn't get it? Send again" (counts down a minute after each code).
  Widget _resendRow() => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text("Didn't get it?", style: inter(size: 14, color: TC.muted)),
      const SizedBox(width: 4),
      _textLink(
        _resendIn > 0 ? 'Send again in ${_resendIn}s' : 'Send again',
        _resendIn > 0 || _busy ? null : _resend,
        label: 'Send the code again',
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final (title, subtitle, button) = switch (_step) {
      _Step.signIn => ('Welcome back', 'Sign in to Thinklet', 'Sign in'),
      _Step.signUp => (
        'Create your account',
        "We'll email you a code to confirm it.",
        'Create account',
      ),
      _Step.verify => (
        'Check your email',
        'Enter the 6-digit code we sent to $_emailText.',
        'Confirm email',
      ),
      _Step.forgot => (
        'Forgot your password?',
        "Enter your email and we'll send you a code to reset it.",
        'Send code',
      ),
      _Step.reset => (
        'Choose a new password',
        'Enter the code we sent to $_emailText and your new password.',
        'Save and sign in',
      ),
    };

    final fields = <Widget>[
      if (_step == _Step.signIn ||
          _step == _Step.signUp ||
          _step == _Step.forgot) ...[
        if (_step == _Step.signUp) ...[
          _label('Username (3-20 letters, numbers, _ or .)'),
          _usernameField(),
        ],
        _label(_step == _Step.signIn ? 'Username or email' : 'Email'),
        _emailField(),
      ],
      if (_step == _Step.signIn) ...[
        _label('Password'),
        _passwordField(controller: _pass, label: 'Password', focus: _passFocus),
        Align(
          alignment: Alignment.centerRight,
          child: _textLink('Forgot password?', () {
            _pass.clear();
            _go(_Step.forgot);
          }),
        ),
      ],
      if (_step == _Step.signUp) ...[
        _label('Password (at least 8 characters)'),
        _passwordField(
          controller: _pass,
          label: 'Password',
          newPassword: true,
          focus: _passFocus,
          last: false,
        ),
        _label('Confirm password'),
        _passwordField(
          controller: _pass2,
          label: 'Confirm password',
          newPassword: true,
        ),
      ],
      if (_step == _Step.verify || _step == _Step.reset) ...[
        _label('Code'),
        _codeField(),
      ],
      if (_step == _Step.reset) ...[
        _label('New password (at least 8 characters)'),
        _passwordField(
          controller: _pass,
          label: 'New password',
          newPassword: true,
          last: false,
        ),
        _label('Confirm new password'),
        _passwordField(
          controller: _pass2,
          label: 'Confirm new password',
          newPassword: true,
        ),
      ],
    ];

    final form = SafeArea(
      child: Stack(
        children: [
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 72, 28, 60),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Rise(
                  key: ValueKey(_step),
                  child: AutofillGroup(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child:
                              _step == _Step.signIn &&
                                  MediaQuery.sizeOf(context).height >= 700
                              ? Globe(
                                  size:
                                      (MediaQuery.sizeOf(context).height * 0.29)
                                          .clamp(170.0, 270.0),
                                )
                              : const ThinkletLogo(size: 72),
                        ),
                        const SizedBox(height: 14),
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            style: grotesk(size: 28, spacing: -0.5),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: inter(size: 15, height: 1.4, color: TC.muted),
                        ),
                        const SizedBox(height: 14),
                        ...fields,
                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          child: _error == null && _info == null
                              ? const SizedBox(width: double.infinity)
                              : Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      _error ?? _info!,
                                      style: inter(
                                        size: 14,
                                        height: 1.4,
                                        color: _error != null
                                            ? TC.roseD
                                            : TC.mintD,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 20),
                        PillButton(label: button, busy: _busy, onTap: _submit),
                        const SizedBox(height: 8),
                        if (_step == _Step.verify || _step == _Step.reset)
                          _resendRow(),
                        if (_step == _Step.signIn)
                          _linkRow('New to Thinklet?', 'Create an account', () {
                            _pass.clear();
                            _go(_Step.signUp);
                          }),
                        if (_step == _Step.signUp)
                          _linkRow(
                            'Already have an account?',
                            'Sign in',
                            () => _go(_Step.signIn),
                            label: 'Go to sign in',
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Positioned(top: 20, right: 20, child: ThemeToggle()),
          if (_step != _Step.signIn)
            Positioned(
              top: 20,
              left: 20,
              child: Tooltip(
                message: 'Back to sign in',
                child: RoundIconButton(
                  icon: Icons.chevron_left_rounded,
                  label: 'Back to sign in',
                  onTap: () => _go(_Step.signIn),
                ),
              ),
            ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: TC.shell,
      body: MediaQuery.sizeOf(context).width < 980
          ? form
          : Row(
              children: [
                Expanded(child: form),
                const Expanded(child: _Welcome()),
              ],
            ),
    );
  }
}

/// Beside the form on wide screens: a small picture of what's inside.
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    final lilac = Pastel.of('lilac');
    Widget card(
      double turn,
      Widget child, {
      double? width,
      Color color = Colors.white,
    }) => Transform.rotate(
      angle: turn,
      child: Container(
        width: width,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(26),
        ),
        child: child,
      ),
    );
    Widget todo(String emoji, String color, String text, bool done) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          EmojiTile(emoji, color: color, size: 36),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              text,
              style: inter(
                size: 15,
                weight: FontWeight.w600,
                color: done ? lilac.muted : Pastel.ink,
              ).copyWith(decoration: done ? TextDecoration.lineThrough : null),
            ),
          ),
          Icon(
            done ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 24,
            color: done ? Pastel.ink : Pastel.ink.withValues(alpha: .25),
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: Container(
        margin: const EdgeInsets.fromLTRB(0, 16, 16, 16),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: lilac.soft,
          borderRadius: BorderRadius.circular(32),
        ),
        child: CustomPaint(
          painter: DecoPainter(Deco.rings, lilac.vivid.withValues(alpha: .22)),
          child: Center(
            child: FittedBox(
              child: SizedBox(
                width: 620,
                height: 680,
                child: Stack(
                  children: [
                    Positioned(
                      left: 54,
                      top: 44,
                      child: Text(
                        'Your day, your habits,\nyour words.',
                        style: grotesk(
                          size: 38,
                          height: 1.16,
                          color: Pastel.ink,
                        ),
                      ),
                    ),
                    const Positioned(
                      left: 190,
                      top: 250,
                      child: Mascot(size: 250, mood: Mood.party),
                    ),
                    Positioned(
                      left: 46,
                      top: 176,
                      child: card(
                        -.045,
                        width: 288,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Today',
                              style: grotesk(size: 17, color: Pastel.ink),
                            ),
                            todo('🌱', 'mint', 'Water the plants', true),
                            todo('📚', 'butter', 'Read ten pages', false),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      right: 44,
                      top: 300,
                      child: card(
                        .06,
                        width: 148,
                        color: Pastel.of('pink').soft,
                        Column(
                          children: [
                            ProgressRing(
                              share: .78,
                              color: Pastel.of('pink').deep,
                              size: 92,
                              stroke: 9,
                              track: Pastel.of(
                                'pink',
                              ).deep.withValues(alpha: .16),
                              child: Text(
                                '78%',
                                style: grotesk(size: 22, color: Pastel.ink),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Well done',
                              style: inter(
                                size: 14,
                                weight: FontWeight.w600,
                                color: Pastel.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: 84,
                      bottom: 62,
                      child: Transform.rotate(
                        angle: -.05,
                        child: const SizedBox(
                          width: 150,
                          child: StatTile(
                            value: '12 days',
                            label: 'Streak',
                            emoji: '🔥',
                            color: 'butter',
                            deco: Deco.burst,
                            share: .8,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 62,
                      bottom: 78,
                      child: card(
                        .03,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '1 fix',
                              style: inter(
                                size: 12.5,
                                weight: FontWeight.w600,
                                color: lilac.muted,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text.rich(
                              TextSpan(
                                children: [
                                  const TextSpan(text: 'She '),
                                  TextSpan(
                                    text: 'goes',
                                    style: TextStyle(
                                      backgroundColor: Palette.light.mint,
                                    ),
                                  ),
                                  const TextSpan(text: ' to school.'),
                                ],
                              ),
                              style: inter(size: 16, color: Pastel.ink),
                            ),
                          ],
                        ),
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
