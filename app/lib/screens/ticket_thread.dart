import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import 'common.dart';

/// Conversation on one support ticket. Staff can also add internal notes (hidden from the tenant by RLS).
Future<void> showTicketThread(BuildContext context, Repo repo, Rec ticket, {required bool staff, required bool canReply}) {
  return showDialog(context: context, builder: (_) => _Thread(repo: repo, ticket: ticket, staff: staff, canReply: canReply));
}

class _Thread extends StatefulWidget {
  const _Thread({required this.repo, required this.ticket, required this.staff, required this.canReply});
  final Repo repo;
  final Rec ticket;
  final bool staff, canReply;
  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  final ctl = TextEditingController();
  final scroll = ScrollController();
  bool internal = false;
  List<Rec>? msgs;
  String? error;
  StreamSubscription<void>? sub;
  int _seen = 0;

  @override
  void initState() {
    super.initState();
    _load();
    // Live: new messages appear without a refresh; while the thread is open they count as read.
    sub = widget.repo.changes(['ticket_messages']).listen((_) => _load());
  }

  @override
  void dispose() {
    sub?.cancel();
    ctl.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await widget.repo.ticketMessages(widget.ticket['id']);
      await widget.repo.markTicketRead(widget.ticket['id']);
      if (!mounted) return;
      setState(() { msgs = m; error = null; });
      if (m.length != _seen) {
        _seen = m.length;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = 'تعذر تحميل الرسائل');
    }
  }

  Future<void> _send() async {
    final t = ctl.text.trim();
    if (t.isEmpty) return;
    await guarded(context, () => widget.repo.addTicketMessage(widget.ticket['id'], t, fromStaff: widget.staff, internal: internal && widget.staff), () {
      ctl.clear();
      _load();
    });
  }

  Widget _body() {
    final m = msgs;
    if (error != null) return Empty(error!);
    if (m == null) return const Center(child: CircularProgressIndicator());
    if (m.isEmpty) return const Empty('لا توجد رسائل');
    return ListView(controller: scroll, children: [
      for (final x in m)
        Align(
          alignment: x['from_staff'] == true ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(10),
            constraints: const BoxConstraints(maxWidth: 320),
            decoration: BoxDecoration(
              color: x['internal'] == true ? Colors.amber.shade100 : (x['from_staff'] == true ? Colors.teal.shade50 : Colors.grey.shade200),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                '${x['author_name'] ?? (x['from_staff'] == true ? 'الدعم' : 'العميل')}${x['from_staff'] == true ? ' (الدعم)' : ''}',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.black54),
              ),
              if (x['internal'] == true) const Text('ملاحظة داخلية (لا يراها العميل)', style: TextStyle(fontSize: 11, color: Colors.orange)),
              Text('${x['body']}'),
              Text(_time(x['created_at']), style: const TextStyle(fontSize: 10, color: Colors.black38)),
            ]),
          ),
        ),
    ]);
  }

  String _time(dynamic v) {
    final d = DateTime.tryParse('$v')?.toLocal();
    if (d == null) return '';
    String t(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${t(d.month)}-${t(d.day)} ${t(d.hour)}:${t(d.minute)}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${widget.ticket['subject']}'),
        content: SizedBox(
          width: 460,
          height: 380,
          child: Column(children: [
            Expanded(child: _body()),
            if (widget.canReply) ...[
              if (widget.staff) CheckboxListTile(dense: true, value: internal, title: const Text('ملاحظة داخلية'), onChanged: (v) => setState(() => internal = v!)),
              Row(children: [
                Expanded(child: TextField(controller: ctl, onSubmitted: (_) => _send(), decoration: const InputDecoration(hintText: 'اكتب رسالة'))),
                IconButton(onPressed: _send, icon: const Icon(Icons.send)),
              ]),
            ],
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق'))],
      );
}

// Screenshot aid for the local demo build only (needs --dart-define=DEMO=true and AUTO_OPEN_TICKET=true).
const _autoOpen = bool.fromEnvironment('AUTO_OPEN_TICKET');
bool _opened = false;
void autoOpenTicket(BuildContext c, Repo repo, Rec x, {required bool staff, required bool canReply}) {
  if (!_autoOpen || _opened) return;
  _opened = true;
  WidgetsBinding.instance.addPostFrameCallback((_) => showTicketThread(c, repo, x, staff: staff, canReply: canReply));
}
