import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;
import 'receipt_out.dart';

Future<void> shareText(String text) async {
  final nav = web.window.navigator;
  if ((nav as JSObject).has('share')) {
    try {
      await nav.share(web.ShareData(text: text)).toDart;
      return;
    } catch (_) {}
  }
  web.window.open('https://wa.me/?text=${Uri.encodeComponent(text)}', '_blank');
}

void printText(String text) {
  final blob = web.Blob([receiptHtml(text).toJS].toJS, web.BlobPropertyBag(type: 'text/html;charset=utf-8'));
  web.window.open(web.URL.createObjectURL(blob), '_blank');
}
