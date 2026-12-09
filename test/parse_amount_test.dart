import 'package:flutter_test/flutter_test.dart';
import 'package:wizard_admin/widgets/accounting_ui.dart';

void main() {
  test('plain and grouped numbers', () {
    expect(parseAmount('1250.5'), 1250.5);
    expect(parseAmount('1,250.50'), 1250.5);
    expect(parseAmount(' 40 '), 40);
  });

  test('Arabic-Indic digits and decimal mark', () {
    expect(parseAmount('١٢٣٫٥'), 123.5);
    expect(parseAmount('١٬٢٥٠'), 1250);
  });

  test('text is not an amount', () {
    expect(parseAmount('abc'), isNull);
    expect(parseAmount(''), isNull);
  });
}
