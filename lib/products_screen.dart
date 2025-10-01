// ===============================
// File: lib/products_screen.dart
// Enhanced UI with improved mobile design
// ===============================

import 'dart:async';
import 'package:flutter/material.dart';
import 'models_storage.dart';

// Firebase
import 'package:cloud_firestore/cloud_firestore.dart';

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key, required this.records});

  final List<Record> records;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen>
    with TickerProviderStateMixin {
  String _query = '';
  int _sortColumnIndex = 0;
  bool _sortAscending = true;
  bool _showDetailedView = false;

  bool _loadingCloud = false;
  List<Record> _cloudRecords = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _prodListener;
  bool _listeningWithoutOrder = false;

  late List<_ProductRow> _rows;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late AnimationController _refreshController;

  @override
  void initState() {
    super.initState();
    _rows = _aggregate(_baseRecords);
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );
    _refreshController = AnimationController(
      duration: const Duration(milliseconds: 1000),
      vsync: this,
    );
    _animationController.forward();

    _attachListener(withOrder: true);
    _loadCloud();
  }

  @override
  void dispose() {
    _animationController.dispose();
    _refreshController.dispose();
    _prodListener?.cancel();
    super.dispose();
  }

  List<Record> get _baseRecords =>
      _cloudRecords.isNotEmpty ? _cloudRecords : widget.records;

  Query<Map<String, dynamic>> _productsQuery({required bool withOrder}) {
    final base = FirebaseFirestore.instance.collectionGroup('products');
    return withOrder ? base.orderBy('createdAt', descending: true) : base;
  }

  void _attachListener({required bool withOrder}) {
    _prodListener?.cancel();
    _listeningWithoutOrder = !withOrder;

    _prodListener = _productsQuery(withOrder: withOrder).snapshots().listen(
      (qs) {
        final list = qs.docs.map(_docToRecord).toList();
        if (!mounted) return;
        setState(() {
          _cloudRecords = list;
          _rows = _aggregate(_baseRecords);
        });
      },
      onError: (e) async {
        if (withOrder) {
          try {
            _prodListener?.cancel();
          } catch (_) {}
          _attachListener(withOrder: false);
        }
      },
    );
  }

  Future<void> _loadCloud() async {
    setState(() => _loadingCloud = true);
    _refreshController.repeat();
    try {
      QuerySnapshot<Map<String, dynamic>> qs;
      try {
        qs = await _productsQuery(withOrder: true).get();
      } on FirebaseException catch (_) {
        qs = await _productsQuery(withOrder: false).get();
        if (!_listeningWithoutOrder) {
          _attachListener(withOrder: false);
        }
      }

      final list = qs.docs.map(_docToRecord).toList();
      if (!mounted) return;
      setState(() {
        _cloudRecords = list;
        _rows = _aggregate(_baseRecords);
      });
    } catch (_) {
    } finally {
      _refreshController.stop();
      _refreshController.reset();
      if (mounted) setState(() => _loadingCloud = false);
    }
  }

  Record _docToRecord(QueryDocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();

    double qNum;
    final qn = m['quantityNum'];
    if (qn is num) {
      qNum = qn.toDouble();
    } else {
      final qRaw = (m['quantity'] ?? '').toString();
      qNum = _toDoubleFlexible(qRaw);
    }

    return Record(
      id: d.id,
      warehouseNo: (m['warehouseName'] ?? '').toString(),
      itemName: (m['itemName'] ?? '').toString(),
      quantity: qNum,
      stockBroughtBy: (m['stockBroughtBy'] ?? '').toString(),
      slipSignatureBy: (m['slipSignatureBy'] ?? '').toString(),
      dateISO: (m['dateISO'] ?? '').toString(),
      timestampLocal: (m['timestampLocal'] ?? '').toString(),
    );
  }

  double _toDoubleFlexible(String s) {
    final strict = double.tryParse(s);
    if (strict != null) return strict;

    final match = RegExp(r'[-+]?\d*\.?\d+').firstMatch(s);
    if (match != null) {
      final val = double.tryParse(match.group(0)!);
      if (val != null) return val;
    }
    return 0.0;
  }

  @override
  void didUpdateWidget(covariant ProductsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.records != widget.records && _cloudRecords.isEmpty) {
      setState(() => _rows = _aggregate(widget.records));
    }
  }

  List<_ProductRow> _aggregate(List<Record> records) {
    final map = <String, _ProductRow>{};

    for (final r in records) {
      final key = r.itemName.trim().isEmpty
          ? '(Unnamed Item)'
          : r.itemName.trim();

      final existing = map[key];
      final parsedDate = _tryParseDate(r.dateISO);

      if (existing == null) {
        map[key] = _ProductRow(
          name: key,
          totalQty: r.quantity,
          entries: 1,
          warehouses: {r.warehouseNo},
          lastDate: parsedDate,
          lastDateRaw: r.dateISO,
          allEntries: [r],
        );
      } else {
        existing
          ..totalQty += r.quantity
          ..entries += 1
          ..warehouses.add(r.warehouseNo)
          ..allEntries.add(r);

        final current = existing.lastDate;
        if (parsedDate != null &&
            (current == null || parsedDate.isAfter(current))) {
          existing
            ..lastDate = parsedDate
            ..lastDateRaw = r.dateISO;
        }
      }
    }

    return map.values.toList();
  }

  DateTime? _tryParseDate(String s) {
    try {
      if (s.trim().isEmpty) return null;
      return DateTime.parse(s);
    } catch (_) {
      return null;
    }
  }

  List<_ProductRow> get _filtered {
    final rowsBase = _rows;
    if (_query.isEmpty) return _sorted(List.of(rowsBase));
    final q = _query.toLowerCase();
    final filtered = rowsBase
        .where(
          (r) =>
              r.name.toLowerCase().contains(q) ||
              r.allEntries.any(
                (entry) =>
                    entry.stockBroughtBy.toLowerCase().contains(q) ||
                    entry.slipSignatureBy.toLowerCase().contains(q) ||
                    entry.warehouseNo.toLowerCase().contains(q),
              ),
        )
        .toList();
    return _sorted(filtered);
  }

  List<_ProductRow> _sorted(List<_ProductRow> input) {
    input.sort((a, b) {
      int cmp;
      switch (_sortColumnIndex) {
        case 1:
          cmp = a.totalQty.compareTo(b.totalQty);
          break;
        case 2:
          cmp = a.entries.compareTo(b.entries);
          break;
        case 3:
          final ad = a.lastDate;
          final bd = b.lastDate;
          if (ad == null && bd == null) {
            cmp = 0;
          } else if (ad == null) {
            cmp = -1;
          } else if (bd == null) {
            cmp = 1;
          } else {
            cmp = ad.compareTo(bd);
          }
          break;
        default:
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
      return _sortAscending ? cmp : -cmp;
    });
    return input;
  }

  void _onSort(int columnIndex, bool ascending) {
    setState(() {
      _sortColumnIndex = columnIndex;
      _sortAscending = ascending;
    });
  }

  void _showProductDetails(BuildContext context, _ProductRow product) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ProductDetailSheet(product: product),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final rows = _filtered;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    return FadeTransition(
      opacity: _fadeAnimation,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Enhanced Header
            Container(
              padding: EdgeInsets.fromLTRB(
                isMobile ? 16 : 24,
                isMobile ? 16 : 24,
                isMobile ? 16 : 24,
                isMobile ? 12 : 16,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    colorScheme.primaryContainer.withOpacity(0.3),
                    colorScheme.surface,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: colorScheme.primary.withOpacity(0.1),
                    offset: const Offset(0, 2),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(isMobile ? 10 : 12),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              colorScheme.primary,
                              colorScheme.primary.withOpacity(0.8),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.primary.withOpacity(0.3),
                              offset: const Offset(0, 4),
                              blurRadius: 8,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.inventory_2_rounded,
                          color: colorScheme.onPrimary,
                          size: isMobile ? 24 : 28,
                        ),
                      ),
                      SizedBox(width: isMobile ? 12 : 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Product Inventory',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                                fontSize: isMobile ? 20 : 24,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Track and manage your stock',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: isMobile ? 12 : 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Refresh Button
                      Container(
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: IconButton(
                          tooltip: 'Refresh',
                          onPressed: _loadingCloud ? null : _loadCloud,
                          icon: RotationTransition(
                            turns: _refreshController,
                            child: Icon(
                              Icons.refresh_rounded,
                              color: _loadingCloud
                                  ? colorScheme.onSurfaceVariant
                                  : colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: isMobile ? 16 : 24),
                  // Search and Controls
                  if (isMobile) ...[
                    _buildMobileControls(colorScheme, theme, rows),
                  ] else ...[
                    _buildDesktopControls(colorScheme, theme, rows),
                  ],
                ],
              ),
            ),

            // Data Section
            Expanded(
              child: Container(
                margin: EdgeInsets.all(isMobile ? 12 : 24),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withOpacity(0.5),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.shadow.withOpacity(0.1),
                      offset: const Offset(0, 4),
                      blurRadius: 24,
                      spreadRadius: -4,
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: rows.isEmpty
                      ? const _EmptyState()
                      : _showDetailedView
                      ? _buildDetailedView(rows, theme, colorScheme)
                      : _buildSummaryView(rows, theme, colorScheme),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileControls(
    ColorScheme colorScheme,
    ThemeData theme,
    List<_ProductRow> rows,
  ) {
    return Column(
      children: [
        // Search Bar
        Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.outlineVariant),
            boxShadow: [
              BoxShadow(
                color: colorScheme.shadow.withOpacity(0.05),
                offset: const Offset(0, 2),
                blurRadius: 8,
              ),
            ],
          ),
          child: TextField(
            decoration: InputDecoration(
              labelText: 'Search',
              hintText: 'Products, staff, warehouses...',
              prefixIcon: Icon(
                Icons.search_rounded,
                color: colorScheme.primary,
              ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.all(16),
              labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        const SizedBox(height: 12),
        // View Toggle and Stats
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      colorScheme.primary,
                      colorScheme.primary.withOpacity(0.85),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.primary.withOpacity(0.3),
                      offset: const Offset(0, 4),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.inventory_rounded,
                      color: colorScheme.onPrimary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${rows.length} ${rows.length == 1 ? 'Product' : 'Products'}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              decoration: BoxDecoration(
                color: colorScheme.surfaceVariant.withOpacity(0.5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: Row(
                children: [
                  _buildViewToggle(
                    Icons.view_list_rounded,
                    !_showDetailedView,
                    () => setState(() => _showDetailedView = false),
                    colorScheme,
                  ),
                  Container(
                    width: 1,
                    height: 24,
                    color: colorScheme.outlineVariant,
                  ),
                  _buildViewToggle(
                    Icons.view_module_rounded,
                    _showDetailedView,
                    () => setState(() => _showDetailedView = true),
                    colorScheme,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDesktopControls(
    ColorScheme colorScheme,
    ThemeData theme,
    List<_ProductRow> rows,
  ) {
    return Row(
      children: [
        Expanded(
          flex: 3,
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: colorScheme.outlineVariant),
              boxShadow: [
                BoxShadow(
                  color: colorScheme.shadow.withOpacity(0.05),
                  offset: const Offset(0, 2),
                  blurRadius: 8,
                ),
              ],
            ),
            child: TextField(
              decoration: InputDecoration(
                labelText: 'Search',
                hintText: 'Products, staff, warehouses...',
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: colorScheme.primary,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.all(16),
                labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
        const SizedBox(width: 16),
        // View Toggle
        Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceVariant.withOpacity(0.5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: Row(
            children: [
              _buildViewToggle(
                Icons.view_list_rounded,
                !_showDetailedView,
                () => setState(() => _showDetailedView = false),
                colorScheme,
              ),
              Container(
                width: 1,
                height: 24,
                color: colorScheme.outlineVariant,
              ),
              _buildViewToggle(
                Icons.view_module_rounded,
                _showDetailedView,
                () => setState(() => _showDetailedView = true),
                colorScheme,
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        // Stats
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colorScheme.primary,
                colorScheme.primary.withOpacity(0.85),
              ],
            ),
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: colorScheme.primary.withOpacity(0.3),
                offset: const Offset(0, 4),
                blurRadius: 12,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inventory_rounded,
                color: colorScheme.onPrimary,
                size: 20,
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${rows.length}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colorScheme.onPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    rows.length == 1 ? 'Product' : 'Products',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onPrimary.withOpacity(0.9),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildViewToggle(
    IconData icon,
    bool isActive,
    VoidCallback onTap,
    ColorScheme colorScheme,
  ) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          child: Icon(
            icon,
            color: isActive
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant.withOpacity(0.6),
            size: 20,
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryView(
    List<_ProductRow> rows,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colorScheme.primaryContainer.withOpacity(0.3),
                colorScheme.surfaceVariant.withOpacity(0.2),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: colorScheme.outlineVariant.withOpacity(0.5),
                width: 1,
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.summarize_rounded,
                  color: colorScheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Product Summary',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
        // Table
        Expanded(
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.of(context).size.width > 900
                      ? MediaQuery.of(context).size.width - 48
                      : 900,
                ),
                child: Theme(
                  data: theme.copyWith(
                    dataTableTheme: DataTableThemeData(
                      headingRowColor: MaterialStateProperty.all(
                        colorScheme.surfaceVariant.withOpacity(0.3),
                      ),
                      dataRowColor: MaterialStateProperty.resolveWith((states) {
                        if (states.contains(MaterialState.hovered)) {
                          return colorScheme.primary.withOpacity(0.06);
                        }
                        return null;
                      }),
                    ),
                  ),
                  child: DataTable(
                    sortColumnIndex: _sortColumnIndex,
                    sortAscending: _sortAscending,
                    showCheckboxColumn: false,
                    columnSpacing: 30,
                    horizontalMargin: 20,
                    headingRowHeight: 56,
                    dataRowMinHeight: 64,
                    dataRowMaxHeight: 64, // ✅ normalize constraints
                    columns: [
                      DataColumn(
                        label: Row(
                          children: [
                            Icon(
                              Icons.shopping_bag_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            const Text('Product'),
                          ],
                        ),
                        onSort: _onSort,
                      ),
                      DataColumn(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.numbers_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            const Text('Total Qty'),
                          ],
                        ),
                        onSort: _onSort,
                      ),
                      DataColumn(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.list_alt_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            const Text('Entries'),
                          ],
                        ),
                        onSort: _onSort,
                      ),
                      DataColumn(
                        label: Row(
                          children: [
                            Icon(
                              Icons.warehouse_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            const Text('Warehouses'),
                          ],
                        ),
                      ),
                      DataColumn(
                        label: Row(
                          children: [
                            Icon(
                              Icons.calendar_today_rounded,
                              size: 18,
                              color: colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            const Text('Last Updated'),
                          ],
                        ),
                        onSort: _onSort,
                      ),
                      const DataColumn(label: Text('Actions')),
                    ],
                    rows: rows
                        .map(
                          (r) => DataRow(
                            cells: [
                              DataCell(
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            colorScheme.primaryContainer,
                                            colorScheme.primaryContainer
                                                .withOpacity(0.7),
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        Icons.inventory_2_rounded,
                                        size: 18,
                                        color: colorScheme.onPrimaryContainer,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        r.name,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        _getQuantityColor(
                                          r.totalQty,
                                          colorScheme,
                                        ).withOpacity(0.15),
                                        _getQuantityColor(
                                          r.totalQty,
                                          colorScheme,
                                        ).withOpacity(0.05),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: _getQuantityColor(
                                        r.totalQty,
                                        colorScheme,
                                      ).withOpacity(0.4),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Text(
                                    _fmtQty(r.totalQty),
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: _getQuantityColor(
                                        r.totalQty,
                                        colorScheme,
                                      ),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.secondaryContainer
                                        .withOpacity(0.6),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Text(
                                    '${r.entries}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              DataCell(
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: r.warehouses
                                      .map(
                                        (w) => Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                colorScheme.tertiaryContainer,
                                                colorScheme.tertiaryContainer
                                                    .withOpacity(0.6),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              16,
                                            ),
                                            border: Border.all(
                                              color: colorScheme.outline
                                                  .withOpacity(0.2),
                                            ),
                                          ),
                                          child: Text(
                                            w,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w500,
                                                ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                              DataCell(
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceVariant
                                        .withOpacity(0.6),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: colorScheme.outlineVariant,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.access_time_rounded,
                                        size: 14,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(_formatDate(r.lastDateRaw)),
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(
                                FilledButton.icon(
                                  onPressed: () =>
                                      _showProductDetails(context, r),
                                  icon: const Icon(
                                    Icons.visibility_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('View'),
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDetailedView(
    List<_ProductRow> rows,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colorScheme.primaryContainer.withOpacity(0.3),
                colorScheme.surfaceVariant.withOpacity(0.2),
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: colorScheme.outlineVariant.withOpacity(0.5),
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.view_list_rounded,
                  color: colorScheme.primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Detailed Entry View',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final product = rows[index];
              return Container(
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colorScheme.outlineVariant),
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.shadow.withOpacity(0.08),
                      offset: const Offset(0, 2),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Theme(
                  data: theme.copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    leading: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            colorScheme.primaryContainer,
                            colorScheme.primaryContainer.withOpacity(0.7),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withOpacity(0.2),
                            offset: const Offset(0, 2),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.inventory_2_rounded,
                        color: colorScheme.onPrimaryContainer,
                        size: 24,
                      ),
                    ),
                    title: Text(
                      product.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: colorScheme.secondaryContainer.withOpacity(
                                0.6,
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${product.entries} entries',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  _getQuantityColor(
                                    product.totalQty,
                                    colorScheme,
                                  ).withOpacity(0.2),
                                  _getQuantityColor(
                                    product.totalQty,
                                    colorScheme,
                                  ).withOpacity(0.1),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'Total: ${_fmtQty(product.totalQty)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: _getQuantityColor(
                                  product.totalQty,
                                  colorScheme,
                                ),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    children: product.allEntries
                        .asMap()
                        .entries
                        .map(
                          (entry) => Container(
                            margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  colorScheme.surfaceVariant.withOpacity(0.3),
                                  colorScheme.surfaceVariant.withOpacity(0.1),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: colorScheme.outlineVariant.withOpacity(
                                  0.5,
                                ),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary.withOpacity(0.1),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Entry ${entry.key + 1}',
                                    style: theme.textTheme.labelMedium
                                        ?.copyWith(
                                          color: colorScheme.primary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _buildDetailItem(
                                        Icons.warehouse_rounded,
                                        'Warehouse',
                                        entry.value.warehouseNo,
                                        colorScheme,
                                      ),
                                    ),
                                    Expanded(
                                      child: _buildDetailItem(
                                        Icons.numbers_rounded,
                                        'Quantity',
                                        _fmtQty(entry.value.quantity),
                                        colorScheme,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _buildDetailItem(
                                        Icons.person_rounded,
                                        'Brought By',
                                        entry.value.stockBroughtBy.isEmpty
                                            ? 'N/A'
                                            : entry.value.stockBroughtBy,
                                        colorScheme,
                                      ),
                                    ),
                                    Expanded(
                                      child: _buildDetailItem(
                                        Icons.verified_user_rounded,
                                        'Signature',
                                        entry.value.slipSignatureBy.isEmpty
                                            ? 'N/A'
                                            : entry.value.slipSignatureBy,
                                        colorScheme,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _buildDetailItem(
                                  Icons.calendar_today_rounded,
                                  'Date',
                                  _formatDate(entry.value.dateISO),
                                  colorScheme,
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDetailItem(
    IconData icon,
    String label,
    String value,
    ColorScheme colorScheme,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: colorScheme.primary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: colorScheme.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _getQuantityColor(double qty, ColorScheme colorScheme) {
    if (qty <= 10) return colorScheme.error;
    if (qty <= 50) return Colors.orange;
    return Colors.green;
  }

  String _formatDate(String dateISO) {
    try {
      final date = DateTime.parse(dateISO);
      return '${date.day}/${date.month}/${date.year}';
    } catch (e) {
      return dateISO;
    }
  }

  String _fmtQty(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    if ((v * 10).roundToDouble() == v * 10) return v.toStringAsFixed(1);
    return v.toStringAsFixed(2);
  }
}

class _ProductDetailSheet extends StatelessWidget {
  final _ProductRow product;

  const _ProductDetailSheet({required this.product});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (context, scrollController) => Container(
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [
            BoxShadow(
              color: colorScheme.shadow.withOpacity(0.2),
              offset: const Offset(0, -4),
              blurRadius: 20,
            ),
          ],
        ),
        child: Column(
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12),
              width: 40,
              height: 5,
              decoration: BoxDecoration(
                color: colorScheme.onSurfaceVariant.withOpacity(0.4),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            // Header
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colorScheme.primaryContainer.withOpacity(0.3),
                    colorScheme.surface,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colorScheme.primary,
                          colorScheme.primary.withOpacity(0.8),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.primary.withOpacity(0.3),
                          offset: const Offset(0, 4),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                    child: Icon(
                      Icons.inventory_2_rounded,
                      color: colorScheme.onPrimary,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colorScheme.secondaryContainer
                                    .withOpacity(0.6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${product.entries} entries',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    _getQuantityColor(
                                      product.totalQty,
                                      colorScheme,
                                    ).withOpacity(0.2),
                                    _getQuantityColor(
                                      product.totalQty,
                                      colorScheme,
                                    ).withOpacity(0.1),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'Total: ${_fmtQty(product.totalQty)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: _getQuantityColor(
                                    product.totalQty,
                                    colorScheme,
                                  ),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Content
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                padding: const EdgeInsets.all(20),
                itemCount: product.allEntries.length,
                itemBuilder: (context, index) {
                  final entry = product.allEntries[index];
                  return Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colorScheme.surfaceVariant.withOpacity(0.4),
                          colorScheme.surfaceVariant.withOpacity(0.2),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: colorScheme.outlineVariant.withOpacity(0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Entry ${index + 1}',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colorScheme.primary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _buildDetailItem(
                                Icons.warehouse_rounded,
                                'Warehouse',
                                entry.warehouseNo,
                                colorScheme,
                                theme,
                              ),
                            ),
                            Expanded(
                              child: _buildDetailItem(
                                Icons.numbers_rounded,
                                'Quantity',
                                _fmtQty(entry.quantity),
                                colorScheme,
                                theme,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _buildDetailItem(
                                Icons.person_rounded,
                                'Stock Brought By',
                                entry.stockBroughtBy.isEmpty
                                    ? 'Not specified'
                                    : entry.stockBroughtBy,
                                colorScheme,
                                theme,
                              ),
                            ),
                            Expanded(
                              child: _buildDetailItem(
                                Icons.verified_user_rounded,
                                'Slip Signature By',
                                entry.slipSignatureBy.isEmpty
                                    ? 'Not specified'
                                    : entry.slipSignatureBy,
                                colorScheme,
                                theme,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildDetailItem(
                          Icons.calendar_today_rounded,
                          'Entry Date',
                          _formatDate(entry.dateISO),
                          colorScheme,
                          theme,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDetailItem(
    IconData icon,
    String label,
    String value,
    ColorScheme colorScheme,
    ThemeData theme,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.primary.withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: colorScheme.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Color _getQuantityColor(double qty, ColorScheme colorScheme) {
    if (qty <= 10) return colorScheme.error;
    if (qty <= 50) return Colors.orange;
    return Colors.green;
  }

  String _formatDate(String dateISO) {
    try {
      final date = DateTime.parse(dateISO);
      return '${date.day}/${date.month}/${date.year}';
    } catch (e) {
      return dateISO;
    }
  }

  String _fmtQty(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    if ((v * 10).roundToDouble() == v * 10) return v.toStringAsFixed(1);
    return v.toStringAsFixed(2);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    colorScheme.primaryContainer.withOpacity(0.4),
                    colorScheme.primaryContainer.withOpacity(0.2),
                  ],
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: colorScheme.primary.withOpacity(0.2),
                    offset: const Offset(0, 8),
                    blurRadius: 24,
                  ),
                ],
              ),
              child: Icon(
                Icons.inventory_2_rounded,
                size: 72,
                color: colorScheme.primary,
              ),
            ),
            const SizedBox(height: 32),
            Text(
              'No Products Found',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Start adding inventory entries to see\nyour products here.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'All entry details including warehouse,\nstaff, and dates will be tracked.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant.withOpacity(0.8),
                height: 1.5,
              ),
            ),
            const SizedBox(height: 32),
            FilledButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add First Entry'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductRow {
  _ProductRow({
    required this.name,
    required this.totalQty,
    required this.entries,
    required this.warehouses,
    required this.lastDate,
    required this.lastDateRaw,
    required this.allEntries,
  });

  final String name;
  double totalQty;
  int entries;
  final Set<String> warehouses;
  DateTime? lastDate;
  String lastDateRaw;
  final List<Record> allEntries;
}
