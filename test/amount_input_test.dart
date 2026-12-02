import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paisa_flow/core/amount_input.dart';

/// Types [text] one character at a time, as a person would, and returns
/// what the field shows and where the caret sits.
(String, int) _type(String text, {bool indian = true, bool decimals = true}) {
  final formatter = AmountInputFormatter(indian: indian, decimals: decimals);
  var value = const TextEditingValue();
  for (final ch in text.split('')) {
    final at = value.selection.baseOffset.clamp(0, value.text.length);
    final typed = value.text.replaceRange(at, at, ch);
    value = formatter.formatEditUpdate(
      value,
      TextEditingValue(
        text: typed,
        selection: TextSelection.collapsed(offset: at + 1),
      ),
    );
  }
  return (value.text, value.selection.baseOffset);
}

void main() {
  group('grouping', () {
    test('lakh style, as Nepal writes it', () {
      expect(groupDigits('1200000'), '12,00,000');
      expect(groupDigits('85000'), '85,000');
      expect(groupDigits('999'), '999');
      expect(groupDigits('1234.5'), '1,234.5');
    });

    test('thousands for the other currencies', () {
      expect(groupDigits('1200000', indian: false), '1,200,000');
      expect(groupDigits('85000', indian: false), '85,000');
    });
  });

  group('typing', () {
    test('the separators appear as you go', () {
      expect(_type('1200000').$1, '12,00,000');
      expect(_type('1200000', indian: false).$1, '1,200,000');
    });

    test('the caret stays after the last digit typed', () {
      final (text, caret) = _type('85000');
      expect(text, '85,000');
      expect(caret, 6);
    });

    test('paisa still go through', () {
      expect(_type('1250.75').$1, '1,250.75');
      // A third decimal is refused, not swallowed.
      expect(_type('1250.755').$1, '1,250.75');
    });

    test('a whole-number field refuses the point', () {
      expect(_type('1200.', decimals: false).$1, '1,200');
    });

    test('what is typed still reads back as a number', () {
      expect(readAmount(_type('1200000').$1).value, 1200000);
      expect(readAmount(_type('1250.75').$1).value, 1250.75);
    });
  });
}
