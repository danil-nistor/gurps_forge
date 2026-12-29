import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import 'armor_data.dart';
import 'calculator_service.dart';
import 'kit_state.dart';
import 'models.dart';


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final kitState = KitState();
  await kitState.loadPresets();

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    final window = WindowManager.instance.getCurrent();
    if (window != null) {
      window.title = 'GURPS Forge';
      window.minimumSize = const Size(680, 500).toNative();
      window.titleBarStyle = TitleBarStyle.hidden;
      window.show();
    }
  }

  runApp(
    ChangeNotifierProvider.value(
      value: kitState,
      child: const GurpsArmorApp(),
    ),
  );
}

class GurpsArmorApp extends StatelessWidget {
  const GurpsArmorApp({super.key});

  @override
  Widget build(BuildContext context) {
    final darkOverride = context.select<KitState, bool?>((s) => s.isDarkModeOverride);
    final themeMode = darkOverride == null
        ? ThemeMode.system
        : (darkOverride ? ThemeMode.dark : ThemeMode.light);

    return MaterialApp(
      title: 'GURPS Forge',
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      builder: (context, child) {
        final useCustomTitleBar =
            !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
        if (!useCustomTitleBar) {
          return child ?? const SizedBox.shrink();
        }
        return DragToResizeArea(
          child: Column(
            children: [
              SizedBox(
                height: 36,
                child: 
                  WindowCaption(
                    brightness: Theme.of(context).brightness,
                    backgroundColor: Theme.of(context).colorScheme.surface,
                    title: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.shield_outlined,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        const Text('GURPS Forge'),
                      ],
                    ),
                  ),
              ),
              Expanded(child: child ?? const SizedBox.shrink()),
            ],
          ),
        );
      },
      home: const ArmorDashboardScreen(),
    );
  }
}

class ArmorDashboardScreen extends StatelessWidget {
  const ArmorDashboardScreen({super.key});

  Future<void> _openSavePresetDialog(BuildContext context) async {
    final state = context.read<KitState>();
    if (state.layers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала добавьте хотя бы один слой брони')),
      );
      return;
    }

    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _SavePresetDialog(),
    );
    if (name == null || name.isEmpty) return;

    await state.saveCurrentAsPreset(name);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Пресет «$name» сохранён')),
      );
    }
  }

  void _openPresetsBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => Consumer<KitState>(
        builder: (ctx, state, _) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Сохранённые комплекты',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openSavePresetDialog(context);
                        },
                        icon: const Icon(Icons.save),
                        label: const Text('Сохранить текущий'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (state.presets.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('Сохранённых пресетов пока нет.'),
                    )
                  else
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: state.presets.length,
                        itemBuilder: (_, idx) {
                          final preset = state.presets[idx];
                          return ListTile(
                            title: Text(
                              preset.name,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              'ТУ ${preset.campaignTl} • Слоёв: ${preset.layers.length}',
                            ),
                            onTap: () {
                              state.applyPreset(preset);
                              Navigator.of(ctx).pop();
                            },
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => state.deletePreset(idx),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openLayerEditor(
    BuildContext context, {
    ArmorLayer? existingLayer,
    int? editIndex,
  }) async {
    final state = context.read<KitState>();
    final resultLayer = await Navigator.of(context).push<ArmorLayer>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => LayerBuilderScreen(
          campaignTl: state.campaignTl,
          layerNumber: editIndex != null ? editIndex + 1 : state.layers.length + 1,
          initialLayer: existingLayer,
        ),
      ),
    );
    if (resultLayer != null) {
      if (editIndex != null) {
        state.updateLayer(editIndex, resultLayer);
      } else {
        state.addLayer(resultLayer);
      }
    }
  }

  Future<void> _openGcsExportDialog(BuildContext context) async {
    final state = context.read<KitState>();
    if (state.layers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала добавьте хотя бы один слой брони')),
      );
      return;
    }

    final copied = await showDialog<bool>(
      context: context,
      builder: (_) => _GcsExportDialog(
        layers: state.layers,
        campaignTl: state.campaignTl,
        roundStats: state.roundStats,
      ),
    );

    if (copied == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('XML скопирован в буфер обмена!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<KitState>();
    final pendingError = state.consumePendingError();
    if (pendingError != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(pendingError)),
          );
        }
      });
    }

    final result = state.result;
    final hasTlMismatch = state.hasTlMismatch;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('GURPS Forge'),
          actions: [
            Builder(
              builder: (ctx) {
                final isDarkNow = Theme.of(ctx).brightness == Brightness.dark;
                return IconButton(
                  tooltip: isDarkNow ? 'Светлая тема' : 'Тёмная тема',
                  icon: Icon(
                    isDarkNow ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  ),
                  onPressed: () => state.setDarkMode(!isDarkNow),
                );
              },
            ),
            IconButton(
              tooltip: 'Экспорт в GCS (XML)',
              icon: const Icon(Icons.code),
              onPressed: () => _openGcsExportDialog(context),
            ),
            IconButton(
              tooltip: 'Пресеты комплектов',
              icon: const Icon(Icons.bookmarks_outlined),
              onPressed: () => _openPresetsBottomSheet(context),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Row(
                children: [
                  DropdownButton<int>(
                    value: state.campaignTl,
                    underline: const SizedBox(),
                    items: List.generate(7, (i) => i + 6)
                        .map((tl) => DropdownMenuItem(value: tl, child: Text('ТУ $tl')))
                        .toList(),
                    onChanged: (val) {
                      if (val != null) state.setCampaignTl(val);
                    },
                  ),
                ],
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.layers), text: 'Слои брони'),
              Tab(icon: Icon(Icons.accessibility_new), text: 'Сводка по зонам'),
            ],
          ),
        ),
        body: Column(
          children: [
            if (hasTlMismatch)
              Container(
                width: double.infinity,
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(
                  'Внимание: в комплекте есть материалы выше ТУ ${state.campaignTl}!',
                  style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
                ),
              ),
            _SummaryHeaderCard(
              result: result,
              roundStats: state.roundStats,
              onRoundStatsChanged: state.setRoundStats,
            ),
            Expanded(
              child: TabBarView(
                children: [
                  _LayersTab(
                    layers: state.layers,
                    campaignTl: state.campaignTl,
                    roundStats: state.roundStats,
                    onEdit: (idx) => _openLayerEditor(
                      context,
                      existingLayer: state.layers[idx],
                      editIndex: idx,
                    ),
                    onDelete: state.removeLayer,
                  ),
                  _ZonesTab(result: result),
                ],
              ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _openLayerEditor(context),
          icon: const Icon(Icons.add),
          label: Text('Добавить слой #${state.layers.length + 1}'),
        ),
      ),
    );
  }
}

class _SummaryHeaderCard extends StatelessWidget {
  final ArmorCalculationResult result;
  final bool roundStats;
  final ValueChanged<bool> onRoundStatsChanged;

  const _SummaryHeaderCard({
    required this.result,
    required this.roundStats,
    required this.onRoundStatsChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final totalW = ArmorCalculatorService.formatWeight(result.totalWeight, roundStats: roundStats);
    final totalP = ArmorCalculatorService.formatPrice(result.totalPrice, roundStats: roundStats);
    final headW = ArmorCalculatorService.formatWeight(result.headWeight, roundStats: roundStats);

    return Card(
      margin: const EdgeInsets.all(12),
      color: colors.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _MetricTile(label: 'Вес', value: '$totalW фнт'),
                _MetricTile(label: 'Цена', value: '\$$totalP'),
                _MetricTile(
                  label: 'Штраф DX',
                  value: '-${result.finalDxPenalty}',
                  valueColor: result.finalDxPenalty > 0 ? colors.error : colors.primary,
                ),
                _MetricTile(
                  label: 'Holdout',
                  value: result.unhideableKit ? 'Нельзя' : '-${result.worstHoldoutPenalty}',
                  valueColor: result.unhideableKit ? colors.error : null,
                ),
              ],
            ),
            const Divider(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: result.headWeight > 0
                      ? Text(
                          'Голова: $headW фнт'
                          '${result.headWeightPenalty > 0 ? " (штраф -${result.headWeightPenalty} к DX/Per)" : ""}',
                          style: Theme.of(context).textTheme.bodySmall,
                        )
                      : const SizedBox.shrink(),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Округлять вес/цену (2 зн. цифры)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      height: 28,
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: Switch(
                          value: roundStats,
                          onChanged: onRoundStatsChanged,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _MetricTile({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: valueColor,
              ),
        ),
      ],
    );
  }
}

class _LayersTab extends StatelessWidget {
  final List<ArmorLayer> layers;
  final int campaignTl;
  final bool roundStats;
  final void Function(int) onEdit;
  final void Function(int) onDelete;

  const _LayersTab({
    required this.layers,
    required this.campaignTl,
    required this.roundStats,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    if (layers.isEmpty) {
      return const Center(
        child: Text('Слои ещё не добавлены.\nНажмите «+ Добавить слой», чтобы начать.'),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
      itemCount: layers.length,
      itemBuilder: (context, index) {
        final layer = layers[index];
        final (w, p) = ArmorCalculatorService.calcLayerTotals(layer, campaignTl, roundStats: roundStats);
        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onEdit(index),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Слой #${index + 1}: ${layer.titleSummary}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Редактировать слой',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => onEdit(index),
                      ),
                      IconButton(
                        tooltip: 'Удалить слой',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => onDelete(index),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (layer.tacticalWebbing) const Chip(label: Text('MOLLE')),
                      if (layer.insertedInPrev) const Chip(label: Text('В плитнике')),
                    ],
                  ),
                  const Divider(),
                  ...layer.parts.map((part) {
                    final thickMm = (part.dr / part.material.drPerInch) * 25.4;
                    final hardTag = part.hardened > 0 ? ', Hardened ${part.hardened}' : '';
                    final matTag = layer.isUniformMaterial
                        ? ''
                        : ' — ${part.material.name} (${part.construction.name})';
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '• ${part.partName} [${part.tag}]: DR ${part.dr} (${thickMm.toStringAsFixed(1)} мм)$matTag$hardTag',
                      ),
                    );
                  }),
                  const SizedBox(height: 6),
                  Text(
                    'Итого по слою: ${ArmorCalculatorService.formatWeight(w, roundStats: roundStats)} фнт | \$${ArmorCalculatorService.formatPrice(p, roundStats: roundStats)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ZonesTab extends StatelessWidget {
  final ArmorCalculationResult result;

  const _ZonesTab({required this.result});

  String _modeSuffix(String? mode) {
    switch (mode) {
      case 'lasers_only':
        return ' (только от лазеров)';
      case 'burn_only':
        return ' (полн. от огня/жара burn)';
      case 'cr_only':
        return ' (полн. от дробящего cr)';
      case 'pi_cut':
        return ' (полн. от pi/cut)';
      case 'pi_cut_imp':
        return ' (полн. от pi/cut/imp)';
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (result.zones.isEmpty) {
      return const Center(child: Text('Нет защищённых зон.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 80),
      itemCount: result.zones.length,
      itemBuilder: (context, index) {
        final z = result.zones[index];
        final sumMm = z.totalInch * 25.4;
        final comfMm = z.comfortInch * 25.4;
        final isOverComfort = sumMm > comfMm;
        final drText = z.drOther != z.drMain ? '${z.drMain}/${z.drOther}' : '${z.drMain}';

        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ExpansionTile(
            title: Text(
              '${z.zoneName} [${z.subZone}] — DR $drText${z.damageTypeNote}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Толщина: ${sumMm.toStringAsFixed(1)} / ${comfMm.toStringAsFixed(1)} мм'
                  '${isOverComfort ? " (превышен комфорт!)" : ""}',
                  style: TextStyle(color: isOverComfort ? Theme.of(context).colorScheme.error : null),
                ),
                Text('DX: -${z.dxPenalty} | ${z.holdoutStatus}'),
              ],
            ),
            children: z.layers.map((l) {
              final lDr = l.drOther != l.drMain ? '${l.drMain}/${l.drOther}' : '${l.drMain}';
              return ListTile(
                dense: true,
                title: Text('Слой #${l.layerNum}: ${l.matName} (${l.constName})'),
                subtitle: Text('DR $lDr${_modeSuffix(l.specialMode)} • ${(l.inch * 25.4).toStringAsFixed(1)} мм'),
              );
            }).toList(),
          ),
        );
      },
    );
  }
}

// ================= ЭКРАН ДОБАВЛЕНИЯ / РЕДАКТИРОВАНИЯ СЛОЯ =================

class LayerBuilderScreen extends StatefulWidget {
  final int campaignTl;
  final int layerNumber;
  final ArmorLayer? initialLayer;

  const LayerBuilderScreen({
    super.key,
    required this.campaignTl,
    required this.layerNumber,
    this.initialLayer,
  });

  @override
  State<LayerBuilderScreen> createState() => _LayerBuilderScreenState();
}

class _LayerBuilderScreenState extends State<LayerBuilderScreen> {
  final List<ConfiguredPart> _selectedParts = [];
  bool _isUniformMaterial = true;
  bool _tacticalWebbing = false;
  bool _insertedInPrev = false;

  ArmorMaterial? _sharedMaterial;
  ConstructionType? _sharedConstruction;
  int _sharedHardened = 0;

  @override
  void initState() {
    super.initState();
    final init = widget.initialLayer;
    if (init != null) {
      _selectedParts.addAll(init.parts);
      _isUniformMaterial = init.isUniformMaterial;
      _tacticalWebbing = init.tacticalWebbing;
      _insertedInPrev = init.insertedInPrev;
      if (_isUniformMaterial && _selectedParts.isNotEmpty) {
        _sharedMaterial = _selectedParts.first.material;
        _sharedConstruction = _selectedParts.first.construction;
        _sharedHardened = _selectedParts.first.hardened;
      }
      _syncAndRevalidate();
    }
  }

  ArmorMaterial get _fallbackMaterial =>
      allMaterials.firstWhere((m) => m.tl <= widget.campaignTl, orElse: () => allMaterials.first);

  ConstructionType _defaultConstFor(ArmorMaterial mat, BodyPartSpec spec) {
    final valid = ArmorCalculatorService.getValidConstructionsForParts([spec], mat);
    return valid.isNotEmpty ? valid.first : constructionsMap.values.first;
  }

  List<ArmorMaterial> get _sharedValidMaterials {
    final specs = _selectedParts.map((p) => bodyPartsMap[p.partName]!).toList();
    return ArmorCalculatorService.getValidMaterialsForParts(specs, widget.campaignTl);
  }

  List<ConstructionType> get _sharedValidConstructions {
    if (_sharedMaterial == null) return [];
    final specs = _selectedParts.map((p) => bodyPartsMap[p.partName]!).toList();
    return ArmorCalculatorService.getValidConstructionsForParts(specs, _sharedMaterial!);
  }

  void _togglePart(BodyPartSpec spec) {
    setState(() {
      final existingIdx = _selectedParts.indexWhere((p) => p.partName == spec.name);
      if (existingIdx >= 0) {
        _selectedParts.removeAt(existingIdx);
      } else {
        final defaultTag = spec.type == 'fb' ? 'Full' : (spec.type == 'pair' ? 'Pair' : 'Full');
        final validMats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);
        final initMat = (_isUniformMaterial && _sharedMaterial != null)
            ? _sharedMaterial!
            : (validMats.isNotEmpty ? validMats.first : _fallbackMaterial);
        final initConst = (_isUniformMaterial && _sharedConstruction != null)
            ? _sharedConstruction!
            : _defaultConstFor(initMat, spec);
        final initDr = ArmorCalculatorService.getMinDr(initMat);

        _selectedParts.add(ConfiguredPart(
          partName: spec.name,
          mult: 1.0,
          tag: defaultTag,
          dr: initDr,
          material: initMat,
          construction: initConst,
          hardened: _isUniformMaterial ? _sharedHardened : 0,
        ));
      }
      _syncAndRevalidate();
    });
  }

  void _syncAndRevalidate() {
    if (_isUniformMaterial) {
      final validMats = _sharedValidMaterials;
      if (_sharedMaterial != null && !validMats.contains(_sharedMaterial)) {
        _sharedMaterial = validMats.isNotEmpty ? validMats.first : null;
      }
      _sharedMaterial ??= validMats.isNotEmpty ? validMats.first : null;

      if (_sharedMaterial != null) {
        final validConsts = _sharedValidConstructions;
        if (_sharedConstruction == null || !validConsts.contains(_sharedConstruction)) {
          _sharedConstruction = validConsts.isNotEmpty ? validConsts.first : null;
        }
      } else {
        _sharedConstruction = null;
      }

      if (_sharedMaterial != null && _sharedConstruction != null) {
        for (int i = 0; i < _selectedParts.length; i++) {
          _selectedParts[i] = _selectedParts[i].copyWith(
            material: _sharedMaterial!,
            construction: _sharedConstruction!,
            hardened: _sharedMaterial!.canHardened ? _sharedHardened : 0,
          );
        }
      }
    }

    for (int i = 0; i < _selectedParts.length; i++) {
      final p = _selectedParts[i];
      final spec = bodyPartsMap[p.partName]!;
      final minDr = ArmorCalculatorService.getMinDr(p.material);
      final maxDr = ArmorCalculatorService.getMaxDr(p.material, p.construction, spec);
      if (maxDr >= minDr) {
        _selectedParts[i] = p.copyWith(dr: p.dr.clamp(minDr, maxDr));
      }
    }

    final hasTorso = _selectedParts.any(
      (p) => {'Chest', 'Abdomen', 'Vitals (Trauma Plate)'}.contains(p.partName),
    );
    if (!hasTorso) {
      _tacticalWebbing = false;
    }

    final canInsertInPrev = widget.layerNumber > 1 &&
        _selectedParts.any(
          (p) =>
              p.material.kind == 'rigid' &&
              {'Chest', 'Abdomen', 'Groin', 'Vitals (Trauma Plate)'}.contains(p.partName),
        );
    if (!canInsertInPrev) {
      _insertedInPrev = false;
    }
  }

  bool get _canSave {
    if (_selectedParts.isEmpty) return false;
    if (_isUniformMaterial && (_sharedMaterial == null || _sharedConstruction == null)) {
      return false;
    }
    for (final p in _selectedParts) {
      final spec = bodyPartsMap[p.partName]!;
      final minDr = ArmorCalculatorService.getMinDr(p.material);
      final maxDr = ArmorCalculatorService.getMaxDr(p.material, p.construction, spec);
      if (maxDr < minDr) return false;
    }
    return true;
  }

  void _save() {
    Navigator.of(context).pop(
      ArmorLayer(
        id: widget.initialLayer?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        isUniformMaterial: _isUniformMaterial,
        tacticalWebbing: _tacticalWebbing,
        insertedInPrev: _insertedInPrev,
        parts: List.unmodifiable(_selectedParts),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sharedMats = _sharedValidMaterials;
    final sharedConsts = _sharedValidConstructions;
    final isEditing = widget.initialLayer != null;

    return Scaffold(
      appBar: AppBar(
        title: Text('${isEditing ? "Редактирование слоя" : "Новый слой"} #${widget.layerNumber} (ТУ ${widget.campaignTl})'),
        actions: [
          TextButton(
            onPressed: _canSave ? _save : null,
            child: const Text('СОХРАНИТЬ', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('1. Выберите зоны тела', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: bodyPartsMap.values.map((spec) {
              final isSelected = _selectedParts.any((p) => p.partName == spec.name);
              return FilterChip(
                label: Text('${spec.name} (${spec.area})'),
                selected: isSelected,
                onSelected: (_) => _togglePart(spec),
              );
            }).toList(),
          ),
          if (_selectedParts.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('2. Режим выбора материалов', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, icon: Icon(Icons.layers), label: Text('Общий на весь слой')),
                ButtonSegment(value: false, icon: Icon(Icons.tune), label: Text('Свой для каждой зоны')),
              ],
              selected: {_isUniformMaterial},
              onSelectionChanged: (set) {
                setState(() {
                  _isUniformMaterial = set.first;
                  _syncAndRevalidate();
                });
              },
            ),
          ],

          if (_selectedParts.isNotEmpty && _isUniformMaterial) ...[
            const SizedBox(height: 16),
            const Text('3. Общий материал и конструкция', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (sharedMats.isEmpty)
              Text(
                'Нет единого материала, подходящего одновременно для всех выбранных зон. Переключитесь в режим «Свой для каждой зоны».',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else ...[
              DropdownButtonFormField<ArmorMaterial>(
                key: ValueKey('shared_${_sharedMaterial?.name ?? "none"}_${widget.campaignTl}'),
                isExpanded: true,
                initialValue: _sharedMaterial,
                icon: const Icon(Icons.keyboard_arrow_down),
                decoration: InputDecoration(
                  labelText: 'Выбрать материал',
                  prefixIcon: const Icon(Icons.shield_outlined),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                ),
                items: sharedMats.map((m) {
                  final effCm = m.effectiveCm(widget.campaignTl);
                  return DropdownMenuItem(
                    value: m,
                    child: Text(
                      '${m.name} [ТУ${m.tl}] — ${m.drPerInch} DR/in, WM ${m.wm}, CM \$$effCm',
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (val) {
                  setState(() {
                    _sharedMaterial = val;
                    _syncAndRevalidate();
                  });
                },
              ),
              if (_sharedMaterial != null) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 10),
                  child: Text(_sharedMaterial!.notes, style: Theme.of(context).textTheme.bodySmall),
                ),
                SegmentedButton<ConstructionType>(
                  segments: sharedConsts
                      .map((c) => ButtonSegment(value: c, label: Text(c.name)))
                      .toList(),
                  selected: _sharedConstruction != null ? {_sharedConstruction!} : {},
                  onSelectionChanged: (set) {
                    setState(() {
                      _sharedConstruction = set.first;
                      _syncAndRevalidate();
                    });
                  },
                ),
                if (_sharedMaterial!.canHardened) ...[
                  const SizedBox(height: 8),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Уровень Hardened (общий)'),
                    trailing: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('0')),
                        ButtonSegment(value: 1, label: Text('1')),
                        ButtonSegment(value: 2, label: Text('2')),
                      ],
                      selected: {_sharedHardened},
                      onSelectionChanged: (s) {
                        setState(() {
                          _sharedHardened = s.first;
                          _syncAndRevalidate();
                        });
                      },
                    ),
                  ),
                ],
              ],
            ],
          ],

          if (_selectedParts.isNotEmpty) ...[
            const SizedBox(height: 20),
            Text(
              _isUniformMaterial ? '4. Настройка DR и охвата по зонам' : '3. Материал и DR для каждой зоны',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            ..._selectedParts.asMap().entries.map((entry) {
              final idx = entry.key;
              final p = entry.value;
              return _ZoneConfigCard(
                key: ValueKey(p.partName),
                part: p,
                campaignTl: widget.campaignTl,
                isUniformMaterial: _isUniformMaterial,
                onChanged: (updated) {
                  setState(() => _selectedParts[idx] = updated);
                },
              );
            }),
            const SizedBox(height: 12),
            const Text('Модификаторы слоя', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_selectedParts.any((p) => {'Chest', 'Abdomen', 'Vitals (Trauma Plate)'}.contains(p.partName)))
              SwitchListTile(
                title: const Text('Тактические подсумки / MOLLE'),
                subtitle: const Text('+2 к штрафу Holdout на торс'),
                value: _tacticalWebbing,
                onChanged: (v) => setState(() => _tacticalWebbing = v),
              ),
            if (widget.layerNumber > 1 &&
                _selectedParts.any((p) =>
                    p.material.kind == 'rigid' &&
                    {'Chest', 'Abdomen', 'Groin', 'Vitals (Trauma Plate)'}.contains(p.partName)))
              SwitchListTile(
                title: const Text('Вставлена в карман плитника'),
                subtitle: const Text('Считается единым слоем с предыдущим для штрафа DX'),
                value: _insertedInPrev,
                onChanged: (v) => setState(() => _insertedInPrev = v),
              ),
          ],
        ],
      ),
    );
  }
}

// ================= КАРТОЧКА ЗОНЫ С ДВУСТОРОННИМ РУЧНЫМ ВВОДОМ =================

class _ZoneConfigCard extends StatefulWidget {
  final ConfiguredPart part;
  final int campaignTl;
  final bool isUniformMaterial;
  final ValueChanged<ConfiguredPart> onChanged;

  const _ZoneConfigCard({
    super.key,
    required this.part,
    required this.campaignTl,
    required this.isUniformMaterial,
    required this.onChanged,
  });

  @override
  State<_ZoneConfigCard> createState() => _ZoneConfigCardState();
}

class _ZoneConfigCardState extends State<_ZoneConfigCard> {
  late final TextEditingController _drCtrl;
  late final TextEditingController _mmCtrl;
  late final TextEditingController _weightCtrl;
  late final TextEditingController _priceCtrl;

  late final FocusNode _drFocus;
  late final FocusNode _mmFocus;
  late final FocusNode _weightFocus;
  late final FocusNode _priceFocus;

  @override
  void initState() {
    super.initState();
    _drCtrl = TextEditingController();
    _mmCtrl = TextEditingController();
    _weightCtrl = TextEditingController();
    _priceCtrl = TextEditingController();

    _drFocus = FocusNode()..addListener(() { if (!_drFocus.hasFocus) _commitDr(); });
    _mmFocus = FocusNode()..addListener(() { if (!_mmFocus.hasFocus) _commitMm(); });
    _weightFocus = FocusNode()..addListener(() { if (!_weightFocus.hasFocus) _commitWeight(); });
    _priceFocus = FocusNode()..addListener(() { if (!_priceFocus.hasFocus) _commitPrice(); });

    _syncTextsFromPart(widget.part);
  }

  @override
  void didUpdateWidget(covariant _ZoneConfigCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.part != widget.part) {
      _syncTextsFromPart(widget.part);
    }
  }

  void _syncTextsFromPart(ConfiguredPart p) {
    final spec = bodyPartsMap[p.partName]!;
    final thickMm = (p.dr / p.material.drPerInch) * 25.4;
    final (w, price) = ArmorCalculatorService.calcPartStats(
      part: spec,
      mult: p.mult,
      dr: p.dr,
      mat: p.material,
      constType: p.construction,
      campaignTl: widget.campaignTl,
      hardened: p.hardened,
    );

    if (!_drFocus.hasFocus) _drCtrl.text = '${p.dr}';
    if (!_mmFocus.hasFocus) _mmCtrl.text = thickMm.toStringAsFixed(1);
    if (!_weightFocus.hasFocus) _weightCtrl.text = w.toStringAsFixed(2);
    if (!_priceFocus.hasFocus) _priceCtrl.text = price.toStringAsFixed(0);
  }

  double? _parseNumber(String text) => double.tryParse(text.trim().replaceAll(',', '.'));

  void _applyNewDr(int newDr) {
    final updated = widget.part.copyWith(dr: newDr);
    widget.onChanged(updated);
    _syncTextsFromPart(updated);
  }

  void _commitDr() {
    final p = widget.part;
    final spec = bodyPartsMap[p.partName]!;
    final minDr = ArmorCalculatorService.getMinDr(p.material);
    final maxDr = ArmorCalculatorService.getMaxDr(p.material, p.construction, spec);
    final val = _parseNumber(_drCtrl.text);
    if (val != null && maxDr >= minDr) {
      _applyNewDr(val.round().clamp(minDr, maxDr));
    } else {
      _syncTextsFromPart(p);
    }
  }

  void _commitMm() {
    final p = widget.part;
    final spec = bodyPartsMap[p.partName]!;
    final val = _parseNumber(_mmCtrl.text);
    if (val != null && val > 0) {
      final newDr = ArmorCalculatorService.drFromThicknessMm(
        mm: val,
        mat: p.material,
        constType: p.construction,
        part: spec,
      );
      _applyNewDr(newDr);
    } else {
      _syncTextsFromPart(p);
    }
  }

  void _commitWeight() {
    final p = widget.part;
    final spec = bodyPartsMap[p.partName]!;
    final val = _parseNumber(_weightCtrl.text);
    if (val != null && val > 0) {
      final newDr = ArmorCalculatorService.drFromWeight(
        targetWeight: val,
        part: spec,
        mult: p.mult,
        mat: p.material,
        constType: p.construction,
      );
      _applyNewDr(newDr);
    } else {
      _syncTextsFromPart(p);
    }
  }

  void _commitPrice() {
    final p = widget.part;
    final spec = bodyPartsMap[p.partName]!;
    final val = _parseNumber(_priceCtrl.text);
    if (val != null && val > 0) {
      final newDr = ArmorCalculatorService.drFromPrice(
        targetPrice: val,
        part: spec,
        mult: p.mult,
        mat: p.material,
        constType: p.construction,
        campaignTl: widget.campaignTl,
        hardened: p.hardened,
      );
      _applyNewDr(newDr);
    } else {
      _syncTextsFromPart(p);
    }
  }

  @override
  void dispose() {
    _drCtrl.dispose();
    _mmCtrl.dispose();
    _weightCtrl.dispose();
    _priceCtrl.dispose();
    _drFocus.dispose();
    _mmFocus.dispose();
    _weightFocus.dispose();
    _priceFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.part;
    final spec = bodyPartsMap[p.partName]!;
    final zoneValidMats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);
    final zoneValidConsts = ArmorCalculatorService.getValidConstructionsForParts([spec], p.material);

    final minDr = ArmorCalculatorService.getMinDr(p.material);
    final maxDr = ArmorCalculatorService.getMaxDr(p.material, p.construction, spec);
    final thickMm = (p.dr / p.material.drPerInch) * 25.4;
    final comfMm = spec.comfortMaxInch * 25.4;
    final isOverComfort = thickMm > comfMm;
    final maxMm = (p.construction.maxInch * spec.maxInchMult) * 25.4;


    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(p.partName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                if (spec.type == 'fb')
                  DropdownButton<String>(
                    value: p.tag,
                    items: const [
                      DropdownMenuItem(value: 'Front', child: Text('Перед (50%)')),
                      DropdownMenuItem(value: 'Back', child: Text('Спина (50%)')),
                      DropdownMenuItem(value: 'Full', child: Text('Полностью (100%)')),
                    ],
                    onChanged: (t) {
                      if (t != null) {
                        widget.onChanged(p.copyWith(tag: t, mult: t == 'Full' ? 1.0 : 0.5));
                      }
                    },
                  ),
                if (spec.type == 'pair')
                  DropdownButton<String>(
                    value: p.tag,
                    items: const [
                      DropdownMenuItem(value: 'Single', child: Text('Одна (50%)')),
                      DropdownMenuItem(value: 'Pair', child: Text('Обе (100%)')),
                    ],
                    onChanged: (t) {
                      if (t != null) {
                        widget.onChanged(p.copyWith(tag: t, mult: t == 'Pair' ? 1.0 : 0.5));
                      }
                    },
                  ),
              ],
            ),

            if (!widget.isUniformMaterial) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<ArmorMaterial>(
                key: ValueKey('zone_${p.partName}_${p.material.name}_${widget.campaignTl}'),
                isExpanded: true,
                initialValue: zoneValidMats.contains(p.material) ? p.material : null,
                icon: const Icon(Icons.keyboard_arrow_down),
                decoration: InputDecoration(
                  labelText: 'Выбрать материал',
                  prefixIcon: const Icon(Icons.shield_outlined),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.45),
                      width: 1.2,
                    ),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                items: zoneValidMats.map((m) {
                  final effCm = m.effectiveCm(widget.campaignTl);
                  return DropdownMenuItem(
                    value: m,
                    child: Text(
                      '${m.name} [ТУ${m.tl}] — ${m.drPerInch} DR/in, WM ${m.wm}, CM \$$effCm',
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (newMat) {
                  if (newMat == null) return;
                  final newConsts = ArmorCalculatorService.getValidConstructionsForParts([spec], newMat);
                  final nextConst = newConsts.contains(p.construction) ? p.construction : newConsts.first;
                  final newMin = ArmorCalculatorService.getMinDr(newMat);
                  final newMax = ArmorCalculatorService.getMaxDr(newMat, nextConst, spec);
                  final nextDr = newMax >= newMin ? p.dr.clamp(newMin, newMax) : newMin;
                  widget.onChanged(p.copyWith(
                    material: newMat,
                    construction: nextConst,
                    dr: nextDr,
                    hardened: newMat.canHardened ? p.hardened : 0,
                  ));
                },
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(p.material.notes, style: Theme.of(context).textTheme.bodySmall),
              ),
              SegmentedButton<ConstructionType>(
                segments: zoneValidConsts
                    .map((c) => ButtonSegment(value: c, label: Text(c.name)))
                    .toList(),
                selected: {p.construction},
                onSelectionChanged: (set) {
                  final nextConst = set.first;
                  final newMax = ArmorCalculatorService.getMaxDr(p.material, nextConst, spec);
                  final nextDr = newMax >= minDr ? p.dr.clamp(minDr, newMax) : minDr;
                  widget.onChanged(p.copyWith(construction: nextConst, dr: nextDr));
                },
              ),
              if (p.material.canHardened) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Hardened:'),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('0')),
                        ButtonSegment(value: 1, label: Text('1')),
                        ButtonSegment(value: 2, label: Text('2')),
                      ],
                      selected: {p.hardened},
                      onSelectionChanged: (s) => widget.onChanged(p.copyWith(hardened: s.first)),
                    ),
                  ],
                ),
              ],
            ],

            const SizedBox(height: 8),
            if (maxDr < minDr)
              Text(
                'Ошибка: макс. DR ($maxDr) меньше минимального ($minDr) для этой зоны!',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            else ...[
              Row(
                children: [
                  Text('мин $minDr', style: Theme.of(context).textTheme.bodySmall),
                  Expanded(
                    child: Slider(
                      value: p.dr.toDouble(),
                      min: minDr.toDouble(),
                      max: maxDr.toDouble(),
                      divisions: maxDr > minDr ? maxDr - minDr : null,
                      label: '${p.dr}',
                      onChanged: (val) => _applyNewDr(val.round()),
                    ),
                  ),
                  Text('макс $maxDr', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _drCtrl,
                      focusNode: _drFocus,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'DR',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _commitDr(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2, // немного расширим поле, чтобы поместилась длинная подпись
                    child: TextField(
                      controller: _mmCtrl,
                      focusNode: _mmFocus,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        label: Text(
                          'Толщ. (мм) | комф ${comfMm.toStringAsFixed(1)} | макс ${maxMm.toStringAsFixed(1)}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isOverComfort ? Theme.of(context).colorScheme.error : null,
                          ),
                        ),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _commitMm(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _weightCtrl,
                      focusNode: _weightFocus,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Вес (фнт)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _commitWeight(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      focusNode: _priceFocus,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Цена (\$)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _commitPrice(),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}


// ================= ДИАЛОГИ С КОРРЕКТНЫМ DISPOSE КОНТРОЛЛЕРОВ =================

class _SavePresetDialog extends StatefulWidget {
  const _SavePresetDialog();

  @override
  State<_SavePresetDialog> createState() => _SavePresetDialogState();
}

class _SavePresetDialogState extends State<_SavePresetDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Сохранить пресет'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Название комплекта',
          hintText: 'Например: Штурмовой скафандр ТУ10',
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}

class _GcsExportDialog extends StatefulWidget {
  final List<ArmorLayer> layers;
  final int campaignTl;
  final bool roundStats;

  const _GcsExportDialog({
    required this.layers,
    required this.campaignTl,
    required this.roundStats,
  });

  @override
  State<_GcsExportDialog> createState() => _GcsExportDialogState();
}

class _GcsExportDialogState extends State<_GcsExportDialog> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: 'Комплект брони ТУ ${widget.campaignTl}',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final trimmedName = _nameController.text.trim();
    final xmlCode = ArmorCalculatorService.exportToGcsXml(
      layers: widget.layers,
      campaignTl: widget.campaignTl,
      itemName: trimmedName.isEmpty ? 'Комплект брони' : trimmedName,
      roundStats: widget.roundStats,
    );

    return AlertDialog(
      title: const Text('Экспорт для GURPS Character Sheet'),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Название предмета в GCS',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            const Text(
              'Скопируйте код ниже и вставьте в таблицу снаряжения GCS (Ctrl+V):',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            Container(
              height: 260,
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  xmlCode,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Закрыть'),
        ),
        FilledButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: xmlCode));
            if (context.mounted) Navigator.of(context).pop(true);
          },
          icon: const Icon(Icons.copy),
          label: const Text('Копировать XML'),
        ),
      ],
    );
  }
}