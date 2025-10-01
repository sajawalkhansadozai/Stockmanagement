// ===============================
// File: lib/models_storage.dart (CLOUD-ONLY)
// No SharedPreferences — app reads/writes from Firestore only.
// Local APIs are kept as no-ops for compatibility with existing code.
// ===============================

class Record {
  /// Local view model used across UI (Products/Reports, etc.)
  /// In Firestore, `quantity` might be stored as text; here we keep it numeric.
  final String id; // Firestore doc id (or any unique id if needed)
  final String warehouseNo;
  final String itemName;
  final double quantity; // numeric for aggregation
  final String stockBroughtBy;
  final String slipSignatureBy;
  final String dateISO; // yyyy-MM-dd
  final String timestampLocal; // display-only

  const Record({
    required this.id,
    required this.warehouseNo,
    required this.itemName,
    required this.quantity,
    required this.stockBroughtBy,
    required this.slipSignatureBy,
    required this.dateISO,
    required this.timestampLocal,
  });

  /// Tolerant factory (kept for compatibility if you ever map from a Map)
  factory Record.fromMap(Map<String, dynamic> m) {
    double q = 0.0;
    final rawQ = m['quantity'];
    if (rawQ is num) {
      q = rawQ.toDouble();
    } else if (rawQ is String) {
      final strict = double.tryParse(rawQ);
      if (strict != null) {
        q = strict;
      } else {
        final match = RegExp(r'[-+]?\d*\.?\d+').firstMatch(rawQ);
        q = match != null ? (double.tryParse(match.group(0)!) ?? 0.0) : 0.0;
      }
    }

    return Record(
      id: (m['id'] ?? '').toString(),
      warehouseNo: (m['warehouseNo'] ?? '').toString(),
      itemName: (m['itemName'] ?? '').toString(),
      quantity: q,
      stockBroughtBy: (m['stockBroughtBy'] ?? '').toString(),
      slipSignatureBy: (m['slipSignatureBy'] ?? '').toString(),
      dateISO: (m['dateISO'] ?? '').toString(),
      timestampLocal: (m['timestampLocal'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'warehouseNo': warehouseNo,
    'itemName': itemName,
    'quantity': quantity,
    'stockBroughtBy': stockBroughtBy,
    'slipSignatureBy': slipSignatureBy,
    'dateISO': dateISO,
    'timestampLocal': timestampLocal,
  };

  Record copyWith({
    String? id,
    String? warehouseNo,
    String? itemName,
    double? quantity,
    String? stockBroughtBy,
    String? slipSignatureBy,
    String? dateISO,
    String? timestampLocal,
  }) {
    return Record(
      id: id ?? this.id,
      warehouseNo: warehouseNo ?? this.warehouseNo,
      itemName: itemName ?? this.itemName,
      quantity: quantity ?? this.quantity,
      stockBroughtBy: stockBroughtBy ?? this.stockBroughtBy,
      slipSignatureBy: slipSignatureBy ?? this.slipSignatureBy,
      dateISO: dateISO ?? this.dateISO,
      timestampLocal: timestampLocal ?? this.timestampLocal,
    );
  }
}

class LoadedData {
  final List<Record> records; // kept for API compatibility (empty)
  final List<String> itemHistory; // kept for API compatibility (empty)
  final List<String> warehouses; // legacy/local only (empty)

  LoadedData(this.records, this.itemHistory, this.warehouses);
}

/// Cloud-only storage facade (no local persistence).
class StorageService {
  /// No-op: we don’t keep local warehouses anymore.
  Future<void> nukeLocalWarehousesOnce() async {}

  /// No-op: nothing to clear locally.
  Future<void> clearAllLocalData() async {}

  /// Returns empty lists so the app uses Firestore for everything.
  Future<LoadedData> loadAll() async => LoadedData([], [], []);

  /// No-op: nothing is saved locally.
  Future<void> saveAll({
    required List<Record> records,
    required List<String> itemHistory,
    required List<String> warehouses,
  }) async {}
}