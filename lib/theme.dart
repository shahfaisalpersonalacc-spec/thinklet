import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One set of Thinklet colours (the design's light or dark theme).
class Palette {
  const Palette({
    required this.bg,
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
  });

  final Color bg, card, line, track, ink, muted;
  final Color berry, berryD, berryT; // accent, its strong text, its tint
  final Color mint, mintD; // corrections
  final Color peach, peachD; // translations
  final Color butter, butterD; // tone / "better way"
  final Color rose, roseD; // delete
  final Color onBerry; // text on berry / ink buttons
  final Color veil, veil2; // soft fills on coloured notes
  final Color backdrop; // behind sheets and dialogs
  final Map<String, Color> notes; // note colour name -> swatch dot
  final Map<String, Color> noteFills; // note colour name -> card background

  static const light = Palette(
    bg: Color(0xFFF5F6F8),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFE2E5EA),
    track: Color(0xFFECEEF2),
    ink: Color(0xFF14161A),
    muted: Color(0xFF5A606B),
    berry: Color(0xFF3B5BFD), // the one accent: main buttons, active states
    berryD: Color(0xFF2A45D9),
    berryT: Color(0xFFE8ECFF),
    mint: Color(0xFFFFE58A), // highlighter mark on corrected words
    mintD: Color(0xFF14161A),
    peach: Color(0xFFE8ECFF), // translations share the accent tint
    peachD: Color(0xFF2A45D9),
    butter: Color(0xFFECEEF2), // tone: a quiet neutral
    butterD: Color(0xFF14161A),
    rose: Color(0xFFFDECEA),
    roseD: Color(0xFFC0281C),
    onBerry: Color(0xFFFFFFFF),
    veil: Color(0x1214161A), // ink 7%
    veil2: Color(0x4714161A), // ink 28%
    backdrop: Color(0x6614161A), // ink 40%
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
    bg: Color(0xFF0F1114),
    card: Color(0xFF171A1F),
    line: Color(0xFF2B3039),
    track: Color(0xFF20242B),
    ink: Color(0xFFF1F3F5),
    muted: Color(0xFFA0A7B2),
    berry: Color(0xFF8196FF),
    berryD: Color(0xFFB4C0FF),
    berryT: Color(0xFF1E2648),
    mint: Color(0xFF4A4528), // dim highlighter
    mintD: Color(0xFFFFE680),
    peach: Color(0xFF1E2648),
    peachD: Color(0xFFB4C0FF),
    butter: Color(0xFF20242B),
    butterD: Color(0xFFF1F3F5),
    rose: Color(0xFF3A1D1A),
    roseD: Color(0xFFFF8A7A),
    onBerry: Color(0xFF0F1114),
    veil: Color(0x17FFFFFF), // white 9%
    veil2: Color(0x52FFFFFF), // white 32%
    backdrop: Color(0x9E000000),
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
    'lime': Color(0xFF8DB92E),
    'mint': Color(0xFF3DBE8B),
    'teal': Color(0xFF2FB8A6),
    'blue': Color(0xFF4C8DF6),
    'indigo': Color(0xFF6272F0),
    'purple': Color(0xFF8E7CF0),
    'pink': Color(0xFFEC6FA7),
    'red': Color(0xFFE5605A),
    'orange': Color(0xFFF29E38),
    'brown': Color(0xFFA8794F),
    'gray': Color(0xFF8A919C),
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

/// Geist when it is bundled (see pubspec.yaml); Nunito until then.
const _family = 'Geist';
const _fallback = ['Nunito', 'NotoSansDevanagari'];

/// The design sets body text at 400, labels at 500 and buttons/titles at
/// 600; anything heavier the screens ask for is drawn at 600.
FontWeight _weight(FontWeight w) => w.value <= 400
    ? FontWeight.w400
    : w.value == 500
    ? FontWeight.w500
    : FontWeight.w600;

/// Body text.
TextStyle inter({
  double size = 14,
  FontWeight weight = FontWeight.w400,
  Color? color,
  double? height,
  double? spacing,
}) => TextStyle(
  fontFamily: _family,
  fontFamilyFallback: _fallback,
  fontSize: size,
  fontWeight: _weight(weight),
  color: color ?? TC.text,
  height: height,
  letterSpacing: spacing,
);

/// Headings (bold and tight).
TextStyle grotesk({
  double size = 20,
  FontWeight weight = FontWeight.w800,
  Color? color,
  double? height,
  double? spacing,
}) => TextStyle(
  fontFamily: _family,
  fontFamilyFallback: _fallback,
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: color ?? TC.text,
  height: height,
  letterSpacing: spacing ?? -size * 0.028,
);

/// Small uppercase section label ("YOUR LINE", "CORRECTED"...).
TextStyle capsLabel([Color? color]) => TextStyle(
  fontFamily: _family,
  fontFamilyFallback: _fallback,
  fontSize: 11,
  fontWeight: FontWeight.w600,
  letterSpacing: 0.6,
  color: color ?? TC.muted,
);

const easeOutBack = Cubic(.2, .9, .25, 1.1);
const easeOutSoft = Cubic(.2, .9, .25, 1);
const easeRise = Cubic(.2, .8, .2, 1);
