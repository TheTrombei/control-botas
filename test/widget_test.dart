import 'package:flutter_test/flutter_test.dart';
import 'package:control_botas/main.dart';
import 'package:control_botas/models/boot_model.dart';
import 'package:control_botas/services/cloud_sync_service.dart';

void main() {
  tearDown(() {
    CloudSyncService.stopPolling();
  });

  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const BootControlApp());
    expect(find.text('Control de Corte de Botas'), findsOneWidget);
    CloudSyncService.stopPolling();
  });

  test('Montada incremental logic with partial Ormas', () {
    final row26 = BootSizeRow(size: 26.0, quantity: 4);
    final row27 = BootSizeRow(size: 27.5, quantity: 3);

    // 4 pairs of Tubos, but only 2 pairs of Ormas on size 26 and 3 on 27.5
    row26.markComponentAll('Tubos');
    row26.setCompleted('Ormas', 2);
    row27.markComponentAll('Tubos');
    row27.setCompleted('Ormas', 3);

    final model = BootModel(
      id: 'm1',
      name: 'Bota Test',
      gender: 'Hombre',
      createdAt: DateTime(2026, 12, 3),
      rows: [row26, row27],
    );

    expect(model.getPendingOrmaToMountForRow(row26), 2);
    expect(model.getPendingOrmaToMountForRow(row27), 3);
    expect(model.totalReadyToMountWithOrma, 5);
    expect(model.nextMontadaNumber, 1);

    // Register Montada 1
    model.montadas.add(
      MontadaRecord(
        id: 'mont1',
        number: model.nextMontadaNumber,
        createdAt: DateTime(2026, 12, 3, 18, 30),
        items: [
          MontadaItem(size: 26.0, quantity: 2),
          MontadaItem(size: 27.5, quantity: 3),
        ],
      ),
    );

    expect(model.getMountedForSize(26.0), 2);
    expect(model.getMountedForSize(27.5), 3);
    expect(model.getPendingOrmaToMountForRow(row26), 0);
    expect(model.getPendingOrmaToMountForRow(row27), 0);
    expect(model.totalMountedPairs, 5);
    expect(model.nextMontadaNumber, 2);

    // Now the remaining 2 Ormas for size 26 arrive
    row26.setCompleted('Ormas', 4);
    expect(model.getPendingOrmaToMountForRow(row26), 2);
    expect(model.totalReadyToMountWithOrma, 2);

    // Register Montada 2 with the remaining 2 pairs
    model.montadas.add(
      MontadaRecord(
        id: 'mont2',
        number: model.nextMontadaNumber,
        createdAt: DateTime(2026, 12, 4, 10, 0),
        items: [
          MontadaItem(size: 26.0, quantity: 2),
        ],
      ),
    );

    expect(model.getMountedForSize(26.0), 4);
    expect(model.getPendingOrmaToMountForRow(row26), 0);
    expect(model.totalMountedPairs, 7);

    // JSON round-trip preserves montadas
    final encoded = BootModel.encodeList([model]);
    final decoded = BootModel.decodeList(encoded);
    expect(decoded.length, 1);
    expect(decoded.first.montadas.length, 2);
    expect(decoded.first.montadas[0].items[0].quantity, 2);
    expect(decoded.first.montadas[1].number, 2);
    expect(decoded.first.getMountedForSize(26.0), 4);
  });
}
