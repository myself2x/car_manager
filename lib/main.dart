import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'ai.dart';
import 'common.dart';
import 'data.dart';
import 'db_stub.dart' if (dart.library.js_interop) 'db_web.dart';
import 'more.dart';
import 'photo.dart';
import 'records.dart';

const appVersion = '1.3.0';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  setupDatabase();
  if (!kIsWeb) {
    try {
      await notifications.initialize(const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher')));
      await notifications
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
    } catch (_) {}
  }
  runApp(MaterialApp(
    title: '스마트 차량 관리',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
          seedColor: accent, primary: accent, surface: bg),
      scaffoldBackgroundColor: bg,
      appBarTheme: const AppBarTheme(
          backgroundColor: bg,
          foregroundColor: ink,
          surfaceTintColor: bg,
          titleTextStyle: TextStyle(
              color: ink, fontSize: 20, fontWeight: FontWeight.w800)),
    ),
    home: const HomeScreen(),
  ));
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
    final s = await Db.list('shops', order: 'main DESC, id');
    final ins = (await Db.list('insurance',
            carId: car['id'], order: 'endDate DESC'))
        .where((r) => r['kind'] == 'car');
    if (!mounted) return;
    setState(() {
      cars = list;
      shops = s;
      insurance = ins.isEmpty ? null : ins.first;
    });
    await scheduleAlerts();
  }

  Future<void> open(Widget w) async {
    await push(context, w);
    await load();
  }

  Widget carCard(Map<String, dynamic> car, double artHeight) {
    final photo = carPhoto(car['photo'] as String?);
    final model = '${car['brand'] ?? ''} ${car['model'] ?? ''}'.trim();
    return Panel(
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        Expanded(
          child: InkWell(
            onTap: () => open(CarLookScreen(car: car)),
            child: Column(children: [
              Container(
                height: artHeight,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                    color: const Color(0xFFE8EEFC),
                    borderRadius: BorderRadius.circular(14)),
                child: photo != null
                    ? Center(child: Image(image: photo, fit: BoxFit.contain))
                    : carArt(car['type'] ?? 0, car['color'] ?? 0),
              ),
              const SizedBox(height: 6),
              Text(model.isEmpty ? '눌러서 내 차 꾸미기' : model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: SizedBox(
            height: artHeight + 26,
            child: Material(
              color: accent,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => open(MaintenanceForm(car: car)),
                child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.build_outlined, color: Colors.white, size: 30),
                      SizedBox(height: 6),
                      Text('정비 기록',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800)),
                      Text('영수증 촬영',
                          style:
                              TextStyle(color: Colors.white, fontSize: 12)),
                    ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget menu(String label, String sub, IconData icon, Color color,
          Color tint, VoidCallback onTap) =>
      Expanded(
        child: Panel(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: LayoutBuilder(builder: (context, size) {
            final tall = size.maxHeight > 120;
            final big = size.maxHeight > 150;
            final badge = Container(
              width: big ? 64 : 44,
              height: big ? 64 : 44,
              decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(big ? 20 : 14)),
              child: Icon(icon, color: color, size: big ? 34 : 24),
            );
            final texts = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: tall
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: big ? 20 : 16,
                          fontWeight: FontWeight.w800)),
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: big ? 14 : 12, color: muted)),
                ]);
            return tall
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                    badge,
                    const SizedBox(height: 10),
                    texts
                  ]))
                : Row(children: [
                    badge,
                    const SizedBox(width: 8),
                    Expanded(child: texts)
                  ]);
          }),
        ),
      );

  Widget callCard(String label, String? name, bool filled, VoidCallback onOpen,
          VoidCallback onCall) =>
      Expanded(
        child: Panel(
          color: filled ? accent : Colors.white,
          onTap: onOpen,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('$label ›',
                maxLines: 1,
                style: TextStyle(
                    fontSize: 12, color: filled ? Colors.white : muted)),
            Text(name ?? '아직 없음',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: filled ? Colors.white : ink)),
            const SizedBox(height: 6),
            FilledButton(
              onPressed: onCall,
              style: FilledButton.styleFrom(
                  backgroundColor: filled ? Colors.white : accent,
                  foregroundColor: filled ? accent : Colors.white),
              child: Text(name == null ? '등록하기' : '전화',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      );

  void callInsurance(Map<String, dynamic> car) {
    final ins = insurance;
    if (ins == null) {
      open(InsuranceForm(car: car, kind: 'car'));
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
                for (final e in {
                  '사고접수': '${ins['claimPhone'] ?? ''}',
                  '긴급출동': '${ins['roadPhone'] ?? ''}'
                }.entries)
                  if (e.value.isNotEmpty)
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
    if (shops.isEmpty) {
      open(const ShopForm());
    } else if (shops.length == 1) {
      dial(context, '${shops.first['phone']}');
    } else {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('어느 정비소에 전화할까요?',
                    style:
                        TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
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
  }

  @override
  Widget build(BuildContext context) {
    if (cars.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final car = cars[index];
    final end = DateTime.tryParse('${insurance?['endDate']}');
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(builder: (context, size) {
          // 아주 작은 화면이나 큰 글씨에서는 잘리지 않게 스크롤합니다.
          final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
          final need = 500 * (scale > 1 ? scale : 1.0);
          final height = size.maxHeight > need ? size.maxHeight : need;
          final art = (height * 0.14).clamp(68.0, 140.0).toDouble();
          return SingleChildScrollView(
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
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
                                    showCheckmark: false,
                                    shape: const StadiumBorder(),
                                    side: BorderSide.none,
                                    backgroundColor: Colors.white,
                                    selectedColor: ink,
                                    labelStyle: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: i == index ? Colors.white : muted),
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
                            child: const Text('차 관리')),
                        TextButton(
                            onPressed: () => open(const SettingsScreen()),
                            child: const Text('설정')),
                      ]),
                      const SizedBox(height: 6),
                      carCard(car, art),
                      const SizedBox(height: 10),
                      Expanded(
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              menu(
                                  isEv(car) ? '충전 기록' : '주유 기록',
                                  isEv(car) ? '영수증 · 충전기' : '영수증 · 주유기',
                                  isEv(car)
                                      ? Icons.ev_station_outlined
                                      : Icons.local_gas_station_outlined,
                                  const Color(0xFF0F7A55),
                                  const Color(0xFFE2F5EC),
                                  () => open(FuelForm(car: car))),
                              const SizedBox(width: 10),
                              menu('전체 내역', '정비 · 주유 · 통계',
                                  Icons.assignment_outlined,
                                  const Color(0xFF6D28D9),
                                  const Color(0xFFF0E9FD),
                                  () => open(HistoryScreen(car: car))),
                            ]),
                      ),
                      const SizedBox(height: 10),
                      Expanded(
                        child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              menu('경고등 확인', '계기판 촬영',
                                  Icons.warning_amber_rounded, amber,
                                  const Color(0xFFFFF0DC),
                                  () => open(const WarningScreen())),
                              const SizedBox(width: 10),
                              menu('소모품 관리', '오일 · 타이어',
                                  Icons.tire_repair, const Color(0xFF0B6E7A),
                                  const Color(0xFFE3F4F6),
                                  () => open(PartsScreen(car: car))),
                            ]),
                      ),
                      const SizedBox(height: 10),
                      Row(children: [
                        callCard(
                            end == null ? '자동차보험' : '보험 · ${end.month}/${end.day} 만료',
                            insurance == null
                                ? null
                                : '${insurance!['company']}',
                            true,
                            () => open(InsuranceScreen(car: car)),
                            () => callInsurance(car)),
                        const SizedBox(width: 10),
                        callCard(
                            '내 정비소',
                            shops.isEmpty ? null : '${shops.first['name']}',
                            false,
                            () => open(const ShopsScreen()),
                            callShop),
                      ]),
                    ]),
              ),
            ),
          );
        }),
      ),
    );
  }
}
