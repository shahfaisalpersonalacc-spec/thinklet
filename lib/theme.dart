import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One set of Thinklet colours (the design's light or dark theme).
class Palette {
  const Palette({
    required this.bg,
    required this.shell,
    required this.card,
    required this.line,
    required this.track,
    required this.ink,
    required this.muted,
    required this.berry,
    required this.berryD,
    required this.berryT,
    required this.mint,
    required this.mintD,
    required this.peach,
    required this.peachD,
    required this.butter,
    required this.butterD,
    required this.rose,
    required this.roseD,
    required this.onBerry,
    required this.veil,
    required this.veil2,
    required this.backdrop,
    required this.notes,
    required this.noteFills,
    required this.ok,
    required this.okT,
    required this.edge,
    required this.shadow,
    required this.fill,
  });

  final Color bg, card, line, track, ink, muted;
  final Color shell; // around the page: the sidebar, or the rail
  final Color berry, berryD, berryT; // accent, its strong text, its tint
  final Color mint, mintD; // corrections
  final Color peach, peachD; // translations
  final Color butter, butterD; // tone / "better way"
  final Color rose, roseD; // delete
  final Color onBerry; // text on berry buttons
  final Color ok, okT; // saved, fixed, ticked
  final Color edge, shadow; // the cards' rim, and what floats over the page
  final Color fill; // main buttons
  final Color veil, veil2; // soft fills on coloured notes
  final Color backdrop; // behind sheets and dialogs
  final Map<String, Color> notes; // note colour name -> swatch dot
  final Map<String, Color> noteFills; // note colour name -> card background

  static const light = Palette(
    bg: Color(0xFFF3F2F9),
    shell: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    line: Color(0x1417172E),
    track: Color(0x0F17172E),
    ink: Color(0xFF17171F),
    muted: Color(0xFF5F6078),
    berry: Color(0xFF6D4AFF), // the one accent: links, marks, active states
    berryD: Color(0xFF4B2BD6),
    berryT: Color(0x1F6D4AFF),
    mint: Color(0x6BFFD60A), // highlighter mark on corrected words
    mintD: Color(0xFF17171F),
    peach: Color(0x1CF43F5E), // translations
    peachD: Color(0xFFB4234A),
    butter: Color(0x1F6D4AFF), // tone
    butterD: Color(0xFF4B2BD6),
    rose: Color(0x1CF43F5E),
    roseD: Color(0xFFC81E3A),
    onBerry: Color(0xFFFFFFFF),
    ok: Color(0xFF0E7A52),
    okT: Color(0x2922C58B),
    edge: Color(0x1217172E),
    shadow: Color(0x2E17172E),
    fill: Color(0xFF17171F),
    veil: Color(0x1217172E),
    veil2: Color(0x4717172E),
    backdrop: Color(0x66101118),
    notes: _noteDots,
    noteFills: {
      'lime': Color(0xFFDDF3B0),
      'mint': Color(0xFFDFF5EA),
      'teal': Color(0xFFCFF3EC),
      'blue': Color(0xFFD6E8FF),
      'indigo': Color(0xFFDCE0FF),
      'purple': Color(0xFFE3DBFF),
      'pink': Color(0xFFFFDCEB),
      'red': Color(0xFFFFDADB),
      'orange': Color(0xFFFFF1C2),
      'brown': Color(0xFFF1E2D3),
      'gray': Color(0xFFE6E8EC),
    },
  );

  static const dark = Palette(
    bg: Color(0xFF14151C),
    shell: Color(0xFF0C0D12),
    card: Color(0xFF1F2029),
    line: Color(0x1AFFFFFF),
    track: Color(0x12FFFFFF),
    ink: Color(0xFFF4F4FB),
    muted: Color(0xFFA5A7BE),
    berry: Color(0xFFB5A3FF),
    berryD: Color(0xFFD6CCFF),
    berryT: Color(0x2EB5A3FF),
    mint: Color(0x3DFFD60A),
    mintD: Color(0xFFFFE680),
    peach: Color(0x29FB7185),
    peachD: Color(0xFFFDA4AF),
    butter: Color(0x2EB5A3FF),
    butterD: Color(0xFFD6CCFF),
    rose: Color(0x29FB7185),
    roseD: Color(0xFFFF8A8A),
    onBerry: Color(0xFF17171F),
    ok: Color(0xFF6EE7B7),
    okT: Color(0x292ED69A),
    edge: Color(0x14FFFFFF),
    shadow: Color(0x99000000),
    fill: Color(0xFFCFC4FF),
    veil: Color(0x17FFFFFF),
    veil2: Color(0x52FFFFFF),
    backdrop: Color(0xA6050509),
    notes: _noteDots,
    noteFills: {
      'lime': Color(0xFF2C3A16),
      'mint': Color(0xFF1C3A2E),
      'teal': Color(0xFF153B37),
      'blue': Color(0xFF1B2F4A),
      'indigo': Color(0xFF262B5E),
      'purple': Color(0xFF2E2850),
      'pink': Color(0xFF44213A),
      'red': Color(0xFF4A1D22),
      'orange': Color(0xFF3D3312),
      'brown': Color(0xFF3D2C1F),
      'gray': Color(0xFF292D35),
    },
  );

  /// Note label colours: a small dot beside the title and the picker
  /// swatch (the same in both themes).
  static const _noteDots = <String, Color>{
    'lime': Color(0xFF9BD33C),
    'mint': Color(0xFF3DBE8B),
    'teal': Color(0xFF33CDB8),
    'blue': Color(0xFF5B9BFF),
    'indigo': Color(0xFF6272F0),
    'purple': Color(0xFF9B8CFF),
    'pink': Color(0xFFFF7EB0),
    'red': Color(0xFFE5605A),
    'orange': Color(0xFFFFB13C),
    'brown': Color(0xFFA8794F),
    'gray': Color(0xFF8A919C),
  };
}

/// One of the planner's colours, for habits, events, goals and tiles.
class Pastel {
  const Pastel(this.soft, this.vivid, this.strong, this.deep);

  final Color soft; // tiles and cards
  final Color vivid; // bars and blocks
  final Color strong; // small marks on a card
  final Color deep; // small marks on [soft]

  /// Text on [soft] and [vivid], in both themes.
  static const ink = Color(0xFF17171F);

  /// Quieter text on [soft].
  Color get muted => Color.lerp(soft, ink, .68)!;

  /// The colours a user can pick, by the name that's saved.
  static const names = [
    'lilac', 'mint', 'butter', 'pink', 'sky', 'peach', 'lime', //
  ];

  static Pastel of(String name) {
    final all = AppTheme.dark.value ? _dark : _light;
    return all[name] ?? all['lilac']!;
  }

  static const _light = {
    'lilac': Pastel(
      Color(0xFFE6DCFF),
      Color(0xFFA78BFF),
      Color(0xFF7350F5),
      Color(0xFF5B3DE0),
    ),
    'mint': Pastel(
      Color(0xFFD5F5DF),
      Color(0xFF7FDDA5),
      Color(0xFF16995B),
      Color(0xFF0E7A47),
    ),
    'butter': Pastel(
      Color(0xFFFFEFC2),
      Color(0xFFFFC94D),
      Color(0xFFB07A00),
      Color(0xFF8A5F00),
    ),
    'pink': Pastel(
      Color(0xFFFFD9E8),
      Color(0xFFFF8ABB),
      Color(0xFFDB2F7F),
      Color(0xFFB81E65),
    ),
    'sky': Pastel(
      Color(0xFFD6EDFF),
      Color(0xFF7CC0FF),
      Color(0xFF1877DB),
      Color(0xFF0F5DB0),
    ),
    'peach': Pastel(
      Color(0xFFFFDCC7),
      Color(0xFFFFA36E),
      Color(0xFFD9540F),
      Color(0xFFB84308),
    ),
    'lime': Pastel(
      Color(0xFFE9F7B5),
      Color(0xFFC7E65A),
      Color(0xFF6A8F00),
      Color(0xFF527000),
    ),
  };

  static const _dark = {
    'lilac': Pastel(
      Color(0xFFC4B2FF),
      Color(0xFFA78BFF),
      Color(0xFFA996FF),
      Color(0xFF5B3DE0),
    ),
    'mint': Pastel(
      Color(0xFFA9E5BE),
      Color(0xFF7FDDA5),
      Color(0xFF5ED492),
      Color(0xFF0E7A47),
    ),
    'butter': Pastel(
      Color(0xFFFFD97F),
      Color(0xFFFFC94D),
      Color(0xFFFFC94D),
      Color(0xFF8A5F00),
    ),
    'pink': Pastel(
      Color(0xFFFFAFD0),
      Color(0xFFFF8ABB),
      Color(0xFFFF7DB4),
      Color(0xFFB81E65),
    ),
    'sky': Pastel(
      Color(0xFFA5D5FA),
      Color(0xFF7CC0FF),
      Color(0xFF6DB6FF),
      Color(0xFF0F5DB0),
    ),
    'peach': Pastel(
      Color(0xFFFFBE98),
      Color(0xFFFFA36E),
      Color(0xFFFF9A62),
      Color(0xFFB84308),
    ),
    'lime': Pastel(
      Color(0xFFD3EC7B),
      Color(0xFFC7E65A),
      Color(0xFFBFE04A),
      Color(0xFF527000),
    ),
  };
}

/// Light / dark switch for the whole app, remembered on this device. Dark
/// is the default until the user picks light.
class AppTheme {
  static final dark = ValueNotifier<bool>(true);
  static Palette get p => dark.value ? Palette.dark : Palette.light;

  static const _key = 'thinklet.theme';

  static Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      dark.value = p.getString(_key) != 'light';
    } catch (_) {
      // No storage (e.g. a private window): stay dark.
    }
  }

  static Future<void> toggle() async {
    dark.value = !dark.value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, dark.value ? 'dark' : 'light');
    } catch (_) {}
  }
}

/// Thinklet colours for the current theme. The older names (surface,
/// accent, purple…) map onto the design's tokens so every screen follows.
class TC {
  static Palette get _p => AppTheme.p;

  // The design's tokens.
  static Color get shell => _p.shell;
  static Color get card => _p.card;
  static Color get line => _p.line;
  static Color get track => _p.track;
  static Color get ink => _p.ink;
  static Color get berry => _p.berry;
  static Color get berryD => _p.berryD;
  static Color get berryT => _p.berryT;
  static Color get mint => _p.mint;
  static Color get mintD => _p.mintD;
  static Color get peach => _p.peach;
  static Color get peachD => _p.peachD;
  static Color get butter => _p.butter;
  static Color get butterD => _p.butterD;
  static Color get rose => _p.rose;
  static Color get roseD => _p.roseD;
  static Color get onBerry => _p.onBerry;
  static Color get ok => _p.ok;
  static Color get okT => _p.okT;
  static Color get edge => _p.edge;
  static Color get fill => _p.fill;

  /// The soft drop under things that float over the page.
  static List<BoxShadow> get shadow => [
    BoxShadow(
      color: _p.shadow,
      blurRadius: 26,
      offset: const Offset(0, 14),
      spreadRadius: -18,
    ),
  ];
  static Color get veil => _p.veil;
  static Color get veil2 => _p.veil2;

  // Names the screens use.
  static Color get bg => _p.bg;
  static Color get surface => _p.card;
  static Color get border => _p.line;
  static Color get borderStrong => _p.line;
  static Color get dashed => _p.veil2;
  static Color get text => _p.ink;
  static Color get textSoft => _p.ink;
  static Color get muted => _p.muted;
  static Color get placeholder => _p.muted;
  static Color get dot => _p.line;
  static Color get accent => _p.berry;
  static Color get accentTint => _p.berryT;
  static Color get accentFaint => _p.berryT;
  static Color get purple => _p.butterD;
  static Color get purpleSoft => _p.butterD;
  static Color get purpleBorder => _p.butter;
  static Color get purpleTint => _p.butter;
  static Color get danger => _p.roseD;
  static Color get dangerSoft => _p.roseD;
  static Color get dangerTint => _p.rose;
  static Color get backdrop => _p.backdrop;
}

/// Manrope for headings and buttons, Inter for reading, DM Mono for code.
const _family = 'Inter';
const _head = 'Manrope';
const fontFallback = [
  'Inter',
  'NotoSansDevanagari',
  if (kIsWeb) 'Emoji', // elsewhere the system's own
];

/// Body text is 400 or 500; anything heavier is a label or a title, drawn
/// in Manrope.
TextStyle inter({
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double? height,
  double? spacing,
}) => TextStyle(
  fontFamily: weight.value >= 600 ? _head : _family,
  fontFamilyFallback: fontFallback,
  fontSize: size,
  fontWeight: weight.value >= 800 ? FontWeight.w800 : weight,
  color: color ?? TC.text,
  height: height,
  letterSpacing: spacing ?? 0, // not the wider one of Material's theme
);

/// Headings (bold and tight).
TextStyle grotesk({
  double size = 20,
  FontWeight weight = FontWeight.w800,
  Color? color,
  double? height,
  double? spacing,
}) => TextStyle(
  fontFamily: _head,
  fontFamilyFallback: fontFallback,
  fontSize: size,
  fontWeight: FontWeight.w800,
  color: color ?? TC.text,
  height: height,
  letterSpacing: spacing ?? -size * 0.02,
);

/// Small section label ("Your line", "Corrected"...).
TextStyle capsLabel([Color? color]) => TextStyle(
  fontFamily: _head,
  fontFamilyFallback: fontFallback,
  fontSize: 12,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
  color: color ?? TC.muted,
);

const easeOutBack = Cubic(.2, .9, .25, 1.1);
const easeOutSoft = Cubic(.2, .9, .25, 1);
const easeRise = Cubic(.2, .8, .2, 1);
