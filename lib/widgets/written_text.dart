import 'package:flutter/material.dart';

import '../utils/locale_format.dart';

/// Text a person wrote, possibly in one language only: it reads in its own
/// direction while staying on the interface's side.
class WrittenText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  /// For things to copy, such as an account number.
  final bool selectable;
  const WrittenText(this.text, {super.key, this.style, this.selectable = false});

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      width: double.infinity,
      child: selectable
          ? SelectableText(text,
              style: style,
              textDirection: contentDirection(text),
              textAlign: rtl ? TextAlign.right : TextAlign.left)
          : Text(text,
              style: style,
              textDirection: contentDirection(text),
              textAlign: rtl ? TextAlign.right : TextAlign.left),
    );
  }
}
