import 'receipt_out_stub.dart' if (dart.library.js_interop) 'receipt_out_web.dart' as impl;

/// Share the receipt text through the phone's share sheet when there is one, otherwise open WhatsApp with the text.
Future<void> shareReceiptText(String text) => impl.shareText(text);

/// Open a narrow (80 mm) printable page with the receipt and start the browser print dialog.
void printReceiptText(String text) => impl.printText(text);

/// The printable page, kept apart from the browser call so it can be checked.
String receiptHtml(String text) {
  final esc = text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  return '<!doctype html><html lang="ar" dir="rtl"><head><meta charset="utf-8"><title>إيصال</title>'
      '<style>@page{size:80mm auto;margin:4mm}body{margin:0;font:14px/1.6 Tahoma,Arial,sans-serif;color:#000}'
      'pre{white-space:pre-wrap;font:inherit;margin:0;width:72mm}</style></head><body><pre>$esc</pre>'
      '<script>window.onload=function(){window.print()}</script></body></html>';
}
