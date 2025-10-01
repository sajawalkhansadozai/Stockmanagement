// ===============================
// File: lib/reports_warehouses.dart
// Enhanced UI with modern mobile-first design
// ===============================

import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel/excel.dart' as xls;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

// PDF
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models_storage.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({
    super.key,
    required this.records,
    required this.warehouses,
    required this.filterWarehouse,
    required this.onFilterChanged,
    required this.onExportPressed,
    required this.onSharePressed,
  });

  final List<Record> records;
  final List<String> warehouses;
  final String? filterWarehouse;
  final ValueChanged<String?> onFilterChanged;
  final VoidCallback onExportPressed;
  final VoidCallback onSharePressed;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen>
    with TickerProviderStateMixin {
  String? selectedWarehouse;
  String selectedTimeRange = 'Daily';
  DateTime? customStartDate;
  DateTime? customEndDate;

  final Set<String> _selectedProducts = {};

  final List<String> timeRanges = [
    'Daily',
    'Weekly',
    'Monthly',
    'Yearly',
    'Custom Range',
  ];

  bool _loadingCloud = false;
  List<Record> _cloudRecords = [];

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    selectedWarehouse = widget.filterWarehouse;

    _fadeController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeOut,
    );
    _fadeController.forward();

    _loadCloud();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  Future<void> _loadCloud() async {
    setState(() => _loadingCloud = true);
    try {
      QuerySnapshot<Map<String, dynamic>> qs;
      try {
        qs = await FirebaseFirestore.instance
            .collectionGroup('products')
            .orderBy('createdAt', descending: true)
            .get();
      } on FirebaseException catch (_) {
        qs = await FirebaseFirestore.instance.collectionGroup('products').get();
      }

      _cloudRecords = qs.docs.map((d) {
        final m = d.data();

        double qty;
        final qn = m['quantityNum'];
        if (qn is num) {
          qty = qn.toDouble();
        } else {
          final qStr = (m['quantity'] ?? '').toString();
          qty =
              double.tryParse(qStr) ??
              double.tryParse(
                RegExp(r'[-+]?\d*\.?\d+').firstMatch(qStr)?.group(0) ?? '',
              ) ??
              0.0;
        }

        return Record(
          id: d.id,
          warehouseNo: (m['warehouseName'] ?? '').toString(),
          itemName: (m['itemName'] ?? '').toString(),
          quantity: qty,
          stockBroughtBy: (m['stockBroughtBy'] ?? '').toString(),
          slipSignatureBy: (m['slipSignatureBy'] ?? '').toString(),
          dateISO: (m['dateISO'] ?? '').toString(),
          timestampLocal: (m['timestampLocal'] ?? '').toString(),
        );
      }).toList();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingCloud = false);
    }
  }

  List<Record> get _baseRecords =>
      _cloudRecords.isNotEmpty ? _cloudRecords : widget.records;

  List<String> get availableProducts {
    final set = <String>{};
    for (final r in _applyWarehouseAndTime(_baseRecords)) {
      set.add(r.itemName);
    }
    final list = set.toList()..sort();
    return list;
  }

  List<Record> get filteredRecords {
    var records = _applyWarehouseAndTime(_baseRecords);

    if (_selectedProducts.isNotEmpty) {
      records = records
          .where((r) => _selectedProducts.contains(r.itemName))
          .toList();
    }
    return records;
  }

  List<Record> _applyWarehouseAndTime(List<Record> input) {
    var records = input;

    if (selectedWarehouse != null && selectedWarehouse!.isNotEmpty) {
      records = records
          .where((r) => r.warehouseNo == selectedWarehouse)
          .toList();
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    switch (selectedTimeRange) {
      case 'Daily':
        records = records.where((r) {
          final d = DateTime.tryParse(r.dateISO);
          return d != null &&
              d.year == today.year &&
              d.month == today.month &&
              d.day == today.day;
        }).toList();
        break;
      case 'Weekly':
        final weekStart = today.subtract(Duration(days: today.weekday - 1));
        final weekEnd = weekStart.add(const Duration(days: 6));
        records = records.where((r) {
          final d = DateTime.tryParse(r.dateISO);
          return d != null && !d.isBefore(weekStart) && !d.isAfter(weekEnd);
        }).toList();
        break;
      case 'Monthly':
        records = records.where((r) {
          final d = DateTime.tryParse(r.dateISO);
          return d != null && d.year == today.year && d.month == today.month;
        }).toList();
        break;
      case 'Yearly':
        records = records.where((r) {
          final d = DateTime.tryParse(r.dateISO);
          return d != null && d.year == today.year;
        }).toList();
        break;
      case 'Custom Range':
        if (customStartDate != null && customEndDate != null) {
          final start = DateTime(
            customStartDate!.year,
            customStartDate!.month,
            customStartDate!.day,
          );
          final end = DateTime(
            customEndDate!.year,
            customEndDate!.month,
            customEndDate!.day,
            23,
            59,
            59,
            999,
          );
          records = records.where((r) {
            final d = DateTime.tryParse(r.dateISO);
            return d != null && !d.isBefore(start) && !d.isAfter(end);
          }).toList();
        }
        break;
    }
    return records;
  }

  String _filterLabel() {
    final w = (selectedWarehouse == null || selectedWarehouse!.isEmpty)
        ? 'All Warehouses'
        : selectedWarehouse!;
    final t =
        (selectedTimeRange == 'Custom Range' &&
            customStartDate != null &&
            customEndDate != null)
        ? 'Custom: ${customStartDate!.day}/${customStartDate!.month}/${customStartDate!.year}'
              ' - ${customEndDate!.day}/${customEndDate!.month}/${customEndDate!.year}'
        : selectedTimeRange;
    return '$w • $t';
  }

  @override
  Widget build(BuildContext context) {
    final isSmall = MediaQuery.of(context).size.width < 600;

    return FadeTransition(
      opacity: _fadeAnimation,
      child: SingleChildScrollView(
        padding: EdgeInsets.all(isSmall ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildReportFilters(isSmall),
            if (_loadingCloud)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: const LinearProgressIndicator(minHeight: 6),
                ),
              ),
            const SizedBox(height: 16),
            _buildReportPreview(isSmall),
            const SizedBox(height: 16),
            _buildExportActions(isSmall),
          ],
        ),
      ),
    );
  }

  Widget _buildReportFilters(bool isSmall) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final prods = availableProducts;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.5)),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withOpacity(0.1),
            offset: const Offset(0, 4),
            blurRadius: 20,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: EdgeInsets.all(isSmall ? 16 : 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  colorScheme.primaryContainer.withOpacity(0.3),
                  colorScheme.surface,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF1565C0),
                        const Color(0xFF1565C0).withOpacity(0.8),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1565C0).withOpacity(0.3),
                        offset: const Offset(0, 4),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.filter_list_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Report Filters',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Configure your report parameters',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: IconButton(
                    tooltip: 'Refresh',
                    onPressed: _loadingCloud ? null : _loadCloud,
                    icon: Icon(
                      Icons.refresh_rounded,
                      color: _loadingCloud
                          ? colorScheme.onSurfaceVariant
                          : colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Filter Content
          Padding(
            padding: EdgeInsets.all(isSmall ? 16 : 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Time Range
                _buildFilterSection(
                  'Time Range',
                  Icons.calendar_month_rounded,
                  colorScheme,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isSmall)
                        _buildStyledDropdown(
                          value: selectedTimeRange,
                          items: timeRanges,
                          onChanged: (v) =>
                              setState(() => selectedTimeRange = v!),
                          colorScheme: colorScheme,
                        )
                      else
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: timeRanges
                              .map((r) => _buildTimeChip(r, colorScheme))
                              .toList(),
                        ),
                      if (selectedTimeRange == 'Custom Range') ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: _buildDateField(
                                'Start Date',
                                customStartDate,
                                (d) => setState(() => customStartDate = d),
                                colorScheme,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _buildDateField(
                                'End Date',
                                customEndDate,
                                (d) => setState(() => customEndDate = d),
                                colorScheme,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // Warehouse
                _buildFilterSection(
                  'Warehouse',
                  Icons.warehouse_rounded,
                  colorScheme,
                  DropdownButtonFormField<String?>(
                    value: selectedWarehouse,
                    decoration: InputDecoration(
                      labelText: 'Select Warehouse',
                      prefixIcon: Container(
                        margin: const EdgeInsets.all(12),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: colorScheme.tertiaryContainer.withOpacity(0.5),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.warehouse_rounded, size: 20),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      filled: true,
                      fillColor: colorScheme.surface,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('All Warehouses'),
                      ),
                      ...widget.warehouses.map(
                        (w) =>
                            DropdownMenuItem<String?>(value: w, child: Text(w)),
                      ),
                    ],
                    onChanged: (v) {
                      setState(() {
                        selectedWarehouse = v;
                        _selectedProducts.clear();
                      });
                      widget.onFilterChanged(v);
                    },
                  ),
                ),

                const SizedBox(height: 20),

                // Product Multi-select
                _buildFilterSection(
                  'Products',
                  Icons.inventory_rounded,
                  colorScheme,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: prods.isEmpty
                                  ? null
                                  : () => setState(() {
                                      _selectedProducts
                                        ..clear()
                                        ..addAll(prods);
                                    }),
                              icon: const Icon(
                                Icons.done_all_rounded,
                                size: 18,
                              ),
                              label: const Text('Select All'),
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _selectedProducts.isEmpty
                                  ? null
                                  : () => setState(
                                      () => _selectedProducts.clear(),
                                    ),
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              label: const Text('Clear'),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.secondaryContainer.withOpacity(
                            0.4,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: colorScheme.secondary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${_selectedProducts.length} selected',
                              style: TextStyle(
                                color: colorScheme.onSecondaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (prods.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceVariant.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline_rounded,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'No products for current filters',
                                  style: TextStyle(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Container(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: colorScheme.outlineVariant,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: prods.length,
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              color: colorScheme.outlineVariant,
                            ),
                            itemBuilder: (_, i) {
                              final p = prods[i];
                              final checked = _selectedProducts.contains(p);
                              return Material(
                                color: Colors.transparent,
                                child: CheckboxListTile(
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  title: Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(6),
                                        decoration: BoxDecoration(
                                          color: checked
                                              ? colorScheme.primaryContainer
                                              : colorScheme.surfaceVariant
                                                    .withOpacity(0.5),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.inventory_2_rounded,
                                          size: 16,
                                          color: checked
                                              ? colorScheme.primary
                                              : colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(child: Text(p)),
                                    ],
                                  ),
                                  value: checked,
                                  onChanged: (v) {
                                    setState(() {
                                      if (v == true) {
                                        _selectedProducts.add(p);
                                      } else {
                                        _selectedProducts.remove(p);
                                      }
                                    });
                                  },
                                ),
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterSection(
    String title,
    IconData icon,
    ColorScheme colorScheme,
    Widget child,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withOpacity(0.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 16, color: colorScheme.primary),
            ),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }

  Widget _buildTimeChip(String range, ColorScheme colorScheme) {
    final isSelected = selectedTimeRange == range;
    return FilterChip(
      label: Text(range),
      selected: isSelected,
      onSelected: (sel) {
        if (sel) setState(() => selectedTimeRange = range);
      },
      selectedColor: colorScheme.primaryContainer,
      checkmarkColor: colorScheme.primary,
      side: BorderSide(
        color: isSelected ? colorScheme.primary : colorScheme.outlineVariant,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
  }

  Widget _buildStyledDropdown({
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
    required ColorScheme colorScheme,
  }) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(
        labelText: 'Select Time Range',
        prefixIcon: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withOpacity(0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.access_time_rounded, size: 20),
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        filled: true,
        fillColor: colorScheme.surface,
      ),
      items: items
          .map((r) => DropdownMenuItem(value: r, child: Text(r)))
          .toList(),
      onChanged: onChanged,
    );
  }

  Widget _buildDateField(
    String label,
    DateTime? value,
    ValueChanged<DateTime?> onChanged,
    ColorScheme colorScheme,
  ) {
    return InkWell(
      onTap: () async {
        final date = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(2020),
          lastDate: DateTime.now().add(const Duration(days: 365)),
        );
        if (date != null) onChanged(date);
      },
      borderRadius: BorderRadius.circular(16),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
          filled: true,
          fillColor: colorScheme.surface,
          suffixIcon: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colorScheme.primaryContainer.withOpacity(0.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.calendar_today_rounded, size: 16),
          ),
        ),
        child: Text(
          value != null
              ? '${value.day}/${value.month}/${value.year}'
              : 'Select Date',
          style: TextStyle(
            color: value != null
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
            fontWeight: value != null ? FontWeight.w500 : FontWeight.normal,
          ),
        ),
      ),
    );
  }

  Widget _buildReportPreview(bool isSmall) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final rows = filteredRecords;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.5)),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withOpacity(0.1),
            offset: const Offset(0, 4),
            blurRadius: 20,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(isSmall ? 16 : 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFF10B981).withOpacity(0.1),
                  colorScheme.surface,
                ],
              ),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF10B981), Color(0xFF059669)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF10B981).withOpacity(0.3),
                        offset: const Offset(0, 4),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.analytics_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Report Preview',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${rows.length} records • ${_filterLabel()}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          if (rows.isEmpty)
            const _EmptyState()
          else ...[
            // Store Heading
            Padding(
              padding: EdgeInsets.fromLTRB(
                isSmall ? 16 : 24,
                isSmall ? 16 : 24,
                isSmall ? 16 : 24,
                isSmall ? 12 : 16,
              ),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        colorScheme.primary.withOpacity(0.1),
                        colorScheme.primaryContainer.withOpacity(0.3),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colorScheme.primary.withOpacity(0.3),
                      width: 2,
                    ),
                  ),
                  child: Text(
                    'Wazeer Electric Store',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: colorScheme.primary,
                      letterSpacing: 0.5,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
            _buildRecordsTable(rows, isSmall, colorScheme, theme),
          ],
        ],
      ),
    );
  }

  Widget _buildRecordsTable(
    List<Record> records,
    bool isSmall,
    ColorScheme colorScheme,
    ThemeData theme,
  ) {
    if (isSmall) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          children: records
              .take(10)
              .map((r) => _buildRecordCard(r, colorScheme, theme))
              .toList(),
        ),
      );
    }

    final headerStyle = TextStyle(
      fontWeight: FontWeight.bold,
      fontSize: 14,
      color: colorScheme.onSurface,
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: MediaQuery.of(context).size.width - 64,
        ),
        child: DataTable(
          headingRowHeight: 56,
          dataRowMinHeight: 56,
          decoration: BoxDecoration(
            border: Border.all(color: colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          columns: [
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.warehouse_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Warehouse', style: headerStyle),
                ],
              ),
            ),
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.inventory_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Item Name', style: headerStyle),
                ],
              ),
            ),
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.numbers_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Quantity', style: headerStyle),
                ],
              ),
            ),
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.person_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Brought By', style: headerStyle),
                ],
              ),
            ),
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.verified_user_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Signature', style: headerStyle),
                ],
              ),
            ),
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.calendar_today_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Date', style: headerStyle),
                ],
              ),
            ),
            DataColumn(
              label: Row(
                children: [
                  Icon(
                    Icons.access_time_rounded,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text('Entry Time', style: headerStyle),
                ],
              ),
            ),
          ],
          rows: records.take(50).map((r) {
            return DataRow(
              cells: [
                DataCell(_buildWarehouseChip(r.warehouseNo, colorScheme)),
                DataCell(
                  Text(
                    r.itemName,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                ),
                DataCell(_buildQuantityChip(_quantityTextOf(r), colorScheme)),
                DataCell(Text(r.stockBroughtBy)),
                DataCell(Text(r.slipSignatureBy)),
                DataCell(Text(r.dateISO)),
                DataCell(Text(r.timestampLocal)),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  String _quantityTextOf(Record r) {
    final v = r.quantity;
    if (v == v.truncateToDouble()) return v.toInt().toString();
    return v.toStringAsFixed((v * 10).truncateToDouble() == v * 10 ? 1 : 2);
  }

  Widget _buildRecordCard(Record r, ColorScheme colorScheme, ThemeData theme) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.surfaceVariant.withOpacity(0.3),
            colorScheme.surface,
          ],
        ),
        border: Border.all(color: colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _buildWarehouseChip(r.warehouseNo, colorScheme),
              const Spacer(),
              _buildQuantityChip(_quantityTextOf(r), colorScheme),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            r.itemName,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          _buildInfoRow(
            Icons.person_rounded,
            'Brought by',
            r.stockBroughtBy,
            colorScheme,
          ),
          const SizedBox(height: 4),
          _buildInfoRow(
            Icons.verified_user_rounded,
            'Signed by',
            r.slipSignatureBy,
            colorScheme,
          ),
          const SizedBox(height: 4),
          _buildInfoRow(
            Icons.calendar_today_rounded,
            'Date',
            r.dateISO,
            colorScheme,
          ),
          const SizedBox(height: 4),
          _buildInfoRow(
            Icons.access_time_rounded,
            'Entry',
            r.timestampLocal,
            colorScheme,
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow(
    IconData icon,
    String label,
    String value,
    ColorScheme colorScheme,
  ) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withOpacity(0.5),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Icon(icon, size: 14, color: colorScheme.primary),
        ),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: TextStyle(
            fontSize: 13,
            color: colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w500,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildWarehouseChip(String warehouse, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            const Color(0xFF1565C0).withOpacity(0.15),
            const Color(0xFF1565C0).withOpacity(0.05),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF1565C0).withOpacity(0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.warehouse_rounded,
            size: 14,
            color: Color(0xFF1565C0),
          ),
          const SizedBox(width: 6),
          Text(
            warehouse,
            style: const TextStyle(
              color: Color(0xFF1565C0),
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuantityChip(String quantityText, ColorScheme colorScheme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF10B981), Color(0xFF059669)],
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF10B981).withOpacity(0.3),
            offset: const Offset(0, 2),
            blurRadius: 8,
          ),
        ],
      ),
      child: Text(
        quantityText,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildExportActions(bool isSmall) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.5)),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withOpacity(0.1),
            offset: const Offset(0, 4),
            blurRadius: 20,
            spreadRadius: -4,
          ),
        ],
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: EdgeInsets.all(isSmall ? 16 : 20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFFEF4444).withOpacity(0.1),
                  colorScheme.surface,
                ],
              ),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(24),
                topRight: Radius.circular(24),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFFEF4444), Color(0xFFDC2626)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFEF4444).withOpacity(0.3),
                        offset: const Offset(0, 4),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.file_download_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Export Report',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Share or download in multiple formats',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Export Buttons
          Padding(
            padding: EdgeInsets.all(isSmall ? 16 : 20),
            child: Column(
              children: [
                // PDF Export
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton.icon(
                    onPressed: _exportPdfButton,
                    icon: const Icon(Icons.picture_as_pdf_rounded, size: 22),
                    label: const Text(
                      'Export as PDF',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEF4444),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Excel Export
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: FilledButton.tonalIcon(
                    onPressed: _exportExcelButton,
                    icon: const Icon(Icons.table_chart_rounded, size: 22),
                    label: const Text(
                      'Export as Excel',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // WhatsApp Share
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: OutlinedButton.icon(
                    onPressed: _shareWhatsApp,
                    icon: const Icon(Icons.share_rounded, size: 22),
                    label: const Text(
                      'Share via WhatsApp',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: colorScheme.primary, width: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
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

  // --------- EXCEL EXPORT ---------
  void _exportExcelButton() async {
    final rows = filteredRecords;
    if (rows.isEmpty) {
      _showMessage('No records found for the selected filters', isError: true);
      return;
    }
    try {
      await _exportExcel(rows);
      _showMessage('Excel exported successfully!', isSuccess: true);
    } catch (e) {
      _showMessage('Error exporting Excel: $e', isError: true);
    }
  }

  Future<void> _exportExcel(List<Record> rows) async {
    final xls.Excel excel = xls.Excel.createExcel();
    final xls.Sheet sheet = excel['Report'];
    excel.setDefaultSheet('Report');

    final title = 'Wazeer Electric Store';
    final subtitle =
        'Inventory Report • ${_filterLabel()} • Generated: ${DateTime.now()}';

    final a1 = xls.CellIndex.indexByString('A1');
    final g1 = xls.CellIndex.indexByString('G1');
    final a2 = xls.CellIndex.indexByString('A2');
    final g2 = xls.CellIndex.indexByString('G2');

    sheet.merge(a1, g1);
    sheet.merge(a2, g2);

    final titleStyle = xls.CellStyle(
      bold: true,
      horizontalAlign: xls.HorizontalAlign.Center,
      fontSize: 16,
    );
    final subtitleStyle = xls.CellStyle(
      horizontalAlign: xls.HorizontalAlign.Center,
      fontSize: 11,
    );

    sheet.cell(a1).value = xls.TextCellValue(title);
    sheet.cell(a1).cellStyle = titleStyle;

    sheet.cell(a2).value = xls.TextCellValue(subtitle);
    sheet.cell(a2).cellStyle = subtitleStyle;

    final headerStyle = xls.CellStyle(
      bold: true,
      horizontalAlign: xls.HorizontalAlign.Center,
    );
    const headers = [
      'Warehouse',
      'Item',
      'Quantity',
      'Brought By',
      'Signature',
      'Date',
      'Entry Time',
    ];
    const headerRowIndex = 3;
    for (int c = 0; c < headers.length; c++) {
      final idx = xls.CellIndex.indexByColumnRow(
        columnIndex: c,
        rowIndex: headerRowIndex,
      );
      sheet.cell(idx).value = xls.TextCellValue(headers[c]);
      sheet.cell(idx).cellStyle = headerStyle;
    }

    for (int i = 0; i < rows.length; i++) {
      final r = rows[i];
      final rowIndex = headerRowIndex + 1 + i;
      final data = [
        r.warehouseNo,
        r.itemName,
        _quantityTextOf(r),
        r.stockBroughtBy,
        r.slipSignatureBy,
        r.dateISO,
        r.timestampLocal,
      ];
      for (int c = 0; c < data.length; c++) {
        final idx = xls.CellIndex.indexByColumnRow(
          columnIndex: c,
          rowIndex: rowIndex,
        );
        sheet.cell(idx).value = xls.TextCellValue(data[c]);
      }
    }

    final bytes = excel.encode()!;
    await _shareOrDownloadBytes(
      bytes,
      'warehouse-report.xlsx',
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  // --------- PDF EXPORT ---------
  void _exportPdfButton() async {
    final rows = filteredRecords;
    if (rows.isEmpty) {
      _showMessage('No records found for the selected filters', isError: true);
      return;
    }
    try {
      await _exportPdf(rows);
      _showMessage('PDF exported successfully!', isSuccess: true);
    } catch (e) {
      _showMessage('Error exporting PDF: $e', isError: true);
    }
  }

  Future<void> _exportPdf(List<Record> rows) async {
    final pdf = pw.Document();

    final headers = const [
      'Warehouse',
      'Item Name',
      'Quantity',
      'Brought By',
      'Signature',
      'Date',
      'Entry Time',
    ];

    final data = rows
        .map(
          (r) => [
            r.warehouseNo,
            r.itemName,
            _quantityTextOf(r),
            r.stockBroughtBy,
            r.slipSignatureBy,
            r.dateISO,
            r.timestampLocal,
          ],
        )
        .toList();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        header: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Text(
              'Wazeer Electric Store',
              style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Inventory Report • ${_filterLabel()} • Generated: ${DateTime.now()}',
              style: const pw.TextStyle(fontSize: 11),
              textAlign: pw.TextAlign.center,
            ),
            pw.SizedBox(height: 8),
          ],
        ),
        build: (context) => [
          pw.Table.fromTextArray(
            headers: headers,
            data: data,
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFEAF2FF),
            ),
            cellAlignment: pw.Alignment.centerLeft,
            cellStyle: const pw.TextStyle(fontSize: 10),
            border: pw.TableBorder.all(
              color: const PdfColor(0.8, 0.8, 0.8),
              width: 0.5,
            ),
            columnWidths: {
              0: const pw.FlexColumnWidth(2),
              1: const pw.FlexColumnWidth(3),
              2: const pw.FlexColumnWidth(1.3),
              3: const pw.FlexColumnWidth(2.2),
              4: const pw.FlexColumnWidth(2.2),
              5: const pw.FlexColumnWidth(1.6),
              6: const pw.FlexColumnWidth(2.0),
            },
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'Total records: ${rows.length}',
            style: const pw.TextStyle(fontSize: 10),
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    await _shareOrDownloadBytes(
      bytes,
      'warehouse-report.pdf',
      'application/pdf',
    );
  }

  Future<void> _shareOrDownloadBytes(
    List<int> bytes,
    String filename,
    String mimeType,
  ) async {
    final xfile = XFile.fromData(
      Uint8List.fromList(bytes),
      mimeType: mimeType,
      name: filename,
    );
    await Share.shareXFiles(
      [xfile],
      text: 'Warehouse report',
      subject: 'Warehouse report',
    );
  }

  void _shareWhatsApp() {
    final rows = filteredRecords;
    if (rows.isEmpty) {
      _showMessage('No records found for the selected filters', isError: true);
      return;
    }
    widget.onSharePressed();
  }

  void _showMessage(
    String message, {
    bool isSuccess = false,
    bool isError = false,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isSuccess
                  ? Icons.check_circle_rounded
                  : (isError ? Icons.error_rounded : Icons.info_rounded),
              color: Colors.white,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
        backgroundColor: isSuccess
            ? const Color(0xFF10B981)
            : isError
            ? const Color(0xFFEF4444)
            : const Color(0xFF374151),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(48),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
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
              Icons.analytics_outlined,
              size: 64,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'No Records Found',
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Try adjusting your filters or\nadd some inventory records',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.6,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}