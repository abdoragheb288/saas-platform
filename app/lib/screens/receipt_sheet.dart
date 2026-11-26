import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../data/receipt_out.dart';
import '../theme.dart';
import 'common.dart';

/// Receipt preview with copy, share (share sheet or WhatsApp) and print (80 mm page).
Future<void> showReceiptSheet(BuildContext context, String text) => showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (ctx) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 18),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Flexible(child: SingleChildScrollView(child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: Ds.line)),
            child: Text(text, style: const TextStyle(height: 1.6, fontSize: 14)),
          ))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: () async { await Clipboard.setData(ClipboardData(text: text)); if (ctx.mounted) toast(ctx, 'اتنسخ الإيصال'); }, icon: const Icon(Icons.copy, size: 18), label: const FittedBox(child: Text('نسخ')))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(onPressed: () => shareReceiptText(text), icon: const Icon(Icons.ios_share, size: 18), label: const FittedBox(child: Text('مشاركة')))),
            const SizedBox(width: 8),
            Expanded(child: FilledButton.icon(onPressed: () => printReceiptText(text), icon: const Icon(Icons.print_outlined, size: 18), label: const FittedBox(child: Text('طباعة')))),
          ]),
        ]),
      )),
    );
