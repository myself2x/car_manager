import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:timezone/timezone.dart' as tz;

const appVersion = '1.1.0';
const bg = Color(0xFF0B1430);
const surface = Color(0xFF182449);
const accent = Color(0xFF8FB0FF);
const amber = Color(0xFFFFB44D);
const muted = Color(0xFF8C9ABF);

final ymd = DateFormat('yyyy-MM-dd');
final comma = NumberFormat('#,###');
final notifications = FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await notifications.initialize(const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await notifications
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  } catch (_) {}
  runApp(MaterialApp(
    title: '스마트 차량 관리',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3F6FE8),
          brightness: Brightness.dark,
          surface: bg),
      scaffoldBackgroundColor: bg,
    ),
    home: const HomeScreen(),
  ));
}

void toast(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<bool> confirm(BuildContext c, String message) async =>
    await showDialog<bool>(
      context: c,
      builder: (d) => AlertDialog(content: Text(message), actions: [
        TextButton(
            onPressed: () => Navigator.pop(d, false), child: const Text('취소')),
        FilledButton(
            onPressed: () => Navigator.pop(d, true), child: const Text('확인')),
      ]),
    ) ??
    false;

Future<T?> push<T>(BuildContext c, Widget w) =>
    Navigator.push<T>(c, MaterialPageRoute(builder: (_) => w));

// ---------------------------------------------------------------- 데이터
class Db {
  static Database? _db;
  static Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'car_app_v11.db'),
        version: 1,
        onCreate: (d, v) async {
          await d.execute(
              'CREATE TABLE cars(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, photo TEXT, km INTEGER, months INTEGER)');
          await d.execute(
              'CREATE TABLE maintenance(id INTEGER PRIMARY KEY AUTOINCREMENT, carId INTEGER, type TEXT, cost INTEGER, shop TEXT, recordDate TEXT, workDate TEXT, mileage REAL, memo TEXT)');
          await d.execute(
              'CREATE TABLE fuel(id INTEGER PRIMARY KEY AUTOINCREMENT, carId INTEGER, mileage REAL, fuelAmount REAL, fuelDate TEXT, fullTank INTEGER, memo TEXT)');
          for (final n in ['내 차 1', '내 차 2']) {
            await d.insert('cars', {'name': n, 'km': 8000, 'months': 12});
          }
        },
      );

  static Future<List<Map<String, dynamic>>> list(String t,
          {int? carId, String? order}) async =>
      (await db).query(t,
          where: carId == null ? null : 'carId = ?',
          whereArgs: carId == null ? null : [carId],
          orderBy: order);

  static Future<void> save(String t, Map<String, dynamic> row, [int? id]) async {
    if (id == null) {
      await (await db).insert(t, row);
    } else {
      await (await db).update(t, row, where: 'id = ?', whereArgs: [id]);
    }
  }

  static Future<void> delete(String t, int id) async =>
      (await db).delete(t, where: 'id = ?', whereArgs: [id]);
}

/// 차 한 대의 현재 주행거리와 엔진오일 교체 예측
class Status {
  double? odometer;
  double? remainKm;
  DateTime? due;
  String hint = '엔진오일 교체를 기록하면 예측해 드립니다.';

  static Future<Status> of(Map<String, dynamic> car) async {
    final s = Status();
    final m = await Db.list('maintenance',
        carId: car['id'], order: 'workDate DESC, id DESC');
    final f = await Db.list('fuel', carId: car['id']);
    final points = <MapEntry<DateTime, double>>[
      for (final r in m)
        if (r['mileage'] != null)
          MapEntry(DateTime.parse(r['workDate']),
              (r['mileage'] as num).toDouble()),
      for (final r in f)
        MapEntry(
            DateTime.parse(r['fuelDate']), (r['mileage'] as num).toDouble()),
    ]..sort((a, b) => a.value.compareTo(b.value));
    if (points.isNotEmpty) s.odometer = points.last.value;

    final oil = m.where((r) => '${r['type']}'.contains('엔진오일'));
    if (oil.isEmpty) return s;
    final last = DateTime.parse(oil.first['workDate']);
    var due = DateTime(last.year, last.month + (car['months'] as int), last.day);
    final lastKm = (oil.first['mileage'] as num?)?.toDouble();
    if (lastKm == null) {
      s.hint = '교체 기록에 주행거리를 넣으면 거리도 예측합니다.';
    } else {
      s.hint = '';
      s.remainKm = lastKm + (car['km'] as int) - s.odometer!;
      final days = points.last.key.difference(points.first.key).inDays;
      final perDay = days >= 7
          ? (points.last.value - points.first.value) / days
          : 0.0;
      if (perDay > 0) {
        final byKm = points.last.key
            .add(Duration(days: (s.remainKm! / perDay).round()));
        if (byKm.isBefore(due)) due = byKm;
      }
    }
    s.due = due;
    return s;
  }
}

Future<void> scheduleOilAlert(Map<String, dynamic> car, Status s) async {
  try {
    final int id = car['id'];
    await notifications.cancel(id);
    if (s.due == null) return;
    var at = s.due!.subtract(const Duration(days: 14));
    at = DateTime(at.year, at.month, at.day, 10);
    final now = DateTime.now();
    if (at.isBefore(now)) at = DateTime(now.year, now.month, now.day + 1, 10);
    await notifications.zonedSchedule(
      id,
      '${car['name']} 엔진오일 교체 시기',
      '예상일 ${ymd.format(s.due!)}',
      tz.TZDateTime.from(at, tz.UTC),
      const NotificationDetails(
          android: AndroidNotificationDetails('oil', '엔진오일 알림')),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  } catch (_) {}
}

// ---------------------------------------------------------------- 첫 화면
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> cars = [];
  Status status = Status();
  int index = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final list = await Db.list('cars', order: 'id');
    if (index >= list.length) index = 0;
    final s = await Status.of(list[index]);
    if (!mounted) return;
    setState(() {
      cars = list;
      status = s;
    });
    for (final c in list) {
      await scheduleOilAlert(c, await Status.of(c));
    }
  }

  Future<void> open(Widget w) async {
    await push(context, w);
    await load();
  }

  Widget menu(String label, IconData icon, Color color, VoidCallback onTap) =>
      Expanded(
        child: Material(
          color: surface,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 40, color: color),
                const SizedBox(height: 10),
                Text(label,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (cars.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final car = cars[index];
    final photo = car['photo'] as String?;
    final oil = status.due == null
        ? status.hint
        : [
            if (status.remainKm != null)
              status.remainKm! > 0
                  ? '약 ${comma.format(status.remainKm)} km 남음'
                  : '교체 거리 지남',
            status.due!.isBefore(DateTime.now())
                ? '교체 시기 지남'
                : '예상일 ${ymd.format(status.due!)}',
          ].join(', ');

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      for (var i = 0; i < cars.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(cars[i]['name']),
                            selected: i == index,
                            onSelected: (_) {
                              index = i;
                              load();
                            },
                          ),
                        ),
                    ]),
                  ),
                ),
                IconButton(
                    tooltip: '차 관리',
                    icon: const Icon(Icons.edit),
                    onPressed: () => open(const CarsScreen())),
                IconButton(
                    tooltip: '설정',
                    icon: const Icon(Icons.settings),
                    onPressed: () => open(const SettingsScreen())),
              ]),
              SizedBox(
                height: 140,
                child: photo != null && File(photo).existsSync()
                    ? Image.file(File(photo), fit: BoxFit.contain)
                    : InkWell(
                        onTap: () => open(const CarsScreen()),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.directions_car, size: 72, color: muted),
                            Text('눌러서 내 차 사진 등록',
                                style: TextStyle(color: muted)),
                          ],
                        ),
                      ),
              ),
              Text(
                status.odometer == null
                    ? '주행거리 기록 없음'
                    : '누적 ${comma.format(status.odometer)} km',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20),
              ),
              const SizedBox(height: 6),
              Text('엔진오일: $oil',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: amber, fontSize: 13)),
              const SizedBox(height: 16),
              Expanded(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      menu('정비 기록', Icons.build, accent,
                          () => open(MaintenanceForm(car: car))),
                      const SizedBox(width: 12),
                      menu('주유 기록', Icons.local_gas_station, accent,
                          () => open(FuelForm(car: car))),
                    ]),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      menu(
                          '경고등 확인',
                          Icons.warning_amber,
                          amber,
                          () => showDialog(
                              context: context,
                              builder: (_) => const AlertDialog(
                                    title: Text('경고등 확인 (1.2.0 준비 중)'),
                                    content: Text(
                                        '빨간 경고등이 켜지면 안전한 곳에 정차하고 차량 설명서를 확인하거나 정비소에 문의하세요.'),
                                  ))),
                      const SizedBox(width: 12),
                      menu('전체 내역', Icons.list_alt, accent,
                          () => open(HistoryScreen(car: car))),
                    ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 공통 입력
class MileageField extends StatelessWidget {
  const MileageField(this.controller, {super.key, required this.label});
  final TextEditingController controller;
  final String label;

  Future<void> scan(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: const Text('카메라로 찍기'),
              onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(
              title: const Text('갤러리에서 선택'),
              onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ]),
      ),
    );
    if (source == null) return;
    final photo = await ImagePicker().pickImage(source: source);
    if (photo == null) return;
    final reader = TextRecognizer(script: TextRecognitionScript.latin);
    var best = '';
    try {
      final r =
          await reader.processImage(InputImage.fromFilePath(photo.path));
      for (final b in r.blocks) {
        for (final l in b.lines) {
          final d = l.text.replaceAll(RegExp(r'[^0-9]'), '');
          if (d.length >= 3 && d.length <= 7 && d.length > best.length) {
            best = d;
          }
        }
      }
    } catch (_) {
    } finally {
      await reader.close();
    }
    if (!context.mounted) return;
    if (best.isNotEmpty) controller.text = best;
    toast(context, best.isEmpty ? '숫자를 찾지 못했습니다.' : '값이 맞는지 확인해 주세요.');
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: IconButton(
              tooltip: '계기판 촬영',
              icon: const Icon(Icons.camera_alt),
              onPressed: () => scan(context)),
        ),
      );
}

double? number(TextEditingController c) =>
    double.tryParse(c.text.replaceAll(',', '').trim());

Widget formPage(String title, List<Widget> children, VoidCallback onSave) =>
    Scaffold(
      appBar: AppBar(title: Text(title), backgroundColor: bg),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        for (final w in children)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: w),
        FilledButton(
            onPressed: onSave,
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            child: const Text('저장', style: TextStyle(fontSize: 18))),
      ]),
    );

Widget dateTile(BuildContext context, String label, DateTime value,
        ValueChanged<DateTime> onPick) =>
    OutlinedButton.icon(
      icon: const Icon(Icons.event),
      label: Text('$label ${ymd.format(value)}'),
      onPressed: () async {
        final d = await showDatePicker(
            context: context,
            initialDate: value,
            firstDate: DateTime(2000),
            lastDate: DateTime(2101));
        if (d != null) onPick(d);
      },
    );

// ---------------------------------------------------------------- 정비
class MaintenanceForm extends StatefulWidget {
  const MaintenanceForm({super.key, required this.car, this.row});
  final Map<String, dynamic> car;
  final Map<String, dynamic>? row;
  @override
  State<MaintenanceForm> createState() => _MaintenanceFormState();
}

class _MaintenanceFormState extends State<MaintenanceForm> {
  static const direct = '직접 입력';
  List<String> types = [
    '엔진오일 교체', '변속기오일 교체', '브레이크오일 교체', '파워핸들오일 교체', //
    '냉각수 교체', '타이어 교체', '라디에이터 수리', '발전기 수리', '기타 부품 수리'
  ];
  String? type;
  final custom = TextEditingController(),
      cost = TextEditingController(),
      shop = TextEditingController(),
      mileage = TextEditingController(),
      memo = TextEditingController();
  DateTime work = DateTime.now(), record = DateTime.now();

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    if (r != null) {
      type = r['type'];
      cost.text = '${r['cost']}';
      shop.text = r['shop'] ?? '';
      mileage.text = (r['mileage'] as num?)?.toStringAsFixed(0) ?? '';
      memo.text = r['memo'] ?? '';
      work = DateTime.parse(r['workDate']);
      record = DateTime.parse(r['recordDate']);
      if (!types.contains(type)) types.add(type!);
    }
    // 직접 입력했던 항목을 목록에 추가
    Db.list('maintenance').then((rows) {
      if (!mounted) return;
      setState(() => types = {...types, for (final x in rows) '${x['type']}'}
          .toList());
    });
  }

  Future<void> save() async {
    final name = type == direct ? custom.text.trim() : type;
    final won = number(cost);
    if (name == null || name.isEmpty || won == null) {
      toast(context, '정비 종류와 비용을 입력해 주세요.');
      return;
    }
    await Db.save(
        'maintenance',
        {
          'carId': widget.car['id'],
          'type': name,
          'cost': won.round(),
          'shop': shop.text.trim(),
          'recordDate': ymd.format(record),
          'workDate': ymd.format(work),
          'mileage': number(mileage),
          'memo': memo.text.trim(),
        },
        widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => formPage(
      '${widget.car['name']} 정비 기록',
      [
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: type,
          decoration: const InputDecoration(labelText: '정비 종류'),
          items: [
            for (final t in [...types, direct])
              DropdownMenuItem(value: t, child: Text(t))
          ],
          onChanged: (v) => setState(() => type = v),
        ),
        if (type == direct)
          TextField(
              controller: custom,
              decoration: const InputDecoration(labelText: '정비 항목 이름')),
        TextField(
            controller: cost,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '비용 (원)')),
        TextField(
            controller: shop,
            decoration: const InputDecoration(labelText: '정비소')),
        MileageField(mileage, label: '누적 주행거리 km (선택)'),
        dateTile(context, '작업일', work, (d) => setState(() => work = d)),
        dateTile(context, '기록일', record, (d) => setState(() => record = d)),
        TextField(
            controller: memo,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '메모 (선택)')),
      ],
      save);
}

// ---------------------------------------------------------------- 주유
class FuelForm extends StatefulWidget {
  const FuelForm({super.key, required this.car, this.row});
  final Map<String, dynamic> car;
  final Map<String, dynamic>? row;
  @override
  State<FuelForm> createState() => _FuelFormState();
}

class _FuelFormState extends State<FuelForm> {
  final mileage = TextEditingController(),
      amount = TextEditingController(),
      memo = TextEditingController();
  DateTime date = DateTime.now();
  bool full = true;

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    if (r != null) {
      mileage.text = (r['mileage'] as num).toStringAsFixed(0);
      amount.text = '${r['fuelAmount']}';
      memo.text = r['memo'] ?? '';
      date = DateTime.parse(r['fuelDate']);
      full = r['fullTank'] == 1;
    }
  }

  Future<void> save() async {
    final km = number(mileage), liters = number(amount);
    if (km == null || km <= 0 || liters == null || liters <= 0) {
      toast(context, '주행거리와 주유량을 입력해 주세요.');
      return;
    }
    if (widget.row == null) {
      final last = await Db.list('fuel',
          carId: widget.car['id'], order: 'mileage DESC');
      if (!mounted) return;
      if (last.isNotEmpty &&
          km <= (last.first['mileage'] as num) &&
          !await confirm(context, '이전 주유 기록보다 주행거리가 작거나 같습니다. 저장할까요?')) {
        return;
      }
    }
    await Db.save(
        'fuel',
        {
          'carId': widget.car['id'],
          'mileage': km,
          'fuelAmount': liters,
          'fuelDate': ymd.format(date),
          'fullTank': full ? 1 : 0,
          'memo': memo.text.trim(),
        },
        widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => formPage(
      '${widget.car['name']} 주유 기록',
      [
        MileageField(mileage, label: '누적 주행거리 km'),
        TextField(
            controller: amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '주유량 (L)')),
        SwitchListTile(
            title: const Text('가득 주유'),
            subtitle: const Text('가득 넣은 기록 사이의 주유량으로 연비를 계산합니다.'),
            value: full,
            onChanged: (v) => setState(() => full = v)),
        dateTile(context, '주유일', date, (d) => setState(() => date = d)),
        TextField(
            controller: memo,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '메모 (선택)')),
      ],
      save);
}

/// 가득 주유와 가득 주유 사이의 연비 (기록 id → km/L)
Map<int, double> efficiency(List<Map<String, dynamic>> rows) {
  final sorted = [...rows]
    ..sort((a, b) => (a['mileage'] as num).compareTo(b['mileage'] as num));
  final result = <int, double>{};
  double? start;
  var liters = 0.0;
  for (final r in sorted) {
    liters += (r['fuelAmount'] as num).toDouble();
    if (r['fullTank'] != 1) continue;
    final km = (r['mileage'] as num).toDouble();
    if (start != null && km > start) result[r['id']] = (km - start) / liters;
    start = km;
    liters = 0;
  }
  return result;
}

// ---------------------------------------------------------------- 전체 내역
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.car});
  final Map<String, dynamic> car;
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> m = [], f = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final a = await Db.list('maintenance',
        carId: widget.car['id'], order: 'workDate DESC, id DESC');
    final b = await Db.list('fuel',
        carId: widget.car['id'], order: 'mileage DESC');
    if (mounted) {
      setState(() {
        m = a;
        f = b;
      });
    }
  }

  Widget tile(String table, Map<String, dynamic> r, String title, String sub,
      String trailing, Widget form) {
    final memo = '${r['memo'] ?? ''}';
    return Card(
      color: surface,
      child: ListTile(
        title: Text(title),
        subtitle: Text(
            memo.isEmpty ? sub : '$sub\n${memo.split('\n').first}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis),
        trailing: Text(trailing, style: const TextStyle(color: accent)),
        onTap: () => showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          builder: (c) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$title  $trailing\n$sub\n\n$memo'),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  OutlinedButton(
                      onPressed: () async {
                        Navigator.pop(c);
                        await push(context, form);
                        await load();
                      },
                      child: const Text('수정')),
                  const SizedBox(width: 12),
                  OutlinedButton(
                      onPressed: () async {
                        Navigator.pop(c);
                        if (await confirm(context, '이 기록을 삭제할까요?')) {
                          await Db.delete(table, r['id']);
                          await load();
                        }
                      },
                      child: const Text('삭제')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget listOf(List<Widget> items) => items.isEmpty
      ? const Center(child: Text('기록이 없습니다.'))
      : ListView(padding: const EdgeInsets.all(12), children: items);

  @override
  Widget build(BuildContext context) {
    final eff = efficiency(f);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
            title: Text('${widget.car['name']} 전체 내역'),
            backgroundColor: bg,
            bottom: const TabBar(tabs: [Tab(text: '정비'), Tab(text: '주유')])),
        body: TabBarView(children: [
          listOf([
            for (final r in m)
              tile(
                  'maintenance',
                  r,
                  '${r['type']}',
                  [
                    '${r['workDate']}',
                    if (r['mileage'] != null)
                      '${comma.format(r['mileage'])} km',
                    if ('${r['shop']}'.isNotEmpty) '${r['shop']}',
                  ].join(', '),
                  '${comma.format(r['cost'])}원',
                  MaintenanceForm(car: widget.car, row: r))
          ]),
          listOf([
            for (final r in f)
              tile(
                  'fuel',
                  r,
                  '${comma.format(r['mileage'])} km',
                  '${r['fuelDate']}, ${r['fuelAmount']} L${r['fullTank'] == 1 ? ', 가득' : ''}',
                  eff[r['id']] == null
                      ? '-'
                      : '${eff[r['id']]!.toStringAsFixed(1)} km/L',
                  FuelForm(car: widget.car, row: r))
          ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- 차 관리
class CarsScreen extends StatefulWidget {
  const CarsScreen({super.key});
  @override
  State<CarsScreen> createState() => _CarsScreenState();
}

class _CarsScreenState extends State<CarsScreen> {
  List<Map<String, dynamic>> cars = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final list = await Db.list('cars', order: 'id');
    if (mounted) setState(() => cars = list);
  }

  Future<void> pickPhoto(Map<String, dynamic> car) async {
    // 크기·품질 옵션을 주지 않아야 배경이 투명한 PNG가 그대로 유지됩니다.
    final x = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (x == null) return;
    final path = p.join(await getDatabasesPath(),
        'car_${car['id']}_${DateTime.now().millisecondsSinceEpoch}.img');
    await File(x.path).copy(path);
    await Db.save('cars', {'photo': path}, car['id']);
    await load();
  }

  Future<void> edit(Map<String, dynamic>? car) async {
    final name = TextEditingController(
        text: car?['name'] ?? '내 차 ${cars.length + 1}');
    final km = TextEditingController(text: '${car?['km'] ?? 8000}');
    final months = TextEditingController(text: '${car?['months'] ?? 12}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: '차 이름')),
            TextField(
                controller: km,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '오일 교체 주기 (km)')),
            TextField(
                controller: months,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '오일 교체 주기 (개월)')),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('저장')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await Db.save(
        'cars',
        {
          'name': name.text.trim(),
          'km': int.tryParse(km.text) ?? 8000,
          'months': int.tryParse(months.text) ?? 12,
        },
        car?['id']);
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('내 차 관리'), backgroundColor: bg),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: () => edit(null),
            icon: const Icon(Icons.add),
            label: const Text('차 추가')),
        body: ListView(children: [
          for (final car in cars)
            ListTile(
              title: Text(car['name']),
              subtitle: Text('오일 ${car['km']} km / ${car['months']}개월'),
              onTap: () => edit(car),
              trailing: IconButton(
                  tooltip: '사진 등록',
                  icon: Icon(car['photo'] == null
                      ? Icons.add_a_photo
                      : Icons.photo),
                  onPressed: () => pickPhoto(car)),
            ),
        ]),
      );
}

// ---------------------------------------------------------------- 설정
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const usage = '1. 연필 버튼: 차 이름, 오일 교체 주기, 내 차 사진을 설정합니다.\n\n'
      '2. 첫 화면 위쪽에서 차를 고릅니다.\n\n'
      '3. 정비 기록: 종류를 고르거나 직접 입력합니다. 주행거리를 넣으면 오일 교체를 예측합니다.\n\n'
      '4. 주유 기록: 가득 넣었는지 표시하면 연비가 정확해집니다.\n\n'
      '5. 전체 내역: 항목을 눌러 수정하거나 삭제합니다.\n\n'
      '6. 백업: 폰을 바꾸거나 앱을 지우기 전에 파일로 저장해 두세요.';
  static const faq = '계기판 숫자가 틀려요\n→ 빛 반사를 피해 가까이 찍고, 저장 전에 고쳐 주세요.\n\n'
      '알림이 안 와요\n→ 휴대폰 설정에서 이 앱의 알림을 허용하고, 배터리 절전 대상에서 빼 주세요.\n\n'
      '연비가 "-"로 나와요\n→ 가득 주유 기록이 두 번 이상 있어야 합니다.';

  Future<void> backup(BuildContext context) async {
    final data = {
      for (final t in ['cars', 'maintenance', 'fuel']) t: await Db.list(t)
    };
    final saved = await FilePicker.platform.saveFile(
        fileName: 'car_backup_${ymd.format(DateTime.now())}.json',
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(data))));
    if (saved != null && context.mounted) toast(context, '백업했습니다.');
  }

  Future<void> restore(BuildContext context) async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final bytes = picked?.files.single.bytes;
    if (bytes == null || !context.mounted) return;
    if (!await confirm(context, '지금 기록을 지우고 백업 파일로 바꿀까요?')) return;
    try {
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      await (await Db.db).transaction((tx) async {
        for (final t in ['cars', 'maintenance', 'fuel']) {
          await tx.delete(t);
          for (final r in data[t] as List) {
            final row = Map<String, Object?>.from(r as Map);
            if (t == 'cars') row['photo'] = null; // 사진은 다시 등록
            await tx.insert(t, row);
          }
        }
      });
      if (context.mounted) toast(context, '불러왔습니다. 차 사진은 다시 등록해 주세요.');
    } catch (_) {
      if (context.mounted) toast(context, '백업 파일을 읽지 못했습니다.');
    }
  }

  void text(BuildContext context, String title, String body) => push(
      context,
      Scaffold(
        appBar: AppBar(title: Text(title), backgroundColor: bg),
        body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Text(body, style: const TextStyle(fontSize: 16))),
      ));

  Widget item(IconData i, String t, VoidCallback f) =>
      ListTile(leading: Icon(i), title: Text(t), onTap: f);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('설정'), backgroundColor: bg),
        body: ListView(children: [
          item(Icons.menu_book, '사용방법', () => text(context, '사용방법', usage)),
          item(Icons.help, '자주 묻는 문제', () => text(context, '자주 묻는 문제', faq)),
          item(
              Icons.auto_awesome,
              'AI 연결 안내 (1.2.0 준비 중)',
              () => text(context, 'AI 연결 안내',
                  '다음 버전에서 주유기 화면·정비 영수증 인식, 경고등 확인과 Gemini 키 연결 안내가 추가됩니다.')),
          item(Icons.upload_file, '백업 파일로 내보내기', () => backup(context)),
          item(Icons.download, '백업 불러오기', () => restore(context)),
          item(
              Icons.info,
              '앱 정보',
              () => text(
                  context, '앱 정보', '스마트 차량 관리\n버전 $appVersion\n제작 SHAMA')),
        ]),
      );
}
