// ignore: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;

/// Coming back from a payment page: the address carries `invoice=<id>`.
int? _returnedInvoice = int.tryParse(Uri.base.queryParameters['invoice'] ?? '');

int? get returnedInvoiceId => _returnedInvoice;

/// Takes the id once, and cleans the address so a reload does not repeat it.
int? takeReturnedInvoice() {
  final id = _returnedInvoice;
  if (id != null) {
    _returnedInvoice = null;
    html.window.history.replaceState(null, '', Uri.base.path);
  }
  return id;
}

/// This app's address, for a payment page to come back to.
String appReturnUrl() =>
    Uri(scheme: Uri.base.scheme, host: Uri.base.host, port: Uri.base.port, path: Uri.base.path)
        .toString();

/// Opens a payment page in this tab.
void openInThisTab(String url) => html.window.location.assign(url);

/// Saves a file the server returned.
void saveFile(List<int> bytes, String contentType, String name) {
  final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes], contentType));
  html.AnchorElement(href: url)
    ..download = name
    ..click();
  html.Url.revokeObjectUrl(url);
}
