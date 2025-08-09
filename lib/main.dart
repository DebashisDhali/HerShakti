import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'dart:async';
import 'dart:io' show Platform; // Fixed syntax error

// Function to convert English digits to Bengali digits
String toBengaliDigits(String input) {
  const bengaliDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];
  return input.split('').map((char) {
    final digit = int.tryParse(char);
    return digit != null ? bengaliDigits[digit] : char;
  }).join();
}

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'টেন্স নিয়ন্ত্রণ',
      theme: ThemeData(
        primarySwatch: Colors.teal,
        scaffoldBackgroundColor: const Color(0xFFF5F5F5),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Colors.black87),
          titleLarge: TextStyle(fontWeight: FontWeight.bold, color: Colors.teal),
        ),
      ),
      home: const TENSControlScreen(),
    );
  }
}

class TENSControlScreen extends StatefulWidget {
  const TENSControlScreen({super.key});

  @override
  State<TENSControlScreen> createState() => _TENSControlScreenState();
}

class _TENSControlScreenState extends State<TENSControlScreen> with WidgetsBindingObserver {
  BluetoothDevice? connectedDevice;
  BluetoothCharacteristic? commandCharacteristic;
  String connectionStatus = 'ডিসকানেক্টেড';
  double frequency = 85; // Initial value updated to be within 50-120 Hz
  double dutyCycle = 200; // 0-255
  double duration = 10; // minutes (1-20, converted from 60-1200 seconds)
  bool isManualDisconnect = false;
  bool isRunning = false;
  double remainingTime = 0; // in seconds
  Timer? timer; // Made nullable to handle recreation
  bool isPaused = false;
  bool isScanning = false;
  int pauseCount = 0; // Track pause/resume cycles
  DateTime? pauseStartTime; // Track when pause begins

  final String serviceUUID = "6e400001-b5a3-f393-e0a9-e50e24dcca9e";
  final String charUUID = "6e400002-b5a3-f393-e0a9-e50e24dcca9e";

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    FlutterBluePlus.stopScan();
    if (connectedDevice != null && isManualDisconnect) {
      connectedDevice!.disconnect();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      debugPrint('অ্যাপ বন্ধ/নিষ্ক্রিয় at ${DateTime.now()}');
    } else if (state == AppLifecycleState.resumed) {
      if (connectedDevice != null && connectionStatus == 'ডিসকানেক্টেড') {
        setState(() => connectionStatus = 'পুনরায় সংযোগ করা হচ্ছে...');
        checkBluetoothAndStartScanning(); // Attempt to reconnect on resume
      }
    }
  }

  Future<void> checkBluetoothAndStartScanning() async {
    try {
      bool isAvailable = await FlutterBluePlus.isAvailable;
      if (!isAvailable) {
        setState(() => connectionStatus = 'ব্লুটুথ উপলব্ধ নয়');
        return;
      }

      bool isOn = await FlutterBluePlus.isOn;
      if (!isOn) {
        setState(() => connectionStatus = 'ব্লুটুথ নিষ্ক্রিয়');
        return;
      }

      if (isScanning) return; // Prevent multiple simultaneous scans
      setState(() {
        isScanning = true;
        connectionStatus = 'ডিভাইস খুঁজছে...';
      });
      try {
        await FlutterBluePlus.startScan(timeout: const Duration(seconds: 10));
        FlutterBluePlus.scanResults.listen((results) async {
          for (ScanResult r in results) {
            if (r.device.advName == 'HerShakti-TENS') {
              await FlutterBluePlus.stopScan();
              await connectToDevice(r.device);
              break;
            }
          }
          if (connectedDevice == null) {
            setState(() {
              connectionStatus = 'ডিভাইস পাওয়া যায়নি';
              isScanning = false;
            });
          }
        }, onError: (e) {
          setState(() {
            connectionStatus = 'স্ক্যান ব্যর্থ: $e';
            isScanning = false;
          });
        });
      } catch (e) {
        setState(() {
          connectionStatus = 'স্ক্যান ব্যর্থ: $e';
          isScanning = false;
        });
      }
    } catch (e) {
      setState(() {
        connectionStatus = 'ব্লুটুথ চেক ব্যর্থ: $e';
        isScanning = false;
      });
    }
  }

  Future<void> connectToDevice(BluetoothDevice device) async {
    try {
      await device.connect(timeout: const Duration(seconds: 10));
      setState(() {
        connectedDevice = device;
        connectionStatus = 'যুক্ত করা হয়েছে ${device.advName}-এর সাথে';
        isScanning = false;
      });

      List<BluetoothService> services = await device.discoverServices();
      for (var service in services) {
        if (service.uuid.toString().toLowerCase() == serviceUUID.toLowerCase()) {
          for (var char in service.characteristics) {
            if (char.uuid.toString().toLowerCase() == charUUID.toLowerCase()) {
              setState(() => commandCharacteristic = char);
              break;
            }
          }
          break;
        }
      }

      if (commandCharacteristic == null) {
        setState(() => connectionStatus = 'বৈশিষ্ট্য পাওয়া যায়নি');
      }
    } catch (e) {
      setState(() {
        connectionStatus = 'সংযোগ ব্যর্থ: $e';
        isScanning = false;
      });
    }
  }

  Future<void> disconnectDevice() async {
    if (connectedDevice != null) {
      try {
        setState(() => isManualDisconnect = true);
        await connectedDevice!.disconnect();
        setState(() {
          connectedDevice = null;
          commandCharacteristic = null;
          connectionStatus = 'ডিসকানেক্টেড';
          isManualDisconnect = false;
          isRunning = false; // Stop session on disconnect
          remainingTime = 0;
          isPaused = false;
          timer?.cancel();
          isScanning = false; // Allow new scan after disconnect
          pauseCount = 0; // Reset pause count on disconnect
          pauseStartTime = null; // Reset pause start time
          sendCommand('STOP'); // Send STOP to ESP32 to reset its state
        });
      } catch (e) {
        setState(() => isManualDisconnect = false);
      }
    }
  }

  Future<void> sendCommand(String command) async {
    if (commandCharacteristic == null || connectedDevice == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('সংযোগ নেই বা বৈশিষ্ট্য পাওয়া যায়নি')),
      );
      return;
    }

    try {
      await commandCharacteristic!.write(command.codeUnits);
      if (command == 'START' && !isRunning) {
        startTimer();
      } else if (command == 'STOP') {
        stopTimer();
      } else if (command == 'PAUSE' && isRunning) {
        pauseTimer();
      } else if (command == 'RESUME' && isPaused) {
        resumeTimer();
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('কমান্ড পাঠাতে ব্যর্থ: $e')),
      );
    }
  }

  void startTimer() {
    if (!isRunning) {
      setState(() {
        isRunning = true;
        remainingTime = duration * 60;
        pauseCount = 0; // Reset pause count on new session
        pauseStartTime = null; // Reset pause start time
      });
      timer?.cancel(); // Cancel any existing timer
      timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() {
          if (remainingTime > 0 && !isPaused) {
            remainingTime--;
          } else if (remainingTime <= 0) {
            isRunning = false;
            timer.cancel();
          }
        });
      });
    }
  }

  void pauseTimer() {
    if (isRunning && !isPaused) {
      setState(() {
        isPaused = true;
        pauseCount++; // Increment pause count
        pauseStartTime = DateTime.now(); // Record pause start time
      });
      timer?.cancel(); // Cancel timer on pause
      sendCommand('PAUSE');
    }
  }

  void resumeTimer() {
    if (isRunning && isPaused) {
      if (pauseStartTime != null) {
        Duration pausedDuration = DateTime.now().difference(pauseStartTime!);
        setState(() {
          isPaused = false;
          remainingTime = max(0, remainingTime - pausedDuration.inSeconds); // Subtract actual paused time
          pauseStartTime = null; // Reset after use
        });
      } else {
        setState(() {
          isPaused = false;
          remainingTime = max(0, remainingTime); // Fallback if no start time
        });
      }
      timer?.cancel(); // Cancel any existing timer
      timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() {
          if (remainingTime > 0 && !isPaused) {
            remainingTime--;
          } else if (remainingTime <= 0) {
            isRunning = false;
            timer.cancel();
          }
        });
      });
      sendCommand('RESUME');
    }
  }

  void stopTimer() {
    if (isRunning) {
      setState(() {
        isRunning = false;
        isPaused = false;
        remainingTime = 0;
        pauseCount = 0; // Reset pause count on stop
        pauseStartTime = null; // Reset pause start time
      });
      timer?.cancel();
      sendCommand('STOP');
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onVerticalDragUpdate: (details) {
        if (!isScanning && details.globalPosition.dy > MediaQuery.of(context).size.height / 2) {
          checkBluetoothAndStartScanning();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('টেন্স নিয়ন্ত্রণ', style: TextStyle(color: Colors.white)),
          backgroundColor: Colors.teal,
          leading: Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.menu, color: Colors.white),
              onPressed: () => Scaffold.of(context).openDrawer(),
              tooltip: 'সেটিংস খোলা',
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh, color: Colors.white),
              onPressed: isScanning ? null : () => checkBluetoothAndStartScanning(),
              tooltip: 'রিফ্রেশ স্ক্যান',
            ),
          ],
        ),
        drawer: Drawer(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              const DrawerHeader(
                decoration: BoxDecoration(color: Colors.teal),
                child: Text(
                  'সেটিংস',
                  style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.tune, color: Colors.teal),
                title: Text('ফ্রিকোয়েন্সি: ${toBengaliDigits(frequency.round().toString())} Hz'),
                subtitle: Slider(
                  value: frequency,
                  min: 50,
                  max: 120,
                  divisions: 70,
                  label: toBengaliDigits(frequency.round().toString()) + ' Hz',
                  activeColor: Colors.teal,
                  onChanged: (value) {
                    setState(() => frequency = value);
                    sendCommand('FREQ:${value.round()}');
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.speed, color: Colors.teal),
                title: Text('ডিউটি সাইকেল: ${toBengaliDigits(dutyCycle.round().toString())}'),
                subtitle: Slider(
                  value: dutyCycle,
                  min: 0,
                  max: 255,
                  divisions: 255,
                  label: toBengaliDigits(dutyCycle.round().toString()),
                  activeColor: Colors.teal,
                  onChanged: (value) {
                    setState(() => dutyCycle = value);
                    sendCommand('DUTY:${value.round()}');
                  },
                ),
              ),
              ListTile(
                leading: const Icon(Icons.timer, color: Colors.teal),
                title: Text('সময়কাল: ${toBengaliDigits(duration.round().toString())} মিনিট'),
                subtitle: Slider(
                  value: duration,
                  min: 1,
                  max: 20,
                  divisions: 19,
                  label: toBengaliDigits(duration.round().toString()) + ' মিনিট',
                  activeColor: Colors.teal,
                  onChanged: (value) {
                    setState(() => duration = value);
                    if (isRunning && !isPaused) {
                      remainingTime = value * 60;
                    }
                    sendCommand('DURATION:${(value * 60).round()}');
                  },
                ),
              ),
            ],
          ),
        ),
        body: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  elevation: 4,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  color: Colors.teal[50],
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      children: [
                        const Icon(Icons.bluetooth, color: Colors.teal, size: 24),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'স্ট্যাটাস: $connectionStatus',
                            style: const TextStyle(fontSize: 16, color: Colors.teal),
                            textAlign: TextAlign.left,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Card(
                  elevation: 4,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () => sendCommand('START'),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          label: const Text('শুরু'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: () => sendCommand('STOP'),
                          icon: const Icon(Icons.stop, size: 18),
                          label: const Text('বন্ধ'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.red,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                        ),
                        ElevatedButton.icon(
                          onPressed: connectionStatus == 'ডিসকানেক্টেড'
                              ? checkBluetoothAndStartScanning
                              : disconnectDevice,
                          icon: const Icon(Icons.bluetooth_connected, size: 18),
                          label: Text(connectionStatus == 'ডিসকানেক্টেড' ? 'সংযোগ' : 'ডিসকানেক্ট'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: connectionStatus == 'ডিসকানেক্টেড' ? Colors.teal : Colors.grey,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (isRunning)
                  Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          const Text(
                            'সেশন টাইমার',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.teal),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '${toBengaliDigits((remainingTime ~/ 60).toString().padLeft(2))} মিনিট ${toBengaliDigits((remainingTime % 60).toInt().toString())} সেকেন্ড',
                            style: const TextStyle(
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (isRunning)
                  const SizedBox(height: 20),
                if (isRunning)
                  ElevatedButton(
                    onPressed: () {
                      if (isPaused) {
                        resumeTimer();
                      } else {
                        pauseTimer();
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isPaused ? Colors.green : Colors.red,
                      foregroundColor: Colors.white,
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(50),
                    ),
                    child: Text(
                      isPaused ? 'চালু' : 'বিরতি',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}