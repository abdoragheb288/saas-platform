import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../features.dart';
import '../theme.dart';
import 'expenses.dart';
import 'modifiers.dart';
import 'tips.dart';
import 'retail_pack.dart';
import 'clothing_pack.dart';
import 'perfume_pack.dart';
import 'supermarket_pack.dart';
import 'restaurant_pack.dart';
import 'stock_branch.dart';
import 'features_page.dart';
import 'users_page.dart';

/// Owner and manager only. The account tab keeps status, my PIN and support; everything administrative lives here.
/// The page is only a door: the server decides what each role may do.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.repo, required this.tenantId, required this.role, this.off = const {}});
  final Repo repo;
  final String tenantId;
  final String role;
  final Set<String> off;
  @override
  Widget build(BuildContext c) {
    if (role != 'owner' && role != 'manager') {
      return Scaffold(appBar: AppBar(title: const Text('إدارة النشاط')), body: const Center(child: Text('الصفحة دي للمالك والمدير بس', style: TextStyle(color: Ds.muted))));
    }
    final t = <String, dynamic>{'status': 'active', 'id': tenantId};
    return Features(off: off, child: Builder(builder: (c) => Scaffold(
      appBar: AppBar(title: const Text('إدارة النشاط')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (role == 'owner')
          Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
            tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
            leading: const Icon(Icons.group_outlined), title: const Text('المستخدمين والصلاحيات', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('ضيف كاشير أو ويتر وحدد يشوف ويعمل إيه', style: TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => UsersPage(repo: repo, tenantId: tenantId))),
          )),
              if (t['status'] == 'active' && role == 'owner')
                Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.tune_rounded), title: const Text('المميزات', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('اقفل أو افتح ميزات حسب نشاطك', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => FeaturesPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('expenses'))
                Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.payments_outlined), title: const Text('المصروفات', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('إيجار ومرتبات وفواتير مع إجمالي لكل فئة', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => ExpensesPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('modifiers'))
                Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.add_circle_outline), title: const Text('الإضافات', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('إضافات بسعر تتحط على الصنف وقت الطلب', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => ModifiersPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('offline'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.cloud_off_outlined), title: const Text('مخزون ناقص من أوفلاين', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('طلبات اتقبلت بدون نت والمخزون نزل تحت الصفر', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => ShortfallsPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('bundles'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.layers_outlined), title: const Text('الباقات والكومبو', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('صنف بسعر واحد من أكتر من صنف', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => BundlesPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('transfers'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.swap_horiz), title: const Text('تحويل بين الفروع', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('انقل كمية من خامة لفرع تاني', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => TransfersPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('batches'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.event_available_outlined), title: const Text('الدفعات والصلاحية', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('وارد بتاريخ انتهاء وتنبيه بالمنتهي', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => BatchesPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('reservations'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.event_seat_outlined), title: const Text('الحجوزات', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('طاولة وساعة وعدد الأفراد', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => ReservationsPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('queue_display'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.tv_outlined), title: const Text('شاشة الدور', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('أرقام الجاهز وبيتحضّر', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => ReadyBoardPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('menu_engineering'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.insights_outlined), title: const Text('هندسة المنيو', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('الأصناف الرابحة والضعيفة وتكلفة عالية', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => MenuEngineeringPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('seasons'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.checkroom_outlined), title: const Text('المواسم والراكد', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('موسم الصنف والأصناف اللي واقفة', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => SeasonsPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('decanting'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.science_outlined), title: const Text('تفريغ الزجاجات', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('زجاجة لمل مع تكلفة المل', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => DecantPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('supplier_deals'))
                Padding(padding: const EdgeInsets.only(bottom: 12), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.handshake_outlined), title: const Text('اتفاقات الموردين', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('أسعار متفق عليها وتغيّر التكلفة', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => SupplierDealsPage(repo: repo, tenantId: t['id'] as String))),
                )),
              if (t['status'] == 'active' && const ['owner', 'manager'].contains(role) && Features.of(c).on('tips'))
                Padding(padding: const EdgeInsets.only(bottom: 16), child: ListTile(
                  tileColor: Ds.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Ds.rCard)),
                  leading: const Icon(Icons.volunteer_activism_outlined), title: const Text('البقشيش', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text('إجمالي البقشيش منفصل عن الإيراد', style: TextStyle(fontSize: 12)),
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => TipsPage(repo: repo, tenantId: t['id'] as String))),
                )),
      ]),
    )));
  }
}
