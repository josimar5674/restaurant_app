import 'package:flutter/material.dart';
import '../services/api_service.dart';

class ProductConfiguratorScreen extends StatefulWidget {
  final dynamic product;
  final int orderId;
  final int tableId;
  final String tableName;
  final int? orderItemId;
  final dynamic orderItem;

  const ProductConfiguratorScreen({
    super.key,
    required this.product,
    required this.orderId,
    required this.tableId,
    required this.tableName,
    this.orderItemId,
    this.orderItem,
  });

  @override
  State<ProductConfiguratorScreen> createState() =>
      _ProductConfiguratorScreenState();
}

class _ProductConfiguratorScreenState extends State<ProductConfiguratorScreen> {
  int _quantity = 1;
  int? _selectedVariantId;
  final TextEditingController _notesController = TextEditingController();

  double _unitPrice = 0;
  double get _taxRate {
    final tax = widget.product['tax'];

    if (tax == null) {
      return 0;
    }

    return double.tryParse(tax['rate']?.toString() ?? '0') ?? 0;
  }

  double get _finalUnitPrice {
    final productPriceWithTax = _unitPrice * (1 + _taxRate / 100);

    return productPriceWithTax + _modifierTotal;
  }

  final Map<int, Set<int>> _selectedModifiers = {};

  List<dynamic> get _variants {
    return (widget.product['variants'] as List?) ?? [];
  }

  List<dynamic> get _modifierGroups {
    return (widget.product['modifier_groups'] as List?) ?? [];
  }

  @override
  void initState() {
    super.initState();

    if (widget.orderItem != null) {
      _loadExistingItem();
      return;
    }

    if (_variants.length == 1) {
      final variant = _variants.first;

      _selectedVariantId = int.parse(variant['id'].toString());

      _unitPrice = double.tryParse(variant['price'].toString()) ?? 0;
    }
  }

  void _loadExistingItem() {
    final item = widget.orderItem;

    _notesController.text = item['notes']?.toString() ?? '';

    _quantity = int.tryParse(item['quantity']?.toString() ?? '1') ?? 1;

    final variantId = int.tryParse(item['variant_id']?.toString() ?? '');

    if (variantId != null) {
      _selectedVariantId = variantId;

      final variant = _variants.cast<dynamic>().firstWhere(
        (variant) => int.tryParse(variant['id'].toString()) == variantId,
        orElse: () => null,
      );

      if (variant != null) {
        _unitPrice = double.tryParse(variant['price'].toString()) ?? 0;
      }
    }

    final modifiers = (item['modifiers'] as List?) ?? [];

    for (final modifier in modifiers) {
      final optionId = int.tryParse(
        modifier['modifier_option_id']?.toString() ?? '',
      );

      if (optionId == null) {
        continue;
      }

      for (final group in _modifierGroups) {
        final groupId = int.parse(group['id'].toString());

        final options = (group['options'] as List?) ?? [];

        final belongsToGroup = options.any(
          (option) => int.tryParse(option['id'].toString()) == optionId,
        );

        if (belongsToGroup) {
          _selectedModifiers.putIfAbsent(groupId, () => <int>{}).add(optionId);

          break;
        }
      }
    }
  }

  double get _modifierTotal {
    double total = 0;

    for (final group in _modifierGroups) {
      final groupId = int.parse(group['id'].toString());

      final selected = _selectedModifiers[groupId] ?? {};

      final options = (group['options'] as List?) ?? [];

      final groupTax = group['tax'];

      final taxRate = groupTax == null
          ? 0
          : double.tryParse(groupTax['rate']?.toString() ?? '0') ?? 0;

      for (final option in options) {
        final optionId = int.parse(option['id'].toString());

        if (selected.contains(optionId)) {
          final adjustment =
              double.tryParse(option['price_adjustment'].toString()) ?? 0;

          final adjustmentWithTax = adjustment * (1 + taxRate / 100);

          total += adjustmentWithTax;
        }
      }
    }

    return total;
  }

  double get _total {
    return _finalUnitPrice * _quantity;
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final productName = widget.product['name']?.toString() ?? 'Producto';

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),

      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.white,

        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              productName,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'Orden #${widget.orderId} · ${widget.tableName}',
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
            ),
          ],
        ),
      ),

      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // =========================================
                  // PRODUCTO
                  // =========================================
                  _buildProductImage(),

                  const SizedBox(height: 24),

                  Text(
                    productName,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),

                  if (widget.product['description'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      widget.product['description'].toString(),
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 14,
                      ),
                    ),
                  ],

                  const SizedBox(height: 28),

                  // =========================================
                  // VARIANTES
                  // =========================================
                  if (_variants.length > 1) ...[
                    const Text(
                      'Selecciona una opción',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 12),

                    ..._variants.map((variant) {
                      final variantId = int.parse(variant['id'].toString());

                      final selected = _selectedVariantId == variantId;

                      final price =
                          double.tryParse(variant['price'].toString()) ?? 0;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(() {
                                _selectedVariantId = variantId;
                                _unitPrice = price;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? const Color(0xFFF97316)
                                      : const Color(0xFFE2E8F0),
                                  width: selected ? 2 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    selected
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_off,
                                    color: selected
                                        ? const Color(0xFFF97316)
                                        : const Color(0xFF94A3B8),
                                  ),

                                  const SizedBox(width: 12),

                                  Expanded(
                                    child: Text(
                                      variant['name'].toString(),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
                                      ),
                                    ),
                                  ),

                                  Text(
                                    'L ${(price * (1 + _taxRate / 100)).toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFF97316),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ],

                  // =========================================
                  // MODIFICADORES
                  // =========================================
                  if (_modifierGroups.isNotEmpty) ...[
                    const SizedBox(height: 28),

                    ..._modifierGroups.map(
                      (group) => _buildModifierGroup(group),
                    ),
                  ],

                  const SizedBox(height: 28),

                  // =========================================
                  // CANTIDAD
                  // =========================================
                  const Text(
                    'Cantidad',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),

                  const SizedBox(height: 12),

                  Container(
                    width: 180,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          onPressed: _quantity > 1
                              ? () {
                                  setState(() {
                                    _quantity--;
                                  });
                                }
                              : null,
                          icon: const Icon(Icons.remove_rounded),
                        ),

                        Text(
                          '$_quantity',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),

                        IconButton(
                          onPressed: () {
                            setState(() {
                              _quantity++;
                            });
                          },
                          icon: const Icon(Icons.add_rounded),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 28),
                  const Text(
                    'Comentario para cocina',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notesController,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: 'Ej. Carne en término medio, sin cebolla',
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Opcional. Se imprimirá en la comanda de preparación.',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  ),
                ],
              ),
            ),
          ),

          // =========================================
          // TOTAL / AGREGAR
          // =========================================
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
            ),
            child: Row(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Total',
                      style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                    ),
                    Text(
                      'L ${_total.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),

                const Spacer(),

                SizedBox(
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: !_configurationValid ? null : _addToOrder,
                    icon: Icon(
                      widget.orderItemId == null
                          ? Icons.add_shopping_cart_rounded
                          : Icons.save_rounded,
                    ),
                    label: Text(
                      widget.orderItemId == null
                          ? 'Agregar'
                          : 'Guardar cambios',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFF97316),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: const Color(0xFFE2E8F0),
                      disabledForegroundColor: const Color(0xFF94A3B8),
                      padding: const EdgeInsets.symmetric(horizontal: 28),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductImage() {
    final image = widget.product['image']?.toString();

    if (image == null || image.isEmpty) {
      return Container(
        width: double.infinity,
        height: 180,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Icon(
          Icons.restaurant_rounded,
          size: 70,
          color: Color(0xFFF97316),
        ),
      );
    }

    return Container(
      width: double.infinity,
      height: 180,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Image.network(
        image,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return const Center(
            child: Icon(
              Icons.restaurant_rounded,
              size: 70,
              color: Color(0xFFF97316),
            ),
          );
        },
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) {
            return child;
          }

          return const Center(
            child: CircularProgressIndicator(color: Color(0xFFF97316)),
          );
        },
      ),
    );
  }

  Widget _buildModifierGroup(dynamic group) {
    final groupId = int.parse(group['id'].toString());

    final groupName = group['name']?.toString() ?? 'Opciones';

    final minSelections = int.tryParse(group['min_selections'].toString()) ?? 0;

    final maxSelections = int.tryParse(group['max_selections'].toString()) ?? 1;

    final options = (group['options'] as List?) ?? [];

    final selected = _selectedModifiers[groupId] ?? {};

    String selectionText;

    if (minSelections == maxSelections) {
      selectionText = 'Selecciona $minSelections';
    } else {
      selectionText = 'Selecciona $minSelections a $maxSelections opciones';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            groupName,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),

          const SizedBox(height: 4),

          Text(
            selectionText,
            style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
          ),

          const SizedBox(height: 12),

          ...options.map((option) {
            final optionId = int.parse(option['id'].toString());

            final isSelected = selected.contains(optionId);

            final adjustment =
                double.tryParse(option['price_adjustment'].toString()) ?? 0;

            final groupTax = group['tax'];

            final taxRate = groupTax == null
                ? 0
                : double.tryParse(groupTax['rate']?.toString() ?? '0') ?? 0;

            final adjustmentWithTax = adjustment * (1 + taxRate / 100);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    _toggleModifier(
                      groupId,
                      optionId,
                      minSelections,
                      maxSelections,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFFF97316)
                            : const Color(0xFFE2E8F0),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isSelected
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          color: isSelected
                              ? const Color(0xFFF97316)
                              : const Color(0xFF94A3B8),
                        ),

                        const SizedBox(width: 12),

                        Expanded(
                          child: Text(
                            option['name'].toString(),
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),

                        if (adjustment != 0)
                          Text(
                            adjustmentWithTax > 0
                                ? '+ L ${adjustmentWithTax.toStringAsFixed(2)}'
                                : '- L ${adjustmentWithTax.abs().toStringAsFixed(2)}',
                            style: const TextStyle(
                              color: Color(0xFFF97316),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  void _toggleModifier(
    int groupId,
    int optionId,
    int minSelections,
    int maxSelections,
  ) {
    setState(() {
      final selected = _selectedModifiers.putIfAbsent(groupId, () => <int>{});

      if (selected.contains(optionId)) {
        selected.remove(optionId);
        return;
      }

      if (selected.length >= maxSelections) {
        return;
      }

      selected.add(optionId);
    });
  }

  bool get _configurationValid {
    if (_selectedVariantId == null) {
      return false;
    }

    for (final group in _modifierGroups) {
      final groupId = int.parse(group['id'].toString());

      final minSelections =
          int.tryParse(group['min_selections'].toString()) ?? 0;

      final selected = _selectedModifiers[groupId] ?? {};

      if (selected.length < minSelections) {
        return false;
      }
    }

    return true;
  }

  Future<void> _addToOrder() async {
    if (!_configurationValid) {
      return;
    }

    final selectedModifiers = <int>[];

    for (final modifiers in _selectedModifiers.values) {
      selectedModifiers.addAll(modifiers);
    }

    try {
      final apiService = ApiService();

      if (widget.orderItemId == null) {
        await apiService.addOrderItem(
          orderId: widget.orderId,
          variantId: _selectedVariantId!,
          quantity: _quantity.toDouble(),
          modifiers: selectedModifiers,
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
        );
      } else {
        await apiService.updateOrderItem(
          orderId: widget.orderId,
          itemId: widget.orderItemId!,
          variantId: _selectedVariantId!,
          quantity: _quantity.toDouble(),
          modifiers: selectedModifiers,
          notes: _notesController.text.trim().isEmpty
              ? null
              : _notesController.text.trim(),
        );
      }

      if (!mounted) {
        return;
      }

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.orderItemId == null
                ? 'No fue posible agregar el producto: $e'
                : 'No fue posible actualizar el producto: $e',
          ),
        ),
      );
    }
  }
}
