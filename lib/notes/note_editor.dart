import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../float_window.dart';
import '../phone_text.dart';
import '../post_body.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'note.dart';

enum _Save { saved, saving, failed }

/// Edits one note. Every change is saved on its own about a second after
/// typing stops; a failed save keeps the text and retries.
class NoteEditor extends StatefulWidget {
  const NoteEditor({
    super.key,
    required this.note,
    required this.api,
    required this.fullScreen,
    required this.onSaved,
    required this.onClose,
    required this.onTrash,
    required this.onToggleArchive,
    required this.onAuthExpired,
    required this.onToast,
    this.onFloat,
    this.floating = false,
    this.onReload,
    this.folders = const [],
    this.onNewFolder,
  });

  final Note note;
  final ApiClient api;
  final bool fullScreen;
  final ValueChanged<Note> onSaved;
  final ValueChanged<Note> onClose;
  final ValueChanged<Note> onTrash;
  final ValueChanged<Note> onToggleArchive;
  final VoidCallback onAuthExpired;
  final void Function(String text) onToast;

  /// Show a Float button (the note as last saved is passed on).
  final ValueChanged<Note>? onFloat;

  /// The small always-on-top view: just the title and the text.
  final bool floating;

  /// Fetch the latest version (changed on another device / tab).
  final Future<void> Function()? onReload;

  /// Folders the note can be moved to, and making a new one (asks a name).
  final List<Folder> folders;
  final Future<Folder?> Function()? onNewFolder;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  static const _debounce = Duration(seconds: 1);
  static const _retry = Duration(seconds: 3);

  late Note _note = widget.note;
  late final _title = TextEditingController(text: _note.title);
  late final _body = TextEditingController(text: _note.body);
  final _tagInput = TextEditingController();

  /// Notes with ``` code (e.g. saved Home posts) open formatted: text, then
  /// code boxes with Copy. Edit switches to the raw text.
  late bool _formatted = _note.body.contains('```');

  // Checklist rows: height of a one-line item, and of each line of text.
  static const _itemRow = 48.0;
  static const _itemLine = 22.0;
  static const _itemHandle = 28.0; // drag handle, left of the tick box

  // Checklist mode: one controller + focus per line.
  final _items = <ChecklistItem>[];
  final _itemText = <TextEditingController>[];
  final _itemFocus = <FocusNode>[];

  final _pending = <String, dynamic>{};
  Timer? _timer;
  _Save _status = _Save.saved;
  Future<void>? _inFlight;

  @override
  void initState() {
    super.initState();
    if (_note.checklist) _loadItems(_note.body);
  }

  @override
  void dispose() {
    _timer?.cancel();
    // Leaving (e.g. another note picked): save what's left, unawaited.
    if (_pending.isNotEmpty) _flush();
    _title.dispose();
    _body.dispose();
    _tagInput.dispose();
    _disposeItems();
    super.dispose();
  }

  // ------------------------------------------------------------- saving

  void _change(Map<String, dynamic> fields, {bool now = false}) {
    _pending.addAll(fields);
    setState(() {
      _note = _note.copyWith(
        title: fields['title'] as String?,
        body: fields['body'] as String?,
        color: fields['color'] as String?,
        tags: fields['tags'] as List<String>?,
        pinned: fields['pinned'] as bool?,
        checklist: fields['checklist'] as bool?,
      );
      _status = _Save.saving;
    });
    _timer?.cancel();
    _timer = Timer(now ? Duration.zero : _debounce, _flush);
  }

  Future<void> _flush() {
    _timer?.cancel();
    if (_pending.isEmpty) return _inFlight ?? Future.value();
    // One save at a time; changes made meanwhile go in the next one.
    return _inFlight ??= _send().whenComplete(() => _inFlight = null);
  }

  Future<void> _send() async {
    final fields = Map<String, dynamic>.of(_pending);
    _pending.clear();
    try {
      final saved = await widget.api.updateNote(_note.id, fields);
      widget.onSaved(saved);
      if (!mounted) return;
      setState(() => _status = _pending.isEmpty ? _Save.saved : _Save.saving);
      if (_pending.isNotEmpty) _timer = Timer(Duration.zero, _flush);
    } on AuthExpired {
      _requeue(fields);
      widget.onAuthExpired();
    } on ApiException {
      _requeue(fields);
      if (!mounted) return;
      setState(() => _status = _Save.failed);
      _timer = Timer(_retry, _flush);
    }
  }

  /// Puts unsent fields back; edits made since (already in _pending) win.
  void _requeue(Map<String, dynamic> unsent) {
    final newer = Map<String, dynamic>.of(_pending);
    _pending
      ..clear()
      ..addAll(unsent)
      ..addAll(newer);
  }

  Future<void> _close() async {
    await _flush();
    widget.onClose(_note);
  }

  // ---------------------------------------------------------- checklist

  void _loadItems(String body) {
    _disposeItems();
    _items.addAll(ChecklistItem.parse(body));
    if (_items.isEmpty) _items.add(ChecklistItem(''));
    for (final i in _items) {
      _itemText.add(TextEditingController(text: i.text));
      _itemFocus.add(FocusNode());
    }
  }

  void _disposeItems() {
    for (final c in _itemText) {
      c.dispose();
    }
    for (final f in _itemFocus) {
      f.dispose();
    }
    _items.clear();
    _itemText.clear();
    _itemFocus.clear();
  }

  void _itemsChanged() => _change({'body': ChecklistItem.format(_items)});

  void _toggleChecklist() {
    if (_note.checklist) {
      final text = _items.map((i) => i.text).join('\n');
      _body.text = text;
      _disposeItems();
      _change({'checklist': false, 'body': text}, now: true);
    } else {
      _loadItems(_body.text);
      _change({
        'checklist': true,
        'body': ChecklistItem.format(_items),
      }, now: true);
    }
  }

  void _addItem(int after) {
    final at = after + 1;
    setState(() {
      _items.insert(at, ChecklistItem(''));
      _itemText.insert(at, TextEditingController());
      _itemFocus.insert(at, FocusNode());
    });
    _itemsChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && at < _itemFocus.length) _itemFocus[at].requestFocus();
    });
  }

  void _removeItem(int i) {
    setState(() {
      _items.removeAt(i);
      _itemText.removeAt(i).dispose();
      _itemFocus.removeAt(i).dispose();
      if (_items.isEmpty) {
        _items.add(ChecklistItem(''));
        _itemText.add(TextEditingController());
        _itemFocus.add(FocusNode());
      }
    });
    _itemsChanged();
  }

  /// Item dragged from [from] to [to]; its tick, text and focus go with it.
  void _moveItem(int from, int to) {
    if (from == to) return;
    setState(() {
      _items.insert(to, _items.removeAt(from));
      _itemText.insert(to, _itemText.removeAt(from));
      _itemFocus.insert(to, _itemFocus.removeAt(from));
    });
    _change({'body': ChecklistItem.format(_items)}, now: true);
  }

  // -------------------------------------------------------------- tags

  void _addTag(String raw) {
    final t = raw.trim().toLowerCase().replaceAll(RegExp(r'^#+'), '');
    _tagInput.clear();
    if (t.isEmpty || _note.tags.contains(t)) return;
    if (t.length > 30 || _note.tags.length >= 20) {
      widget.onToast('Tags are up to 30 letters, 20 per note.');
      return;
    }
    _change({
      'tags': [..._note.tags, t],
    }, now: true);
  }

  void _copy() {
    final body = _note.checklist ? ChecklistItem.plain(_note.body) : _note.body;
    final text = [
      _note.title,
      body,
    ].where((s) => s.trim().isNotEmpty).join('\n\n');
    Clipboard.setData(ClipboardData(text: text));
    widget.onToast('Note copied');
  }

  // -------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    // The whole editor takes the note's colour, like its card in the list.
    final bg = _note.fillValue ?? TC.card;
    final web = !widget.fullScreen;
    final floating = widget.floating;
    final side = floating ? 16.0 : (web ? 24.0 : 20.0);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(web ? 28 : 0),
        border: web ? Border.all(color: TC.line) : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(web ? 12 : 8, web ? 12 : 6, 8, 0),
            child: _toolbar(),
          ),
          Expanded(
            // One scroll view for it all, so dragging a checklist item to the
            // edge scrolls the note.
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    side,
                    floating ? 4 : 12,
                    side,
                    0,
                  ),
                  sliver: SliverList.list(
                    children: [
                      if (!floating) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: _folderMenu(),
                        ),
                        const SizedBox(height: 14),
                      ],
                      TextField(
                        contextMenuBuilder: textMenu,
                        controller: _title,
                        onChanged: (v) => _change({'title': v}),
                        maxLength: 200,
                        style: grotesk(
                          size: floating ? 18 : (web ? 32 : 28),
                          spacing: -0.5,
                        ),
                        cursorColor: TC.ink,
                        decoration: InputDecoration.collapsed(
                          hintText: 'Title',
                          hintStyle: grotesk(
                            size: floating ? 18 : (web ? 32 : 28),
                            color: TC.muted,
                          ),
                        ).copyWith(counterText: ''),
                      ),
                      if (!floating) ...[
                        const SizedBox(height: 14),
                        _tagsRow(),
                      ],
                      SizedBox(height: floating ? 10 : 14),
                      if (!_note.checklist) _plainBody(web: web),
                    ],
                  ),
                ),
                if (_note.checklist)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: _checklist(bg),
                  ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 20),
                  sliver: SliverToBoxAdapter(
                    child: _note.checklist ? _addItemButton() : null,
                  ),
                ),
              ],
            ),
          ),
          if (!floating) _footer(),
        ],
      ),
    );
  }

  /// Round 44 px toolbar icon; [on] gets a soft fill (pinned, checklist).
  Widget _icon(
    IconData icon,
    String label,
    VoidCallback onTap, {
    Color? color,
    bool on = false,
    bool boxed = false, // the back button
  }) => Tooltip(
    message: label,
    child: Pressable(
      onTap: onTap,
      label: label,
      radius: 22,
      lift: false,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: on ? TC.veil : Colors.transparent,
          border: boxed ? Border.all(color: TC.edge) : null,
        ),
        child: Icon(icon, size: boxed ? 22 : 19, color: color ?? TC.ink),
      ),
    ),
  );

  /// Puts the note in a folder ([folderId] null = take it out of one).
  Future<void> _moveTo(String? folderId) async {
    if (folderId == _note.folderId) return;
    await _flush(); // typed text first
    try {
      final saved = await widget.api.updateNote(_note.id, {
        'folder_id': folderId,
      });
      widget.onSaved(saved);
      if (!mounted) return;
      setState(() => _note = saved);
      final name = widget.folders
          .where((f) => f.id == folderId)
          .firstOrNull
          ?.name;
      widget.onToast(
        folderId == null
            ? 'Taken out of the folder'
            : 'Moved to ${name ?? 'the new folder'}',
      );
    } on AuthExpired {
      widget.onAuthExpired();
    } on ApiException catch (e) {
      widget.onToast(e.message);
    }
  }

  Future<void> _onFolderPicked(String value) async {
    if (value == '+') {
      final f = await widget.onNewFolder?.call();
      if (f != null) await _moveTo(f.id);
      return;
    }
    await _moveTo(value.isEmpty ? null : value);
  }

  /// Folder pill under the toolbar ("Work ▾"): opens a list to move the note.
  Widget _folderMenu() {
    final current = _note.folderId;
    final inFolder = widget.folders.where((f) => f.id == current).firstOrNull;
    PopupMenuEntry<String> item(
      String value,
      String label,
      IconData icon, {
      bool on = false,
    }) => PopupMenuItem<String>(
      value: value,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: on ? TC.berryT : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: on ? TC.berryD : TC.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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

    return PopupMenuButton<String>(
      tooltip: inFolder == null ? 'Move to folder' : 'Folder: ${inFolder.name}',
      color: TC.card,
      elevation: 12,
      shadowColor: Colors.black26,
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 260),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: TC.line),
      ),
      onSelected: _onFolderPicked,
      itemBuilder: (_) => [
        PopupMenuItem<String>(
          enabled: false,
          height: 30,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
          child: Text('Move to folder', style: capsLabel()),
        ),
        item('', 'No folder', Icons.folder_off_outlined, on: current == null),
        for (final f in widget.folders)
          item(
            f.id,
            f.name,
            f.id == current ? Icons.folder_open_rounded : Icons.folder_outlined,
            on: f.id == current,
          ),
        if (widget.onNewFolder != null) ...[
          const PopupMenuDivider(height: 9),
          item('+', 'New folder…', Icons.create_new_folder_outlined),
        ],
      ],
      child: Container(
        height: 44,
        padding: const EdgeInsets.only(left: 14, right: 10),
        decoration: BoxDecoration(
          color: TC.veil,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              inFolder == null
                  ? Icons.folder_outlined
                  : Icons.folder_open_rounded,
              size: 17,
              color: TC.ink,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                inFolder?.name ?? 'No folder',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: inter(size: 13, weight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.expand_more_rounded, size: 18, color: TC.ink),
          ],
        ),
      ),
    );
  }

  bool _reloading = false;

  /// Save what's typed first, then show the latest version from the server.
  Future<void> _reload() async {
    setState(() => _reloading = true);
    await _flush();
    await widget.onReload?.call();
    if (mounted) setState(() => _reloading = false);
  }

  Widget _toolbar() {
    final status = switch (_status) {
      _Save.saved => 'Saved',
      _Save.saving => 'Saving…',
      _Save.failed => "Couldn't save, retrying…",
    };
    final failed = _status == _Save.failed;
    // Narrow editor: the buttons shrink to fit instead of overflowing.
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          if (widget.floating)
            _icon(Icons.open_in_full_rounded, 'Back to app', _close)
          else
            _icon(
              widget.fullScreen
                  ? Icons.chevron_left_rounded
                  : Icons.close_rounded,
              widget.fullScreen ? 'Back to notes' : 'Close note',
              _close,
              boxed: true,
            ),
          SizedBox(width: widget.floating ? 2 : 12),
          Expanded(
            child: Semantics(
              container: true,
              liveRegion: true,
              // Narrow windows: the buttons leave no room for the status.
              child: LayoutBuilder(
                builder: (context, c) => c.maxWidth < 24
                    ? const SizedBox.shrink()
                    : Row(
                        children: [
                          Icon(
                            failed
                                ? Icons.cloud_off_rounded
                                : (_status == _Save.saving
                                      ? Icons.cloud_upload_outlined
                                      : Icons.cloud_done_outlined),
                            size: 17,
                            color: failed ? TC.roseD : TC.muted,
                            semanticLabel: c.maxWidth < 72 ? status : null,
                          ),
                          // Phones: room for the icon only.
                          if (c.maxWidth >= 72) ...[
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: inter(
                                  size: 13,
                                  weight: FontWeight.w500,
                                  color: failed ? TC.roseD : TC.muted,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: box.maxWidth - (widget.floating ? 46 : 56),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.onFloat != null)
                    _icon(
                      Icons.picture_in_picture_alt_rounded,
                      'Float on top',
                      () async {
                        // A browser only opens the little window straight from the tap, so
                        // don't wait for the save first there.
                        if (FloatWindow.instance.ownPane) {
                          widget.onFloat!(_note);
                          await _flush();
                        } else {
                          await _flush();
                          widget.onFloat!(_note);
                        }
                      },
                    ),
                  if (widget.onReload != null)
                    _icon(
                      Icons.refresh_rounded,
                      'Reload note',
                      _reloading ? () {} : _reload,
                    ),
                  if (!widget.floating) ...[
                    _icon(
                      _note.pinned
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                      _note.pinned ? 'Unpin' : 'Pin to top',
                      () => _change({'pinned': !_note.pinned}, now: true),
                      on: _note.pinned,
                    ),
                    _icon(
                      Icons.checklist_rounded,
                      _note.checklist
                          ? 'Turn into plain text'
                          : 'Turn into checklist',
                      _toggleChecklist,
                      on: _note.checklist,
                    ),
                    _icon(Icons.copy_rounded, 'Copy note', _copy),
                    _icon(
                      _note.archived
                          ? Icons.unarchive_outlined
                          : Icons.archive_outlined,
                      _note.archived ? 'Unarchive' : 'Archive',
                      () async {
                        await _flush();
                        widget.onToggleArchive(_note);
                      },
                    ),
                    _icon(
                      Icons.delete_outline_rounded,
                      'Move to trash',
                      () async {
                        await _flush();
                        widget.onTrash(_note);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tagsRow() => Wrap(
    spacing: 6,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final t in _note.tags)
        Container(
          height: 32,
          padding: const EdgeInsets.only(left: 12, right: 2),
          decoration: BoxDecoration(
            color: TC.veil,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('#$t', style: inter(size: 13, weight: FontWeight.w500)),
              Semantics(
                button: true,
                label: 'Remove tag $t',
                child: GestureDetector(
                  onTap: () => _change({
                    'tags': _note.tags.where((x) => x != t).toList(),
                  }, now: true),
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: Icon(Icons.close_rounded, size: 14, color: TC.muted),
                  ),
                ),
              ),
            ],
          ),
        ),
      // "+ Add tag": a dashed pill you type into.
      CustomPaint(
        painter: _DashedPill(TC.veil2),
        child: SizedBox(
          width: 116,
          height: 32,
          child: TextField(
            contextMenuBuilder: textMenu,
            controller: _tagInput,
            onSubmitted: _addTag,
            style: inter(size: 13, weight: FontWeight.w500),
            cursorColor: TC.ink,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
              hintText: '+ Add tag',
              hintStyle: inter(
                size: 13,
                weight: FontWeight.w500,
                color: TC.muted,
              ),
              border: InputBorder.none,
            ),
          ),
        ),
      ),
    ],
  );

  /// Colour picker: one row of circles, the chosen one ringed in ink. Spread
  /// across the width when they fit; on phones the row scrolls sideways.
  Widget _colors() => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      key: const ValueKey('note-colours'),
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: c.maxWidth),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: _colorCircles(),
        ),
      ),
    ),
  );

  List<Widget> _colorCircles() => [
    for (final e in noteColors.entries)
      Semantics(
        button: true,
        selected: _note.color == e.key,
        label: 'Colour ${e.key}',
        child: Tooltip(
          message: e.key == 'none' ? 'No colour' : e.key,
          child: GestureDetector(
            onTap: () => _change({'color': e.key}, now: true),
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: e.value ?? TC.card,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _note.color == e.key ? TC.ink : TC.veil2,
                      width: _note.color == e.key ? 3 : 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
  ];

  Widget _plainBody({required bool web}) {
    final hasCode = _body.text.contains('```');
    if (!hasCode) return _bodyField(web: web);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: _modeButton(
            _formatted ? 'Edit' : 'Done',
            _formatted ? Icons.edit_outlined : Icons.check_rounded,
            () => setState(() => _formatted = !_formatted),
          ),
        ),
        const SizedBox(height: 6),
        if (_formatted)
          PostBody(_body.text, collapsedLines: 1 << 30)
        else
          _bodyField(web: web),
      ],
    );
  }

  Widget _modeButton(String label, IconData icon, VoidCallback onTap) =>
      Pressable(
        onTap: onTap,
        label: label == 'Edit' ? 'Edit note text' : 'Show formatted',
        radius: 16,
        lift: false,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: TC.line),
          ),
          child: ExcludeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: TC.muted),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: inter(
                    size: 13,
                    weight: FontWeight.w800,
                    color: TC.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _bodyField({required bool web}) => TextField(
    contextMenuBuilder: textMenu,
    controller: _body,
    onChanged: (v) => _change({'body': v}),
    maxLines: null,
    minLines: 10,
    style: inter(size: web ? 17 : 16, height: web ? 1.7 : 1.6),
    cursorColor: TC.ink,
    decoration: InputDecoration.collapsed(
      hintText: 'Write your note…',
      hintStyle: inter(size: web ? 17 : 16, color: TC.muted),
    ),
  );

  Widget _checklist(Color bg) => SliverReorderableList(
    itemCount: _items.length,
    itemBuilder: (_, i) =>
        KeyedSubtree(key: ObjectKey(_items[i]), child: _checklistItem(i)),
    // The field moves into the lifted row, so close its keyboard first.
    onReorderStart: (i) => _itemFocus[i].unfocus(),
    onReorderItem: _moveItem,
    // The row being dragged: a shade off the note's colour, lifted.
    proxyDecorator: (child, _, _) => Material(
      color: Color.alphaBlend(TC.veil, bg),
      elevation: 6,
      borderRadius: BorderRadius.circular(12),
      child: child,
    ),
  );

  /// Handle, tick box, text, X. Long items wrap; the rest stays beside the
  /// first line. Only the handle drags, so the text can still be selected
  /// and the note scrolled.
  Widget _checklistItem(int i) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ReorderableDragStartListener(
        index: i,
        child: Semantics(
          label: 'Drag to move item',
          child: MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: Container(
              width: _itemHandle,
              height: _itemRow,
              alignment: Alignment.centerLeft,
              color: Colors.transparent, // the whole box can be grabbed
              child: Icon(
                Icons.drag_indicator_rounded,
                size: 20,
                color: TC.muted,
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        width: 34,
        height: _itemRow,
        child: Checkbox(
          value: _items[i].done,
          onChanged: (v) {
            setState(() => _items[i].done = v ?? false);
            _change({'body': ChecklistItem.format(_items)}, now: true);
          },
        ),
      ),
      const SizedBox(width: 4),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: (_itemRow - _itemLine) / 2,
          ),
          child: TextField(
            contextMenuBuilder: textMenu,
            controller: _itemText[i],
            focusNode: _itemFocus[i],
            onChanged: (v) {
              _items[i].text = v;
              _itemsChanged();
            },
            onSubmitted: (_) => _addItem(i),
            maxLines: null,
            // Not multiline: Enter must add the next item, never a line
            // break, since each saved line is one item.
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.next,
            inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
            style:
                inter(
                  size: 16,
                  height: _itemLine / 16,
                  color: _items[i].done ? TC.muted : TC.ink,
                ).copyWith(
                  decoration: _items[i].done
                      ? TextDecoration.lineThrough
                      : null,
                ),
            cursorColor: TC.ink,
            decoration: InputDecoration.collapsed(
              hintText: 'List item',
              hintStyle: inter(
                size: 16,
                height: _itemLine / 16,
                color: TC.muted,
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        height: _itemRow,
        child: Center(
          child: _icon(
            Icons.close_rounded,
            'Remove item',
            () => _removeItem(i),
            color: TC.muted,
          ),
        ),
      ),
    ],
  );

  Widget _addItemButton() => Align(
    alignment: Alignment.centerLeft,
    child: Pressable(
      onTap: () => _addItem(_items.length - 1),
      label: 'Add item',
      radius: 12,
      lift: false,
      child: SizedBox(
        height: 44,
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: _itemHandle),
              SizedBox(
                width: 34,
                child: Icon(Icons.add_rounded, size: 20, color: TC.muted),
              ),
              const SizedBox(width: 4),
              Text(
                'Add item',
                style: inter(
                  size: 15,
                  weight: FontWeight.w500,
                  color: TC.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// Bottom: colour circles, then "Edited … · N words".
  Widget _footer() {
    final done = _note.checklist ? _items.where((i) => i.done).length : 0;
    final words = _note.wordCount;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        widget.fullScreen ? 16 : 20,
        0,
        widget.fullScreen ? 16 : 20,
        widget.fullScreen ? 12 : 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _colors(),
          const SizedBox(height: 6),
          Text(
            _status == _Save.failed
                ? "Couldn't save. Trying again…"
                : 'Edited ${ago(_note.updatedAt)} · '
                      '$words ${words == 1 ? 'word' : 'words'}'
                      '${_note.checklist ? ' · $done/${_items.length} done' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: inter(
              size: 12,
              color: _status == _Save.failed ? TC.roseD : TC.muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Dashed rounded outline ("+ Add tag").
class _DashedPill extends CustomPainter {
  _DashedPill(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    ).deflate(0.75);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in (Path()..addRRect(rrect)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        canvas.drawPath(m.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedPill old) => old.color != color;
}
