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
  final Map<String, Color> notes; // note colour name -> background

  static const light = Palette(
    bg: Color(0xFFFAF8FF),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFE9E5F5),
    track: Color(0xFFF1EEFA),
    ink: Color(0xFF2A2840),
    muted: Color(0xFF6B6885),
    berry: Color(0xFF6F5CE6),
    berryD: Color(0xFF5A47D6),
    berryT: Color(0xFFEFEBFF),
    mint: Color(0xFFDFF5EA),
    mintD: Color(0xFF17694A),
    peach: Color(0xFFFFE8DD),
    peachD: Color(0xFFA8481F),
    butter: Color(0xFFFFF1C2),
    butterD: Color(0xFF7A5A00),
    rose: Color(0xFFFFE3EA),
    roseD: Color(0xFFB82E55),
    onBerry: Color(0xFFFFFFFF),
    veil: Color(0x122A2840), // ink 7%
    veil2: Color(0x472A2840), // ink 28%
    backdrop: Color(0x522A2840), // ink 32%
    notes: {
      'lime': Color(0xFFDDF3B0),
      'purple': Color(0xFFE3DBFF),
      'blue': Color(0xFFD6E8FF),
      'orange': Color(0xFFFFF1C2),
      'pink': Color(0xFFFFDCEB),
      'teal': Color(0xFFCFF3EC),
      'mint': Color(0xFFDFF5EA),
      'red': Color(0xFFFFDADB),
      'indigo': Color(0xFFDCE0FF),
      'gray': Color(0xFFECEAF2),
      'brown': Color(0xFFF1E2D3),
    },
  );

  static const dark = Palette(
    bg: Color(0xFF17151F),
    card: Color(0xFF211E2C),
    line: Color(0xFF34304A),
    track: Color(0xFF100F17),
    ink: Color(0xFFF4F1FF),
    muted: Color(0xFFA8A3C2),
    berry: Color(0xFF9C8CFF),
    berryD: Color(0xFFCBC2FF),
    berryT: Color(0xFF2E2850),
    mint: Color(0xFF1C3A2E),
    mintD: Color(0xFF8FE0B8),
    peach: Color(0xFF43271C),
    peachD: Color(0xFFFFB59E),
    butter: Color(0xFF3D3312),
    butterD: Color(0xFFF2CF5B),
    rose: Color(0xFF45202C),
    roseD: Color(0xFFFF9DB5),
    onBerry: Color(0xFF17151F),
    veil: Color(0x17FFFFFF), // white 9%
    veil2: Color(0x52FFFFFF), // white 32%
    backdrop: Color(0x99000000),
    notes: {
      'lime': Color(0xFF2C3A16),
      'purple': Color(0xFF2E2850),
      'blue': Color(0xFF1B2F4A),
      'orange': Color(0xFF3D3312),
      'pink': Color(0xFF44213A),
      'teal': Color(0xFF153B37),
      'mint': Color(0xFF1C3A2E),
      'red': Color(0xFF4A1D22),
      'indigo': Color(0xFF262B5E),
      'gray': Color(0xFF2E2C38),
      'brown': Color(0xFF3D2C1F),
    },
  );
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

const _family = 'Nunito';
const _fallback = ['NotoSansDevanagari'];

/// The design sets body text at 600, labels at 700 and buttons/titles at
/// 800; the screens ask for 400/500/600, which map onto those.
FontWeight _weight(FontWeight w) => w.value <= 400
    ? FontWeight.w600
    : w.value == 500
    ? FontWeight.w700
    : FontWeight.w800;

/// Body text (Nunito).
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

/// Headings (Nunito ExtraBold, slightly tight).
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
  fontWeight: FontWeight.w800,
  color: color ?? TC.text,
  height: height,
  letterSpacing: spacing ?? -size * 0.015,
);

/// Small uppercase section label ("YOUR LINE", "CORRECTED"...).
TextStyle capsLabel([Color? color]) => TextStyle(
  fontFamily: _family,
  fontFamilyFallback: _fallback,
  fontSize: 11,
  fontWeight: FontWeight.w800,
  letterSpacing: 0.8,
  color: color ?? TC.muted,
);

const easeOutBack = Cubic(.2, .9, .25, 1.1);
const easeOutSoft = Cubic(.2, .9, .25, 1);
const easeRise = Cubic(.2, .8, .2, 1);
