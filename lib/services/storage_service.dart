import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/boot_model.dart';
import 'cloud_sync_service.dart';

class StorageService {
  static const String _kModelsKey = 'boot_cutting_models_v1';
  static Future<void> _localQueue = Future.value();

  static Future<T> _runSerialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _localQueue = _localQueue.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) completer.complete(result);
      } catch (e) {
        if (!completer.isCompleted) completer.completeError(e);
      }
    });
    return completer.future;
  }

  static Future<List<BootModel>> loadModels() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_kModelsKey);
      if (jsonStr == null || jsonStr.isEmpty) {
        return [];
      }
      return BootModel.decodeList(jsonStr);
    } catch (e) {
      return [];
    }
  }

  static Future<bool> saveModels(List<BootModel> models, {bool syncToCloud = true}) {
    if (syncToCloud) {
      // Mark synchronously before any async gap so in-flight cloud pulls abort
      CloudSyncService.markLocalMutation();
    }
    return _runSerialized(() async {
      return await _writeModelsInternal(models, syncToCloud: syncToCloud);
    });
  }

  static Future<bool> _writeModelsInternal(
    List<BootModel> models, {
    required bool syncToCloud,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = BootModel.encodeList(models);
      final saved = await prefs.setString(_kModelsKey, jsonStr);

      if (saved && syncToCloud) {
        // Enqueue sequential cloud push (always pushes latest local state)
        CloudSyncService.enqueuePushLatest();
      }

      return saved;
    } catch (e) {
      return false;
    }
  }

  static Future<bool> saveSingleModel(BootModel model) {
    CloudSyncService.markLocalMutation();
    return _runSerialized(() async {
      final list = await loadModels();
      final index = list.indexWhere((m) => m.id == model.id);
      if (index >= 0) {
        list[index] = model;
      } else {
        list.insert(0, model);
      }
      return await _writeModelsInternal(list, syncToCloud: true);
    });
  }

  static Future<bool> deleteModel(String modelId) {
    CloudSyncService.markLocalMutation();
    return _runSerialized(() async {
      final list = await loadModels();
      list.removeWhere((m) => m.id == modelId);
      return await _writeModelsInternal(list, syncToCloud: true);
    });
  }
}
