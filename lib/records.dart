import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ai.dart';
import 'common.dart';
import 'data.dart';
import 'more.dart';

/// 계기판 사진에서 누적 주행거리를 읽어 입력칸에 넣습니다. (인터넷 없이 동작)
class MileageField extends StatelessWidget {
  const MileageField(this.controller,
      {super.key, required this.label, this.camera = false});
  final TextEditingController controller;
  final String label;
  final bool camera;

  Future<void> scan(BuildContext context) async {
    final photo = await takePhoto(context);
    if (photo == null) return;
    final best = await readOdometer(photo.path);
    if (!context.mounted) return;
    if (best.isNotEmpty) controller.text = best;
    toast(context, best.isEmpty ? '숫자를 찾지 못했습니다.' : '값이 맞는지 확인해 주세요.');
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: field(label,
            suffix: camera && !kIsWeb
                ? IconButton(
                    tooltip: '계기판 촬영',
                    icon: const Icon(Icons.camera_alt),
                    onPressed: () => scan(context))
                : null),
      );
}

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
    '엔진오일 교체', '타이어 교체', '배터리 교체', '와이퍼 교체', '에어컨 필터 교체', //
    '변속기오일 교체', '브레이크오일 교체', '파워핸들오일 교체', '냉각수 교체', //
    '라디에이터 수리', '발전기 수리', '기타 부품 수리'
  ];
  String? type;
  final custom = TextEditingController(),
      cost = TextEditingController(),
      shop = TextEditingController(),
      mileage = TextEditingController(),
      memo = TextEditingController(),
      oilName = TextEditingController(),
      oilGrade = TextEditingController();
  String lastOil = '';
  DateTime work = DateTime.now(), record = DateTime.now();

  @override
  void initState() {
    super.initState();
    if (isEv(widget.car)) {
      types = [
        '타이어 교체', '배터리 교체', '와이퍼 교체', '에어컨 필터 교체', //
        '감속기 오일 교체', '냉각수 교체', '브레이크액 교체', '배터리 점검', '기타 부품 수리'
      ];
    }
    final r = widget.row;
    if (r != null) {
      type = r['type'];
      cost.text = '${r['cost']}';
      shop.text = r['shop'] ?? '';
      mileage.text = (r['mileage'] as num?)?.toStringAsFixed(0) ?? '';
      memo.text = r['memo'] ?? '';
      oilName.text = r['oilName'] ?? '';
      oilGrade.text = r['oilGrade'] ?? '';
      work = DateTime.parse(r['workDate']);
      record = DateTime.parse(r['recordDate']);
      if (!types.contains(type)) types.add(type!);
    }
    // 직접 입력했던 항목을 목록에 추가
    Db.list('maintenance',
            carId: widget.car['id'], order: 'workDate DESC, id DESC')
        .then((rows) {
      if (!mounted) return;
      setState(() {
        types = {...types, for (final x in rows) '${x['type']}'}.toList();
        for (final x in rows) {
          if (oilText(x).isNotEmpty) {
            lastOil = oilText(x);
            break;
          }
        }
      });
    });
  }

  Future<void> receipt() async {
    final r = await askPhoto(
        context,
        '자동차 정비 영수증을 읽으세요. {"date":"YYYY-MM-DD","shop":"","mileage":0,'
        '"items":[{"name":"","cost":0}],"oilName":"","oilGrade":""} 형식. '
        'oilName은 엔진오일 제품명, oilGrade는 점도(예: 5W-30). cost는 부가세 포함 원 단위.');
    if (r == null || !mounted) return;
    final items = [
      for (final i in (r['items'] as List? ?? []))
        if (i is Map && i['name'] != null) i
    ];
    final date = DateTime.tryParse('${r['date']}');
    setState(() {
      if (date != null) work = date;
      if (r['shop'] != null) shop.text = '${r['shop']}';
      if (r['mileage'] != null) mileage.text = '${r['mileage']}';
      if (r['oilName'] != null) oilName.text = '${r['oilName']}';
      if (r['oilGrade'] != null) oilGrade.text = '${r['oilGrade']}';
    });
    if (items.isEmpty) return;
    final list = items.map((i) => '${i['name']}: ${i['cost'] ?? 0}원').join('\n');
    if (items.length > 1 &&
        await confirm(context,
            '$list\n\n항목별로 나눠 바로 저장할까요? (취소하면 하나로 합쳐 입력칸에 넣습니다)')) {
      for (final i in items) {
        await Db.save('maintenance', {
          'carId': widget.car['id'],
          'type': '${i['name']}',
          'cost': num.tryParse('${i['cost']}')?.round() ?? 0,
          'shop': shop.text.trim(),
          'recordDate': ymd.format(record),
          'workDate': ymd.format(work),
          'mileage': number(mileage),
          'memo': memo.text.trim(),
          if (isEngineOil('${i['name']}')) 'oilName': oilName.text.trim(),
          if (isEngineOil('${i['name']}')) 'oilGrade': oilGrade.text.trim(),
        });
      }
      if (mounted) Navigator.pop(context);
      return;
    }
    if (!mounted) return;
    setState(() {
      type = direct;
      custom.text = items.map((i) => '${i['name']}').join(', ');
      cost.text =
          '${items.fold<num>(0, (a, i) => a + (num.tryParse('${i['cost']}') ?? 0)).round()}';
    });
  }

  Future<void> pickShop() async {
    final shops = await Db.list('shops', order: 'main DESC, id');
    if (!mounted) return;
    if (shops.isEmpty) {
      await push(context, const ShopForm());
      return;
    }
    final name = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final s in shops)
            ListTile(
                title: Text('${s['name']}'),
                onTap: () => Navigator.pop(c, '${s['name']}')),
        ]),
      ),
    );
    if (name != null) shop.text = name;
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
          'oilName': isEngineOil(name) ? oilName.text.trim() : null,
          'oilGrade': isEngineOil(name) ? oilGrade.text.trim() : null,
        },
        widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => formPage(
      '${widget.car['name']} 정비 기록',
      [
        if (widget.row == null)
          OutlinedButton.icon(
              onPressed: receipt,
              style:
                  OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.receipt_long),
              label: const Text('영수증 촬영으로 입력')),
        DropdownButtonFormField<String>(
          key: ValueKey(type),
          isExpanded: true,
          value: type,
          decoration: field('정비 종류'),
          items: [
            for (final t in [...types, direct])
              DropdownMenuItem(value: t, child: Text(t))
          ],
          onChanged: (v) => setState(() => type = v),
        ),
        if (type == direct)
          TextField(
              controller: custom,
              onChanged: (_) => setState(() {}),
              decoration: field('정비 항목 이름')),
        if (isEngineOil(
            type == direct ? custom.text : type ?? '')) ...[
          pair(
              TextField(
                  controller: oilName, decoration: field('오일 제품명')),
              TextField(
                  controller: oilGrade,
                  decoration: field('점도 (예: 5W-30)'))),
          if (lastOil.isNotEmpty)
            Text('지난번 오일: $lastOil', style: const TextStyle(color: muted)),
        ],
        TextField(
            controller: cost,
            keyboardType: TextInputType.number,
            decoration: field('비용 (원)')),
        TextField(
            controller: shop,
            decoration: field('정비소',
                suffix: TextButton(
                    onPressed: pickShop, child: const Text('내 정비소')))),
        MileageField(mileage, label: '누적 주행거리 km (선택)', camera: true),
        pair(
            dateTile(context, '작업일', work, (d) => setState(() => work = d)),
            dateTile(
                context, '기록일', record, (d) => setState(() => record = d))),
        TextField(
            controller: memo, maxLines: 2, decoration: field('메모 (선택)')),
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
      memo = TextEditingController(),
      price = TextEditingController(),
      total = TextEditingController(),
      station = TextEditingController();
  DateTime date = DateTime.now();
  bool full = true;
  String fuel = '휘발유';
  List<String> stations = [];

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
      price.text = '${r['price'] ?? ''}';
      total.text = '${r['total'] ?? ''}';
      station.text = r['station'] ?? '';
    }
    if (fuels.contains(widget.car['fuelType'])) fuel = widget.car['fuelType'];
    if (fuels.contains(r?['fuelType'])) fuel = r!['fuelType'];
    Db.list('fuel', carId: widget.car['id'], order: 'id DESC').then((rows) {
      if (!mounted) return;
      setState(() {
        if (r == null &&
            rows.isNotEmpty &&
            fuels.contains(rows.first['fuelType'])) {
          fuel = rows.first['fuelType'];
        }
        stations = {
          for (final x in rows)
            if ('${x['station'] ?? ''}'.isNotEmpty) '${x['station']}'
        }.take(3).toList();
      });
    });
  }

  void calc() {
    final a = number(amount), won = number(price);
    if (a != null && won != null) total.text = '${(a * won).round()}';
  }

  Future<void> scan() async {
    final ev = isEv(widget.car);
    final r = await askPhoto(
        context,
        '${ev ? '전기차 충전 영수증 또는 충전기 화면' : '주유 영수증 또는 주유기 화면'}을 읽으세요. '
        '{"fuelType":"${fuels.join('|')}","price":0,"amount":0.0,"total":0,'
        '"station":"","date":"YYYY-MM-DD"} 형식. '
        'price는 단가(원), amount는 ${ev ? 'kWh' : '리터'}, '
        'station은 ${ev ? '충전소' : '주유소'} 상호.');
    if (r == null || !mounted) return;
    final d = DateTime.tryParse('${r['date']}');
    setState(() {
      if (fuels.contains(r['fuelType'])) fuel = r['fuelType'];
      if (r['price'] != null) price.text = '${r['price']}';
      if (r['amount'] != null) amount.text = '${r['amount']}';
      if (r['total'] != null) total.text = '${r['total']}';
      if (r['station'] != null) station.text = '${r['station']}';
      if (d != null && d.year >= 2000 && d.year <= 2100) date = d;
    });
    toast(context, '값이 맞는지 확인하고 주행거리를 넣어 주세요.');
  }

  Future<void> save() async {
    final km = number(mileage), liters = number(amount);
    if (km == null || km <= 0 || liters == null || liters <= 0) {
      toast(context, '주행거리와 주유(충전)량을 입력해 주세요.');
      return;
    }
    final won = number(price), sum = number(total);
    if (won != null &&
        sum != null &&
        (won * liters - sum).abs() > sum * 0.02 &&
        !await confirm(context, '단가 × 양이 금액과 다릅니다. 그대로 저장할까요?')) {
      return;
    }
    if (!mounted) return;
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
          'fuelType': isEv(widget.car) ? '전기' : fuel,
          'price': won?.round(),
          'total': sum?.round(),
          'station': station.text.trim(),
          'memo': memo.text.trim(),
        },
        widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final ev = isEv(widget.car);
    return formPage(
        '${widget.car['name']} ${ev ? '충전' : '주유'} 기록',
        [
          FilledButton.tonalIcon(
              onPressed: scan,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.camera_alt),
              label: Text(ev ? '영수증 · 충전기 화면 촬영' : '영수증 · 주유기 화면 촬영')),
          MileageField(mileage, label: '누적 주행거리 km (직접 입력)'),
          if (!ev)
            DropdownButtonFormField<String>(
              key: ValueKey(fuel),
              value: fuel,
              decoration: field('유종'),
              items: [
                for (final t in fuels)
                  DropdownMenuItem(value: t, child: Text(t))
              ],
              onChanged: (v) => fuel = v!,
            ),
          pair(
              TextField(
                  controller: amount,
                  onChanged: (_) => calc(),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: field(ev ? '충전량 (kWh)' : '주유량 (L)')),
              TextField(
                  controller: price,
                  onChanged: (_) => calc(),
                  keyboardType: TextInputType.number,
                  decoration: field('단가 (원)'))),
          pair(
              TextField(
                  controller: total,
                  keyboardType: TextInputType.number,
                  decoration: field('금액 (원)')),
              TextField(
                  controller: station,
                  decoration: field(ev ? '충전소' : '주유소'))),
          if (stations.isNotEmpty)
            Wrap(spacing: 8, children: [
              for (final n in stations)
                ActionChip(label: Text(n), onPressed: () => station.text = n)
            ]),
          if (!ev)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('가득 주유'),
                subtitle: const Text('연비 계산에 씁니다.'),
                value: full,
                onChanged: (v) => setState(() => full = v)),
          dateTile(context, '날짜', date, (d) => setState(() => date = d)),
          TextField(
              controller: memo, maxLines: 2, decoration: field('메모 (선택)')),
        ],
        save);
  }
}

/// 전기차 평균 전비: 총 주행거리 / 첫 기록 이후 총 충전량
String evAverage(List<Map<String, dynamic>> rows) {
  if (rows.length < 2) return '충전 기록이 두 번 이상이면 평균 전비를 보여 드립니다.';
  final sorted = [...rows]
    ..sort((a, b) => (a['mileage'] as num).compareTo(b['mileage'] as num));
  final km = (sorted.last['mileage'] as num) - (sorted.first['mileage'] as num);
  var kwh = 0.0;
  for (final r in sorted.skip(1)) {
    kwh += (r['fuelAmount'] as num).toDouble();
  }
  return kwh > 0 ? '평균 전비 약 ${(km / kwh).toStringAsFixed(1)} km/kWh' : '-';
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
  int year = DateTime.now().year;
  int month = DateTime.now().month;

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
      color: Colors.white,
      child: ListTile(
        title: Text(title),
        subtitle: Text(
            memo.isEmpty ? sub : '$sub\n${memo.split('\n').first}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis),
        trailing: Text(trailing,
            style:
                const TextStyle(color: accent, fontWeight: FontWeight.w700)),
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

  /// 기록의 금액. 금액이 비어 있으면 단가 × 양.
  static int fuelCost(Map<String, dynamic> r) =>
      (r['total'] as int?) ??
      (((r['price'] as int?) ?? 0) * (r['fuelAmount'] as num)).round();

  Widget stats(Map<int, double> eff) {
    final ev = isEv(widget.car);
    final gas = List<int>.filled(12, 0), fix = List<int>.filled(12, 0);
    for (final r in f) {
      final d = DateTime.parse(r['fuelDate']);
      if (d.year == year) gas[d.month - 1] += fuelCost(r);
    }
    for (final r in m) {
      final d = DateTime.parse(r['workDate']);
      if (d.year == year) fix[d.month - 1] += (r['cost'] as int?) ?? 0;
    }
    int sum(List<int> v) => v.fold(0, (a, b) => a + b);
    var top = 1;
    for (var i = 0; i < 12; i++) {
      if (gas[i] + fix[i] > top) top = gas[i] + fix[i];
    }
    final yearEff = [
      for (final r in f)
        if (eff[r['id']] != null &&
            DateTime.parse(r['fuelDate']).year == year)
          eff[r['id']]!
    ];
    const gasColor = accent, fixColor = Color(0xFFB86E00);
    final label = ev ? '충전' : '주유';

    return ListView(padding: const EdgeInsets.all(14), children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(
            tooltip: '이전 해',
            onPressed: () => setState(() => year--),
            icon: const Icon(Icons.chevron_left)),
        Text('$year년',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        IconButton(
            tooltip: '다음 해',
            onPressed: () => setState(() => year++),
            icon: const Icon(Icons.chevron_right)),
      ]),
      Panel(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Text('${comma.format(sum(gas) + sum(fix))}원',
              style:
                  const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          Text(
              '연간 합계 · $label ${comma.format(sum(gas))} · 정비 ${comma.format(sum(fix))}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 12),
          Text(
              '$month월  $label ${comma.format(gas[month - 1])}원 · 정비 ${comma.format(fix[month - 1])}원',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          SizedBox(
            height: 140,
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < 12; i++)
                Expanded(
                  child: InkWell(
                    onTap: () => setState(() => month = i + 1),
                    child: Column(children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (_, c) => Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                  width: 14,
                                  height: c.maxHeight * fix[i] / top,
                                  color: fixColor),
                              Container(
                                  width: 14,
                                  height: c.maxHeight * gas[i] / top,
                                  color: gasColor),
                            ],
                          ),
                        ),
                      ),
                      Text('${i + 1}',
                          style: TextStyle(
                              fontSize: 11,
                              color: month == i + 1 ? ink : muted,
                              fontWeight: month == i + 1
                                  ? FontWeight.w800
                                  : FontWeight.w400)),
                    ]),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.square, size: 12, color: gasColor),
            Text(' $label   ', style: const TextStyle(fontSize: 12)),
            const Icon(Icons.square, size: 12, color: fixColor),
            const Text(' 정비', style: TextStyle(fontSize: 12)),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      Panel(
        padding: const EdgeInsets.all(14),
        child: Text(
            ev
                ? evAverage(f)
                : yearEff.isEmpty
                    ? '평균 연비: 가득 주유 기록이 두 번 이상이면 계산합니다.'
                    : '$year년 평균 연비 ${(yearEff.fold<double>(0, (a, b) => a + b) / yearEff.length).toStringAsFixed(1)} km/L',
            style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final ev = isEv(widget.car);
    final eff = ev ? <int, double>{} : efficiency(f);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
            title: Text('${widget.car['name']} 전체 내역'),
            bottom: TabBar(tabs: [
              const Tab(text: '정비'),
              Tab(text: ev ? '충전' : '주유'),
              const Tab(text: '통계')
            ])),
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
                    if (oilText(r).isNotEmpty) oilText(r),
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
                  [
                    '${r['fuelDate']}',
                    if (!ev && r['fuelType'] != null) '${r['fuelType']}',
                    '${r['fuelAmount']} ${ev ? 'kWh' : 'L'}',
                    if (r['price'] != null)
                      '${comma.format(r['price'])}원/${ev ? 'kWh' : 'L'}',
                    if (r['total'] != null) '${comma.format(r['total'])}원',
                    if ('${r['station'] ?? ''}'.isNotEmpty) '${r['station']}',
                    if (!ev && r['fullTank'] == 1) '가득',
                  ].join(', '),
                  eff[r['id']] == null
                      ? '-'
                      : '${eff[r['id']]!.toStringAsFixed(1)} km/L',
                  FuelForm(car: widget.car, row: r))
          ]),
          stats(eff),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- 소모품 관리
class PartsScreen extends StatefulWidget {
  const PartsScreen({super.key, required this.car});
  final Map<String, dynamic> car;
  @override
  State<PartsScreen> createState() => _PartsScreenState();
}

class _PartsScreenState extends State<PartsScreen> {
  List<Part> parts = [];
  Odometer? odo;
  late Map<String, dynamic> car = widget.car;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final all = await Db.list('cars');
    car = all.firstWhere((c) => c['id'] == widget.car['id']);
    final p = await Part.of(car);
    final o = await Odometer.of(car);
    if (mounted) {
      setState(() {
        parts = p;
        odo = o;
      });
    }
    await scheduleAlerts();
  }

  Future<void> editOdometer() async {
    final c = TextEditingController(text: odo?.km?.toStringAsFixed(0) ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('지금 계기판 숫자'),
        content: MileageField(c, label: '누적 주행거리 (km)', camera: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(d, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true),
              child: const Text('저장')),
        ],
      ),
    );
    final km = number(c);
    if (ok != true || km == null || km <= 0) return;
    await Db.save(
        'cars', {'odo': km, 'odoDate': ymd.format(DateTime.now())}, car['id']);
    await load();
  }

  Future<void> edit(Part? part) async {
    final name = TextEditingController(text: part?.name ?? '');
    final km = TextEditingController(text: '${part?.km ?? ''}');
    final months = TextEditingController(text: '${part?.months ?? ''}');
    final lastKm =
        TextEditingController(text: part?.lastKm?.toStringAsFixed(0) ?? '');
    DateTime? lastDate = part?.lastDate;
    final action = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(part == null ? '항목 추가' : '${part.name} 주기'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: name, decoration: field('항목 이름')),
              const SizedBox(height: 8),
              pair(
                  TextField(
                      controller: km,
                      keyboardType: TextInputType.number,
                      decoration: field('주기 km')),
                  TextField(
                      controller: months,
                      keyboardType: TextInputType.number,
                      decoration: field('주기 개월'))),
              const SizedBox(height: 8),
              dateTile(c, '마지막 교체일', lastDate, (d) => set(() => lastDate = d)),
              const SizedBox(height: 8),
              TextField(
                  controller: lastKm,
                  keyboardType: TextInputType.number,
                  decoration: field('교체 때 주행거리 (선택)')),
            ]),
          ),
          actions: [
            if (part != null)
              TextButton(
                  onPressed: () => Navigator.pop(c, 'delete'),
                  child: const Text('삭제')),
            TextButton(
                onPressed: () => Navigator.pop(c), child: const Text('취소')),
            FilledButton(
                onPressed: () => Navigator.pop(c, 'save'),
                child: const Text('저장')),
          ],
        ),
      ),
    );
    if (action == 'delete') {
      if (!mounted || !await confirm(context, '${part!.name} 항목을 삭제할까요?')) {
        return;
      }
      await Db.delete('parts', part.row['id']);
    } else if (action == 'save' && name.text.trim().isNotEmpty) {
      await Db.save(
          'parts',
          {
            'carId': car['id'],
            'name': name.text.trim(),
            'km': int.tryParse(km.text.replaceAll(',', '')),
            'months': int.tryParse(months.text),
            'lastDate': lastDate == null ? null : ymd.format(lastDate!),
            'lastKm': number(lastKm),
          },
          part?.row['id']);
    } else {
      return;
    }
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('소모품 관리')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          Text('${car['name']} · 주기는 예시이며 눌러서 바꿀 수 있어요',
              style: const TextStyle(color: muted, fontSize: 13)),
          const SizedBox(height: 8),
          Panel(
            onTap: editOdometer,
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Expanded(
                  child: Text(odo?.km == null
                      ? '누적 주행거리를 넣으면 거리도 계산해요'
                      : '누적 주행거리 ${comma.format(odo!.km)} km')),
              const Text('고치기 ›',
                  style:
                      TextStyle(color: accent, fontWeight: FontWeight.w700)),
            ]),
          ),
          for (final p in parts)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Panel(
                onTap: () => edit(p),
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text(p.name,
                                style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800))),
                        Text(p.remain,
                            style: TextStyle(
                                color: p.used >= 0.8 ? amber : ink,
                                fontWeight: FontWeight.w700)),
                      ]),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                          value: p.used,
                          minHeight: 6,
                          backgroundColor: line,
                          color: p.used >= 0.8 ? amber : accent),
                      const SizedBox(height: 4),
                      if (p.lastOil.isNotEmpty)
                        Text('지난번 오일: ${p.lastOil}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                          '주기 ${[
                            if (p.km != null) '${comma.format(p.km)} km',
                            if (p.months != null) '${p.months}개월'
                          ].join(' / ')}',
                          style: const TextStyle(fontSize: 12, color: muted)),
                    ]),
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton(
              onPressed: () => edit(null), child: const Text('+ 항목 추가')),
        ]),
      );
}
