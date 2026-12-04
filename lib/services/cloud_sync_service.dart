import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/boot_model.dart';
import 'storage_service.dart';

class CloudSyncService {
  static const String _kCloudUrlKey = 'boot_cloud_sync_url_v1';
  static const String _kPendingUnsyncedKey = 'boot_has_unsynced_v1';
  static const String defaultFirebaseUrl = 'https://taller-botas-default-rtdb.firebaseio.com';

  static Timer? _pollingTimer;
  static bool isSyncing = false;
  static String? currentError;
  static DateTime? lastSyncTime;

  // Concurrency and stale-read protection
  static Future<void> _opChain = Future.value();
  static int _localMutationVersion = 0;
  static DateTime? _lastLocalMutationAt;
  static bool _hasPendingUnsynced = false;

  static bool get hasPendingUnsynced => _hasPendingUnsynced;

  // Callback to notify UI when cloud data updates
  static final List<Function(List<BootModel>)> _listeners = [];

  static void addListener(Function(List<BootModel>) listener) {
    if (!_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  static void removeListener(Function(List<BootModel>) listener) {
    _listeners.remove(listener);
  }

  static void _notifyListeners(List<BootModel> models) {
    for (var l in List.of(_listeners)) {
      try {
        l(models);
      } catch (_) {}
    }
  }

  /// Marks synchronously that a local change happened so any in-flight pull is discarded.
  static void markLocalMutation() {
    _localMutationVersion++;
    _lastLocalMutationAt = DateTime.now();
    _hasPendingUnsynced = true;
    SharedPreferences.getInstance().then((prefs) {
      prefs.setBool(_kPendingUnsyncedKey, true);
    }).catchError((_) {});
  }

  // Get current cloud URL (defaults to defaultFirebaseUrl)
  static Future<String?> getCloudUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final custom = prefs.getString(_kCloudUrlKey);
    if (custom != null && custom.isNotEmpty) {
      return custom;
    }
    return defaultFirebaseUrl;
  }

  // Set current cloud URL
  static Future<bool> setCloudUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    var cleanUrl = url.trim();
    if (cleanUrl.endsWith('/')) {
      cleanUrl = cleanUrl.substring(0, cleanUrl.length - 1);
    }
    return await prefs.setString(_kCloudUrlKey, cleanUrl);
  }

  // Remove cloud URL (switch to local only)
  static Future<bool> removeCloudUrl() async {
    final prefs = await SharedPreferences.getInstance();
    stopPolling();
    return await prefs.remove(_kCloudUrlKey);
  }

  // Test connection to URL
  static Future<bool> testConnection(String url) async {
    try {
      var cleanUrl = url.trim();
      if (cleanUrl.endsWith('/')) {
        cleanUrl = cleanUrl.substring(0, cleanUrl.length - 1);
      }
      final endpoint = cleanUrl.endsWith('.json') ? cleanUrl : '$cleanUrl/test_connection.json';
      final res = await http.get(Uri.parse(endpoint)).timeout(const Duration(seconds: 5));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      return false;
    }
  }

  /// Enqueues a serialized push of the latest locally saved models.
  static Future<bool> enqueuePushLatest() {
    final completer = Completer<bool>();
    _opChain = _opChain.then((_) async {
      try {
        final latestModels = await StorageService.loadModels();
        final pushVersion = _localMutationVersion;
        final ok = await _pushModelsInternal(latestModels, pushVersion: pushVersion);
        if (!completer.isCompleted) completer.complete(ok);
      } catch (e) {
        if (!completer.isCompleted) completer.complete(false);
      }
    });
    return completer.future;
  }

  // Backwards-compatible wrapper
  static Future<bool> pushToCloud(List<BootModel> models) {
    markLocalMutation();
    return enqueuePushLatest();
  }

  static Future<bool> _pushModelsInternal(
    List<BootModel> models, {
    required int pushVersion,
  }) async {
    final url = await getCloudUrl();
    if (url == null || url.isEmpty) return false;

    try {
      isSyncing = true;
      final isDirectJson = url.endsWith('.json');
      final modelosEndpoint = isDirectJson ? url : '$url/modelos.json';
      final body = BootModel.encodeList(models);

      final res = await http.put(
        Uri.parse(modelosEndpoint),
        headers: {'Content-Type': 'application/json'},
        body: body,
      ).timeout(const Duration(seconds: 10));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        // Also persist montadas in a dedicated node so legacy clients cannot strip them
        if (!isDirectJson) {
          final montadasEndpoint = '$url/montadas.json';
          final montadasMap = <String, dynamic>{};
          for (var m in models) {
            montadasMap[m.id] = {
              'updated': true,
              'list': m.montadas.map((r) => r.toJson()).toList(),
            };
          }
          try {
            await http.put(
              Uri.parse(montadasEndpoint),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(montadasMap),
            ).timeout(const Duration(seconds: 10));
          } catch (_) {
            // Best-effort secondary sync; primary /modelos.json succeeded
          }
        }

        if (pushVersion == _localMutationVersion) {
          _hasPendingUnsynced = false;
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(_kPendingUnsyncedKey, false);
          } catch (_) {}
        }

        lastSyncTime = DateTime.now();
        currentError = null;
        return true;
      } else {
        currentError = 'Error servidor: ${res.statusCode}';
        return false;
      }
    } catch (e) {
      currentError = 'Error de red: $e';
      return false;
    } finally {
      isSyncing = false;
    }
  }

  // Pull models from cloud sequentially without overwriting pending local edits
  static Future<List<BootModel>?> pullFromCloud({bool isBackgroundPoll = false}) {
    if (isBackgroundPoll) {
      if (_lastLocalMutationAt != null &&
          DateTime.now().difference(_lastLocalMutationAt!) < const Duration(seconds: 5)) {
        return Future.value(null);
      }
    }

    final completer = Completer<List<BootModel>?>();
    _opChain = _opChain.then((_) async {
      try {
        final res = await _pullInternal();
        if (!completer.isCompleted) completer.complete(res);
      } catch (e) {
        if (!completer.isCompleted) completer.complete(null);
      }
    });
    return completer.future;
  }

  static Future<List<BootModel>?> _pullInternal() async {
    final url = await getCloudUrl();
    if (url == null || url.isEmpty) return null;

    try {
      // Check persisted unsynced flag too (e.g. app reopened after offline edits)
      final prefs = await SharedPreferences.getInstance();
      final persistedUnsynced = prefs.getBool(_kPendingUnsyncedKey) ?? false;
      if (_hasPendingUnsynced || persistedUnsynced) {
        _hasPendingUnsynced = true;
        final local = await StorageService.loadModels();
        final pushVersion = _localMutationVersion;
        final pushed = await _pushModelsInternal(local, pushVersion: pushVersion);
        if (!pushed) {
          // Still offline or failed; keep local edits safe and do NOT pull stale server data
          return local;
        }
      }

      isSyncing = true;
      final startVersion = _localMutationVersion;
      final isDirectJson = url.endsWith('.json');
      final modelosEndpoint = isDirectJson ? url : '$url/modelos.json';

      final futures = <Future<http.Response>>[
        http.get(Uri.parse(modelosEndpoint)).timeout(const Duration(seconds: 10)),
      ];
      if (!isDirectJson) {
        futures.add(
          http
              .get(Uri.parse('$url/montadas.json'))
              .timeout(const Duration(seconds: 10))
              .catchError((_) => http.Response('null', 200)),
        );
      }

      final responses = await Future.wait(futures);
      final res = responses[0];
      final montadasRes = responses.length > 1 ? responses[1] : null;

      // If a local edit occurred while HTTP GET was in flight, discard this pull!
      if (startVersion != _localMutationVersion || _hasPendingUnsynced) {
        return null;
      }

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final bodyStr = res.body.trim();
        if (bodyStr.isEmpty || bodyStr == 'null') {
          final local = await StorageService.loadModels();
          if (local.isNotEmpty) {
            await _pushModelsInternal(local, pushVersion: _localMutationVersion);
          }
          lastSyncTime = DateTime.now();
          currentError = null;
          return local;
        }

        List<BootModel> remoteModels;
        try {
          final decoded = jsonDecode(bodyStr);
          remoteModels = <BootModel>[];
          if (decoded is List) {
            for (var item in decoded) {
              if (item is Map) {
                remoteModels.add(BootModel.fromJson(Map<String, dynamic>.from(item)));
              }
            }
          } else if (decoded is Map) {
            for (var item in decoded.values) {
              if (item is Map) {
                remoteModels.add(BootModel.fromJson(Map<String, dynamic>.from(item)));
              }
            }
          }
        } catch (e) {
          // Never overwrite local data if JSON parsing failed
          currentError = 'Error al leer datos de la nube';
          return null;
        }

        // Merge protected montadas from /montadas.json if available
        if (montadasRes != null && montadasRes.statusCode >= 200 && montadasRes.statusCode < 300) {
          final mStr = montadasRes.body.trim();
          if (mStr.isNotEmpty && mStr != 'null') {
            try {
              final mDecoded = jsonDecode(mStr);
              if (mDecoded is Map) {
                for (var model in remoteModels) {
                  final entry = mDecoded[model.id];
                  if (entry is Map && entry['updated'] == true) {
                    final rawList = entry['list'];
                    final parsed = <MontadaRecord>[];
                    if (rawList is List) {
                      for (var r in rawList) {
                        if (r is Map) {
                          parsed.add(MontadaRecord.fromJson(Map<String, dynamic>.from(r)));
                        }
                      }
                    } else if (rawList is Map) {
                      for (var r in rawList.values) {
                        if (r is Map) {
                          parsed.add(MontadaRecord.fromJson(Map<String, dynamic>.from(r)));
                        }
                      }
                    }
                    model.montadas = parsed;
                  }
                }
              }
            } catch (_) {}
          }
        }

        // Re-check mutation version before overwriting local storage
        if (startVersion != _localMutationVersion || _hasPendingUnsynced) {
          return null;
        }

        // IMPORTANT: syncToCloud MUST be false when saving pulled data!
        await StorageService.saveModels(remoteModels, syncToCloud: false);
        lastSyncTime = DateTime.now();
        currentError = null;
        _notifyListeners(remoteModels);
        return remoteModels;
      } else {
        currentError = 'Error HTTP: ${res.statusCode}';
        return null;
      }
    } catch (e) {
      currentError = 'Sin conexión: $e';
      return null;
    } finally {
      isSyncing = false;
    }
  }

  // Synchronize: push pending or pull latest
  static Future<void> syncNow() async {
    final cloudModels = await pullFromCloud();
    if (cloudModels == null) {
      final local = await StorageService.loadModels();
      if (local.isNotEmpty) {
        markLocalMutation();
        await enqueuePushLatest();
      }
    }
  }

  // Start background polling (every 6 seconds) for real-time multi-device sync
  static void startPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      final url = await getCloudUrl();
      if (url != null && url.isNotEmpty && !isSyncing) {
        await pullFromCloud(isBackgroundPoll: true);
      }
    });
  }

  static void stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }
}
