import 'dart:convert';

const List<String> kBootComponents = [
  'Chinela y talón',
  'Tubos',
  'Forro',
  'Etiqueta',
  'Ormas',
  'Cartón',
  'Planta',
  'Contra fuerte',
  'Rif',
  'Suela',
  'Tacón',
  'Espinazo',
];

class MontadaItem {
  final double size;
  final int quantity;

  MontadaItem({
    required this.size,
    required this.quantity,
  });

  String get formattedSizeWithHalf {
    if (size % 1 == 0) {
      return size.toInt().toString();
    } else {
      return '${size.toInt()} ½';
    }
  }

  Map<String, dynamic> toJson() => {
        'size': size,
        'quantity': quantity,
      };

  factory MontadaItem.fromJson(Map<String, dynamic> json) {
    return MontadaItem(
      size: (json['size'] as num).toDouble(),
      quantity: (json['quantity'] as num).toInt(),
    );
  }
}

class MontadaRecord {
  final String id;
  int number;
  final DateTime createdAt;
  final List<MontadaItem> items;
  bool returned;

  MontadaRecord({
    required this.id,
    required this.number,
    required this.createdAt,
    required this.items,
    this.returned = false,
  });

  int get totalPairs {
    int sum = 0;
    for (var item in items) {
      sum += item.quantity;
    }
    return sum;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'number': number,
        'createdAt': createdAt.toIso8601String(),
        'items': items.map((i) => i.toJson()).toList(),
        'returned': returned,
      };

  factory MontadaRecord.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final parsedItems = <MontadaItem>[];
    if (rawItems is List) {
      for (var item in rawItems) {
        if (item is Map) {
          parsedItems.add(MontadaItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    } else if (rawItems is Map) {
      for (var item in rawItems.values) {
        if (item is Map) {
          parsedItems.add(MontadaItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return MontadaRecord(
      id: (json['id'] ?? '').toString(),
      number: (json['number'] as num?)?.toInt() ?? 1,
      createdAt: json['createdAt'] != null
          ? DateTime.tryParse(json['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      items: parsedItems,
      returned: json['returned'] == true,
    );
  }
}

class BootSizeRow {
  final double size; // e.g. 26.5 or 5.0
  final int quantity; // e.g. 10 pairs
  // Maps component name -> pieces completed (0 to quantity)
  final Map<String, int> progress;

  BootSizeRow({
    required this.size,
    required this.quantity,
    Map<String, int>? progress,
  }) : progress = progress != null
            ? ({for (var c in kBootComponents) c: progress[c] ?? 0})
            : {for (var c in kBootComponents) c: 0};

  String get formattedSize {
    if (size % 1 == 0) {
      return size.toInt().toString();
    } else {
      final whole = size.toInt();
      return '$whole.5'; // e.g. 26.5
    }
  }

  String get formattedSizeWithHalf {
    if (size % 1 == 0) {
      return size.toInt().toString();
    } else {
      final whole = size.toInt();
      return '$whole ½'; // e.g. 26 ½
    }
  }

  int getCompleted(String component) => progress[component] ?? 0;

  bool isComplete(String component) => getCompleted(component) >= quantity && quantity > 0;

  bool isPartial(String component) {
    final count = getCompleted(component);
    return count > 0 && count < quantity;
  }

  bool isZero(String component) => getCompleted(component) == 0;

  void setCompleted(String component, int count) {
    if (count < 0) count = 0;
    if (count > quantity) count = quantity;
    progress[component] = count;
  }

  void markComponentAll(String component) {
    progress[component] = quantity;
  }

  void markComponentZero(String component) {
    progress[component] = 0;
  }

  void markAllComponentsComplete() {
    for (var c in kBootComponents) {
      progress[c] = quantity;
    }
  }

  void resetAllComponents() {
    for (var c in kBootComponents) {
      progress[c] = 0;
    }
  }

  int get rowTotalPieces => quantity * kBootComponents.length;

  int get rowCompletedPieces {
    int total = 0;
    for (var c in kBootComponents) {
      total += getCompleted(c);
    }
    return total;
  }

  double get rowProgressPercentage {
    if (rowTotalPieces == 0) return 0.0;
    return (rowCompletedPieces / rowTotalPieces).clamp(0.0, 1.0);
  }

  bool get isRowFullyCompleted => rowCompletedPieces >= rowTotalPieces && rowTotalPieces > 0;

  Map<String, dynamic> toJson() => {
        'size': size,
        'quantity': quantity,
        'progress': progress,
      };

  factory BootSizeRow.fromJson(Map<String, dynamic> json) {
    final pMap = <String, int>{};
    if (json['progress'] != null) {
      final rawP = json['progress'] as Map<String, dynamic>;
      for (var entry in rawP.entries) {
        pMap[entry.key] = (entry.value as num).toInt();
      }
    }
    for (var c in kBootComponents) {
      pMap.putIfAbsent(c, () => 0);
    }
    return BootSizeRow(
      size: (json['size'] as num).toDouble(),
      quantity: (json['quantity'] as num).toInt(),
      progress: pMap,
    );
  }

  BootSizeRow copyWith({
    double? size,
    int? quantity,
    Map<String, int>? progress,
  }) {
    return BootSizeRow(
      size: size ?? this.size,
      quantity: quantity ?? this.quantity,
      progress: progress != null ? Map<String, int>.from(progress) : Map<String, int>.from(this.progress),
    );
  }
}

class BootModel {
  final String id;
  String name;
  String gender; // 'Hombre' or 'Mujer'
  DateTime createdAt;
  List<BootSizeRow> rows;
  List<MontadaRecord> montadas;

  BootModel({
    required this.id,
    required this.name,
    required this.gender,
    required this.createdAt,
    required this.rows,
    List<MontadaRecord>? montadas,
  }) : montadas = montadas ?? [];

  int get totalPieces {
    int total = 0;
    for (var r in rows) {
      total += r.rowTotalPieces;
    }
    return total;
  }

  int get totalPairs {
    int pairs = 0;
    for (var r in rows) {
      pairs += r.quantity;
    }
    return pairs;
  }

  int get completedPieces {
    int comp = 0;
    for (var r in rows) {
      comp += r.rowCompletedPieces;
    }
    return comp;
  }

  double get progressPercentage {
    if (totalPieces == 0) return 0.0;
    return (completedPieces / totalPieces).clamp(0.0, 1.0);
  }

  int get progressPercentInt => (progressPercentage * 100).round();

  bool get isFullyCompleted => completedPieces >= totalPieces && totalPieces > 0;

  void markColumnComplete(String component) {
    for (var r in rows) {
      r.markComponentAll(component);
    }
  }

  void resetColumn(String component) {
    for (var r in rows) {
      r.markComponentZero(component);
    }
  }

  int getColumnCompletedPieces(String component) {
    int sum = 0;
    for (var r in rows) {
      sum += r.getCompleted(component);
    }
    return sum;
  }

  int getColumnTotalPieces(String component) {
    int sum = 0;
    for (var r in rows) {
      sum += r.quantity;
    }
    return sum;
  }

  int getMountedForSize(double size) {
    int sum = 0;
    for (var m in montadas) {
      for (var item in m.items) {
        if ((item.size - size).abs() < 0.01) {
          sum += item.quantity;
        }
      }
    }
    return sum;
  }

  int getPendingOrmaToMountForRow(BootSizeRow row) {
    final ormas = row.getCompleted('Ormas');
    final alreadyMounted = getMountedForSize(row.size);
    return (ormas - alreadyMounted).clamp(0, row.quantity);
  }

  int getRemainingUnmountedForRow(BootSizeRow row) {
    final alreadyMounted = getMountedForSize(row.size);
    return (row.quantity - alreadyMounted).clamp(0, row.quantity);
  }

  int get totalMountedPairs {
    int sum = 0;
    for (var r in rows) {
      sum += getMountedForSize(r.size).clamp(0, r.quantity);
    }
    return sum;
  }

  int get totalReadyToMountWithOrma {
    int sum = 0;
    for (var r in rows) {
      sum += getPendingOrmaToMountForRow(r);
    }
    return sum;
  }

  int get nextMontadaNumber {
    if (montadas.isEmpty) return 1;
    int maxNum = 0;
    for (var m in montadas) {
      if (m.number > maxNum) maxNum = m.number;
    }
    return maxNum + 1;
  }

  void renumberMontadas() {
    for (int i = 0; i < montadas.length; i++) {
      montadas[i].number = i + 1;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'gender': gender,
        'createdAt': createdAt.toIso8601String(),
        'rows': rows.map((r) => r.toJson()).toList(),
        'montadas': montadas.map((m) => m.toJson()).toList(),
      };

  factory BootModel.fromJson(Map<String, dynamic> json) {
    final rawRows = json['rows'];
    final parsedRows = <BootSizeRow>[];
    if (rawRows is List) {
      for (var r in rawRows) {
        if (r is Map) {
          parsedRows.add(BootSizeRow.fromJson(Map<String, dynamic>.from(r)));
        }
      }
    }

    final rawMontadas = json['montadas'];
    final parsedMontadas = <MontadaRecord>[];
    if (rawMontadas is List) {
      for (var m in rawMontadas) {
        if (m is Map) {
          parsedMontadas.add(MontadaRecord.fromJson(Map<String, dynamic>.from(m)));
        }
      }
    } else if (rawMontadas is Map) {
      for (var m in rawMontadas.values) {
        if (m is Map) {
          parsedMontadas.add(MontadaRecord.fromJson(Map<String, dynamic>.from(m)));
        }
      }
    }

    return BootModel(
      id: json['id'] as String,
      name: json['name'] as String,
      gender: json['gender'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      rows: parsedRows,
      montadas: parsedMontadas,
    );
  }

  static String encodeList(List<BootModel> models) =>
      jsonEncode(models.map((m) => m.toJson()).toList());

  static List<BootModel> decodeList(String jsonString) {
    if (jsonString.trim().isEmpty) return [];
    final list = jsonDecode(jsonString) as List<dynamic>;
    return list.map((m) => BootModel.fromJson(m as Map<String, dynamic>)).toList();
  }
}
