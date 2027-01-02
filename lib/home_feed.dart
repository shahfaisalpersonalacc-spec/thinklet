import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'float_views.dart';
import 'float_window.dart';
import 'notes/note_float.dart';
import 'notes/note.dart' show ago;
import 'phone_text.dart';
import 'planner/art.dart';
import 'planner/page.dart' show FillScroll;
import 'planner/ui.dart' show EmptyState, FillColumn;
import 'theme.dart';
import 'post_body.dart';
import 'widgets/common.dart';

/// The Home tab: a wall where every signed-in user can share a text message.
/// Newest first; new posts arrive live (see [liveRefresh]). Older posts load
/// as you scroll; the server keeps the last 30 days.
class HomeFeed extends StatefulWidget {
  const HomeFeed({
    super.key,
    required this.api,
    required this.onAuthExpired,
    this.onSavedToNotes,
    this.bottomInset = 0,
  });

  final ApiClient api;
  final VoidCallback onAuthExpired;

  /// A post was saved as a note (so the Notes tab can refresh).
  final VoidCallback? onSavedToNotes;

  /// Height of the floating tab bar the posts scroll behind; the last one
  /// can still be scrolled clear of it.
  final double bottomInset;

  @override
  State<HomeFeed> createState() => HomeFeedState();
}

class HomeFeedState extends State<HomeFeed> {
  static const maxLength = 5000; // room for code and curl commands

  /// Code mode: a message box plus a monospace code box; the code is posted
  /// as a code block under the message.
  bool _codeMode = false;
  static const pageSize = 50; // the server's page size

  final _text = TextEditingController();
  final _code = TextEditingController();
  final _scroll = ScrollController();
  final _search = TextEditingController();
  String _query = ''; // the search the wall is showing
  Timer? _searchDebounce;
  // Keyboard: Enter posts from the message box (Shift+Enter = new line);
  // in the code box Enter is a new line and Ctrl/Cmd+Enter posts.
  late final _textFocus = FocusNode(
    onKeyEvent: (_, e) => _enterKey(e, code: false),
  );
  late final _codeFocus = FocusNode(
    onKeyEvent: (_, e) => _enterKey(e, code: true),
  );
  List<Post> _posts = const [];
  final _saved = <String>{}; // posts saved to notes this session
  final _saving = <String>{};
  bool _loading = true;
  bool _posting = false;
  bool _more = false; // a full page came back: there may be older posts
  bool _loadingMore = false;
  String? _error; // loading the wall failed
  String? _postError; // sharing failed
  String? _copied; // id of the post just copied
  Timer? _copyTimer, _liveDebounce;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
    _text.addListener(_checkMention);
    _code.addListener(() => setState(() {}));
    _scroll.addListener(_maybeLoadMore);
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _code.dispose();
    _scroll.dispose();
    _search.dispose();
    _searchDebounce?.cancel();
    _textFocus.dispose();
    _codeFocus.dispose();
    _copyTimer?.cancel();
    _liveDebounce?.cancel();
    _mentionTimer?.cancel();
    super.dispose();
  }

  /// Live sync: someone posted or deleted. A burst becomes one reload.
  void liveRefresh() {
    _liveDebounce?.cancel();
    _liveDebounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _load();
    });
  }

  Future<T?> _guard<T>(
    Future<T> Function() call, {
    bool forPost = false,
  }) async {
    try {
      return await call();
    } on AuthExpired {
      widget.onAuthExpired();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => forPost ? _postError = e.message : _error = e.message);
      }
    }
    return null;
  }

  /// Typing in the search box: search once the typing pauses.
  void _onSearch(String text) {
    setState(() {}); // show / hide the clear button
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      final query = text.trim();
      if (!mounted || query == _query) return;
      setState(() {
        _query = query;
        _posts = const [];
        _more = false;
        _loading = true;
        _error = null;
      });
      _load();
    });
  }

  Future<void> _load() async {
    final query = _query;
    final posts = await _guard(() => widget.api.posts(search: query));
    if (!mounted || query != _query) return; // a newer search replaced this one
    setState(() {
      _loading = false;
      if (posts != null) {
        _posts = posts;
        _more = posts.length >= pageSize;
        _error = null;
      }
    });
  }

  // ---------------------------------------------------------- @mentions

  /// Usernames matching the "@sa" being typed (empty: no list shown).
  List<String> _suggest = const [];
  String? _mentionQuery; // the text after @ that [_suggest] is for
  Timer? _mentionTimer;

  /// "@" + up to 20 username characters, right before the cursor, at the
  /// start of a word (so emails don't count).
  static final _typingMention = RegExp(r'(?:^|[^\w@.])@([A-Za-z0-9_.]{0,20})$');

  void _checkMention() {
    final sel = _text.selection;
    final at = sel.baseOffset;
    final m = sel.isCollapsed && at >= 0
        ? _typingMention.firstMatch(_text.text.substring(0, at))
        : null;
    final query = m?.group(1);
    if (query == _mentionQuery) return;
    _mentionQuery = query;
    _mentionTimer?.cancel();
    if (query == null) {
      if (_suggest.isNotEmpty) setState(() => _suggest = const []);
      return;
    }
    _mentionTimer = Timer(const Duration(milliseconds: 150), () async {
      List<String> names;
      try {
        names = await widget.api.searchUsers(query);
      } on ApiException {
        names = const [];
      }
      if (mounted && _mentionQuery == query) setState(() => _suggest = names);
    });
  }

  /// Replaces the "@sa" being typed with "@sara ".
  void _pickMention(String name) {
    final at = _text.selection.baseOffset;
    final query = _mentionQuery ?? '';
    final start = at - query.length - 1;
    if (start < 0) return;
    final text = _text.text.replaceRange(start, at, '@$name ');
    _mentionQuery = null;
    _mentionTimer?.cancel();
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + name.length + 2),
    );
    setState(() => _suggest = const []);
    _textFocus.requestFocus();
  }

  Widget _mentionList() => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: TC.track,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final name in _suggest)
          Pressable(
            onTap: () => _pickMention(name),
            label: 'Mention $name',
            radius: 14,
            lift: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: TC.berryT,
                      ),
                      child: Text(
                        name[0].toUpperCase(),
                        style: inter(
                          size: 12,
                          weight: FontWeight.w800,
                          color: TC.berryD,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '@$name',
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 14, weight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  KeyEventResult _enterKey(KeyEvent e, {required bool code}) {
    final enter =
        e.logicalKey == LogicalKeyboardKey.enter ||
        e.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || e is KeyUpEvent) return KeyEventResult.ignored;
    // The @ list is open: Enter picks the first name.
    if (!code &&
        _suggest.isNotEmpty &&
        !HardwareKeyboard.instance.isShiftPressed) {
      if (e is KeyDownEvent) _pickMention(_suggest.first);
      return KeyEventResult.handled;
    }
    final keys = HardwareKeyboard.instance;
    final send = code
        ? keys.isControlPressed || keys.isMetaPressed
        : !keys.isShiftPressed;
    if (!send) return KeyEventResult.ignored; // a new line
    if (e is KeyDownEvent) _share();
    return KeyEventResult.handled;
  }

  /// Infinite scroll: fetch older posts when near the bottom.
  void _maybeLoadMore() {
    if (_more && !_loadingMore && _scroll.position.extentAfter < 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _posts.isEmpty) return;
    setState(() => _loadingMore = true);
    final query = _query;
    final older = await _guard(
      () => widget.api.posts(before: _posts.last.at, search: query),
    );
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (query != _query) return; // the search changed meanwhile
      if (older != null) {
        _posts = [..._posts, ...older];
        _more = older.length >= pageSize;
      } else {
        _more = false; // failed: stop retrying on every scroll
      }
    });
  }

  /// What gets posted: the message, then (in Code mode) the code inside
  /// ``` fences, so it shows as a code block under the message.
  String get _outgoing {
    final message = _text.text.trim();
    final code = _codeMode
        ? _code.text.replaceFirst(RegExp(r'^(\s*\n)+'), '').trimRight()
        : '';
    if (code.isEmpty) return message;
    final block = code.contains('```') ? code : '```\n$code\n```';
    return message.isEmpty ? block : '$message\n\n$block';
  }

  Future<void> _share() async {
    final text = _outgoing;
    if (text.trim().isEmpty || _posting) return;
    if (text.length > maxLength) {
      setState(() => _postError = 'Too long: $maxLength characters at most.');
      return;
    }
    setState(() {
      _posting = true;
      _postError = null;
    });
    final post = await _guard(() => widget.api.createPost(text), forPost: true);
    if (!mounted) return;
    setState(() {
      _posting = false;
      if (post != null) {
        _posts = [post, ..._posts];
        _text.clear();
        _code.clear();
      }
    });
  }

  Future<void> _delete(Post p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete this post?', style: grotesk(size: 20)),
        content: Text(
          p.mine
              ? 'It will be removed for everyone.'
              : 'This is ${p.author}\'s post. It will be removed for everyone.',
          style: inter(size: 14, height: 1.5, color: TC.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text('Cancel', style: inter(color: TC.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Delete',
              style: inter(weight: FontWeight.w800, color: TC.roseD),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final before = _posts;
    setState(() => _posts = _posts.where((x) => x.id != p.id).toList());
    if (await _guard(() => widget.api.deletePost(p.id).then((_) => true)) ==
            null &&
        mounted) {
      setState(() => _posts = before); // put it back
    }
  }

  /// Saves a post as a note (tagged #home). It stays until the user deletes
  /// it, even after the post leaves the wall. Saving twice reuses the note.
  Future<void> _saveToNotes(Post p) async {
    if (_saving.contains(p.id) || _saved.contains(p.id)) return;
    setState(() => _saving.add(p.id));
    final note = await _guard(() async {
      var n = await widget.api.createNote({
        'title': 'Feed post by ${p.author}',
        'body': p.body,
        'tags': ['feed'],
        'source_key': 'post-${p.id}',
      });
      if (n.trashed) n = await widget.api.restoreNote(n.id); // saved before
      return n;
    });
    if (!mounted) return;
    setState(() {
      _saving.remove(p.id);
      if (note != null) _saved.add(p.id);
    });
    if (note != null) {
      widget.onSavedToNotes?.call();
      showMessage(context, 'Saved to Notes');
    }
  }

  void _copy(Post p) {
    Clipboard.setData(ClipboardData(text: p.body));
    setState(() => _copied = p.id);
    _copyTimer?.cancel();
    _copyTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = null);
    });
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (c.maxWidth < 940) return _wall(beside: false);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _wall(beside: true)),
          const SizedBox(width: 14),
          SizedBox(
            width: 380,
            child: FillScroll(
              bottom: 20,
              child: FillColumn(
                space: 14,
                children: [
                  Rise(child: _composer()),
                  _tips(),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  /// What the wall can do, under the share box on wide screens.
  Widget _tips() =>
      LayoutBuilder(builder: (_, c) => _tipsCard(tall: c.minHeight > 440));

  /// [tall]: with room for a big mascot under the tips.
  Widget _tipsCard({required bool tall}) {
    final tone = Pastel.of('lilac');
    Widget tips(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      decoration: BoxDecoration(
        color: tone.soft,
        borderRadius: BorderRadius.circular(24),
      ),
      child: FillColumn(
        children: [
          tips([
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Good to know',
                    style: grotesk(size: 17, color: Pastel.ink),
                  ),
                ),
                if (!tall) const Mascot(size: 64, prop: Prop.flag),
              ],
            ),
            for (final (icon, text) in const [
              (
                Icons.alternate_email_rounded,
                'Type @ to mention someone. They get a notification.',
              ),
              (
                Icons.code_rounded,
                'Turn on Code to share a snippet or a curl command.',
              ),
              (
                Icons.bookmark_add_outlined,
                'Posts go after 30 days. Save one to keep it in Notes.',
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 18, color: tone.deep),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        text,
                        style: inter(
                          size: 13.5,
                          height: 1.4,
                          color: tone.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ]),
          if (tall) const Center(child: Mascot(size: 190, prop: Prop.flag)),
        ],
      ),
    );
  }

  /// Under the last post: what's left of the page, so that one or two posts
  /// don't look lost.
  Widget _end() => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: CustomPaint(
      painter: DashPainter(TC.veil2, radius: 24),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Mascot(size: 130, prop: Prop.pencil, color: 'mint'),
            const SizedBox(height: 14),
            Text(
              'That\'s everything from the last 30 days.',
              textAlign: TextAlign.center,
              style: inter(size: 15, weight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Share something: a tip, a question or a bit of code.',
              textAlign: TextAlign.center,
              style: inter(size: 14, color: TC.muted),
            ),
          ],
        ),
      ),
    ),
  );

  /// The posts, newest first. [beside]: the share box has its own column.
  Widget _wall({required bool beside}) {
    final ends =
        beside &&
        _query.isEmpty &&
        _posts.isNotEmpty &&
        !_loading &&
        !_more &&
        !_loadingMore;
    return RefreshIndicator(
      color: TC.berry,
      onRefresh: _load,
      // No scrollbar on the wall (scrolling still works).
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // The search stays at the top.
            PinnedHeaderSliver(
              child: ColoredBox(
                color: TC.bg,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _searchBox(),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.only(
                bottom: ends ? 0 : 24 + widget.bottomInset,
              ),
              sliver: SliverList.list(
                children: [
                  // While searching, only the results show.
                  if (_query.isEmpty && !beside) ...[
                    Rise(child: _composer()),
                    const SizedBox(height: 14),
                  ],
                  if (_loading)
                    const SkeletonCards()
                  else if (_error != null && _posts.isEmpty)
                    _message(_error!, color: TC.roseD, retry: true)
                  else if (_posts.isEmpty)
                    _query.isEmpty
                        ? const EmptyState(
                            title: 'No posts yet',
                            text: 'Be the first to share something.',
                            prop: Prop.flag,
                            color: 'mint',
                          )
                        : EmptyState(
                            title: 'No posts match "$_query"',
                            text: 'Try another word, or a name.',
                            color: 'mint',
                          )
                  else ...[
                    for (final (i, p) in _posts.indexed)
                      Padding(
                        key: ValueKey(p.id),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Rise(
                          delay: Duration(milliseconds: 30 * (i < 6 ? i : 6)),
                          child: _postCard(p),
                        ),
                      ),
                    if (_more || _loadingMore)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(child: Loader()),
                      )
                    else if (!beside || _query.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _query.isEmpty
                              ? 'That\'s everything from the last 30 days.'
                              : 'No more matches in the last 30 days.',
                          textAlign: TextAlign.center,
                          style: inter(size: 13, color: TC.muted),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            if (ends) SliverFillRemaining(hasScrollBody: false, child: _end()),
          ],
        ),
      ),
    );
  }

  /// Keeps one post on top of other apps.
  Future<void> _float(Post p) async {
    final window = FloatWindow.instance;
    if (!window.ownPane) {
      return floatOnTop(
        context,
        title: p.author,
        builder: (_) => SingleChildScrollView(
          child: PostBody(p.body, collapsedLines: 1 << 20),
        ),
      );
    }
    NoteFloat.close(); // the browser has one floating window
    try {
      // Straight from the tap: nothing may be awaited before this.
      floatedPost = await window.openPane(
        FloatContent(
          kind: FloatKind.post,
          title: p.author,
          body: p.body,
          checklist: false,
          background: cssColor(TC.card),
          ink: cssColor(TC.ink),
          muted: cssColor(TC.muted),
        ),
        onEdit: (_, _) {},
        onClosed: () {},
      );
    } catch (_) {
      if (!mounted) return;
      showMessage(context, 'Could not open the floating window');
    }
  }

  Widget _searchBox() => PanelCard(
    padding: const EdgeInsets.only(left: 14, right: 4),
    child: SizedBox(
      height: 46,
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: TC.muted),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              label: 'Search posts',
              child: TextField(
                contextMenuBuilder: textMenu,
                controller: _search,
                onChanged: _onSearch,
                maxLength: 100,
                style: inter(size: 15),
                cursorColor: TC.berry,
                decoration: InputDecoration.collapsed(
                  hintText: 'Search posts or people',
                  hintStyle: inter(size: 15, color: TC.muted),
                ).copyWith(counterText: ''),
              ),
            ),
          ),
          if (_search.text.isNotEmpty)
            RoundIconButton(
              icon: Icons.close_rounded,
              label: 'Clear search',
              onTap: () {
                _search.clear();
                _onSearch('');
              },
            ),
        ],
      ),
    ),
  );

  Widget _message(String text, {Color? color, bool retry = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
    child: Column(
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: inter(size: 14, height: 1.5, color: color ?? TC.muted),
        ),
        if (retry) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: 140,
            child: GhostButton(label: 'Retry', onTap: _load, height: 44),
          ),
        ],
      ],
    ),
  );

  Widget _composer() {
    final length = _outgoing.length;
    final canShare = _outgoing.isNotEmpty && !_posting;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            label: 'Your post',
            child: TextField(
              contextMenuBuilder: textMenu,
              controller: _text,
              focusNode: _textFocus,
              minLines: _codeMode ? 1 : 2,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
              style: inter(size: 16, height: 1.5),
              cursorColor: TC.berry,
              decoration: InputDecoration.collapsed(
                hintText: _codeMode
                    ? 'Add a message (optional)'
                    : 'Share a thought, a tip, or paste code / curl…',
                hintStyle: inter(size: _codeMode ? 14 : 16, color: TC.muted),
              ),
            ),
          ),
          if (_suggest.isNotEmpty) _mentionList(),
          if (_codeMode) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: BoxDecoration(
                color: TC.track,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Semantics(
                label: 'Your code',
                child: TextField(
                  contextMenuBuilder: textMenu,
                  controller: _code,
                  focusNode: _codeFocus,
                  minLines: 4,
                  maxLines: 14,
                  keyboardType: TextInputType.multiline,
                  style: mono(size: 13.5),
                  cursorColor: TC.berry,
                  decoration: InputDecoration.collapsed(
                    hintText: 'Paste code, a curl command, JSON…',
                    hintStyle: mono(size: 13.5, color: TC.muted),
                  ),
                ),
              ),
            ),
          ],
          if (_postError != null) ...[
            const SizedBox(height: 8),
            Text(_postError!, style: inter(size: 13, color: TC.roseD)),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              _codeToggle(),
              Expanded(
                child: length == 0
                    ? const SizedBox.shrink()
                    : Text(
                        '$length / $maxLength',
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        textAlign: TextAlign.right,
                        style: inter(
                          size: 13,
                          color: length > maxLength ? TC.roseD : TC.muted,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 96,
                child: PillButton(
                  label: _posting ? 'Sharing…' : 'Share',
                  height: 40,
                  busy: _posting,
                  enabled: canShare,
                  onTap: _share,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// </> Code: post as a code block (snippets, curl, JSON…).
  Widget _codeToggle() {
    final color = _codeMode ? TC.berryD : TC.muted;
    return Semantics(
      selected: _codeMode,
      child: Pressable(
        onTap: () => setState(() => _codeMode = !_codeMode),
        label: _codeMode ? 'Code on' : 'Code off',
        radius: 20,
        lift: false,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: _codeMode ? TC.berryT : TC.track,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _codeMode ? TC.berry : TC.edge),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.code_rounded, size: 18, color: color),
                const SizedBox(width: 6),
                Text(
                  'Code',
                  style: inter(size: 14, weight: FontWeight.w500, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Logo, name and time on top; the post below them, edge to edge.
  Widget _postCard(Post p) {
    final initial = p.author.isEmpty ? '?' : p.author[0].toUpperCase();
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.mine ? TC.fill : TC.track,
                  ),
                  child: Text(
                    initial,
                    style: inter(
                      size: 15,
                      weight: FontWeight.w800,
                      color: p.mine ? TC.onBerry : TC.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        p.mine ? '${p.author} (you)' : p.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: inter(size: 15, weight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(ago(p.at), style: inter(size: 12, color: TC.muted)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          PostBody(p.body), // text, ```code```, curl…
          const SizedBox(height: 4),
          // One line on every screen: shrinks rather than wrapping.
          // Shifted left so the first icon lines up with the text.
          Transform.translate(
            offset: const Offset(-8, 0),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  _action(
                    _saved.contains(p.id)
                        ? 'Saved'
                        : _saving.contains(p.id)
                        ? 'Saving…'
                        : 'Save',
                    _saved.contains(p.id)
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_add_outlined,
                    () => _saveToNotes(p),
                    color: _saved.contains(p.id) ? TC.berryD : null,
                    semantics: 'Save post by ${p.author} to notes',
                  ),
                  _action(
                    _copied == p.id ? 'Copied' : 'Copy',
                    _copied == p.id ? Icons.check_rounded : Icons.copy_rounded,
                    () => _copy(p),
                    semantics: 'Copy post by ${p.author}',
                  ),
                  if (FloatWindow.instance.supported)
                    _action(
                      'Float',
                      Icons.open_in_new_rounded,
                      () => _float(p),
                      semantics: 'Float post by ${p.author}',
                    ),
                  if (p.canDelete)
                    _action(
                      'Delete',
                      Icons.delete_outline_rounded,
                      () => _delete(p),
                      color: TC.roseD,
                      semantics: 'Delete post by ${p.author}',
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _action(
    String label,
    IconData icon,
    VoidCallback onTap, {
    Color? color,
    required String semantics,
  }) => Pressable(
    onTap: onTap,
    label: semantics,
    radius: 12,
    lift: false,
    child: SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color ?? TC.muted),
              const SizedBox(width: 6),
              Text(
                label,
                style: inter(
                  size: 13,
                  weight: FontWeight.w800,
                  color: color ?? TC.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
