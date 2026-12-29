import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'calculator_service.dart';
import 'models.dart';

class KitState extends ChangeNotifier {
  static const _storageKey = 'gurps_armor_presets_v1';
  static const _roundStatsKey = 'gurps_round_stats_v1';
  static const _darkModeKey = 'gurps_dark_mode_v1';

  int _campaignTl = 8;
  bool _roundStats = false;
  bool? _isDarkModeOverride;
  final List<ArmorLayer> _layers = [];
  List<ArmorPreset> _presets = [];
  ArmorCalculationResult _cachedResult = ArmorCalculatorService.calculateKit(const [], 8);
  String? _pendingError;

  int get campaignTl => _campaignTl;
  bool get roundStats => _roundStats;
  bool? get isDarkModeOverride => _isDarkModeOverride;
  UnmodifiableListView<ArmorLayer> get layers => UnmodifiableListView(_layers);
  UnmodifiableListView<ArmorPreset> get presets => UnmodifiableListView(_presets);
  ArmorCalculationResult get result => _cachedResult;
  bool get hasTlMismatch => _layers.any((l) => l.maxRequiredTl > _campaignTl);

  String? consumePendingError() {
    final err = _pendingError;
    _pendingError = null;
    return err;
  }

  void _recalculate() {
    _cachedResult = ArmorCalculatorService.calculateKit(
      _layers,
      _campaignTl,
      roundStats: _roundStats,
    );
  }

  Future<void> loadPresets() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _roundStats = prefs.getBool(_roundStatsKey) ?? false;
      _isDarkModeOverride = prefs.getBool(_darkModeKey);
      final raw = prefs.getString(_storageKey);
      if (raw == null) {
        _recalculate();
        notifyListeners();
        return;
      }
      final list = jsonDecode(raw) as List;
      _presets = list
          .map((e) => ArmorPreset.fromJson(e as Map<String, dynamic>))
          .toList();
      notifyListeners();
    } catch (_) {
      _pendingError = 'Не удалось загрузить сохранённые пресеты (повреждённый JSON)';
      notifyListeners();
    }
  }

  Future<void> _persistPresets() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(_presets.map((p) => p.toJson()).toList()),
    );
  }

  void setCampaignTl(int tl) {
    if (_campaignTl == tl) return;
    _campaignTl = tl;
    _recalculate();
    notifyListeners();
  }

  Future<void> setRoundStats(bool value) async {
    if (_roundStats == value) return;
    _roundStats = value;
    _recalculate();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_roundStatsKey, value);
  }

  Future<void> setDarkMode(bool isDark) async {
    _isDarkModeOverride = isDark;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkModeKey, isDark);
  }

  void addLayer(ArmorLayer layer) {
    _layers.add(layer);
    _recalculate();
    notifyListeners();
  }

  void updateLayer(int index, ArmorLayer layer) {
    if (index < 0 || index >= _layers.length) return;
    _layers[index] = layer;
    _recalculate();
    notifyListeners();
  }

  void removeLayer(int index) {
    if (index < 0 || index >= _layers.length) return;
    _layers.removeAt(index);
    if (_layers.isNotEmpty && _layers.first.insertedInPrev) {
      final first = _layers.first;
      _layers[0] = ArmorLayer(
        id: first.id,
        isUniformMaterial: first.isUniformMaterial,
        tacticalWebbing: first.tacticalWebbing,
        insertedInPrev: false,
        parts: first.parts,
      );
    }
    _recalculate();
    notifyListeners();
  }

  void applyPreset(ArmorPreset preset) {
    _campaignTl = preset.campaignTl;
    _layers
      ..clear()
      ..addAll(preset.layers);
    _recalculate();
    notifyListeners();
  }

  Future<void> saveCurrentAsPreset(String name) async {
    _presets.removeWhere((p) => p.name == name);
    _presets.add(
      ArmorPreset(
        name: name,
        campaignTl: _campaignTl,
        layers: List<ArmorLayer>.from(_layers),
      ),
    );
    notifyListeners();
    await _persistPresets();
  }

  Future<void> deletePreset(int index) async {
    if (index < 0 || index >= _presets.length) return;
    _presets.removeAt(index);
    notifyListeners();
    await _persistPresets();
  }
}