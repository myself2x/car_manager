import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'ai.dart';
import 'common.dart';
import 'data.dart';
import 'more.dart';
import 'style.dart';

/// 계기판을 찍어 주행거리를 입력칸에 넣습니다.
Future<void> scanOdometer(
  BuildContext context,
  TextEditingController controller,
) async {
  final photo = await takePhoto(context);
  if (photo == null) return;
  final best = await readOdometer(photo.path);
  if (!context.mounted) return;
  if (best.isNotEmpty) controller.text = grouped(best);
  toast(context, best.isEmpty ? '숫자를 찾지 못했습니다.' : '값이 맞는지 확인해 주세요.');
}

/// 계기판 사진에서 누적 주행거리를 읽어 입력칸에 넣습니다. (인터넷 없이 동작)
class MileageField extends StatelessWidget {
  const MileageField(
    this.controller, {
    super.key,
    required this.label,
    this.camera = false,
  });
  final TextEditingController controller;
  final String label;
  final bool camera;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: TextInputType.number,
    decoration: field(
      label,
      suffix: camera && !kIsWeb
          ? IconButton(
              tooltip: '계기판 촬영',
              icon: const Icon(Icons.camera_alt),
              onPressed: () => scanOdometer(context, controller),
            )
          : null,
    ),
  );
}

// ---------------------------------------------------------------- 기록 화면
enum Log { work, fuel }

String logName(Log log, Map<String, dynamic> car) =>
    log == Log.work ? '정비' : (isEv(car) ? '충전' : '주유');

/// 새 기록과 지난 내역을 한 화면에서 봅니다.
class RecordScreen extends StatefulWidget {
  const RecordScreen({super.key, required this.car, required this.log});
  final Map<String, dynamic> car;
  final Log log;
  @override
  State<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends State<RecordScreen> {
  int tab = 0;

  @override
  Widget build(BuildContext context) => RecordPage(
    title: '${logName(widget.log, widget.car)} 기록',
    car: widget.car,
    child: Column(
      children: [
        Switcher(const ['새 기록', '지난 내역'], tab, (i) {
          FocusScope.of(context).unfocus();
          setState(() => tab = i);
        }),
        Expanded(
          // 내역을 보고 돌아와도 입력하던 값이 남습니다.
          child: IndexedStack(
            index: tab,
            children: [
              widget.log == Log.work
                  ? MaintenanceForm(car: widget.car)
                  : FuelForm(car: widget.car),
              HistoryList(car: widget.car, log: widget.log),
            ],
          ),
        ),
      ],
    ),
  );
}

/// 지난 기록 고치기
Widget editPage(Log log, Map<String, dynamic> car, Map<String, dynamic> row) =>
    RecordPage(
      title: '${logName(log, car)} 기록 수정',
      car: car,
      child: log == Log.work
          ? MaintenanceForm(car: car, row: row)
          : FuelForm(car: car, row: row),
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
    '엔진오일 교체', '타이어 교체', '배터리 교체', '와이퍼 교체', '에어컨 필터 교체', //
    '변속기오일 교체', '브레이크오일 교체', '파워핸들오일 교체', '냉각수 교체', //
    '라디에이터 수리', '발전기 수리', '기타 부품 수리',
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
        '감속기 오일 교체', '냉각수 교체', '브레이크액 교체', '배터리 점검', '기타 부품 수리',
      ];
    }
    final r = widget.row;
    if (r != null) {
      type = r['type'];
      cost.text = grouped(r['cost']);
      shop.text = r['shop'] ?? '';
      mileage.text = grouped(r['mileage']);
      memo.text = r['memo'] ?? '';
      oilName.text = r['oilName'] ?? '';
      oilGrade.text = r['oilGrade'] ?? '';
      work = DateTime.parse(r['workDate']);
      record = DateTime.parse(r['recordDate']);
      if (!types.contains(type)) types.add(type!);
    }
    // 직접 입력했던 항목을 목록에 추가
    Db.list(
      'maintenance',
      carId: widget.car['id'],
      order: 'workDate DESC, id DESC',
    ).then((rows) {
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
      'oilName은 엔진오일 제품명, oilGrade는 점도(예: 5W-30). cost는 부가세 포함 원 단위.',
      need: ['items'],
    );
    if (r == null || !mounted) return;
    final items = [
      for (final i in (r['items'] as List? ?? []))
        if (i is Map && i['name'] != null) i,
    ];
    final date = realDate(r['date']);
    setState(() {
      if (date != null) work = date;
      if (r['shop'] != null) shop.text = '${r['shop']}';
      if (r['mileage'] != null) mileage.text = grouped(r['mileage']);
      if (r['oilName'] != null) oilName.text = '${r['oilName']}';
      if (r['oilGrade'] != null) oilGrade.text = '${r['oilGrade']}';
    });
    if (items.isEmpty) return;
    final list = items
        .map((i) => '${i['name']}: ${i['cost'] ?? 0}원')
        .join('\n');
    if (items.length > 1 &&
        await confirm(
          context,
          '$list\n\n항목별로 나눠 바로 저장할까요? (취소하면 하나로 합쳐 입력칸에 넣습니다)',
        )) {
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
      cost.text = grouped(
        items.fold<num>(0, (a, i) => a + (num.tryParse('${i['cost']}') ?? 0)),
      );
    });
  }

  Future<void> pickShop() async {
    final shops = await Db.list('shops', order: 'main DESC, id');
    if (!mounted) return;
    if (shops.isEmpty) {
      await push(context, const ShopForm());
      return;
    }
    final name = await pickOne(context, '내 정비소', [
      for (final s in shops) '${s['name']}',
    ], selected: shop.text);
    if (name != null) shop.text = name;
  }

  Future<void> save() async {
    final name = type == direct ? custom.text.trim() : type;
    final won = number(cost);
    if (name == null || name.isEmpty || won == null) {
      toast(context, '정비 종류와 비용을 입력해 주세요.');
      return;
    }
    await Db.save('maintenance', {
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
    }, widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  Future<void> pickType() async {
    final t = await pickOne(context, '정비 종류', [
      ...types,
      direct,
    ], selected: type);
    if (t != null && mounted) setState(() => type = t);
  }

  @override
  Widget build(BuildContext context) => recordForm([
    if (widget.row == null)
      BlueCard(
        icon: Icons.photo_camera_outlined,
        label: '정비 영수증',
        title: '사진으로 자동 입력',
        onTap: receipt,
        trailing: Pill('촬영', receipt, white: true),
      ),
    heroCard(
      blueTone,
      Icons.build_outlined,
      '정비 종류',
      fit(type ?? '눌러서 선택', heavy(23, color: type == null ? sub : deep)),
      onTap: pickType,
    ),
    rows([
      if (type == direct)
        InputRow('항목 이름', custom, onChanged: (_) => setState(() {})),
      InputRow('비용', cost, unit: '원', kind: Kind.whole, strong: true),
      InputRow(
        '정비소',
        shop,
        hint: '선택 입력',
        trailing: downButton('내 정비소', pickShop),
      ),
      InputRow(
        '누적 주행거리',
        mileage,
        unit: 'km',
        hint: '선택 입력',
        kind: Kind.whole,
        trailing: kIsWeb
            ? null
            : IconButton(
                tooltip: '계기판 촬영',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.photo_camera_outlined,
                  color: blue,
                  size: 22,
                ),
                onPressed: () => scanOdometer(context, mileage),
              ),
      ),
      if (isEngineOil(type == direct ? custom.text : type ?? '')) ...[
        InputRow(
          '오일 제품',
          oilName,
          hint: lastOil.isEmpty ? '선택 입력' : '지난번 $lastOil',
        ),
        InputRow('점도', oilGrade, hint: '예: 5W-30'),
      ],
    ]),
    rows([
      dateRow(context, '작업일', work, (d) => setState(() => work = d)),
      dateRow(context, '기록일', record, (d) => setState(() => record = d)),
      InputRow('메모', memo, hint: '선택 입력', kind: Kind.memo),
    ]),
  ], save);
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
  final mileageFocus = FocusNode();
  bool full = true;
  String fuel = '휘발유';
  List<String> stations = [];

  @override
  void initState() {
    super.initState();
    final r = widget.row;
    if (r != null) {
      mileage.text = grouped(r['mileage']);
      amount.text = '${r['fuelAmount']}';
      memo.text = r['memo'] ?? '';
      date = DateTime.parse(r['fuelDate']);
      full = r['fullTank'] == 1;
      price.text = grouped(r['price']);
      total.text = grouped(r['total']);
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
            if ('${x['station'] ?? ''}'.isNotEmpty) '${x['station']}',
        }.take(8).toList();
      });
    });
  }

  @override
  void dispose() {
    mileageFocus.dispose();
    super.dispose();
  }

  void calc() {
    final a = number(amount), won = number(price);
    if (a != null && won != null) total.text = grouped((a * won).round());
  }

  Future<void> scan() async {
    final ev = isEv(widget.car);
    final r = await askPhoto(
      context,
      '${ev ? '전기차 충전 영수증 또는 충전기 화면' : '주유 영수증'}을 읽으세요. '
      '{"fuelType":"${fuels.join('|')}","price":0,"amount":0.0,"total":0,'
      '"station":"","date":"YYYY-MM-DD"} 형식. '
      'price는 단가(원), amount는 ${ev ? 'kWh' : '리터'}, '
      'station은 ${ev ? '충전소' : '주유소'} 상호.',
      need: ['amount'],
    );
    if (r == null || !mounted) return;
    final d = realDate(r['date']);
    setState(() {
      if (fuels.contains(r['fuelType'])) fuel = r['fuelType'];
      if (r['price'] != null) price.text = grouped(r['price']);
      if (r['amount'] != null) amount.text = '${r['amount']}';
      if (r['total'] != null) total.text = grouped(r['total']);
      if (r['station'] != null) station.text = '${r['station']}';
      if (d != null && d.year >= 2000 && d.year <= 2100) date = d;
    });
    toast(context, '값이 맞는지 확인해 주세요. 주행거리는 나중에 넣어도 됩니다.');
  }

  Future<void> save() async {
    final km = number(mileage), liters = number(amount);
    if (liters == null || liters <= 0) {
      toast(context, '${logName(Log.fuel, widget.car)}량을 입력해 주세요.');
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
    if (widget.row == null && km != null) {
      final last = await Db.list(
        'fuel',
        carId: widget.car['id'],
        order: 'mileage DESC',
      );
      if (!mounted) return;
      if (last.isNotEmpty &&
          km <= ((last.first['mileage'] as num?) ?? 0) &&
          !await confirm(context, '이전 주유 기록보다 주행거리가 작거나 같습니다. 저장할까요?')) {
        return;
      }
    }
    await Db.save('fuel', {
      'carId': widget.car['id'],
      // 비워 두면 나중에 기록 수정에서 넣습니다.
      'mileage': km == 0 ? null : km,
      'fuelAmount': liters,
      'fuelDate': ymd.format(date),
      'fullTank': full ? 1 : 0,
      'fuelType': isEv(widget.car) ? '전기' : fuel,
      'price': won?.round(),
      'total': sum?.round(),
      'station': station.text.trim(),
      'memo': memo.text.trim(),
    }, widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  Future<void> pickFuel() async {
    final t = await pickOne(context, '유종', fuels, selected: fuel);
    if (t != null && mounted) setState(() => fuel = t);
  }

  Future<void> pickStation() async {
    final t = await pickOne(
      context,
      isEv(widget.car) ? '최근 충전소' : '최근 주유소',
      stations,
      selected: station.text,
    );
    if (t != null) station.text = t;
  }

  @override
  Widget build(BuildContext context) {
    final ev = isEv(widget.car);
    return recordForm([
      if (widget.row == null)
        BlueCard(
          icon: Icons.photo_camera_outlined,
          label: ev ? '영수증 · 충전기 화면' : '주유 영수증',
          title: '사진으로 자동 입력',
          onTap: scan,
          trailing: Pill('촬영', scan, white: true),
        ),
      heroCard(
        greenTone,
        ev ? Icons.ev_station : Icons.local_gas_station,
        '누적 주행거리 (선택)',
        ListenableBuilder(
          listenable: mileage,
          builder: (_, __) => Row(
            children: [
              Flexible(
                child: IntrinsicWidth(
                  child: TextField(
                    controller: mileage,
                    focusNode: mileageFocus,
                    keyboardType: TextInputType.number,
                    inputFormatters: [CommaFormatter()],
                    style: heavy(23),
                    decoration: InputDecoration(
                      hintText: mileage.text.isEmpty ? '직접 입력' : null,
                      hintStyle: heavy(23, color: sub),
                      border: InputBorder.none,
                      isCollapsed: true,
                    ),
                  ),
                ),
              ),
              if (mileage.text.isNotEmpty) Text(' km', style: heavy(16)),
            ],
          ),
        ),
        onTap: mileageFocus.requestFocus,
        pick: false,
      ),
      rows([
        if (!ev) pickRow('유종', fuel, pickFuel),
        InputRow(
          ev ? '충전량' : '주유량',
          amount,
          unit: ev ? 'kWh' : 'L',
          kind: Kind.decimal,
          onChanged: (_) => calc(),
        ),
        InputRow(
          '단가',
          price,
          unit: '원',
          kind: Kind.whole,
          onChanged: (_) => calc(),
        ),
        InputRow('금액', total, unit: '원', kind: Kind.whole, strong: true),
      ]),
      rows([
        InputRow(
          ev ? '충전소' : '주유소',
          station,
          hint: '선택 입력',
          trailing: stations.isEmpty
              ? null
              : downButton(ev ? '최근 충전소' : '최근 주유소', pickStation),
        ),
        dateRow(context, '날짜', date, (d) => setState(() => date = d)),
        if (!ev)
          MergeSemantics(
            child: InkWell(
              onTap: () => setState(() => full = !full),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '가득 주유',
                      style: TextStyle(
                        fontSize: 15,
                        color: sub,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Transform.scale(
                    scale: 0.85,
                    alignment: Alignment.centerRight,
                    child: Switch(
                      value: full,
                      activeTrackColor: blue,
                      onChanged: (v) => setState(() => full = v),
                    ),
                  ),
                ],
              ),
            ),
          ),
        InputRow('메모', memo, hint: '선택 입력', kind: Kind.memo),
      ]),
    ], save);
  }
}

/// 주행거리 순서. 주행거리가 빈 기록은 날짜로 자리를 찾아 넣습니다.
List<Map<String, dynamic>> byDistance(List<Map<String, dynamic>> rows) {
  int byDate(Map<String, dynamic> a, Map<String, dynamic> b) {
    final d = '${a['fuelDate']}'.compareTo('${b['fuelDate']}');
    return d != 0 ? d : (a['id'] as int).compareTo(b['id'] as int);
  }

  final sorted = [
    for (final r in rows)
      if (r['mileage'] != null) r,
  ]..sort((a, b) => (a['mileage'] as num).compareTo(b['mileage'] as num));
  final blank = [
    for (final r in rows)
      if (r['mileage'] == null) r,
  ]..sort(byDate);
  for (final r in blank) {
    sorted.insert(sorted.lastIndexWhere((x) => byDate(x, r) < 0) + 1, r);
  }
  return sorted;
}

/// 전기차 평균 전비: 총 주행거리 / 첫 기록 이후 총 충전량
String evAverage(List<Map<String, dynamic>> rows) {
  final sorted = byDistance(rows);
  final first = sorted.indexWhere((r) => r['mileage'] != null);
  final last = sorted.lastIndexWhere((r) => r['mileage'] != null);
  if (first == last) return '주행거리를 적은 충전 기록이 두 번 이상이면 평균 전비를 보여 드립니다.';
  final km = (sorted[last]['mileage'] as num) - (sorted[first]['mileage'] as num);
  var kwh = 0.0;
  for (final r in sorted.sublist(first + 1, last + 1)) {
    kwh += (r['fuelAmount'] as num).toDouble();
  }
  return kwh > 0 ? '평균 전비 약 ${(km / kwh).toStringAsFixed(1)} km/kWh' : '-';
}

/// 가득 주유와 가득 주유 사이의 연비 (기록 id → km/L)
Map<int, double> efficiency(List<Map<String, dynamic>> rows) {
  final sorted = byDistance(rows);
  final result = <int, double>{};
  double? start;
  var liters = 0.0;
  for (final r in sorted) {
    liters += (r['fuelAmount'] as num).toDouble();
    // 주행거리가 비었으면 넣은 양만 다음 기록까지 이어서 셉니다.
    if (r['fullTank'] != 1 || r['mileage'] == null) continue;
    final km = (r['mileage'] as num).toDouble();
    if (start != null && km > start) result[r['id']] = (km - start) / liters;
    start = km;
    liters = 0;
  }
  return result;
}

// ---------------------------------------------------------------- 지난 내역
/// 기록의 금액. 금액이 비어 있으면 단가 × 양.
int fuelCost(Map<String, dynamic> r) =>
    (r['total'] as int?) ??
    (((r['price'] as int?) ?? 0) * (r['fuelAmount'] as num)).round();

class HistoryList extends StatefulWidget {
  const HistoryList({super.key, required this.car, required this.log});
  final Map<String, dynamic> car;
  final Log log;
  @override
  State<HistoryList> createState() => _HistoryListState();
}

class _HistoryListState extends State<HistoryList> {
  List<Map<String, dynamic>>? list;

  bool get work => widget.log == Log.work;
  bool get ev => isEv(widget.car);
  String get table => work ? 'maintenance' : 'fuel';
  DateTime day(Map<String, dynamic> r) =>
      DateTime.parse(r[work ? 'workDate' : 'fuelDate']);
  int cost(Map<String, dynamic> r) =>
      work ? (r['cost'] as int?) ?? 0 : fuelCost(r);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final rows = await Db.list(
      table,
      carId: widget.car['id'],
      order: work
          ? 'workDate DESC, id DESC'
          : 'fuelDate DESC, mileage DESC, id DESC',
    );
    if (mounted) setState(() => list = rows);
  }

  /// 기록 하나의 모든 내용
  List<MapEntry<String, String>> details(
    Map<String, dynamic> r,
    Map<int, double> eff,
  ) => [
    MapEntry('날짜', dot(day(r))),
    if (r['mileage'] != null)
      MapEntry('주행거리', '${comma.format(r['mileage'])} km'),
    if (work) ...[
      MapEntry('비용', '${comma.format(cost(r))}원'),
      MapEntry('정비소', '${r['shop'] ?? ''}'),
      MapEntry('오일', oilText(r)),
    ] else ...[
      if (!ev) MapEntry('유종', '${r['fuelType'] ?? ''}'),
      MapEntry(
        ev ? '충전량' : '주유량',
        '${r['fuelAmount']} ${ev ? 'kWh' : 'L'}${!ev && r['fullTank'] == 1 ? ' (가득)' : ''}',
      ),
      if (r['price'] != null) MapEntry('단가', '${comma.format(r['price'])}원'),
      if (cost(r) > 0) MapEntry('금액', '${comma.format(cost(r))}원'),
      if (eff[r['id']] != null)
        MapEntry('연비', '${eff[r['id']]!.toStringAsFixed(1)} km/L'),
    ],
    MapEntry('메모', '${r['memo'] ?? ''}'),
  ].where((e) => e.value.isNotEmpty).toList();

  void show(
    Map<String, dynamic> r,
    String title,
    Map<int, double> eff,
  ) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: heavy(20)),
            const SizedBox(height: 10),
            for (final e in details(r, eff))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 84,
                      child: Text(e.key, style: small.copyWith(fontSize: 15)),
                    ),
                    Expanded(
                      child: Text(
                        e.value,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 16,
                          color: deep,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () async {
                      Navigator.pop(c);
                      if (await confirm(context, '이 기록을 삭제할까요?')) {
                        await Db.delete(table, r['id']);
                        await load();
                      }
                    },
                    child: const Text('삭제'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () async {
                      Navigator.pop(c);
                      await push(context, editPage(widget.log, widget.car, r));
                      await load();
                    },
                    child: const Text('수정'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget item(Map<String, dynamic> r, Map<int, double> eff) {
    final d = day(r);
    final place = '${r[work ? 'shop' : 'station'] ?? ''}';
    final title = work
        ? '${r['type']}'
        : (place.isEmpty ? (ev ? '충전' : '주유') : place);
    final memo = '${r['memo'] ?? ''}'.split('\n').first;
    final left = work ? place : '${r['fuelAmount']} ${ev ? 'kWh' : 'L'}';
    final right = work
        ? (r['mileage'] == null ? '' : '${comma.format(r['mileage'])} km')
        : (eff[r['id']] == null
              ? (r['mileage'] == null ? '주행거리 없음' : '')
              : '${eff[r['id']]!.toStringAsFixed(1)} km/L');
    final won = cost(r);
    return InkWell(
      onTap: () => show(r, title, eff),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            ToneCircle(
              work ? blueTone : greenTone,
              text: '${d.month}.${d.day}',
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: heavy(16),
                  ),
                  if (left.isNotEmpty)
                    Text(
                      left,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small.copyWith(fontSize: 14),
                    ),
                  if (memo.isNotEmpty)
                    Text(
                      memo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  won == 0 && !work ? '-' : '${comma.format(won)}원',
                  style: heavy(16),
                ),
                if (right.isNotEmpty)
                  Text(right, style: small.copyWith(fontSize: 14)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = list;
    if (all == null) return const SizedBox();
    final name = logName(widget.log, widget.car);
    if (all.isEmpty) {
      return Center(
        child: Text(
          '아직 $name 기록이 없어요.\n새 기록에서 첫 기록을 남겨 보세요.',
          textAlign: TextAlign.center,
          style: small.copyWith(fontSize: 15, height: 1.6),
        ),
      );
    }
    final eff = work || ev ? <int, double>{} : efficiency(all);
    final years = <int, List<Map<String, dynamic>>>{};
    for (final r in all) {
      (years[day(r).year] ??= []).add(r);
    }
    // 가장 최근 기록이 있는 해를 맨 위에 요약합니다.
    final year = years.keys.first;
    final latest = years[year]!;
    final effs = [
      for (final r in latest)
        if (eff[r['id']] != null) eff[r['id']]!,
    ];
    final note = work
        ? '정비 ${latest.length}회'
        : ev
        ? (evAverage(all).startsWith('평균')
              ? evAverage(all)
              : '충전 ${latest.length}회')
        : effs.isEmpty
        ? '주유 ${latest.length}회'
        : '평균 연비 ${(effs.fold<double>(0, (a, b) => a + b) / effs.length).toStringAsFixed(1)} km/L';
    void stats() => push(context, StatsScreen(car: widget.car, year: year));
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: [
        BlueCard(
          icon: work
              ? Icons.build_outlined
              : (ev ? Icons.ev_station : Icons.local_gas_station),
          label: '$year년 $name비',
          title: '${comma.format(latest.fold<int>(0, (a, r) => a + cost(r)))}원',
          note: note,
          onTap: stats,
          trailing: Pill('통계', stats, white: true),
        ),
        const SizedBox(height: 10),
        for (final e in years.entries) ...[
          if (e.key != year)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
              child: Text('${e.key}년', style: heavy(17)),
            ),
          SoftCard(
            padding: const EdgeInsets.fromLTRB(12, 0, 14, 0),
            child: Column(
              children: [
                for (var i = 0; i < e.value.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 1, thickness: 1, color: hair),
                  item(e.value[i], eff),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- 통계
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key, required this.car, required this.year});
  final Map<String, dynamic> car;
  final int year;
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  List<Map<String, dynamic>> m = [], f = [];
  late int year = widget.year;
  int month = DateTime.now().month;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final a = await Db.list('maintenance', carId: widget.car['id']);
    final b = await Db.list('fuel', carId: widget.car['id']);
    if (mounted) {
      setState(() {
        m = a;
        f = b;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ev = isEv(widget.car);
    final eff = ev ? <int, double>{} : efficiency(f);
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
        if (eff[r['id']] != null && DateTime.parse(r['fuelDate']).year == year)
          eff[r['id']]!,
    ];
    const gasColor = accent, fixColor = Color(0xFFB86E00);
    final label = ev ? '충전' : '주유';

    return RecordPage(
      title: '통계',
      car: widget.car,
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: '이전 해',
                onPressed: () => setState(() => year--),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                '$year년',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              IconButton(
                tooltip: '다음 해',
                onPressed: () => setState(() => year++),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Panel(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Text(
                  '${comma.format(sum(gas) + sum(fix))}원',
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '연간 합계 · $label ${comma.format(sum(gas))} · 정비 ${comma.format(sum(fix))}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: muted),
                ),
                const SizedBox(height: 12),
                Text(
                  '$month월  $label ${comma.format(gas[month - 1])}원 · 정비 ${comma.format(fix[month - 1])}원',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 140,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < 12; i++)
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => month = i + 1),
                            child: Column(
                              children: [
                                Expanded(
                                  child: LayoutBuilder(
                                    builder: (_, c) => Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        Container(
                                          width: 14,
                                          height: c.maxHeight * fix[i] / top,
                                          color: fixColor,
                                        ),
                                        Container(
                                          width: 14,
                                          height: c.maxHeight * gas[i] / top,
                                          color: gasColor,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: month == i + 1 ? ink : muted,
                                    fontWeight: month == i + 1
                                        ? FontWeight.w800
                                        : FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.square, size: 12, color: gasColor),
                    Text(' $label   ', style: const TextStyle(fontSize: 12)),
                    const Icon(Icons.square, size: 12, color: fixColor),
                    const Text(' 정비', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Panel(
            padding: const EdgeInsets.all(14),
            child: Text(
              ev
                  ? evAverage(f)
                  : yearEff.isEmpty
                  ? '평균 연비: 주행거리를 적은 가득 주유 기록이 두 번 이상이면 계산합니다.'
                  : '$year년 평균 연비 ${(yearEff.fold<double>(0, (a, b) => a + b) / yearEff.length).toStringAsFixed(1)} km/L',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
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
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    final km = number(c);
    if (ok != true || km == null || km <= 0) return;
    await Db.save('cars', {
      'odo': km,
      'odoDate': ymd.format(DateTime.now()),
    }, car['id']);
    await load();
  }

  Future<void> edit(Part? part) async {
    final name = TextEditingController(text: part?.name ?? '');
    final km = TextEditingController(text: '${part?.km ?? ''}');
    final months = TextEditingController(text: '${part?.months ?? ''}');
    final lastKm = TextEditingController(
      text: part?.lastKm?.toStringAsFixed(0) ?? '',
    );
    DateTime? lastDate = part?.lastDate;
    final action = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(part == null ? '항목 추가' : '${part.name} 주기'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: field('항목 이름')),
                const SizedBox(height: 8),
                pair(
                  TextField(
                    controller: km,
                    keyboardType: TextInputType.number,
                    decoration: field('주기 km'),
                  ),
                  TextField(
                    controller: months,
                    keyboardType: TextInputType.number,
                    decoration: field('주기 개월'),
                  ),
                ),
                const SizedBox(height: 8),
                dateTile(
                  c,
                  '마지막 교체일',
                  lastDate,
                  (d) => set(() => lastDate = d),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: lastKm,
                  keyboardType: TextInputType.number,
                  decoration: field('교체 때 주행거리 (선택)'),
                ),
              ],
            ),
          ),
          actions: [
            if (part != null)
              TextButton(
                onPressed: () => Navigator.pop(c, 'delete'),
                child: const Text('삭제'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, 'save'),
              child: const Text('저장'),
            ),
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
      await Db.save('parts', {
        'carId': car['id'],
        'name': name.text.trim(),
        'km': int.tryParse(km.text.replaceAll(',', '')),
        'months': int.tryParse(months.text),
        'lastDate': lastDate == null ? null : ymd.format(lastDate!),
        'lastKm': number(lastKm),
      }, part?.row['id']);
    } else {
      return;
    }
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('소모품 관리')),
    body: ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(
          '${car['name']} · 주기는 예시이며 눌러서 바꿀 수 있어요',
          style: const TextStyle(color: muted, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Panel(
          onTap: editOdometer,
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  odo?.km == null
                      ? '누적 주행거리를 넣으면 거리도 계산해요'
                      : '누적 주행거리 ${comma.format(odo!.km)} km',
                ),
              ),
              const Text(
                '고치기 ›',
                style: TextStyle(color: accent, fontWeight: FontWeight.w700),
              ),
            ],
          ),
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          p.name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        p.remain,
                        style: TextStyle(
                          color: p.used >= 0.8 ? amber : ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: p.used,
                    minHeight: 6,
                    backgroundColor: line,
                    color: p.used >= 0.8 ? amber : accent,
                  ),
                  const SizedBox(height: 4),
                  if (p.lastOil.isNotEmpty)
                    Text(
                      '지난번 오일: ${p.lastOil}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  Text(
                    '주기 ${[if (p.km != null) '${comma.format(p.km)} km', if (p.months != null) '${p.months}개월'].join(' / ')}',
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => edit(null),
          child: const Text('+ 항목 추가'),
        ),
      ],
    ),
  );
}
