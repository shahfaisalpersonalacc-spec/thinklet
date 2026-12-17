import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'notes/note.dart' show ago;
import 'theme.dart';
import 'post_body.dart';
import 'widgets/common.dart';

/// The Home tab: a wall where every signed-in user can share a text message.
/// Newest first; new posts arrive live (see [liveRefresh]).
class HomeFeed extends StatefulWidget {
  const HomeFeed({super.key, required this.api, required this.onAuthExpired});

  final ApiClient api;
  final VoidCallback onAuthExpired;

  @override
  State<HomeFeed> createState() => HomeFeedState();
}

class HomeFeedState extends State<HomeFeed> {
  static const maxLength = 5000; // room for code and curl commands

  /// Share box in Code mode: monospace, and posted as a code block.
  bool _codeMode = false;
  static const pageSize = 50; // the server's page size

  final _text = TextEditingController();
  List<Post> _posts = const [];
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
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    _copyTimer?.cancel();
    _liveDebounce?.cancel();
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

  Future<void> _load() async {
    final posts = await _guard(widget.api.posts);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (posts != null) {
        _posts = posts;
        _more = posts.length >= pageSize;
        _error = null;
      }
    });
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _posts.isEmpty) return;
    setState(() => _loadingMore = true);
    final older = await _guard(() => widget.api.posts(before: _posts.last.at));
    if (!mounted) return;
    setState(() {
      _loadingMore = false;
      if (older != null) {
        _posts = [..._posts, ...older];
        _more = older.length >= pageSize;
      }
    });
  }

  /// What gets posted: in Code mode the text goes inside ``` fences (unless
  /// it already has them), so it shows as a code block for everyone.
  String get _outgoing {
    final raw = _text.text;
    if (!_codeMode || raw.contains('```')) return raw;
    return '```\n${raw.replaceFirst(RegExp(r'^(\s*\n)+'), '').trimRight()}\n```';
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
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: TC.berry,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Rise(child: _composer()),
          const SizedBox(height: 18),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: PulseDot()),
            )
          else if (_error != null && _posts.isEmpty)
            _message(_error!, color: TC.roseD, retry: true)
          else if (_posts.isEmpty)
            _message('No posts yet. Be the first to share something.')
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
            if (_more)
              Center(
                child: SizedBox(
                  width: 220,
                  child: PillButton(
                    label: _loadingMore ? 'Loading…' : 'Load older posts',
                    style: PillStyle.outline,
                    height: 44,
                    busy: _loadingMore,
                    onTap: _loadMore,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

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
    final canShare = _text.text.trim().isNotEmpty && !_posting;
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('SHARE WITH EVERYONE', style: capsLabel())),
              // </> Code: post as a code block (snippets, curl, JSON…).
              Semantics(
                selected: _codeMode,
                child: Pressable(
                  onTap: () => setState(() => _codeMode = !_codeMode),
                  label: _codeMode ? 'Code on' : 'Code off',
                  radius: 16,
                  lift: false,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: _codeMode ? TC.berryT : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _codeMode ? TC.berryT : TC.line,
                        width: 1.5,
                      ),
                    ),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.code_rounded,
                            size: 16,
                            color: _codeMode ? TC.berryD : TC.muted,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Code',
                            style: inter(
                              size: 13,
                              weight: FontWeight.w800,
                              color: _codeMode ? TC.berryD : TC.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: _codeMode
                ? const EdgeInsets.fromLTRB(12, 10, 12, 10)
                : EdgeInsets.zero,
            decoration: _codeMode
                ? BoxDecoration(
                    color: TC.track,
                    borderRadius: BorderRadius.circular(12),
                  )
                : null,
            child: Semantics(
              label: 'Your post',
              child: TextField(
                controller: _text,
                minLines: _codeMode ? 4 : 2,
                maxLines: _codeMode ? 14 : 8,
                keyboardType: TextInputType.multiline,
                style: _codeMode
                    ? mono(size: 13.5)
                    : inter(size: 16, height: 1.5),
                cursorColor: TC.berry,
                decoration: InputDecoration.collapsed(
                  hintText: _codeMode
                      ? 'Paste code, a curl command, JSON…'
                      : 'Share a thought, a tip, or paste code / curl…',
                  hintStyle: _codeMode
                      ? mono(size: 13.5, color: TC.muted)
                      : inter(size: 16, color: TC.muted),
                ),
              ),
            ),
          ),
          if (_postError != null) ...[
            const SizedBox(height: 8),
            Text(_postError!, style: inter(size: 13, color: TC.roseD)),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$length / $maxLength',
                  style: inter(
                    size: 13,
                    color: length > maxLength ? TC.roseD : TC.muted,
                  ),
                ),
              ),
              SizedBox(
                width: 130,
                child: PillButton(
                  label: _posting ? 'Sharing…' : 'Share',
                  icon: Icons.send_rounded,
                  height: 44,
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

  Widget _postCard(Post p) {
    final initial = p.author.isEmpty ? '?' : p.author[0].toUpperCase();
    return PanelCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: p.mine ? TC.berry : TC.berryT,
                  ),
                  child: Text(
                    initial,
                    style: inter(
                      size: 15,
                      weight: FontWeight.w800,
                      color: p.mine ? TC.onBerry : TC.berryD,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  p.mine ? '${p.author} (you)' : p.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: inter(size: 14, weight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 6),
              Text('· ${ago(p.at)}', style: inter(size: 12, color: TC.muted)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(44, 6, 8, 2),
            child: PostBody(p.body), // text, ```code```, curl…
          ),
          Padding(
            padding: const EdgeInsets.only(left: 36),
            child: Row(
              children: [
                _action(
                  _copied == p.id ? 'Copied' : 'Copy',
                  _copied == p.id ? Icons.check_rounded : Icons.copy_rounded,
                  () => _copy(p),
                  semantics: 'Copy post by ${p.author}',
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
    radius: 22,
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
