import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/intl.dart';

final dateFormat = DateFormat('dd.MM.yyyy');
final moneyFormat = NumberFormat.currency(locale: 'ru_RU', symbol: '₽', decimalDigits: 2);

Future<Database> openMZDatabase() async {
  return openDatabase(
    path.join(await getDatabasesPath(), 'mz.db'),
    version: 4,
    onUpgrade: (db, oldVersion, newVersion) async {
      if (oldVersion < 2) {
        await db.execute("ALTER TABLE orders ADD COLUMN customer TEXT NOT NULL DEFAULT ''");
      }
      if (oldVersion < 3) {
        await db.execute("ALTER TABLE orders ADD COLUMN measurement_price REAL NOT NULL DEFAULT 0");
        await db.execute("ALTER TABLE orders ADD COLUMN penalty REAL NOT NULL DEFAULT 0");
      }
      if (oldVersion < 4) {
        await db.execute("ALTER TABLE orders ADD COLUMN advances_paid REAL NOT NULL DEFAULT 0");
      }
    },
    onCreate: (db, version) async {
      await db.execute('CREATE TABLE orders(id INTEGER PRIMARY KEY AUTOINCREMENT, number TEXT, customer TEXT NOT NULL DEFAULT '', address TEXT, accepted TEXT, completed TEXT, area REAL, rate REAL, measurement_price REAL NOT NULL DEFAULT 0, penalty REAL NOT NULL DEFAULT 0, advances_paid REAL NOT NULL DEFAULT 0, note TEXT)');
      await db.execute('CREATE TABLE advances(id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT, amount REAL, note TEXT)');
    },
  );
}

void main() => runApp(const MZApp());

class MZApp extends StatefulWidget {
  const MZApp({super.key});
  @override
  State<MZApp> createState() => _MZAppState();
}

class _MZAppState extends State<MZApp> {
  bool dark = false;
  int accent = 0xff287f79;
  double uiScale = 1.0;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      dark = prefs.getBool('dark') ?? false;
      accent = prefs.getInt('accent') ?? 0xff287f79;
      uiScale = prefs.getDouble('uiScale') ?? 1.0;
    });
  }

  Future<void> saveSettings(bool isDark, int color, double scale) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dark', isDark);
    await prefs.setInt('accent', color);
    await prefs.setDouble('uiScale', scale);
    if (!mounted) return;
    setState(() {
      dark = isDark;
      accent = color;
      uiScale = scale;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MZ',
      debugShowCheckedModeBanner: false,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: Color(accent))),
      darkTheme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: Color(accent), brightness: Brightness.dark)),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(textScaler: TextScaler.linear(uiScale)),
          child: IconTheme(data: IconThemeData(size: 24 * uiScale), child: child ?? const SizedBox.shrink()),
        );
      },
      home: MZHome(dark: dark, accent: accent, uiScale: uiScale, onSettingsChanged: saveSettings),
    );
  }
}

class MZHome extends StatefulWidget {
  final bool dark;
  final int accent;
  final double uiScale;
  final Future<void> Function(bool, int, double) onSettingsChanged;
  const MZHome({super.key, required this.dark, required this.accent, required this.uiScale, required this.onSettingsChanged});

  @override
  State<MZHome> createState() => _MZHomeState();
}

class _MZHomeState extends State<MZHome> {
  int tab = 0;
  List<Map<String, Object?>> orders = [];
  List<Map<String, Object?>> advances = [];

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final db = await openMZDatabase();
    final orderRows = await db.query('orders', orderBy: 'id DESC');
    final advanceRows = await db.query('advances', orderBy: 'id DESC');
    if (!mounted) return;
    setState(() {
      orders = orderRows;
      advances = advanceRows;
    });
  }

  double get earned => orders.fold<double>(0, (sum, row) =>
      sum + (((row['area'] as num?)?.toDouble() ?? 0) * ((row['rate'] as num?)?.toDouble() ?? 0)) + ((row['measurement_price'] as num?)?.toDouble() ?? 0) - ((row['penalty'] as num?)?.toDouble() ?? 0));
  double get paid => advances.fold<double>(0, (sum, row) =>
      sum + ((row['amount'] as num?)?.toDouble() ?? 0));

  Future<void> addOrder() async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const OrderForm()));
    if (saved == true) refresh();
  }

  Future<void> addAdvance() async {
    final amountController = TextEditingController();
    final noteController = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Новый аванс'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: amountController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Сумма, ₽')),
          TextField(controller: noteController, decoration: const InputDecoration(labelText: 'Комментарий')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Сохранить')),
        ],
      ),
    );
    final amount = double.tryParse(amountController.text.replaceAll(',', '.'));
    if (accepted == true && amount != null && amount > 0) {
      final db = await openMZDatabase();
      await db.insert('advances', {'date': dateFormat.format(DateTime.now()), 'amount': amount, 'note': noteController.text});
      refresh();
    }
    amountController.dispose();
    noteController.dispose();
  }

  Widget metric(String title, String value, IconData icon) {
    return Card(child: ListTile(
      leading: Icon(icon, size: 30, color: Color(widget.accent)),
      title: Text(title),
      subtitle: Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
    ));
  }

  Widget dashboard() {
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Сводка', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 12),
        metric('Начислено по заказам', moneyFormat.format(earned), Icons.account_balance_wallet_outlined),
        metric('Выплачено авансами', moneyFormat.format(orders.fold<double>(0, (s, r) => s + ((r['advances_paid'] as num?)?.toDouble() ?? 0))), Icons.payments_outlined),
        metric('Остаток к выплате', moneyFormat.format(orders.fold<double>(0, (s, r) => s + (((r['area'] as num?)?.toDouble() ?? 0) * ((r['rate'] as num?)?.toDouble() ?? 0) + ((r['measurement_price'] as num?)?.toDouble() ?? 0) - ((r['penalty'] as num?)?.toDouble() ?? 0) - ((r['advances_paid'] as num?)?.toDouble() ?? 0)))), Icons.savings_outlined),
        metric('Количество заказов', orders.length.toString(), Icons.receipt_long_outlined),
        const SizedBox(height: 12),
        Text('Последние заказы', style: Theme.of(context).textTheme.titleLarge),
        ...orders.take(5).map((row) => ListTile(
          title: Text('${row['number'] ?? ''} · ${row['address'] ?? ''}'),
          subtitle: Text('${row['area'] ?? 0} м² × ${row['rate'] ?? 0} ₽'),
        )),
      ]),
    );
  }

  Widget reportsPage() {
    final grouped = <String, Map<String, double>>{};
    for (final row in orders) {
      final customer = (row['customer'] ?? '').toString().trim().isEmpty ? 'Без заказчика' : row['customer'].toString();
      final date = (row['completed'] ?? row['accepted'] ?? '').toString();
      final month = date.length >= 7 ? date.substring(3) : 'Без даты';
      final key = '$month · $customer';
      final area = (row['area'] as num?)?.toDouble() ?? 0;
      final rate = (row['rate'] as num?)?.toDouble() ?? 0;
      final item = grouped.putIfAbsent(key, () => {'sum': 0, 'area': 0, 'count': 0});
      item['sum'] = item['sum']! + area * rate + ((row['measurement_price'] as num?)?.toDouble() ?? 0) - ((row['penalty'] as num?)?.toDouble() ?? 0);
      item['area'] = item['area']! + area;
      item['count'] = item['count']! + 1;
    }
    if (grouped.isEmpty) return const Center(child: Text('Пока нет данных для отчёта'));
    return ListView(padding: const EdgeInsets.all(12), children: [
      Text('Отчёты по заказчикам и месяцам', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      ...grouped.entries.map((entry) => Card(child: ListTile(
        title: Text(entry.key),
        subtitle: Text('${entry.value['count']!.toInt()} заказ(ов) · ${entry.value['area']!.toStringAsFixed(2)} м²'),
        trailing: Text(moneyFormat.format(entry.value['sum'])),
      ))),
    ]);
  }

  Widget ordersPage() {
    if (orders.isEmpty) return const Center(child: Text('Заказов пока нет'));
    return ListView(padding: const EdgeInsets.all(12), children: orders.map((row) {
      final area = (row['area'] as num?)?.toDouble() ?? 0;
      final rate = (row['rate'] as num?)?.toDouble() ?? 0;
      final gross = area * rate + ((row['measurement_price'] as num?)?.toDouble() ?? 0) - ((row['penalty'] as num?)?.toDouble() ?? 0);
      final paidForOrder = (row['advances_paid'] as num?)?.toDouble() ?? 0;
      final balance = (gross - paidForOrder).clamp(0, double.infinity);
      final isClosed = balance <= 0;
      return Card(child: ListTile(
        title: Text('${row['number'] ?? ''} · ${row['address'] ?? ''}'),
        subtitle: Text('Заказчик: ${row['customer'] ?? '—'}\\nПринят: ${row['accepted'] ?? '—'}\nВыполнен: ${row['completed'] ?? '—'}\nПлощадь: $area м²\nАвансы: ${moneyFormat.format(paidForOrder)} · Остаток: ${moneyFormat.format(balance)}\nСтатус: ${isClosed ? 'Закрыт' : 'Не выплачен'}'),
        isThreeLine: true,
        trailing: Text(moneyFormat.format(gross)),
        onTap: () async {
          final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => OrderForm(order: row)));
          if (saved == true) refresh();
        },
        onLongPress: () async {
          final db = await openMZDatabase();
          await db.delete('orders', where: 'id = ?', whereArgs: [row['id']]);
          refresh();
        },
      ));
    }).toList());
  }

  Widget advancesPage() {
    if (advances.isEmpty) return const Center(child: Text('Авансов пока нет'));
    return ListView(padding: const EdgeInsets.all(12), children: advances.map((row) => Card(child: ListTile(
      title: Text(moneyFormat.format(row['amount'])),
      subtitle: Text('${row['date'] ?? ''} · ${row['note'] ?? ''}'),
      trailing: IconButton(
        icon: const Icon(Icons.delete_outline),
        onPressed: () async {
          final db = await openMZDatabase();
          await db.delete('advances', where: 'id = ?', whereArgs: [row['id']]);
          refresh();
        },
      ),
    ))).toList());
  }

  Widget settingsPage() {
    const colors = [0xff287f79, 0xff3976c5, 0xff8a62b5, 0xffd07835, 0xffbd5364, 0xff4c8b58, 0xff596579];
    return ListView(padding: const EdgeInsets.all(16), children: [
      SwitchListTile(title: const Text('Тёмная тема'), value: widget.dark,
        onChanged: (value) => widget.onSettingsChanged(value, widget.accent, widget.uiScale)),
      const ListTile(title: Text('Цвет кнопок и значков')),
      const SizedBox(height: 18),
      Text('Масштаб интерфейса: ${(widget.uiScale * 100).round()}%', style: Theme.of(context).textTheme.titleMedium),
      Slider(
        min: 0.8, max: 1.2, divisions: 8, value: widget.uiScale,
        label: '${(widget.uiScale * 100).round()}%',
        onChanged: (value) => widget.onSettingsChanged(widget.dark, widget.accent, value),
      ),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: const [Text('80%'), Text('100%'), Text('120%')]),
      const SizedBox(height: 8),
      Wrap(spacing: 10, children: colors.map((value) => InkWell(
        onTap: () => widget.onSettingsChanged(widget.dark, value, widget.uiScale),
        child: CircleAvatar(backgroundColor: Color(value),
          child: widget.accent == value ? const Icon(Icons.check, color: Colors.white) : null),
      )).toList()),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [dashboard(), ordersPage(), advancesPage(), reportsPage(), settingsPage()];
    return Scaffold(
      appBar: AppBar(title: const Text('MZ — калькулятор зарплаты')),
      body: pages[tab],
      floatingActionButton: tab == 1 || tab == 2
          ? FloatingActionButton(onPressed: tab == 1 ? addOrder : addAdvance, child: const Icon(Icons.add))
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Главная'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), label: 'Заказы'),
          NavigationDestination(icon: Icon(Icons.payments_outlined), label: 'Авансы'),
          NavigationDestination(icon: Icon(Icons.assessment_outlined), label: 'Отчёты'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Настройки'),
        ],
      ),
    );
  }
}

class OrderForm extends StatefulWidget {
  final Map<String, Object?>? order;
  const OrderForm({super.key, this.order});
  @override
  State<OrderForm> createState() => _OrderFormState();
}

class _OrderFormState extends State<OrderForm> {
  final number = TextEditingController();
  final customer = TextEditingController();
  final address = TextEditingController();
  final area = TextEditingController();
  final rate = TextEditingController();
  final note = TextEditingController();
  final measurementPrice = TextEditingController();
  final penalty = TextEditingController();
  final advancesPaid = TextEditingController();
  DateTime accepted = DateTime.now();
  DateTime completed = DateTime.now();

  @override
  void initState() {
    super.initState();
    final row = widget.order;
    if (row != null) {
      number.text = (row['number'] ?? '').toString();
      customer.text = (row['customer'] ?? '').toString();
      address.text = (row['address'] ?? '').toString();
      area.text = (row['area'] ?? '').toString();
      rate.text = (row['rate'] ?? '').toString();
      advancesPaid.text = (row['advances_paid'] ?? 0).toString();
      note.text = (row['note'] ?? '').toString();
      measurementPrice.text = (row['measurement_price'] ?? 0).toString();
      penalty.text = (row['penalty'] ?? 0).toString();
      accepted = dateFormat.parse((row['accepted'] ?? dateFormat.format(DateTime.now())).toString());
      completed = dateFormat.parse((row['completed'] ?? dateFormat.format(DateTime.now())).toString());
    }
  }

  Future<void> chooseDate(bool isAccepted) async {
    final initial = isAccepted ? accepted : completed;
    final selected = await showDatePicker(context: context, initialDate: initial,
      firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (selected == null || !mounted) return;
    setState(() {
      if (isAccepted) {
        accepted = selected;
      } else {
        completed = selected;
      }
    });
  }

  @override
  void dispose() {
    number.dispose(); customer.dispose(); address.dispose(); area.dispose(); rate.dispose(); note.dispose(); measurementPrice.dispose(); penalty.dispose(); advancesPaid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.order == null ? 'Новый заказ' : 'Редактировать заказ')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: number, decoration: const InputDecoration(labelText: 'Номер заказа')),
        TextField(controller: customer, decoration: const InputDecoration(labelText: 'Заказчик')),
        TextField(controller: address, decoration: const InputDecoration(labelText: 'Адрес объекта')),
        ListTile(title: const Text('Дата принятия'), subtitle: Text(dateFormat.format(accepted)), onTap: () => chooseDate(true)),
        ListTile(title: const Text('Дата выполнения'), subtitle: Text(dateFormat.format(completed)), onTap: () => chooseDate(false)),
        TextField(controller: area, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Площадь, м²')),
        TextField(controller: rate, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Цена за 1 м², ₽')),
        TextField(controller: measurementPrice, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Доход за замер, ₽ (если есть)')),
        TextField(controller: penalty, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Штраф, ₽ (если есть)')),
        TextField(controller: advancesPaid, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Получено авансами по заказу, ₽')),
        TextField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: 'Комментарий')),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () async {
            final parsedArea = double.tryParse(area.text.replaceAll(',', '.'));
            final parsedRate = double.tryParse(rate.text.replaceAll(',', '.'));
            final parsedMeasurement = double.tryParse(measurementPrice.text.replaceAll(',', '.')) ?? 0;
            final parsedPenalty = double.tryParse(penalty.text.replaceAll(',', '.')) ?? 0;
            final parsedAdvances = double.tryParse(advancesPaid.text.replaceAll(',', '.')) ?? 0;
            if (number.text.trim().isEmpty || parsedArea == null || parsedRate == null || parsedMeasurement < 0 || parsedPenalty < 0 || parsedAdvances < 0) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Укажите номер, площадь и ставку')));
              return;
            }
            final db = await openMZDatabase();
            final values = {
              'number': number.text.trim(), 'customer': customer.text.trim(), 'address': address.text.trim(),
              'accepted': dateFormat.format(accepted), 'completed': dateFormat.format(completed),
              'area': parsedArea, 'rate': parsedRate, 'measurement_price': parsedMeasurement,
              'penalty': parsedPenalty, 'advances_paid': parsedAdvances, 'note': note.text.trim(),
            };
            if (widget.order == null) {
              await db.insert('orders', values);
            } else {
              await db.update('orders', values, where: 'id = ?', whereArgs: [widget.order!['id']]);
            }
            if (!mounted) return;
            Navigator.pop(context, true);
          },
          child: Text(widget.order == null ? 'Сохранить заказ' : 'Сохранить изменения'),
        ),
      ]),
    );
  }
}
