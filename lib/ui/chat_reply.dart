part of 'app.dart';

class _ChatReplyText extends StatelessWidget {
  const _ChatReplyText(this.text);

  final String text;

  static final _heading = RegExp(
    r'^(?:#{1,3}\s+(.+)|\*\*((?:(?!\*\*).)+)\*\*)$',
  );
  static final _bullet = RegExp(r'^([-*•]|\d+[.)])\s+(.+)$');
  static const _currency = r'(?:₱\s*|\bPHP\s*)';
  static const _amount = r'(?:\d{1,3}(?:,\d{3})+|\d+)(?:\.\d{1,2})?';
  static final _emphasis = RegExp(
    '\\*\\*(.+?)\\*\\*|$_currency$_amount(?:[ \\t]*[–—-][ \\t]*(?:$_currency)?$_amount)?',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final bodyStyle = Theme.of(context).textTheme.bodyMedium!
        .copyWith(height: 1.38);
    final blocks = <Widget>[];
    final paragraph = <String>[];

    Widget richText(String line, TextStyle style) {
      final spans = <TextSpan>[];
      var start = 0;
      for (final match in _emphasis.allMatches(line)) {
        if (match.start > start) {
          spans.add(TextSpan(text: line.substring(start, match.start)));
        }
        spans.add(
          TextSpan(
            text: match[1] ?? match[0],
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        );
        start = match.end;
      }
      if (spans.isEmpty) return Text(line, style: style);
      if (start < line.length) spans.add(TextSpan(text: line.substring(start)));
      return Text.rich(TextSpan(children: spans), style: style);
    }

    void finishParagraph() {
      if (paragraph.isEmpty) return;
      blocks.add(richText(paragraph.join('\n'), bodyStyle));
      paragraph.clear();
    }

    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        finishParagraph();
      } else if (_heading.firstMatch(line) case final match?) {
        finishParagraph();
        final first = blocks.isEmpty;
        blocks.add(
          Padding(
            padding: EdgeInsets.only(top: first ? 0 : 4),
            child: Semantics(
              header: true,
              child: richText(
                (match[1] ?? match[2])!,
                bodyStyle.copyWith(
                  fontWeight: first ? FontWeight.w800 : FontWeight.w700,
                ),
              ),
            ),
          ),
        );
      } else if (_bullet.firstMatch(line) case final match?) {
        finishParagraph();
        final marker = match[1]!;
        blocks.add(
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(marker.length == 1 ? '•' : marker, style: bodyStyle),
              Expanded(child: richText(match[2]!, bodyStyle)),
            ],
          ),
        );
      } else {
        paragraph.add(line);
      }
    }
    finishParagraph();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: blocks,
    );
  }
}
