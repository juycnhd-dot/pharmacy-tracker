import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const PharmacyApp());

// ---------- সাহায্যকারী ফাংশন ----------

String bn(Object value) {
  const en = '0123456789';
  const bnDigits = '০১২৩৪৫৬৭৮৯';
  var s = value.toString();
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(en[i], bnDigits[i]);
  }
  return s;
}

String fmtDate(DateTime d) {
  final day = d.day.toString().padLeft(2, '0');
  final month = d.month.toString().padLeft(2, '0');
  return bn('$day/$month/${d.year}');
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

// ---------- মডেল ----------

enum ExpiryStatus { expired, soon, ok }

class Medicine {
  Medicine({
    required this.id,
    required this.name,
    required this.quantity,
    required this.expiry,
    this.batch = '',
    this.lowStockLimit = 10,
  });

  final String id;
  String name;
  String batch;
  int quantity;
  DateTime expiry;
  int lowStockLimit;

  int get daysLeft => dateOnly(expiry).difference(dateOnly(DateTime.now())).inDays;

  ExpiryStatus get status {
    final d = daysLeft;
    if (d < 0) return ExpiryStatus.expired;
    if (d <= 30) return ExpiryStatus.soon;
    return ExpiryStatus.ok;
  }

  bool get isLow => quantity <= lowStockLimit;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'batch': batch,
        'quantity': quantity,
        'expiry': expiry.toIso8601String(),
        'low': lowStockLimit,
      };

  factory Medicine.fromJson(Map<String, dynamic> j) => Medicine(
        id: j['id'] as String,
        name: j['name'] as String,
        batch: (j['batch'] ?? '') as String,
        quantity: j['quantity'] as int,
        expiry: DateTime.parse(j['expiry'] as String),
        lowStockLimit: (j['low'] ?? 10) as int,
      );
}

// ---------- অ্যাপ ----------

class PharmacyApp extends StatelessWidget {
  const PharmacyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ফার্মেসি খাতা',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
      home: const HomePage(),
    );
  }
}

enum StockFilter { all, expired, soon, low }

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Medicine> _items = [];
  String _query = '';
  StockFilter _filter = StockFilter.all;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('medicines');
    if (raw != null) {
      final list = jsonDecode(raw) as List<dynamic>;
      _items = list
          .map((e) => Medicine.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'medicines',
      jsonEncode(_items.map((e) => e.toJson()).toList()),
    );
  }

  List<Medicine> get _visible {
    final q = _query.trim().toLowerCase();
    final list = _items.where((m) {
      if (q.isNotEmpty &&
          !m.name.toLowerCase().contains(q) &&
          !m.batch.toLowerCase().contains(q)) {
        return false;
      }
      return switch (_filter) {
        StockFilter.all => true,
        StockFilter.expired => m.status == ExpiryStatus.expired,
        StockFilter.soon => m.status == ExpiryStatus.soon,
        StockFilter.low => m.isLow,
      };
    }).toList();
    list.sort((a, b) => a.expiry.compareTo(b.expiry));
    return list;
  }

  int _count(bool Function(Medicine) test) => _items.where(test).length;

  Future<void> _openForm([Medicine? existing]) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MedicineFormPage(
          existing: existing,
          onSave: (m) {
            setState(() {
              final i = _items.indexWhere((x) => x.id == m.id);
              if (i >= 0) {
                _items[i] = m;
              } else {
                _items.add(m);
              }
            });
            _save();
          },
          onDelete: existing == null
              ? null
              : () {
                  setState(() => _items.removeWhere((x) => x.id == existing.id));
                  _save();
                },
        ),
      ),
    );
  }

  void _changeQty(Medicine m, int delta) {
    setState(() {
      m.quantity = (m.quantity + delta).clamp(0, 1000000).toInt();
    });
    _save();
  }

  Color _statusColor(ExpiryStatus s) {
    switch (s) {
      case ExpiryStatus.expired:
        return Colors.red.shade700;
      case ExpiryStatus.soon:
        return Colors.orange.shade800;
      case ExpiryStatus.ok:
        return Colors.green.shade700;
    }
  }

  String _daysText(Medicine m) {
    final d = m.daysLeft;
    if (d < 0) return 'মেয়াদ শেষ ${bn(-d)} দিন আগে';
    if (d == 0) return 'আজ মেয়াদ শেষ';
    return '${bn(d)} দিন বাকি';
  }

  Widget _summaryCard(String label, int value, Color color) {
    return Expanded(
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
          child: Column(
            children: [
              Text(
                bn(value),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterChip(String label, StockFilter f) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: _filter == f,
        onSelected: (_) => setState(() => _filter = f),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      appBar: AppBar(title: const Text('ফার্মেসি খাতা')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('ওষুধ যোগ করুন'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                  child: Row(
                    children: [
                      _summaryCard('মোট ওষুধ', _items.length, Colors.teal),
                      _summaryCard(
                        'মেয়াদ শেষ',
                        _count((m) => m.status == ExpiryStatus.expired),
                        Colors.red.shade700,
                      ),
                      _summaryCard(
                        '৩০ দিনে শেষ',
                        _count((m) => m.status == ExpiryStatus.soon),
                        Colors.orange.shade800,
                      ),
                      _summaryCard(
                        'স্টক কম',
                        _count((m) => m.isLow),
                        Colors.purple.shade700,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'ওষুধের নাম বা ব্যাচ খুঁজুন',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      _filterChip('সব', StockFilter.all),
                      _filterChip('মেয়াদ শেষ', StockFilter.expired),
                      _filterChip('শীঘ্রই শেষ', StockFilter.soon),
                      _filterChip('স্টক কম', StockFilter.low),
                    ],
                  ),
                ),
                Expanded(
                  child: visible.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _items.isEmpty
                                  ? 'এখনো কোনো ওষুধ নেই।\nনিচের বাটনে চেপে প্রথম ওষুধ যোগ করুন।'
                                  : 'কিছু পাওয়া যায়নি।',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 90),
                          itemCount: visible.length,
                          itemBuilder: (context, i) {
                            final m = visible[i];
                            final color = _statusColor(m.status);
                            return Card(
                              child: ListTile(
                                onTap: () => _openForm(m),
                                leading: Container(
                                  width: 6,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: color,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                title: Text(
                                  m.name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  '${m.batch.isEmpty ? '' : 'ব্যাচ ${m.batch} · '}'
                                  'মেয়াদ ${fmtDate(m.expiry)}\n'
                                  '${_daysText(m)}${m.isLow ? ' · স্টক কম' : ''}',
                                  style: TextStyle(color: color, fontSize: 12),
                                ),
                                isThreeLine: true,
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                      onPressed: () => _changeQty(m, -1),
                                    ),
                                    Text(
                                      bn(m.quantity),
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                      ),
                                      onPressed: () => _changeQty(m, 1),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

// ---------- যোগ/সম্পাদনার ফর্ম ----------

class MedicineFormPage extends StatefulWidget {
  const MedicineFormPage({
    super.key,
    required this.onSave,
    this.existing,
    this.onDelete,
  });

  final Medicine? existing;
  final void Function(Medicine) onSave;
  final VoidCallback? onDelete;

  @override
  State<MedicineFormPage> createState() => _MedicineFormPageState();
}

class _MedicineFormPageState extends State<MedicineFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _batch;
  late final TextEditingController _qty;
  late final TextEditingController _low;
  late DateTime _expiry;

  @override
  void initState() {
    super.initState();
    final m = widget.existing;
    _name = TextEditingController(text: m?.name ?? '');
    _batch = TextEditingController(text: m?.batch ?? '');
    _qty = TextEditingController(text: m == null ? '' : m.quantity.toString());
    _low = TextEditingController(text: (m?.lowStockLimit ?? 10).toString());
    _expiry = m?.expiry ?? DateTime.now().add(const Duration(days: 180));
  }

  @override
  void dispose() {
    _name.dispose();
    _batch.dispose();
    _qty.dispose();
    _low.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiry,
      firstDate: DateTime(2020),
      lastDate: DateTime(2050),
    );
    if (picked != null) setState(() => _expiry = picked);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final old = widget.existing;
    widget.onSave(
      Medicine(
        id: old?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: _name.text.trim(),
        batch: _batch.text.trim(),
        quantity: int.parse(_qty.text.trim()),
        expiry: _expiry,
        lowStockLimit: int.parse(_low.text.trim()),
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ওষুধটি মুছবেন?'),
        content: const Text('এটা আর ফেরত আনা যাবে না।'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('না'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('মুছুন'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.onDelete?.call();
      if (mounted) Navigator.of(context).pop();
    }
  }

  String? _requiredNumber(String? v) {
    if (v == null || v.trim().isEmpty) return 'সংখ্যা লিখুন';
    final n = int.tryParse(v.trim());
    if (n == null || n < 0) return 'সঠিক সংখ্যা লিখুন';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'ওষুধ সম্পাদনা' : 'নতুন ওষুধ'),
        actions: [
          if (editing && widget.onDelete != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'ওষুধের নাম',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'নাম লিখুন' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _batch,
              decoration: const InputDecoration(
                labelText: 'ব্যাচ নম্বর (ঐচ্ছিক)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'পরিমাণ',
                border: OutlineInputBorder(),
              ),
              validator: _requiredNumber,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _low,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'এর নিচে নামলে স্টক কম দেখাবে',
                border: OutlineInputBorder(),
              ),
              validator: _requiredNumber,
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.event),
              label: Text('মেয়াদ শেষ: ${fmtDate(_expiry)}'),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _submit,
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('সংরক্ষণ করুন'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
