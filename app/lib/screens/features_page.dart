import 'package:material_ui/material_ui.dart';
import '../data/repo.dart';
import '../features.dart';
import '../theme.dart';
import 'common.dart';

/// Owner settings: switch features on or off for the business. Hidden features keep their data.
class FeaturesPage extends StatefulWidget {
  const FeaturesPage({super.key, required this.repo, required this.tenantId});
  final Repo repo;
  final String tenantId;
  @override
  State<FeaturesPage> createState() => _FeaturesPageState();
}

class _FeaturesPageState extends State<FeaturesPage> {
  Map<String, bool>? flags;
  final busy = <String>{};

  @override
  void initState() {
    super.initState();
    widget.repo.features(widget.tenantId).then((f) { if (mounted) setState(() => flags = f); });
  }

  Future<void> _set(String code, bool on) async {
    setState(() => busy.add(code));
    await guarded(context, () => widget.repo.setFeature(widget.tenantId, code, on), () {
      flags = {...?flags, code: on};
      Features.changed.value++;
    });
    if (mounted) setState(() => busy.remove(code));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('المميزات')),
        body: flags == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('اقفل أي ميزة مش بتستخدمها عشان الشاشات تبقى أبسط. بياناتك بتفضل محفوظة ولو رجّعت الميزة هتلاقيها زي ما هي.', style: TextStyle(color: Ds.muted, fontSize: 13))),
                Container(
                  decoration: BoxDecoration(color: Ds.card, borderRadius: BorderRadius.circular(Ds.rCard), boxShadow: Ds.e1),
                  child: Material(type: MaterialType.transparency, child: Theme(data: Theme.of(context).copyWith(switchTheme: SwitchThemeData(
                    thumbColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.white : Ds.muted),
                    trackColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Ds.primary : Ds.alt),
                    trackOutlineColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.selected) ? Colors.transparent : Ds.muted),
                  )), child: Column(children: [
                    for (final (i, f) in featureCatalog.indexed) ...[
                      if (i > 0) const Divider(indent: 16, endIndent: 16, height: 1),
                      SwitchListTile(
                        title: Text(f.$2, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(f.$3, style: const TextStyle(fontSize: 12)),
                        value: flags![f.$1] != false,
                        onChanged: busy.contains(f.$1) ? null : (v) => _set(f.$1, v),
                      ),
                    ],
                  ]))),
                ),
              ]),
      );
}
