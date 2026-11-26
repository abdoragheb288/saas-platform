import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../theme.dart';
import 'common.dart';

/// Shown once, right after a business owner creates a new business. Existing businesses are never sent here.
class OnboardingPage extends StatefulWidget {
  const OnboardingPage({super.key, required this.repo, required this.tenantId, required this.businessName});
  final Repo repo;
  final String tenantId, businessName;
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  int step = 0;
  final city = TextEditingController(), phone = TextEditingController(), tax = TextEditingController();
  int branches = 1;
  final names = <TextEditingController>[TextEditingController()];

  void _setBranches(int n) => setState(() {
        branches = n.clamp(1, 20);
        while (names.length < branches) { names.add(TextEditingController()); }
        while (names.length > branches) { names.removeLast().dispose(); }
      });

  Future<void> _finish() => guarded(context, () async {
        await widget.repo.saveOnboarding(widget.tenantId, city.text.trim(), phone.text.trim(), branches, tax.text.trim(),
            [for (final (i, n) in names.indexed) n.text.trim().isEmpty ? 'فرع ${i + 1}' : n.text.trim()]);
        if (mounted) Navigator.pop(context);
      }, () {});

  @override
  Widget build(BuildContext context) {
    final steps = <Widget>[
      _card('أهلاً بيك في ${widget.businessName}', 'خطوتين بسيطين نظبط بيهم حسابك. تقدر تعدلهم بعدين.', [
        TextField(controller: city, decoration: const InputDecoration(labelText: 'المدينة', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: phone, keyboardType: TextInputType.phone, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'رقم موبايل النشاط', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: tax, keyboardType: TextInputType.number, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'الرقم الضريبي (لو موجود)', border: OutlineInputBorder())),
      ]),
      _card('الفروع', 'عندك كام فرع؟', [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton.filledTonal(onPressed: branches > 1 ? () => _setBranches(branches - 1) : null, icon: const Icon(Icons.remove), tooltip: 'أقل'),
          SizedBox(width: 64, child: Text('$branches', textAlign: TextAlign.center, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
          IconButton.filledTonal(onPressed: () => _setBranches(branches + 1), icon: const Icon(Icons.add), tooltip: 'أكتر'),
        ]),
        const SizedBox(height: 12),
        for (final (i, n) in names.indexed) Padding(padding: const EdgeInsets.only(bottom: 10), child: TextField(controller: n, decoration: InputDecoration(labelText: 'اسم الفرع ${i + 1}', border: const OutlineInputBorder()))),
      ]),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('إعداد النشاط'), automaticallyImplyLeading: false, actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('بعدين'))]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [for (final i in [0, 1]) Expanded(child: AnimatedContainer(duration: Ds.med, height: 6, margin: const EdgeInsetsDirectional.only(end: 6), decoration: BoxDecoration(color: i <= step ? Ds.primary : Ds.line, borderRadius: BorderRadius.circular(3))))]),
        const SizedBox(height: 16),
        AnimatedSwitcher(duration: Ds.med, child: KeyedSubtree(key: ValueKey(step), child: steps[step])),
        const SizedBox(height: 16),
        Row(children: [
          if (step > 0) OutlinedButton(onPressed: () => setState(() => step--), child: const Text('رجوع')),
          const Spacer(),
          FilledButton(onPressed: step == 0 ? () => setState(() => step = 1) : _finish, child: Text(step == 0 ? 'التالي' : 'خلّصنا')),
        ]),
      ]),
    );
  }

  Widget _card(String title, String sub, List<Widget> kids) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(sub, style: const TextStyle(color: Ds.muted, height: 1.5)),
          const SizedBox(height: 16),
          ...kids,
        ]),
      );
}
