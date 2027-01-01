import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'ai.dart';
import 'common.dart';
import 'data.dart';
import 'home.dart';
import 'main.dart';
import 'photo.dart';
import 'share.dart';
import 'style.dart' show CommaFormatter, grouped;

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

  Future<void> open(Map<String, dynamic>? car) async {
    await push(context, CarLookScreen(car: car, number: cars.length + 1));
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('내 차 관리')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          for (final car in cars)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                onTap: () => open(car),
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  SizedBox(
                      width: 80,
                      height: 40,
                      child: carArt(car['type'] ?? 0, car['color'] ?? 0)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${car['name']}',
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w800)),
                          Text('${car['fuelType']}',
                              style: const TextStyle(color: muted)),
                        ]),
                  ),
                  const Text('수정 ›', style: TextStyle(color: accent)),
                ]),
              ),
            ),
          OutlinedButton(
              onPressed: () => open(null), child: const Text('+ 차 추가')),
        ]),
      );
}

/// 차 별명, 모양, 색상, 브랜드, 모델, 연료, 사진
class CarLookScreen extends StatefulWidget {
  const CarLookScreen({super.key, this.car, this.number = 1});
  final Map<String, dynamic>? car;
  final int number;
  @override
  State<CarLookScreen> createState() => _CarLookScreenState();
}

class _CarLookScreenState extends State<CarLookScreen> {
  static const custom = '직접 입력';
  static const brands = [
    '현대', '기아', '제네시스', 'KG모빌리티', '르노코리아', //
    '쉐보레', 'BMW', '벤츠', '아우디', '테슬라', custom
  ];
  late final name = TextEditingController(
      text: widget.car?['name'] ?? '내 차 ${widget.number}');
  late final model =
      TextEditingController(text: widget.car?['model'] ?? '');
  late final otherBrand = TextEditingController();
  late int type = widget.car?['type'] ?? 0;
  late int color = widget.car?['color'] ?? 0;
  late String energy = widget.car?['fuelType'] ?? '휘발유';
  late String? photo = widget.car?['photo'];
  String? brand;
  String? picked;

  @override
  void initState() {
    super.initState();
    final b = '${widget.car?['brand'] ?? ''}';
    if (b.isEmpty) return;
    if (brands.contains(b)) {
      brand = b;
    } else {
      brand = custom;
      otherBrand.text = b;
    }
  }

  Future<void> pickPhoto() async {
    // 크기·품질 옵션을 주지 않아야 배경이 투명한 PNG가 그대로 유지됩니다.
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: kIsWeb ? 600 : null);
    if (x == null) return;
    var value = x.path;
    if (kIsWeb) {
      value = 'data:image/png;base64,${base64Encode(await x.readAsBytes())}';
    }
    if (mounted) setState(() => picked = value);
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      toast(context, '차 별명을 입력해 주세요.');
      return;
    }
    var path = photo;
    if (picked != null && kIsWeb) {
      path = picked;
    } else if (picked != null) {
      path = p.join(await getDatabasesPath(),
          'car_${DateTime.now().millisecondsSinceEpoch}.img');
      await File(picked!).copy(path);
    }
    await Db.save(
        'cars',
        {
          'name': name.text.trim(),
          'type': type,
          'color': color,
          'brand': brand == custom ? otherBrand.text.trim() : brand,
          'model': model.text.trim(),
          'fuelType': energy,
          'photo': path,
          if (widget.car == null) 'km': 8000,
          if (widget.car == null) 'months': 12,
        },
        widget.car?['id']);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final shown = picked ?? photo;
    final image = carPhoto(shown);
    return formPage(
        widget.car == null ? '차 추가' : '내 차 모양 · 색상',
        [
          SizedBox(
              height: 110,
              child: image != null
                  ? Image(image: image, fit: BoxFit.contain)
                  : carArt(type, color)),
          TextField(controller: name, decoration: field('별명')),
          Wrap(spacing: 6, children: [
            for (var i = 0; i < carTypes.length; i++)
              ChoiceChip(
                  label: Text(carTypes[i]),
                  selected: i == type,
                  onSelected: (_) => setState(() => type = i)),
          ]),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < carColors.length; i++)
              Tooltip(
                message: carColors.keys.elementAt(i),
                child: InkWell(
                  onTap: () => setState(() => color = i),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                        color: carColors.values.elementAt(i),
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: i == color ? accent : line,
                            width: i == color ? 4 : 1)),
                  ),
                ),
              ),
          ]),
          pair(
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: brand,
                decoration: field('브랜드 (선택)'),
                items: [
                  for (final b in brands)
                    DropdownMenuItem(value: b, child: Text(b))
                ],
                onChanged: (v) => setState(() => brand = v),
              ),
              TextField(controller: model, decoration: field('모델명 (선택)'))),
          if (brand == custom)
            TextField(controller: otherBrand, decoration: field('브랜드 이름')),
          DropdownButtonFormField<String>(
            value: energy,
            decoration: field('연료 종류'),
            items: [
              for (final t in energies)
                DropdownMenuItem(value: t, child: Text(t))
            ],
            onChanged: (v) => energy = v!,
          ),
          pair(
              OutlinedButton(
                  onPressed: pickPhoto, child: const Text('내 사진 사용')),
              OutlinedButton(
                  onPressed: shown == null
                      ? null
                      : () => setState(() {
                            picked = null;
                            photo = null;
                          }),
                  child: const Text('그림 사용'))),
        ],
        save);
  }
}

// ---------------------------------------------------------------- 내 정비소
class ShopsScreen extends StatefulWidget {
  const ShopsScreen({super.key});
  @override
  State<ShopsScreen> createState() => _ShopsScreenState();
}

class _ShopsScreenState extends State<ShopsScreen> {
  List<Map<String, dynamic>> shops = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final list = await Db.list('shops', order: 'main DESC, id');
    if (mounted) setState(() => shops = list);
  }

  Future<void> open(Map<String, dynamic>? row, {bool find = false}) async {
    await push(context, ShopForm(row: row, find: find));
    await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('내 정비소')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          for (final s in shops)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Panel(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('${s['name']}${s['main'] == 1 ? '  ★ 첫 화면' : ''}',
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w800)),
                      Text('${s['phone']}'),
                      if ('${s['address'] ?? ''}'.isNotEmpty)
                        TextButton(
                            onPressed: () => openMap(context, s),
                            child: Text('${s['address']}  ·  찾아가기 ›')),
                      if ('${s['memo'] ?? ''}'.isNotEmpty)
                        Text('비고: ${s['memo']}',
                            style: const TextStyle(color: muted)),
                      const SizedBox(height: 8),
                      pair(
                          FilledButton(
                              onPressed: () => '${s['phone']}'.isEmpty
                                  ? open(s, find: true)
                                  : dial(context, '${s['phone']}'),
                              child: Text('${s['phone']}'.isEmpty
                                  ? '번호 넣기'
                                  : '전화')),
                          OutlinedButton(
                              onPressed: () => open(s),
                              child: const Text('수정'))),
                    ]),
              ),
            ),
          OutlinedButton(
              onPressed: () => open(null), child: const Text('+ 정비소 추가')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: () => openNearbyShops(context),
              icon: const Icon(Icons.search),
              label: const Text('주변 정비소 찾기 (지도)')),
        ]),
      );
}

class ShopForm extends StatefulWidget {
  const ShopForm({super.key, this.row, this.shared, this.find = false});

  /// 열자마자 지도에서 이 정비소를 검색합니다. ('번호 넣기')
  final bool find;
  final Map<String, dynamic>? row;
  final String? shared;
  @override
  State<ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends State<ShopForm> with WidgetsBindingObserver {
  late final name = TextEditingController(text: widget.row?['name'] ?? '');
  late final phone = TextEditingController(text: widget.row?['phone'] ?? '');
  late final memo = TextEditingController(text: widget.row?['memo'] ?? '');
  late final address =
      TextEditingController(text: widget.row?['address'] ?? '');
  late bool main = widget.row?['main'] == 1;
  late String url = '${widget.row?['url'] ?? ''}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.shared != null) fill(widget.shared!);
    if (widget.find && !kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) => findPhone());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 지도에서 번호를 복사하고 돌아오면 전화번호 칸에 바로 넣습니다.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !kIsWeb) fillCopiedPhone();
  }

  Future<void> fillCopiedPhone() async {
    if (phone.text.trim().isNotEmpty) return;
    // 화면이 다시 앞에 온 직후에는 복사한 내용을 못 읽을 수 있습니다.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (!mounted || !RegExp(r'^0[0-9\-. )]{7,14}$|^1[568][0-9]{2}-?[0-9]{4}$').hasMatch(text)) {
      return;
    }
    setState(() => phone.text = text);
    toast(context, '복사한 전화번호를 넣었어요.');
  }

  Future<void> findPhone() async {
    final query = '${name.text} ${address.text}'.trim();
    await openMap(context,
        {'url': url, 'name': query.isEmpty ? '자동차 정비소' : query});
  }

  void fill(String raw) {
    final text = raw.trim();
    // 전화번호만 복사한 경우에는 번호 칸에만 넣습니다.
    if (RegExp(r'^[0-9+\-. ()]{8,20}$').hasMatch(text)) {
      phone.text = text;
      return;
    }
    final place = parseSharedPlace(text);
    if (place['url']!.isNotEmpty) url = place['url']!;
    if (place['name']!.isNotEmpty) name.text = place['name']!;
    if (place['address']!.isNotEmpty) address.text = place['address']!;
    if (place['phone']!.isNotEmpty) phone.text = place['phone']!;
  }

  Future<void> paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      toast(context, '복사한 내용이 없어요.');
      return;
    }
    setState(() => fill(text));
  }

  Future<void> save() async {
    if (name.text.trim().isEmpty) {
      toast(context, '정비소 이름을 입력해 주세요.');
      return;
    }
    await Db.save(
        'shops',
        {
          'name': name.text.trim(),
          'phone': phone.text.trim(),
          'memo': memo.text.trim(),
          'address': address.text.trim(),
          'main': main ? 1 : 0,
          'url': url,
        },
        widget.row?['id']);
    if (mounted) Navigator.pop(context);
  }

  Future<void> remove() async {
    if (!await confirm(context, '이 정비소를 삭제할까요?')) return;
    await Db.delete('shops', widget.row!['id']);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => formPage(
      widget.row == null ? '정비소 등록' : '정비소 수정',
      [
        OutlinedButton.icon(
            onPressed: paste,
            icon: const Icon(Icons.content_paste),
            label: const Text('지도에서 복사한 것 붙여넣기')),
        TextField(controller: name, decoration: field('정비소 이름')),
        TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: field('전화번호 (나중에 넣어도 돼요)')),
        OutlinedButton.icon(
            onPressed: findPhone,
            icon: const Icon(Icons.search),
            label: const Text('지도에서 전화번호 찾기')),
        TextField(controller: address, decoration: field('주소 (선택, 찾아가기에 씀)')),
        TextField(
            controller: memo, maxLines: 2, decoration: field('비고 (선택)')),
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('첫 화면에 보이기'),
            subtitle: const Text('여러 곳을 켤 수 있어요.'),
            value: main,
            onChanged: (v) => setState(() => main = v)),
        if (widget.row != null)
          TextButton(onPressed: remove, child: const Text('삭제')),
      ],
      save);
}

// ---------------------------------------------------------------- 보험
class InsuranceScreen extends StatefulWidget {
  const InsuranceScreen({super.key, required this.car});
  final Map<String, dynamic> car;
  @override
  State<InsuranceScreen> createState() => _InsuranceScreenState();
}

class _InsuranceScreenState extends State<InsuranceScreen> {
  List<Map<String, dynamic>> rows = [];

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final list = await Db.list('insurance', order: 'endDate DESC');
    if (mounted) {
      setState(() => rows = [
            for (final r in list)
              if (r['kind'] == 'driver' || r['carId'] == widget.car['id']) r
          ]);
    }
  }

  Future<void> open(String kind, Map<String, dynamic>? row) async {
    await push(
        context, InsuranceForm(car: widget.car, kind: kind, row: row));
    await load();
  }

  /// 해마다 쌓인 자동차보험 가운데 어느 것이 지금 것인지 표시합니다.
  String status(Map<String, dynamic> r) {
    final now = DateTime.now();
    final current = currentInsurance([
      for (final x in rows)
        if (x['kind'] == 'car') x
    ], now);
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime.tryParse('${r['endDate']}');
    if (end == null) return '';
    if (end.isBefore(today)) return '지난 보험';
    final start = DateTime.tryParse('${r['startDate']}');
    if (start != null && start.isAfter(today)) return '다음 보험';
    if (r['id'] == current?['id']) return '지금 유효';
    return isRenewed(r, rows) ? '지난 보험' : '다음 보험';
  }

  Widget card(Map<String, dynamic> r) {
    final driver = r['kind'] == 'driver';
    final state = driver ? '' : status(r);
    final phone = insurerPhone(r);
    final memo = '${r['memo'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        onTap: () => open(r['kind'], r),
        padding: const EdgeInsets.all(14),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(
                  driver
                      ? '${r['driver']} · ${r['company']}'
                      : '${r['company']}',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            if (state.isNotEmpty)
              Text(state,
                  style: TextStyle(
                      color: state == '지금 유효' ? accent : muted,
                      fontWeight: FontWeight.w800)),
          ]),
          Text('${r['startDate'] ?? ''} ~ ${r['endDate'] ?? ''}'),
          for (final e in {
            '보험료': r['premium'] == null ? '' : '${grouped(r['premium'])}원',
            '대물배상': '${r['property'] ?? ''}',
            '자기부담금': '${r['deductible'] ?? ''}',
          }.entries)
            if (e.value.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                          width: 84,
                          child: Text(e.key,
                              style: const TextStyle(color: muted))),
                      Expanded(
                          child: Text(e.value,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                    ]),
              ),
          if (memo.isNotEmpty)
            Text(driver ? '주요 보장: $memo' : memo,
                style: const TextStyle(color: muted)),
          if (phone.isNotEmpty)
            TextButton(
                onPressed: () => dial(context, phone),
                child: Text('보험사 전화 $phone')),
          const Text('눌러서 수정 ›',
              textAlign: TextAlign.end,
              style: TextStyle(color: accent, fontSize: 12)),
        ]),
      ),
    );
  }

  Widget head(String t) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800)));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('보험 정보')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          head('자동차보험 (${widget.car['name']}) · 만료 30일 · 7일 전 알림'),
          for (final r in rows)
            if (r['kind'] == 'car') card(r),
          OutlinedButton(
              onPressed: () => open('car', null),
              child: const Text('+ 자동차보험 추가')),
          head('운전자보험'),
          for (final r in rows)
            if (r['kind'] == 'driver') card(r),
          OutlinedButton(
              onPressed: () => open('driver', null),
              child: const Text('+ 운전자보험 추가')),
        ]),
      );
}

class InsuranceForm extends StatefulWidget {
  const InsuranceForm(
      {super.key, required this.car, required this.kind, this.row});
  final Map<String, dynamic> car;
  final String kind;
  final Map<String, dynamic>? row;
  @override
  State<InsuranceForm> createState() => _InsuranceFormState();
}

class _InsuranceFormState extends State<InsuranceForm> {
  bool get isDriver => widget.kind == 'driver';
  late final driver =
      TextEditingController(text: widget.row?['driver'] ?? '');
  late final company =
      TextEditingController(text: widget.row?['company'] ?? '');
  late final phone = TextEditingController(
      text: widget.row == null ? '' : insurerPhone(widget.row!));

  late final premium =
      TextEditingController(text: grouped(widget.row?['premium']));
  late final property =
      TextEditingController(text: widget.row?['property'] ?? '');
  late final deductible =
      TextEditingController(text: widget.row?['deductible'] ?? '');

  /// 예전에 따로 적어 둔 긴급출동 번호. 지우지 않고 보여 줍니다.
  late final oldRoad = '${widget.row?['roadPhone'] ?? ''}'.trim();
  late final memo = TextEditingController(text: widget.row?['memo'] ?? '');
  late DateTime? start = DateTime.tryParse('${widget.row?['startDate']}');
  late DateTime? end = DateTime.tryParse('${widget.row?['endDate']}');

  Future<void> scan() async {
    final r = await askPhoto(
        context,
        '${isDriver ? '운전자보험' : '자동차보험'} 증권을 읽으세요. '
        '{"company":"","start":"YYYY-MM-DD","end":"YYYY-MM-DD",'
        '"phone":""${isDriver ? '' : ',"premium":0,"property":"","deductible":""'}} 형식. '
        'company는 보험을 판 손해보험사 이름입니다. 글자가 없으면 로고, 직인, 홈페이지 주소, '
        '고객센터 번호로 판단하세요. 예: 하나손해보험, 악사다이렉트, 삼성화재, DB손해보험, 현대해상, KB손해보험. '
        'start와 end는 보험기간(책임기간)의 시작일과 끝나는 날. phone은 보험사 대표(고객센터·사고접수) 전화.'
        '${isDriver ? '' : ' premium은 총 보험료(원), property는 대물배상 가입금액(예: 10억 원), '
            'deductible은 자기차량손해 자기부담금 조건(예: 20%, 최소 20만~최대 50만 원).'}',
        need: ['company', 'start', 'end']);
    if (r == null || !mounted) return;
    setState(() {
      if ('${r['company'] ?? ''}'.isNotEmpty) company.text = '${r['company']}';
      if ('${r['phone'] ?? ''}'.isNotEmpty) phone.text = '${r['phone']}';
      final won = grouped('${r['premium'] ?? ''}'.replaceAll('원', ''));
      if (won.isNotEmpty && won != '0') {
        premium.text = won;
      }
      if ('${r['property'] ?? ''}'.isNotEmpty) {
        property.text = wonText('${r['property']}');
      }
      if ('${r['deductible'] ?? ''}'.isNotEmpty) {
        deductible.text = '${r['deductible']}';
      }
      start = realDate(r['start']) ?? start;
      end = realDate(r['end']) ?? end;
    });
    final missing = [
      if ('${r['company'] ?? ''}'.isEmpty) '보험사',
      if (realDate(r['start']) == null) '시작일',
      if (realDate(r['end']) == null) '만료일',
      if ('${r['phone'] ?? ''}'.isEmpty) '전화번호',
    ];
    toast(
        context,
        missing.isEmpty
            ? '특히 전화번호가 맞는지 확인해 주세요.'
            : '사진에서 못 찾은 칸: ${missing.join(', ')}. 직접 넣어 주세요.');
  }

  Future<void> save() async {
    if (company.text.trim().isEmpty) {
      toast(context, '보험사를 입력해 주세요.');
      return;
    }
    await Db.save(
        'insurance',
        {
          'kind': widget.kind,
          'carId': isDriver ? null : widget.car['id'],
          'driver': driver.text.trim(),
          'company': company.text.trim(),
          'startDate': start == null ? null : ymd.format(start!),
          'endDate': end == null ? null : ymd.format(end!),
          'claimPhone': phone.text.trim(),
          // 번호를 비우면 예전 번호가 다시 나오지 않게 함께 비웁니다.
          'roadPhone': phone.text.trim().isEmpty ? '' : oldRoad,
          'premium': number(premium)?.round(),
          // '10'만 적으면 10억 원으로 봅니다.
          'property': RegExp(r'^\d{1,2}$').hasMatch(property.text.trim())
              ? '${property.text.trim()}억 원'
              : property.text.trim(),
          'deductible': deductible.text.trim(),
          'memo': memo.text.trim(),
        },
        widget.row?['id']);
    await scheduleAlerts();
    if (mounted) Navigator.pop(context);
  }

  Future<void> remove() async {
    if (!await confirm(context, '이 보험 정보를 삭제할까요?')) return;
    await Db.delete('insurance', widget.row!['id']);
    await scheduleAlerts();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => formPage(
      isDriver ? '운전자보험 입력' : '자동차보험 입력',
      [
        FilledButton.tonalIcon(
            onPressed: scan,
            icon: const Icon(Icons.camera_alt),
            label: const Text('보험증권 촬영으로 입력')),
        if (isDriver)
          TextField(controller: driver, decoration: field('운전자')),
        TextField(controller: company, decoration: field('보험사')),
        pair(
            dateTile(context, '시작일', start, (d) => setState(() => start = d)),
            dateTile(context, '만료일', end, (d) => setState(() => end = d))),
        TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: field('보험사 전화번호')),
        if (oldRoad.isNotEmpty)
          ListenableBuilder(
              listenable: phone,
              builder: (_, __) => phone.text.trim() == oldRoad
                  ? const SizedBox()
                  : TextButton(
                      onPressed: () => phone.text = oldRoad,
                      child: Text('전에 적은 긴급출동 번호 $oldRoad 쓰기'))),
        if (!isDriver) ...[
          TextField(
              controller: premium,
              keyboardType: TextInputType.number,
              inputFormatters: [CommaFormatter()],
              decoration: field('보험료 (원, 선택)')),
          TextField(
              controller: property,
              decoration: field('대물배상 (선택, 예: 10억 원)')),
          TextField(
              controller: deductible,
              decoration: field('자기부담금 (선택, 예: 20%, 20만~50만 원)')),
        ],
        TextField(
            controller: memo,
            maxLines: 2,
            decoration: field(isDriver ? '주요 보장 메모' : '메모 (선택)')),
        if (widget.row != null)
          TextButton(onPressed: remove, child: const Text('삭제')),
      ],
      save);
}

// ---------------------------------------------------------------- 설정
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const usage = '1. 설정 > 차량 추가·관리: 별명, 차 모양·색, 브랜드·모델, 연료 종류를 정합니다.\n\n'
      '2. 첫 화면 위쪽에서 차를 고릅니다.\n\n'
      '3. 정비 기록: 영수증을 찍거나 직접 입력합니다. 위쪽의 지난 내역에서 예전 기록과 통계를 봅니다.\n\n'
      '4. 주유 기록: 영수증을 찍거나 직접 입력합니다. 주행거리는 비워 두고 나중에 수정에서 넣어도 됩니다. 지난 내역도 같은 화면에서 봅니다.\n\n'
      '5. 소모품 관리: 항목을 눌러 주기와 마지막 교체일을 바꿉니다.\n\n'
      '6. 보험·정비소: 한 번 등록하면 첫 화면에서 바로 전화합니다.\n\n'
      '7. 백업: 폰을 바꾸거나 앱을 지우기 전에 파일로 저장해 두세요.\n\n'
      '8. AI: 설정의 AI 연결에서 제미나이나 그로크 키를 하나만 등록해도 촬영 인식을 쓸 수 있습니다.';
  static const faq = '계기판 숫자가 틀려요\n→ 빛 반사를 피해 가까이 찍고, 저장 전에 고쳐 주세요.\n\n'
      '알림이 안 와요\n→ 휴대폰 설정에서 이 앱의 알림을 허용하고, 배터리 절전 대상에서 빼 주세요.\n\n'
      '연비가 "-"로 나와요\n→ 주행거리를 적은 가득 주유 기록이 두 번 이상 있어야 합니다.\n\n'
      'AI 인식이 안 돼요\n→ 인터넷과 키를 확인하고 글자가 잘 보이게 다시 찍어 주세요.';

  Future<void> backup(BuildContext context) async {
    final data = {for (final t in backupTables) t: await Db.list(t)};
    final saved = await FilePicker.platform.saveFile(
        fileName: 'car_backup_${ymd.format(DateTime.now())}.json',
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(data))));
    if ((kIsWeb || saved != null) && context.mounted) toast(context, '백업했습니다.');
  }

  Future<void> restore(BuildContext context) async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final bytes = picked?.files.single.bytes;
    if (bytes == null || !context.mounted) return;
    if (!await confirm(context, '지금 기록을 지우고 백업 파일로 바꿀까요?')) return;
    try {
      final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (data['cars'] is! List || (data['cars'] as List).isEmpty) {
        throw const FormatException();
      }
      await (await Db.db).transaction((tx) async {
        for (final t in backupTables) {
          // 예전 백업에 없는 항목은 지금 것을 그대로 둡니다.
          if (data[t] == null && t != 'parts') continue;
          await tx.delete(t);
          for (final r in (data[t] as List? ?? [])) {
            final row = Map<String, Object?>.from(r as Map);
            if (t == 'cars') row['photo'] = null; // 사진은 다시 등록
            await tx.insert(t, row);
          }
        }
      });
      await scheduleAlerts();
      if (context.mounted) toast(context, '불러왔습니다. 차 사진은 다시 등록해 주세요.');
    } catch (_) {
      if (context.mounted) toast(context, '백업 파일을 읽지 못했습니다.');
    }
  }

  void text(BuildContext context, String title, String body) => push(
      context,
      Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Text(body, style: const TextStyle(fontSize: 16))),
      ));

  Widget item(IconData i, String t, VoidCallback f) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Panel(
          onTap: f,
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(i, color: accent),
            const SizedBox(width: 12),
            Text(t, style: const TextStyle(fontSize: 16)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('설정')),
        body: ListView(padding: const EdgeInsets.all(14), children: [
          item(Icons.menu_book, '사용방법', () => text(context, '사용방법', usage)),
          item(Icons.directions_car, '차량 추가·관리',
              () => push(context, const CarsScreen())),
          item(Icons.help_outline, '자주 묻는 문제',
              () => text(context, '자주 묻는 문제', faq)),
          item(Icons.auto_awesome, 'AI 연결',
              () => push(context, const KeyScreen())),
          item(Icons.upload_file, '백업 파일로 내보내기', () => backup(context)),
          item(Icons.download, '백업 불러오기', () => restore(context)),
          item(
              Icons.info_outline,
              '앱 정보',
              () => text(
                  context, '앱 정보', '내차수첩\n버전 $appVersion\n제작 SHAMA')),
        ]),
      );
}
