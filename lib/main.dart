import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

void main() {
  runApp(const CarManagementApp());
}

class CarManagementApp extends StatelessWidget {
  const CarManagementApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '스마트 차량 관리',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.blue),
      home: const MainNavigation(),
    );
  }
}

// ---------------------------------------------------------------------------
// 데이터베이스
// ---------------------------------------------------------------------------
class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  /// 데이터가 저장될 때마다 값이 올라가서, 전체내역 화면이 자동으로 새로고침됩니다.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Database? _db;

  Future<Database> get database async => _db ??= await _init();

  Future<Database> _init() async {
    final path = p.join(await getDatabasesPath(), 'car_app.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute(
          'CREATE TABLE maintenance('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'type TEXT, cost INTEGER, shop TEXT, recordDate TEXT, workDate TEXT)',
        );
        await db.execute(
          'CREATE TABLE fuel('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, '
          'mileage REAL, fuelAmount REAL, fuelDate TEXT)',
        );
      },
    );
  }

  Future<void> insertMaintenance(Map<String, dynamic> row) async {
    final db = await database;
    await db.insert('maintenance', row);
    changes.value++;
  }

  Future<List<Map<String, dynamic>>> getAllMaintenance() async {
    final db = await database;
    return db.query('maintenance', orderBy: 'workDate DESC, id DESC');
  }

  Future<void> insertFuel(Map<String, dynamic> row) async {
    final db = await database;
    await db.insert('fuel', row);
    changes.value++;
  }

  /// 주행거리 큰 순서(= 최신순)
  Future<List<Map<String, dynamic>>> getAllFuel() async {
    final db = await database;
    return db.query('fuel', orderBy: 'mileage DESC');
  }
}

// ---------------------------------------------------------------------------
// 메인 네비게이션 (탭 3개)
// ---------------------------------------------------------------------------
class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 0;

  // IndexedStack을 쓰면 탭을 옮겨도 입력 중인 내용이 유지됩니다.
  final List<Widget> _screens = const [
    MaintenanceInputScreen(),
    FuelInputScreen(),
    HistoryScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _screens),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedIndex,
        onTap: (i) => setState(() => _selectedIndex = i),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.build), label: '정비기록'),
          BottomNavigationBarItem(
              icon: Icon(Icons.local_gas_station), label: '주유기록'),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: '전체내역'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 정비 입력 화면
// ---------------------------------------------------------------------------
class MaintenanceInputScreen extends StatefulWidget {
  const MaintenanceInputScreen({super.key});

  @override
  State<MaintenanceInputScreen> createState() => _MaintenanceInputScreenState();
}

class _MaintenanceInputScreenState extends State<MaintenanceInputScreen> {
  static const List<String> _maintenanceTypes = [
    '엔진오일 교체',
    '변속기오일 교체',
    '브레이크오일 교체',
    '파워핸들오일 교체',
    '냉각수 교체',
    '타이어 교체',
    '라디에이터 수리',
    '발전기 수리',
    '기타 부품 수리',
  ];

  final _db = DatabaseHelper.instance;
  final _costController = TextEditingController();
  final _shopController = TextEditingController();
  final _dateFormat = DateFormat('yyyy-MM-dd');

  String? _selectedType;
  DateTime _recordDate = DateTime.now();
  DateTime _workDate = DateTime.now();

  @override
  void dispose() {
    _costController.dispose();
    _shopController.dispose();
    super.dispose();
  }

  Future<void> _selectDate({required bool isRecordDate}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isRecordDate ? _recordDate : _workDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2101),
    );
    if (picked == null) return;
    setState(() {
      if (isRecordDate) {
        _recordDate = picked;
      } else {
        _workDate = picked;
        // 작업일이 기록일보다 미래이면 기록일을 작업일로 맞춤
        if (_workDate.isAfter(_recordDate)) _recordDate = _workDate;
      }
    });
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save() async {
    final cost = int.tryParse(_costController.text.replaceAll(',', '').trim());
    if (_selectedType == null || cost == null) {
      _toast('정비 종류와 비용(숫자)을 입력해주세요.');
      return;
    }
    await _db.insertMaintenance({
      'type': _selectedType,
      'cost': cost,
      'shop': _shopController.text.trim(),
      'recordDate': _dateFormat.format(_recordDate),
      'workDate': _dateFormat.format(_workDate),
    });
    if (!mounted) return;
    setState(() {
      _selectedType = null;
      _costController.clear();
      _shopController.clear();
    });
    _toast('정비 내역이 저장되었습니다.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('정비 내역 기록')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              value: _selectedType,
              decoration: const InputDecoration(labelText: '정비 종류'),
              hint: const Text('항목을 선택하세요'),
              items: _maintenanceTypes
                  .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                  .toList(),
              onChanged: (v) => setState(() => _selectedType = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _costController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: '비용 (원)', hintText: '예: 50000'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _shopController,
              decoration: const InputDecoration(
                  labelText: '정비소 명칭', hintText: '예: OO 자동차 서비스 센터'),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () => _selectDate(isRecordDate: true),
                  icon: const Icon(Icons.edit_calendar),
                  label: Text('기록일  ${_dateFormat.format(_recordDate)}'),
                ),
                TextButton.icon(
                  onPressed: () => _selectDate(isRecordDate: false),
                  icon: const Icon(Icons.event),
                  label: Text('작업일  ${_dateFormat.format(_workDate)}'),
                ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _save,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
              child: const Text('내역 저장하기', style: TextStyle(fontSize: 18)),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 주유 입력 화면 (연비 계산 + 주행거리 OCR)
// ---------------------------------------------------------------------------
class FuelInputScreen extends StatefulWidget {
  const FuelInputScreen({super.key});

  @override
  State<FuelInputScreen> createState() => _FuelInputScreenState();
}

class _FuelInputScreenState extends State<FuelInputScreen> {
  final _db = DatabaseHelper.instance;
  final _picker = ImagePicker();
  final _mileageController = TextEditingController();
  final _amountController = TextEditingController();

  String _efficiencyText = '연비가 계산되지 않았습니다.';
  bool _scanning = false;

  @override
  void dispose() {
    _mileageController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // ----- OCR -----------------------------------------------------------

  Future<void> _chooseSourceAndScan() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('카메라로 찍기'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('갤러리에서 선택'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    await _scanMileage(source);
  }

  /// 인식된 텍스트 줄들 중에서 숫자만 남기고, 3~7자리 가운데 가장 긴 값을 주행거리로 봅니다.
  String _extractMileage(RecognizedText recognized) {
    var best = '';
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final digits = line.text.replaceAll(RegExp(r'[^0-9]'), '');
        if (digits.length >= 3 && digits.length <= 7 && digits.length > best.length) {
          best = digits;
        }
      }
    }
    return best;
  }

  Future<void> _scanMileage(ImageSource source) async {
    final XFile? photo = await _picker.pickImage(source: source, imageQuality: 90);
    if (photo == null) return;

    setState(() => _scanning = true);
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result =
          await recognizer.processImage(InputImage.fromFilePath(photo.path));
      final number = _extractMileage(result);
      if (!mounted) return;
      if (number.isNotEmpty) {
        setState(() => _mileageController.text = number);
        _toast('숫자를 인식했습니다. 맞는지 확인해주세요: $number');
      } else {
        _toast('숫자를 찾을 수 없습니다. 다시 찍어주세요.');
      }
    } catch (e) {
      if (mounted) _toast('인식 중 오류가 발생했습니다.');
    } finally {
      await recognizer.close();
      if (mounted) setState(() => _scanning = false);
    }
  }

  // ----- 저장 + 연비 ----------------------------------------------------

  Future<void> _saveFuel() async {
    final mileage = double.tryParse(_mileageController.text.trim()) ?? 0;
    final amount = double.tryParse(_amountController.text.trim()) ?? 0;

    if (mileage <= 0 || amount <= 0) {
      _toast('올바른 숫자를 입력해주세요.');
      return;
    }

    final history = await _db.getAllFuel();
    String efficiencyText = '첫 기록입니다. 다음 주유부터 연비가 계산됩니다.';

    if (history.isNotEmpty) {
      final lastMileage = (history.first['mileage'] as num).toDouble();
      if (mileage <= lastMileage) {
        _toast('이전 기록(${lastMileage.toStringAsFixed(0)} km)보다 큰 값을 입력해주세요.');
        return;
      }
      // 만땅 주유 기준: (이번 주행거리 - 지난 주행거리) / 이번 주유량
      final efficiency = (mileage - lastMileage) / amount;
      efficiencyText = '이번 주행 연비: ${efficiency.toStringAsFixed(2)} km/L';
    }

    await _db.insertFuel({
      'mileage': mileage,
      'fuelAmount': amount,
      'fuelDate': DateFormat('yyyy-MM-dd').format(DateTime.now()),
    });

    if (!mounted) return;
    setState(() => _efficiencyText = efficiencyText);
    _mileageController.clear();
    _amountController.clear();
    _toast('주유 기록 완료!');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('주유 및 연비 기록')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _mileageController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '현재 누적 주행거리 (km)',
                suffixIcon: _scanning
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        icon: const Icon(Icons.camera_alt),
                        tooltip: '계기판 사진으로 입력',
                        onPressed: _chooseSourceAndScan,
                      ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '주유량 (L)'),
            ),
            const SizedBox(height: 20),
            Text(
              _efficiencyText,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '※ 연비는 매번 가득(만땅) 주유했을 때 가장 정확합니다.',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saveFuel,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
              child: const Text('주유 완료 및 연비 계산'),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 전체내역 화면 (정비 / 주유 탭)
// ---------------------------------------------------------------------------
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _db = DatabaseHelper.instance;
  final _won = NumberFormat('#,###');
  List<Map<String, dynamic>> _maintenance = [];
  List<Map<String, dynamic>> _fuel = [];

  @override
  void initState() {
    super.initState();
    _load();
    DatabaseHelper.changes.addListener(_load);
  }

  @override
  void dispose() {
    DatabaseHelper.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final m = await _db.getAllMaintenance();
    final f = await _db.getAllFuel();
    if (!mounted) return;
    setState(() {
      _maintenance = m;
      _fuel = f;
    });
  }

  Widget _maintenanceList() {
    if (_maintenance.isEmpty) {
      return const Center(child: Text('기록된 정비 내역이 없습니다.'));
    }
    return ListView.builder(
      itemCount: _maintenance.length,
      itemBuilder: (context, i) {
        final item = _maintenance[i];
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: ListTile(
            title: Text('${item['type']}',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            subtitle: Text('${item['shop']} | 작업일: ${item['workDate']}'),
            trailing: Text('${_won.format(item['cost'] as num)}원',
                style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
          ),
        );
      },
    );
  }

  Widget _fuelList() {
    if (_fuel.isEmpty) {
      return const Center(child: Text('기록된 주유 내역이 없습니다.'));
    }
    return ListView.builder(
      itemCount: _fuel.length,
      itemBuilder: (context, i) {
        final item = _fuel[i];
        final mileage = (item['mileage'] as num).toDouble();
        final amount = (item['fuelAmount'] as num).toDouble();

        // 바로 이전(더 작은 주행거리) 기록이 있으면 구간 연비를 계산
        String efficiency = '-';
        if (i + 1 < _fuel.length) {
          final prev = (_fuel[i + 1]['mileage'] as num).toDouble();
          efficiency = '${((mileage - prev) / amount).toStringAsFixed(2)} km/L';
        }

        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: ListTile(
            title: Text('${mileage.toStringAsFixed(0)} km',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            subtitle: Text('${item['fuelDate']} | ${amount.toStringAsFixed(1)} L'),
            trailing: Text(efficiency,
                style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.bold)),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('전체 내역'),
          bottom: const TabBar(
            tabs: [Tab(text: '정비'), Tab(text: '주유')],
          ),
        ),
        body: TabBarView(children: [_maintenanceList(), _fuelList()]),
      ),
    );
  }
}
