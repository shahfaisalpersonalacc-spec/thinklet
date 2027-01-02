import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'phone_text.dart';
import 'theme.dart';
import 'widgets/common.dart';

/// One piece of a post: plain text, or a code block (with its language
/// label from ```lang, if any).
class PostPart {
  const PostPart.text(this.text) : code = false, lang = '';
  const PostPart.code(this.text, {this.lang = ''}) : code = true;
  final String text;
  final bool code;
  final String lang;
}

final _fence = RegExp(r'```([^\n`]*)\n?([\s\S]*?)(?:```|$)');

// First line of a pasted command or snippet.
final _codeStart = RegExp(
  r'^(curl |wget |http |https?://\S+\s*$|(GET|POST|PUT|PATCH|DELETE) /|\$ |'
  r'npm |npx |yarn |pnpm |git |flutter |dart |docker |kubectl |pip |python |'
  r'node |SELECT |INSERT |UPDATE |CREATE |import |export |const |let |var |'
  r'function |class |def |fn |func |package |#include|<\?php|<!DOCTYPE|<html|'
  r'[{\[]\s*$|[{\[]\s*")',
  caseSensitive: false,
);

/// Whether a whole post (with no ``` fences) reads like code or a command:
/// it starts like one, or several lines are indented or end in ; { } ,
bool looksLikeCode(String s) {
  final t = s.trimLeft();
  if (_codeStart.hasMatch(t)) return true;
  final lines = s.split('\n').where((l) => l.trim().isNotEmpty).toList();
  if (lines.length < 3) return false;
  final codey = lines
      .where(
        (l) =>
            l.startsWith('  ') ||
            l.startsWith('\t') ||
            RegExp(r'[;{}]\s*$|\\\s*$').hasMatch(l),
      )
      .length;
  return codey >= 2 && codey * 2 >= lines.length;
}

/// Splits a post into text and code parts. ```fenced``` blocks are code (an
/// unclosed fence runs to the end); a post with no fences that looks like
/// code is one code block.
List<PostPart> postParts(String body) {
  if (!body.contains('```')) {
    return [looksLikeCode(body) ? PostPart.code(body) : PostPart.text(body)];
  }
  final parts = <PostPart>[];
  var at = 0;
  for (final m in _fence.allMatches(body)) {
    final before = body.substring(at, m.start).trim();
    if (before.isNotEmpty) parts.add(PostPart.text(before));
    final code = m.group(2)!.replaceFirst(RegExp(r'\n$'), '');
    if (code.trim().isNotEmpty) {
      parts.add(PostPart.code(code, lang: m.group(1)!.trim()));
    }
    at = m.end;
  }
  final rest = body.substring(at).trim();
  if (rest.isNotEmpty) parts.add(PostPart.text(rest));
  return parts;
}

/// @username at the start of a word (not emails), like the server's rule.
final _mention = RegExp(r'(?<=^|[^\w@.])@[A-Za-z0-9_.]{3,20}');

/// [text] with @mentions in bold berry.
TextSpan withMentions(String text) {
  final spans = <TextSpan>[];
  var last = 0;
  for (final m in _mention.allMatches(text)) {
    if (m.start > last) {
      spans.add(TextSpan(text: text.substring(last, m.start)));
    }
    spans.add(
      TextSpan(
        text: m[0],
        style: TextStyle(color: TC.berryD, fontWeight: FontWeight.w800),
      ),
    );
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(children: spans);
}

/// Monospace style for code.
TextStyle mono({double size = 13, Color? color}) => TextStyle(
  fontFamily: 'DMMono',
  fontFamilyFallback: const ['RobotoMono', 'monospace'],
  fontSize: size,
  height: 1.55,
  color: color ?? TC.ink,
);

const _codeBg = Color(0xFF1B1C30);
const _codeBar = Color(0xFF272A4A);
const _codeInk = Color(0xFFF2F3FF);
const _codeMuted = Color(0xFFB9BDDD);
const _lights = [Color(0xFFFF7EB0), Color(0xFFFFCE3A), Color(0xFF2ED69A)];

/// A post's text and code blocks. Long posts show the first [collapsedLines]
/// lines with "Show more".
class PostBody extends StatefulWidget {
  const PostBody(this.body, {super.key, this.collapsedLines = 14});
  final String body;
  final int collapsedLines;

  @override
  State<PostBody> createState() => _PostBodyState();
}

class _PostBodyState extends State<PostBody> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final lines = '\n'.allMatches(widget.body).length + 1;
    final long = lines > widget.collapsedLines;
    final shown = !long || _expanded
        ? widget.body
        : widget.body.split('\n').take(widget.collapsedLines).join('\n');
    final parts = postParts(shown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, p) in parts.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          p.code
              ? CodeBlock(p.text, lang: p.lang)
              : SelectableText.rich(
                  contextMenuBuilder: textMenu,
                  withMentions(p.text),
                  style: inter(size: 15, height: 1.55),
                ),
        ],
        if (long)
          Align(
            alignment: Alignment.centerLeft,
            child: Pressable(
              onTap: () => setState(() => _expanded = !_expanded),
              label: _expanded ? 'Show less' : 'Show more',
              radius: 12,
              lift: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: ExcludeSemantics(
                  child: Text(
                    _expanded ? 'Show less' : 'Show more ($lines lines)',
                    style: inter(
                      size: 13,
                      weight: FontWeight.w800,
                      color: TC.berryD,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// A code block: monospace, whitespace kept, long lines scroll sideways,
/// and its own Copy button.
class CodeBlock extends StatefulWidget {
  const CodeBlock(this.code, {super.key, this.lang = ''});
  final String code;
  final String lang;

  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  bool _copied = false;
  Timer? _t;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _t?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.code));
    setState(() => _copied = true);
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.lang.isNotEmpty
        ? widget.lang.toLowerCase()
        : (widget.code.trimLeft().toLowerCase().startsWith('curl ')
              ? 'curl'
              : 'code');
    return Container(
      decoration: BoxDecoration(
        color: _codeBg,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: _codeBar,
            padding: const EdgeInsets.only(left: 14, right: 2),
            child: Row(
              children: [
                for (final c in _lights)
                  Container(
                    width: 9,
                    height: 9,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                  ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(label, style: mono(size: 12, color: _codeMuted)),
                ),
                Pressable(
                  onTap: _copy,
                  label: _copied ? 'Copied' : 'Copy code',
                  radius: 12,
                  lift: false,
                  child: SizedBox(
                    height: 36,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: ExcludeSemantics(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _copied
                                  ? Icons.check_rounded
                                  : Icons.copy_rounded,
                              size: 14,
                              color: _codeInk,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _copied ? 'Copied' : 'Copy code',
                              style: inter(
                                size: 12,
                                weight: FontWeight.w800,
                                color: _codeInk,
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
          ),
          Divider(height: 1, thickness: 1.5, color: _codeBar),
          Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              child: SelectableText(
                widget.code,
                contextMenuBuilder: textMenu,
                style: mono(color: _codeInk),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
