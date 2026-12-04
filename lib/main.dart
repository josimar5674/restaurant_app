import 'package:flutter/material.dart';

import 'services/device_service.dart';
import 'services/api_service.dart';
import 'screens/device_setup_screen.dart';
import 'screens/pin_login_screen.dart';

void main() {
  runApp(const RestaurantApp());
}

class RestaurantApp extends StatelessWidget {
  const RestaurantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Restaurant POS',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.orange,
        ),
        useMaterial3: true,
      ),
      home: const StartupScreen(),
    );
  }
}

class StartupScreen extends StatefulWidget {
  const StartupScreen({super.key});

  @override
  State<StartupScreen> createState() => _StartupScreenState();
}

class _StartupScreenState extends State<StartupScreen> {
  final DeviceService _deviceService = DeviceService();
  final ApiService _apiService = ApiService();

  @override
  void initState() {
    super.initState();
    _checkDevice();
  }

  Future<void> _checkDevice() async {
    try {
      final deviceId = await _deviceService.getDeviceId();
      final deviceName = await _deviceService.getDeviceName();

      final trusted = await _apiService.checkDevice(
        deviceId,
        name: deviceName,
      );

      if (!mounted) return;

      if (trusted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => const TrustedDeviceScreen(),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => const DeviceSetupScreen(),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => const DeviceSetupScreen(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}

class TrustedDeviceScreen extends StatelessWidget {
  const TrustedDeviceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PinLoginScreen();
  }
}
