import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ai.dart';
import 'common.dart';
import 'data.dart';
import 'more.dart';
import 'photo.dart';
import 'records.dart';
import 'share.dart';
import 'style.dart';

String _dot(Object? date) {
  final d = DateTime.tryParse('$date');
  return d == null ? '-' : dot(d);
}

/// 최근 날짜는 '12월 14일', 열 달이 넘었으면 '2025.12.14'
String _recent(Object? date) {
  final d = DateTime.tryParse('$date');
  if (d == null) return '';
  return DateTime.now().difference(d).inDays > 300
      ? dot(d)
      : '${d.month}월 ${d.day}일';
}

Future<void> openMap(BuildContext c, Map<String, dynamic> shop) async {
  final address = '${shop['address'] ?? ''}'.trim();
  final url = '${shop['url'] ?? ''}';
  final query = address.isEmpty ? '${shop['name']}' : address;
  var ok = false;
  try {
    // 공유로 등록한 곳은 그 장소 페이지로 바로 갑니다.
    ok = await launchUrl(
      url.isEmpty
          ? Uri.https('map.naver.com', '/p/search/$query')
          : Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!ok && c.mounted) toast(c, '지도를 열지 못했습니다.');
}

/// 지도에서 주변 정비소 검색 (API 키·위치 권한 없이)
Future<void> openNearbyShops(BuildContext c) async {
  var ok = false;
  try {
    ok = await launchUrl(
      Uri.https('map.naver.com', '/p/search/자동차 정비소'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!ok && c.mounted) toast(c, '지도를 열지 못했습니다.');
}

/// 곧 챙겨야 할 것: 소모품 교체와 보험 만료
Future<List<Map<String, String>>> upcomingAlerts() async {
  final result = <Map<String, String>>[];
  final limit = DateTime.now().add(const Duration(days: 30));
  for (final car in await Db.list('cars', order: 'id')) {
    for (final part in await Part.of(car)) {
      final soon = part.due != null && part.due!.isBefore(limit);
      if (part.lastDate != null && (part.used >= 0.8 || soon)) {
        result.add({
          'kind': 'part',
          'carId': '${car['id']}',
          'title': '${car['name']} ${part.name}',
          'sub': part.remain,
        });
      }
    }
  }
  for (final r in await Db.list('insurance')) {
    final end = DateTime.tryParse('${r['endDate']}');
    if (end != null && end.isBefore(limit)) {
      result.add({
        'kind': 'insurance',
        'carId': '${r['carId'] ?? ''}',
        'title': '${r['company']} 보험 만료',
        'sub': _dot(r['endDate']),
      });
    }
  }
  return result;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Map<String, dynamic>> cars = [];
  List<Map<String, dynamic>> shops = [];
  Map<String, dynamic>? insurance;
  Map<String, dynamic>? lastWork;
  Map<String, dynamic>? lastFuel;
  Part? lastPart;
  double? km;
  int alerts = 0;
  int index = 0;

  @override
  void initState() {
    super.initState();
    load();
    if (!kIsWeb) {
      share.setMethodCallHandler((_) => takeShared());
      takeShared();
    }
  }

  static const share = MethodChannel('car_app/share');

  /// 지도 앱에서 '공유'로 들어온 정비소를 등록 화면에 채웁니다.
  Future<void> takeShared() async {
    String? text;
    try {
      text = await share.invokeMethod<String>('take');
    } catch (_) {}
    if (text == null || !mounted) return;
    // 이미 등록한 곳을 다시 공유하면 새로 만들지 않고 그곳을 엽니다.
    final name = parseSharedPlace(text)['name'];
    final same = [
      for (final s in await Db.list('shops', order: 'id'))
        if (s['name'] == name) s,
    ];
    if (!mounted) return;
    await open(ShopForm(row: same.isEmpty ? null : same.first, shared: text));
  }

  Future<void> load() async {
    final list = await Db.list('cars', order: 'id');
    if (index >= list.length) index = 0;
    final car = list[index];
    final work = await Db.list(
      'maintenance',
      carId: car['id'],
      order: 'workDate DESC, id DESC',
    );
    final fuel = await Db.list(
      'fuel',
      carId: car['id'],
      order: 'fuelDate DESC, id DESC',
    );
    final parts = await Part.of(car);
    final odo = await Odometer.of(car);
    final done = [
      for (final p in parts)
        if (p.lastDate != null) p,
    ]..sort((a, b) => b.lastDate!.compareTo(a.lastDate!));
    final s = await Db.list('shops', order: 'main DESC, id');
    final ins = (await Db.list(
      'insurance',
      carId: car['id'],
      order: 'endDate DESC',
    )).where((r) => r['kind'] == 'car');
    final count = (await upcomingAlerts()).length;
    if (!mounted) return;
    setState(() {
      cars = list;
      shops = s;
      insurance = ins.isEmpty ? null : ins.first;
      lastWork = work.isEmpty ? null : work.first;
      lastFuel = fuel.isEmpty ? null : fuel.first;
      lastPart = done.isEmpty ? null : done.first;
      alerts = count;
      km = odo.km;
    });
    await scheduleAlerts();
  }

  Future<void> open(Widget w) async {
    await push(context, w);
    await load();
  }

  // ------------------------------------------------------------ 전화
  void callInsurance(Map<String, dynamic> car) {
    final ins = insurance;
    if (ins == null) {
      open(InsuranceForm(car: car, kind: 'car'));
      return;
    }
    final numbers = {
      '사고접수': '${ins['claimPhone'] ?? ''}',
      '긴급출동': '${ins['roadPhone'] ?? ''}',
    }..removeWhere((_, v) => v.isEmpty);
    if (numbers.isEmpty) {
      open(InsuranceForm(car: car, kind: 'car', row: ins));
      return;
    }
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${ins['company']}에 전화',
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              for (final e in numbers.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    onPressed: () {
                      Navigator.pop(c);
                      dial(context, e.value);
                    },
                    child: Text('${e.key} ${e.value}'),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('취소'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 조각
  Widget carCard(Map<String, dynamic> car, double height) {
    final photo = carPhoto(car['photo'] as String?);
    final model = '${car['brand'] ?? ''} ${car['model'] ?? ''}'.trim();
    final name = model.isEmpty ? '${car['name']}' : model;
    return SoftCard(
      height: height,
      onTap: () => open(CarLookScreen(car: car)),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: photo != null
                ? Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image(image: photo, fit: BoxFit.contain),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(6),
                    child: carArt(car['type'] ?? 0, car['color'] ?? 0),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 7,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: heavy(name.length > 5 ? 18 : 25),
                ),
                const SizedBox(height: 7),
                const Text('주행거리', style: small),
                fit(
                  km == null ? '기록 없음' : '${comma.format(km)} km',
                  heavy(km == null ? 15 : 19),
                ),
              ],
            ),
          ),
          chevron,
        ],
      ),
    );
  }

  Widget tile(
    Tone tone,
    IconData icon,
    String label,
    String note,
    String date,
    double height,
    VoidCallback onTap,
  ) => Expanded(
    child: SoftCard(
      height: height,
      onTap: onTap,
      padding: const EdgeInsets.only(left: 9, right: 3),
      child: Row(
        children: [
          ToneCircle(tone, icon: icon, size: 44),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                fit(label, heavy(17)),
                const SizedBox(height: 3),
                fit(note, small),
                if (date.isNotEmpty)
                  fit(date, heavy(16.5).copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          chevron,
        ],
      ),
    ),
  );

  Widget insuranceCard(Map<String, dynamic> car, double height) {
    final ins = insurance;
    final end = DateTime.tryParse('${ins?['endDate']}');
    return BlueCard(
      height: height,
      onTap: () => open(InsuranceScreen(car: car)),
      icon: Icons.verified_user_outlined,
      label: ins == null ? '자동차보험' : '자동차보험 · ${ins['company']}',
      title: ins == null
          ? '등록해 주세요'
          : end == null
          ? '만기일을 넣어 주세요'
          : '만기일 ${dot(end)}',
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Pill(
            ins == null ? '등록하기' : '바로 전화',
            () => callInsurance(car),
            icon: ins == null ? Icons.add : Icons.call,
            white: true,
          ),
          const SizedBox(height: 4),
          Text(
            '사고접수 · 긴급출동',
            style: small.copyWith(fontSize: 11, color: Colors.white),
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> get mainShops => [
    for (final s in shops)
      if (s['main'] == 1) s,
  ];

  Widget shopName(String name) => Text(
    name,
    maxLines: name.length > 6 ? 2 : 1,
    overflow: TextOverflow.ellipsis,
    style: heavy(name.length > 6 ? 15 : 18),
  );

  List<Widget> shopButtons(Map<String, dynamic> s) => [
    Pill('찾아가기', () => openMap(context, s), icon: Icons.location_on),
    const SizedBox(width: 6),
    '${s['phone'] ?? ''}'.isEmpty
        ? Pill('번호', () => open(ShopForm(row: s, find: true)), icon: Icons.add)
        : Pill('전화', () => dial(context, '${s['phone']}'), icon: Icons.call),
  ];

  /// 첫 화면에 보이기를 켠 곳이 둘 이상이면 한 줄씩 모두 보여 줍니다.
  Widget shopCard(double height) {
    final many = mainShops;
    if (many.length > 1) {
      return SoftCard(
        onTap: () => open(const ShopsScreen()),
        padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
        child: Column(
          children: [
            for (final s in many)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(child: shopName('${s['name']}')),
                    const SizedBox(width: 6),
                    ...shopButtons(s),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    final shop = shops.isEmpty ? null : shops.first;
    return SoftCard(
      height: height,
      onTap: () => open(const ShopsScreen()),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          const Icon(Icons.storefront_outlined, color: blue, size: 35),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('내 정비소', style: small),
                shop == null
                    ? fit('등록해 주세요', heavy(17))
                    : shopName('${shop['name']}'),
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (shop == null) ...[
            Pill('주변 찾기', () => openNearbyShops(context)),
            const SizedBox(width: 6),
            Pill('등록', () => open(const ShopForm()), icon: Icons.add),
          ] else
            ...shopButtons(shop),
        ],
      ),
    );
  }

  Widget header() => Padding(
    padding: const EdgeInsets.only(left: 10),
    child: Row(
      children: [
        Expanded(child: Text('내차수첩', style: heavy(25))),
        IconButton(
          tooltip: '알림',
          onPressed: () => open(const AlertsScreen()),
          icon: Badge(
            isLabelVisible: alerts > 0,
            backgroundColor: const Color(0xFFDC1B22),
            label: Text('$alerts'),
            child: const Icon(Icons.notifications_none, color: deep, size: 28),
          ),
        ),
        IconButton(
          tooltip: '설정',
          onPressed: () => open(const SettingsScreen()),
          icon: const Icon(Icons.settings_outlined, color: deep, size: 27),
        ),
      ],
    ),
  );

  Widget carTabs() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (var i = 0; i < cars.length; i++)
          Semantics(
            button: true,
            selected: i == index,
            child: InkWell(
              onTap: () {
                index = i;
                load();
              },
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 10),
                padding: const EdgeInsets.only(top: 4, bottom: 3),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      width: 3,
                      color: i == index ? blue : Colors.transparent,
                    ),
                  ),
                ),
                child: Text(
                  '${cars[i]['name']}',
                  style:
                      heavy(
                        17,
                        color: i == index ? deep : const Color(0xFF55617C),
                      ).copyWith(
                        fontWeight: i == index
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (cars.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final car = cars[index];
    final ev = isEv(car);
    final work = _recent(lastWork?['workDate']);
    final fuel = _recent(lastFuel?['fuelDate']);
    final part = lastPart == null ? '' : _recent(lastPart!.lastDate);
    const gap = SizedBox(height: 10);
    return Scaffold(
      body: Backdrop(
        child: SafeArea(
          // 폭 360 기준으로 그린 뒤 화면에 맞춰 줄이거나 늘려 스크롤이 없게 합니다.
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.noScaling),
            child: LayoutBuilder(
              builder: (context, size) {
                final height = math.max(
                  600.0,
                  size.maxHeight * 360 / math.max(size.maxWidth, 1),
                );
                // 제목·여백과 여러 정비소 목록을 뺀 높이를 칸들이 나눠 가집니다.
                final shopList = mainShops.length > 1
                    ? 12.0 + mainShops.length * 46
                    : 0.0;
                final k =
                    ((height - 158 - shopList) / (shopList > 0 ? 478 : 566))
                        .clamp(0.8, 1.2);
                return SizedBox.expand(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    alignment: Alignment.topCenter,
                    // 내용이 화면보다 크면 전체가 줄어듭니다.
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: 360,
                        maxWidth: 360,
                        minHeight: height,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            header(),
                            carTabs(),
                            gap,
                            carCard(car, 146 * k),
                            gap,
                            Row(
                              children: [
                                tile(
                                  greenTone,
                                  ev
                                      ? Icons.ev_station
                                      : Icons.local_gas_station,
                                  ev ? '충전 기록' : '주유 기록',
                                  fuel.isEmpty
                                      ? '아직 없음'
                                      : (ev ? '최근 충전' : '최근 주유'),
                                  fuel,
                                  122 * k,
                                  () => open(
                                    RecordScreen(car: car, log: Log.fuel),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                tile(
                                  blueTone,
                                  Icons.build_outlined,
                                  '정비 기록',
                                  work.isEmpty ? '아직 없음' : '최근 정비',
                                  work,
                                  122 * k,
                                  () => open(
                                    RecordScreen(car: car, log: Log.work),
                                  ),
                                ),
                              ],
                            ),
                            gap,
                            Row(
                              children: [
                                tile(
                                  tealTone,
                                  Icons.album_outlined,
                                  '소모품 관리',
                                  part.isEmpty ? '교체 주기' : '최근 교체',
                                  part,
                                  122 * k,
                                  () => open(PartsScreen(car: car)),
                                ),
                                const SizedBox(width: 10),
                                tile(
                                  orangeTone,
                                  Icons.warning_amber_rounded,
                                  '경고등 확인',
                                  '계기판 촬영',
                                  '',
                                  122 * k,
                                  () => open(const WarningScreen()),
                                ),
                              ],
                            ),
                            gap,
                            insuranceCard(car, 88 * k),
                            gap,
                            shopCard(88 * k),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 알림
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  List<Map<String, String>>? items;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final list = await upcomingAlerts();
    if (mounted) setState(() => items = list);
  }

  Future<void> open(Map<String, String> item) async {
    final cars = await Db.list('cars', order: 'id');
    final car = cars.firstWhere(
      (c) => '${c['id']}' == item['carId'],
      orElse: () => cars.first,
    );
    if (!mounted) return;
    await push(
      context,
      item['kind'] == 'part'
          ? PartsScreen(car: car)
          : InsuranceScreen(car: car),
    );
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('알림')),
    body: items == null
        ? const Center(child: CircularProgressIndicator())
        : items!.isEmpty
        ? const Center(child: Text('지금 챙길 것이 없어요.'))
        : ListView(
            padding: const EdgeInsets.all(14),
            children: [
              for (final i in items!)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Panel(
                    onTap: () => open(i),
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_active_outlined,
                          color: amber,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            i['title']!,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text(i['sub']!),
                      ],
                    ),
                  ),
                ),
            ],
          ),
  );
}
