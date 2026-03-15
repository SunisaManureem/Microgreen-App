import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

// [จุดที่ 1] เพิ่ม import ไฟล์หน้ากล้อง
import 'camera_screen.dart';

void main() => runApp(const MicrogreenApp());

class MicrogreenApp extends StatelessWidget {
  const MicrogreenApp({super.key});

  @override
  Widget build(BuildContext context) {
    final seed = Colors.green.shade700;
  return MaterialApp(
  title: 'Microgreen Control',
  theme: ThemeData(
    fontFamily: 'Kanit',

    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF2E7D32), // 🌿 เขียวเข้ม IoT
    ),

    useMaterial3: true,

    scaffoldBackgroundColor: const Color(0xFFF4F8F3),

    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF2E7D32),
      foregroundColor: Colors.white,
    ),

    cardTheme: const CardThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      ),
      elevation: 2,
      color: Colors.white,
      margin: EdgeInsets.symmetric(vertical: 8),
    ),

    textTheme: const TextTheme(
      headlineLarge: TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
      headlineMedium: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      bodyLarge: TextStyle(fontSize: 15),
      bodyMedium: TextStyle(fontSize: 14),
      bodySmall: TextStyle(fontSize: 12),
    ),
  ),
  home: const DashboardScreen(),
  debugShowCheckedModeBanner: false,
);

  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin;
  // ------------ Firebase -------------
  static const String _baseUrl =
      'https://microgreen-iot-c9bed-default-rtdb.asia-southeast1.firebasedatabase.app';

  // ------------ เลือกชั้นปลูก -------------
  int _selectedLayer = 1;

  // ✅ ปรับเฉพาะที่จำเป็น: ให้แยก path ต่อ "ชั้น" (ชั้น 1 -> microgreen-01, ชั้น 2 -> microgreen-02)
  // (ชั้น 1 ยังเหมือนเดิมทุกอย่าง ไม่กระทบการทำงานเดิม)
  String get _deviceKey => _selectedLayer == 1 ? 'microgreen-01' : 'microgreen-02';

  // ------------ สถานะจากบอร์ด -------------
  bool lightOn = false;
  bool fanOn = false;
  bool pumpOn = false;

  double temperature = 0; // °C
  double relHumidity = 0; // RH %
  int soilMoisture = 0; // %

  int growDay = 0;
  int totalDays = 7; // default
  bool inWindow = false;

  // ===== ปรับให้ตรงกับ ESP32 ล่าสุด (5 ชนิด) =====
  static const List<String> _profileIds = [
    'sunflower',
    'wheat',
    'pakbung',
    'kale',
    'peashoot',
  ];

  static const Map<String, String> _profileLabels = {
    'sunflower': 'Sunflower (ทานตะวัน)',
    'wheat': 'Wheat (ข้าวสาลี)',
    'pakbung': 'Pakbung (ผักบุ้ง)',
    'kale': 'Kale (คะน้า)',
    'peashoot': 'Pea Shoot (โต้วเหมี่ยว)',
  };

  // โปรไฟล์ที่เลือก (id ของ crop_profile)
  String _selectedProfile = 'sunflower';

  // โหมดควบคุม (auto / manual)
  String _controlMode = 'auto';

  // ค่าคำสั่ง manual ที่อ่าน/เขียนกับ Firebase
  bool _manualLight = false;
  bool _manualPump = false;
  bool _manualFan = false;

  bool _loading = false;
  String? _lastError;

  Timer? _pollTimer;
  bool _harvestTomorrowNotified = false;

  Future<void> _initNotification() async {

  const AndroidInitializationSettings androidSettings =
      AndroidInitializationSettings('@mipmap/ic_launcher');

  const InitializationSettings settings =
      InitializationSettings(android: androidSettings);

  await flutterLocalNotificationsPlugin.initialize(settings);

}
Future<void> _showNotification(String title, String body) async {

  const AndroidNotificationDetails androidDetails =
      AndroidNotificationDetails(
    'harvest_channel',
    'Harvest Notification',
    importance: Importance.max,
    priority: Priority.high,
  );

  const NotificationDetails details =
      NotificationDetails(android: androidDetails);

  await flutterLocalNotificationsPlugin.show(
    0,
    title,
    body,
    details,
  );

}
void _checkHarvestNotification() {

  // Harvest Tomorrow → แจ้งครั้งเดียว
  if (growDay == totalDays - 1 && !_harvestTomorrowNotified) {

    _showNotification(
      "Harvest Tomorrow 🌱",
      "Layer $_selectedLayer microgreens will be ready to harvest tomorrow.",
    );

    _harvestTomorrowNotified = true;
  }

  // Ready to Harvest → แจ้งทุกครั้งที่เปิดแอป
  if (growDay == totalDays) {

    _showNotification(
      "Ready to Harvest 🌱",
      "Layer $_selectedLayer microgreens are ready to harvest!",
    );

  }

}

  @override
void initState() {
  super.initState();
  flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
  _initNotification();
  _fetchAll();
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _fetchAll();
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _resetLocalValuesForLayerSwitch() {
    lightOn = false;
    fanOn = false;
    pumpOn = false;

    temperature = 0;
    relHumidity = 0;
    soilMoisture = 0;

    growDay = 0;
    inWindow = false;

    _controlMode = 'auto';
    _manualLight = false;
    _manualPump = false;
    _manualFan = false;

    _selectedProfile = 'sunflower';
  }

  void _setLayer(int layer) {
    if (layer == _selectedLayer) return;
    setState(() {
      _selectedLayer = layer;
      _resetLocalValuesForLayerSwitch();
      _lastError = null;
    });
    _fetchAll();
  }

  Future<void> _fetchAll() async {
  setState(() {
    _loading = true;
    _lastError = null;
  });

  try {
    final statusUri =
        Uri.parse('$_baseUrl/devices/$_deviceKey/status.json');

    final ctrlProfileUri =
        Uri.parse('$_baseUrl/devices/$_deviceKey/control/crop_profile.json');

    final ctrlModeUri =
        Uri.parse('$_baseUrl/devices/$_deviceKey/control/mode.json');

    final ctrlManualUri =
        Uri.parse('$_baseUrl/devices/$_deviceKey/control/manual.json');

    final responses = await Future.wait([
      http.get(statusUri),
      http.get(ctrlProfileUri),
      http.get(ctrlModeUri),
      http.get(ctrlManualUri),
    ]);

    final statusRes = responses[0];
    final profileRes = responses[1];
    final modeRes = responses[2];
    final manualRes = responses[3];

    if (!mounted) return;

    // ===============================
    // 1️⃣ STATUS (จาก ESP32)
    // ===============================
    if (statusRes.statusCode == 200 && statusRes.body.isNotEmpty) {
      final data = jsonDecode(statusRes.body);

      if (data != null && data is Map<String, dynamic>) {
        temperature =
            (data['temperature'] ?? temperature) is num
                ? (data['temperature'] as num).toDouble()
                : temperature;

        relHumidity =
            (data['humidity'] ?? relHumidity) is num
                ? (data['humidity'] as num).toDouble()
                : relHumidity;

        soilMoisture =
            (data['soil_moisture'] ?? soilMoisture) is num
                ? (data['soil_moisture'] as num).toInt()
                : soilMoisture;

        pumpOn = data['pump'] == true;
        fanOn = data['fan'] == true;
        lightOn = data['light'] == true;

        if (data['grow_day'] is num) {
          growDay = (data['grow_day'] as num).toInt();
        } else {
          growDay = 0;
        }

        totalDays =
            (data['total_days'] ?? totalDays) is num
                ? (data['total_days'] as num).toInt()
                : totalDays;
      }
    }

    // ===============================
    // 2️⃣ CROP PROFILE
    // ===============================
    if (profileRes.statusCode == 200 && profileRes.body.isNotEmpty) {
      final data = jsonDecode(profileRes.body);

      if (data != null && data is String && _profileIds.contains(data)) {
        _selectedProfile = data;
      }
    }

    // ===============================
    // 3️⃣ MODE (auto / manual)
    // ===============================
    if (modeRes.statusCode == 200 && modeRes.body.isNotEmpty) {
      final data = jsonDecode(modeRes.body);

      if (data != null && data is String) {
        _controlMode = data;
      }
    }

    // ===============================
    // 4️⃣ MANUAL COMMAND STATE
    // ===============================
    if (manualRes.statusCode == 200 && manualRes.body.isNotEmpty) {
      final data = jsonDecode(manualRes.body);

      if (data != null && data is Map<String, dynamic>) {
        _manualLight = data['light'] == true;
        _manualPump = data['pump'] == true;
        _manualFan = data['fan'] == true;
      }
    }

    setState(() {
      _loading = false;
    });
    _checkHarvestNotification();
  } catch (e) {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _lastError = e.toString();
    });
  }
}
  Future<void> _startGrowCycle() async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final uri = Uri.parse(
      '$_baseUrl/devices/$_deviceKey/control/start_cycle_ms.json',
    );

    final res = await http.put(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: nowMs.toString(),
    );

    if (res.statusCode == 200) {
      Future.delayed(const Duration(seconds: 2), _fetchAll);
    }
  }
  Future<void> _resetGrowCycle() async {
    final uri = Uri.parse(
      '$_baseUrl/devices/$_deviceKey/control/clear_cycletime.json',
    );

    final res = await http.put(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(true),
    );

    if (res.statusCode == 200) {

       // 🔧 รีเซ็ต UI ทันที
    setState(() {
      growDay = 0;
      _harvestTomorrowNotified = false;
    });
      Future.delayed(const Duration(seconds: 2), _fetchAll);
    }
  }



  Future<void> _setCropProfile(String id) async {
    final uri = Uri.parse(
      '$_baseUrl/devices/$_deviceKey/control/crop_profile.json',
    );

    try {
      final res = await http.put(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(id), // ส่งเป็น "sunflower" / "kale" / ...
      );

      if (!mounted) return;

      if (res.statusCode == 200) {
        setState(() {
          _selectedProfile = id;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('เลือกชนิดไมโครกรีน: $id'),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('เปลี่ยนชนิดไมโครกรีนไม่สำเร็จ (HTTP ${res.statusCode})'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  // ---------- ตั้งค่าโหมด auto/manual ----------
  Future<void> _setControlMode(String mode) async {
    final uri = Uri.parse('$_baseUrl/devices/$_deviceKey/control/mode.json');

    try {
      final res = await http.put(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(mode), // "auto" หรือ "manual"
      );

      if (!mounted) return;

      if (res.statusCode == 200) {
        setState(() {
          _controlMode = mode;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('เปลี่ยนโหมดการควบคุมเป็น: $mode'),
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('เปลี่ยนโหมดไม่สำเร็จ (HTTP ${res.statusCode})'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  // ---------- อัปเดตคำสั่ง manual ----------
  Future<void> _updateManual({
    bool? light,
    bool? pump,
    bool? fan,
  }) async {
    final newLight = light ?? _manualLight;
    final newPump = pump ?? _manualPump;
    final newFan = fan ?? _manualFan;

    final uri = Uri.parse('$_baseUrl/devices/$_deviceKey/control/manual.json');

    final body = jsonEncode({
      'light': newLight,
      'pump': newPump,
      'fan': newFan,
    });
    String deviceName = '';
    bool deviceState = false;

    if (light != null) {
      deviceName = 'Plant Grow Light';
      deviceState = newLight;
    }

    if (pump != null) {
      deviceName = 'Water Pump';
      deviceState = newPump;
    }

    if (fan != null) {
      deviceName = 'Ventilation Fan';
      deviceState = newFan;
    }

    try {
      final res = await http.put(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: body,
      );

      if (!mounted) return;

      if (res.statusCode == 200) {
        setState(() {
          _manualLight = newLight;
          _manualPump = newPump;
          _manualFan = newFan;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$deviceName ${deviceState ? "ON" : "OFF"}'),
            duration: const Duration(seconds: 1),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$deviceName update failed (HTTP ${res.statusCode})'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$deviceName update failed')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isAutoMode = _controlMode == 'auto';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Microgreen Control'),
        leading: const Icon(Icons.eco_outlined),
        actions: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _fetchAll,
              tooltip: 'Refresh',
            ),
        ],
      ),
      // [จุดที่ 2] เพิ่มปุ่มกดถ่ายรูปตรงนี้
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (context) => const CameraScreen()),
          );
        },
        tooltip: 'Camera',
        child: const Icon(Icons.camera_alt),
      ),
      body: ListView(
        // [จุดที่ 3] แก้ padding ด้านล่างเป็น 80 เพื่อหลบปุ่มกล้อง (ถ้าใช้ 24 ปุ่มจะบังรายการสุดท้าย)
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
        children: [
          if (_lastError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Error: $_lastError',
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ),

          // ===== Layer Selector (Segmented Style) =====
Container(
  margin: const EdgeInsets.only(bottom: 16),
  padding: const EdgeInsets.all(6),
  decoration: BoxDecoration(
    color: const Color(0xFFE6EDE3),
    borderRadius: BorderRadius.circular(16),
  ),
  child: Row(
    children: [
      // ชั้น 1
      Expanded(
        child: GestureDetector(
          onTap: () => _setLayer(1),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: _selectedLayer == 1
                  ? const Color(0xFF2E7D32)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.eco,
                  size: 18,
                  color: _selectedLayer == 1
                      ? Colors.white
                      : Colors.black87,
                ),
                const SizedBox(width: 6),
                Text(
                  'ชั้น 1 (ล่าง)',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _selectedLayer == 1
                        ? Colors.white
                        : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),

      const SizedBox(width: 6),

      // ชั้น 2
      Expanded(
        child: GestureDetector(
          onTap: () => _setLayer(2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: _selectedLayer == 2
                  ? const Color(0xFF2E7D32)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.eco_outlined,
                  size: 18,
                  color: _selectedLayer == 2
                      ? Colors.white
                      : Colors.black87,
                ),
                const SizedBox(width: 6),
                Text(
                  'ชั้น 2 (บน)',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _selectedLayer == 2
                        ? Colors.white
                        : Colors.black87,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  ),
),


          // --- เลือกชนิดไมโครกรีน ---
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ชนิดไมโครกรีน',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedProfile,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _profileIds
                        .map(
                          (id) => DropdownMenuItem(
                            value: id,
                            child: Text(_profileLabels[id] ?? id),
                          ),
                        )
                        .toList(),
                    onChanged: growDay > 0
                      ? null
                      : (value) {
                          if (value != null) {
                            _setCropProfile(value);
                          }
                        },

                  ),
                  
                ],
              ),
            ),
          ),

          // แสดง Grow Day ด้านบนการ์ด
          Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  decoration: BoxDecoration(
    color: const Color(0xFFE6F2E8),
    borderRadius: BorderRadius.circular(20),
  ),
  child: Row(
    children: [
      const Icon(Icons.calendar_today,
          size: 16, color: Color(0xFF2E7D32)),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          growDay > 0
              ? 'Grow Day $growDay / $totalDays'
              : 'ยังไม่ได้เริ่มรอบปลูก',
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: Color(0xFF2E7D32),
          ),
        ),
      ),

      // 🔥 ปุ่มเปลี่ยนตามสถานะ
      TextButton.icon(
        onPressed: growDay > 0 ? _resetGrowCycle : _startGrowCycle,
        icon: Icon(
          growDay > 0
              ? Icons.restart_alt
              : Icons.play_arrow,
          size: 18,
          color: const Color(0xFF2E7D32),
        ),
        label: Text(
          growDay > 0
              ? 'Reset'
              : 'Start',
          style: const TextStyle(
            color: Color(0xFF2E7D32),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  ),
),


          // ===== Control Mode (Segmented Style) =====
Container(
  margin: const EdgeInsets.symmetric(vertical: 12),
  padding: const EdgeInsets.all(6),
  decoration: BoxDecoration(
    color: const Color(0xFFE6EDE3),
    borderRadius: BorderRadius.circular(16),
  ),
  child: Row(
    children: [
      Expanded(
        child: GestureDetector(
          onTap: () {
            if (_controlMode != 'auto') {
              _setControlMode('auto');
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: _controlMode == 'auto'
                  ? const Color(0xFF2E7D32)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Text(
              'AUTO',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: _controlMode == 'auto'
                    ? Colors.white
                    : Colors.black87,
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: GestureDetector(
          onTap: () {
            if (_controlMode != 'manual') {
              _setControlMode('manual');
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: _controlMode == 'manual'
                  ? const Color(0xFF2E7D32)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            alignment: Alignment.center,
            child: Text(
              'MANUAL',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: _controlMode == 'manual'
                    ? Colors.white
                    : Colors.black87,
              ),
            ),
          ),
        ),
      ),
    ],
  ),
),

          // --- สวิตช์ Manual Override (แสดงเฉพาะโหมด manual) ---
          if (!isAutoMode)
            Card(
  child: Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Manual Override',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 17,
          ),
        ),

        const SizedBox(height: 12),

        SwitchListTile(
          secondary: const Icon(Icons.wb_sunny_outlined),
          title: const Text('Plant Grow Light'),
          value: _manualLight,
          onChanged: (v) => _updateManual(light: v),
        ),

        const Divider(),

        SwitchListTile(
          secondary: const Icon(Icons.water_drop_outlined),
          title: const Text('Water Pump'),
          value: _manualPump,
          onChanged: (v) => _updateManual(pump: v),
        ),

        const Divider(),

        SwitchListTile(
          secondary: const Icon(Icons.air),
          title: const Text('Ventilation Fan'),
          value: _manualFan,
          onChanged: (v) => _updateManual(fan: v),
        ),
      ],
    ),
  ),
),


          LayoutBuilder(
  builder: (context, constraints) {

    int crossAxisCount;

    if (constraints.maxWidth > 1000) {
      crossAxisCount = 4;   // Desktop
    } else if (constraints.maxWidth > 700) {
      crossAxisCount = 3;   // Tablet
    } else {
      crossAxisCount = 2;   // Mobile
    }

    return GridView.count(
      crossAxisCount: crossAxisCount,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.0,
      children: [
        MetricCard(
          title: 'Temperature',
          value: '${temperature.toStringAsFixed(1)} °C',
          icon: Icons.thermostat,
        ),
        MetricCard(
          title: 'Soil Moisture',
          value: '$soilMoisture %',
          icon: Icons.water_drop,
        ),
        MetricCard(
          title: 'Relative Humidity',
          value: '${relHumidity.toStringAsFixed(1)} %',
          icon: Icons.water_drop_outlined,
        ),
        MetricCard(
          title: 'Water Pump',
          value: pumpOn ? 'ON' : 'OFF',
          icon: Icons.opacity_outlined,
        ),
        MetricCard(
          title: 'Ventilation Fan',
          value: fanOn ? 'ON' : 'OFF',
          icon: Icons.air,
        ),
        MetricCard(
          title: 'Plant Grow Light',
          value: lightOn ? 'ON' : 'OFF',
          icon: Icons.wb_sunny_outlined,
        ),
      ],
    );
  },
),

const SizedBox(height: 12),

          const SizedBox(height: 12),

        ],
      ),
    );
  }
}

class MetricCard extends StatelessWidget {
  final String title, value;
  final IconData icon;

  const MetricCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),

            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: value == 'ON'
                  ? Colors.green
                  : value == 'OFF'
                    ? Colors.red
                    : Colors.black,
              ),
            ),

          ],
        ),
      ),
    );
  }
}


class ActionButton extends StatelessWidget {
  final String text;
  final IconData icon;
  final VoidCallback? onTap;
  const ActionButton({
    super.key,
    required this.text,
    required this.icon,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onTap,
      style: ElevatedButton.styleFrom(
        padding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 28),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
