import 'dart:convert';

/// Marks a page written as plain text in the portal, so it reopens as text.
const _marker = '<meta name="generator" content="wizard-portal-text">';

/// Wraps typed text as a readable page: a blank line starts a new paragraph.
String policyPageFromText(String text, String title, String lang) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  final paragraphs = text
      .replaceAll('\r\n', '\n')
      .trim()
      .split(RegExp(r'\n\s*\n'))
      .map((p) => '<p>${escape.convert(p.trim()).replaceAll('\n', '<br>\n')}</p>')
      .join('\n');
  return '''<!DOCTYPE html>
<html lang="$lang" dir="${lang == 'ar' ? 'rtl' : 'ltr'}">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
$_marker
<title>${escape.convert(title)}</title>
<style>body{font-family:system-ui,sans-serif;line-height:1.6;margin:0;padding:16px;overflow-wrap:break-word}</style>
</head>
<body>
$paragraphs
</body>
</html>
''';
}

/// The typed text of a page made by [policyPageFromText]; null for any other.
String? textFromPolicyPage(String page) {
  if (!page.contains(_marker)) return null;
  return RegExp(r'<p>(.*?)</p>', dotAll: true)
      .allMatches(page)
      .map((m) => m[1]!
          .replaceAll('<br>\n', '\n')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&'))
      .join('\n\n');
}
