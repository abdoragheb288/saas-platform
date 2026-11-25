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
  bool internal = false;
  late Future<List<Rec>> f = widget.repo.ticketMessages(widget.ticket['id']);

  Future<void> _send() async {
    final t = ctl.text.trim();
    if (t.isEmpty) return;
    await guarded(context, () => widget.repo.addTicketMessage(widget.ticket['id'], t, fromStaff: widget.staff, internal: internal && widget.staff), () {
      ctl.clear();
      setState(() { f = widget.repo.ticketMessages(widget.ticket['id']); });
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('${widget.ticket['subject']}'),
        content: SizedBox(
          width: 460,
          height: 380,
          child: Column(children: [
            Expanded(
              child: FutureBuilder<List<Rec>>(
                future: f,
                builder: (c, s) {
                  if (!s.hasData) return const Center(child: CircularProgressIndicator());
                  final m = s.data!;
                  if (m.isEmpty) return const Empty('لا توجد رسائل');
                  return ListView(children: [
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
                            if (x['internal'] == true) const Text('ملاحظة داخلية (لا يراها العميل)', style: TextStyle(fontSize: 11, color: Colors.orange)),
                            Text('${x['body']}'),
                          ]),
                        ),
                      ),
                  ]);
                },
              ),
            ),
            if (widget.canReply) ...[
              if (widget.staff) CheckboxListTile(dense: true, value: internal, title: const Text('ملاحظة داخلية'), onChanged: (v) => setState(() => internal = v!)),
              Row(children: [
                Expanded(child: TextField(controller: ctl, decoration: const InputDecoration(hintText: 'اكتب رسالة'))),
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
