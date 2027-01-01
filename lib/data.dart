import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:timezone/timezone.dart' as tz;

const energies = ['휘발유', '고급휘발유', '경유', 'LPG', '하이브리드', '전기'];
const fuels = ['휘발유', '고급휘발유', '경유', 'LPG'];
bool isEv(Map<String, dynamic> car) => car['fuelType'] == '전기';

final ymd = DateFormat('yyyy-MM-dd');
final comma = NumberFormat('#,###');
final notifications = FlutterLocalNotificationsPlugin();

const backupTables = [
  'cars',
  'maintenance',
  'fuel',
  'parts',
  'shops',
  'insurance'
];

class Db {
  static Database? _db;
  static Future<Database> get db async => _db ??= await openDatabase(
        p.join(await getDatabasesPath(), 'car_app_v11.db'),
        version: 6,
        onUpgrade: (d, from, to) async {
          if (from < 2) await _v2(d);
          if (from < 3) await _v3(d);
          if (from < 4) await _v4(d);
          if (from < 5) await _v5(d);
          if (from < 6) await _v6(d);
        },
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
          await _v2(d);
          await _v3(d);
          await _v4(d);
          await _v5(d);
          await _v6(d);
        },
      );

  static Future<void> _v2(Database d) async {
    for (final c in [
      "cars ADD COLUMN fuelType TEXT DEFAULT '휘발유'",
      "cars ADD COLUMN alertItem TEXT DEFAULT '엔진오일'",
      'fuel ADD COLUMN fuelType TEXT',
      'fuel ADD COLUMN price INTEGER',
      'fuel ADD COLUMN total INTEGER',
      'fuel ADD COLUMN station TEXT',
    ]) {
      await d.execute('ALTER TABLE $c');
    }
  }

  static Future<void> _v3(Database d) async {
    for (final c in [
      'cars ADD COLUMN type INTEGER DEFAULT 0',
      'cars ADD COLUMN color INTEGER DEFAULT 0',
      'cars ADD COLUMN brand TEXT',
      'cars ADD COLUMN model TEXT',
      'cars ADD COLUMN odo REAL',
      'cars ADD COLUMN odoDate TEXT',
      'maintenance ADD COLUMN oilName TEXT',
      'maintenance ADD COLUMN oilGrade TEXT',
    ]) {
      await d.execute('ALTER TABLE $c');
    }
    await d.execute(
        'CREATE TABLE parts(id INTEGER PRIMARY KEY AUTOINCREMENT, carId INTEGER, name TEXT, km INTEGER, months INTEGER, lastDate TEXT, lastKm REAL)');
    await d.execute(
        'CREATE TABLE shops(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, phone TEXT, memo TEXT, main INTEGER)');
    await d.execute(
        'CREATE TABLE insurance(id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT, carId INTEGER, driver TEXT, company TEXT, startDate TEXT, endDate TEXT, claimPhone TEXT, roadPhone TEXT, memo TEXT)');
  }

  /// 보험료, 대물배상, 자기부담금
  static Future<void> _v6(Database d) async {
    for (final c in ['premium INTEGER', 'property TEXT', 'deductible TEXT']) {
      await d.execute('ALTER TABLE insurance ADD COLUMN $c');
    }
  }

  static Future<void> _v5(Database d) async {
    await d.execute('ALTER TABLE shops ADD COLUMN url TEXT');
  }

  static Future<void> _v4(Database d) async {
    await d.execute('ALTER TABLE shops ADD COLUMN address TEXT');
  }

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

/// 누적 주행거리: 기록 중 가장 큰 값. 직접 고친 날짜가 더 최근이면 그 값.
class Odometer {
  Odometer(this.km, this.date, this.points);
  final double? km;
  final DateTime? date;
  final List<MapEntry<DateTime, double>> points;

  static Future<Odometer> of(Map<String, dynamic> car) async {
    final m = await Db.list('maintenance', carId: car['id']);
    final f = await Db.list('fuel', carId: car['id']);
    final points = <MapEntry<DateTime, double>>[
      for (final r in m)
        if (r['mileage'] != null)
          MapEntry(DateTime.parse(r['workDate']),
              (r['mileage'] as num).toDouble()),
      for (final r in f)
        if (r['mileage'] != null)
          MapEntry(
            DateTime.parse(r['fuelDate']), (r['mileage'] as num).toDouble()),
    ];
    double? km;
    DateTime? date;
    for (final e in points) {
      if (km == null || e.value > km) {
        km = e.value;
        date = e.key;
      }
    }
    final manual = (car['odo'] as num?)?.toDouble();
    if (manual != null) {
      final at = DateTime.parse(car['odoDate']);
      var newest = true;
      for (final e in points) {
        if (e.key.isAfter(at)) newest = false;
      }
      points.add(MapEntry(at, manual));
      if (newest || km == null || manual > km) {
        km = manual;
        date = at;
      }
    }
    points.sort((a, b) => a.key.compareTo(b.key));
    return Odometer(km, date, points);
  }

  /// 하루 평균 주행거리. 자료가 일주일 미만이면 0.
  double get perDay {
    if (points.length < 2) return 0;
    final days = points.last.key.difference(points.first.key).inDays;
    final diff = points.last.value - points.first.value;
    return days >= 7 && diff > 0 ? diff / days : 0;
  }
}

/// 사진에서 읽은 날짜. 13월처럼 없는 날짜는 다음 해로 넘기지 않고 버립니다.
DateTime? realDate(Object? v) {
  // 2027.1.25나 2027년 1월 25일처럼 답해도 읽습니다.
  final m = RegExp(r'(\d{4})\D+(\d{1,2})\D+(\d{1,2})').firstMatch('$v');
  if (m == null) return null;
  final month = int.parse(m[2]!), day = int.parse(m[3]!);
  final d = DateTime(int.parse(m[1]!), month, day);
  return d.month == month && d.day == day ? d : null;
}

/// 사진에서 읽은 가입금액. 1000000000은 '10억 원'으로 적습니다.
String wonText(String v) {
  final n = int.tryParse(v.replaceAll(RegExp(r'[,\s원]'), ''));
  return n != null && n >= 100000000 && n % 100000000 == 0
      ? '${n ~/ 100000000}억 원'
      : v;
}

/// 오늘 유효한 보험. 갱신하는 날 두 보험이 겹치면 새로 시작한 쪽입니다.
/// 유효한 것이 없으면 곧 시작할 보험, 그것도 없으면 마지막 보험.
Map<String, dynamic>? currentInsurance(
    List<Map<String, dynamic>> rows, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  DateTime? end(Map<String, dynamic> r) => DateTime.tryParse('${r['endDate']}');
  // 시작일이 비어 있으면 만기 1년 전으로 봅니다.
  DateTime start(Map<String, dynamic> r) {
    final e = end(r)!;
    return DateTime.tryParse('${r['startDate']}') ??
        DateTime(e.year - 1, e.month, e.day);
  }

  final dated = [
    for (final r in rows)
      if (end(r) != null) r
  ]..sort((a, b) => start(a).compareTo(start(b)));
  if (dated.isEmpty) return rows.isEmpty ? null : rows.first;
  final open = dated.where((r) => !end(r)!.isBefore(today));
  final active = open.where((r) => !start(r).isAfter(today));
  if (active.isNotEmpty) return active.last;
  if (open.isNotEmpty) return open.first;
  return dated.reduce((a, b) => end(b)!.isAfter(end(a)!) ? b : a);
}

/// 보험사 전화번호. 예전에 나눠 적은 기록은 사고접수, 없으면 긴급출동 번호를 씁니다.
String insurerPhone(Map<String, dynamic> r) {
  final claim = '${r['claimPhone'] ?? ''}'.trim();
  return claim.isNotEmpty ? claim : '${r['roadPhone'] ?? ''}'.trim();
}

/// 같은 차에 더 늦게 끝나는 보험이 있으면 이미 갱신한 것입니다.
bool isRenewed(Map<String, dynamic> r, List<Map<String, dynamic>> all) {
  final end = DateTime.tryParse('${r['endDate']}');
  return end != null &&
      r['kind'] == 'car' &&
      all.any((x) =>
          x['kind'] == 'car' &&
          x['carId'] == r['carId'] &&
          (DateTime.tryParse('${x['endDate']}')?.isAfter(end) ?? false));
}

bool isEngineOil(String type) => type.replaceAll(' ', '').contains('엔진오일');

/// 오일 제품명과 점도를 한 줄로
String oilText(Map<String, dynamic> r) =>
    '${r['oilName'] ?? ''} ${r['oilGrade'] ?? ''}'.trim();

/// 소모품 한 가지의 남은 거리와 날짜
class Part {
  Part(this.row);
  final Map<String, dynamic> row;
  DateTime? lastDate;
  double? lastKm;
  String lastOil = '';
  double? remainKm;
  DateTime? due;

  String get name => '${row['name']}';
  int? get km => row['km'] as int?;
  int? get months => row['months'] as int?;

  /// 교체 주기 중 지난 비율 (0~1)
  double get used {
    var v = 0.0;
    if (km != null && km! > 0 && remainKm != null) {
      v = 1 - remainKm! / km!;
    }
    if (months != null && months! > 0 && lastDate != null) {
      final t = DateTime.now().difference(lastDate!).inDays / (months! * 30.4);
      if (t > v) v = t;
    }
    return v.clamp(0.0, 1.0).toDouble();
  }

  String get remain {
    if (lastDate == null) return '교체일을 알려 주세요';
    if (remainKm != null) {
      return remainKm! > 0 ? '약 ${comma.format(remainKm)} km' : '교체 거리 지남';
    }
    if (months == null) return '-';
    final end =
        DateTime(lastDate!.year, lastDate!.month + months!, lastDate!.day);
    final days = end.difference(DateTime.now()).inDays;
    if (days < 0) return '교체 시기 지남';
    return days < 45 ? '약 $days일' : '약 ${(days / 30.4).round()}개월';
  }

  static bool matches(String part, String type) {
    final t = type.replaceAll(' ', '');
    final n = part.replaceAll(' ', '');
    if (n == '배터리' && t.contains('점검')) return false;
    return t.contains(n);
  }

  static Future<List<Part>> of(Map<String, dynamic> car) async {
    var rows = await Db.list('parts', carId: car['id'], order: 'id');
    if (rows.isEmpty) {
      final ev = isEv(car);
      final old = '${car['alertItem'] ?? '엔진오일'}';
      final defaults = <String, List<int?>>{
        if (!ev) '엔진오일': [car['km'] as int?, car['months'] as int?],
        '타이어': [40000, 48],
        '배터리': [null, 36],
        '와이퍼': [null, 12],
        '에어컨 필터': [null, 12],
      };
      // 예전에 직접 적었던 알림 항목을 유지합니다.
      if (!defaults.containsKey(old) && !(ev && old == '엔진오일')) {
        defaults[old] = [car['km'] as int?, car['months'] as int?];
      }
      // 동시에 두 번 만들어지지 않게 한 번에 확인하고 넣습니다.
      await (await Db.db).transaction((tx) async {
        final has = await tx.query('parts',
            where: 'carId = ?', whereArgs: [car['id']], limit: 1);
        if (has.isNotEmpty) return;
        for (final e in defaults.entries) {
          await tx.insert('parts', {
            'carId': car['id'],
            'name': e.key,
            'km': e.value[0],
            'months': e.value[1]
          });
        }
      });
      rows = await Db.list('parts', carId: car['id'], order: 'id');
    }
    final odo = await Odometer.of(car);
    final records = await Db.list('maintenance',
        carId: car['id'], order: 'workDate DESC, id DESC');
    final result = <Part>[];
    for (final row in rows) {
      final part = Part(row);
      if (row['lastDate'] != null) {
        part.lastDate = DateTime.parse(row['lastDate']);
        part.lastKm = (row['lastKm'] as num?)?.toDouble();
      }
      if (isEngineOil(part.name)) {
        for (final r in records) {
          if (isEngineOil('${r['type']}') && oilText(r).isNotEmpty) {
            part.lastOil = oilText(r);
            break;
          }
        }
      }
      for (final r in records) {
        if (!matches(part.name, '${r['type']}')) continue;
        final at = DateTime.parse(r['workDate']);
        if (part.lastDate == null || !at.isBefore(part.lastDate!)) {
          part.lastDate = at;
          part.lastKm = (r['mileage'] as num?)?.toDouble();
        }
        break;
      }
      final last = part.lastDate;
      if (last != null) {
        if (part.months != null) {
          part.due = DateTime(last.year, last.month + part.months!, last.day);
        }
        if (part.km != null && part.lastKm != null && odo.km != null) {
          part.remainKm = part.lastKm! + part.km! - odo.km!;
          if (odo.perDay > 0) {
            final byKm = odo.points.last.key
                .add(Duration(days: (part.remainKm! / odo.perDay).round()));
            if (part.due == null || byKm.isBefore(part.due!)) part.due = byKm;
          }
        }
      }
      result.add(part);
    }
    return result;
  }
}

Future<void> _schedule(int id, String title, String body, DateTime at) async {
  await notifications.zonedSchedule(
    id,
    title,
    body,
    tz.TZDateTime.from(at, tz.UTC),
    const NotificationDetails(
        android: AndroidNotificationDetails('oil', '교체 알림')),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
  );
}

/// 소모품 교체 14일 전, 보험 만료 30일·7일 전 알림을 다시 잡습니다.
Future<void> scheduleAlerts() async {
  if (kIsWeb) return; // 웹 앱은 예약 알림을 지원하지 않습니다.
  try {
    await notifications.cancelAll();
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 10);
    final cars = await Db.list('cars', order: 'id');
    for (final car in cars) {
      for (final part in await Part.of(car)) {
        if (part.due == null) continue;
        final d = part.due!.subtract(const Duration(days: 14));
        var at = DateTime(d.year, d.month, d.day, 10);
        if (at.isBefore(now)) at = tomorrow;
        await _schedule(
            (part.row['id'] as int) + 1000,
            '${car['name']} ${part.name} 교체 시기',
            '예상일 ${ymd.format(part.due!)}',
            at);
      }
    }
    final policies = await Db.list('insurance');
    for (final r in policies) {
      final end = DateTime.tryParse('${r['endDate']}');
      if (end == null || isRenewed(r, policies)) continue;
      for (final before in [30, 7]) {
        final at = DateTime(end.year, end.month, end.day - before, 10);
        if (at.isBefore(now)) continue;
        await _schedule(
            100000 + (r['id'] as int) * 100 + before,
            '${r['kind'] == 'car' ? '자동차보험' : '운전자보험'} 만료 $before일 전',
            '${r['company']} ${ymd.format(end)} 만료',
            at);
      }
    }
  } catch (_) {}
}
