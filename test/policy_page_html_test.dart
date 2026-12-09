import 'package:flutter_test/flutter_test.dart';
import 'package:wizard_admin/utils/policy_page_html.dart';

void main() {
  test('typed text survives a save and reopen', () {
    const text = 'Terms & <rules>\nsecond line\n\nNew paragraph &amp; literal';
    final page = policyPageFromText(text, 'Terms', 'en');
    expect(page, isNot(contains('<rules>')));
    expect(textFromPolicyPage(page), text);
  });

  test('Arabic pages read right to left', () {
    expect(policyPageFromText('نص', 'الشروط', 'ar'), contains('dir="rtl"'));
  });

  test('uploaded HTML is not treated as typed text', () {
    expect(textFromPolicyPage('<html><body><p>x</p></body></html>'), isNull);
  });
}
