import 'dart:convert';

/// Wandelt einfachen Text mit wenigen Markdown-Zeichen in sicheres HTML.
///
/// Für Texte, die Betreiber unter `/admin` erfassen (Impressum,
/// Datenschutz …). Erlaubt sind nur:
///
///     # Überschrift / ## Unterüberschrift / ### kleinere Überschrift
///     - Aufzählung (auch „* “)
///     **fett**
///     [Linktext](https://…)   auch mailto: und tel:
///
/// Leerzeilen trennen Absätze; einfache Zeilenumbrüche bleiben erhalten
/// (Anschriften). Alles andere wird als Text ausgegeben – HTML aus der
/// Eingabe erscheint nie als HTML.
String renderMarkdown(String text) {
  final out = StringBuffer();
  final paragraph = <String>[];
  final list = <String>[];

  void flush() {
    if (paragraph.isNotEmpty) {
      out.write('<p>${paragraph.map(_inline).join('<br>')}</p>\n');
      paragraph.clear();
    }
    if (list.isNotEmpty) {
      out.write(
        '<ul>${list.map((i) => '<li>${_inline(i)}</li>').join()}</ul>\n',
      );
      list.clear();
    }
  }

  for (final raw in const LineSplitter().convert(text)) {
    final line = raw.trimRight();
    final trimmed = line.trimLeft();
    if (trimmed.isEmpty) {
      flush();
      continue;
    }
    final heading = RegExp(r'^(#{1,3})\s+(.*)$').firstMatch(trimmed);
    if (heading != null) {
      flush();
      // Die Seite hat schon ein <h1>: „#“ wird <h2>.
      final level = heading.group(1)!.length + 1;
      out.write('<h$level>${_inline(heading.group(2)!)}</h$level>\n');
      continue;
    }
    final item = RegExp(r'^[-*]\s+(.*)$').firstMatch(trimmed);
    if (item != null) {
      if (paragraph.isNotEmpty) flush();
      list.add(item.group(1)!);
      continue;
    }
    if (list.isNotEmpty) {
      // Eingerückte Folgezeile gehört zum letzten Punkt.
      if (line.startsWith(' ')) {
        list[list.length - 1] = '${list.last} $trimmed';
        continue;
      }
      flush();
    }
    paragraph.add(trimmed);
  }
  flush();
  return out.toString();
}

final _link = RegExp(
  r'\[([^\]\n]+)\]\(((?:https?://|mailto:|tel:)[^\s)]+)\)',
  caseSensitive: false,
);
final _bold = RegExp(r'\*\*(.+?)\*\*');

/// Wie [HtmlEscape], aber ohne „/“ – sonst fände [_link] kein „https://“.
const _escape = HtmlEscape(
  HtmlEscapeMode(escapeLtGt: true, escapeQuot: true, escapeApos: true),
);

String _inline(String text) {
  final escaped = _escape.convert(text);
  return escaped
      .replaceAllMapped(
        _link,
        (m) =>
            '<a href="${m.group(2)}" rel="noopener noreferrer">${m.group(1)}</a>',
      )
      .replaceAllMapped(_bold, (m) => '<strong>${m.group(1)}</strong>');
}
