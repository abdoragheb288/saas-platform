import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Per-tenant feature switches (tenant_features). A code with no row is ON, so older tenants see everything.
/// Switching a feature off only hides its screens: no data is deleted.
class Features extends InheritedWidget {
  const Features({super.key, required this.off, required super.child});
  /// Codes the owner (or the business-type preset) switched off.
  final Set<String> off;

  /// Bumped when the owner changes a switch, so open screens reload.
  static final ValueNotifier<int> changed = ValueNotifier(0);

  bool on(String code) => !off.contains(code);

  static const _none = <String>{};
  static Features of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<Features>() ?? const Features(off: _none, child: SizedBox());

  @override
  bool updateShouldNotify(Features old) => !setEquals(old.off, off);
}

/// Features that have a switch in the settings page, in display order: (code, Arabic name, one line of help).
const featureCatalog = <(String, String, String)>[
  ('prep', 'التحضير', 'خطوة تجهيز الطلبات قبل التسليم، للمطاعم والكافيهات'),
  ('recipes', 'الوصفات', 'مكوّنات كل منتج وخصم المخزون تلقائيًا'),
  ('variants', 'المقاسات والأحجام', 'أحجام ونكهات بسعر لكل واحد'),
  ('modifiers', 'الإضافات', 'إضافات وخيارات بسعر على الصنف (لبن لوز، شوت زيادة)'),
  ('tables', 'الطاولات والحسابات', 'دفع حساب الطاولة كله مرة واحدة وتذكرة المطبخ'),
  ('bundles', 'الباقات والكومبو', 'صنف واحد بسعر واحد من أكتر من صنف، والمخزون بيتخصم من مكوناته'),
  ('exchanges', 'الاستبدال', 'رجّع صنف من طلب مدفوع وافتح بيع جديد مربوط بيه'),
  ('pin', 'الرقم السري والموافقات', 'رقم سري لكل شخص، والمدير يوافق به على خصم كبير أو مرتجع'),
  ('offline', 'الكاشير بدون إنترنت', 'الطلب بيتحفظ على الجهاز لو النت قطع وبيتبعت لوحده، ومخزون ناقص بيتعلّم للمراجعة'),
  ('transfers', 'تحويل المخزون بين الفروع', 'فرع إضافي وتحويل كمية من خامة لفرع تاني'),
  ('batches', 'الدفعات وتواريخ الصلاحية', 'الأقرب انتهاءً يتباع الأول وتنبيه بالمنتهي'),
  ('courses', 'إطلاق الأطباق بالدور', 'كل صنف له دور (مقبلات، رئيسي) والمطبخ مبيشوفش غير الدور المطلوق'),
  ('reservations', 'الحجوزات', 'حجز طاولة بالساعة وعدد الأفراد'),
  ('queue_display', 'رقم الدور وشاشة الجاهز', 'شاشة بأرقام الطلبات الجاهزة وبيتحضّر'),
  ('menu_engineering', 'هندسة المنيو وتنبيه التكلفة', 'الأصناف الرابحة والضعيفة وتنبيه لما تكلفة الصنف تعلى'),
  ('seasons', 'المواسم والراكد', 'موسم لكل صنف وتقرير بالأصناف الراكدة وسعر مقترح'),
  ('size_curve', 'منحنى المقاسات', 'كام قطعة اتباعت من كل مقاس'),
  ('decanting', 'تفريغ الزجاجات', 'تحويل الزجاجة لمل مع تكلفة المل'),
  ('attributes', 'خصائص الصنف', 'عائلة الريحة والنوتات وأي خاصية للصنف'),
  ('hold_cart', 'تعليق السلة واسترجاعها', 'اوقف سلة وسيبها واسترجعها بعدين'),
  ('supplier_deals', 'اتفاقات الموردين وتاريخ التكلفة', 'سعر متفق عليه لكل مورد وخامة وتتبع تغيّر التكلفة'),
  ('tips', 'البقشيش', 'تسجيل البقشيش منفصل عن الإيراد'),
  ('barcodes', 'الباركود والماركة', 'حقول الباركود والماركة في المنتج'),
  ('customers', 'العملاء', 'سجل العملاء وربط الطلبات بيهم'),
  ('loyalty', 'نقاط الولاء', 'نقاط للعميل مع كل طلب'),
  ('promotions', 'العروض', 'خصومات جاهزة تتطبّق على الطلب'),
  ('price_lists', 'قوائم الأسعار', 'أسعار مختلفة حسب نوع العميل أو الفرع'),
  ('credit', 'الرصيد وكروت الهدايا', 'شحن رصيد للعميل والدفع بيه'),
  ('stocktake', 'الجرد', 'عدّ المخزون وتسجيل الفرق'),
  ('purchase_orders', 'أوامر الشراء', 'اطلب من المورد واستلم مرة واحدة'),
  ('supplier_ledger', 'حسابات الموردين', 'المستحق لكل مورد والمدفوع له'),
  ('wastage', 'الهالك', 'تسجيل التالف مع السبب'),
  ('expenses', 'المصروفات', 'تسجيل المصروفات وتقرير بالفئات'),
];
