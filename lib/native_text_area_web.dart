import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'native_text_area.dart';
import 'theme.dart';

final _shown = <TextEditingController, _NativeTextAreaState>{};

Widget nativeTextAreaView(NativeTextArea config) =>
    _NativeTextAreaView(config: config);

void focusNativeTextArea(TextEditingController controller) =>
    _shown[controller]?._focus();

class _NativeTextAreaView extends StatefulWidget {
  const _NativeTextAreaView({required this.config});
  final NativeTextArea config;

  @override
  State<_NativeTextAreaView> createState() => _NativeTextAreaState();
}

class _NativeTextAreaState extends State<_NativeTextAreaView> {
  web.HTMLTextAreaElement? _el;
  bool _pushing = false; // the box itself is updating the controller
  late double _height = _minHeight;
  late final JSFunction _onInputJs = ((web.Event _) => _onInput()).toJS;
  NativeTextArea get _c => widget.config;
  double get _lineHeight =>
      (_c.style.fontSize ?? 16) * (_c.style.height ?? 1.5);
  double get _minHeight => _c.minLines * _lineHeight;
  double get _maxHeight =>
      _c.maxHeight ??
      (_c.maxLines == null ? double.infinity : _c.maxLines! * _lineHeight);

  @override
  void initState() {
    super.initState();
    _c.controller.addListener(_fromController);
    _shown[_c.controller] = this;
  }

  @override
  void didUpdateWidget(_NativeTextAreaView old) {
    super.didUpdateWidget(old);
    if (old.config.controller != _c.controller) {
      old.config.controller.removeListener(_fromController);
      if (_shown[old.config.controller] == this) {
        _shown.remove(old.config.controller);
      }
      _c.controller.addListener(_fromController);
      _shown[_c.controller] = this;
      _fromController();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    _c.controller.removeListener(_fromController);
    if (_shown[_c.controller] == this) _shown.remove(_c.controller);
    _el?.removeEventListener('input', _onInputJs);
    super.dispose();
  }

  void _created(Object element) {
    final el = element as web.HTMLTextAreaElement;
    _el = el;
    el.className = 'tl-native';
    el.value = _c.controller.text;
    el.addEventListener('input', _onInputJs);
    _applyStyle();
    // Not in the page yet: measure once it is (and again after fonts load).
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    Future.delayed(const Duration(milliseconds: 300), _measure);
  }

  void _onInput() {
    final el = _el;
    if (el == null) return;
    _pushing = true;
    _c.controller.value = TextEditingValue(
      text: el.value,
      selection: TextSelection(
        baseOffset: el.selectionStart,
        extentOffset: el.selectionEnd,
      ),
    );
    _pushing = false;
    _c.onChanged?.call(el.value);
    _measure();
  }

  /// The app changed the text (voice, Clear, a picked @name…).
  void _fromController() {
    final el = _el;
    if (_pushing || el == null) return;
    final v = _c.controller.value;
    if (el.value == v.text) return;
    el.value = v.text;
    if (v.selection.isValid) {
      el.setSelectionRange(v.selection.start, v.selection.end);
    }
    _measure();
  }

  void _focus() {
    final el = _el;
    if (el == null) return;
    el.focus();
    final s = _c.controller.selection;
    if (s.isValid) el.setSelectionRange(s.start, s.end);
  }

  /// Grows the box with its text, between its min and max height.
  void _measure() {
    final el = _el;
    if (el == null || !mounted || _c.expands) return;
    final was = el.style.height;
    el.style.height = '0px';
    final content = el.scrollHeight.toDouble();
    el.style.height = was;
    if (content <= 0) return; // not laid out yet
    final h = content.clamp(_minHeight, _maxHeight).toDouble();
    if ((h - _height).abs() > 0.5) setState(() => _height = h);
  }

  static String _css(Color c) =>
      'rgba(${(c.r * 255).round()}, ${(c.g * 255).round()}, '
      '${(c.b * 255).round()}, ${c.a.toStringAsFixed(3)})';

  void _applyStyle() {
    final el = _el;
    if (el == null) return;
    final s = _c.style;
    final mono = (s.fontFamily ?? '').contains('Mono');
    el.placeholder = _c.hint ?? '';
    if (_c.label != null) el.setAttribute('aria-label', _c.label!);
    final css = <String, String>{
      'width': '100%',
      'height': '100%',
      'box-sizing': 'border-box',
      'margin': '0',
      'padding': '0',
      'border': 'none',
      'outline': 'none',
      'resize': 'none',
      'background': 'transparent',
      'overflow-y': 'auto',
      'color': _css(s.color ?? TC.text),
      'caret-color': _css(TC.berry),
      '--ph': _css(_c.hintColor ?? TC.muted),
      'font-family': mono
          ? "'RobotoMono', ui-monospace, Menlo, monospace"
          : "'Geist', system-ui, -apple-system, 'Segoe UI', sans-serif",
      'font-size': '${s.fontSize ?? 16}px',
      'line-height': '${s.height ?? 1.5}',
      'font-weight': '${s.fontWeight?.value ?? 400}',
      // Flutter turns these off for its own page; the box needs them back.
      'user-select': 'text',
      '-webkit-user-select': 'text',
      'touch-action': 'auto',
      'pointer-events': 'auto',
    };
    css.forEach((k, v) => el.style.setProperty(k, v));
  }

  @override
  Widget build(BuildContext context) {
    _applyStyle(); // picks up theme changes
    final Widget box = TapRegion(
      groupId: _c.controller,
      // Phones keep the keyboard up when you tap elsewhere; close it the
      // way a Flutter TextField does.
      onTapOutside: (_) => _el?.blur(),
      child: HtmlElementView.fromTagName(
        tagName: 'textarea',
        onElementCreated: _created,
      ),
    );
    if (_c.expands) return box;
    return SizedBox(height: _height, child: box);
  }
}
