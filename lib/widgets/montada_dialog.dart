import 'package:flutter/material.dart';
import '../models/boot_model.dart';

class MontadaDialog extends StatefulWidget {
  final BootModel model;

  const MontadaDialog({super.key, required this.model});

  static Future<List<MontadaItem>?> show(BuildContext context, BootModel model) {
    final isWide = MediaQuery.of(context).size.width > 600;
    if (isWide) {
      return showDialog<List<MontadaItem>>(
        context: context,
        builder: (ctx) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480, maxHeight: 650),
            child: MontadaDialog(model: model),
          ),
        ),
      );
    } else {
      return showModalBottomSheet<List<MontadaItem>>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: MontadaDialog(model: model),
        ),
      );
    }
  }

  @override
  State<MontadaDialog> createState() => _MontadaDialogState();
}

class _MontadaDialogState extends State<MontadaDialog> {
  final Map<double, int> _quantities = {};
  bool _showAllPending = false;

  @override
  void initState() {
    super.initState();
    for (var row in widget.model.rows) {
      final pendingOrma = widget.model.getPendingOrmaToMountForRow(row);
      _quantities[row.size] = pendingOrma;
    }
  }

  int get _totalSelectedPairs {
    int sum = 0;
    for (var qty in _quantities.values) {
      sum += qty;
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    final nextNum = widget.model.nextMontadaNumber;

    // Rows that have pending pairs at all (not all mounted yet)
    final unmountedRows = widget.model.rows
        .where((r) => widget.model.getRemainingUnmountedForRow(r) > 0)
        .toList();

    // Rows that have Ormas ready to mount right now (or user selected > 0)
    final readyRows = unmountedRows
        .where((r) =>
            widget.model.getPendingOrmaToMountForRow(r) > 0 ||
            (_quantities[r.size] ?? 0) > 0)
        .toList();

    final displayRows = _showAllPending ? unmountedRows : readyRows;
    final hasHiddenRows = unmountedRows.length > readyRows.length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFE3F2FD),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.local_shipping_outlined,
                  color: Color(0xFF1565C0),
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Registrar Montada $nextNum',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF1A237E),
                      ),
                    ),
                    Text(
                      'Se toman los pares con Orma lista sin montar',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),

          const SizedBox(height: 12),

          if (unmountedRows.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5E9),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF81C784)),
              ),
              child: const Column(
                children: [
                  Icon(Icons.check_circle, color: Color(0xFF2E7D32), size: 36),
                  SizedBox(height: 8),
                  Text(
                    '¡Todos los pares de este modelo ya se fueron a montada!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1B5E20),
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ] else if (displayRows.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFFB74D)),
              ),
              child: Column(
                children: [
                  const Icon(Icons.info_outline, color: Color(0xFFE65100), size: 32),
                  const SizedBox(height: 8),
                  const Text(
                    'No hay pares nuevos con Orma marcada',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFE65100),
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Marca primero cuántas Ormas tienes listas en la columna "Ormas" (ej. con paloma ✓ o raya —), o muestra las tallas pendientes para asignarlas manual.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.brown.shade800),
                  ),
                ],
              ),
            ),
          ] else ...[
            // List of sizes
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: displayRows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final row = displayRows[index];
                  final ormas = row.getCompleted('Ormas');
                  final alreadyMounted = widget.model.getMountedForSize(row.size);
                  final maxCanMount = widget.model.getRemainingUnmountedForRow(row);
                  final selected = _quantities[row.size] ?? 0;

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 58,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: selected > 0
                                ? const Color(0xFF1565C0)
                                : Colors.grey.shade200,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Center(
                            child: Text(
                              row.formattedSizeWithHalf,
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                color: selected > 0 ? Colors.white : Colors.grey.shade700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ormas: $ormas de ${row.quantity}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Color(0xFF2E1C0C),
                                ),
                              ),
                              Text(
                                alreadyMounted > 0
                                    ? 'Ya en montada: $alreadyMounted • Faltan: $maxCanMount'
                                    : 'Pendientes de montar: $maxCanMount',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Stepper
                        IconButton(
                          icon: Icon(
                            Icons.remove_circle,
                            color: selected > 0 ? Colors.brown.shade400 : Colors.grey.shade300,
                          ),
                          onPressed: selected > 0
                              ? () => setState(() => _quantities[row.size] = selected - 1)
                              : null,
                        ),
                        Container(
                          constraints: const BoxConstraints(minWidth: 36),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: selected > 0
                                ? const Color(0xFFE3F2FD)
                                : Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected > 0
                                  ? const Color(0xFF64B5F6)
                                  : Colors.grey.shade300,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              '$selected',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: selected > 0
                                    ? const Color(0xFF1565C0)
                                    : Colors.grey.shade500,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.add_circle,
                            color: selected < maxCanMount
                                ? const Color(0xFF1565C0)
                                : Colors.grey.shade300,
                          ),
                          onPressed: selected < maxCanMount
                              ? () => setState(() => _quantities[row.size] = selected + 1)
                              : null,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],

          if (hasHiddenRows) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => setState(() => _showAllPending = !_showAllPending),
              icon: Icon(
                _showAllPending ? Icons.visibility_off : Icons.visibility,
                size: 18,
              ),
              label: Text(
                _showAllPending
                    ? 'Ocultar tallas sin orma nueva'
                    : 'Mostrar también tallas sin orma marcada (${unmountedRows.length - readyRows.length})',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Summary & Confirm Button
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1565C0),
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.grey.shade300,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _totalSelectedPairs > 0
                ? () {
                    final items = <MontadaItem>[];
                    for (var row in widget.model.rows) {
                      final qty = _quantities[row.size] ?? 0;
                      if (qty > 0) {
                        items.add(MontadaItem(size: row.size, quantity: qty));
                      }
                    }
                    Navigator.of(context).pop(items);
                  }
                : null,
            icon: const Icon(Icons.check_circle_outline),
            label: Text(
              _totalSelectedPairs > 0
                  ? 'Confirmar Montada $nextNum ($_totalSelectedPairs ${_totalSelectedPairs == 1 ? 'par' : 'pares'})'
                  : 'Selecciona al menos 1 par',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
