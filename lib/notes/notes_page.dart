import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'note.dart';
import '../float_window.dart';
import 'note_editor.dart';
import 'note_float.dart';

/// Asks for a folder name: a new folder, or renaming [current]. Owns its
/// text controller so it lives as long as the dialog (incl. closing).
class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({this.current});

  final String? current;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final _input = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _input.text.trim());

  @override
  Widget build(BuildContext context) {
    final rename = widget.current != null;
    return AlertDialog(
      backgroundColor: TC.surface,
      title: Text(
        rename ? 'Rename folder' : 'New folder',
        style: grotesk(size: 20),
      ),
      content: TextField(
        controller: _input,
        autofocus: true,
        maxLength: 40,
        style: inter(size: 15),
        cursorColor: TC.accent,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _done(),
        decoration: InputDecoration(
          hintText: 'e.g. Work, Recipes, Ideas',
          hintStyle: inter(size: 15, color: TC.placeholder),
          counterText: '',
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: TC.borderStrong),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: TC.accent),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Cancel', style: inter(color: TC.textSoft)),
        ),
        TextButton(
          onPressed: _done,
          child: Text(
            rename ? 'Save' : 'Create',
            style: inter(weight: FontWeight.w600, color: TC.accent),
          ),
        ),
      ],
    );
  }
}

/// The Notes tab: search, filters (All, Pinned, tags, Archive, Trash), sort,
/// note cards, and the editor (side panel when [wide], full screen if not).
class NotesPage extends StatefulWidget {
  const NotesPage({
    super.key,
    required this.api,
    required this.wide,
    required this.onAuthExpired,
    this.onEditingChanged,
    this.bottomInset = 0,
  });

  final ApiClient api;
  final bool wide;
  final VoidCallback onAuthExpired;

  /// Phone: a note opened or closed (the editor then fills the screen).
  final ValueChanged<bool>? onEditingChanged;

  /// Phone: height of the floating tab bar the notes scroll behind.
  final double bottomInset;

  @override
  State<NotesPage> createState() => NotesPageState();
}

class NotesPageState extends State<NotesPage> {
  final _search = TextEditingController();
  Timer? _searchDebounce;

  String _view = 'all'; // all | pinned | archive | trash
  String? _tag;
  String? _folder; // id of the folder being shown, null = not filtering
  List<Folder> _folders = const [];
  String _sort = 'edited'; // edited | created
  List<Note> _notes = const [];
  final _knownTags = <String>{};
  bool _loading = true;
  String? _error;
  int _loadSeq = 0;

  Note? _open; // note in the editor

  /// Cards one per row (list) or in two columns (grid); remembered.
  bool _grid = false;
  static const _layoutKey = 'thinklet.notesLayout';

  Future<void> _loadLayout() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (mounted) setState(() => _grid = p.getString(_layoutKey) == 'grid');
    } catch (_) {}
  }

  Future<void> _toggleLayout() async {
    setState(() => _grid = !_grid);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_layoutKey, _grid ? 'grid' : 'list');
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _load();
    _loadFolders();
    _loadLayout();
    NoteFloat.listener = _onFloatSaved;
  }

  /// The floating window saved: show it in the list and the open note.
  void _onFloatSaved(Note n) {
    if (!mounted) return;
    _onSaved(n);
    if (_open?.id == n.id) setState(() => _editorRev++);
  }

  Future<void> _loadFolders() async {
    try {
      final folders = await widget.api.folders();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        // Shown folder deleted somewhere else: back to all notes.
        if (_folder != null && !folders.any((f) => f.id == _folder)) {
          _folder = null;
          _load();
        }
      });
    } on AuthExpired {
      widget.onAuthExpired();
    } on ApiException {
      // Folders are extra: the notes still work without the list.
    }
  }

  Folder? _folderById(String? id) =>
      id == null ? null : _folders.where((f) => f.id == id).firstOrNull;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _liveDebounce?.cancel();
    if (NoteFloat.listener == _onFloatSaved) NoteFloat.listener = null;
    _filterScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Reloads the list (e.g. after a note was saved from Write).
  void refresh() => _load();

  Timer? _liveDebounce;

  /// Live sync: notes or folders changed elsewhere. A burst of changes
  /// (e.g. typing on another device) becomes one reload.
  void liveRefresh() {
    _liveDebounce?.cancel();
    _liveDebounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _reload();
    });
  }

  int _editorRev = 0; // bumped to show a newer version in the open editor

  /// Reload button: fetch the latest notes, and if the open note was changed
  /// somewhere else (another device or tab), show that version.
  Future<void> _reload() async {
    await Future.wait([_load(), _loadFolders()]);
    final open = _open;
    if (!mounted || open == null || _error != null) return;
    final fresh = _notes.where((n) => n.id == open.id).firstOrNull;
    if (fresh == null) {
      _toast('This note was moved or deleted somewhere else.');
      return;
    }
    if (!fresh.updatedAt.isAtSameMomentAs(open.updatedAt)) {
      NoteFloat.changed(fresh);
      setState(() {
        _open = fresh;
        _editorRev++;
      });
    }
  }

  Future<T?> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on AuthExpired {
      widget.onAuthExpired();
    } on ApiException catch (e) {
      _toast(e.message);
    }
    return null;
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final notes = await widget.api.notes(
        view: _view,
        tag: _tag,
        folder: _folder,
        search: _search.text,
        sort: _sort,
      );
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _notes = notes;
        _loading = false;
        for (final n in notes) {
          _knownTags.addAll(n.tags);
        }
      });
    } on AuthExpired {
      widget.onAuthExpired();
    } on ApiException catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _setFilter(String view, {String? tag, String? folder}) {
    if (view == _view && tag == _tag && folder == _folder) return;
    setState(() {
      _view = view;
      _tag = tag;
      _folder = folder;
      _open = null;
    });
    _load();
  }

  // ------------------------------------------------------------ folders

  /// Asks for a folder name (new folder, or rename when [current] is set).
  Future<String?> _askFolderName({String? current}) => showDialog<String>(
    context: context,
    builder: (_) => _FolderNameDialog(current: current),
  );

  /// New folder from the chip row (opens it) or the editor's menu.
  Future<Folder?> _newFolder({bool open = true}) async {
    final name = await _askFolderName();
    if (name == null || name.isEmpty || !mounted) return null;
    final f = await _guard(() => widget.api.createFolder(name));
    if (f == null || !mounted) return null;
    await _loadFolders();
    if (open) _setFilter('all', folder: f.id);
    return f;
  }

  Future<void> _renameFolder(Folder f) async {
    final name = await _askFolderName(current: f.name);
    if (name == null || name.isEmpty || name == f.name || !mounted) return;
    if (await _guard(() => widget.api.renameFolder(f.id, name)) != null) {
      _loadFolders();
    }
  }

  Future<void> _deleteFolder(Folder f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: TC.surface,
        title: Text('Delete "${f.name}"?', style: grotesk(size: 20)),
        content: Text(
          f.count == 0
              ? 'The folder is empty.'
              : 'Its ${f.count == 1 ? 'note stays' : '${f.count} notes stay'}'
                    ' in All notes, just not in a folder.',
          style: inter(size: 14, height: 1.5, color: TC.textSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text('Cancel', style: inter(color: TC.textSoft)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Delete folder',
              style: inter(weight: FontWeight.w600, color: TC.dangerSoft),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (await _guard(() => widget.api.deleteFolder(f.id).then((_) => true)) ==
        null) {
      return;
    }
    _toast('Folder "${f.name}" deleted');
    if (_folder == f.id) _setFilter('all');
    await _loadFolders();
    _load(); // cards lose their folder label
  }

  void _onSearch(String _) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _toast(String text, {SnackBarAction? action}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: inter(size: 14)),
          backgroundColor: TC.surface,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          action: action,
        ),
      );
  }

  Future<void> _newNote() async {
    final n = await _guard(
      () => widget.api.createNote({
        if (_tag != null) 'tags': [_tag],
        // Made while a folder is open: it goes in that folder.
        'folder_id': ?_folder,
      }),
    );
    if (n == null || !mounted) return;
    if (n.folderId != null) _loadFolders(); // count went up
    setState(() {
      if (_view == 'trash' || _view == 'archive') _view = 'all';
      _notes = [n, ..._notes];
      _open = n;
    });
  }

  /// The editor saved a change: keep the card in step.
  /// Shows [note] alone in a small window that stays on top, until "Back to
  /// app".
  Future<void> _float(Note note) async {
    final window = FloatWindow.instance;
    if (window.ownPane) {
      try {
        await NoteFloat.open(note, widget.api, widget.onAuthExpired);
      } catch (_) {
        _toast("Couldn't open the floating window.");
      }
      return;
    }
    final navigator = Navigator.of(context, rootNavigator: true);
    try {
      await window.enter();
    } catch (_) {
      _toast("Couldn't float the window.");
      return;
    }
    var expired = false;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: NoteEditor(
            note: note,
            api: widget.api,
            fullScreen: true,
            floating: true,
            onSaved: _onSaved,
            onClose: (_) => navigator.pop(),
            onTrash: (_) {},
            onToggleArchive: (_) {},
            onAuthExpired: () {
              if (expired) return;
              expired = true;
              navigator.pop();
            },
            onToast: _toast,
          ),
        ),
      ),
    );
    await window.exit();
    if (!mounted) return;
    if (expired) return widget.onAuthExpired();
    setState(() => _editorRev++); // the editor behind shows what was typed
  }

  void _onSaved(Note n) {
    if (!mounted) return;
    final before = _notes.where((x) => x.id == n.id).firstOrNull ?? _open;
    final moved = before != null && before.folderId != n.folderId;
    setState(() {
      _knownTags.addAll(n.tags);
      final i = _notes.indexWhere((x) => x.id == n.id);
      if (i >= 0) {
        // Moved out of the folder on screen: its card leaves the list.
        _notes = _folder != null && n.folderId != _folder
            ? ([..._notes]..removeAt(i))
            : ([..._notes]..[i] = n);
      }
      if (_open?.id == n.id) _open = n;
    });
    if (moved) _loadFolders(); // counts changed
  }

  Future<void> _closeEditor(Note n) async {
    setState(() => _open = null);
    if (n.isEmpty && !n.trashed && NoteFloat.noteId != n.id) {
      // An untouched new note isn't worth keeping.
      setState(() => _notes = _notes.where((x) => x.id != n.id).toList());
      await _guard(() async {
        await widget.api.trashNote(n.id);
        await widget.api.deleteNoteForever(n.id);
      });
      if (n.folderId != null) _loadFolders();
      return;
    }
    _load(); // order may have changed (last edited first)
  }

  Future<void> _trash(Note n) async {
    NoteFloat.close(n.id);
    setState(() {
      _notes = _notes.where((x) => x.id != n.id).toList();
      if (_open?.id == n.id) _open = null;
    });
    if (await _guard(() => widget.api.trashNote(n.id)) == null) return _load();
    if (n.folderId != null) _loadFolders();
    _toast(
      'Note moved to trash',
      action: SnackBarAction(
        label: 'Undo',
        textColor: TC.accent,
        onPressed: () async {
          await _guard(() => widget.api.restoreNote(n.id));
          _load();
          if (n.folderId != null) _loadFolders();
        },
      ),
    );
  }

  Future<void> _restore(Note n) async {
    setState(() => _notes = _notes.where((x) => x.id != n.id).toList());
    if (await _guard(() => widget.api.restoreNote(n.id)) != null) {
      _toast('Note restored');
      if (n.folderId != null) _loadFolders();
    }
  }

  Future<void> _deleteForever(Note n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: TC.surface,
        title: Text('Delete forever?', style: grotesk(size: 20)),
        content: Text(
          '"${n.title.isEmpty ? 'Untitled' : n.title}" will be gone for good.',
          style: inter(size: 14, color: TC.textSoft),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text('Cancel', style: inter(color: TC.textSoft)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Delete forever',
              style: inter(weight: FontWeight.w600, color: TC.dangerSoft),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _notes = _notes.where((x) => x.id != n.id).toList());
    await _guard(() => widget.api.deleteNoteForever(n.id));
  }

  Future<void> _toggleArchive(Note n) async {
    final updated = await _guard(
      () => widget.api.updateNote(n.id, {'archived': !n.archived}),
    );
    if (updated == null) return;
    setState(() => _open = null);
    _toast(updated.archived ? 'Note archived' : 'Note moved back to notes');
    _load();
    if (n.folderId != null) _loadFolders();
  }

  // ---------------------------------------------------------------- build

  bool? _reportedEditing;

  @override
  Widget build(BuildContext context) {
    // Tell the phone layout when the editor takes over the screen.
    final editing = _open != null;
    if (_reportedEditing != editing) {
      _reportedEditing = editing;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onEditingChanged?.call(editing);
      });
    }
    final editor = _open == null
        ? null
        : NoteEditor(
            key: ValueKey('${_open!.id}#$_editorRev'),
            note: _open!,
            api: widget.api,
            fullScreen: !widget.wide,
            onSaved: (n) {
              _onSaved(n);
              NoteFloat.changed(n);
            },
            onClose: _closeEditor,
            onTrash: _trash,
            onToggleArchive: _toggleArchive,
            onAuthExpired: widget.onAuthExpired,
            onToast: _toast,
            onReload: _reload,
            folders: _folders,
            onNewFolder: () => _newFolder(open: false),
            onFloat: FloatWindow.instance.supported ? _float : null,
          );

    if (widget.wide) {
      // The list grows with the window; the editor takes the rest.
      return LayoutBuilder(
        builder: (context, c) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: (c.maxWidth * 0.38).clamp(340.0, 720.0),
              child: _list(),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: editor ?? _emptyEditor(),
              ),
            ),
          ],
        ),
      );
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      switchInCurve: easeOutSoft,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.06, 0),
            end: Offset.zero,
          ).animate(a),
          child: child,
        ),
      ),
      child:
          editor ?? KeyedSubtree(key: const ValueKey('list'), child: _list()),
    );
  }

  Widget _emptyEditor() => CustomPaint(
    key: const ValueKey('empty'),
    painter: _DashedBox(TC.veil2),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(shape: BoxShape.circle, color: TC.berryT),
            child: Icon(Icons.description_outlined, size: 28, color: TC.berryD),
          ),
          const SizedBox(height: 12),
          Text(
            'Pick a note, or create a new one.',
            style: inter(size: 15, color: TC.muted),
          ),
        ],
      ),
    ),
  );

  Widget _newNoteButton() => PillButton(
    label: 'New note',
    icon: Icons.add_rounded,
    style: PillStyle.ink,
    height: widget.wide ? 48 : 52,
    onTap: _newNote,
  );

  Widget _list() {
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Wide: the page title with the view and sort buttons. Phones have
        // the title in the header and the buttons beside the search.
        if (widget.wide) ...[
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Notes', style: grotesk(size: 26, spacing: -0.8)),
                ),
              ),
              _layoutButton(),
              const SizedBox(width: 4),
              _sortMenu(),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(child: _searchBox()),
            const SizedBox(width: 8),
            _roundButton(
              'New folder',
              Icons.create_new_folder_outlined,
              _newFolder,
            ),
            if (!widget.wide) ...[
              const SizedBox(width: 6),
              _layoutButton(),
              const SizedBox(width: 6),
              _sortMenu(),
            ],
            // Wide: New note sits beside the search; phones get a floating one.
            if (_view != 'trash' && widget.wide) ...[
              const SizedBox(width: 8),
              SizedBox(width: 136, child: _newNoteButton()),
            ],
          ],
        ),
        SizedBox(height: widget.wide ? 14 : 10),
        _filters(),
        SizedBox(height: widget.wide ? 14 : 10),
        if (_folderById(_folder) case final f?) ...[
          _folderHeader(f),
          const SizedBox(height: 12),
        ],
        if (_view == 'trash') ...[
          Text(
            'Notes in the trash are deleted for good after 30 days.',
            style: inter(size: 13, color: TC.muted),
          ),
          const SizedBox(height: 12),
        ],
        Expanded(child: _results()),
      ],
    );
    if (widget.wide || _view == 'trash') return list;
    return Stack(
      children: [
        Positioned.fill(child: list),
        Positioned(
          right: 0,
          bottom: 12 + widget.bottomInset,
          child: _newNoteButton(),
        ),
      ],
    );
  }

  Widget _searchBox() => Container(
    height: widget.wide ? 48 : 44,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: TC.card,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: TC.line),
    ),
    child: Row(
      children: [
        Icon(Icons.search_rounded, size: 18, color: TC.muted),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: _search,
            onChanged: _onSearch,
            style: inter(size: 15),
            cursorColor: TC.berry,
            decoration: InputDecoration.collapsed(
              hintText: 'Search notes',
              hintStyle: inter(size: 15, color: TC.muted),
            ),
          ),
        ),
        if (_search.text.isNotEmpty)
          GestureDetector(
            onTap: () {
              _search.clear();
              _load();
            },
            child: Icon(Icons.close_rounded, size: 18, color: TC.muted),
          ),
      ],
    ),
  );

  /// 44 px round button beside the search box (New folder).
  Widget _roundButton(String label, IconData icon, VoidCallback onTap) =>
      Tooltip(
        message: label,
        child: RoundIconButton(
          icon: icon,
          label: label,
          onTap: onTap,
          filled: true,
          border: true,
        ),
      );

  /// List / grid switch: shows the layout you'll switch to.
  Widget _layoutButton() => _roundButton(
    _grid ? 'Show as list' : 'Show as grid',
    _grid ? Icons.view_agenda_outlined : Icons.grid_view_rounded,
    _toggleLayout,
  );

  Widget _sortMenu() {
    PopupMenuEntry<String> option(String value, String label, IconData icon) {
      final on = _sort == value;
      return PopupMenuItem<String>(
        value: value,
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: on ? TC.berryT : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: on ? TC.berryD : TC.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: inter(
                    size: 14,
                    weight: on ? FontWeight.w800 : FontWeight.w500,
                    color: on ? TC.berryD : TC.ink,
                  ),
                ),
              ),
              if (on) Icon(Icons.check_rounded, size: 18, color: TC.berryD),
            ],
          ),
        ),
      );
    }

    return PopupMenuButton<String>(
      tooltip: 'Sort notes',
      initialValue: _sort,
      color: TC.card,
      elevation: 12,
      shadowColor: Colors.black26,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      constraints: const BoxConstraints(minWidth: 200, maxWidth: 220),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: TC.line),
      ),
      onSelected: (s) {
        if (s == _sort) return;
        setState(() => _sort = s);
        _load();
      },
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          height: 30,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
          child: Text('Sort by', style: capsLabel()),
        ),
        option('edited', 'Last edited', Icons.edit_calendar_outlined),
        option('created', 'Date created', Icons.event_outlined),
      ],
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: TC.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: TC.edge),
        ),
        child: Icon(Icons.swap_vert_rounded, size: 21, color: TC.ink),
      ),
    );
  }

  Widget _filters() {
    Widget chip(String label, bool on, VoidCallback tap, {IconData? icon}) =>
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Semantics(
            selected: on,
            child: Pressable(
              onTap: tap,
              label: label,
              radius: 14,
              lift: false,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: on ? TC.berryT : TC.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: on ? TC.berry : TC.edge),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 16, color: on ? TC.ink : TC.muted),
                      const SizedBox(width: 6),
                    ],
                    Text(
                      label,
                      style: inter(
                        size: 14,
                        weight: FontWeight.w600,
                        color: on ? TC.ink : TC.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    final tags = _knownTags.toList()..sort();
    final chips = [
      chip(
        'All',
        _view == 'all' && _tag == null && _folder == null,
        () => _setFilter('all'),
      ),
      chip(
        'Pinned',
        _view == 'pinned',
        () => _setFilter('pinned'),
        icon: Icons.push_pin_outlined,
      ),
      for (final f in _folders)
        chip(
          f.count == 0 ? f.name : '${f.name}  ${f.count}',
          _folder == f.id,
          () => _setFilter('all', folder: f.id),
          icon: _folder == f.id
              ? Icons.folder_open_rounded
              : Icons.folder_outlined,
        ),
      for (final t in tags)
        chip('#$t', _tag == t, () => _setFilter('all', tag: t)),
      chip(
        'Archive',
        _view == 'archive',
        () => _setFilter('archive'),
        icon: Icons.archive_outlined,
      ),
      chip(
        'Trash',
        _view == 'trash',
        () => _setFilter('trash'),
        icon: Icons.delete_outline_rounded,
      ),
    ];
    // One row that scrolls sideways: swipe, drag with the mouse, or use
    // the mouse wheel.
    return SizedBox(
      height: 44,
      child: Listener(
        onPointerSignal: (e) {
          if (e is PointerScrollEvent && _filterScroll.hasClients) {
            final p = _filterScroll.position;
            final d = e.scrollDelta.dy != 0
                ? e.scrollDelta.dy
                : e.scrollDelta.dx;
            _filterScroll.jumpTo(
              (p.pixels + d).clamp(p.minScrollExtent, p.maxScrollExtent),
            );
          }
        },
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            scrollbars: false,
            dragDevices: PointerDeviceKind.values.toSet(),
          ),
          child: ListView(
            key: const ValueKey('note-filters'),
            controller: _filterScroll,
            scrollDirection: Axis.horizontal,
            children: chips,
          ),
        ),
      ),
    );
  }

  final _filterScroll = ScrollController();

  /// The open folder: its name, how many notes, rename and delete.
  Widget _folderHeader(Folder f) => Container(
    height: 52,
    padding: const EdgeInsets.only(left: 16, right: 4),
    decoration: BoxDecoration(
      color: TC.berryT,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Icon(Icons.folder_open_rounded, size: 19, color: TC.berryD),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: f.name,
                  style: inter(
                    size: 15,
                    weight: FontWeight.w800,
                    color: TC.berryD,
                  ),
                ),
                TextSpan(
                  text: '  ·  ${f.count} ${f.count == 1 ? 'note' : 'notes'}',
                  style: inter(size: 13, color: TC.muted),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          tooltip: 'Rename folder',
          onPressed: () => _renameFolder(f),
          icon: Icon(
            Icons.drive_file_rename_outline,
            size: 19,
            color: TC.berryD,
          ),
        ),
        IconButton(
          tooltip: 'Delete folder',
          onPressed: () => _deleteFolder(f),
          icon: Icon(Icons.folder_delete_outlined, size: 19, color: TC.roseD),
        ),
      ],
    ),
  );

  Widget _results() {
    // Centred in the part above the tab bar.
    Widget centered(Widget child) => Padding(
      padding: EdgeInsets.only(bottom: widget.bottomInset),
      child: Center(child: child),
    );
    if (_loading && _notes.isEmpty) return centered(const Loader());
    if (_error != null) {
      return centered(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: inter(size: 14, height: 1.5, color: TC.roseD),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 140,
              child: GhostButton(label: 'Retry', onTap: _load),
            ),
          ],
        ),
      );
    }
    if (_notes.isEmpty) {
      final text = switch (_view) {
        'trash' => 'The trash is empty.',
        'archive' => 'No archived notes.',
        'pinned' => 'No pinned notes yet.',
        _ =>
          _folder != null && _search.text.isEmpty
              ? 'This folder is empty. Tap New note to add one here.'
              : _search.text.isNotEmpty || _tag != null
              ? 'No notes match.'
              : 'No notes yet. Create one, or save a correction or '
                    'translation from Write.',
      };
      return centered(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: inter(size: 14, height: 1.5, color: TC.muted),
          ),
        ),
      );
    }
    // Room under the last card for the floating New note button.
    final bottom = (widget.wide ? 16.0 : 84.0) + widget.bottomInset;
    if (_grid) {
      Widget column(int start, int columns) => Column(
        children: [
          for (var i = start; i < _notes.length; i += columns)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Rise(
                delay: Duration(milliseconds: 40 * math.min(i, 6)),
                child: _card(_notes[i], grid: true),
              ),
            ),
        ],
      );
      return RefreshIndicator(
        color: TC.berry,
        onRefresh: _reload,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottom),
          // As many columns as fit: two on a phone, more when there's room.
          child: LayoutBuilder(
            builder: (context, c) {
              final columns = math.max(2, c.maxWidth ~/ 220);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var k = 0; k < columns; k++) ...[
                    if (k > 0) const SizedBox(width: 10),
                    Expanded(child: column(k, columns)),
                  ],
                ],
              );
            },
          ),
        ),
      );
    }
    return RefreshIndicator(
      color: TC.berry,
      onRefresh: _reload,
      child: ListView.separated(
        padding: EdgeInsets.only(bottom: bottom),
        itemCount: _notes.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) => Rise(
          delay: Duration(milliseconds: 40 * math.min(i, 6)),
          child: _card(_notes[i]),
        ),
      ),
    );
  }

  /// "From a correction · 2h ago" / "Edited yesterday".
  String _meta(Note n) {
    if (n.trashed) return 'Deleted ${ago(n.deletedAt!)}';
    final from = switch (n.source) {
      'correct' => 'From a correction · ',
      'translate' => 'From a translation · ',
      _ => '',
    };
    return from.isEmpty
        ? 'Edited ${ago(n.updatedAt)}'
        : from + ago(n.updatedAt);
  }

  Widget _card(Note n, {bool grid = false}) {
    final fill = n.fillValue; // the note's colour fills the whole card
    final selected = _open?.id == n.id;
    final items = n.checklist ? ChecklistItem.parse(n.body) : const [];
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                n.title.isEmpty ? 'Untitled' : n.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(
                  size: 14,
                  weight: FontWeight.w800,
                  color: n.title.isEmpty ? TC.muted : TC.ink,
                ),
              ),
            ),
            if (n.pinned) Icon(Icons.push_pin_rounded, size: 16, color: TC.ink),
          ],
        ),
        if (n.checklist && items.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final i in items.take(grid ? 6 : 3))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: i.done ? TC.ink : Colors.transparent,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: TC.ink),
                    ),
                    child: i.done
                        ? Icon(Icons.check_rounded, size: 10, color: TC.bg)
                        : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      i.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      // Plain text too, so finders and screen readers get
                      // "☑ milk" / "☐ milk".
                      semanticsLabel: '${i.done ? '☑' : '☐'} ${i.text}',
                      style: inter(size: 12, color: i.done ? TC.muted : TC.ink)
                          .copyWith(
                            decoration: i.done
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                    ),
                  ),
                ],
              ),
            ),
        ] else if (n.body.trim().isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            // Hide ``` fence lines in the preview (saved Home posts).
            n.body.replaceAll(RegExp(r'^```.*\n?', multiLine: true), ''),
            maxLines: grid ? 8 : 2,
            overflow: TextOverflow.ellipsis,
            style: inter(size: 12, height: 1.5),
          ),
        ],
        const SizedBox(height: 8),
        if (grid) ...[
          // Narrow card: tags, then the date on its own line.
          if (n.tags.isNotEmpty || (_folder == null && n.folderId != null))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  // Which folder (not needed while looking inside it).
                  if (_folder == null)
                    if (_folderById(n.folderId) case final f?)
                      _tagPill(f.name, icon: Icons.folder_outlined),
                  for (final t in n.tags) _tagPill('#$t', tint: _tagTint(t)),
                ],
              ),
            ),
          Text(
            _meta(n),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: inter(size: 11, color: TC.muted),
          ),
        ] else
          // Tags on the left, date pinned to the right edge (both shrink to
          // fit; with no tags the date still sits on the right).
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    // Which folder (not needed while looking inside it).
                    if (_folder == null)
                      if (_folderById(n.folderId) case final f?)
                        _tagPill(f.name, icon: Icons.folder_outlined),
                    for (final t in n.tags) _tagPill('#$t', tint: _tagTint(t)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _meta(n),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: inter(size: 11, color: TC.muted),
                ),
              ),
            ],
          ),
        if (n.trashed) ...[
          const SizedBox(height: 12),
          Flex(
            // Grid cards are narrow: the two buttons go one above the other.
            direction: grid ? Axis.vertical : Axis.horizontal,
            children: [
              _flexOrFull(
                grid,
                GhostButton(
                  label: 'Restore',
                  onTap: () => _restore(n),
                  height: 44,
                ),
              ),
              const SizedBox(width: 8, height: 8),
              _flexOrFull(
                grid,
                Pressable(
                  onTap: () => _deleteForever(n),
                  label: 'Delete forever',
                  radius: 12,
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: TC.rose,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        grid ? 'Delete' : 'Delete forever',
                        style: inter(
                          size: 14,
                          weight: FontWeight.w800,
                          color: TC.roseD,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: double.infinity,
      decoration: BoxDecoration(
        color: fill ?? TC.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: selected ? TC.berry : TC.edge,
          width: selected ? 2 : 1,
        ),
        boxShadow: TC.shadow,
      ),
      child: Stack(
        children: [
          if (n.colorValue case final tab?)
            Positioned(
              top: 0,
              left: 18,
              child: Container(
                width: 34,
                height: 9,
                decoration: BoxDecoration(
                  color: tab,
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(8),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            child: content,
          ),
        ],
      ),
    );
    if (n.trashed) return card;
    return Pressable(
      onTap: () => setState(() => _open = n),
      label: 'Open note ${n.title.isEmpty ? 'Untitled' : n.title}',
      radius: 20,
      lift: false,
      pressScale: 0.98,
      child: card,
    );
  }

  /// Side by side (list): share the row; stacked (grid): full width.
  static Widget _flexOrFull(bool grid, Widget child) => grid
      ? SizedBox(width: double.infinity, child: child)
      : Expanded(child: child);

  /// Small soft pill on a card: "#work", or a folder name with its icon.
  /// A soft colour for a tag: the same tag always gets the same one.
  Color _tagTint(String tag) {
    final colors = [for (final c in noteColors.values) ?c];
    final n = tag.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff);
    return colors[n % colors.length].withValues(alpha: 0.18);
  }

  Widget _tagPill(String text, {IconData? icon, Color? tint}) => Container(
    height: 24,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: tint ?? TC.veil,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 12, color: TC.ink),
          const SizedBox(width: 4),
        ],
        Text(text, style: inter(size: 12, weight: FontWeight.w500)),
      ],
    ),
  );
}

/// Dashed rounded outline (the empty editor area on wide screens).
class _DashedBox extends CustomPainter {
  _DashedBox(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(14),
    ).deflate(0.75);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in (Path()..addRRect(rrect)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBox old) => old.color != color;
}
