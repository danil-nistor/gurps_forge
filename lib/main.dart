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
                child: WindowCaption(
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
        final flexMm = z.flexInch * 25.4;
        final flexLimMm = z.comfortInch * 25.4;
        final rigidMm = z.rigidInch * 25.4;
        final rigidLimMm = z.comfortRigidInch * 25.4;
        final loadPct = (z.comfortLoad * 100).round();
        final isOverComfort = z.comfortLoad > 1.0;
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
                  'Комфорт: $loadPct% '
                  '(гибк. ${flexMm.toStringAsFixed(1)}/${flexLimMm.toStringAsFixed(1)} мм, '
                  'жёстк. ${rigidMm.toStringAsFixed(1)}/${rigidLimMm.toStringAsFixed(1)} мм)'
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

class _DrHierarchyNode {
  final String name;
  final List<_DrHierarchyNode> children;
  final List<String> requiredLeaves;
  final List<String> allLeaves;

  const _DrHierarchyNode({
    required this.name,
    this.children = const [],
    required this.requiredLeaves,
    required this.allLeaves,
  });

  bool get isLeaf => children.isEmpty;
}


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
  static const Map<String, List<String>> _groupLeafZones = {
    'Abdomen': ['Abdomen', 'Groin'],
    'Torso': ['Chest', 'Abdomen', 'Groin'],
    'Arms': ['Shoulders', 'Upper Arms', 'Elbows', 'Forearms'],
    'Legs': ['Thighs', 'Knees', 'Shins'],
    'Full Suit (no H/F)': [
      'Neck',
      'Chest',
      'Abdomen',
      'Groin',
      'Shoulders',
      'Upper Arms',
      'Elbows',
      'Forearms',
      'Thighs',
      'Knees',
      'Shins',
    ],
  };

  static const Map<String, List<String>> _optionalOverlays = {
    'Face': ['Eyes'],
    'Chest': ['Vitals (Trauma Plate)'],
  };

  static const List<_DrHierarchyNode> _drForest = [
    _DrHierarchyNode(
      name: 'Skull',
      requiredLeaves: ['Skull'],
      allLeaves: ['Skull'],
    ),
    _DrHierarchyNode(
      name: 'Face',
      requiredLeaves: ['Face'],
      allLeaves: ['Face', 'Eyes'],
      children: [
        _DrHierarchyNode(name: 'Eyes', requiredLeaves: ['Eyes'], allLeaves: ['Eyes']),
      ],
    ),
    _DrHierarchyNode(
      name: 'Full Suit (no H/F)',
      requiredLeaves: [
        'Neck', 'Chest', 'Abdomen', 'Groin',
        'Shoulders', 'Upper Arms', 'Elbows', 'Forearms',
        'Thighs', 'Knees', 'Shins',
      ],
      allLeaves: [
        'Neck', 'Chest', 'Vitals (Trauma Plate)', 'Abdomen', 'Groin',
        'Shoulders', 'Upper Arms', 'Elbows', 'Forearms',
        'Thighs', 'Knees', 'Shins',
      ],
      children: [
        _DrHierarchyNode(name: 'Neck', requiredLeaves: ['Neck'], allLeaves: ['Neck']),
        _DrHierarchyNode(
          name: 'Torso',
          requiredLeaves: ['Chest', 'Abdomen', 'Groin'],
          allLeaves: ['Chest', 'Vitals (Trauma Plate)', 'Abdomen', 'Groin'],
          children: [
            _DrHierarchyNode(
              name: 'Chest',
              requiredLeaves: ['Chest'],
              allLeaves: ['Chest', 'Vitals (Trauma Plate)'],
              children: [
                _DrHierarchyNode(
                  name: 'Vitals (Trauma Plate)',
                  requiredLeaves: ['Vitals (Trauma Plate)'],
                  allLeaves: ['Vitals (Trauma Plate)'],
                ),
              ],
            ),
            _DrHierarchyNode(
              name: 'Abdomen',
              requiredLeaves: ['Abdomen'],
              allLeaves: ['Abdomen', 'Groin'],
              children: [
                _DrHierarchyNode(name: 'Groin', requiredLeaves: ['Groin'], allLeaves: ['Groin']),
              ],
            ),
          ],
        ),
        _DrHierarchyNode(
          name: 'Arms',
          requiredLeaves: ['Shoulders', 'Upper Arms', 'Elbows', 'Forearms'],
          allLeaves: ['Shoulders', 'Upper Arms', 'Elbows', 'Forearms'],
          children: [
            _DrHierarchyNode(name: 'Shoulders', requiredLeaves: ['Shoulders'], allLeaves: ['Shoulders']),
            _DrHierarchyNode(name: 'Upper Arms', requiredLeaves: ['Upper Arms'], allLeaves: ['Upper Arms']),
            _DrHierarchyNode(name: 'Elbows', requiredLeaves: ['Elbows'], allLeaves: ['Elbows']),
            _DrHierarchyNode(name: 'Forearms', requiredLeaves: ['Forearms'], allLeaves: ['Forearms']),
          ],
        ),
        _DrHierarchyNode(
          name: 'Legs',
          requiredLeaves: ['Thighs', 'Knees', 'Shins'],
          allLeaves: ['Thighs', 'Knees', 'Shins'],
          children: [
            _DrHierarchyNode(name: 'Thighs', requiredLeaves: ['Thighs'], allLeaves: ['Thighs']),
            _DrHierarchyNode(name: 'Knees', requiredLeaves: ['Knees'], allLeaves: ['Knees']),
            _DrHierarchyNode(name: 'Shins', requiredLeaves: ['Shins'], allLeaves: ['Shins']),
          ],
        ),
      ],
    ),
    _DrHierarchyNode(
      name: 'Hands',
      requiredLeaves: ['Hands'],
      allLeaves: ['Hands'],
    ),
    _DrHierarchyNode(
      name: 'Feet',
      requiredLeaves: ['Feet'],
      allLeaves: ['Feet'],
    ),
  ];

  static const TextStyle _chipLabelStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  final List<ConfiguredPart> _selectedParts = [];
  final Set<String> _expandedZoneGroups = {};
  final Set<String> _expandedDrNodes = {};
  final Set<String> _unlinkedNodes = {};
  final Map<String, ConfiguredPart> _groupBaselines = {};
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
      for (final p in init.parts) {
        for (final leafPart in _expandSavedPartToLeaves(p)) {
          if (!_selectedParts.any((e) => e.partName == leafPart.partName)) {
            _selectedParts.add(leafPart);
          }
        }
      }
      _isUniformMaterial = init.isUniformMaterial;
      _tacticalWebbing = init.tacticalWebbing;
      _insertedInPrev = init.insertedInPrev;
      if (_isUniformMaterial && _selectedParts.isNotEmpty) {
        _sharedMaterial = _selectedParts.first.material;
        _sharedConstruction = _selectedParts.first.construction;
        _sharedHardened = _selectedParts.first.hardened;
      }
      for (final entry in _groupLeafZones.entries) {
        if (entry.key == 'Full Suit (no H/F)') continue;
        if (_selectedParts.any((p) => entry.value.contains(p.partName))) {
          _expandedZoneGroups.add(entry.key);
        }
      }
      for (final entry in _optionalOverlays.entries) {
        if (_selectedParts.any((p) => entry.value.contains(p.partName))) {
          _expandedZoneGroups.add(entry.key);
        }
      }
      _syncAndRevalidate();
      _initUnlinkedNodesFromParts();
      _autoExpandOverriddenBranches(_drForest);
    }
  }

  ConfiguredPart? _findPart(String partName) {
    for (final p in _selectedParts) {
      if (p.partName == partName) return p;
    }
    return null;
  }

  List<ConfiguredPart> _expandSavedPartToLeaves(ConfiguredPart p) {
    final leaves = _groupLeafZones[p.partName];
    if (leaves == null) return [p];
    return leaves.map((leafName) {
      final spec = bodyPartsMap[leafName]!;
      final String leafTag;
      final double leafMult;
      if (spec.type == 'fb') {
        leafTag = (p.tag == 'Front' || p.tag == 'Back') ? p.tag : 'Full';
        leafMult = leafTag == 'Full' ? 1.0 : 0.5;
      } else if (spec.type == 'pair') {
        leafTag = p.tag == 'Single' ? 'Single' : 'Pair';
        leafMult = leafTag == 'Pair' ? 1.0 : 0.5;
      } else {
        leafTag = 'Full';
        leafMult = 1.0;
      }
      return ConfiguredPart(
        partName: leafName,
        mult: leafMult,
        tag: leafTag,
        dr: p.dr,
        material: p.material,
        construction: p.construction,
        hardened: p.hardened,
        isOverridden: false,
      );
    }).toList();
  }

  bool _autoExpandOverriddenBranches(List<_DrHierarchyNode> nodes) {
    bool anyOverridden = false;
    for (final node in nodes) {
      if (node.isLeaf) {
        final p = _findPart(node.name);
        if (p != null && p.isOverridden) anyOverridden = true;
      } else if (_autoExpandOverriddenBranches(node.children)) {
        _expandedDrNodes.add(node.name);
        anyOverridden = true;
      }
    }
    return anyOverridden;
  }

  String _fmtArea(double area) {
    final s = area.toStringAsFixed(2);
    if (s.endsWith('.00')) return s.substring(0, s.length - 3);
    if (s.endsWith('0')) return s.substring(0, s.length - 1);
    return s;
  }

  double _sumArea(Iterable<String> zoneNames) =>
      zoneNames.fold<double>(0.0, (sum, name) => sum + (bodyPartsMap[name]?.area ?? 0.0));

  double _selectedArea(Iterable<String> zoneNames) {
    final names = zoneNames.toSet();
    final hasVitals = _selectedParts.any((p) => p.partName == 'Vitals (Trauma Plate)');
    final vitalsArea = bodyPartsMap['Vitals (Trauma Plate)']?.area ?? 0.0;
    final hasEyes = _selectedParts.any((p) => p.partName == 'Eyes');
    final eyesArea = bodyPartsMap['Eyes']?.area ?? 0.0;
    double sum = 0.0;
    for (final name in names) {
      final isSelected = _selectedParts.any((p) => p.partName == name);
      final area = bodyPartsMap[name]?.area ?? 0.0;
      if (name == 'Chest') {
        if (isSelected && hasVitals) {
          sum += area;
        } else if (isSelected) {
          sum += (area - vitalsArea).clamp(0.0, area);
        } else if (hasVitals) {
          sum += vitalsArea;
        }
      } else if (name == 'Face') {
        if (isSelected && hasEyes) {
          sum += area;
        } else if (isSelected) {
          sum += (area - eyesArea).clamp(0.0, area);
        } else if (hasEyes) {
          sum += eyesArea;
        }
      } else if (isSelected) {
        sum += area;
      }
    }
    return sum;
  }

  String _dynamicAreaLabel(String groupName, List<String> leaves) {
    final maxArea = _sumArea(leaves);
    final selArea = _selectedArea(leaves);
    if (selArea == 0 || (maxArea - selArea).abs() < 0.001) {
      return '$groupName (${_fmtArea(maxArea)})';
    }
    return '$groupName (${_fmtArea(selArea)}/${_fmtArea(maxArea)})';
  }

  String _maxAreaLabel(String groupName, List<String> leaves) {
    final maxArea = _sumArea(leaves);
    final maxStr = _fmtArea(maxArea);
    final widestSel = maxArea.toStringAsFixed(2);
    return '$groupName ($widestSel/$maxStr)';
  }

  Widget _buildFixedWidthLabel(String label, String? reserveLabel) {
    if (reserveLabel == null) return Text(label, style: _chipLabelStyle);
    return Stack(
      alignment: Alignment.center,
      children: [
        Opacity(opacity: 0, child: Text(reserveLabel, style: _chipLabelStyle)),
        Text(label, style: _chipLabelStyle),
      ],
    );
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

  ConfiguredPart? _findParentTemplateFor(String leafName) {
    ConfiguredPart? search(_DrHierarchyNode node) {
      if (!node.allLeaves.contains(leafName)) return null;
      for (final child in node.children) {
        final deeper = search(child);
        if (deeper != null) return deeper;
      }
      for (final sibling in node.allLeaves) {
        if (sibling == leafName) continue;
        final existing = _findPart(sibling);
        if (existing != null) return existing;
      }
      return null;
    }

    for (final root in _drForest) {
      final found = search(root);
      if (found != null) return found;
    }
    return null;
  }

  void _togglePart(BodyPartSpec spec) {
    setState(() {
      final existingIdx = _selectedParts.indexWhere((p) => p.partName == spec.name);
      if (existingIdx >= 0) {
        _selectedParts.removeAt(existingIdx);
      } else {
        _addPartIfAbsent(spec);
      }
      _syncAndRevalidate();
    });
  }

  void _addPartIfAbsent(BodyPartSpec spec) {
    if (_selectedParts.any((p) => p.partName == spec.name)) return;
    final template = _findParentTemplateFor(spec.name);
    final defaultTag = spec.type == 'fb' ? 'Full' : (spec.type == 'pair' ? 'Pair' : 'Full');
    final validMats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);

    final initMat = (_isUniformMaterial && _sharedMaterial != null)
        ? _sharedMaterial!
        : (template != null && validMats.contains(template.material)
            ? template.material
            : (validMats.isNotEmpty ? validMats.first : _fallbackMaterial));

    final validConsts = ArmorCalculatorService.getValidConstructionsForParts([spec], initMat);
    final initConst = (_isUniformMaterial && _sharedConstruction != null)
        ? _sharedConstruction!
        : (template != null && validConsts.contains(template.construction)
            ? template.construction
            : _defaultConstFor(initMat, spec));

    final minDr = ArmorCalculatorService.getMinDr(initMat);
    final maxDr = ArmorCalculatorService.getMaxDr(initMat, initConst, spec);
    final baseDr = template != null ? template.dr : minDr;
    final initDr = maxDr >= minDr ? baseDr.clamp(minDr, maxDr) : minDr;

    _selectedParts.add(
      ConfiguredPart(
        partName: spec.name,
        mult: 1.0,
        tag: defaultTag,
        dr: initDr,
        material: initMat,
        construction: initConst,
        hardened: _isUniformMaterial ? _sharedHardened : (template?.hardened ?? 0),
        isOverridden: false,
      ),
    );
  }

  void _toggleWithChildren(String parentName, List<String> childNames) {
    final allTargets = [parentName, ...childNames];
    setState(() {
      final allSelected = allTargets.every((n) => _selectedParts.any((p) => p.partName == n));
      if (allSelected) {
        _selectedParts.removeWhere((p) => allTargets.contains(p.partName));
      } else {
        for (final name in allTargets) {
          final spec = bodyPartsMap[name];
          if (spec != null) _addPartIfAbsent(spec);
        }
        _expandedZoneGroups.add(parentName);
      }
      _syncAndRevalidate();
    });
  }

  void _toggleGroup(String groupName) {
    final leaves = _groupLeafZones[groupName];
    if (leaves == null) return;
    final targets = (groupName == 'Full Suit (no H/F)' || groupName == 'Torso')
        ? [...leaves, 'Vitals (Trauma Plate)']
        : leaves;
    setState(() {
      final allSelected = leaves.every((n) => _selectedParts.any((p) => p.partName == n));
      if (allSelected) {
        _selectedParts.removeWhere((p) => targets.contains(p.partName));
      } else {
        for (final name in targets) {
          final spec = bodyPartsMap[name];
          if (spec != null) _addPartIfAbsent(spec);
        }
        if (groupName == 'Full Suit (no H/F)') {
          _expandedZoneGroups.addAll(const ['Torso', 'Chest', 'Abdomen', 'Arms', 'Legs']);
        } else if (groupName == 'Torso') {
          _expandedZoneGroups.addAll(const ['Torso', 'Chest', 'Abdomen']);
        } else {
          _expandedZoneGroups.add(groupName);
        }
      }
      _syncAndRevalidate();
    });
  }

  Widget _buildZoneChip(BodyPartSpec spec, {bool compact = false}) {
    final isSelected = _selectedParts.any((p) => p.partName == spec.name);
    return FilterChip(
      label: Text('${spec.name} (${_fmtArea(spec.area)})', style: _chipLabelStyle),
      selected: isSelected,
      showCheckmark: false,
      visualDensity: compact ? VisualDensity.compact : null,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (_) => _togglePart(spec),
    );
  }

  Widget _buildInlineGroup({
    required String label,
    String? reserveLabel,
    required bool isSelected,
    required bool isPartial,
    required bool isExpanded,
    required VoidCallback onToggleSelect,
    required VoidCallback onToggleExpand,
    required List<Widget> children,
    bool compact = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: isExpanded ? 6 : 0, vertical: isExpanded ? 4 : 0),
      decoration: BoxDecoration(
        color: isExpanded ? colors.surfaceContainerHighest.withValues(alpha: 0.45) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: (isExpanded || isSelected || isPartial)
              ? colors.primary.withValues(alpha: 0.45)
              : colors.outlineVariant,
        ),
      ),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilterChip(
                label: _buildFixedWidthLabel(label, reserveLabel),
                selected: isSelected,
                showCheckmark: false,
                visualDensity: compact ? VisualDensity.compact : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                onSelected: (_) => onToggleSelect(),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: onToggleExpand,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                  child: Icon(
                    isExpanded ? Icons.chevron_left : Icons.chevron_right,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (isExpanded) ...[
            Container(width: 1, height: 22, color: colors.outlineVariant),
            ...children,
          ],
        ],
      ),
    );
  }

  Widget _buildOverlayGroupChip(String parentName, {bool compact = false}) {
    final spec = bodyPartsMap[parentName]!;
    final children = _optionalOverlays[parentName] ?? const [];
    final isParentSelected = _selectedParts.any((p) => p.partName == parentName);
    final anyChildSelected = children.any((n) => _selectedParts.any((p) => p.partName == n));
    final isExpanded = _expandedZoneGroups.contains(parentName);

    final isDynamicOverlay = parentName == 'Chest' || parentName == 'Face';
    final label = isDynamicOverlay
        ? _dynamicAreaLabel(parentName, [parentName])
        : '${spec.name} (${_fmtArea(spec.area)})';
    final reserveLabel = isDynamicOverlay
        ? _maxAreaLabel(parentName, [parentName])
        : null;

    return _buildInlineGroup(
      label: label,
      reserveLabel: reserveLabel,
      isSelected: isParentSelected,
      isPartial: anyChildSelected && !isParentSelected,
      isExpanded: isExpanded,
      compact: compact,
      onToggleSelect: () => _toggleWithChildren(parentName, children),
      onToggleExpand: () {
        setState(() {
          if (isExpanded) {
            _expandedZoneGroups.remove(parentName);
          } else {
            _expandedZoneGroups.add(parentName);
          }
        });
      },
      children: children.map((name) => _buildZoneChip(bodyPartsMap[name]!, compact: true)).toList(),
    );
  }

  Widget _buildLeafGroupChip(String groupName, {bool compact = false}) {
    final leaves = _groupLeafZones[groupName]!;
    final selectedCount = leaves.where((n) => _selectedParts.any((p) => p.partName == n)).length;
    final isSelected = groupName == 'Abdomen'
        ? _selectedParts.any((p) => p.partName == 'Abdomen')
        : selectedCount == leaves.length;
    final isPartial = selectedCount > 0 && !isSelected;
    final isExpanded = _expandedZoneGroups.contains(groupName);

    final List<String> childNames;
    if (groupName == 'Torso') {
      childNames = const ['Chest', 'Abdomen'];
    } else if (groupName == 'Abdomen') {
      childNames = const ['Groin'];
    } else {
      childNames = leaves;
    }

    return _buildInlineGroup(
      label: _dynamicAreaLabel(groupName, leaves),
      reserveLabel: _maxAreaLabel(groupName, leaves),
      isSelected: isSelected,
      isPartial: isPartial,
      isExpanded: isExpanded,
      compact: compact,
      onToggleSelect: () => _toggleGroup(groupName),
      onToggleExpand: () {
        setState(() {
          if (isExpanded) {
            _expandedZoneGroups.remove(groupName);
          } else {
            _expandedZoneGroups.add(groupName);
          }
        });
      },
      children: childNames.map((name) {
        if (_optionalOverlays.containsKey(name)) {
          return _buildOverlayGroupChip(name, compact: true);
        }
        if (name == 'Abdomen' && groupName == 'Torso') {
          return _buildLeafGroupChip('Abdomen', compact: true);
        }
        return _buildZoneChip(bodyPartsMap[name]!, compact: true);
      }).toList(),
    );
  }

  List<_DrHierarchyNode> _resolveTopLevelDrNodes(List<_DrHierarchyNode> nodes) {
    final result = <_DrHierarchyNode>[];
    for (final node in nodes) {
      final hasAll = node.requiredLeaves.every((leaf) => _selectedParts.any((p) => p.partName == leaf));
      if (hasAll) {
        result.add(node);
      } else if (!node.isLeaf) {
        result.addAll(_resolveTopLevelDrNodes(node.children));
      }
    }
    return result;
  }

  /// Сравнивает две уже адаптированные (clamped) части по их реальным параметрам.
  bool _sameAdaptedPart(ConfiguredPart a, ConfiguredPart b) {
    return a.material == b.material &&
        a.construction == b.construction &&
        a.dr == b.dr &&
        a.hardened == b.hardened &&
        a.tag == b.tag;
  }

  /// Выбирает базовую конфигурацию группы (самая частая среди её подзон;
  /// при равенстве приоритет у самой зоны-родителя).
  ConfiguredPart _pickGroupBaseline(_DrHierarchyNode node, List<ConfiguredPart> leaves) {
    final counts = <String, int>{};
    final samples = <String, ConfiguredPart>{};
    for (final p in leaves) {
      final key = '${p.material.name}|${p.construction.name}|${p.dr}|${p.hardened}|${p.tag}';
      counts[key] = (counts[key] ?? 0) + 1;
      samples.putIfAbsent(key, () => p);
    }
    String? bestKey;
    int bestCount = -1;
    final own = leaves.where((p) => p.partName == node.name);
    final ownKey = own.isNotEmpty
        ? '${own.first.material.name}|${own.first.construction.name}|${own.first.dr}|${own.first.hardened}|${own.first.tag}'
        : null;
    counts.forEach((key, count) {
      if (count > bestCount || (count == bestCount && key == ownKey)) {
        bestCount = count;
        bestKey = key;
      }
    });
    return samples[bestKey] ?? leaves.first;
  }

  ConfiguredPart _adaptPartToTarget(ConfiguredPart p, ConfiguredPart target) {
    final spec = bodyPartsMap[p.partName]!;
    final mats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);
    final nextMat = mats.contains(target.material) ? target.material : p.material;
    final consts = ArmorCalculatorService.getValidConstructionsForParts([spec], nextMat);
    final nextConst = consts.contains(target.construction) ? target.construction : p.construction;

    final minDr = ArmorCalculatorService.getMinDr(nextMat);
    final maxDr = ArmorCalculatorService.getMaxDr(nextMat, nextConst, spec);
    final nextDr = maxDr >= minDr ? target.dr.clamp(minDr, maxDr) : minDr;

    String nextTag = p.tag;
    double nextMult = p.mult;
    if (spec.type == 'fb' && {'Front', 'Back', 'Full'}.contains(target.tag)) {
      nextTag = target.tag;
      nextMult = nextTag == 'Full' ? 1.0 : 0.5;
    } else if (spec.type == 'pair') {
      if (target.tag == 'Single') {
        nextTag = 'Single';
        nextMult = 0.5;
      } else if (target.tag == 'Pair' || target.tag == 'Full') {
        nextTag = 'Pair';
        nextMult = 1.0;
      }
    }

    return p.copyWith(
      dr: nextDr,
      material: nextMat,
      construction: nextConst,
      hardened: nextMat.canHardened ? target.hardened : 0,
      tag: nextTag,
      mult: nextMult,
      isOverridden: false,
    );
  }

  /// Однократно заполняет _unlinkedNodes при открытии сохранённого слоя.
  /// Сравнивает с адаптированной версией предка, чтобы clamp по maxDr не
  /// считался ручным отвязыванием.
  void _initUnlinkedNodesFromParts() {
    _unlinkedNodes.clear();
    _groupBaselines.clear();

    void visit(_DrHierarchyNode node, {int depth = 0, ConfiguredPart? parentBaseline}) {
      final leaves = node.allLeaves.map(_findPart).whereType<ConfiguredPart>().toList();
      if (leaves.isEmpty) return;

      if (node.isLeaf) {
        final p = leaves.first;
        if (depth > 0 && parentBaseline != null) {
          final adapted = _adaptPartToTarget(p, parentBaseline);
          if (!_sameAdaptedPart(p, adapted)) {
            _unlinkedNodes.add(node.name);
          }
        }
        return;
      }

      final activeChildren = node.children
          .where((c) => c.allLeaves.any((l) => _selectedParts.any((p) => p.partName == l)))
          .toList();
      final ownPart = _findPart(node.name);
      if (activeChildren.isEmpty && ownPart != null) {
        if (depth > 0 && parentBaseline != null) {
          final adapted = _adaptPartToTarget(ownPart, parentBaseline);
          if (!_sameAdaptedPart(ownPart, adapted)) {
            _unlinkedNodes.add(node.name);
          }
        }
        return;
      }
      if (activeChildren.length == 1 && depth == 0 && ownPart == null) {
        visit(activeChildren.first, depth: 0);
        return;
      }

      final base = _pickGroupBaseline(node, leaves);
      _groupBaselines[node.name] = base;

      if (depth > 0 && parentBaseline != null) {
        final adaptedGroup = _adaptPartToTarget(base, parentBaseline);
        final ownDiff = ownPart != null && !_sameAdaptedPart(ownPart, _adaptPartToTarget(ownPart, parentBaseline));
        final baseDiff = !_sameAdaptedPart(base, adaptedGroup);
        if (ownDiff || baseDiff) {
          _unlinkedNodes.add(node.name);
        }
      }

      for (final child in activeChildren) {
        visit(child, depth: depth + 1, parentBaseline: base);
      }
    }

    for (final root in _resolveTopLevelDrNodes(_drForest)) {
      visit(root);
    }
  }

  /// Рекурсивно применяет [target] ко всем привязанным (не входящим в _unlinkedNodes)
  /// потомкам [node]. Останавливается на отвязанных промежуточных узлах.
  void _propagateToLinkedChildren(_DrHierarchyNode node, ConfiguredPart target) {
    final ownIdx = _selectedParts.indexWhere((p) => p.partName == node.name);
    if (ownIdx != -1) {
      _selectedParts[ownIdx] = _adaptPartToTarget(_selectedParts[ownIdx], target);
    }
    for (final child in node.children) {
      if (_unlinkedNodes.contains(child.name)) continue;
      if (child.isLeaf) {
        final idx = _selectedParts.indexWhere((p) => p.partName == child.name);
        if (idx != -1) {
          _selectedParts[idx] = _adaptPartToTarget(_selectedParts[idx], target);
        }
      } else {
        _groupBaselines[child.name] = target;
        _propagateToLinkedChildren(child, target);
      }
    }
  }

  void _applyGroupUpdate(
    _DrHierarchyNode groupNode,
    ConfiguredPart updated, {
    required bool isRoot,
  }) {
    setState(() {
      if (!isRoot) {
        _unlinkedNodes.add(groupNode.name);
      }
      _groupBaselines[groupNode.name] = updated;
      _propagateToLinkedChildren(groupNode, updated);
    });
  }

  /// Вариант А: возвращает привязку только для самого [node], обновляя его
  /// и привязанных к нему потомков; явно отвязанные внуки остаются со своими значениями.
  void _resetBranchOverrides(_DrHierarchyNode node, ConfiguredPart parentBaseline) {
    setState(() {
      _unlinkedNodes.remove(node.name);
      if (!node.isLeaf) {
        _groupBaselines[node.name] = parentBaseline;
        _propagateToLinkedChildren(node, parentBaseline);
      } else {
        final idx = _selectedParts.indexWhere((p) => p.partName == node.name);
        if (idx != -1) {
          _selectedParts[idx] = _adaptPartToTarget(_selectedParts[idx], parentBaseline);
        }
      }
    });
  }

  List<ConfiguredPart> _buildNormalizedPartsForSave() {
    final consumed = <String>{};
    final result = <ConfiguredPart>[];

    ConfiguredPart? tryCollapse(
      String groupName,
      List<String> leaves, {
      List<String> optionalOverlays = const [],
      List<String> nestedGroupNames = const [],
    }) {
      if (leaves.any(consumed.contains)) return null;
      if (_unlinkedNodes.contains(groupName)) return null;
      if (leaves.any(_unlinkedNodes.contains)) return null;
      if (nestedGroupNames.any(_unlinkedNodes.contains)) return null;

      final items = <ConfiguredPart>[];
      for (final leaf in leaves) {
        final p = _findPart(leaf);
        if (p == null) return null;
        items.add(p);
      }

      final matchedOverlays = <String>[];
      for (final ov in optionalOverlays) {
        final ovPart = _findPart(ov);
        if (ovPart == null) continue;
        if (_unlinkedNodes.contains(ov)) return null;
        items.add(ovPart);
        matchedOverlays.add(ov);
      }

      final first = items.first;
      final spec = bodyPartsMap[groupName]!;
      final validMats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);
      if (!validMats.contains(first.material)) return null;
      final validConsts = ArmorCalculatorService.getValidConstructionsForParts([spec], first.material);
      if (!validConsts.contains(first.construction)) return null;

      final minDr = ArmorCalculatorService.getMinDr(first.material);
      final maxDr = ArmorCalculatorService.getMaxDr(first.material, first.construction, spec);
      if (first.dr < minDr || first.dr > maxDr) return null;

      String tag;
      double mult;
      if (spec.type == 'fb') {
        final tags = items.where((p) => bodyPartsMap[p.partName]!.type == 'fb').map((p) => p.tag).toSet();
        if (tags.length != 1) return null;
        tag = tags.first;
        mult = tag == 'Full' ? 1.0 : 0.5;
      } else if (spec.type == 'pair') {
        final tags = items.map((p) => p.tag).toSet();
        if (tags.length != 1) return null;
        tag = tags.first;
        mult = tag == 'Pair' ? 1.0 : 0.5;
      } else {
        if (!items.every((p) => p.tag == 'Full' || p.tag == 'Pair')) return null;
        tag = 'Full';
        mult = 1.0;
      }

      final same = items.every(
        (p) => p.material == first.material && p.construction == first.construction && p.dr == first.dr && p.hardened == first.hardened,
      );
      if (!same) return null;

      consumed.addAll(leaves);
      consumed.addAll(matchedOverlays);
      return ConfiguredPart(
        partName: groupName,
        mult: mult,
        tag: tag,
        dr: first.dr,
        material: first.material,
        construction: first.construction,
        hardened: first.hardened,
      );
    }

    final fullSuit = tryCollapse(
      'Full Suit (no H/F)',
      _groupLeafZones['Full Suit (no H/F)']!,
      optionalOverlays: const ['Vitals (Trauma Plate)'],
      nestedGroupNames: const ['Torso', 'Chest', 'Abdomen', 'Arms', 'Legs'],
    );
    if (fullSuit != null) result.add(fullSuit);

    final torso = tryCollapse(
      'Torso',
      _groupLeafZones['Torso']!,
      optionalOverlays: const ['Vitals (Trauma Plate)'],
      nestedGroupNames: const ['Chest', 'Abdomen'],
    );
    if (torso != null) result.add(torso);

    final arms = tryCollapse('Arms', _groupLeafZones['Arms']!);
    if (arms != null) result.add(arms);

    final legs = tryCollapse('Legs', _groupLeafZones['Legs']!);
    if (legs != null) result.add(legs);

    for (final p in _selectedParts) {
      if (!consumed.contains(p.partName)) result.add(p);
    }
    return result;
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
        final effHardened = _sharedMaterial!.canHardened ? _sharedHardened : 0;
        for (int i = 0; i < _selectedParts.length; i++) {
          _selectedParts[i] = _selectedParts[i].copyWith(
            material: _sharedMaterial!,
            construction: _sharedConstruction!,
            hardened: effHardened,
          );
        }
        // Синхронизируем материал/конструкцию/упрочнение в _groupBaselines,
        // сохраняя пользовательские DR и _unlinkedNodes.
        _groupBaselines.updateAll((name, base) {
          final spec = bodyPartsMap[name];
          if (spec == null) {
            return base.copyWith(
              material: _sharedMaterial!,
              construction: _sharedConstruction!,
              hardened: effHardened,
            );
          }
          final minDr = ArmorCalculatorService.getMinDr(_sharedMaterial!);
          final maxDr = ArmorCalculatorService.getMaxDr(_sharedMaterial!, _sharedConstruction!, spec);
          final clampedDr = maxDr >= minDr ? base.dr.clamp(minDr, maxDr) : minDr;
          return base.copyWith(
            material: _sharedMaterial!,
            construction: _sharedConstruction!,
            hardened: effHardened,
            dr: clampedDr,
          );
        });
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
      (p) => {'Torso', 'Chest', 'Abdomen', 'Vitals (Trauma Plate)'}.contains(p.partName),
    );
    if (!hasTorso) _tacticalWebbing = false;

    final canInsertInPrev = widget.layerNumber > 1 &&
        _selectedParts.any(
          (p) =>
              p.material.kind == 'rigid' &&
              {'Torso', 'Chest', 'Abdomen', 'Groin', 'Vitals (Trauma Plate)'}.contains(p.partName),
        );
    if (!canInsertInPrev) _insertedInPrev = false;
  }

  bool get _canSave {
    if (_selectedParts.isEmpty) return false;
    if (_isUniformMaterial && (_sharedMaterial == null || _sharedConstruction == null)) return false;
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
        parts: List.unmodifiable(_buildNormalizedPartsForSave()),
      ),
    );
  }

  /// Эффективная площадь узла для отображения статов на карточке:
  /// - для листа вычитаются перекрывающие его подзоны (Vitals из Chest, Eyes из Face);
  /// - для группы суммируются только привязанные к ней листья (отвязанные
  ///   потомки считаются отдельными зонами и в площадь предка не входят).
  double _linkedEffectiveArea(_DrHierarchyNode node) {
    double sum = 0.0;
    final own = _findPart(node.name);
    if (own != null) {
      sum += ArmorCalculatorService.effectiveAreaForPart(own, _selectedParts);
    }
    for (final child in node.children) {
      if (_unlinkedNodes.contains(child.name)) continue;
      if (child.isLeaf) {
        final cp = _findPart(child.name);
        if (cp != null) {
          sum += ArmorCalculatorService.effectiveAreaForPart(cp, _selectedParts);
        }
      } else {
        sum += _linkedEffectiveArea(child);
      }
    }
    return sum;
  }

  int _countUnlinkedLeaves(_DrHierarchyNode node) {
    int count = 0;
    for (final child in node.children) {
      if (child.isLeaf) {
        if (_findPart(child.name) != null && _unlinkedNodes.contains(child.name)) {
          count++;
        }
      } else {
        if (_unlinkedNodes.contains(child.name)) {
          count += child.allLeaves.where((l) => _findPart(l) != null).length;
        } else {
          count += _countUnlinkedLeaves(child);
        }
      }
    }
    return count;
  }

  Widget _buildDrHierarchyWidget(
    _DrHierarchyNode node, {
    int depth = 0,
    ConfiguredPart? parentBaseline,
  }) {
    final leaves = node.allLeaves.map(_findPart).whereType<ConfiguredPart>().toList();
    if (leaves.isEmpty) return const SizedBox.shrink();

    Widget buildLeafCard(ConfiguredPart p) {
      final idx = _selectedParts.indexWhere((e) => e.partName == p.partName);
      final isUnlinked = depth > 0 && _unlinkedNodes.contains(node.name);
      return Padding(
        padding: EdgeInsets.only(left: depth * 14.0),
        child: _ZoneConfigCard(
          key: ValueKey('leaf_${p.partName}_$depth'),
          part: p,
          effectiveArea: ArmorCalculatorService.effectiveAreaForPart(p, _selectedParts),
          campaignTl: widget.campaignTl,
          isUniformMaterial: _isUniformMaterial,
          isChildNode: depth > 0,
          isOverridden: isUnlinked,
          onResetOverride: (isUnlinked && parentBaseline != null)
              ? () => _resetBranchOverrides(node, parentBaseline)
              : null,
          onChanged: (updated) {
            setState(() {
              if (depth > 0) {
                _unlinkedNodes.add(node.name);
              }
              _selectedParts[idx] = updated.copyWith(isOverridden: false);
            });
          },
        ),
      );
    }

    if (node.isLeaf) {
      return buildLeafCard(leaves.first);
    }

    final hasOwnLeaf = _selectedParts.any((p) => p.partName == node.name);
    final activeChildren = node.children
        .where((c) => c.allLeaves.any((l) => _selectedParts.any((p) => p.partName == l)))
        .toList();
    if (activeChildren.isEmpty && hasOwnLeaf) {
      return buildLeafCard(_findPart(node.name)!);
    }
    if (activeChildren.length == 1 && depth == 0 && !hasOwnLeaf) {
      return _buildDrHierarchyWidget(activeChildren.first, depth: 0);
    }

    final isExpanded = _expandedDrNodes.contains(node.name);
    final isSelfUnlinked = depth > 0 && _unlinkedNodes.contains(node.name);
    final source = (!isSelfUnlinked && parentBaseline != null)
        ? parentBaseline
        : (_groupBaselines[node.name] ?? _pickGroupBaseline(node, leaves));

    final spec = bodyPartsMap[node.name]!;
    final mats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);
    final mat = mats.contains(source.material) ? source.material : (mats.isNotEmpty ? mats.first : source.material);
    final consts = ArmorCalculatorService.getValidConstructionsForParts([spec], mat);
    final cType = consts.contains(source.construction) ? source.construction : (consts.isNotEmpty ? consts.first : source.construction);

    final minDr = ArmorCalculatorService.getMinDr(mat);
    final maxDr = ArmorCalculatorService.getMaxDr(mat, cType, spec);
    final dr = maxDr >= minDr ? source.dr.clamp(minDr, maxDr) : minDr;

    final String tag;
    final double mult;
    if (spec.type == 'fb') {
      tag = {'Front', 'Back', 'Full'}.contains(source.tag) ? source.tag : 'Full';
      mult = tag == 'Full' ? 1.0 : 0.5;
    } else if (spec.type == 'pair') {
      tag = {'Single', 'Pair'}.contains(source.tag) ? source.tag : 'Pair';
      mult = tag == 'Pair' ? 1.0 : 0.5;
    } else {
      tag = 'Full';
      mult = 1.0;
    }

    final synthetic = ConfiguredPart(
      partName: node.name,
      mult: mult,
      tag: tag,
      dr: dr,
      material: mat,
      construction: cType,
      hardened: mat.canHardened ? source.hardened : 0,
    );

    final unlinkedDescCount = _countUnlinkedLeaves(node);
    final showOverride = isSelfUnlinked || unlinkedDescCount > 0;
    final canReset = isSelfUnlinked && parentBaseline != null;

    return Padding(
      padding: EdgeInsets.only(left: depth * 14.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ZoneConfigCard(
            key: ValueKey('group_${node.name}_$depth'),
            part: synthetic,
            effectiveArea: _linkedEffectiveArea(node),
            campaignTl: widget.campaignTl,
            isUniformMaterial: _isUniformMaterial,
            isGroupHeader: true,
            isChildNode: depth > 0,
            isExpanded: isExpanded,
            isOverridden: showOverride,
            overriddenCount: isSelfUnlinked ? leaves.length : unlinkedDescCount,
            totalChildrenCount: leaves.length,
            onToggleExpand: () {
              setState(() {
                if (isExpanded) {
                  _expandedDrNodes.remove(node.name);
                } else {
                  _expandedDrNodes.add(node.name);
                }
              });
            },
            onResetOverride: canReset ? () => _resetBranchOverrides(node, parentBaseline) : null,
            onChanged: (updated) => _applyGroupUpdate(node, updated, isRoot: depth == 0),
          ),
          if (isExpanded)
            ...activeChildren.map(
              (child) => _buildDrHierarchyWidget(
                child,
                depth: depth + 1,
                parentBaseline: synthetic,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sharedMats = _sharedValidMaterials;
    final sharedConsts = _sharedValidConstructions;
    final isEditing = widget.initialLayer != null;
    final fullSuitLeaves = _groupLeafZones['Full Suit (no H/F)']!;
    final topLevelDrNodes = _resolveTopLevelDrNodes(_drForest);
    final titlePrefix = isEditing ? 'Редактирование слоя' : 'Новый слой';

    return Scaffold(
      appBar: AppBar(
        title: Text('$titlePrefix #${widget.layerNumber} (ТУ ${widget.campaignTl})'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextButton(
              onPressed: _canSave ? _save : null,
              child: const Text('СОХРАНИТЬ', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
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
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _buildZoneChip(bodyPartsMap['Skull']!),
              _buildOverlayGroupChip('Face'),
              _buildZoneChip(bodyPartsMap['Neck']!),
              _buildLeafGroupChip('Torso'),
              _buildLeafGroupChip('Arms'),
              _buildZoneChip(bodyPartsMap['Hands']!),
              _buildLeafGroupChip('Legs'),
              _buildZoneChip(bodyPartsMap['Feet']!),
              FilterChip(
                label: _buildFixedWidthLabel(
                  _dynamicAreaLabel('Full Suit (no H/F)', fullSuitLeaves),
                  _maxAreaLabel('Full Suit (no H/F)', fullSuitLeaves),
                ),
                avatar: const Icon(Icons.accessibility_new, size: 16),
                showCheckmark: false,
                selected: fullSuitLeaves.every((n) => _selectedParts.any((p) => p.partName == n)),
                onSelected: (_) => _toggleGroup('Full Suit (no H/F)'),
              ),
            ],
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
                key: ValueKey('shared_${_sharedMaterial?.name ?? 'none'}_${widget.campaignTl}'),
                isExpanded: true,
                initialValue: _sharedMaterial,
                icon: const Icon(Icons.keyboard_arrow_down),
                decoration: InputDecoration(
                  labelText: 'Выбрать материал',
                  prefixIcon: const Icon(Icons.shield_outlined),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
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
                  segments: sharedConsts.map((c) => ButtonSegment(value: c, label: Text(c.name))).toList(),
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
            ...topLevelDrNodes.map((node) => _buildDrHierarchyWidget(node)),
            const SizedBox(height: 12),
            const Text('Модификаторы слоя', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            if (_selectedParts.any((p) => {'Torso', 'Chest', 'Abdomen', 'Vitals (Trauma Plate)'}.contains(p.partName)))
              SwitchListTile(
                title: const Text('Тактические подсумки / MOLLE'),
                subtitle: const Text('+2 к штрафу Holdout на торс'),
                value: _tacticalWebbing,
                onChanged: (v) => setState(() => _tacticalWebbing = v),
              ),
            if (widget.layerNumber > 1 &&
                _selectedParts.any((p) =>
                    p.material.kind == 'rigid' &&
                    {'Torso', 'Chest', 'Abdomen', 'Groin', 'Vitals (Trauma Plate)'}.contains(p.partName)))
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
  final double? effectiveArea;
  final int campaignTl;
  final bool isUniformMaterial;
  final ValueChanged<ConfiguredPart> onChanged;
  final bool isGroupHeader;
  final bool isChildNode;
  final bool isExpanded;
  final bool isOverridden;
  final int overriddenCount;
  final int totalChildrenCount;
  final VoidCallback? onToggleExpand;
  final VoidCallback? onResetOverride;

  const _ZoneConfigCard({
    super.key,
    required this.part,
    this.effectiveArea,
    required this.campaignTl,
    required this.isUniformMaterial,
    required this.onChanged,
    this.isGroupHeader = false,
    this.isChildNode = false,
    this.isExpanded = false,
    this.isOverridden = false,
    this.overriddenCount = 0,
    this.totalChildrenCount = 0,
    this.onToggleExpand,
    this.onResetOverride,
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
  bool _showSubZones = false;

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
    if (oldWidget.part != widget.part || oldWidget.effectiveArea != widget.effectiveArea) {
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
      areaOverride: widget.effectiveArea,
    );

    if (!_drFocus.hasFocus) _drCtrl.text = p.dr.toString();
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
      final effMult = (widget.effectiveArea != null && spec.area > 0)
          ? widget.effectiveArea! / spec.area
          : p.mult;
      final newDr = ArmorCalculatorService.drFromWeight(
        targetWeight: val,
        part: spec,
        mult: effMult,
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
      final effMult = (widget.effectiveArea != null && spec.area > 0)
          ? widget.effectiveArea! / spec.area
          : p.mult;
      final newDr = ArmorCalculatorService.drFromPrice(
        targetPrice: val,
        part: spec,
        mult: effMult,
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
    final colors = Theme.of(context).colorScheme;
    final p = widget.part;
    final spec = bodyPartsMap[p.partName]!;
    final zoneValidMats = ArmorCalculatorService.getValidMaterialsForParts([spec], widget.campaignTl);
    final zoneValidConsts = ArmorCalculatorService.getValidConstructionsForParts([spec], p.material);

    final minDr = ArmorCalculatorService.getMinDr(p.material);
    final maxDr = ArmorCalculatorService.getMaxDr(p.material, p.construction, spec);
    final thickMm = (p.dr / p.material.drPerInch) * 25.4;
    final isRigid = p.material.kind == 'rigid';
    final comfMm = spec.comfortInchForKind(p.material.kind) * 25.4;
    final isOverComfort = thickMm > comfMm;
    final maxMm = (p.construction.maxInch * spec.maxInchMult) * 25.4;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: widget.isGroupHeader
          ? colors.surfaceContainerHighest.withValues(alpha: 0.7)
          : (widget.isChildNode ? colors.surfaceContainerLow : null),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: widget.isOverridden
              ? colors.tertiary.withValues(alpha: 0.7)
              : (widget.isGroupHeader
                  ? colors.primary.withValues(alpha: 0.4)
                  : colors.outlineVariant),
          width: widget.isOverridden ? 1.4 : 1.0,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (widget.isGroupHeader)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: widget.onToggleExpand,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6, top: 2, bottom: 2),
                      child: Icon(
                        widget.isExpanded ? Icons.expand_more : Icons.chevron_right,
                        size: 22,
                        color: colors.primary,
                      ),
                    ),
                  )
                else if (widget.isChildNode)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(Icons.subdirectory_arrow_right, size: 16, color: colors.onSurfaceVariant),
                  ),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(p.partName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      if (widget.isGroupHeader && widget.overriddenCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.tertiaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'изменено подзон: ${widget.overriddenCount}/${widget.totalChildrenCount}',
                            style: TextStyle(fontSize: 11, color: colors.onTertiaryContainer, fontWeight: FontWeight.w600),
                          ),
                        )
                      else if (!widget.isGroupHeader && widget.isChildNode && widget.isOverridden)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.tertiaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'изменено вручную',
                            style: TextStyle(fontSize: 11, color: colors.onTertiaryContainer, fontWeight: FontWeight.w600),
                          ),
                        )
                      else if (!widget.isGroupHeader && widget.isChildNode && !widget.isOverridden)
                        Text('(от предка)', style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (widget.onResetOverride != null)
                  IconButton(
                    tooltip: 'Сбросить ручные правки и вернуть наследование от предка',
                    icon: const Icon(Icons.link_off, size: 18),
                    color: colors.tertiary,
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onResetOverride,
                  ),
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
                  fillColor: colors.surfaceContainerHighest,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: colors.primary.withValues(alpha: 0.45), width: 1.2),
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
                  widget.onChanged(
                    p.copyWith(
                      material: newMat,
                      construction: nextConst,
                      dr: nextDr,
                      hardened: newMat.canHardened ? p.hardened : 0,
                    ),
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(p.material.notes, style: Theme.of(context).textTheme.bodySmall),
              ),
              SegmentedButton<ConstructionType>(
                segments: zoneValidConsts.map((c) => ButtonSegment(value: c, label: Text(c.name))).toList(),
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
                style: TextStyle(color: colors.error),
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
                      label: p.dr.toString(),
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
                      decoration: const InputDecoration(labelText: 'DR', isDense: true, border: OutlineInputBorder()),
                      onSubmitted: (_) => _commitDr(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _mmCtrl,
                      focusNode: _mmFocus,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        label: Text(
                          'Толщ. (мм) | комф ${isRigid ? 'жёстк.' : 'гибк.'} ${comfMm.toStringAsFixed(1)} | макс ${maxMm.toStringAsFixed(1)}',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: isOverComfort ? colors.error : null),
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
                      decoration: const InputDecoration(labelText: 'Вес (фнт)', isDense: true, border: OutlineInputBorder()),
                      onSubmitted: (_) => _commitWeight(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _priceCtrl,
                      focusNode: _priceFocus,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Цена (\$)', isDense: true, border: OutlineInputBorder()),
                      onSubmitted: (_) => _commitPrice(),
                    ),
                  ),
                ],
              ),
            ],
            if (widget.isGroupHeader && widget.onToggleExpand != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  icon: Icon(widget.isExpanded ? Icons.unfold_less : Icons.unfold_more, size: 16),
                  label: Text(
                    widget.isExpanded
                        ? 'Свернуть подзоны'
                        : 'Настроить подзоны отдельно (${widget.totalChildrenCount})',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: widget.onToggleExpand,
                ),
              ),
            ] else if (zoneChildrenMap.containsKey(p.partName)) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  icon: Icon(_showSubZones ? Icons.account_tree : Icons.account_tree_outlined, size: 16),
                  label: Text(
                    _showSubZones ? 'Скрыть вложенные зоны' : 'Показать вложенные зоны',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => setState(() => _showSubZones = !_showSubZones),
                ),
              ),
              if (_showSubZones)
                _NestedZonesTree(rootZoneName: p.partName, currentThickMm: thickMm, materialKind: p.material.kind),
            ],
          ],
        ),
      ),
    );
  }
}

class _NestedZonesTree extends StatelessWidget {
  final String rootZoneName;
  final double currentThickMm;
  final String materialKind;

  const _NestedZonesTree({
    required this.rootZoneName,
    required this.currentThickMm,
    this.materialKind = 'flexible',
  });

  List<Widget> _buildChildren(
    BuildContext context,
    String parentName,
    int depth,
  ) {
    final children = zoneChildrenMap[parentName];
    if (children == null || children.isEmpty) return const [];
    final colors = Theme.of(context).colorScheme;
    final items = <Widget>[];

    for (final childName in children) {
      final spec = bodyPartsMap[childName];
      if (spec == null) continue;
      final childComfMm = spec.comfortInchForKind(materialKind) * 25.4;
      final isOver = currentThickMm > childComfMm;
      final hasGrandChildren = zoneChildrenMap.containsKey(childName);

      items.add(
        Padding(
          padding: EdgeInsets.only(left: depth * 18.0, top: 3, bottom: 3),
          child: Row(
            children: [
              Icon(
                hasGrandChildren ? Icons.subdirectory_arrow_right : Icons.circle,
                size: hasGrandChildren ? 15 : 6,
                color: isOver ? colors.error : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  childName,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: hasGrandChildren ? FontWeight.w600 : FontWeight.normal,
                    color: isOver ? colors.error : colors.onSurface,
                  ),
                ),
              ),
              Text(
                'комф. ${childComfMm.toStringAsFixed(1)} мм'
                '${isOver ? " (штраф DX!)" : ""}',
                style: TextStyle(
                  fontSize: 12,
                  color: isOver ? colors.error : colors.onSurfaceVariant,
                  fontWeight: isOver ? FontWeight.w600 : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      );
      items.addAll(_buildChildren(context, childName, depth + 1));
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _buildChildren(context, rootZoneName, 0),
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