import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/device_service.dart';
import '../services/auth_session.dart';
import '../services/printer_service.dart';
import 'tables_screen.dart';

class PinLoginScreen extends StatefulWidget {
  const PinLoginScreen({super.key});

  @override
  State<PinLoginScreen> createState() => _PinLoginScreenState();
}

class _PinLoginScreenState extends State<PinLoginScreen> {
  String _pin = '';
  bool _loading = false;
  String? _errorMessage;

  void _addDigit(String digit) {
    if (_pin.length >= 6 || _loading) return;

    setState(() {
      _pin += digit;
    });

    if (_pin.length == 6) {
      _login();
    }
  }

  void _removeDigit() {
    if (_pin.isEmpty) return;

    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  Future<void> _login() async {
    if (_pin.length != 6 || _loading) return;

    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final deviceId = await DeviceService().getDeviceId();

      final result = await ApiService().loginWithPin(
        deviceId: deviceId,
        pin: _pin,
      );

      if (!mounted) return;

      if (result['success'] == true) {
        final user = result['user'];
        final userName = [user['first_name'], user['last_name']]
            .where((part) => part != null && part.toString().trim().isNotEmpty)
            .join(' ');

        await AuthSession.save(
          accessToken: result['token'].toString(),
          grantedPermissions: (user['permissions'] as List?) ?? const [],
          userName: userName,
          userId: int.tryParse(user['id'].toString()),
        );
        try {
          await PrinterService().loadPrinters();
        } catch (_) {
          // Printer configuration is optional for signing in.
        }
        if (!mounted) return;

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => const TablesScreen()),
        );
      } else {
        setState(() {
          _errorMessage = result['message'] ?? 'PIN incorrecto.';
          _pin = '';
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _errorMessage = 'No se pudo conectar con el servidor.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _clearPin() {
    setState(() {
      _pin = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.restaurant, size: 70, color: Colors.orange),

                  const SizedBox(height: 20),

                  const Text(
                    'TRES PUNTOS CAFE',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                  ),

                  const SizedBox(height: 10),

                  const Text(
                    'Ingresa tu PIN',
                    style: TextStyle(fontSize: 18, color: Colors.grey),
                  ),

                  const SizedBox(height: 25),

                  // Indicadores del PIN
                  // Indicadores del PIN
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      6,
                      (index) => Container(
                        margin: const EdgeInsets.symmetric(horizontal: 7),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: index < _pin.length
                              ? Colors.orange
                              : const Color.fromARGB(255, 39, 14, 225),
                        ),
                      ),
                    ),
                  ),

                  // Cargando
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.only(top: 15),
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),

                  // Error
                  if (_errorMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 15),
                      child: Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.red,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),

                  const SizedBox(height: 35),

                  // Teclado
                  _buildKeyboard(),

                  const SizedBox(height: 20),

                  TextButton(
                    onPressed: _clearPin,
                    child: const Text('Limpiar'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKeyboard() {
    final keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', '⌫'];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: keys.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 2.2,
      ),
      itemBuilder: (context, index) {
        final key = keys[index];

        if (key.isEmpty) {
          return const SizedBox();
        }

        return ElevatedButton(
          onPressed: key == '⌫' ? _removeDigit : () => _addDigit(key),
          style: ElevatedButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: Text(
            key,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500),
          ),
        );
      },
    );
  }
}
