import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'api.dart';
import 'claude_service.dart';
import 'diff.dart';
import 'live_sync.dart';
import 'float_views.dart';
import 'float_window.dart';
import 'notes/note_float.dart';
import 'notify.dart';
import 'home_feed.dart';
import 'notes/note.dart' show ago;
import 'notes/notes_page.dart';
import 'phone_text.dart';
import 'planner/ai.dart';
import 'planner/art.dart';
import 'planner/calendar.dart';
import 'planner/focus.dart';
import 'planner/focus_timer.dart';
import 'planner/format.dart';
import 'planner/goals.dart';
import 'planner/habits.dart';
import 'planner/insights.dart';
import 'planner/page.dart' show pageSide;
import 'planner/planner.dart';
import 'planner/reminders.dart';
import 'planner/store.dart';
import 'planner/tasks.dart';
import 'planner/think.dart';
import 'planner/today.dart';
import 'planner/ui.dart' show DotButton, EmptyState, isApple;
import 'search.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// Old direct mode (no backend): key from .env at build time. With a
/// backend (API_BASE) the key stays on the server instead.
const _apiKey = String.fromEnvironment('ANTHROPIC_API_KEY');
const _noKeyMessage =
    'No API key. Add ANTHROPIC_API_KEY to .env and run with '
    '--dart-define-from-file=.env';

enum Mode { correct, translate }

enum Phase { idle, checking, done }

class Lang {
  const Lang(this.name, {this.rtl = false});
  final String name;
  final bool rtl;
}

const languages = [
  Lang('English'),
  Lang('Urdu', rtl: true),
  Lang('Hindi'),
  Lang('Arabic', rtl: true),
  Lang('Spanish'),
  Lang('French'),
  Lang('German'),
  Lang('Chinese'),
  Lang('Japanese'),
  Lang('Turkish'),
];

bool _isRtl(String name) => languages.any((l) => l.name == name && l.rtl);

/// Languages you can speak into the mic, with their BCP-47 speech locale.
const speechLanguages = {
  'English': 'en-US',
  'Urdu': 'ur-PK',
  'Hindi': 'hi-IN',
  'Arabic': 'ar-SA',
  'Spanish': 'es-ES',
  'French': 'fr-FR',
  'German': 'de-DE',
  'Chinese': 'zh-CN',
  'Japanese': 'ja-JP',
  'Turkish': 'tr-TR',
};

class Tone {
  const Tone(this.name, this.guide);
  final String name;
  final String guide;
}

const tones = [
  Tone('Formal', 'polished and formal, suitable for official letters.'),
  Tone(
    'Professional',
    'clear, confident and businesslike, suitable for work emails.',
  ),
  Tone(
    'Friendly',
    'warm and approachable, like writing to a colleague you like.',
  ),
  Tone('Casual', 'relaxed and conversational, like a message to a friend.'),
  Tone('Concise', 'as short as possible while keeping every key fact.'),
];

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.claude,
    this.api,
    this.initialText = '',
    this.initialTab = AppTab.write,
    this.onTabChanged,
    this.onSignOut,
    this.justSignedIn = false,
  });

  /// Injected in tests; otherwise built from [api] (or the .env key).
  final ClaudeService? claude;

  /// The backend. Null: no login, history kept in memory, only Write.
  final ApiClient? api;
  final String initialText;

  /// Tab to open on (the one the user last left), and a callback to
  /// remember changes.
  final AppTab initialTab;
  final ValueChanged<AppTab>? onTabChanged;

  /// Signs out (button, or the backend rejected the sign-in). Gets the
  /// typed text so it survives signing back in.
  final void Function(String draft)? onSignOut;

  /// Opened right after signing in: offer to turn on notifications.
  final bool justSignedIn;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with TickerProviderStateMixin {
  final _input = TextEditingController();
  // Phone: swipe position between the text (0) and the result (1). Shared by
  // the card pager and the indicator under it, so both move with the finger.
  late final AnimationController _swipe;
  bool _swipedOnce = false; // until then, hint that the cards can be swiped
  int _peek = 0; // bumped to make the pager peek at the text once
  late final ClaudeService _claude =
      widget.claude ??
      (widget.api != null
          ? ClaudeService.proxy(
              '${widget.api!.base}/claude',
              client: widget.api!.httpClient,
              token: () => widget.api!.token,
            )
          : ClaudeService(apiKey: _apiKey));
  bool get _noKey =>
      widget.claude == null && widget.api == null && _apiKey.isEmpty;
  String _lastText = '';

  bool _noteOpen = false; // phone: a note fills the Notes tab
  LiveSync? _live;

  /// Something changed on another device or tab (see LiveSync).
  /// Live sync said [event] changed elsewhere. (Public so tests can call it.)
  @visibleForTesting
  void handleLiveEvent(String event) {
    if (!mounted) return;
    if (event == 'history') _loadHistory();
    if (event == 'notifications') _loadAlerts();
    if (event == 'notes') _notesKey.currentState?.liveRefresh();
    if (event == 'planner') _planner?.store.load();
    if (event == 'posts') {
      _homeKey.currentState?.liveRefresh();
      _notifyNewPosts();
    }
  }

  // The planner, its timer and its reminders go on whatever page is open.
  // They need the backend, like everything but Write.
  Planner? _planner;
  Reminders? _reminders;

  void _startPlanner(ApiClient api) {
    final store = PlannerStore(api)
      ..say = _toast
      ..onAuthExpired = _signOut
      ..load();
    final timer = FocusTimer(store);
    timer.onDone = (title, text) {
      Notifier.instance
        ..show(title, text, onClick: () => _setTab(AppTab.focus))
        ..chime();
      _toast(
        '$title. $text',
        action: timer.isBreak ? 'Start the break' : 'Focus again',
        onAction: timer.start,
      );
    };
    final planner = _planner = Planner(
      store: store,
      timer: timer,
      go: _setTab,
      ai: PlanAi(_claude),
    );
    _reminders = Reminders(
      store,
      onOpen: (due) {
        if (mounted) openDue(context, planner, due);
      },
    )..start();
  }

  /// Ctrl + K, or Cmd + K on a Mac or iPad: search, from wherever the cursor
  /// is. (There, Ctrl + K cuts the rest of a line.)
  bool _onKey(KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.keyK ||
        keys.isControlPressed == isApple ||
        keys.isMetaPressed != isApple ||
        keys.isShiftPressed ||
        keys.isAltPressed ||
        _planner == null ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return false;
    }
    _search();
    return true;
  }

  void _search() {
    final planner = _planner;
    final api = widget.api;
    if (planner == null || api == null) return;
    openSearch(
      context,
      planner,
      findNotes: (words) => api.notes(search: words),
      openNote: (n) => _inNotes((notes) => notes.openNote(n)),
      newNote: () => _inNotes((notes) => notes.newNote()),
      signOut: _signOut,
    );
  }

  /// Opens Notes, and does [then] there once it's on screen.
  void _inNotes(void Function(NotesPageState notes) then) {
    _setTab(AppTab.notes);
    if (_notesKey.currentState case final notes?) return then(notes);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_notesKey.currentState case final notes?) then(notes);
    });
  }

  // Everything but Write needs the backend; without one, always Write.
  late AppTab _tab = widget.api == null ? AppTab.write : widget.initialTab;

  // Voice input: speak, see the words appear, then Correct/Translate runs.
  final _speech = SpeechToText();
  bool _speechReady = false;
  bool _listening = false;
  bool _voiceRan = false; // this recording has already been sent
  bool _voiceStarting = false; // ignore taps until the mic is up
  bool _heard = false; // any words in this recording?
  int _voiceSession = 0; // ignores late events from older recordings
  bool _holdingMic = false; // finger/mouse is down on the mic
  bool _tapMode = false; // quick tap: hands-free until silence or next tap
  bool _stopWhenStarted = false; // let go before the mic was up
  Timer? _holdTimer;
  Completer<void>? _engineEnded; // done when the engine has fully stopped
  String _speakIn = 'English';

  void _markEngineEnded() {
    final e = _engineEnded;
    if (e != null && !e.isCompleted) e.complete();
  }

  final _notesKey = GlobalKey<NotesPageState>();
  final _homeKey = GlobalKey<HomeFeedState>();
  // "Save to notes": result fingerprint -> saved (true) or saving (false).
  final _savedNotes = <String, bool>{};

  Mode _mode = Mode.correct;
  String _lang = 'English';
  // Each mode keeps its own status, error and request counter, so switching
  // Correct <-> Translate never discards the other mode's result.
  final _phases = {Mode.correct: Phase.idle, Mode.translate: Phase.idle};
  final _errors = <Mode, String?>{};
  final _reqs = {Mode.correct: 0, Mode.translate: 0};
  Phase get _phase => _phases[_mode]!;
  String? get _error => _errors[_mode];
  int get _req => _reqs[_mode]!;
  // Phone: the finished result takes the text box's place; a floating button
  // switches between the two. Per mode, like the results themselves.
  final _showResult = {Mode.correct: false, Mode.translate: false};
  bool get _hasResult => _phase == Phase.done;
  bool get _onResult => _hasResult && _showResult[_mode]!;

  String _corrected = '';
  String _suggestion = ''; // "a better way to say it", or ''
  List<Seg> _segs = const [];
  int _fixes = 0;
  String _translation = '';
  String _translatedLang = '';
  // Each new translation types itself out once; seen again (after a swipe
  // or a mode switch) it is shown whole.
  int _trSeq = 0;
  int _typedSeq = 0;
  EnglishResult? _english; // set when the target language is English

  bool _toneOpen = false;
  String _tone = 'Professional';
  final _toneCache = <String, String>{};
  final _toneLoading = <String>{};
  final _toneErrors = <String, String>{};

  final _history = <HistoryEntry>[];
  final _removing = <String>{};
  bool _histOpen = false;
  Profile? _profile; // for the profile button (null until loaded)
  int _seq = 0;

  final _copied = <String, bool>{};
  final _copyTimers = <String, Timer>{};

  // Bumped when the app comes back to the foreground. Mobile Safari can drop
  // the GPU canvas while the tab is hidden; the text box keeps its old cached
  // drawing, so its text vanishes until something forces a redraw.
  int _redrawEpoch = 0;

  // The floating Write box: the browser's little window, or the shrunken
  // Windows window. Both follow this page's state.
  FloatPane? _writePane;
  int _writeFloat = 0;
  bool _floatedWindow = false;
  final _changes = ValueNotifier(0);

  late final AppLifecycleListener _lifecycle;
  bool _wasHidden = false;

  @override
  void initState() {
    super.initState();
    _swipe = AnimationController.unbounded(vsync: this);
    _input.text = widget.initialText;
    _lastText = _input.text;
    _input.addListener(_onTextChanged);
    _loadHistory();
    _loadProfile();
    _loadAlerts();
    _watchPosts();
    if (widget.justSignedIn) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _offerNotifications(),
      );
    }
    // Live sync: other devices' changes show up here without Reload.
    final api = widget.api;
    if (api != null) {
      _startPlanner(api);
      _live = LiveSync(api, onEvent: handleLiveEvent)..start();
    }
    HardwareKeyboard.instance.addHandler(_onKey);
    // Only after the page was really hidden (another tab/app): the phone's
    // Copy menu also takes focus briefly, and a rebuild then would drop the
    // selection.
    _lifecycle = AppLifecycleListener(
      onHide: () => _wasHidden = true,
      onShow: () {
        if (!_wasHidden) return;
        _wasHidden = false;
        _redrawText();
        _reminders?.check(); // timers hardly run in a hidden tab
        if (!(_live?.connected ?? false)) _planner?.store.load();
      },
    );
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changes.value++;
    _writePane?.show(_writeContent());
  }

  FloatContent _writeContent() {
    final translate = _mode == Mode.translate;
    final checking = _phase == Phase.checking;
    return FloatContent(
      kind: FloatKind.write,
      title: '',
      body: _input.text,
      checklist: false,
      background: cssColor(TC.card),
      ink: cssColor(TC.ink),
      muted: cssColor(TC.muted),
      action: checking
          ? (translate ? 'Translating…' : 'Checking…')
          : (translate ? 'Translate to $_lang' : 'Correct'),
      result: !_hasResult ? '' : (translate ? _translation : _corrected),
      status: _error ?? '',
    );
  }

  /// Keeps the Write box on top of other apps.
  Future<void> _floatWrite() async {
    final window = FloatWindow.instance;
    if (!window.ownPane) {
      _floatedWindow = true;
      await floatOnTop(
        context,
        title: 'Write',
        builder: (_) => ListenableBuilder(
          listenable: _changes,
          builder: (_, _) => _floatedWrite(),
        ),
      );
      _floatedWindow = false;
      return;
    }
    NoteFloat.close(); // the browser has one floating window
    final id = ++_writeFloat;
    try {
      // Straight from the tap: nothing may be awaited before this.
      final pane = await window.openPane(
        _writeContent(),
        onEdit: (_, body) {
          if (mounted && id == _writeFloat) _input.text = body;
        },
        onClosed: () {
          if (id == _writeFloat) _writePane = null;
        },
        onAction: _run,
      );
      if (!mounted || id != _writeFloat) return pane.close();
      _writePane = pane;
    } catch (_) {
      if (mounted) _toast('Could not open the floating window');
    }
  }

  /// What the shrunken Windows window shows.
  Widget _floatedWrite() {
    final w = _writeContent();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TextField(
            contextMenuBuilder: textMenu,
            controller: _input,
            expands: true,
            maxLines: null,
            textAlignVertical: TextAlignVertical.top,
            style: inter(size: 15, height: 1.55),
            cursorColor: TC.berry,
            decoration: const InputDecoration.collapsed(
              hintText: 'Type or paste your text…',
            ),
          ),
        ),
        const SizedBox(height: 8),
        PillButton(
          label: w.action,
          busy: _phase == Phase.checking,
          onTap: _run,
          height: 40,
        ),
        if (w.status.isNotEmpty || w.result.isNotEmpty) ...[
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: SelectableText(
                contextMenuBuilder: textMenu,
                w.status.isNotEmpty ? w.status : w.result,
                style: inter(size: 15, height: 1.55),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Rebuild the text box from scratch (same controller, so the text and the
  /// cursor position are kept) after the tab/app becomes visible again.
  void _redrawText() {
    if (mounted) setState(() => _redrawEpoch++);
  }

  @override
  void dispose() {
    NoteFloat.close(); // signing out
    floatedPost?.close();
    floatedTimer?.close();
    _writePane?.close();
    _changes.dispose();
    HardwareKeyboard.instance.removeHandler(_onKey);
    _reminders?.dispose();
    _planner?.timer.dispose();
    _planner?.store.dispose();
    _holdTimer?.cancel();
    for (final t in _copyTimers.values) {
      t.cancel();
    }
    _live?.stop();
    _lifecycle.dispose();
    if (_listening || _speech.isListening) _speech.cancel();
    _swipe.dispose();
    _input.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- actions

  void _onTextChanged() {
    if (_input.text == _lastText) return;
    _lastText = _input.text;
    // Results no longer match the text: reset both modes and drop any
    // in-flight answers for the old text.
    setState(_resetResults);
  }

  void _resetResults() {
    for (final m in Mode.values) {
      _phases[m] = Phase.idle;
      _showResult[m] = false;
      _errors[m] = null;
      _reqs[m] = _reqs[m]! + 1;
    }
  }

  void _setMode(Mode m) {
    if (_mode == m) return;
    setState(() {
      _mode = m; // results of both modes are kept
      if (m == Mode.translate) _toneOpen = false;
    });
  }

  void _pickLang(String name) {
    if (name == _lang) return;
    setState(() => _lang = name);
    if (_mode == Mode.translate && _phase == Phase.done) _run();
  }

  Future<void> _run() async {
    final mode = _mode;
    final text = _input.text.trim();
    if (text.isEmpty || _phases[mode] == Phase.checking) return;
    _cancelVoice(); // pressed Correct/Translate mid-recording: use the text
    if (_noKey) {
      setState(() => _errors[mode] = _noKeyMessage);
      return;
    }
    final id = _reqs[mode]! + 1;
    final lang = _lang;
    setState(() {
      _reqs[mode] = id;
      _phases[mode] = Phase.checking;
      _errors[mode] = null;
    });
    // Still the answer we are waiting for (text unchanged, not re-run)?
    bool current() => mounted && _reqs[mode] == id;
    try {
      if (mode == Mode.correct) {
        final r = await _claude.correct(text);
        final out = r.corrected;
        if (!current()) return;
        final segs = diffSegments(text, out);
        setState(() {
          _corrected = out;
          _suggestion = r.suggestion;
          _segs = segs;
          _fixes = segs.where((s) => s.changed).length;
          _phases[mode] = Phase.done;
          _showResult[mode] = true;
          if (!_swipedOnce) _peek++;
        });
        _addHistory('Corrected', text, out);
      } else if (lang == 'English') {
        // English target: a word gets a definition, an English sentence gets
        // a plain-English explanation, anything else is translated.
        final r = await _claude.toEnglish(text);
        if (!current()) return;
        setState(() {
          _english = r;
          _translation = r.toPlainText();
          _trSeq++;
          _translatedLang = lang;
          _phases[mode] = Phase.done;
          _showResult[mode] = true;
          if (!_swipedOnce) _peek++;
        });
        if (r.isDefinition) {
          final first = r.meanings.isEmpty
              ? r.text
              : r.meanings.first.definition;
          _addHistory('Definition', text, '${r.word}: $first');
        } else {
          _addHistory(
            r.kind == 'explanation' ? 'Meaning' : 'English',
            text,
            r.text,
          );
        }
      } else {
        final out = await _claude.translate(text, lang);
        if (!current()) return;
        setState(() {
          _english = null;
          _translation = out;
          _trSeq++;
          _translatedLang = lang;
          _phases[mode] = Phase.done;
          _showResult[mode] = true;
          if (!_swipedOnce) _peek++;
        });
        _addHistory(lang, text, out);
      }
    } on ClaudeException catch (e) {
      if (!current()) return;
      if (e.authExpired) return _signOut();
      setState(() {
        _phases[mode] = Phase.idle;
        _errors[mode] = e.message;
      });
    }
  }

  /// Back to the login screen, keeping the typed text.
  void _signOut() {
    if (!mounted) return; // signed out already
    if (_floatedWindow) Navigator.of(context).pop();
    widget.onSignOut?.call(_input.text);
  }

  void _toast(String text, {String? action, VoidCallback? onAction}) {
    if (!mounted) return;
    showMessage(
      context,
      text,
      action: action,
      onAction: onAction,
      above: _tab == AppTab.write ? 58 : 0, // clear of Write's buttons
    );
  }

  /// "Save to notes" on a result card. The fingerprint (kind + original +
  /// result) makes a second tap return the same note instead of a copy.
  Future<void> _saveToNote({
    required String title,
    required String result,
    required String source,
  }) async {
    final api = widget.api;
    if (api == null) return;
    final original = _input.text.trim();
    final key = _noteKey(source, original, result);
    if (_savedNotes.containsKey(key)) return;
    setState(() => _savedNotes[key] = false);
    try {
      await api.createNote({
        'title': title,
        'body': [
          result,
          if (source == 'correct' && _suggestion.isNotEmpty)
            'Better: $_suggestion',
          'Original: $original',
        ].join('\n\n'),
        'tags': [source],
        'source': source,
        'source_key': key,
      });
      if (!mounted) return;
      setState(() => _savedNotes[key] = true);
      _notesKey.currentState?.refresh();
    } on AuthExpired {
      _signOut();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _savedNotes.remove(key));
      _toast(e.message);
    }
  }

  /// Short fingerprint of what a note was saved from. Two 31-bit polynomial
  /// hashes: every step stays far below 2^53, so web (JS numbers) and native
  /// give the same key and dedupe works across devices.
  static String _noteKey(String source, String original, String result) {
    const m = 2147483647; // 2^31 - 1
    var a = 7, b = 11;
    for (final c in '$source\u0000$original\u0000$result'.codeUnits) {
      a = (a * 131 + c) % m;
      b = (b * 65599 + c) % m;
    }
    return '$source-${a.toRadixString(36)}${b.toRadixString(36)}';
  }

  // ------------------------------------------------------------------ voice

  /// Silence that ends a tapped (hands-free) recording.
  static const _tapPause = Duration(seconds: 8);

  /// Mic pressed: hold to talk, or (if already recording) tap to stop.
  void _micDown() {
    if (_voiceStarting) return; // double tap while starting
    if (_listening) {
      _stopVoice();
      return;
    }
    _holdingMic = true;
    _tapMode = false;
    _stopWhenStarted = false;
    _holdTimer?.cancel();
    // Still running when let go = it was a quick tap, not a hold.
    _holdTimer = Timer(const Duration(milliseconds: 400), () {});
    _toggleVoice();
  }

  /// Mic let go: after a hold, stop and send; after a quick tap, keep
  /// listening hands-free until silence or the next tap.
  void _micUp() {
    if (!_holdingMic) return;
    _holdingMic = false;
    final heldLong = !(_holdTimer?.isActive ?? false);
    _holdTimer?.cancel();
    if (!heldLong) {
      setState(() => _tapMode = true);
      _applyTapPause();
      return;
    }
    if (_listening && !_voiceStarting) {
      _stopVoice();
    } else {
      _stopWhenStarted = true; // let go before the mic was even up
    }
    setState(() {});
  }

  void _applyTapPause() {
    try {
      if (_listening && _speech.isListening) {
        _speech.changePauseFor(_tapPause);
      }
    } catch (_) {
      // Not started yet: the "listening" status applies it.
    }
  }

  /// Stop recording; the final result / "done" status sends it.
  void _stopVoice() {
    _speech.stop();
    // Some engines never report back after stop: send anyway.
    final session = _voiceSession;
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (session == _voiceSession) _sendVoice();
    });
  }

  /// Start listening (or stop, if already listening).
  Future<void> _toggleVoice() async {
    if (_voiceStarting) return;
    if (_listening) {
      _stopVoice();
      return;
    }
    if (_insecurePage) {
      // Chrome never even asks for the mic here, so explain instead.
      _voiceFailed('insecure');
      return;
    }
    setState(() => _voiceStarting = true);
    try {
      await _startVoice();
    } finally {
      if (mounted) setState(() => _voiceStarting = false);
    }
    if (_stopWhenStarted && _listening) {
      _stopWhenStarted = false;
      _stopVoice();
    }
  }

  Future<void> _startVoice() async {
    if (!_speechReady) {
      try {
        _speechReady = await _speech.initialize(
          onStatus: _onSpeechStatus,
          onError: _onSpeechError,
        );
      } catch (_) {
        _speechReady = false;
      }
      if (!_speechReady) {
        _voiceFailed('unavailable');
        return;
      }
    }
    // The engine is shared by the whole app and only takes callbacks on its
    // first start: point it at this screen (it may be a new one after
    // signing out and back in).
    _speech.statusListener = _onSpeechStatus;
    _speech.errorListener = _onSpeechError;

    // The last recording may still be closing (the browser takes a moment).
    final ended = _engineEnded;
    if (ended != null && !ended.isCompleted) {
      await ended.future.timeout(
        const Duration(milliseconds: 1500),
        onTimeout: () => _speech.cancel(),
      );
    }
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    final session = ++_voiceSession;
    setState(() {
      _listening = true;
      _voiceRan = false;
      _heard = false;
      _errors[_mode] = null;
    });
    _engineEnded = Completer<void>();
    try {
      await _listen(session);
    } catch (_) {
      // The engine was still busy: reset it and try once more.
      await _speech.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted || session != _voiceSession || !_listening) return;
      try {
        _engineEnded = Completer<void>();
        await _listen(session);
      } catch (_) {
        _markEngineEnded();
        _voiceFailed('unavailable');
      }
    }
  }

  Future<void> _listen(int session) => _speech.listen(
    onResult: (r) {
      // Ignore late words from an older recording.
      if (!mounted || session != _voiceSession || !_listening) return;
      final words = r.recognizedWords;
      if (words.trim().isEmpty) return;
      _heard = true;
      _input.value = TextEditingValue(
        text: words,
        selection: TextSelection.collapsed(offset: words.length),
      );
      if (r.finalResult) _sendVoice();
    },
    listenOptions: SpeechListenOptions(
      localeId: speechLanguages[_speakIn],
      partialResults: true,
      cancelOnError: true,
      listenMode: ListenMode.dictation,
      // While held, only letting go ends it; tapped, silence ends it.
      pauseFor: _tapMode ? _tapPause : const Duration(minutes: 2),
      listenFor: const Duration(minutes: 2),
    ),
  );

  void _onSpeechStatus(String status) {
    if (status == 'listening' && _tapMode) _applyTapPause();
    if (status != 'done' && status != 'notListening') return;
    _markEngineEnded();
    // Some platforms end with a status but no final result: send anyway.
    _sendVoice();
  }

  void _onSpeechError(SpeechRecognitionError e) {
    _markEngineEnded();
    final code = e.errorMsg.toLowerCase();
    // Stale errors, or the "aborted" we cause ourselves by cancelling.
    if (!_listening || code.contains('abort')) return;
    _voiceFailed(e.errorMsg);
  }

  /// Recording finished: run Correct or Translate on what was heard (once).
  void _sendVoice() {
    if (!mounted) return;
    final wasListening = _listening;
    if (wasListening) setState(() => _listening = false);
    if (!wasListening || _voiceRan) return;
    _voiceRan = true;
    // End the recording session (and its timers) on every platform.
    if (_speech.isListening) _speech.stop();
    // Nothing heard: leave whatever was typed alone, don't re-send it.
    if (_heard && _input.text.trim().isNotEmpty) _run();
  }

  /// Stop recording without sending (left the page, pressed the button).
  void _cancelVoice() {
    if (!_listening) return;
    _voiceRan = true;
    _voiceSession++;
    setState(() => _listening = false);
    _speech.cancel();
  }

  /// Web page on plain http (e.g. a LAN address): browsers block the mic.
  static bool get _insecurePage {
    if (!kIsWeb || Uri.base.scheme != 'http') return false;
    final h = Uri.base.host;
    return h != 'localhost' && h != '127.0.0.1' && h != '[::1]';
  }

  void _voiceFailed(String code) {
    if (!mounted) return;
    final c = code.toLowerCase();
    final message = c.contains('no_match') || c.contains('no-speech')
        ? "Didn't catch that. Tap the mic and try again."
        : c.contains('not-allowed') || c.contains('permission')
        ? (kIsWeb
              ? 'Microphone is blocked. Click the icon left of the address '
                    'bar, set Microphone to Allow, then reload.'
              : 'Microphone is blocked. Allow it for Thinklet in your '
                    'device settings and try again.')
        : c.contains('network')
        ? 'Voice needs an internet connection.'
        : c.contains('language')
        ? '$_speakIn speech isn\'t supported here. Try another language.'
        : c == 'insecure'
        ? 'Browsers only allow the mic on https or localhost pages. '
              'Open http://localhost:${Uri.base.port} on this PC, or the '
              'https website.'
        : c == 'unavailable'
        ? "Voice input isn't available here. Use Chrome or Edge, or "
              'the app on a device with a microphone.'
        : 'Voice input stopped ($code). Try again.';
    setState(() {
      _listening = false;
      _voiceRan = true;
      _errors[_mode] = message;
    });
  }

  void _clear() {
    _input.clear();
    setState(_resetResults);
  }

  void _applyFix() => _input.text = _corrected;

  String _toneKey(String tone, String text) => '$tone\u0000$text';

  void _openTone() {
    setState(() => _toneOpen = true);
    _fetchTone();
  }

  void _closeTone() => setState(() => _toneOpen = false);

  void _pickTone(String name) {
    setState(() => _tone = name);
    _fetchTone();
  }

  Future<void> _fetchTone() async {
    final text = _input.text.trim();
    if (text.isEmpty || _noKey) return;
    final tone = _tone;
    final key = _toneKey(tone, text);
    if (_toneCache.containsKey(key) || _toneLoading.contains(key)) return;
    setState(() {
      _toneLoading.add(key);
      _toneErrors.remove(key);
    });
    try {
      final guide = tones.firstWhere((t) => t.name == tone).guide;
      final out = await _claude.rewrite(text, tone, guide);
      if (mounted) setState(() => _toneCache[key] = out);
    } on ClaudeException catch (e) {
      if (e.authExpired) return _signOut();
      if (mounted) setState(() => _toneErrors[key] = e.message);
    } finally {
      if (mounted) setState(() => _toneLoading.remove(key));
    }
  }

  String? get _toneResult => _toneCache[_toneKey(_tone, _input.text.trim())];

  void _useTone() {
    final result = _toneResult;
    if (result == null) {
      _closeTone();
      return;
    }
    _addHistory(_tone, _input.text.trim(), result);
    _input.text = result;
    setState(() => _toneOpen = false);
  }

  void _copy(String flag, String value) {
    Clipboard.setData(ClipboardData(text: value));
    setState(() => _copied[flag] = true);
    _copyTimers[flag]?.cancel();
    _copyTimers[flag] = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied[flag] = false);
    });
  }

  /// With a backend, history lives on the server; this list mirrors it.
  Future<void> _loadProfile() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final p = await api.me();
      if (mounted) setState(() => _profile = p);
    } on ApiException {
      // The button still works (shows "?"); expired sign-ins show elsewhere.
    }
  }

  Future<void> _loadHistory() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final list = await api.history();
      if (!mounted) return;
      setState(() {
        _history
          ..clear()
          ..addAll(list);
      });
    } on AuthExpired {
      _signOut();
    } on ApiException {
      // History is a convenience: the app works without it loading.
    }
  }

  void _addHistory(String kind, String before, String after) {
    if (_history.isNotEmpty &&
        _history.first.kind == kind &&
        _history.first.after == after) {
      return;
    }
    final local = HistoryEntry(
      'h${++_seq}',
      kind,
      before,
      after,
      DateTime.now(),
    );
    setState(() => _history.insert(0, local));
    final api = widget.api;
    if (api == null) return;
    // Save on the server; swap in the server's entry (its id deletes it).
    api
        .addHistory(kind, before, after)
        .then(
          (saved) {
            if (!mounted) return;
            final i = _history.indexOf(local);
            if (i >= 0) setState(() => _history[i] = saved);
          },
          onError: (Object e) {
            if (e is AuthExpired) _signOut();
          },
        );
  }

  void _removeHistory(List<String> ids) {
    final api = widget.api;
    if (api != null) {
      final all = ids.length == _history.length && ids.length > 1;
      final Future<void> done = all
          ? api.clearHistory()
          : Future.wait([
              for (final id in ids)
                if (!id.startsWith('h')) api.deleteHistory(id),
            ]);
      done.catchError((Object e) {
        if (e is AuthExpired) {
          _signOut();
        } else if (mounted) {
          _toast('Could not delete from history. Try again.');
          _loadHistory();
        }
      });
    }
    setState(() => _removing.addAll(ids));
    Timer(const Duration(milliseconds: 360), () {
      if (!mounted) return;
      setState(() {
        _history.removeWhere((h) => ids.contains(h.id));
        _removing.removeAll(ids);
      });
    });
  }

  void _restore(HistoryEntry h) {
    _input.text = h.after;
    setState(() => _histOpen = false);
  }

  String _when(DateTime at) {
    final mins = DateTime.now().difference(at).inMinutes;
    if (mins < 1) return 'Just now';
    if (mins < 60) return '$mins min ago';
    return '${at.hour}:${at.minute.toString().padLeft(2, '0')}';
  }

  // ----------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_histOpen) {
            setState(() => _histOpen = false);
          } else if (_toneOpen) {
            _closeTone();
          }
        },
      },
      child: Scaffold(
        backgroundColor: TC.bg,
        body: LayoutBuilder(
          builder: (context, c) =>
              isPhone(context) || _planner == null && c.maxWidth < 900
              ? _mobileLayout(c)
              : _webLayout(c),
        ),
      ),
    );
  }

  bool get _keyboardOpen => MediaQuery.viewInsetsOf(context).bottom > 0;

  // ---------------------------------------------------------------- phones

  Widget _mobileLayout(BoxConstraints c) {
    final planner = _planner;
    // A note open on the Notes tab fills the screen, like the design.
    final editing = _tab == AppTab.notes && _noteOpen;
    final nav = planner != null && !_keyboardOpen && !editing;
    final write = _tab == AppTab.write;
    // Pages run to the bottom of the screen, behind the bar.
    final behind = nav && !write;
    final safe = MediaQuery.paddingOf(context);
    final inset = behind ? BottomNav.room + safe.bottom : 0.0;
    return Stack(
      children: [
        SafeArea(
          bottom: !behind,
          child: ExcludeFocus(
            excluding: _histOpen || _toneOpen,
            child: write
                ? _writeColumn(c, nav: nav)
                : Column(
                    children: [
                      if (!editing)
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: pageSide(c.maxWidth),
                            vertical: 8,
                          ),
                          child: _mobileHeader(),
                        ),
                      Expanded(child: _page(inset: inset)),
                    ],
                  ),
          ),
        ),
        // Floats with nothing painted around it: the page shows through.
        if (nav)
          Positioned(
            key: const ValueKey('tab-bar'),
            left: 8,
            right: 8,
            bottom: safe.bottom + 10,
            child: ExcludeFocus(
              excluding: _histOpen || _toneOpen,
              child: Center(
                heightFactor: 1,
                child: BottomNav(tab: _tab, onPick: _setTab),
              ),
            ),
          ),
        if (planner != null && behind && _tab != AppTab.focus)
          Positioned(
            left: 14,
            bottom: inset + 7,
            child: TimerChip(
              timer: planner.timer,
              onTap: () => _setTab(AppTab.focus),
            ),
          ),
        if (planner != null)
          Positioned(
            top: safe.top + 8,
            left: 10,
            right: 10,
            child: ReminderCards(reminders: _reminders!, planner: planner),
          ),
        ..._toneSheet(c),
        _mobileHistory(),
      ],
    );
  }

  // ---------------------------------------------------------- wide screens

  /// The pages' names down the left, and the page on a tinted sheet that
  /// reaches the window's other edges.
  Widget _webLayout(BoxConstraints c) {
    final planner = _planner;
    return ColoredBox(
      color: planner == null ? TC.bg : TC.shell,
      child: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: ExcludeFocus(
              excluding: _histOpen,
              child: planner == null
                  ? Column(
                      children: [
                        _webBar(),
                        Expanded(child: _writePage()),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ListenableBuilder(
                          listenable: planner.store,
                          builder: (context, _) => SideNav(
                            tab: _tab,
                            onPick: _setTab,
                            slim: c.maxWidth < 1200,
                            tasksLeft: planner.store.open
                                .where(
                                  (t) =>
                                      t.day != null &&
                                      !t.day!.isAfter(planner.store.today),
                                )
                                .length,
                            onPlan: () => planThoughts(context, planner),
                          ),
                        ),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: const BorderRadius.horizontal(
                              left: Radius.circular(28),
                            ),
                            child: ColoredBox(
                              color: TC.bg,
                              child: LayoutBuilder(
                                builder: (_, c) => _sheet(planner, c),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (planner != null)
            Positioned(
              top: 74,
              right: 22,
              width: 360,
              child: ReminderCards(reminders: _reminders!, planner: planner),
            ),
          ..._webHistory(c),
        ],
      ),
    );
  }

  /// From these widths on, Write shows the text and its result side by side,
  /// and Notes its list and the open note.
  static const _writeBeside = 820.0, _notesBeside = 800.0;

  Widget _sheet(Planner planner, BoxConstraints c) {
    // With no room beside the list a note fills the page, under its own
    // buttons.
    final editing =
        _tab == AppTab.notes && _noteOpen && c.maxWidth < _notesBeside;
    final oneColumn = _tab == AppTab.write && c.maxWidth < _writeBeside;
    return Stack(
      children: [
        ExcludeFocus(
          excluding: oneColumn && _toneOpen,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1800),
              child: Column(
                children: [
                  if (!editing)
                    ListenableBuilder(
                      listenable: planner.store, // for the date
                      builder: (_, _) => _topBar(planner),
                    ),
                  Expanded(child: _page()),
                ],
              ),
            ),
          ),
        ),
        if (oneColumn) ..._toneSheet(c),
      ],
    );
  }

  Widget _topBar(Planner planner) {
    final today = planner.store.today;
    return TopBar(
      title: _tab == AppTab.today ? _hello : _tab.label,
      subtitle: _tab == AppTab.today
          ? '${weekdayName(today)}, ${today.day} ${monthName(today)}'
          : null,
      onSearch: _search,
      status: _tab == AppTab.focus
          ? null
          : TimerChip(timer: planner.timer, onTap: () => _setTab(AppTab.focus)),
      buttons: [
        if (!_signedIn) const ThemeToggle(),
        if (_tab == AppTab.write) _historyButton(),
        if (_signedIn) ...[_bellButton(), _profileButton()],
      ],
    );
  }

  /// "Hello, Ali!" for "ali_khan92".
  String get _hello {
    final user = _profile?.username ?? '';
    if (user.isEmpty) return 'Hello! 👋';
    final name = user
        .split(RegExp('[^a-zA-Z]+'))
        .firstWhere((part) => part.length > 1, orElse: () => user);
    return 'Hello, ${name[0].toUpperCase()}${name.substring(1)}! 👋';
  }

  // --------------------------------------------------------------- the page

  /// The open page. [inset] is the room it leaves for the phone's bar.
  Widget _page({double inset = 0}) {
    final planner = _planner!;
    final bottom = math.max(inset, 22.0);
    return Rise(
      key: ValueKey(_tab),
      child: switch (_tab) {
        AppTab.today => TodayPage(planner: planner, bottom: bottom),
        AppTab.calendar => CalendarPage(planner: planner, bottom: bottom),
        AppTab.tasks => TasksPage(planner: planner, bottom: bottom),
        AppTab.habits => HabitsPage(planner: planner, bottom: bottom),
        AppTab.goals => GoalsPage(planner: planner, bottom: bottom),
        AppTab.focus => FocusPage(planner: planner, bottom: bottom),
        AppTab.insights => InsightsPage(planner: planner, bottom: bottom),
        AppTab.write => _writePage(),
        AppTab.notes => _notesPage(inset),
        AppTab.home => _feedPage(inset),
      },
    );
  }

  Widget _feedPage(double inset) => LayoutBuilder(
    builder: (context, c) => Padding(
      padding: EdgeInsets.symmetric(horizontal: pageSide(c.maxWidth)),
      child: HomeFeed(
        key: _homeKey,
        bottomInset: inset,
        api: widget.api!,
        onAuthExpired: _signOut,
        onSavedToNotes: () => _notesKey.currentState?.refresh(),
      ),
    ),
  );

  Widget _notesPage(double inset) => LayoutBuilder(
    builder: (context, c) {
      final wide = c.maxWidth >= _notesBeside && !isPhone(context);
      final side = pageSide(c.maxWidth);
      return Padding(
        padding: _noteOpen && !wide
            ? EdgeInsets.zero
            : EdgeInsets.fromLTRB(side, 0, side, wide ? 16 : 0),
        child: NotesPage(
          key: _notesKey,
          api: widget.api!,
          wide: wide,
          bottomInset: inset,
          onAuthExpired: _signOut,
          onEditingChanged: (open) {
            if (mounted && open != _noteOpen) setState(() => _noteOpen = open);
          },
        ),
      );
    },
  );

  void _setTab(AppTab t) {
    if (!mounted || _tab == t) return;
    _cancelVoice(); // don't keep recording behind another page
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = t;
      _toneOpen = false;
    });
    widget.onTabChanged?.call(t);
  }

  // ----------------------------------------------------------------- Write

  /// Write on a wide screen: the text and its result side by side, or in one
  /// column where that's too narrow.
  Widget _writePage() => LayoutBuilder(
    builder: (context, c) {
      if (c.maxWidth < _writeBeside) return _writeColumn(c, framed: true);
      // Fit the window: the text box takes whatever height is left, so the
      // action button is always on screen without scrolling. A tablet's
      // keyboard takes half of it: the page keeps its size then, and scrolls.
      final keyboard = MediaQuery.viewInsetsOf(this.context).bottom;
      final height = c.maxHeight + keyboard;
      final fit = height >= _fitMinHeight;
      return SingleChildScrollView(
        child: SizedBox(
          height: fit ? height : null,
          child: _webPage(c.copyWith(maxHeight: height), fit: fit),
        ),
      );
    },
  );

  /// Write in one column. [framed]: on a page that has the top bar already,
  /// and no bar at the bottom.
  Widget _writeColumn(
    BoxConstraints c, {
    bool framed = false,
    bool nav = false,
  }) {
    final side = pageSide(c.maxWidth);
    return Column(
      children: [
        Expanded(child: _mobileScroll(c, framed: framed)),
        // Pinned: always on screen, and right above the keyboard when it is
        // open.
        Padding(
          padding: EdgeInsets.fromLTRB(side, 8, side, 0),
          child: _phoneColumn(
            Rise(
              delay: const Duration(milliseconds: 200),
              child: _actionRow(web: false),
            ),
          ),
        ),
        SizedBox(
          height: nav
              ? BottomNav.room
              : framed
              ? 16
              : 12,
        ),
      ],
    );
  }

  /// How tall the text box can be so the card fills the screen down to the
  /// buttons (header, mode switch, card chrome, buttons and the phone's bar
  /// take the rest). Smaller with the keyboard open.
  double _phoneTextHeight(BoxConstraints c, {required bool framed}) {
    var chrome = 381.0; // includes the floating bar
    if (_showGlobe(c)) chrome += 116; // the globe
    if (_mode == Mode.translate) chrome += 140; // language chips + tip
    if (_hasResult) chrome += 60; // the "Your text | result" tabs
    if (_error != null) chrome += 92; // what went wrong, below the box
    if (framed) {
      chrome -= 118; // neither the header nor the bar
    } else if (widget.api == null || _keyboardOpen) {
      chrome -= 85; // no bar
    }
    return (c.maxHeight - chrome).clamp(120.0, 760.0);
  }

  /// One column isn't wider than this.
  Widget _phoneColumn(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: child,
    ),
  );

  /// Phone: the text box and, once there is one, the result beside it. The
  /// user swipes between the two cards (or taps the tabs above them).
  Widget _mobileSlot(BoxConstraints c, {required bool framed}) {
    final result = !_hasResult
        ? null
        : AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            switchInCurve: easeOutSoft,
            layoutBuilder: (current, previous) => Stack(
              fit: StackFit.passthrough,
              alignment: Alignment.topCenter,
              children: [...previous, ?current],
            ),
            child: KeyedSubtree(
              key: ValueKey('slot-result-$_mode'),
              child: _mode == Mode.translate
                  ? _translationCard(web: false)
                  : _correctedCard(web: false),
            ),
          );
    return _SwipePager(
      controller: _swipe,
      page: _onResult ? 1 : 0,
      peek: _peek,
      onSwipe: (page) => setState(() {
        _showResult[_mode] = page == 1;
        _swipedOnce = true;
      }),
      first: _inputCard(
        web: false,
        height: _phoneTextHeight(c, framed: framed),
      ),
      second: result,
    );
  }

  String get _resultName {
    if (_mode == Mode.correct) return 'Correction';
    final e = _english;
    if (e == null || _translatedLang != 'English') return 'Translation';
    if (e.isDefinition) return 'Definition';
    return e.kind == 'explanation' ? 'Meaning' : 'Translation';
  }

  /// "Your text | Correction" tabs above the swipeable cards. The underline
  /// follows the finger while swiping; tapping a tab switches too.
  Widget _resultTabs() {
    void goTo(int page) => setState(() {
      _showResult[_mode] = page == 1;
      _swipedOnce = true;
    });
    return AnimatedBuilder(
      animation: _swipe,
      builder: (context, _) {
        final p = _swipe.value.clamp(0.0, 1.0);
        Widget tab(String text, String semantics, double on, int page) =>
            Expanded(
              child: Semantics(
                selected: on > 0.5,
                child: Pressable(
                  label: semantics,
                  radius: 4,
                  lift: false,
                  pressScale: 0.98,
                  onTap: () => goTo(page),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 3,
                          color: Color.lerp(TC.line, TC.berry, on)!,
                        ),
                      ),
                    ),
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: inter(
                        size: 14,
                        weight: FontWeight.w800,
                        color: Color.lerp(TC.muted, TC.ink, on)!,
                      ),
                    ),
                  ),
                ),
              ),
            );
        return Row(
          children: [
            tab('Your text', 'Back to your text', 1 - p, 0),
            tab(_resultName, 'Show $_resultName', p, 1),
          ],
        );
      },
    );
  }

  Widget _mobileScroll(BoxConstraints c, {required bool framed}) {
    final side = pageSide(c.maxWidth);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(side, framed ? 4 : 8, side, 8),
      child: _phoneColumn(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!framed) ...[
              Rise(child: _mobileHeader()),
              const SizedBox(height: 8),
            ],
            if (_showGlobe(c)) ...[_globeRow(), const SizedBox(height: 8)],
            Rise(delay: const Duration(milliseconds: 60), child: _modeBlock()),
            const SizedBox(height: 10),
            AnimatedSize(
              duration: const Duration(milliseconds: 250),
              curve: easeOutSoft,
              alignment: Alignment.topCenter,
              child: _hasResult
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _resultTabs(),
                    )
                  : const SizedBox(width: double.infinity),
            ),
            Rise(
              delay: const Duration(milliseconds: 120),
              child: _mobileSlot(c, framed: framed),
            ),
            for (final w in _results(web: false)) ...[
              const SizedBox(height: 16),
              w,
            ],
          ],
        ),
      ),
    );
  }

  /// Not on short screens (or with the keyboard up): the text box needs it.
  bool _showGlobe(BoxConstraints c) => !_keyboardOpen && c.maxHeight >= 680;

  /// One line under the header saying where things stand.
  String get _globeSays {
    if (_phase == Phase.checking) return 'Working on it…';
    if (_phase == Phase.done) {
      if (_mode == Mode.correct) {
        return switch (_fixes) {
          0 => 'Looks good already.',
          1 => '1 fix applied.',
          _ => '$_fixes fixes applied.',
        };
      }
      if (_english?.isDefinition ?? false) {
        return 'Dictionary entry for one word.';
      }
      return 'Translated to $_translatedLang.';
    }
    if (_input.text.isEmpty) return 'Paste or type a line to get started.';
    return _mode == Mode.translate
        ? 'Pick a language, then press Translate.'
        : 'Press Correct to fix it, or Tone to restyle it.';
  }

  Widget _globeRow() => Row(
    children: [
      Globe(
        size: 108,
        busy: _phase == Phase.checking,
        done: _phase == Phase.done,
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Text(
          _globeSays,
          maxLines: 2,
          style: inter(size: 14, weight: FontWeight.w700),
        ),
      ),
    ],
  );

  /// Below this height the page can't fit, so it scrolls instead.
  static const _fitMinHeight = 540.0;

  /// Wide page. [fit]: fills the window height exactly (text box stretches,
  /// results scroll in their own column); otherwise natural height.
  Widget _webPage(BoxConstraints c, {required bool fit}) {
    final compact = c.maxHeight < 690; // short window: tighter spacing
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Too short for the headline: the text box needs the room.
        _modeBlock(),
        const SizedBox(height: 18),
        if (fit)
          Expanded(child: _inputCard(web: true, fill: true))
        else
          _inputCard(web: true),
        const SizedBox(height: 18),
        _actionRow(web: true),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _results(web: true, gap: 16),
    );
    final columns = Row(
      crossAxisAlignment: fit
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Rise(delay: const Duration(milliseconds: 100), child: left),
        ),
        const SizedBox(width: 28),
        Expanded(
          child: Rise(
            delay: const Duration(milliseconds: 180),
            child: fit
                ? LayoutBuilder(
                    // With no result yet, its place is as high as the text box.
                    builder: (_, c) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: c.maxHeight),
                        child: _hinting ? _hint() : right,
                      ),
                    ),
                  )
                : right,
          ),
        ),
      ],
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1800),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            22,
            _planner == null ? 12 : 4,
            22,
            fit ? 16 : 40,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!compact) ...[
                Row(
                  children: [
                    Globe(size: 150, busy: _phase == Phase.checking),
                    const SizedBox(width: 20),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Write it your way.',
                            style: grotesk(size: 30, spacing: -0.8),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Fix grammar, translate, or change the tone.',
                            style: inter(size: 15, color: TC.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
              if (fit) Expanded(child: columns) else columns,
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------- new-post notifications

  /// Newest Home post already known; later ones from others get notified.
  DateTime? _seenPostsUntil;

  /// Notifications on: note the newest post now, so only later ones notify.
  Future<void> _watchPosts() async {
    final api = widget.api;
    if (api == null || Notifier.instance.permission != 'granted') return;
    try {
      final posts = await api.posts();
      _seenPostsUntil = posts.isEmpty ? DateTime.now() : posts.first.at;
    } on ApiException {
      // Tried again on the next post event.
    }
  }

  /// A post was added: notify about other people's new posts (even while
  /// the Home wall is on screen).
  Future<void> _notifyNewPosts() async {
    final api = widget.api;
    final notifier = Notifier.instance;
    if (api == null || notifier.permission != 'granted') return;
    if (_seenPostsUntil == null) return _watchPosts();
    final List<Post> posts;
    try {
      posts = await api.posts();
    } on ApiException {
      return;
    }
    final since = _seenPostsUntil!;
    final fresh = posts.where((p) => p.at.isAfter(since) && !p.mine).toList();
    if (posts.isNotEmpty && posts.first.at.isAfter(since)) {
      _seenPostsUntil = posts.first.at;
    }
    if (fresh.isEmpty || !mounted) return;
    void open() {
      if (mounted) _setTab(AppTab.home);
    }

    if (fresh.length > 3) {
      notifier.show(
        '${fresh.length} new posts on Thinklet',
        'From ${fresh.map((p) => p.author).toSet().join(', ')}',
        onClick: open,
      );
      return;
    }
    final me = _profile?.username;
    final tagged = me == null
        ? null
        : RegExp(
            '(?<=^|[^\\w@.])@${RegExp.escape(me)}(?![A-Za-z0-9_])',
            caseSensitive: false,
          );
    for (final p in fresh.reversed) {
      notifier.show(
        tagged != null && tagged.hasMatch(p.body)
            ? '${p.author} mentioned you'
            : '${p.author} posted on Thinklet',
        _preview(p.body),
        onClick: open,
      );
    }
  }

  /// One short line of a post: no ``` fences, at most 120 characters.
  static String _preview(String body) {
    final text = body
        .replaceAll(RegExp(r'^```.*$', multiLine: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.length > 120 ? '${text.substring(0, 119)}…' : text;
  }

  /// After sign-in: ask once whether to turn notifications on (only if the
  /// browser can show them and the user hasn't allowed or blocked them).
  Future<void> _offerNotifications() async {
    final notifier = Notifier.instance;
    if (!mounted || !notifier.supported || notifier.permission != 'default') {
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: Icon(
          Icons.notifications_active_outlined,
          color: TC.berry,
          size: 32,
        ),
        title: Text('Turn on notifications?', style: grotesk(size: 20)),
        content: Text(
          'Get your reminders, and hear about new posts in Feed.',
          style: inter(size: 14, height: 1.5, color: TC.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text('Not now', style: inter(color: TC.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Turn on',
              style: inter(weight: FontWeight.w800, color: TC.berryD),
            ),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    // Still within the tap, so the browser shows its own prompt.
    if (await notifier.request() == 'granted') _watchPosts();
  }

  /// Profile menu: ask for permission, or explain how to change it.
  Future<void> _notificationsTapped(BuildContext menu) async {
    final notifier = Notifier.instance;
    var permission = notifier.permission;
    if (permission == 'default') permission = await notifier.request();
    if (menu.mounted) Navigator.pop(menu);
    if (!mounted) return;
    if (permission == 'granted') _watchPosts();
    _toast(switch (permission) {
      'granted' =>
        'Notifications are on: reminders and new Feed posts show up while '
            'Thinklet is open. To turn them off, use the browser\'s site '
            'settings.',
      _ =>
        'Notifications are blocked. Allow them in the browser\'s site '
            'settings (the icon left of the address), then reload.',
    });
  }

  /// Signed in to the backend: the profile menu holds theme and sign out.
  bool get _signedIn => widget.api != null && widget.onSignOut != null;

  /// Round button with the user's initial; opens [_openProfile].
  Widget _profileButton() {
    final name = _profile?.name ?? '';
    return Tooltip(
      message: 'Profile',
      child: Pressable(
        onTap: _openProfile,
        label: 'Profile',
        radius: 21,
        child: Container(
          width: 42,
          height: 42,
          margin: const EdgeInsets.only(left: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: TC.fill),
          child: ExcludeSemantics(
            child: Text(
              name.isEmpty ? '?' : name[0].toUpperCase(),
              style: inter(
                size: 16,
                weight: FontWeight.w800,
                color: TC.onBerry,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A titled panel with a close button: bottom sheet on phones, top-right
  /// card on wide screens. [body] gets the panel's own context.
  Future<T?> _openPanel<T>({
    required String title,
    required String closeLabel,
    required Widget Function(BuildContext c) body,
  }) {
    Widget content(BuildContext c) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: grotesk(size: 20)),
              ),
            ),
            DotButton(
              icon: Icons.close_rounded,
              label: closeLabel,
              onTap: () => Navigator.pop(c),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Flexible(child: body(c)),
      ],
    );
    if (isPhone(context)) {
      return showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        // The sheet paints its own background (below), so it follows a theme
        // switch made while it is open.
        backgroundColor: Colors.transparent,
        barrierColor: TC.backdrop,
        builder: (c) => ValueListenableBuilder<bool>(
          valueListenable: AppTheme.dark,
          builder: (c, _, _) => Material(
            color: TC.card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(c).height * 0.85,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: TC.line,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Flexible(child: content(c)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return showDialog<T>(
      context: context,
      barrierColor: TC.backdrop,
      builder: (c) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 70, 24, 16),
            child: ValueListenableBuilder<bool>(
              valueListenable: AppTheme.dark,
              builder: (c, _, _) => Material(
                color: TC.card,
                elevation: 8,
                borderRadius: BorderRadius.circular(28),
                child: Container(
                  width: 360,
                  constraints: const BoxConstraints(maxHeight: 520),
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: TC.line),
                  ),
                  child: content(c),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Profile: who you are on Home, username, theme, notifications, sign out.
  Future<void> _openProfile() async {
    final action = await _openPanel<String>(
      title: 'Profile',
      closeLabel: 'Close profile',
      body: (c) {
        final name = _profile?.name ?? '…';
        final notifier = Notifier.instance;
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 14),
                child: Row(
                  children: [
                    ExcludeSemantics(
                      child: Container(
                        width: 52,
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: TC.fill,
                        ),
                        child: Text(
                          name.isEmpty ? '?' : name[0].toUpperCase(),
                          style: inter(
                            size: 21,
                            weight: FontWeight.w800,
                            color: TC.onBerry,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(size: 18, weight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _profile?.username == null
                                ? (_profile?.email ?? '')
                                : 'Shown on your Feed posts',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: inter(size: 14, color: TC.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _menuRow(
                Icons.badge_outlined,
                _profile?.username == null
                    ? 'Choose a username'
                    : 'Change username',
                () => Navigator.pop(c, 'rename'),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: TC.muted,
                ),
              ),
              _appearanceRow(AppTheme.dark.value),
              if (notifier.supported)
                _menuRow(
                  Icons.notifications_none_rounded,
                  'Notifications',
                  () => _notificationsTapped(c),
                  trailing: ExcludeSemantics(
                    child: Switch(
                      value: notifier.permission == 'granted',
                      onChanged: (_) => _notificationsTapped(c),
                    ),
                  ),
                ),
              _menuRow(
                Icons.logout_rounded,
                'Sign out',
                () => Navigator.pop(c, 'signout'),
                color: TC.roseD,
              ),
            ],
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == 'signout') _signOut();
    if (action == 'rename') _changeUsername();
  }

  /// One profile row: line on top, muted icon, label, optional trailing.
  Widget _menuRow(
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
    Widget? trailing,
  }) => Pressable(
    onTap: onTap,
    label: label,
    radius: 0,
    lift: false,
    pressScale: 0.99,
    child: Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: TC.line)),
      ),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Icon(icon, size: 20, color: color ?? TC.muted),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: ExcludeSemantics(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(
                  size: 16,
                  weight: FontWeight.w500,
                  color: color ?? TC.ink,
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );

  /// Profile menu: "Appearance" with a Light | Dark switch.
  Widget _appearanceRow(bool dark) {
    Widget seg(String label, IconData icon, bool on) {
      final color = on ? TC.ink : TC.muted;
      return Semantics(
        selected: on,
        child: Pressable(
          onTap: on ? null : AppTheme.toggle,
          label: 'Switch to ${label.toLowerCase()} mode',
          radius: 17,
          lift: false,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: on ? TC.card : Colors.transparent,
              borderRadius: BorderRadius.circular(17),
            ),
            child: ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 15, color: color),
                  const SizedBox(width: 5),
                  Text(
                    label,
                    style: inter(
                      size: 13,
                      weight: on ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: TC.line)),
      ),
      child: Padding(
        padding: EdgeInsets.zero,
        child: Row(
          children: [
            Icon(
              dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
              size: 20,
              color: TC.muted,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Appearance',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(size: 16, weight: FontWeight.w500),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: TC.track,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  seg('Light', Icons.light_mode_outlined, !dark),
                  seg('Dark', Icons.dark_mode_outlined, dark),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Asks for a new username and saves it (the user's posts follow).
  Future<void> _changeUsername() async {
    final api = widget.api;
    if (api == null) return;
    final saved = await showDialog<Profile>(
      context: context,
      builder: (_) => _UsernameDialog(api: api, current: _profile?.username),
    );
    if (saved == null || !mounted) return;
    setState(() => _profile = saved);
    _homeKey.currentState?.liveRefresh(); // posts show the new name
  }

  // ------------------------------------------------------ notifications bell

  /// "sara mentioned you" notifications (the server deletes them after 24 h).
  List<AppNotification> _alerts = const [];
  int _unread = 0;

  Future<void> _loadAlerts() async {
    final api = widget.api;
    if (api == null) return;
    try {
      final r = await api.notifications();
      if (!mounted) return;
      setState(() {
        _alerts = r.list;
        _unread = r.unread;
      });
    } on ApiException {
      // Shown again on the next live event or app start.
    }
  }

  Widget _bellButton() => Tooltip(
    message: 'Notifications',
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        RoundIconButton(
          filled: true,
          border: true,
          icon: Icons.notifications_none_rounded,
          label: _unread > 0 ? 'Notifications, $_unread new' : 'Notifications',
          onTap: _openAlerts,
        ),
        // The design's small accent dot for unread mentions.
        if (_unread > 0)
          Positioned(
            top: 9,
            right: 9,
            child: IgnorePointer(
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFF43F5E),
                  border: Border.all(color: TC.bg, width: 2),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// Mentions, newest first; opening the panel marks them all read.
  Future<void> _openAlerts() async {
    final api = widget.api;
    if (api != null && _unread > 0) {
      setState(() => _unread = 0);
      api.markNotificationsRead().catchError((_) {});
    }
    final alerts = _alerts;
    final open = await _openPanel<bool>(
      title: 'Notifications',
      closeLabel: 'Close notifications',
      body: (c) => alerts.isEmpty
          ? const SingleChildScrollView(
              child: EmptyState(
                title: 'Nothing yet',
                text:
                    'When someone mentions you with @ in a post, it shows '
                    'here for 24 hours.',
                size: 110,
              ),
            )
          : ListView(
              shrinkWrap: true,
              children: [
                for (final n in alerts)
                  _alertRow(n, () => Navigator.pop(c, true)),
                Container(
                  padding: const EdgeInsets.only(top: 12),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: TC.line)),
                  ),
                  child: Text(
                    'Mentions stay here for 24 hours.',
                    style: inter(size: 13, color: TC.muted),
                  ),
                ),
              ],
            ),
    );
    if (open == true && mounted) _setTab(AppTab.home);
    // Read now: the dots go on the next opening.
    if (mounted) {
      setState(() => _alerts = [for (final n in _alerts) n.asRead()]);
    }
  }

  Widget _alertRow(AppNotification n, VoidCallback onTap) => Pressable(
    onTap: onTap,
    label: '${n.actor} mentioned you: ${n.body}',
    radius: 0,
    lift: false,
    pressScale: 0.99,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: TC.line)),
      ),
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: TC.track,
              ),
              child: Text(
                n.actor.isEmpty ? '?' : n.actor[0].toUpperCase(),
                style: inter(size: 15, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: n.actor,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const TextSpan(text: ' mentioned you'),
                      ],
                    ),
                    style: inter(size: 15, height: 1.45),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '“${n.body}”',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: inter(size: 15, height: 1.45, color: TC.muted),
                  ),
                  const SizedBox(height: 3),
                  Text(ago(n.at), style: inter(size: 13, color: TC.muted)),
                ],
              ),
            ),
            if (!n.read)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(top: 7, left: 8),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: TC.berry,
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _historyButton() => Tooltip(
    message: 'History',
    child: RoundIconButton(
      filled: true,
      border: true,
      icon: Icons.history_rounded,
      label: 'Open history',
      onTap: () => setState(() => _histOpen = true),
    ),
  );

  /// Phone header: the page's name, then its buttons.
  Widget _mobileHeader() => Row(
    children: [
      // Takes the free space (so the buttons sit at the right edge) and
      // shrinks on very narrow phones instead of pushing them off.
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            // The page's name sits here, so the page needs no title row.
            child: Semantics(
              header: true,
              child: Brand(title: _signedIn ? _tab.label : null),
            ),
          ),
        ),
      ),
      if (!_signedIn) ...[const ThemeToggle(), const SizedBox(width: 8)],
      if (!_signedIn || _tab == AppTab.write) _historyButton(),
      // Notes and Feed have a search of their own right below.
      if (_planner != null && _tab != AppTab.notes && _tab != AppTab.home) ...[
        const SizedBox(width: 8),
        RoundIconButton(
          filled: true,
          border: true,
          icon: Icons.search_rounded,
          label: 'Search',
          onTap: _search,
        ),
      ],
      if (_signedIn) ...[
        const SizedBox(width: 8),
        _bellButton(),
        const SizedBox(width: 8),
        _profileButton(),
      ],
    ],
  );

  /// Without the planner's pages: flush with the top of the window, edge to
  /// edge; only its contents keep the page's width and side margins.
  Widget _webBar() => Container(
    decoration: BoxDecoration(
      color: TC.card,
      border: Border(bottom: BorderSide(color: TC.line)),
    ),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1800),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Rise(
            child: Row(
              children: [
                const Brand(web: true),
                const Spacer(),
                const ThemeToggle(),
                const SizedBox(width: 8),
                _historyButton(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  // The current design has no headline; kept for narrow experiments.
  // ignore: unused_element
  Widget _headline({required bool web, bool compact = false}) => Semantics(
    header: true,
    child: Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: 'Write it your way.\n'),
          TextSpan(
            text: "We'll make it right.",
            style: TextStyle(color: TC.berry),
          ),
        ],
      ),
      style: grotesk(size: compact ? 32 : 40, height: 1.2, spacing: -0.5),
    ),
  );

  Widget _modeBlock() {
    final translate = _mode == Mode.translate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Mode',
          container: true,
          child: Container(
            height: 44,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: TC.track,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Stack(
              children: [
                AnimatedAlign(
                  alignment: translate
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  duration: const Duration(milliseconds: 420),
                  curve: easeOutBack,
                  child: FractionallySizedBox(
                    widthFactor: 0.5,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: TC.card,
                        borderRadius: BorderRadius.circular(19),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x1F000000),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _segButton(
                        'Correct',
                        Icons.check_rounded,
                        !translate,
                        TC.ok,
                        () => _setMode(Mode.correct),
                      ),
                    ),
                    Expanded(
                      child: _segButton(
                        'Translate',
                        Icons.language_rounded,
                        translate,
                        TC.peachD,
                        () => _setMode(Mode.translate),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: easeOutSoft,
          alignment: Alignment.topCenter,
          child: translate
              ? Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Rise(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Translate to', style: capsLabel()),
                        const SizedBox(height: 8),
                        _LangStrip(selected: _lang, onPick: _pickLang),
                      ],
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _segButton(
    String label,
    IconData icon,
    bool selected,
    Color iconColor,
    VoidCallback onTap,
  ) {
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        label: label,
        radius: 19,
        lift: false,
        pressScale: 0.97,
        child: SizedBox(
          height: 38,
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: selected ? iconColor : TC.muted),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: inter(
                    size: 14,
                    weight: FontWeight.w700,
                    color: selected ? TC.ink : TC.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [fill]: the box takes all the height it is given (wide layout fitted
  /// to the window); otherwise the text area is [height] tall.
  Widget _inputCard({required bool web, bool fill = false, double? height}) {
    final checking = _phase == Phase.checking;
    final translate = _mode == Mode.translate;
    final textStyle = inter(size: 16, height: 1.55);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: TC.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: checking ? TC.berry : TC.edge),
        boxShadow: TC.shadow,
      ),
      child: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Your line', style: capsLabel()),
                const SizedBox(height: 12),
                _flexOrFixed(
                  fill: fill,
                  height: height ?? (web ? 200 : 132),
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        control: true,
                      ): _run,
                    },
                    // The placeholder is drawn here rather than passed as
                    // hintText: Flutter web copies hintText into its hidden
                    // HTML input, and iPhone Safari paints that copy as a
                    // stray "ghost" placeholder + caret near the field.
                    child: Stack(
                      children: [
                        if (_input.text.isEmpty)
                          IgnorePointer(
                            child: ExcludeSemantics(
                              child: Text(
                                _listening
                                    ? (_holdingMic
                                          ? 'Listening… speak in $_speakIn, '
                                                'let go to send'
                                          : 'Listening… speak in $_speakIn')
                                    : 'Type, paste, or hold the mic to speak…',
                                style: textStyle.copyWith(
                                  color: _listening ? TC.berry : TC.muted,
                                ),
                              ),
                            ),
                          ),
                        Semantics(
                          label: 'Your line',
                          child: TextField(
                            contextMenuBuilder: textMenu,
                            key: ValueKey('input$_redrawEpoch'),
                            controller: _input,
                            // Small, fixed margin: a big one re-scrolls the page
                            // on every selection change while holding to copy.
                            scrollPadding: EdgeInsets.fromLTRB(
                              20,
                              20,
                              20,
                              web ? 20 : 28,
                            ),
                            expands: true,
                            maxLines: null,
                            minLines: null,
                            textAlignVertical: TextAlignVertical.top,
                            cursorColor: TC.berry,
                            style: textStyle,
                            decoration: const InputDecoration.collapsed(
                              hintText: null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_input.text.length} characters',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 13, color: TC.muted),
                      ),
                    ),
                    if (FloatWindow.instance.supported)
                      IconButton(
                        onPressed: _floatWrite,
                        tooltip: 'Float on top',
                        iconSize: 18,
                        color: TC.muted,
                        icon: const Icon(
                          Icons.open_in_new_rounded,
                          semanticLabel: 'Float on top',
                        ),
                      ),
                    if (translate && web)
                      _speakInMenu()
                    else
                      Pressable(
                        onTap: _clear,
                        label: 'Clear',
                        radius: 12,
                        lift: false,
                        child: Container(
                          height: 44,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          alignment: Alignment.center,
                          child: ExcludeSemantics(
                            child: Text(
                              'Clear',
                              style: inter(
                                size: 14,
                                weight: FontWeight.w500,
                                color: TC.muted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (web) ...[const SizedBox(width: 6), _micButton()],
                  ],
                ),
              ],
            ),
          ),
          if (checking) ScanLine(top: 44, travel: web ? 200 : 120),
        ],
      ),
    );
  }

  static Widget _flexOrFixed({
    required bool fill,
    required double height,
    required Widget child,
  }) => fill ? Expanded(child: child) : SizedBox(height: height, child: child);

  /// Mic: hold to talk (or tap). Soft berry circle; pulses while listening.
  Widget _micButton() => Tooltip(
    message: _listening
        ? (_holdingMic ? 'Let go to send' : 'Tap to stop and send')
        : 'Hold to talk, or tap',
    triggerMode: TooltipTriggerMode.manual, // no popup while holding
    child: Semantics(
      button: true,
      toggled: _listening,
      label: _listening ? 'Stop listening' : 'Speak',
      onTap: () {
        _tapMode = true; // screen readers: tap to start, tap to stop
        _toggleVoice();
      },
      child: Listener(
        onPointerDown: (_) => _micDown(),
        onPointerUp: (_) => _micUp(),
        onPointerCancel: (_) => _micUp(),
        child: _listening
            ? const _MicPulse()
            : AnimatedOpacity(
                opacity: _voiceStarting ? 0.5 : 1, // starting up
                duration: const Duration(milliseconds: 150),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: TC.card,
                    border: Border.all(color: TC.line),
                  ),
                  child: Icon(Icons.mic_none_rounded, size: 20, color: TC.ink),
                ),
              ),
      ),
    ),
  );

  /// Which language you'll speak ("English ▾"), shown in Translate.
  Widget _speakInMenu() => PopupMenuButton<String>(
    tooltip: 'Language you speak',
    initialValue: _speakIn,
    enabled: !_listening,
    color: TC.card,
    elevation: 12,
    shadowColor: Colors.black26,
    position: PopupMenuPosition.under,
    offset: const Offset(0, 6),
    constraints: const BoxConstraints(minWidth: 190),
    menuPadding: const EdgeInsets.symmetric(vertical: 6),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: TC.line),
    ),
    onSelected: (l) => setState(() => _speakIn = l),
    itemBuilder: (_) => [
      PopupMenuItem<String>(
        enabled: false,
        height: 30,
        child: Text('I will speak in', style: capsLabel()),
      ),
      for (final l in speechLanguages.keys)
        PopupMenuItem<String>(
          value: l,
          height: 42,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l,
                  style: inter(
                    size: 14,
                    weight: l == _speakIn ? FontWeight.w800 : FontWeight.w500,
                    color: l == _speakIn ? TC.berryD : TC.ink,
                  ),
                ),
              ),
              if (l == _speakIn)
                Icon(Icons.check_rounded, size: 18, color: TC.berryD),
            ],
          ),
        ),
    ],
    child: Container(
      height: 44,
      padding: const EdgeInsets.only(left: 14, right: 9),
      decoration: BoxDecoration(
        color: TC.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: TC.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _speakIn,
            style: inter(size: 13, weight: FontWeight.w500, color: TC.ink),
          ),
          const SizedBox(width: 2),
          Icon(Icons.expand_more_rounded, size: 18, color: TC.muted),
        ],
      ),
    ),
  );

  Widget _actionRow({required bool web}) {
    final checking = _phase == Phase.checking;
    final translate = _mode == Mode.translate;
    final h = web ? 48.0 : 50.0;
    final primary = PillButton(
      label: checking
          ? (translate ? 'Translating…' : 'Checking…')
          : (translate ? 'Translate' : 'Correct'),
      icon: translate ? Icons.language_rounded : Icons.check_rounded,
      busy: checking,
      onTap: _run,
      height: h,
    );
    if (translate && web) return primary; // the hint panel has the tip
    if (translate) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Tip: choose English and type one word to get its meaning.',
            textAlign: TextAlign.center,
            style: inter(size: 13, height: 1.4, color: TC.muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _micButton(),
              const SizedBox(width: 10),
              _speakInMenu(),
              const SizedBox(width: 10),
              Expanded(child: primary),
            ],
          ),
        ],
      );
    }
    // Phones: mic, Tone, then Correct (a little wider).
    return Row(
      children: [
        if (!web) ...[_micButton(), const SizedBox(width: 10)],
        Expanded(
          flex: 10,
          child: Semantics(
            selected: _toneOpen,
            child: PillButton(
              label: 'Tone',
              icon: Icons.auto_awesome_outlined,
              style: PillStyle.outline,
              onTap: _openTone,
              height: h,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(flex: 13, child: primary),
      ],
    );
  }

  // ---------------------------------------------------------------- results

  /// Whether there's nothing to show yet.
  bool get _hinting => _phase == Phase.idle && _error == null && !_toneOpen;

  List<Widget> _results({required bool web, double gap = 0}) {
    final translate = _mode == Mode.translate;
    final out = <Widget>[];
    void add(Widget w) {
      if (out.isNotEmpty && gap > 0) out.add(SizedBox(height: gap));
      out.add(w);
    }

    if (_error != null) add(_errorCard());
    // Phone: no idle hint or "Reading…" line; the button and the scan line
    // on the text box already show what is happening.
    if (web && _hinting) add(_hint());
    if (web && _phase == Phase.checking) add(_status(web: web));
    // On phones the finished card lives in the text box's slot instead.
    if (web && _phase == Phase.done && translate) {
      add(_translationCard(web: web));
    }
    if (web && _phase == Phase.done && !translate) {
      add(_correctedCard(web: web));
    }
    if (web && _toneOpen) {
      add(
        Rise(
          child: PanelCard(
            padding: const EdgeInsets.all(20),
            child: _tonePanel(web: true),
          ),
        ),
      );
    }
    return out;
  }

  Widget _errorCard() => Rise(
    key: ValueKey('err$_error'),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TC.rose,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 20, color: TC.roseD),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _error!,
              style: inter(size: 14, height: 1.5, color: TC.roseD),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _hint() {
    final translate = _mode == Mode.translate;
    return CustomPaint(
      painter: DashPainter(TC.veil2, radius: 24),
      child: Container(
        constraints: const BoxConstraints(minHeight: 240),
        padding: const EdgeInsets.all(16),
        alignment: Alignment.center,
        child: EmptyState(
          title: translate ? 'Say it in another language' : 'Your result',
          text: translate
              ? 'Pick a language and press Translate. Tip: choose English and '
                    'type one word to get its meaning.'
              : 'Press Correct to fix the grammar, or Tone to rewrite it in '
                    'the style you need.',
          prop: Prop.pencil,
          color: translate ? 'sky' : 'lilac',
          size: 150,
        ),
      ),
    );
  }

  Widget _status({required bool web}) {
    return Rise(
      child: Semantics(
        liveRegion: true,
        child: PanelCard(
          padding: EdgeInsets.zero,
          child: SizedBox(
            height: 120,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const PulseDot(),
                const SizedBox(width: 12),
                Text(
                  _mode == Mode.translate
                      ? 'Translating your sentence…'
                      : 'Reading your sentence…',
                  style: inter(size: 15, color: TC.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Card header: CAPS LABEL, a pill, and "Save to notes" on the right.
  Widget _cardHeader(String label, Widget pill, List<Widget> save) => Row(
    children: [
      Text(label, style: capsLabel()),
      const SizedBox(width: 8),
      pill,
      ...save,
    ],
  );

  Widget _correctedCard({required bool web}) {
    final style = inter(size: web ? 17 : 16, height: 1.7);
    final fx = style.copyWith(color: TC.mintD);
    final spans = <InlineSpan>[];
    var k = 0;

    Widget chip(String t, int i) => Pop(
      delay: Duration(milliseconds: 150 + i * 90),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
        decoration: BoxDecoration(
          color: TC.mint,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Text(t, style: fx),
      ),
    );

    for (final s in _segs) {
      if (!s.changed) {
        spans.add(TextSpan(text: s.text));
        continue;
      }
      final i = k++;
      if (s.text.length <= 24) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: chip(s.text, i),
          ),
        );
      } else {
        // Long changes: highlight word by word so lines can still wrap.
        for (final part in RegExp(r'\s+|\S+').allMatches(s.text)) {
          final w = part.group(0)!;
          spans.add(
            w.trim().isEmpty
                ? TextSpan(text: w)
                : WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: chip(w, i),
                  ),
          );
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Rise(
          key: ValueKey('corr$_req'),
          child: PanelCard(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _cardHeader(
                  'Corrected',
                  Pill(
                    _fixes == 0
                        ? 'Looks good'
                        : (_fixes == 1 ? '1 fix' : '$_fixes fixes'),
                  ),
                  _saveButton(
                    title: 'Correction',
                    result: _corrected,
                    source: 'correct',
                  ),
                ),
                const SizedBox(height: 12),
                SelectionArea(
                  contextMenuBuilder: areaMenu,
                  child: Text.rich(
                    TextSpan(children: spans),
                    style: style,
                    semanticsLabel: _corrected,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: CopyButton(
                        label: 'Copy',
                        copied: _copied['fix'] == true,
                        onTap: () => _copy('fix', _corrected),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GhostButton(
                        label: 'Apply to text',
                        onTap: _applyFix,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (_suggestion.isNotEmpty) ...[
          const SizedBox(height: 16),
          Rise(
            key: ValueKey('better$_req'),
            delay: const Duration(milliseconds: 120),
            child: _suggestionBox(web: web),
          ),
        ],
      ],
    );
  }

  /// "Better way to say it": a more natural version than the plain fix,
  /// on its own butter card with Use and Copy buttons.
  Widget _suggestionBox({required bool web}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: TC.card,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: TC.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.auto_awesome_outlined, size: 15, color: TC.muted),
            const SizedBox(width: 6),
            Text('Better way to say it', style: capsLabel()),
          ],
        ),
        const SizedBox(height: 10),
        SelectionArea(
          contextMenuBuilder: areaMenu,
          child: Text(
            _suggestion,
            style: inter(size: web ? 16 : 15, height: 1.6),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              flex: 14,
              child: PillButton(
                label: 'Use this version',
                style: PillStyle.ink,
                height: 46,
                onTap: () => _input.text = _suggestion,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 10,
              child: CopyButton(
                label: 'Copy',
                copied: _copied['better'] == true,
                onTap: () => _copy('better', _suggestion),
                height: 46,
                plain: true,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  /// "Save to notes" for the right end of a result card's header. Nothing
  /// without a backend.
  List<Widget> _saveButton({
    required String title,
    required String result,
    required String source,
  }) {
    if (widget.api == null) return const [Spacer()];
    final key = _noteKey(source, _input.text.trim(), result);
    final state = _savedNotes[key]; // null: not saved, false: saving
    final saved = state == true;
    return [
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: Pressable(
            onTap: state == null
                ? () =>
                      _saveToNote(title: title, result: result, source: source)
                : null,
            label: saved ? 'Saved to notes' : 'Save to notes',
            radius: 12,
            lift: false,
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (state == false)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: TC.berryD,
                        ),
                      )
                    else
                      Icon(
                        saved ? Icons.bookmark_rounded : Icons.bookmark_outline,
                        size: 16,
                        color: TC.berryD,
                      ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        saved ? 'Saved' : 'Save to notes',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(
                          size: 13,
                          weight: FontWeight.w800,
                          color: TC.berryD,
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
    ];
  }

  Widget _translationCard({required bool web}) {
    final english = _translatedLang == 'English' ? _english : null;
    if (english != null && english.isDefinition) {
      return _definitionCard(english, web: web);
    }
    final rtl = _isRtl(_translatedLang);
    final label = english?.kind == 'explanation' ? 'Meaning' : 'Translation';
    final typeOut = _typedSeq != _trSeq;
    _typedSeq = _trSeq;
    return Rise(
      key: ValueKey('tr$_req'),
      child: PanelCard(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _cardHeader(
              label,
              Pill(
                english?.kind == 'explanation'
                    ? 'Simple English'
                    : _translatedLang,
                color: TC.peach,
                textColor: TC.peachD,
              ),
              _saveButton(
                title: english?.kind == 'explanation'
                    ? 'Meaning'
                    : '$_translatedLang translation',
                result: _translation,
                source: 'translate',
              ),
            ),
            const SizedBox(height: 12),
            Typewriter(
              text: english?.text ?? _translation,
              style: inter(size: rtl ? 18 : 17, height: 1.8),
              caretColor: TC.berry,
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              animate: typeOut,
            ),
            const SizedBox(height: 12),
            CopyButton(
              label: english?.kind == 'explanation'
                  ? 'Copy'
                  : 'Copy translation',
              copied: _copied['trans'] == true,
              onTap: () => _copy('trans', _translation),
            ),
          ],
        ),
      ),
    );
  }

  /// Look up another word (e.g. a tapped synonym) in English mode.
  void _lookUp(String word) {
    _input.text = word;
    _run();
  }

  Widget _definitionCard(EnglishResult r, {required bool web}) {
    return Rise(
      key: ValueKey('def$_req'),
      child: PanelCard(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: SelectionArea(
          contextMenuBuilder: areaMenu,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _cardHeader(
                'Definition',
                Pill('Dictionary', color: TC.peach, textColor: TC.peachD),
                _saveButton(
                  title: 'Definition: ${r.word}',
                  result: r.toPlainText(),
                  source: 'translate',
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(r.word, style: grotesk(size: 30, spacing: -0.5)),
                  if (r.phonetic.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        r.phonetic,
                        style: inter(size: 15, color: TC.muted),
                      ),
                    ),
                ],
              ),
              if (r.text.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(r.text, style: inter(size: 15, height: 1.5)),
              ],
              for (final (i, m) in r.meanings.indexed) ...[
                const SizedBox(height: 14),
                Pop(
                  delay: Duration(milliseconds: 150 + i * 90),
                  child: Text(
                    m.partOfSpeech,
                    style: inter(
                      size: 12,
                      weight: FontWeight.w800,
                      color: TC.peachD,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  r.meanings.length > 1
                      ? '${i + 1}. ${m.definition}'
                      : m.definition,
                  style: inter(size: 15, height: 1.55),
                ),
                if (m.example.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    '“${m.example}”',
                    style: inter(size: 14, height: 1.5, color: TC.muted),
                  ),
                ],
              ],
              if (r.synonyms.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Synonyms', style: capsLabel()),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in r.synonyms)
                      ChoiceChipButton(
                        label: s,
                        selected: false,
                        onTap: () => _lookUp(s),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              CopyButton(
                label: 'Copy definition',
                copied: _copied['trans'] == true,
                onTap: () => _copy('trans', r.toPlainText()),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ tone

  Widget _tonePanel({required bool web}) {
    final text = _input.text.trim();
    final key = _toneKey(_tone, text);
    final result = _toneCache[key];
    final loading = _toneLoading.contains(key);
    final error = _toneErrors[key];

    Widget preview;
    if (text.isEmpty) {
      preview = Text(
        'Write a line first, then pick a tone.',
        style: inter(size: 16, height: 1.6, color: TC.muted),
      );
    } else if (_noKey) {
      preview = Text(
        _noKeyMessage,
        style: inter(size: 14, height: 1.5, color: TC.roseD),
      );
    } else if (result != null) {
      preview = Typewriter(
        text: result,
        style: inter(size: 16, height: 1.6),
        caretColor: TC.butterD,
      );
    } else if (loading) {
      preview = Row(
        children: [
          PulseDot(color: TC.butterD),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              'Rewriting in a ${_tone.toLowerCase()} tone…',
              style: inter(size: 14, color: TC.muted),
            ),
          ),
        ],
      );
    } else if (error != null) {
      preview = Text(
        '$error Tap a tone to try again.',
        style: inter(size: 14, height: 1.5, color: TC.roseD),
      );
    } else {
      preview = Text(
        'Pick a tone to rewrite your line.',
        style: inter(size: 16, height: 1.6, color: TC.muted),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Semantics(
                header: true,
                child: Text(
                  'How should it sound?',
                  style: grotesk(size: 20, spacing: -0.3),
                ),
              ),
            ),
            DotButton(
              icon: Icons.close_rounded,
              label: 'Close tone suggestions',
              onTap: _closeTone,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final t in tones) _toneRow(t)],
        ),
        const SizedBox(height: 12),
        Container(
          constraints: BoxConstraints(minHeight: web ? 120 : 132),
          padding: const EdgeInsets.only(top: 14),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: TC.line)),
          ),
          child: Semantics(
            liveRegion: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_tone, style: capsLabel()),
                const SizedBox(height: 8),
                preview,
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              flex: 10,
              child: Opacity(
                opacity: result != null ? 1 : .45,
                child: PillButton(
                  label: _copied['tone'] == true ? 'Copied' : 'Copy',
                  icon: _copied['tone'] == true
                      ? Icons.check_rounded
                      : Icons.copy_rounded,
                  style: PillStyle.outline,
                  height: 52,
                  onTap: result != null ? () => _copy('tone', result) : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 16,
              child: PillButton(
                label: 'Use this version',
                height: 52,
                enabled: result != null,
                onTap: _useTone,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// One tone in the list: its name, what it is for, and a check when on.
  Widget _toneRow(Tone t) {
    final on = t.name == _tone;
    final guide = t.guide.endsWith('.')
        ? t.guide.substring(0, t.guide.length - 1)
        : t.guide;
    return Semantics(
      selected: on,
      child: Pressable(
        onTap: () => _pickTone(t.name),
        label: t.name,
        radius: 18,
        lift: false,
        pressScale: 0.98,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: on ? TC.track : Colors.transparent,
            borderRadius: BorderRadius.circular(18),
          ),
          child: ExcludeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.name,
                        style: inter(size: 15, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        guide.isEmpty
                            ? ''
                            : guide[0].toUpperCase() + guide.substring(1),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 13, color: TC.muted),
                      ),
                    ],
                  ),
                ),
                if (on) Icon(Icons.check_rounded, size: 18, color: TC.ink),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _toneSheet(BoxConstraints c) => [
    Positioned.fill(
      child: IgnorePointer(
        ignoring: !_toneOpen,
        child: AnimatedOpacity(
          opacity: _toneOpen ? 1 : 0,
          duration: const Duration(milliseconds: 400),
          child: Semantics(
            button: true,
            label: 'Close tone suggestions',
            child: GestureDetector(
              onTap: _closeTone,
              child: ColoredBox(color: TC.backdrop),
            ),
          ),
        ),
      ),
    ),
    Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: !_toneOpen,
        child: ExcludeFocus(
          excluding: !_toneOpen,
          child: AnimatedSlide(
            offset: _toneOpen ? Offset.zero : const Offset(0, 1.05),
            duration: const Duration(milliseconds: 500),
            curve: easeOutSoft,
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 560,
                  maxHeight: c.maxHeight * 0.88,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: TC.card,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(28),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: TC.line,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _tonePanel(web: false),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  ];

  // --------------------------------------------------------------- history

  /// History pill colours: tone rewrites butter, corrections mint, the rest
  /// (translations, definitions, meanings) peach.
  (Color, Color) _kindColors(String kind) {
    if (tones.any((t) => t.name == kind)) return (TC.butter, TC.butterD);
    if (kind == 'Corrected') return (TC.mint, TC.mintD);
    return (TC.peach, TC.peachD);
  }

  Widget _historyPanel({required bool web}) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              RoundIconButton(
                icon: web ? Icons.close_rounded : Icons.chevron_left_rounded,
                label: web ? 'Close history' : 'Back',
                onTap: () => setState(() => _histOpen = false),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'History',
                    style: grotesk(size: 22, spacing: -0.4),
                  ),
                ),
              ),
              if (_history.isNotEmpty)
                Pressable(
                  onTap: () =>
                      _removeHistory(_history.map((h) => h.id).toList()),
                  label: 'Delete all',
                  radius: 22,
                  child: Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: TC.rose,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 15,
                            color: TC.roseD,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Delete all',
                            style: inter(
                              size: 13,
                              weight: FontWeight.w800,
                              color: TC.roseD,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'History is kept for 30 days, then deleted.',
            style: inter(size: 13, color: TC.muted),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: _history.isEmpty
                ? const Center(
                    child: SingleChildScrollView(
                      child: EmptyState(
                        title: 'Nothing here yet',
                        text:
                            'Lines you correct, translate or rewrite are '
                            'saved here for 30 days.',
                        prop: Prop.pencil,
                      ),
                    ),
                  )
                : ListView(
                    children: [for (final h in _history) _historyTile(h)],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _historyTile(HistoryEntry h) {
    final gone = _removing.contains(h.id);
    final (bg, fg) = _kindColors(h.kind);
    return AnimatedOpacity(
      key: ValueKey(h.id),
      opacity: gone ? 0 : 1,
      duration: const Duration(milliseconds: 250),
      child: AnimatedSlide(
        offset: gone ? const Offset(0.15, 0) : Offset.zero,
        duration: const Duration(milliseconds: 300),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 350),
          alignment: Alignment.topCenter,
          child: gone
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Rise(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: TC.card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: TC.line),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Pressable(
                              onTap: () => _restore(h),
                              label: 'Use this line again',
                              whole: false,
                              radius: 16,
                              lift: false,
                              pressScale: 0.98,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Pill(h.kind, color: bg, textColor: fg),
                                        const SizedBox(width: 8),
                                        Text(
                                          _when(h.at),
                                          style: inter(
                                            size: 12,
                                            color: TC.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      width: double.infinity,
                                      child: Text(
                                        h.after,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textDirection: _isRtl(h.kind)
                                            ? TextDirection.rtl
                                            : null,
                                        style: inter(size: 15, height: 1.5),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'From: ${h.before}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: inter(size: 13, color: TC.muted),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          RoundIconButton(
                            icon: Icons.delete_outline_rounded,
                            label: 'Delete this entry',
                            onTap: () => _removeHistory([h.id]),
                            filled: false,
                            border: false,
                            color: TC.roseD,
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

  Widget _mobileHistory() => Positioned.fill(
    child: IgnorePointer(
      ignoring: !_histOpen,
      child: ExcludeFocus(
        excluding: !_histOpen,
        child: ExcludeSemantics(
          excluding: !_histOpen,
          child: AnimatedSlide(
            offset: _histOpen ? Offset.zero : const Offset(1, 0),
            duration: const Duration(milliseconds: 500),
            curve: easeOutSoft,
            child: ColoredBox(
              color: TC.bg,
              child: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: _historyPanel(web: false),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  List<Widget> _webHistory(BoxConstraints c) => [
    Positioned.fill(
      child: IgnorePointer(
        ignoring: !_histOpen,
        child: AnimatedOpacity(
          opacity: _histOpen ? 1 : 0,
          duration: const Duration(milliseconds: 400),
          child: Semantics(
            button: true,
            label: 'Close history',
            child: GestureDetector(
              onTap: () => setState(() => _histOpen = false),
              child: ColoredBox(color: TC.backdrop),
            ),
          ),
        ),
      ),
    ),
    Positioned(
      top: 0,
      bottom: 0,
      right: 0,
      width: math.min(440, c.maxWidth),
      child: IgnorePointer(
        ignoring: !_histOpen,
        child: ExcludeFocus(
          excluding: !_histOpen,
          child: ExcludeSemantics(
            excluding: !_histOpen,
            child: AnimatedSlide(
              offset: _histOpen ? Offset.zero : const Offset(1.05, 0),
              duration: const Duration(milliseconds: 500),
              curve: easeOutSoft,
              child: Container(
                decoration: BoxDecoration(
                  color: TC.bg,
                  border: Border(left: BorderSide(color: TC.line)),
                ),
                child: _historyPanel(web: true),
              ),
            ),
          ),
        ),
      ),
    ),
  ];
}

/// Mic while listening: berry circle with a ring that keeps pulsing out.
class _MicPulse extends StatefulWidget {
  const _MicPulse();

  @override
  State<_MicPulse> createState() => _MicPulseState();
}

class _MicPulseState extends State<_MicPulse>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 44,
    height: 44,
    child: AnimatedBuilder(
      animation: _c,
      builder: (context, child) => Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Transform.scale(
              scale: 1 + 0.6 * _c.value,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: TC.berry.withValues(alpha: 0.35 * (1 - _c.value)),
                ),
              ),
            ),
          ),
          Positioned.fill(child: child!),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(shape: BoxShape.circle, color: TC.berry),
        child: Icon(Icons.stop_rounded, size: 20, color: TC.onBerry),
      ),
    ),
  );
}

/// One horizontally scrollable row of language chips. Works with touch,
/// mouse drag, trackpad and the mouse wheel; edges fade to hint at more.
class _LangStrip extends StatefulWidget {
  const _LangStrip({required this.selected, required this.onPick});
  final String selected;
  final ValueChanged<String> onPick;

  @override
  State<_LangStrip> createState() => _LangStripState();
}

class _LangStripState extends State<_LangStrip> {
  final _scroll = ScrollController();
  bool _fadeLeft = false, _fadeRight = false;

  /// Fade an edge only while more chips are hidden past it.
  bool _updateFades(ScrollMetrics m) {
    final left = m.pixels > m.minScrollExtent + 1;
    final right = m.pixels < m.maxScrollExtent - 1;
    if (left != _fadeLeft || right != _fadeRight) {
      setState(() {
        _fadeLeft = left;
        _fadeRight = right;
      });
    }
    return false;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const fade = 32.0;
    return SizedBox(
      height: 44,
      child: ShaderMask(
        shaderCallback: (rect) {
          final f = (fade / rect.width).clamp(0.0, 0.5);
          return LinearGradient(
            colors: [
              _fadeLeft ? Colors.transparent : Colors.white,
              Colors.white,
              Colors.white,
              _fadeRight ? Colors.transparent : Colors.white,
            ],
            stops: [0, f, 1 - f, 1],
          ).createShader(rect);
        },
        blendMode: BlendMode.dstIn,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _updateFades(n.metrics),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) => _updateFades(n.metrics),
            child: _strip(context),
          ),
        ),
      ),
    );
  }

  Widget _strip(BuildContext context) {
    return Listener(
      // Turn vertical mouse-wheel scrolling into sideways scrolling.
      onPointerSignal: (e) {
        if (e is PointerScrollEvent && _scroll.hasClients) {
          final pos = _scroll.position;
          final delta = e.scrollDelta.dy != 0
              ? e.scrollDelta.dy
              : e.scrollDelta.dx;
          _scroll.jumpTo(
            (pos.pixels + delta).clamp(
              pos.minScrollExtent,
              pos.maxScrollExtent,
            ),
          );
        }
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(
          scrollbars: false,
          dragDevices: PointerDeviceKind.values.toSet(),
        ),
        child: ListView.separated(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          itemCount: languages.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final l = languages[i];
            return ChoiceChipButton(
              label: l.name,
              selected: l.name == widget.selected,
              onTap: () => widget.onPick(l.name),
              activeColor: TC.peach,
              activeText: TC.peachD,
            );
          },
        ),
      ),
    );
  }
}

/// Two cards side by side that follow the finger: drag sideways and both
/// slide (the one leaving shrinks and dims a little), let go and a spring
/// carries on with the finger's speed to the nearer card, or the one the
/// flick points to. Dragging past either end rubber-bands.
///
/// While settled only the shown card is built, so the hidden text box can't
/// hold focus or be read out.
class _SwipePager extends StatefulWidget {
  const _SwipePager({
    required this.controller,
    required this.first,
    required this.second,
    required this.page,
    required this.onSwipe,
    required this.peek,
  });

  /// 0 = first card, 1 = second; values in between while moving.
  final AnimationController controller;
  final Widget first;

  /// Null when there is nothing to swipe to.
  final Widget? second;
  final int page;
  final ValueChanged<int> onSwipe;

  /// Bumped to nudge toward the first card and back, hinting at the swipe.
  final int peek;

  @override
  State<_SwipePager> createState() => _SwipePagerState();
}

class _SwipePagerState extends State<_SwipePager> {
  static const _gap = 28.0; // keeps the hidden card out of the side margin
  static final _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: 0.86,
  );

  AnimationController get _c => widget.controller;
  late int _target = widget.page;
  // The last result card, kept while it slides away after being removed.
  late Widget? _second = widget.second;
  bool _dragging = false;
  double _width = 1;
  Timer? _peekTimer;

  @override
  void initState() {
    super.initState();
    // Built straight onto the result (e.g. after a resize): match the
    // indicator, after this frame so it isn't rebuilt mid-build.
    if (_c.value != _target) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_dragging) _c.value = _target.toDouble();
      });
    }
  }

  @override
  void didUpdateWidget(_SwipePager old) {
    super.didUpdateWidget(old);
    if (widget.second != null) _second = widget.second;
    final page = widget.second == null ? 0 : widget.page;
    if (page != _target && !_dragging) _springTo(page);
    if (widget.peek != old.peek) {
      _peekTimer?.cancel();
      _peekTimer = Timer(const Duration(milliseconds: 700), _doPeek);
    }
  }

  @override
  void dispose() {
    _peekTimer?.cancel();
    super.dispose();
  }

  void _springTo(int page, [double velocity = 0]) {
    _target = page;
    _c
        .animateWith(
          SpringSimulation(
            _spring,
            _c.value,
            page.toDouble(),
            velocity,
            tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
          ),
        )
        .whenCompleteOrCancel(_settled);
  }

  /// Rebuild once still, to drop the hidden card (or a removed result).
  void _settled() {
    if (!mounted || _dragging || _c.isAnimating) return;
    setState(() {
      if (widget.second == null && _target == 0) _second = null;
    });
  }

  void _doPeek() {
    if (!mounted || _dragging || _target != 1 || _second == null) return;
    _c
        .animateTo(
          0.9,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        )
        .then((_) {
          if (mounted && !_dragging && _target == 1) _springTo(1);
        });
  }

  void _dragStart(DragStartDetails d) {
    _peekTimer?.cancel();
    _c.stop();
    setState(() => _dragging = true);
  }

  void _dragUpdate(DragUpdateDetails d) {
    final delta = -(d.primaryDelta ?? 0) / _width;
    final v = _c.value;
    // Past either end the card only moves a third as far (rubber band).
    final outside = (v <= 0 && delta < 0) || (v >= 1 && delta > 0);
    _c.value = (v + (outside ? delta / 3 : delta)).clamp(-0.12, 1.12);
  }

  void _dragEnd(double velocityPx) {
    final v = -velocityPx / _width; // pages per second, + toward the result
    final page = v.abs() > 0.7 ? (v > 0 ? 1 : 0) : (_c.value > 0.5 ? 1 : 0);
    setState(() => _dragging = false);
    _springTo(page, v);
    if (page != widget.page) widget.onSwipe(page);
  }

  @override
  Widget build(BuildContext context) {
    final second = _second;
    final gestures = <Type, GestureRecognizerFactory>{
      if (second != null)
        _SwipeRecognizer:
            GestureRecognizerFactoryWithHandlers<_SwipeRecognizer>(
              () => _SwipeRecognizer(debugOwner: this),
              (r) => r
                ..onStart = _dragStart
                ..onUpdate = _dragUpdate
                ..onEnd = ((d) => _dragEnd(d.primaryVelocity ?? 0))
                ..onCancel = (() => _dragEnd(0)),
            ),
    };
    return LayoutBuilder(
      builder: (context, c) {
        _width = math.max(c.maxWidth, 1);
        final span = c.maxWidth + _gap;
        return RawGestureDetector(
          gestures: gestures,
          behavior: HitTestBehavior.translucent,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final moving = _dragging || _c.isAnimating;
              final t = moving ? _c.value : _target.toDouble();
              final p = t.clamp(0.0, 1.0);
              Widget card(String key, Widget child, double dx, double away) =>
                  KeyedSubtree(
                    key: ValueKey(key),
                    child: Transform.translate(
                      offset: Offset(dx, 0),
                      child: Transform.scale(
                        scale: 1 - 0.06 * away,
                        child: Opacity(opacity: 1 - 0.5 * away, child: child),
                      ),
                    ),
                  );
              return Stack(
                fit: StackFit.passthrough,
                alignment: Alignment.topCenter,
                clipBehavior: Clip.none,
                children: [
                  if (second == null || moving || _target == 0)
                    card('page-text', widget.first, -t * span, p),
                  if (second != null && (moving || _target == 1))
                    card('page-result', second, (1 - t) * span, 1 - p),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// Horizontal drag that claims the gesture after a short, clearly sideways
/// move, before the text box / selectable text under it can take it for
/// text selection. Mostly-vertical moves are left to the page scroll. Touch
/// and pen only: a mouse drag still selects text (the indicator is clickable).
class _SwipeRecognizer extends HorizontalDragGestureRecognizer {
  _SwipeRecognizer({super.debugOwner})
    : super(
        supportedDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.unknown,
        },
      );

  Offset _down = Offset.zero;
  double _dy = 0;
  Duration _downAt = Duration.zero;
  Duration _held = Duration.zero;

  /// A finger held this long before moving is selecting text, not swiping.
  static const _holdLimit = Duration(milliseconds: 250);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _down = event.position;
    _dy = 0;
    _downAt = event.timeStamp;
    _held = Duration.zero;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _dy = (event.position - _down).dy;
      _held = event.timeStamp - _downAt;
    }
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    if (_held >= _holdLimit) return false; // a hold: leave it to selection
    final dx = globalDistanceMoved.abs();
    return dx > 6 && dx > _dy.abs() * 1.3;
  }
}

/// Asks for a new username and saves it. Owns its text controller so it
/// lives as long as the dialog (incl. closing). Pops the saved [Profile].
class _UsernameDialog extends StatefulWidget {
  const _UsernameDialog({required this.api, this.current});

  final ApiClient api;
  final String? current;

  @override
  State<_UsernameDialog> createState() => _UsernameDialogState();
}

class _UsernameDialogState extends State<_UsernameDialog> {
  late final _text = TextEditingController(text: widget.current);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _text.text.trim();
    if (_busy) return;
    if (!RegExp(r'^[a-zA-Z0-9_.]{3,20}$').hasMatch(name)) {
      setState(() => _error = 'Use 3-20 letters, numbers, _ or .');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await widget.api.setUsername(name);
      if (mounted) Navigator.pop(context, p);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Username', style: grotesk(size: 20)),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: 'New username',
          child: TextField(
            contextMenuBuilder: textMenu,
            controller: _text,
            autofocus: true,
            maxLength: 20,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_.]')),
            ],
            onSubmitted: (_) => _save(),
            style: inter(size: 16),
            cursorColor: TC.berry,
            decoration: const InputDecoration(counterText: ''),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _error ?? 'Shown on your Feed posts. 3-20 letters, numbers, _ or .',
          style: inter(size: 13, color: _error != null ? TC.roseD : TC.muted),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text('Cancel', style: inter(color: TC.muted)),
      ),
      TextButton(
        onPressed: _busy ? null : _save,
        child: Text(
          _busy ? 'Saving…' : 'Save',
          style: inter(weight: FontWeight.w800, color: TC.berryD),
        ),
      ),
    ],
  );
}
