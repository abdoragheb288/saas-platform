import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/offline_queue.dart';
import '../theme.dart';
import 'common.dart';

/// Shows how many orders wait on this device and sends them when the connection is back.
/// Draws nothing, and runs no timer, while the queue is empty.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({super.key, required this.repo, required this.tenantId, required this.queue, this.onSent});
  final Repo repo;
  final String tenantId;
  final OfflineQueue queue;
  final VoidCallback? onSent;
  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  Timer? timer;
  bool busy = false;
  int _n = 0;

  int get n => widget.queue.forTenant(widget.tenantId).length;

  Future<void> _send({bool manual = false}) async {
    if (busy || n == 0) return;
    setState(() => busy = true);
    final r = await widget.queue.flush(widget.repo, widget.tenantId);
    if (!mounted) return;
    setState(() { busy = false; _n = n; });
    if (r['sent']! > 0) {
      widget.onSent?.call();
      toast(context, r['shortfalls']! > 0 ? 'اتبعت ${r['sent']} طلب. فيه مخزون نزل تحت الصفر، راجعه من تقرير المخزون' : 'اتبعت ${r['sent']} طلب');
    } else if (manual) {
      toast(context, r['failed']! > 0 ? 'فيه طلب مرفوض من السيرفر، راجع الصنف' : 'لسه مفيش اتصال');
    }
    _arm();
  }

  void _arm() {
    timer?.cancel();
    timer = n == 0 ? null : Timer(const Duration(seconds: 30), _send);
  }

  @override
  void initState() {
    super.initState();
    _n = n;
    if (_n > 0) WidgetsBinding.instance.addPostFrameCallback((_) => _send());
  }

  @override
  void didUpdateWidget(OfflineBanner old) {
    super.didUpdateWidget(old);
    if (n != _n) { _n = n; _arm(); }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = n;
    if (count != _n) { _n = count; WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _arm(); }); }
    if (count == 0) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: Ds.warnSoft, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        const Icon(Icons.cloud_off_outlined, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text('$count طلب مستني الإرسال من الجهاز ده', style: const TextStyle(fontWeight: FontWeight.w600))),
        TextButton(onPressed: busy ? null : () => _send(manual: true), child: const Text('ابعت دلوقتي')),
      ]),
    );
  }
}
