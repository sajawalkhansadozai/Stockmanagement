// ===============================
// File: lib/main.dart (FINAL)
// ===============================
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher_string.dart';

// Firebase
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'firebase_options.dart';

import 'models_storage.dart';
import 'entry_screen.dart';
import 'reports_warehouses.dart';
import 'products_screen.dart';
import 'warehouses_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const WarehouseApp());
}

class WarehouseApp extends StatelessWidget {
  const WarehouseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Warehouse Inventory',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme:
            ColorScheme.fromSeed(
              seedColor: const Color(0xFF1565C0),
              brightness: Brightness.light,
            ).copyWith(
              primary: const Color(0xFF1565C0),
              secondary: const Color(0xFF0D47A1),
              surface: Colors.white,
              onSurface: const Color(0xFF1A1A1A),
              surfaceVariant: const Color(0xFFF8FAFC),
              outline: const Color(0xFFE2E8F0),
            ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

/// Lightweight holder to keep (id,name) for Firestore warehouses
class _WarehouseDoc {
  final String id;
  final String name;
  _WarehouseDoc(this.id, this.name);
}

class _HomePageState extends State<HomePage> {
  /// 0 = Entry, 1 = Products, 2 = Reports, 3 = Warehouses
  int _tab = 0;

  final storage = StorageService();

  List<Record> records = [];
  List<String> itemHistory = [];

  /// Names passed to screens (cloud-driven)
  List<String> warehouses = [];

  /// Internal list with ids for delete checks / fast lookup
  List<_WarehouseDoc> _warehouseDocs = [];

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _whListener;

  String? filterWarehouse; // for Reports tab

  @override
  void initState() {
    super.initState();
    _loadAll();
    _listenWarehouses(); // live updates from Firestore (no dummy data)
  }

  @override
  void dispose() {
    _whListener?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    final loaded = await storage.loadAll();
    setState(() {
      records = loaded.records;
      itemHistory = loaded.itemHistory;
      // warehouses now come only from Firestore stream
    });
  }

  /// Live listener for /warehouses (keeps both names and ids)
  void _listenWarehouses() {
    _whListener = FirebaseFirestore.instance
        .collection('warehouses')
        .orderBy('name')
        .snapshots(includeMetadataChanges: true)
        .listen(
          (qs) {
            final docs = <_WarehouseDoc>[];
            final names = <String>[];
            for (final d in qs.docs) {
              final name = (d.data()['name'] ?? '').toString().trim();
              if (name.isNotEmpty) {
                docs.add(_WarehouseDoc(d.id, name));
                names.add(name);
              }
            }
            setState(() {
              _warehouseDocs = docs;
              warehouses = names;
            });
          },
          onError: (_) {
            // keep UI usable even if the listener errors
          },
        );
  }

  Future<void> _persist() async {
    await storage.saveAll(
      records: records,
      itemHistory: itemHistory,
      warehouses: warehouses, // legacy-only; not used to render
    );
  }

  void _addRecord(Record r) {
    setState(() {
      records = [r, ...records];
      if (!itemHistory.contains(r.itemName)) itemHistory.add(r.itemName);
    });
    _persist();
    _showSnack('Record saved successfully', isSuccess: true);
  }

  Future<void> _addWarehouse(String name) async {
    final n = name.trim();
    if (n.isEmpty) return;

    // Prevent duplicate by display name
    if (warehouses.contains(n)) {
      _showSnack('Warehouse already exists', isError: true);
      return;
    }

    try {
      await FirebaseFirestore.instance.collection('warehouses').add({
        'name': n,
        'createdAt': FieldValue.serverTimestamp(),
      });
      _showSnack('Warehouse added', isSuccess: true);
    } catch (e) {
      _showSnack('Failed to add warehouse: $e', isError: true);
    }
  }

  Future<void> _removeWarehouse(String name) async {
    final n = name.trim();
    if (n.isEmpty) return;

    try {
      // Find the warehouse doc by name (from our cached list first)
      String warehouseId = _warehouseDocs
          .firstWhere((w) => w.name == n, orElse: () => _WarehouseDoc('', ''))
          .id;

      if (warehouseId.isEmpty) {
        // Fallback query if not in cache
        final whSnap = await FirebaseFirestore.instance
            .collection('warehouses')
            .where('name', isEqualTo: n)
            .limit(1)
            .get();
        if (whSnap.docs.isEmpty) {
          _showSnack('Warehouse not found in cloud', isError: true);
          return;
        }
        warehouseId = whSnap.docs.first.id;
      }

      // Block deletion if any products exist under warehouses/{id}/products
      final hasProducts = await FirebaseFirestore.instance
          .collection('warehouses')
          .doc(warehouseId)
          .collection('products')
          .limit(1)
          .get();

      if (hasProducts.docs.isNotEmpty) {
        _showSnack(
          'Cannot delete: warehouse has existing products',
          isError: true,
        );
        return;
      }

      await FirebaseFirestore.instance
          .collection('warehouses')
          .doc(warehouseId)
          .delete();

      _showSnack('Warehouse removed', isSuccess: true);
    } catch (e) {
      _showSnack('Failed to remove warehouse: $e', isError: true);
    }
  }

  // (Kept for ReportScreen’s web export/share callbacks.)
  String _generateReportText({String? onlyWarehouse}) {
    final list = (onlyWarehouse == null || onlyWarehouse.isEmpty)
        ? records
        : records.where((r) => r.warehouseNo == onlyWarehouse).toList();

    final filterLabel = (onlyWarehouse == null || onlyWarehouse.isEmpty)
        ? 'All Warehouses'
        : onlyWarehouse;

    final b = StringBuffer()
      ..writeln('WAREHOUSE INVENTORY REPORT')
      ..writeln('Generated: ${DateTime.now()}')
      ..writeln('Filter: $filterLabel')
      ..writeln('Total Records: ${list.length}')
      ..writeln('\n${'='.padRight(80, '=')}\n');

    for (var i = 0; i < list.length; i++) {
      final r = list[i];
      b
        ..writeln('RECORD ${i + 1}')
        ..writeln('Warehouse: ${r.warehouseNo}')
        ..writeln('Item: ${r.itemName}')
        ..writeln('Quantity: ${r.quantity}')
        ..writeln('Brought By: ${r.stockBroughtBy}')
        ..writeln('Signature: ${r.slipSignatureBy}')
        ..writeln('Date: ${r.dateISO}')
        ..writeln('Entry Time: ${r.timestampLocal}')
        ..writeln('-'.padRight(40, '-'));
    }
    return b.toString();
  }

  Future<void> _exportTextReport() async {
    final content = _generateReportText(onlyWarehouse: filterWarehouse);

    if (kIsWeb) {
      // Show copyable dialog on web
      // ignore: use_build_context_synchronously
      await showDialog<void>(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            title: const Text('Report (copy to share/download)'),
            content: SizedBox(width: 600, child: SelectableText(content)),
            actions: [
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: content));
                  Navigator.of(ctx).pop();
                  _showSnack('Report copied to clipboard', isSuccess: true);
                },
                child: const Text('Copy'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      );
    } else {
      // Fallback: open share sheet with text
      await launchUrlString('sms:?body=${Uri.encodeComponent(content)}');
    }
  }

  Future<void> _shareWhatsApp() async {
    final content = _generateReportText(onlyWarehouse: filterWarehouse);
    final url = 'https://wa.me/?text=${Uri.encodeComponent(content)}';
    await launchUrlString(url, mode: LaunchMode.externalApplication);
  }

  void _showSnack(String msg, {bool isSuccess = false, bool isError = false}) {
    if (!mounted) return;

    Color backgroundColor;
    IconData icon;

    if (isSuccess) {
      backgroundColor = const Color(0xFF10B981);
      icon = Icons.check_circle_rounded;
    } else if (isError) {
      backgroundColor = const Color(0xFFEF4444);
      icon = Icons.error_rounded;
    } else {
      backgroundColor = const Color(0xFF374151);
      icon = Icons.info_rounded;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                msg,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: backgroundColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Widget _navIcon(IconData icon, bool active) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF1565C0) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        color: active ? Colors.white : const Color(0xFF6B7280),
        size: 24,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      EntryScreen(
        warehouses: warehouses, // names only for UI dropdown
        itemHistory: itemHistory,
        onSubmit: _addRecord,

        // ⬇️ IMPORTANT: fast resolver (name -> docId) for EntryScreen writes
        resolveWarehouseId: (name) {
          try {
            return _warehouseDocs.firstWhere((w) => w.name == name).id;
          } catch (_) {
            return null; // EntryScreen will fallback to Firestore query
          }
        },
      ),
      ProductsScreen(records: records),
      ReportScreen(
        records: records,
        warehouses: warehouses,
        filterWarehouse: filterWarehouse,
        onFilterChanged: (w) => setState(
          () => filterWarehouse = (w == null || w.isEmpty) ? null : w,
        ),
        onExportPressed: _exportTextReport,
        onSharePressed: _shareWhatsApp,
      ),
      WarehousesScreen(
        warehouses: warehouses,
        records: records,
        onAddWarehouse: _addWarehouse,
        onRemoveWarehouse: _removeWarehouse,
      ),
    ];

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF1565C0),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.warehouse_rounded,
                color: Colors.white,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            const Text('Warehouse Inventory'),
          ],
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.black.withOpacity(0.1),
        elevation: 1,
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: Container(key: ValueKey(_tab), child: pages[_tab]),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 20,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          backgroundColor: Colors.white,
          indicatorColor: const Color(0xFF1565C0).withOpacity(0.1),
          elevation: 0,
          height: 80,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: [
            NavigationDestination(
              icon: _navIcon(Icons.add_box_rounded, _tab == 0),
              label: 'Add Entry',
            ),
            NavigationDestination(
              icon: _navIcon(Icons.inventory_2_rounded, _tab == 1),
              label: 'Products',
            ),
            NavigationDestination(
              icon: _navIcon(Icons.analytics_rounded, _tab == 2),
              label: 'Reports',
            ),
            NavigationDestination(
              icon: _navIcon(Icons.business_rounded, _tab == 3),
              label: 'Warehouses',
            ),
          ],
        ),
      ),
    );
  }
}
