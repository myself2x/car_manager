import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ai.dart';
import 'common.dart';
import 'data.dart';
import 'more.dart';
import 'photo.dart';
import 'records.dart';

const _green = Color(0xFF0F8A55);
const _teal = Color(0xFF0B8C8C);
const _soft = Color(0xFFEEF3FF);

String _dot(Object? date) {
  final d = DateTime.tryParse('$date');
  return d == null
      ? '-'
      : '${d.year}.${'${d.month}'.padLeft(2, '0')}.${'${d.day}'.padLeft(2, '0')}';
}

Future<void> openMap(BuildContext c, Map<String, dynamic> shop) async {
  final address = '${shop['address'] ?? ''}'.trim();
  final query = address.isEmpty ? '${shop['name']}' : address;
  var ok = false;
  try {
    ok = await launchUrl(Uri.https('map.naver.com', '/p/search/$query'),
        mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!ok && c.mounted) toast(c, '지도를 열지 못했습니다.');
}

/// 지도에서 주변 정비소 검색 (API 키·위치 권한 없이)
Future<void> openNearbyShops(BuildContext c) async {
  var ok = false;
  try {
    ok = await launchUrl(Uri.https('map.naver.com', '/p/search/자동차 정비소'),
        mode: LaunchMode.externalApplication);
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
  Part? nextPart;
  int alerts = 0;
  int index = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final list = await Db.list('cars', order: 'id');
    if (index >= list.length) index = 0;
    final car = list[index];
    final work = await Db.list('maintenance',
        carId: car['id'], order: 'workDate DESC, id DESC');
    final fuel = await Db.list('fuel',
        carId: car['id'], order: 'fuelDate DESC, id DESC');
    final parts = await Part.of(car);
    final done = [
      for (final p in parts)
        if (p.lastDate != null) p
    ]..sort((a, b) => b.lastDate!.compareTo(a.lastDate!));
    final due = [
      for (final p in parts)
        if (p.due != null) p
    ]..sort((a, b) => a.due!.compareTo(b.due!));
    final s = await Db.list('shops', order: 'main DESC, id');
    final ins = (await Db.list('insurance',
            carId: car['id'], order: 'endDate DESC'))
        .where((r) => r['kind'] == 'car');
    final count = (await upcomingAlerts()).length;
    if (!mounted) return;
    setState(() {
      cars = list;
      shops = s;
      insurance = ins.isEmpty ? null : ins.first;
      lastWork = work.isEmpty ? null : work.first;
      lastFuel = fuel.isEmpty ? null : fuel.first;
      lastPart = done.isEmpty ? null : done.first;
      nextPart = due.isEmpty ? null : due.first;
      alerts = count;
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
      '긴급출동': '${ins['roadPhone'] ?? ''}'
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
                Text('${ins['company']}에 전화',
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w800)),
                for (final e in numbers.entries)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 52)),
                      onPressed: () {
                        Navigator.pop(c);
                        dial(context, e.value);
                      },
                      child: Text('${e.key} ${e.value}'),
                    ),
                  ),
                TextButton(
                    onPressed: () => Navigator.pop(c), child: const Text('취소')),
              ]),
        ),
      ),
    );
  }

  void callShop() {
    if (shops.length == 1) {
      dial(context, '${shops.first['phone']}');
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('어느 정비소에 전화할까요?',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            ),
            for (final s in shops)
              ListTile(
                title: Text('${s['name']}'),
                subtitle: Text('${s['phone']}'),
                trailing: FilledButton(
                    onPressed: () {
                      Navigator.pop(c);
                      dial(context, '${s['phone']}');
                    },
                    child: const Text('전화 걸기')),
              ),
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('취소')),
          ]),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ 조각
  Widget text(String t, double size,
          {Color color = ink, FontWeight weight = FontWeight.w500}) =>
      Text(t,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontSize: size, height: 1.25, color: color, fontWeight: weight));

  Widget circle(IconData icon, Color color, Color tint, [double size = 38]) =>
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
        child: Icon(icon, color: color, size: size * 0.56),
      );

  Widget pill(String label, VoidCallback onTap,
          {Color back = Colors.white, IconData? icon}) =>
      Material(
        color: back,
        shape: const StadiumBorder(side: BorderSide(color: Color(0xFFC9D6FF))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: accent),
                const SizedBox(width: 3),
              ],
              text(label, 12, color: accent, weight: FontWeight.w800),
            ]),
          ),
        ),
      );

  Widget summary(IconData icon, Color color, String label, String date,
          String sub) =>
      Expanded(
        child: Column(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(height: 3),
          text(label, 10, color: muted),
          text(date, 13, weight: FontWeight.w800),
          text(sub, 9.5, color: muted),
        ]),
      );

  Widget carCard(Map<String, dynamic> car) {
    final photo = carPhoto(car['photo'] as String?);
    final model = '${car['brand'] ?? ''} ${car['model'] ?? ''}'.trim();
    final ev = isEv(car);
    final work = lastWork, fuel = lastFuel, part = lastPart;
    return Panel(
      padding: const EdgeInsets.all(8),
      child: Column(children: [
        SizedBox(
          height: 92,
          child: Row(children: [
            Expanded(
              flex: 11,
              child: InkWell(
                onTap: () => open(CarLookScreen(car: car)),
                child: photo != null
                    ? Center(child: Image(image: photo, fit: BoxFit.contain))
                    : carArt(car['type'] ?? 0, car['color'] ?? 0),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 9,
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    text(model.isEmpty ? '${car['name']}' : model, 15,
                        weight: FontWeight.w800),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: () => open(MaintenanceForm(car: car)),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 8)),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('정비 기록',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ]),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
              color: const Color(0xFFF5F8FF),
              borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            summary(
                Icons.build_outlined,
                accent,
                '마지막 정비',
                _dot(work?['workDate']),
                work == null ? '기록 없음' : '${work['type']}'),
            summary(
                Icons.album_outlined,
                _teal,
                '마지막 소모품 교체',
                part == null ? '-' : _dot(ymd.format(part.lastDate!)),
                part == null ? '기록 없음' : '${part.name} 교체'),
            summary(
                ev ? Icons.ev_station_outlined : Icons.local_gas_station_outlined,
                _green,
                ev ? '최근 충전' : '최근 주유',
                _dot(fuel?['fuelDate']),
                fuel == null
                    ? '기록 없음'
                    : '${ev ? '충전' : '주유'} (${fuel['fuelAmount']}${ev ? 'kWh' : 'L'})'),
          ]),
        ),
      ]),
    );
  }

  Widget nextCard(Map<String, dynamic> car) {
    final part = nextPart;
    var sub = '교체한 날을 알려 주면 계산해요';
    if (part != null) {
      final due = part.due!;
      final month = '${due.year}.${'${due.month}'.padLeft(2, '0')}';
      if (due.isBefore(DateTime.now())) {
        sub = '교체 시기가 지났어요';
      } else if (part.remainKm != null && part.remainKm! > 0) {
        sub = '약 ${comma.format(part.remainKm)} km 후 ( $month 예정 )';
      } else {
        sub = '$month 예정';
      }
    }
    return Panel(
      color: _soft,
      onTap: () => open(PartsScreen(car: car)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Row(children: [
        circle(Icons.calendar_month, accent, const Color(0xFFDCE6FF)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text('다음 정비 예정', 11, color: muted),
                text(part == null ? '아직 예정 없음' : '${part.name} 교체', 13.5,
                    weight: FontWeight.w800),
                text(sub, 10.5, color: muted),
              ]),
        ),
        pill('상세보기 ›', () => open(PartsScreen(car: car))),
      ]),
    );
  }

  Widget recentCard(Map<String, dynamic> car) {
    final work = lastWork;
    return Panel(
      onTap: () => open(
          work == null ? MaintenanceForm(car: car) : HistoryScreen(car: car)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.check_circle, color: accent, size: 16),
          const SizedBox(width: 6),
          text('최근 정비 내역 상세', 11.5, weight: FontWeight.w800),
        ]),
        const SizedBox(height: 5),
        Row(children: [
          Container(
            width: 60,
            height: 42,
            decoration: BoxDecoration(
                color: _soft, borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.car_repair, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: work == null
                    ? [text('아직 정비 기록이 없어요', 12, color: muted)]
                    : [
                        text('${work['type']}', 12.5, weight: FontWeight.w800),
                        if ('${work['shop'] ?? ''}'.isNotEmpty)
                          text('${work['shop']}', 10.5, color: muted),
                        text(
                            [
                              _dot(work['workDate']),
                              if (work['mileage'] != null)
                                '${comma.format(work['mileage'])} km',
                            ].join('  ·  '),
                            10.5,
                            color: muted),
                      ]),
          ),
          pill(
              work == null ? '기록하기' : '상세보기 ›',
              () => open(work == null
                  ? MaintenanceForm(car: car)
                  : HistoryScreen(car: car)),
              back: _soft),
        ]),
      ]),
    );
  }

  Widget menu(String label, String sub, IconData icon, Color color, Color tint,
          VoidCallback onTap) =>
      Expanded(
        child: Panel(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Row(children: [
            circle(icon, color, tint),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    text(label, 12.5, weight: FontWeight.w800),
                    text(sub, 9.5, color: muted),
                  ]),
            ),
            const Icon(Icons.chevron_right, size: 16, color: muted),
          ]),
        ),
      );

  Widget insuranceCard(Map<String, dynamic> car) {
    final ins = insurance;
    final end = DateTime.tryParse('${ins?['endDate']}');
    return Panel(
      color: accent,
      onTap: () => open(InsuranceScreen(car: car)),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(children: [
        const Icon(Icons.shield_outlined, color: Colors.white, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                text(ins == null ? '자동차보험' : '자동차보험 · ${ins['company']}', 11.5,
                    color: Colors.white),
                text(
                    ins == null
                        ? '등록해 주세요'
                        : end == null
                            ? '만기일을 넣어 주세요'
                            : '만기일 ${_dot(ins['endDate'])}',
                    15,
                    color: Colors.white,
                    weight: FontWeight.w800),
              ]),
        ),
        const SizedBox(width: 8),
        Column(mainAxisSize: MainAxisSize.min, children: [
          pill(ins == null ? '등록하기' : '바로 전화', () => callInsurance(car),
              icon: ins == null ? Icons.add : Icons.call),
          const SizedBox(height: 3),
          text('사고접수 · 긴급출동', 9, color: Colors.white),
        ]),
      ]),
    );
  }

  Widget shopCard() {
    final shop = shops.isEmpty ? null : shops.first;
    final address = '${shop?['address'] ?? ''}';
    return Panel(
      onTap: () => open(const ShopsScreen()),
      padding: const EdgeInsets.all(8),
      child: Row(children: [
        Container(
          width: 72,
          height: 62,
          decoration: BoxDecoration(
              color: _soft, borderRadius: BorderRadius.circular(10)),
          child: const Icon(Icons.storefront, color: accent, size: 34),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: text('정비소 안내', 11, weight: FontWeight.w800)),
                  if (shop != null)
                    InkWell(
                      onTap: () => openNearbyShops(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: text('주변 찾기', 11,
                            color: accent, weight: FontWeight.w800),
                      ),
                    ),
                  text('더보기 ›', 11, color: muted),
                ]),
                text(shop == null ? '자주 가는 정비소를 등록해 주세요' : '${shop['name']}',
                    shop == null ? 11.5 : 13.5,
                    weight: FontWeight.w800),
                if (shop != null)
                  text(address.isEmpty ? '${shop['phone']}' : address, 10.5,
                      color: muted),
                const SizedBox(height: 4),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (shop == null) ...[
                    pill('주변 찾기', () => openNearbyShops(context),
                        icon: Icons.search),
                    const SizedBox(width: 6),
                    pill('등록하기', () => open(const ShopForm()), icon: Icons.add),
                  ] else ...[
                    pill('전화', callShop, icon: Icons.call),
                    const SizedBox(width: 6),
                    pill('찾아가기 ›', () => openMap(context, shop),
                        icon: Icons.location_on),
                  ],
                ]),
              ]),
        ),
      ]),
    );
  }

  Widget header() => Row(children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < cars.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('${cars[i]['name']}'),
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
        TextButton(
            onPressed: () => open(const CarsScreen()),
            child: const Text('차 관리',
                style: TextStyle(fontWeight: FontWeight.w800))),
        IconButton(
            tooltip: '설정',
            onPressed: () => open(const SettingsScreen()),
            icon: const Icon(Icons.settings_outlined, color: ink)),
      ]);

  Widget bottomBar(Map<String, dynamic> car) => NavigationBar(
        height: 58,
        backgroundColor: Colors.white,
        selectedIndex: 0,
        onDestinationSelected: (i) {
          if (i == 1) open(HistoryScreen(car: car));
          if (i == 2) open(const AlertsScreen());
          if (i == 3) open(const SettingsScreen());
        },
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home), label: '홈'),
          const NavigationDestination(
              icon: Icon(Icons.bar_chart), label: '기록'),
          NavigationDestination(
              icon: Badge(
                  isLabelVisible: alerts > 0,
                  label: Text('$alerts'),
                  child: const Icon(Icons.notifications_none)),
              label: '알림'),
          const NavigationDestination(
              icon: Icon(Icons.person_outline), label: '마이페이지'),
        ],
      );

  @override
  Widget build(BuildContext context) {
    if (cars.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final car = cars[index];
    final ev = isEv(car);
    const gap = SizedBox(height: 6);
    return Scaffold(
      bottomNavigationBar: bottomBar(car),
      body: SafeArea(
        // 폭 360 기준으로 그린 뒤 화면에 맞춰 줄이거나 늘려 스크롤이 없게 합니다.
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.noScaling),
          child: LayoutBuilder(builder: (context, size) {
            final height = math.max(
                600.0, size.maxHeight * 360 / math.max(size.maxWidth, 1));
            return FittedBox(
              fit: BoxFit.contain,
              alignment: Alignment.topCenter,
              // 남는 높이는 칸 사이에 나눕니다. 내용이 더 크면 전체가 줄어듭니다.
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    minWidth: 360, maxWidth: 360, minHeight: height),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header(),
                        gap,
                        carCard(car),
                        gap,
                        nextCard(car),
                        gap,
                        recentCard(car),
                        gap,
                        Row(children: [
                          menu(
                              ev ? '충전 기록' : '주유 기록',
                              ev ? '영수증 · 충전기' : '영수증 · 주유기',
                              ev
                                  ? Icons.ev_station_outlined
                                  : Icons.local_gas_station_outlined,
                              _green,
                              const Color(0xFFE2F5EC),
                              () => open(FuelForm(car: car))),
                          const SizedBox(width: 8),
                          menu('정비 이력', '정비 내역 보기', Icons.build_outlined,
                              accent, _soft,
                              () => open(HistoryScreen(car: car))),
                        ]),
                        const SizedBox(height: 6),
                        Row(children: [
                          menu('경고등 확인', '계기판 촬영', Icons.warning_amber_rounded,
                              amber, const Color(0xFFFFF0DC),
                              () => open(const WarningScreen())),
                          const SizedBox(width: 8),
                          menu('소모품 관리', '교체 주기 확인', Icons.album_outlined,
                              _teal, const Color(0xFFE3F4F6),
                              () => open(PartsScreen(car: car))),
                        ]),
                        gap,
                        insuranceCard(car),
                        gap,
                        shopCard(),
                      ]),
                ),
              ),
            );
          }),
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
    final car = cars.firstWhere((c) => '${c['id']}' == item['carId'],
        orElse: () => cars.first);
    if (!mounted) return;
    await push(
        context,
        item['kind'] == 'part'
            ? PartsScreen(car: car)
            : InsuranceScreen(car: car));
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('알림')),
        body: items == null
            ? const Center(child: CircularProgressIndicator())
            : items!.isEmpty
                ? const Center(child: Text('지금 챙길 것이 없어요.'))
                : ListView(padding: const EdgeInsets.all(14), children: [
                    for (final i in items!)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Panel(
                          onTap: () => open(i),
                          padding: const EdgeInsets.all(14),
                          child: Row(children: [
                            const Icon(Icons.notifications_active_outlined,
                                color: amber),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text(i['title']!,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800))),
                            Text(i['sub']!),
                          ]),
                        ),
                      ),
                  ]),
      );
}
