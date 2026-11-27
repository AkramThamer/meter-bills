import 'dart:math';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'db.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'فواتير العدادات',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
        builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
        home: const Home(),
      );
}

String f(num d) => d.toStringAsFixed(2);
double dd(Object? v) => (v as num?)?.toDouble() ?? 0;
String today() => DateTime.now().toString().substring(0, 10);
const gap = SizedBox(height: 10);

String status(Map r) {
  final t = dd(r['total']), p = dd(r['paid']);
  return p >= t - 0.005 ? 'مدفوعة' : (p > 0 ? 'جزئية' : 'غير مدفوعة');
}

Color statusColor(String s) => s == 'مدفوعة' ? Colors.green : (s == 'جزئية' ? Colors.orange : Colors.red);
IconData typeIcon(String t) => t == 'كهرباء' ? Icons.bolt : (t == 'مياه' ? Icons.water_drop : Icons.apartment);
Color typeColor(String t) => t == 'كهرباء' ? Colors.amber : (t == 'مياه' ? Colors.blue : Colors.deepPurple);

String invoiceText(String name, String type, double prev, double curr, double rate, double fee, String date) {
  final units = curr - prev;
  return 'فاتورة $type\nالتاريخ: $date\nالعميل: $name\n'
      'القراءة السابقة: ${f(prev)}\nالقراءة الحالية: ${f(curr)}\n'
      'الاستهلاك: ${f(units)} وحدة\nسعر الوحدة: ${f(rate)}\nرسوم ثابتة: ${f(fee)}\n'
      'الإجمالي المستحق: ${f(units * rate + fee)}\nشكراً لكم';
}

Future<void> sendSms(String phone, String text) =>
    launchUrl(Uri.parse('sms:$phone?body=${Uri.encodeComponent(text)}'));

Future<void> sendWhatsApp(String cc, String phone, String text) {
  var d = phone.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');
  if (!d.startsWith(cc)) d = cc + d;
  return launchUrl(Uri.parse('https://wa.me/$d?text=${Uri.encodeComponent(text)}'),
      mode: LaunchMode.externalApplication);
}

Future<bool> confirm(BuildContext c, String m) async =>
    (await showDialog<bool>(
      context: c,
      builder: (ctx) => AlertDialog(
        title: Text(m),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('نعم')),
        ],
      ),
    )) ??
    false;

Widget nf(String l, TextEditingController c, [IconData? ic]) => TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: l, prefixIcon: ic == null ? null : Icon(ic), border: const OutlineInputBorder()),
    );

Widget tf(String l, TextEditingController c, [IconData? ic, TextInputType? k]) => TextField(
      controller: c,
      keyboardType: k,
      decoration: InputDecoration(labelText: l, prefixIcon: ic == null ? null : Icon(ic), border: const OutlineInputBorder()),
    );

Widget menu(void Function(String) on) => PopupMenuButton<String>(
      onSelected: on,
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'edit', child: Text('تعديل')),
        PopupMenuItem(value: 'del', child: Text('حذف')),
      ],
    );

List<Widget> dlgActions(BuildContext ctx) => [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حفظ')),
    ];

// ------------------------- الفواتير -------------------------
Widget invoiceTile(BuildContext context, Map<String, dynamic> r, VoidCallback reload) {
  final s = status(r);
  final rem = dd(r['total']) - dd(r['paid']);
  final type = '${r['type']}';
  final note = r['note'] == null || '${r['note']}'.isEmpty ? '${r['date']}' : '${r['note']}';
  return ListTile(
    leading: CircleAvatar(
      backgroundColor: typeColor(type).withOpacity(0.2),
      child: Icon(typeIcon(type), color: typeColor(type)),
    ),
    title: Text('${r['name']} - $type'),
    subtitle: Text('$note • الإجمالي ${f(dd(r['total']))} • المتبقي ${f(max(0, rem))}'),
    trailing: Chip(
      label: Text(s, style: const TextStyle(fontSize: 11, color: Colors.white)),
      backgroundColor: statusColor(s),
      padding: EdgeInsets.zero,
    ),
    onTap: () => openInvoice(context, r, reload),
  );
}

Future<void> editInvoice(BuildContext context, Map<String, dynamic> r, VoidCallback done) async {
  final rent = r['type'] == 'إيجار';
  final noteC = TextEditingController(text: '${r['note'] ?? ''}');
  final prevC = TextEditingController(text: '${r['prev']}');
  final currC = TextEditingController(text: '${r['curr']}');
  final rateC = TextEditingController(text: '${r['rate']}');
  final feeC = TextEditingController(text: '${r['fee']}');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('تعديل الفاتورة'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: rent
              ? [tf('الوصف', noteC), gap, nf('المبلغ', feeC)]
              : [nf('القراءة السابقة', prevC), gap, nf('القراءة الحالية', currC), gap, nf('سعر الوحدة', rateC), gap, nf('رسوم ثابتة', feeC)],
        ),
      ),
      actions: dlgActions(ctx),
    ),
  );
  if (ok != true) return;
  final fee = double.tryParse(feeC.text.trim()) ?? 0;
  Map<String, Object?> m;
  if (rent) {
    m = {'note': noteC.text.trim(), 'fee': fee, 'total': fee};
  } else {
    final p = double.tryParse(prevC.text.trim()), c = double.tryParse(currC.text.trim()), rt = double.tryParse(rateC.text.trim());
    if (p == null || c == null || rt == null || c < p) return;
    m = {'prev': p, 'curr': c, 'rate': rt, 'fee': fee, 'total': (c - p) * rt + fee};
  }
  await Db.updateInvoice(r['id'] as int, m);
  done();
}

Future<void> openInvoice(BuildContext context, Map<String, dynamic> r, VoidCallback done) async {
  final total = dd(r['total']), paid = dd(r['paid']), rem = total - paid;
  final pays = await Db.payments(r['id'] as int);
  final amountC = TextEditingController(text: rem > 0.005 ? f(rem) : '');
  final msg = ScaffoldMessenger.of(context);
  String method = 'نقداً';
  final cc = '${r['cc']}', phone = '${r['phone']}', name = '${r['name']}', type = '${r['type']}';
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Row(children: [
          Expanded(child: Text('$name - $type', style: const TextStyle(fontSize: 16))),
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () async {
              Navigator.pop(ctx);
              await editInvoice(context, r, done);
            },
          ),
          IconButton(
            icon: const Icon(Icons.delete, color: Colors.red),
            onPressed: () async {
              if (await confirm(ctx, 'حذف الفاتورة وجميع مدفوعاتها؟')) {
                await Db.deleteInvoice(r['id'] as int);
                if (ctx.mounted) Navigator.pop(ctx);
                done();
              }
            },
          ),
        ]),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('الإجمالي: ${f(total)}'),
            Text('المدفوع: ${f(paid)}'),
            Text('المتبقي: ${f(max(0, rem))}', style: const TextStyle(fontWeight: FontWeight.bold)),
            if (pays.isNotEmpty) ...[
              const Divider(),
              const Text('المدفوعات:', style: TextStyle(fontWeight: FontWeight.bold)),
              ...pays.map((p) => Row(children: [
                    Expanded(child: Text('${p['date']} • ${f(dd(p['amount']))} • ${p['method']}')),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () async {
                        if (await confirm(ctx, 'حذف هذه الدفعة؟')) {
                          await Db.deletePayment(p['id'] as int, r['id'] as int, dd(p['amount']));
                          if (ctx.mounted) Navigator.pop(ctx);
                          done();
                        }
                      },
                    ),
                  ])),
            ],
            if (rem > 0.005) ...[
              const Divider(),
              nf('مبلغ السداد', amountC),
              DropdownButton<String>(
                value: method,
                isExpanded: true,
                items: ['نقداً', 'تحويل بنكي', 'بطاقة', 'سداد']
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) => set(() => method = v!),
              ),
            ] else
              const Padding(padding: EdgeInsets.only(top: 12), child: Text('✔ الفاتورة مسددة بالكامل')),
          ]),
        ),
        actions: [
          if (rem > 0.005)
            TextButton.icon(
              icon: const Icon(Icons.notifications_active),
              label: const Text('تذكير'),
              onPressed: () => sendWhatsApp(cc, phone,
                  'تذكير بسداد فاتورة $type\nالعميل: $name\nالمبلغ المتبقي: ${f(rem)}\nنرجو السداد في أقرب وقت، شكراً لكم'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إغلاق')),
          if (rem > 0.005)
            FilledButton(
              onPressed: () async {
                final a = double.tryParse(amountC.text.trim());
                if (a == null || a <= 0) return;
                final pay = min(a, rem);
                await Db.addPayment(r['id'] as int, pay, method, today());
                if (ctx.mounted) Navigator.pop(ctx);
                done();
                final receipt = 'إيصال سداد\nالتاريخ: ${today()}\nالعميل: $name\nالفاتورة: $type\n'
                    'المبلغ المدفوع: ${f(pay)}\nطريقة الدفع: $method\nالمتبقي: ${f(max(0, rem - pay))}\nشكراً لكم';
                msg.showSnackBar(SnackBar(
                  content: const Text('تم تسجيل السداد'),
                  duration: const Duration(seconds: 8),
                  action: SnackBarAction(label: 'إرسال الإيصال', onPressed: () => sendWhatsApp(cc, phone, receipt)),
                ));
              },
              child: const Text('تسجيل السداد'),
            ),
        ],
      ),
    ),
  );
}

// ------------------------- الصفحة الرئيسية -------------------------
class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int i = 0;
  static const titles = ['لوحة المتابعة', 'العملاء', 'الفواتير', 'الإيجارات', 'المصروفات'];
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(titles[i])),
        body: [const DashboardPage(), const CustomersPage(), const InvoicesPage(), const RentPage(), const ExpensesPage()][i],
        bottomNavigationBar: NavigationBar(
          selectedIndex: i,
          onDestinationSelected: (v) => setState(() => i = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.dashboard), label: 'الرئيسية'),
            NavigationDestination(icon: Icon(Icons.people), label: 'العملاء'),
            NavigationDestination(icon: Icon(Icons.receipt_long), label: 'الفواتير'),
            NavigationDestination(icon: Icon(Icons.apartment), label: 'الإيجارات'),
            NavigationDestination(icon: Icon(Icons.account_balance_wallet), label: 'المصروفات'),
          ],
        ),
      );
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});
  Widget box(String t, num v, IconData ic, Color c, {bool money = true}) => Card(
        child: Container(
          width: 160,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(ic, color: c, size: 28),
            const SizedBox(height: 6),
            Text(money ? f(v) : '${v.toInt()}', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: v < 0 ? Colors.red : null)),
            Text(t, style: const TextStyle(fontSize: 13)),
          ]),
        ),
      );
  Widget title(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
        child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );
  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, num>>(
        future: Db.stats(today().substring(0, 7)),
        builder: (_, s) {
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final m = s.data!;
          return ListView(padding: const EdgeInsets.all(12), children: [
            title('هذا الشهر (${today().substring(0, 7)})'),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              box('الإيرادات المحصّلة', m['mc']!, Icons.trending_up, Colors.green),
              box('المصروفات', m['me']!, Icons.trending_down, Colors.red),
              box('صافي الربح', m['mc']! - m['me']!, Icons.savings, Colors.teal),
            ]),
            title('الإجمالي'),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              box('إجمالي الفواتير', m['t']!, Icons.request_quote, Colors.indigo),
              box('المحصّل', m['p']!, Icons.payments, Colors.green),
              box('المتبقي على العملاء', m['t']! - m['p']!, Icons.account_balance_wallet, Colors.orange),
              box('إجمالي المصروفات', m['exp']!, Icons.shopping_cart, Colors.red),
              box('صافي الربح', m['p']! - m['exp']!, Icons.savings, Colors.teal),
              box('فواتير غير مسددة', m['u']!, Icons.pending_actions, Colors.deepOrange, money: false),
              box('عدد الفواتير', m['n']!, Icons.receipt_long, Colors.blueGrey, money: false),
              box('عدد العملاء', m['c']!, Icons.people, Colors.indigo, money: false),
            ]),
          ]);
        },
      );
}

class InvoicesPage extends StatefulWidget {
  const InvoicesPage({super.key});
  @override
  State<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends State<InvoicesPage> {
  String filter = 'الكل';
  List<Map<String, dynamic>> items = [];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final r = await Db.invoices();
    setState(() => items = r);
  }
  @override
  Widget build(BuildContext context) {
    final list = filter == 'الكل' ? items : items.where((r) => status(r) == filter).toList();
    return Column(children: [
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: Row(
          children: ['الكل', 'غير مدفوعة', 'جزئية', 'مدفوعة']
              .map((e) => Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: ChoiceChip(label: Text(e), selected: filter == e, onSelected: (_) => setState(() => filter = e)),
                  ))
              .toList(),
        ),
      ),
      Expanded(
        child: list.isEmpty
            ? const Center(child: Text('لا توجد فواتير'))
            : ListView.builder(itemCount: list.length, itemBuilder: (_, i) => invoiceTile(context, list[i], load)),
      ),
    ]);
  }
}

// ------------------------- العملاء -------------------------
class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  String q = '';
  List<Map<String, dynamic>> items = [];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final r = await Db.customers(q);
    setState(() => items = r);
  }

  Future<void> custDialog([Map<String, dynamic>? c]) async {
    final n = TextEditingController(text: c?['name'] ?? '');
    final p = TextEditingController(text: c?['phone'] ?? '');
    final cc = TextEditingController(text: c?['cc'] ?? '966');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(c == null ? 'عميل جديد' : 'تعديل العميل'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            tf('الاسم', n, Icons.person),
            gap,
            tf('رقم الجوال', p, Icons.phone, TextInputType.phone),
            gap,
            tf('مفتاح الدولة', cc, Icons.public, TextInputType.number),
          ]),
        ),
        actions: dlgActions(ctx),
      ),
    );
    if (ok == true && n.text.trim().isNotEmpty) {
      if (c == null) {
        await Db.addCustomer(n.text.trim(), p.text.trim(), cc.text.trim());
      } else {
        await Db.updateCustomer(c['id'] as int, n.text.trim(), p.text.trim(), cc.text.trim());
      }
      load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton(onPressed: () => custDialog(), child: const Icon(Icons.person_add)),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'بحث بالاسم أو الجوال', border: OutlineInputBorder()),
              onChanged: (v) { q = v; load(); },
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('لا يوجد عملاء، أضف عميلاً بالزر +'))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final c = items[i];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.person)),
                        title: Text(c['name']),
                        subtitle: Text(c['phone']),
                        trailing: menu((v) async {
                          if (v == 'edit') {
                            custDialog(c);
                          } else if (await confirm(context, 'حذف العميل وجميع فواتيره وعقوده؟')) {
                            await Db.deleteCustomer(c['id']);
                            load();
                          }
                        }),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BillPage(customer: c))),
                      );
                    },
                  ),
          ),
        ]),
      );
}

class BillPage extends StatefulWidget {
  final Map<String, dynamic> customer;
  const BillPage({super.key, required this.customer});
  @override
  State<BillPage> createState() => _BillPageState();
}

class _BillPageState extends State<BillPage> {
  String type = 'كهرباء';
  final prevC = TextEditingController(), currC = TextEditingController(),
      rateC = TextEditingController(), feeC = TextEditingController(text: '0');
  bool auto = false;
  List<Map<String, dynamic>> history = [];

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    final last = await Db.last(widget.customer['id'], type);
    final h = await Db.invoices(cid: widget.customer['id']);
    setState(() {
      history = h;
      currC.clear();
      auto = last != null;
      if (last != null) {
        prevC.text = '${last['curr']}';
        rateC.text = '${last['rate']}';
        feeC.text = '${last['fee']}';
      } else {
        prevC.clear();
      }
    });
  }

  double? n(TextEditingController c) => double.tryParse(c.text.trim());

  String? get text {
    final p = n(prevC), c = n(currC), r = n(rateC), fe = n(feeC) ?? 0;
    if (p == null || c == null || r == null || c < p) return null;
    return invoiceText(widget.customer['name'], type, p, c, r, fe, today());
  }

  Future<void> save() async {
    final p = n(prevC)!, c = n(currC)!, r = n(rateC)!, fe = n(feeC) ?? 0;
    await Db.addReading({
      'customer_id': widget.customer['id'], 'type': type, 'prev': p, 'curr': c,
      'rate': r, 'fee': fe, 'total': (c - p) * r + fe, 'date': today(), 'paid': 0.0,
    });
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ الفاتورة')));
    load();
  }

  Widget field(String l, TextEditingController c, IconData ic, {String? helper}) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: l, helperText: helper, prefixIcon: Icon(ic), border: const OutlineInputBorder()),
        onChanged: (_) => setState(() {}),
      );

  @override
  Widget build(BuildContext context) {
    final t = text;
    final cust = widget.customer;
    return Scaffold(
      appBar: AppBar(title: Text(cust['name'])),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'كهرباء', label: Text('كهرباء'), icon: Icon(Icons.bolt)),
            ButtonSegment(value: 'مياه', label: Text('مياه'), icon: Icon(Icons.water_drop)),
          ],
          selected: {type},
          onSelectionChanged: (s) { type = s.first; load(); },
        ),
        gap,
        field('القراءة السابقة', prevC, Icons.history, helper: auto ? 'جُلبت تلقائياً من آخر قراءة' : 'أول مرة: أدخل القراءة الابتدائية'),
        gap,
        field('القراءة الحالية', currC, Icons.speed),
        gap,
        field('سعر الوحدة', rateC, Icons.sell),
        gap,
        field('رسوم ثابتة', feeC, Icons.add_card),
        gap,
        if (t != null) ...[
          Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(t))),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            FilledButton.icon(onPressed: () => sendSms(cust['phone'], t), icon: const Icon(Icons.sms), label: const Text('SMS')),
            FilledButton.icon(onPressed: () => sendWhatsApp(cust['cc'], cust['phone'], t), icon: const Icon(Icons.chat), label: const Text('واتساب')),
            OutlinedButton.icon(onPressed: save, icon: const Icon(Icons.save), label: const Text('حفظ الفاتورة')),
          ]),
        ] else
          const Text('أدخل القراءة الحالية والسعر (الحالية ≥ السابقة)'),
        const Divider(height: 32),
        const Text('فواتير العميل (اضغط على فاتورة للسداد أو التعديل أو الحذف)', style: TextStyle(fontWeight: FontWeight.bold)),
        ...history.map((h) => invoiceTile(context, h, load)),
      ]),
    );
  }
}

// ------------------------- الإيجارات -------------------------
class RentPage extends StatefulWidget {
  const RentPage({super.key});
  @override
  State<RentPage> createState() => _RentPageState();
}

class _RentPageState extends State<RentPage> {
  List<Map<String, dynamic>> items = [];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final r = await Db.leases();
    setState(() => items = r);
  }

  Future<void> leaseDialog([Map<String, dynamic>? l]) async {
    final cs = await Db.customers('');
    if (!mounted) return;
    if (l == null && cs.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أضف عميلاً (مستأجراً) أولاً من تبويب العملاء')));
      return;
    }
    int? cid = l != null ? l['customer_id'] as int : cs.first['id'] as int;
    final propC = TextEditingController(text: l?['property'] ?? '');
    final amtC = TextEditingController(text: l != null ? '${l['amount']}' : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(l == null ? 'عقد إيجار جديد' : 'تعديل العقد'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (l == null)
                DropdownButton<int>(
                  value: cid,
                  isExpanded: true,
                  items: cs.map((c) => DropdownMenuItem<int>(value: c['id'] as int, child: Text('${c['name']}'))).toList(),
                  onChanged: (v) => set(() => cid = v),
                )
              else
                Text('المستأجر: ${l['name']}'),
              gap,
              tf('العقار / الوحدة', propC, Icons.home_work),
              gap,
              nf('الإيجار الشهري', amtC, Icons.payments),
            ]),
          ),
          actions: dlgActions(ctx),
        ),
      ),
    );
    final amt = double.tryParse(amtC.text.trim());
    if (ok != true || amt == null || amt <= 0 || propC.text.trim().isEmpty) return;
    if (l == null) {
      await Db.addLease(cid!, propC.text.trim(), amt);
    } else {
      await Db.updateLease(l['id'] as int, propC.text.trim(), amt);
    }
    load();
  }

  Future<void> generate() async {
    final n = await Db.generateRent(today().substring(0, 7), today());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(n > 0 ? 'تم إنشاء $n فاتورة إيجار، تجدها في تبويب الفواتير' : 'لا توجد فواتير جديدة (أُنشئت مسبقاً أو لا توجد عقود)')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton(onPressed: () => leaseDialog(), child: const Icon(Icons.add_home_work)),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton.icon(
              onPressed: generate,
              icon: const Icon(Icons.autorenew),
              label: Text('إنشاء فواتير إيجار شهر ${today().substring(0, 7)}'),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(child: Text('لا توجد عقود إيجار، أضف عقداً بالزر +'))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, i) {
                      final l = items[i];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.apartment)),
                        title: Text('${l['property']}'),
                        subtitle: Text('المستأجر: ${l['name']}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          Text(f(dd(l['amount'])), style: const TextStyle(fontWeight: FontWeight.bold)),
                          menu((v) async {
                            if (v == 'edit') {
                              leaseDialog(l);
                            } else if (await confirm(context, 'حذف عقد الإيجار؟ (الفواتير السابقة تبقى)')) {
                              await Db.deleteLease(l['id'] as int);
                              load();
                            }
                          }),
                        ]),
                      );
                    },
                  ),
          ),
        ]),
      );
}

// ------------------------- المصروفات -------------------------
class ExpensesPage extends StatefulWidget {
  const ExpensesPage({super.key});
  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> {
  List<Map<String, dynamic>> items = [];
  static const cats = ['صيانة', 'رواتب', 'مشتريات', 'كهرباء ومياه', 'أخرى'];
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final r = await Db.expenses();
    setState(() => items = r);
  }

  Future<void> expDialog([Map<String, dynamic>? e]) async {
    String cat = e != null && cats.contains(e['category']) ? '${e['category']}' : cats.first;
    final dateC = TextEditingController(text: e?['date'] ?? today());
    final amtC = TextEditingController(text: e != null ? '${e['amount']}' : '');
    final noteC = TextEditingController(text: e?['note'] ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(e == null ? 'مصروف جديد' : 'تعديل المصروف'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButton<String>(
                value: cat,
                isExpanded: true,
                items: cats.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (v) => set(() => cat = v!),
              ),
              gap,
              nf('المبلغ', amtC, Icons.money_off),
              gap,
              tf('التاريخ (yyyy-MM-dd)', dateC, Icons.calendar_today),
              gap,
              tf('ملاحظة', noteC, Icons.notes),
            ]),
          ),
          actions: dlgActions(ctx),
        ),
      ),
    );
    final amt = double.tryParse(amtC.text.trim());
    if (ok != true || amt == null || amt <= 0) return;
    final date = dateC.text.trim().length == 10 ? dateC.text.trim() : today();
    if (e == null) {
      await Db.addExpense(date, cat, amt, noteC.text.trim());
    } else {
      await Db.updateExpense(e['id'] as int, date, cat, amt, noteC.text.trim());
    }
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        floatingActionButton: FloatingActionButton(onPressed: () => expDialog(), child: const Icon(Icons.add)),
        body: items.isEmpty
            ? const Center(child: Text('لا توجد مصروفات، أضف مصروفاً بالزر +'))
            : ListView.builder(
                itemCount: items.length,
                itemBuilder: (_, i) {
                  final e = items[i];
                  final note = '${e['note'] ?? ''}';
                  return ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.shopping_bag)),
                    title: Text('${e['category']}'),
                    subtitle: Text('${e['date']}${note.isEmpty ? '' : ' • $note'}'),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(f(dd(e['amount'])), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                      menu((v) async {
                        if (v == 'edit') {
                          expDialog(e);
                        } else if (await confirm(context, 'حذف المصروف؟')) {
                          await Db.deleteExpense(e['id'] as int);
                          load();
                        }
                      }),
                    ]),
                  );
                },
              ),
      );
}
