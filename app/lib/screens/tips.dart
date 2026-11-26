import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../logic/cart.dart';
import '../theme.dart';
import 'common.dart';

/// Owner / manager: tips collected, apart from sales and revenue.
class TipsPage extends StatelessWidget {
  const TipsPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('البقشيش')),
        body: Load<Rec>(
          future: () => repo.tipReport(tenantId),
          builder: (c, r, reload) {
            Widget row(String l, num v) => Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [Expanded(child: Text(l, style: const TextStyle(color: Ds.muted))), Text('${money(v)} ج', style: const TextStyle(fontWeight: FontWeight.w700))]),
                );
            return ListView(padding: const EdgeInsets.all(12), children: [
              Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Expanded(child: Text('إجمالي البقشيش', style: TextStyle(color: Ds.muted))),
                    Text('${money(r['total'] as num)} ج', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                  ]),
                  row('نقدًا', r['cash'] as num),
                  row('بطاقة', r['card'] as num),
                  row('عدد الطلبات', r['count'] as num),
                ]),
              )),
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('البقشيش مش داخل في الإيراد ولا الضريبة ولا جرد الدرج.', style: TextStyle(color: Ds.muted, height: 1.6)),
              ),
            ]);
          },
        ),
      );
}
