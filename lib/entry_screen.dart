// ===============================
// File: lib/entry_screen.dart
// Enhanced UI with modern mobile-first design
// ===============================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models_storage.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class EntryScreen extends StatefulWidget {
  const EntryScreen({
    super.key,
    required this.warehouses,
    required this.itemHistory,
    required this.onSubmit,
    this.resolveWarehouseId,
  });

  final List<String> warehouses;
  final List<String> itemHistory;
  final void Function(Record) onSubmit;
  final String? Function(String name)? resolveWarehouseId;

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen>
    with TickerProviderStateMixin {
  final formKey = GlobalKey<FormState>();
  final itemNameController = TextEditingController();
  final stockBroughtByController = TextEditingController();
  final slipSignatureByController = TextEditingController();
  final quantityController = TextEditingController();
  final dateController = TextEditingController();

  AnimationController? _animationController;
  Animation<double>? _fadeAnimation;
  Animation<Offset>? _slideAnimation;
  late AnimationController _successController;
  late Animation<double> _successScaleAnimation;

  bool _saving = false;
  bool _showSuccess = false;

  late String warehouseNo;
  String itemName = '';
  String stockBroughtBy = '';
  String slipSignatureBy = '';
  String dateISO = _today();
  String quantityRaw = '';

  static String _today() => DateTime.now().toIso8601String().split('T').first;

  @override
  void initState() {
    super.initState();

    warehouseNo = widget.warehouses.isNotEmpty ? widget.warehouses.first : '';
    dateController.text = dateISO;

    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _fadeAnimation = CurvedAnimation(
      parent: _animationController!,
      curve: Curves.easeOut,
    );
    _slideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.15), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _animationController!,
            curve: Curves.easeOutCubic,
          ),
        );

    _successController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _successScaleAnimation = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _successController, curve: Curves.elasticOut),
    );

    _animationController!.forward();
  }

  @override
  void dispose() {
    _animationController?.dispose();
    _successController.dispose();
    itemNameController.dispose();
    stockBroughtByController.dispose();
    slipSignatureByController.dispose();
    quantityController.dispose();
    dateController.dispose();
    super.dispose();
  }

  Future<String?> _findWarehouseDocIdByName(String name) async {
    try {
      final qs = await FirebaseFirestore.instance
          .collection('warehouses')
          .where('name', isEqualTo: name)
          .limit(1)
          .get();
      if (qs.docs.isEmpty) return null;
      return qs.docs.first.id;
    } catch (_) {
      return null;
    }
  }

  double _toDoubleFlexible(String s) {
    final strict = double.tryParse(s.trim());
    if (strict != null) return strict;
    final m = RegExp(r'[-+]?\d*\.?\d+').firstMatch(s);
    if (m != null) {
      final v = double.tryParse(m.group(0)!);
      if (v != null) return v;
    }
    return 0.0;
  }

  Future<void> _save() async {
    if (widget.warehouses.isEmpty) {
      _error('Please add a warehouse first.');
      HapticFeedback.mediumImpact();
      return;
    }
    if (!formKey.currentState!.validate()) {
      HapticFeedback.lightImpact();
      return;
    }
    formKey.currentState!.save();

    if (dateISO.trim().isEmpty) {
      dateISO = _today();
      dateController.text = dateISO;
    }

    setState(() => _saving = true);
    HapticFeedback.mediumImpact();

    final now = DateTime.now();

    try {
      final fast = widget.resolveWarehouseId?.call(warehouseNo);
      final warehouseDocId =
          fast ?? await _findWarehouseDocIdByName(warehouseNo.trim());
      if (warehouseDocId == null) {
        throw 'Selected warehouse "$warehouseNo" not found. Please add it first.';
      }

      final quantityNum = _toDoubleFlexible(quantityRaw);
      final tsLocal =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

      final payload = {
        'warehouseId': warehouseDocId,
        'warehouseName': warehouseNo.trim(),
        'itemName': itemName.trim(),
        'quantity': quantityRaw.trim(),
        'quantityNum': quantityNum,
        'stockBroughtBy': stockBroughtBy.trim(),
        'slipSignatureBy': slipSignatureBy.trim(),
        'dateISO': dateISO,
        'timestampLocal': tsLocal,
        'createdAt': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance
          .collection('warehouses')
          .doc(warehouseDocId)
          .collection('products')
          .add(payload);

      widget.onSubmit(
        Record(
          id: now.millisecondsSinceEpoch.toString(),
          warehouseNo: warehouseNo.trim(),
          itemName: itemName.trim(),
          quantity: quantityNum,
          stockBroughtBy: stockBroughtBy.trim(),
          slipSignatureBy: slipSignatureBy.trim(),
          dateISO: dateISO,
          timestampLocal: tsLocal,
        ),
      );

      setState(() => _showSuccess = true);
      _successController.forward();
      HapticFeedback.heavyImpact();
      await Future.delayed(const Duration(milliseconds: 1200));
      _resetForm(keepWarehouse: true);
    } catch (e) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      _error('Failed to save: $e');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _showSuccess = false;
        });
        _successController.reset();
      }
    }
  }

  void _resetForm({bool keepWarehouse = true}) {
    formKey.currentState!.reset();
    itemNameController.clear();
    stockBroughtByController.clear();
    slipSignatureByController.clear();
    quantityController.clear();

    setState(() {
      if (!keepWarehouse) {
        warehouseNo = widget.warehouses.isNotEmpty
            ? widget.warehouses.first
            : '';
      }
      itemName = '';
      stockBroughtBy = '';
      slipSignatureBy = '';
      dateISO = _today();
      quantityRaw = '';
    });
    dateController.text = dateISO;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Row(
          children: [
            Icon(Icons.check_circle_rounded, color: Colors.white),
            SizedBox(width: 12),
            Text('Entry saved successfully!'),
          ],
        ),
        backgroundColor: Colors.green,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _error(String m) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_rounded, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(child: Text(m)),
          ],
        ),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  Widget _buildFormField({
    required String label,
    required IconData icon,
    required TextEditingController controller,
    required String? Function(String?) validator,
    required void Function(String?) onSaved,
    TextInputType? keyboardType,
    bool readOnly = false,
    VoidCallback? onTap,
    String? hintText,
    List<String>? autocompleteOptions,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    if (autocompleteOptions != null && autocompleteOptions.isNotEmpty) {
      return Autocomplete<String>(
        optionsBuilder: (t) {
          if (t.text.isEmpty) return const Iterable<String>.empty();
          return autocompleteOptions.where(
            (o) => o.toLowerCase().contains(t.text.toLowerCase()),
          );
        },
        onSelected: (s) => controller.text = s,
        fieldViewBuilder: (context, c, focusNode, onFieldSubmitted) {
          return _buildTextFormField(
            label: label,
            icon: icon,
            controller: c,
            validator: validator,
            onSaved: onSaved,
            keyboardType: keyboardType,
            readOnly: readOnly,
            onTap: onTap,
            hintText: hintText,
            focusNode: focusNode,
          );
        },
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(16),
            shadowColor: colorScheme.shadow.withOpacity(0.2),
            child: Container(
              width: MediaQuery.of(context).size.width - 64,
              constraints: const BoxConstraints(maxWidth: 400, maxHeight: 240),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                color: colorScheme.surface,
                border: Border.all(color: colorScheme.outlineVariant),
              ),
              child: ListView.builder(
                padding: const EdgeInsets.all(8),
                itemCount: options.length,
                itemBuilder: (context, i) {
                  final o = options.elementAt(i);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => onSelected(o),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: colorScheme.primaryContainer
                                      .withOpacity(0.5),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.history_rounded,
                                  size: 16,
                                  color: colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  o,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w500,
                                    color: colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }

    return _buildTextFormField(
      label: label,
      icon: icon,
      controller: controller,
      validator: validator,
      onSaved: onSaved,
      keyboardType: keyboardType,
      readOnly: readOnly,
      onTap: onTap,
      hintText: hintText,
    );
  }

  Widget _buildTextFormField({
    required String label,
    required IconData icon,
    required TextEditingController controller,
    required String? Function(String?) validator,
    required void Function(String?) onSaved,
    TextInputType? keyboardType,
    bool readOnly = false,
    VoidCallback? onTap,
    String? hintText,
    FocusNode? focusNode,
  }) {
    final colorScheme = Theme.of(context).colorScheme;

    return TextFormField(
      controller: controller,
      validator: validator,
      onSaved: onSaved,
      keyboardType: keyboardType,
      readOnly: readOnly,
      onTap: onTap,
      focusNode: focusNode,
      inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
      textInputAction: TextInputAction.next,
      style: TextStyle(
        fontWeight: FontWeight.w500,
        color: colorScheme.onSurface,
      ),
      decoration: InputDecoration(
        labelText: label,
        hintText: hintText,
        prefixIcon: Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer.withOpacity(0.5),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        filled: true,
        fillColor: colorScheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final noWarehouses = widget.warehouses.isEmpty;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Container(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: colorScheme.outlineVariant.withOpacity(0.5),
              ),
              boxShadow: [
                BoxShadow(
                  color: colorScheme.shadow.withOpacity(0.1),
                  offset: const Offset(0, 8),
                  blurRadius: 24,
                  spreadRadius: -4,
                ),
              ],
            ),
            child: Column(
              children: [
                // Header Section
                Container(
                  padding: EdgeInsets.all(isMobile ? 20 : 32),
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
                      topLeft: Radius.circular(28),
                      topRight: Radius.circular(28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: EdgeInsets.all(isMobile ? 12 : 16),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              colorScheme.primary,
                              colorScheme.primary.withOpacity(0.8),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: colorScheme.primary.withOpacity(0.3),
                              offset: const Offset(0, 4),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.add_box_rounded,
                          color: colorScheme.onPrimary,
                          size: isMobile ? 28 : 36,
                        ),
                      ),
                      SizedBox(width: isMobile ? 16 : 20),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'New Entry',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                                fontSize: isMobile ? 22 : 26,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Add items to your warehouse',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: isMobile ? 13 : 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Form Section
                Padding(
                  padding: EdgeInsets.all(isMobile ? 20 : 32),
                  child: Form(
                    key: formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Warehouse Selection
                        Container(
                          decoration: BoxDecoration(
                            color: noWarehouses
                                ? colorScheme.errorContainer.withOpacity(0.3)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(16),
                            border: noWarehouses
                                ? Border.all(
                                    color: colorScheme.error.withOpacity(0.5),
                                  )
                                : null,
                          ),
                          padding: noWarehouses
                              ? const EdgeInsets.all(16)
                              : EdgeInsets.zero,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (noWarehouses) ...[
                                Row(
                                  children: [
                                    Icon(
                                      Icons.warning_rounded,
                                      color: colorScheme.error,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Please add a warehouse first before creating entries',
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: colorScheme.error,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                              ],
                              DropdownButtonFormField<String>(
                                isExpanded: true,
                                value: widget.warehouses.contains(warehouseNo)
                                    ? warehouseNo
                                    : (widget.warehouses.isNotEmpty
                                          ? widget.warehouses.first
                                          : null),
                                items: widget.warehouses
                                    .map(
                                      (w) => DropdownMenuItem(
                                        value: w,
                                        child: Row(
                                          children: [
                                            Container(
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(
                                                color: colorScheme
                                                    .tertiaryContainer
                                                    .withOpacity(0.6),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Icon(
                                                Icons.warehouse_rounded,
                                                size: 16,
                                                color: colorScheme
                                                    .onTertiaryContainer,
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(child: Text(w)),
                                          ],
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: widget.warehouses.isEmpty
                                    ? null
                                    : (v) => setState(
                                        () => warehouseNo = (v ?? '').trim(),
                                      ),
                                decoration: InputDecoration(
                                  labelText: 'Warehouse *',
                                  prefixIcon: Container(
                                    margin: const EdgeInsets.all(12),
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: colorScheme.primaryContainer
                                          .withOpacity(0.5),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Icon(
                                      Icons.warehouse_rounded,
                                      size: 20,
                                    ),
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colorScheme.outlineVariant,
                                    ),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(16),
                                    borderSide: BorderSide(
                                      color: colorScheme.primary,
                                      width: 2,
                                    ),
                                  ),
                                  filled: true,
                                  fillColor: colorScheme.surface,
                                ),
                                validator: (v) => (v == null || v.isEmpty)
                                    ? 'Required'
                                    : null,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 24),

                        // Form Fields Grid
                        Wrap(
                          runSpacing: 20,
                          spacing: 20,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: isMobile
                                    ? double.infinity
                                    : (screenWidth - 108) / 2,
                              ),
                              child: _buildFormField(
                                label: 'Item Name *',
                                icon: Icons.inventory_rounded,
                                controller: itemNameController,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Required'
                                    : null,
                                onSaved: (v) => itemName = v?.trim() ?? '',
                                hintText: 'Enter item name',
                                autocompleteOptions: widget.itemHistory,
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: isMobile
                                    ? double.infinity
                                    : (screenWidth - 108) / 2,
                              ),
                              child: _buildFormField(
                                label: 'Quantity *',
                                icon: Icons.numbers_rounded,
                                controller: quantityController,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Required'
                                    : null,
                                onSaved: (v) => quantityRaw = v?.trim() ?? '',
                                keyboardType: TextInputType.text,
                                hintText: 'e.g., 10, 10 boxes, 3.5 kg',
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: isMobile
                                    ? double.infinity
                                    : (screenWidth - 108) / 2,
                              ),
                              child: _buildFormField(
                                label: 'Stock Brought By *',
                                icon: Icons.person_rounded,
                                controller: stockBroughtByController,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Required'
                                    : null,
                                onSaved: (v) =>
                                    stockBroughtBy = v?.trim() ?? '',
                                hintText: 'Person who brought stock',
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: isMobile
                                    ? double.infinity
                                    : (screenWidth - 108) / 2,
                              ),
                              child: _buildFormField(
                                label: 'Slip Signature By *',
                                icon: Icons.verified_user_rounded,
                                controller: slipSignatureByController,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Required'
                                    : null,
                                onSaved: (v) =>
                                    slipSignatureBy = v?.trim() ?? '',
                                hintText: 'Person who signed slip',
                              ),
                            ),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minWidth: isMobile
                                    ? double.infinity
                                    : (screenWidth - 108) / 2,
                              ),
                              child: _buildFormField(
                                label: 'Date *',
                                icon: Icons.calendar_today_rounded,
                                controller: dateController,
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Required'
                                    : null,
                                onSaved: (v) =>
                                    dateISO = (v?.trim().isEmpty ?? true)
                                    ? _today()
                                    : v!.trim(),
                                readOnly: true,
                                onTap: () async {
                                  final now = DateTime.now();
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: now,
                                    firstDate: DateTime(now.year - 5),
                                    lastDate: DateTime(now.year + 5),
                                  );
                                  if (picked != null) {
                                    final d = picked
                                        .toIso8601String()
                                        .split('T')
                                        .first;
                                    setState(() => dateISO = d);
                                    dateController.text = d;
                                  }
                                },
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 32),

                        // Submit Button
                        SizedBox(
                          width: double.infinity,
                          height: 56,
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: _showSuccess
                                ? ScaleTransition(
                                    scale: _successScaleAnimation,
                                    child: Container(
                                      key: const ValueKey('success'),
                                      decoration: BoxDecoration(
                                        gradient: const LinearGradient(
                                          colors: [
                                            Colors.green,
                                            Color(0xFF2E7D32),
                                          ],
                                        ),
                                        borderRadius: BorderRadius.circular(16),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.green.withOpacity(
                                              0.4,
                                            ),
                                            offset: const Offset(0, 6),
                                            blurRadius: 16,
                                          ),
                                        ],
                                      ),
                                      child: const Center(
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              Icons.check_circle_rounded,
                                              color: Colors.white,
                                              size: 28,
                                            ),
                                            SizedBox(width: 12),
                                            Text(
                                              'Saved Successfully!',
                                              style: TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 16,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  )
                                : FilledButton.icon(
                                    key: const ValueKey('submit'),
                                    onPressed: (_saving || noWarehouses)
                                        ? null
                                        : _save,
                                    icon: _saving
                                        ? const SizedBox(
                                            width: 24,
                                            height: 24,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.5,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.save_rounded,
                                            size: 24,
                                          ),
                                    label: Text(
                                      noWarehouses
                                          ? 'Add Warehouse First'
                                          : (_saving
                                                ? 'Saving...'
                                                : 'Save Entry'),
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(56),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      elevation: 0,
                                      disabledBackgroundColor:
                                          colorScheme.surfaceVariant,
                                      disabledForegroundColor:
                                          colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_animationController == null) return _buildContent(context);
    return AnimatedBuilder(
      animation: _animationController!,
      builder: (context, child) => FadeTransition(
        opacity: _fadeAnimation!,
        child: SlideTransition(position: _slideAnimation!, child: child),
      ),
      child: _buildContent(context),
    );
  }
}
