import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'theme.dart';

/// Backend address, e.g. "/api" (hosted web) or "https://…vercel.app/api".
/// Empty: no backend (tests / old direct-key builds), no login.
const _apiBase = String.fromEnvironment('API_BASE');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Phone browsers: Flutter draws its own selection handles, but by default
  // leaves the Copy/Paste menu to the browser. The two fight over the same
  // selection and a long-press hangs, so let Flutter show its own toolbar.
  final phone =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;
  if (kIsWeb && phone) await BrowserContextMenu.disableContextMenu();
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
        fontFamily: 'Geist',
        fontFamilyFallback: const ['Nunito', 'NotoSansDevanagari'],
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
          backgroundColor: TC.ink,
          contentTextStyle: inter(size: 14, color: TC.bg),
          actionTextColor: TC.berryT,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: TC.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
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
      ),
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
  AppTab _tab = AppTab.write; // reopened where the user left off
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
          orElse: () => AppTab.home, // nothing saved yet: start on Home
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
      // A fresh sign-in starts on Home, unless text typed before the
      // sign-in expired is waiting on Write.
      _tab = _draft.trim().isEmpty ? AppTab.home : AppTab.write;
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
