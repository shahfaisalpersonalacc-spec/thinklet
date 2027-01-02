import 'package:flutter/material.dart';

import 'api.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'phone_text.dart';
import 'planner/ui.dart' show NightCard;
import 'shell.dart';
import 'theme.dart';

/// Backend address, e.g. "/api" (hosted web) or "https://…vercel.app/api".
/// Empty: no backend (tests / old direct-key builds), no login.
const _apiBase = String.fromEnvironment('API_BASE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await setUpPhoneText(); // select, copy and paste in phone browsers
  await AppTheme.load(); // open in the light/dark theme picked last time
  runApp(const ThinkletApp());
}

class ThinkletApp extends StatefulWidget {
  const ThinkletApp({super.key, this.api});

  /// Injected in tests; otherwise built from API_BASE.
  final ApiClient? api;

  @override
  State<ThinkletApp> createState() => _ThinkletAppState();
}

class _ThinkletAppState extends State<ThinkletApp> {
  late final _api =
      widget.api ?? (_apiBase.isEmpty ? null : ApiClient(base: _apiBase));

  @override
  void initState() {
    super.initState();
    AppTheme.dark.addListener(_themeChanged);
  }

  @override
  void dispose() {
    AppTheme.dark.removeListener(_themeChanged);
    super.dispose();
  }

  /// Colours are read when widgets build, so repaint every screen.
  void _themeChanged() {
    setState(() {});
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.dark.value;
    final brightness = dark ? Brightness.dark : Brightness.light;
    return MaterialApp(
      title: 'Thinklet',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: brightness,
        scaffoldBackgroundColor: TC.bg,
        fontFamily: 'Inter',
        fontFamilyFallback: fontFallback,
        colorScheme: ColorScheme.fromSeed(
          seedColor: TC.berry,
          brightness: brightness,
          primary: TC.berry,
          surface: TC.card,
        ),
        textSelectionTheme: TextSelectionThemeData(
          cursorColor: TC.berry,
          selectionColor: TC.berry.withValues(alpha: 0.3),
          selectionHandleColor: TC.berry,
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: NightCard.color,
          contentTextStyle: inter(size: 14, height: 1.4, color: NightCard.text),
          actionTextColor: Pastel.of('lilac').vivid,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: TC.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? TC.ink : null,
          ),
          checkColor: WidgetStatePropertyAll(TC.bg),
          side: BorderSide(color: TC.ink),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? TC.onBerry : TC.muted,
          ),
          trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? TC.fill : TC.track,
          ),
          trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      // Larger text in the phone's settings: up to where the cards still fit.
      builder: (_, child) =>
          MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child!),
      home: _AuthGate(api: _api),
    );
  }
}

/// Shows the login screen until signed in, then the app. With no backend
/// configured, goes straight to the app.
class _AuthGate extends StatefulWidget {
  const _AuthGate({required this.api});
  final ApiClient? api;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _checking = true;
  bool _signedIn = false;
  String _draft = ''; // typed text kept across a sign-in expiry
  AppTab _tab = AppTab.today; // reopened where the user left off
  bool _justSignedIn = false; // from the login screen (not a reopen)

  @override
  void initState() {
    super.initState();
    final api = widget.api;
    if (api == null) {
      _checking = false;
      return;
    }
    // Sign-in and last tab load together, so the app opens on the right
    // tab with no flash of the other one.
    Future.wait([
      api.token != null ? Future.value(api.token) : Session.load(),
      Session.loadTab(),
    ]).then((r) {
      if (!mounted) return;
      setState(() {
        api.token = r[0];
        _signedIn = r[0] != null;
        _tab = AppTab.values.firstWhere(
          (t) => t.name == r[1],
          orElse: () => AppTab.today, // nothing saved yet
        );
        _checking = false;
      });
    });
  }

  void _onSignedIn(String token, DateTime expiresAt) {
    Session.save(token, expiresAt);
    setState(() {
      _signedIn = true;
      _justSignedIn = true;
      // A fresh sign-in starts on Today, unless text typed before the
      // sign-in expired is waiting on Write.
      _tab = _draft.trim().isEmpty ? AppTab.today : AppTab.write;
    });
  }

  void _signOut(String draft) {
    Session.clear();
    widget.api?.token = null;
    setState(() {
      _draft = draft;
      _signedIn = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    if (api == null) return const HomePage();
    if (_checking) return Scaffold(backgroundColor: TC.bg);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _signedIn
          ? HomePage(
              key: const ValueKey('home'),
              api: api,
              initialText: _draft,
              initialTab: _tab,
              onTabChanged: (t) {
                _tab = t;
                Session.saveTab(t.name);
              },
              onSignOut: _signOut,
              justSignedIn: _justSignedIn,
            )
          : LoginPage(
              key: const ValueKey('login'),
              api: api,
              onSignedIn: _onSignedIn,
            ),
    );
  }
}
