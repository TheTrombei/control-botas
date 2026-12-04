import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:control_botas/main.dart';
import 'package:control_botas/models/boot_model.dart';
import 'package:control_botas/services/cloud_sync_service.dart';
import 'package:control_botas/services/storage_service.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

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

  test('Concurrent local saves for 1-pair edits and Montada 1 never lose data', () async {
    final row1 = BootSizeRow(size: 25.0, quantity: 1);
    final row2 = BootSizeRow(size: 26.0, quantity: 4);
    final modelA = BootModel(
      id: 'model_a',
      name: 'Modelo 1 Par',
      gender: 'Hombre',
      createdAt: DateTime(2026, 12, 3),
      rows: [row1, row2],
    );
    final modelB = BootModel(
      id: 'model_b',
      name: 'Otro Modelo',
      gender: 'Mujer',
      createdAt: DateTime(2026, 12, 3),
      rows: [BootSizeRow(size: 4.0, quantity: 1)],
    );

    // Save both concurrently + 1-pair update + Montada 1
    row1.setCompleted('Ormas', 1);
    row2.setCompleted('Ormas', 2);
    modelA.montadas.add(
      MontadaRecord(
        id: 'mont_1',
        number: 1,
        createdAt: DateTime(2026, 12, 3, 18, 50),
        items: [
          MontadaItem(size: 25.0, quantity: 1),
          MontadaItem(size: 26.0, quantity: 2),
        ],
      ),
    );

    await Future.wait([
      StorageService.saveSingleModel(modelA),
      StorageService.saveSingleModel(modelB),
    ]);

    // Also verify a background pull does NOT overwrite unsynced local state
    await CloudSyncService.pullFromCloud(isBackgroundPoll: true);

    final loaded = await StorageService.loadModels();
    expect(loaded.length, 2);
    final loadedA = loaded.firstWhere((m) => m.id == 'model_a');
    expect(loadedA.rows[0].getCompleted('Ormas'), 1);
    expect(loadedA.montadas.length, 1);
    expect(loadedA.montadas[0].totalPairs, 3);
    expect(CloudSyncService.hasPendingUnsynced, isTrue);
  });
}
