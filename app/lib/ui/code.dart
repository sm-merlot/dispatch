import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:re_highlight/languages/bash.dart';
import 'package:re_highlight/languages/css.dart';
import 'package:re_highlight/languages/dart.dart';
import 'package:re_highlight/languages/diff.dart';
import 'package:re_highlight/languages/dockerfile.dart';
import 'package:re_highlight/languages/go.dart';
import 'package:re_highlight/languages/ini.dart';
import 'package:re_highlight/languages/javascript.dart';
import 'package:re_highlight/languages/json.dart';
import 'package:re_highlight/languages/lua.dart';
import 'package:re_highlight/languages/python.dart';
import 'package:re_highlight/languages/sql.dart';
import 'package:re_highlight/languages/swift.dart';
import 'package:re_highlight/languages/typescript.dart';
import 'package:re_highlight/languages/xml.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:re_highlight/styles/github-dark.dart';
import 'package:re_highlight/styles/github.dart';

import 'found.dart';
import '../words/tr.dart';

/// A part of a message: plain text, or code from between ``` fences.
class Piece {
  const Piece.text(this.text) : language = null;
  const Piece.code(this.text, String this.language);
  final String text;

  /// What the fence says, perhaps nothing. Null for plain text.
  final String? language;
  bool get isCode => language != null;
}

// Without a closing fence the code runs to the end: the message was cut off.
final _fence = RegExp(r'^[ \t]*```[ \t]*([\w+#.-]*)[^\n`]*\n(.*?)(?:\n?^[ \t]*```[ \t]*$|(?![\s\S]))',
    multiLine: true, dotAll: true);

/// Splits a message at its code blocks.
List<Piece> pieces(String body) {
  final out = <Piece>[];
  void text(String s) {
    // Only the line breaks around a block go, not a first line's indent.
    final t = s.replaceFirst(RegExp(r'^(?:[ \t]*\n)+'), '').trimRight();
    if (t.isNotEmpty) out.add(Piece.text(t));
  }

  var at = 0;
  for (final m in _fence.allMatches(body)) {
    if (m[2]!.trim().isEmpty) continue;
    text(body.substring(at, m.start));
    out.add(Piece.code(m[2]!.trimRight(), m[1]!.toLowerCase()));
    at = m.end;
  }
  if (at == 0) return [Piece.text(body)];
  text(body.substring(at));
  return out;
}

const codeStyle = TextStyle(
  fontFamily: 'Menlo', // Apple's; Android knows its own by "monospace"
  fontFamilyFallback: ['monospace', 'Courier'],
);

final _languages = {
  for (final n in ['bash', 'shell', 'sh', 'zsh', 'console']) n: langBash,
  'css': langCss,
  'dart': langDart,
  'diff': langDiff,
  'patch': langDiff,
  'dockerfile': langDockerfile,
  'go': langGo,
  for (final n in ['ini', 'toml', 'conf']) n: langIni,
  for (final n in ['javascript', 'js', 'jsx']) n: langJavascript,
  'json': langJson,
  'lua': langLua,
  for (final n in ['python', 'py']) n: langPython,
  'sql': langSql,
  'swift': langSwift,
  for (final n in ['typescript', 'ts', 'tsx']) n: langTypescript,
  for (final n in ['xml', 'html']) n: langXml,
  for (final n in ['yaml', 'yml']) n: langYaml,
};
final _highlight = Highlight()..registerLanguages(_languages);

TextSpan colouredCode(String code, String language, TextStyle style, Brightness brightness) {
  if (_languages.containsKey(language)) {
    try {
      final renderer = TextSpanRenderer(style, brightness == Brightness.dark ? githubDarkTheme : githubTheme);
      _highlight.highlight(code: code, language: language).render(renderer);
      if (renderer.span case final span?) return span;
    } catch (_) {
      // Colours are an extra: the code itself must always show.
    }
  }
  return TextSpan(text: code, style: style);
}

/// Code in a box of its own, with a button that copies it.
class CodeBlock extends StatefulWidget {
  const CodeBlock(this.code, this.language, {super.key, this.find});
  final Find? find;
  final String code;
  final String language;

  @override
  State<CodeBlock> createState() => _CodeBlockState();
}

class _CodeBlockState extends State<CodeBlock> {
  final _scroll = ScrollController();
  TextSpan? _span;
  Timer? _copied;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _span = null;
  }

  @override
  void didUpdateWidget(CodeBlock old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code || old.language != widget.language) _span = null;
  }

  @override
  void dispose() {
    _copied?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    _copied?.cancel();
    setState(() => _copied = Timer(const Duration(seconds: 2), () => setState(() => _copied = null)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final span = _span ??= colouredCode(widget.code, widget.language,
        codeStyle.copyWith(color: scheme.onSurface, fontSize: 13, height: 1.45), theme.brightness);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 12),
              Expanded(
                child: Text(widget.language, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
              ),
              TextButton.icon(
                onPressed: _copy,
                style: TextButton.styleFrom(foregroundColor: muted),
                icon: Icon(_copied == null ? Icons.copy : Icons.check, size: 16),
                label: Text(_copied == null ? tr('Copy') : tr('Copied')),
              ),
            ],
          ),
          // Long lines scroll: a wrapped command is hard to read.
          Scrollbar(
            controller: _scroll,
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: FoundText(span, find: widget.find),
            ),
          ),
        ],
      ),
    );
  }
}
