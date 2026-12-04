import 'package:flutter/material.dart';
import '../services/auth_session.dart';
import 'clients_screen.dart';
import 'single_account_screen.dart';
import 'split_payment_screen.dart';
import 'separate_products_screen.dart';

class CloseTableScreen extends StatefulWidget {
  final int tableId;
  final String tableName;

  const CloseTableScreen({
    super.key,
    required this.tableId,
    required this.tableName,
  });

  @override
  State<CloseTableScreen> createState() => _CloseTableScreenState();
}

class _CloseTableScreenState extends State<CloseTableScreen> {
  Map<String, dynamic>? _selectedClient;

  Future<void> _chooseClient() async {
    final client = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => const ClientsScreen(selectMode: true)),
    );
    if (client != null && mounted) setState(() => _selectedClient = client);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Cerrar ${widget.tableName}'),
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
              'Mesa: ${widget.tableName}',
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
              onTap: () async {
                final paid = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SingleAccountScreen(
                      tableId: widget.tableId,
                      tableName: widget.tableName,
                      clientId: int.tryParse(
                        _selectedClient?['id']?.toString() ?? '',
                      ),
                      clientName:
                          _selectedClient?['name']?.toString() ??
                          'Consumidor final',
                    ),
                  ),
                );

                if (paid == true && context.mounted) {
                  Navigator.pop(context, true);
                }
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
              onTap: () async {
                final paid = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SplitPaymentScreen(
                      tableId: widget.tableId,
                      tableName: widget.tableName,
                      clientId: int.tryParse(
                        _selectedClient?['id']?.toString() ?? '',
                      ),
                      clientName:
                          _selectedClient?['name']?.toString() ??
                          'Consumidor final',
                    ),
                  ),
                );

                if (paid == true && context.mounted) {
                  Navigator.pop(context, true);
                }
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
              onTap: () async {
                final paid = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SeparateProductsScreen(
                      tableId: widget.tableId,
                      tableName: widget.tableName,
                      clientId: int.tryParse(
                        _selectedClient?['id']?.toString() ?? '',
                      ),
                      clientName:
                          _selectedClient?['name']?.toString() ??
                          'Consumidor final',
                    ),
                  ),
                );

                if (paid == true && context.mounted) {
                  Navigator.pop(context, true);
                }
              },
            ),
            const SizedBox(height: 22),
            _buildClientSelector(),
          ],
        ),
      ),
    );
  }

  Widget _buildClientSelector() {
    final selectedName =
        _selectedClient?['name']?.toString() ?? 'Consumidor final';
    final canSelect = AuthSession.hasPermission('clients.view');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          const CircleAvatar(
            backgroundColor: Color(0xFFFFEDD5),
            child: Icon(Icons.person_outline_rounded, color: Color(0xFFF97316)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cliente para la factura',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 3),
                Text(
                  selectedName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
          if (canSelect && _selectedClient != null)
            IconButton(
              onPressed: () => setState(() => _selectedClient = null),
              tooltip: 'Usar Consumidor final',
              icon: const Icon(Icons.close_rounded),
            ),
          if (canSelect)
            TextButton.icon(
              onPressed: _chooseClient,
              icon: const Icon(Icons.search_rounded),
              label: Text(_selectedClient == null ? 'Seleccionar' : 'Cambiar'),
            ),
        ],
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
