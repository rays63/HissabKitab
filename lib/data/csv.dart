/// Reading and writing the comma-separated files a spreadsheet makes:
/// quoted fields, doubled quotes inside them, and separators or line
/// breaks that sit inside a quoted value.
library;

/// One table as CSV text, with a header row. Numbers are written plain so
/// a spreadsheet adds them up; anything with a comma, quote or line break
/// is quoted.
String writeCsv(List<String> headers, List<List<Object>> rows) {
  final out = StringBuffer();
  void line(List<Object> cells) {
    out.writeln([for (final cell in cells) _field(cell)].join(','));
  }

  line(headers);
  for (final row in rows) {
    line(row);
  }
  return out.toString();
}

String _field(Object cell) {
  if (cell is num) {
    // No thousands separators: they would split the cell in two.
    return cell == cell.roundToDouble() && cell.abs() < 1e15
        ? cell.toInt().toString()
        : '$cell';
  }
  final text = '$cell';
  if (!text.contains(RegExp('[",\n\r]'))) return text;
  return '"${text.replaceAll('"', '""')}"';
}

/// Rows from CSV (or tab- or semicolon-separated) text. A quoted field may
/// hold the separator, a line break, or a `""` escaped quote.
List<List<String>> readCsv(String text, {String? separator}) {
  final body = text.startsWith('﻿') ? text.substring(1) : text;
  final delimiter = separator ?? _separatorOf(body);
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  var i = 0;
  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    rows.add(row);
    row = <String>[];
  }

  while (i < body.length) {
    final char = body[i];
    if (quoted) {
      if (char == '"') {
        if (i + 1 < body.length && body[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(char);
      }
    } else if (char == '"') {
      quoted = true;
    } else if (char == delimiter) {
      endCell();
    } else if (char == '\n') {
      endRow();
    } else if (char == '\r') {
      // Part of \r\n, or a lone carriage return: either ends the row.
      if (i + 1 < body.length && body[i + 1] == '\n') i++;
      endRow();
    } else {
      cell.write(char);
    }
    i++;
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

/// Whichever of tab, semicolon or comma the file leans on, counting only
/// what falls outside quotes.
String _separatorOf(String text) {
  final counts = {'\t': 0, ';': 0, ',': 0};
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final char = text[i];
    if (char == '"') {
      quoted = !quoted;
    } else if (!quoted && counts.containsKey(char)) {
      counts[char] = counts[char]! + 1;
    }
  }
  if (counts['\t']! > 0) return '\t';
  if (counts[';']! > counts[',']!) return ';';
  return ',';
}
