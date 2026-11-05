import 'package:flutter/material.dart';
import 'single_account_screen.dart';

class CloseTableScreen extends StatelessWidget {
  final int tableId;
  final String tableName;

  const CloseTableScreen({
    super.key,
    required this.tableId,
    required this.tableName,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Cerrar $tableName'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Cierre de mesa',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),

            const SizedBox(height: 8),

            Text(
              'Mesa: $tableName',
              style: const TextStyle(fontSize: 15, color: Color(0xFF64748B)),
            ),

            const SizedBox(height: 28),

            const Text(
              '¿Cómo deseas gestionar la cuenta?',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),

            const SizedBox(height: 18),

            _buildOption(
              context,
              icon: Icons.receipt_long_rounded,
              title: 'Una sola cuenta',
              description:
                  'Consolidar todos los productos en una cuenta y permitir varios métodos de pago.',
              color: const Color(0xFFF97316),
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SingleAccountScreen(
                      tableId: tableId,
                      tableName: tableName,
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 14),

            _buildOption(
              context,
              icon: Icons.people_alt_rounded,
              title: 'Dividir en partes',
              description:
                  'Permitir que cada persona pague el importe que desee y distribuir el saldo restante.',
              color: const Color(0xFF2563EB),
              onTap: () {
                _showComingSoon(context, 'Dividir en partes');
              },
            ),

            const SizedBox(height: 14),

            _buildOption(
              context,
              icon: Icons.splitscreen_rounded,
              title: 'Separar productos en otra cuenta',
              description:
                  'Seleccionar productos y cantidades para crear una cuenta individual y dejar el saldo restante en otra.',
              color: const Color(0xFF16A34A),
              onTap: () {
                _showComingSoon(context, 'Separar productos');
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String description,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, color: color, size: 27),
              ),

              const SizedBox(width: 16),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),

                    const SizedBox(height: 7),

                    Text(
                      description,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 8),

              const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
            ],
          ),
        ),
      ),
    );
  }

  void _showComingSoon(BuildContext context, String option) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$option: prepararemos esta funcionalidad.')),
    );
  }
}
