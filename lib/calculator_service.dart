import 'dart:math';
import 'armor_data.dart';
import 'models.dart';

class ArmorCalculatorService {
  static int getMinDr(ArmorMaterial mat) {
    if (mat.minDrOverride != null) return mat.minDrOverride!;
    if (mat.kind == 'flexible') return 1;
    final minThick = mat.semiAblative ? 0.10 : 0.04;
    return max(1, (mat.drPerInch * minThick).ceil());
  }

  static int getMaxDr(ArmorMaterial mat, ConstructionType constType, BodyPartSpec part) {
    final maxInch = double.parse((constType.maxInch * part.maxInchMult).toStringAsFixed(3));
    return (mat.drPerInch * maxInch).floor();
  }

  static int drFromThicknessMm({
    required double mm,
    required ArmorMaterial mat,
    required ConstructionType constType,
    required BodyPartSpec part,
  }) {
    final minDr = getMinDr(mat);
    final maxDr = getMaxDr(mat, constType, part);
    if (maxDr < minDr) return minDr;
    final rawDr = ((mm / 25.4) * mat.drPerInch).round();
    return rawDr.clamp(minDr, maxDr);
  }

  static int drFromWeight({
    required double targetWeight,
    required BodyPartSpec part,
    required double mult,
    required ArmorMaterial mat,
    required ConstructionType constType,
  }) {
    final minDr = getMinDr(mat);
    final maxDr = getMaxDr(mat, constType, part);
    if (maxDr < minDr) return minDr;
    final weightPerDr = (part.area * mult) * mat.wm * constType.cw;
    if (weightPerDr <= 0) return minDr;
    final rawDr = (targetWeight / weightPerDr).round();
    return rawDr.clamp(minDr, maxDr);
  }

  static int drFromPrice({
    required double targetPrice,
    required BodyPartSpec part,
    required double mult,
    required ArmorMaterial mat,
    required ConstructionType constType,
    required int campaignTl,
    required int hardened,
  }) {
    final minDr = getMinDr(mat);
    final maxDr = getMaxDr(mat, constType, part);
    if (maxDr < minDr) return minDr;
    final effHardened = mat.canHardened ? hardened : 0;
    final pricePerDr = (part.area * mult) *
        mat.wm *
        constType.cw *
        mat.effectiveCm(campaignTl) *
        constType.cc *
        (1 + 0.5 * effHardened);
    if (pricePerDr <= 0) return minDr;
    final rawDr = (targetPrice / pricePerDr).round();
    return rawDr.clamp(minDr, maxDr);
  }

  static List<ArmorMaterial> getValidMaterialsForParts(List<BodyPartSpec> specs, int campaignTl) {
    if (specs.isEmpty) return [];
    final commonAllowed = specs.map((s) => s.allowedConst).reduce((a, b) => a.intersection(b));
    return allMaterials.where((m) {
      if (m.tl > campaignTl) return false;
      final allowedForMat = m.solidOnly ? {'Solid'} : constructionsMap.keys.toSet();
      final matching = commonAllowed.intersection(allowedForMat).where(
            (c) => constructionsMap[c]!.kind == m.kind,
          );
      return matching.isNotEmpty;
    }).toList();
  }

  static List<ConstructionType> getValidConstructionsForParts(
    List<BodyPartSpec> specs,
    ArmorMaterial mat,
  ) {
    if (specs.isEmpty) return [];
    final commonAllowed = specs.map((s) => s.allowedConst).reduce((a, b) => a.intersection(b));
    final allowedForMat = mat.solidOnly ? {'Solid'} : constructionsMap.keys.toSet();
    return constructionsMap.values
        .where((c) => c.kind == mat.kind && commonAllowed.intersection(allowedForMat).contains(c.name))
        .toList();
  }

  /// Округляет число до [sigFigs] значащих цифр (например: 3.61 -> 3.6, 2154 -> 2200).
  static double roundToSigFigs(double value, {int sigFigs = 2}) {
    if (value == 0 || !value.isFinite) return value;
    final absVal = value.abs();
    final magnitude = (log(absVal) / ln10).floor();
    final factor = pow(10, magnitude - sigFigs + 1).toDouble();
    final rounded = (value / factor).round() * factor;
    return double.parse(rounded.toStringAsPrecision(sigFigs));
  }

  static String formatWeight(double weight, {bool roundStats = false}) {
    if (!roundStats) return weight.toStringAsFixed(2);
    if (weight == 0) return '0';
    final s = roundToSigFigs(weight).toString();
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  static String formatPrice(double price, {bool roundStats = false}) {
    if (price > 0 && price < 1) return price.toStringAsFixed(2);
    return price.round().toString();
  }

  static double _fbOverlapFactor(String parentTag, String childTag) {
    if (parentTag == 'Full') {
      return childTag == 'Full' ? 1.0 : 0.5;
    }
    if (childTag == 'Full') return 0.5;
    return parentTag == childTag ? 0.5 : 0.0;
  }

  static double _pairOverlapFactor(String parentTag, String childTag) {
    if (parentTag == 'Pair') {
      return childTag == 'Pair' ? 1.0 : 0.5;
    }
    return 0.5;
  }

  /// Эффективная площадь части внутри одного слоя с вычитанием вложенных
  /// подзон из того же слоя (включая Eyes внутри Face и Vitals внутри Chest).
  static double effectiveAreaForPart(ConfiguredPart p, List<ConfiguredPart> layerParts) {
    final spec = bodyPartsMap[p.partName];
    if (spec == null) return 0.0;
    final baseArea = spec.area * p.mult;

    if (p.partName == 'Face') {
      double deducted = 0.0;
      for (final other in layerParts) {
        if (other.partName == 'Eyes') {
          final eSpec = bodyPartsMap[other.partName]!;
          deducted += eSpec.area * other.mult;
        }
      }
      return max(0.0, baseArea - deducted);
    }

    if (p.partName == 'Chest') {
      double deducted = 0.0;
      for (final other in layerParts) {
        if (other.partName == 'Vitals (Trauma Plate)') {
          final vSpec = bodyPartsMap[other.partName]!;
          deducted += vSpec.area * _fbOverlapFactor(p.tag, other.tag);
        }
      }
      return max(0.0, baseArea - deducted);
    }

    const groupDeductibleChildren = {
      'Torso': {'Chest', 'Abdomen', 'Groin'},
      'Arms': {'Shoulders', 'Upper Arms', 'Elbows', 'Forearms'},
      'Legs': {'Thighs', 'Knees', 'Shins'},
    };
    final children = groupDeductibleChildren[p.partName];
    if (children != null) {
      double deducted = 0.0;
      final hasChest = layerParts.any((o) => o.partName == 'Chest');
      for (final other in layerParts) {
        if (children.contains(other.partName)) {
          final cSpec = bodyPartsMap[other.partName]!;
          final overlap = spec.type == 'fb'
              ? _fbOverlapFactor(p.tag, other.tag)
              : _pairOverlapFactor(p.tag, other.tag);
          deducted += cSpec.area * overlap;
        } else if (p.partName == 'Torso' && other.partName == 'Vitals (Trauma Plate)' && !hasChest) {
          final vSpec = bodyPartsMap[other.partName]!;
          deducted += vSpec.area * _fbOverlapFactor(p.tag, other.tag);
        }
      }
      return max(0.0, baseArea - deducted);
    }

    return baseArea;
  }

  static (double weight, double price) calcPartStats({
    required BodyPartSpec part,
    required double mult,
    required int dr,
    required ArmorMaterial mat,
    required ConstructionType constType,
    required int campaignTl,
    required int hardened,
    bool roundStats = false,
    double? areaOverride,
  }) {
    final area = areaOverride ?? (part.area * mult);
    final wRaw = area * mat.wm * constType.cw * dr;
    final effHardened = mat.canHardened ? hardened : 0;
    final pRaw = wRaw * mat.effectiveCm(campaignTl) * constType.cc * (1 + 0.5 * effHardened);
    if (roundStats) {
      return (roundToSigFigs(wRaw), roundToSigFigs(pRaw));
    }
    return (wRaw, pRaw);
  }

  static (double weight, double price) calcLayerTotals(
    ArmorLayer layer,
    int campaignTl, {
    bool roundStats = false,
  }) {
    double wTotal = 0;
    double pTotal = 0;
    for (final p in layer.parts) {
      final spec = bodyPartsMap[p.partName]!;
      final (w, price) = calcPartStats(
        part: spec,
        mult: p.mult,
        dr: p.dr,
        mat: p.material,
        constType: p.construction,
        campaignTl: campaignTl,
        hardened: p.hardened,
        roundStats: roundStats,
        areaOverride: effectiveAreaForPart(p, layer.parts),
      );
      wTotal += w;
      pTotal += price;
    }
    return (wTotal, pTotal);
  }

  static String _groupKeyForMode(String? specialMode) {
    switch (specialMode) {
      case 'lasers_only':
      case 'burn_only':
        return 'burn';
      case 'cr_only':
        return 'cr';
      case 'pi_cut_imp':
        return 'pi_cut_imp';
      case 'pi_cut':
      default:
        return 'pi_cut';
    }
  }

  static List<String> _damageTypesForGroup(String groupKey) {
    switch (groupKey) {
      case 'burn':
        return const ['burn'];
      case 'cr':
        return const ['cr'];
      case 'pi_cut_imp':
        return const ['pi', 'cut', 'imp'];
      case 'pi_cut':
      default:
        return const ['pi', 'cut'];
    }
  }

  static Map<String, int> _calcExtraDrByGroup(List<ZoneLayerEntry> entries) {
    final map = <String, int>{};
    for (final e in entries) {
      final extra = e.drMain - e.drOther;
      if (extra <= 0) continue;
      final group = _groupKeyForMode(e.specialMode);
      map[group] = (map[group] ?? 0) + extra;
    }
    const order = ['pi_cut', 'pi_cut_imp', 'cr', 'burn'];
    final sorted = <String, int>{};
    for (final key in order) {
      final val = map[key];
      if (val != null && val > 0) sorted[key] = val;
    }
    for (final e in map.entries) {
      if (!sorted.containsKey(e.key) && e.value > 0) {
        sorted[e.key] = e.value;
      }
    }
    return sorted;
  }

  static bool _sameExtraDrMap(Map<String, int> a, Map<String, int> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  static String _buildDamageTypeNote(List<ZoneLayerEntry> entries) {
    final specialLayers = entries.where((e) => e.drOther != e.drMain).toList();
    if (specialLayers.isEmpty) return '';
    final modes = specialLayers.map((e) => e.specialMode).toSet();
    if (modes.length == 1) {
      switch (modes.first) {
        case 'lasers_only':
          return ' (основной DR только от лазеров)';
        case 'burn_only':
          return ' (основной DR от огня/жара burn)';
        case 'cr_only':
          return ' (основной DR от дробящего cr)';
        case 'pi_cut_imp':
          return ' (основной DR от pi/cut/imp)';
        case 'pi_cut':
        default:
          return ' (основной DR от pi/cut)';
      }
    }
    return ' (основной DR от спец. типов урона)';
  }

  static (int penalty, bool isUnhideable, String status) _calcZoneHoldout(
    String zName,
    List<ZoneLayerEntry> layers,
    bool hasTacticalWebbing,
  ) {
    if (zName == 'Face') {
      return (99, true, 'Невозможно скрыть (закрывает лицо)');
    }

    final totalInch = layers.fold<double>(0.0, (sum, l) => sum + l.inch);
    final hasRigid = layers.any((l) => l.kind == 'rigid');
    final anyNonConceal = layers.any((l) => !l.isConceal);

    int basePen;
    if (!hasRigid && !anyNonConceal) {
      basePen = totalInch <= 0.15 ? 0 : ((totalInch - 0.15) / 0.10).ceil();
    } else if (hasRigid && !anyNonConceal) {
      basePen = max(1, (totalInch / 0.15).ceil());
    } else {
      final step = hasRigid ? 0.15 : 0.20;
      basePen = max(4, (totalInch / step).ceil());
    }

    final extremityPen = {'Hands', 'Feet', 'Neck', 'Skull'}.contains(zName) ? 1 : 0;
    final webbingPen = (hasTacticalWebbing && {'Chest', 'Abdomen', 'Vitals (Trauma Plate)'}.contains(zName)) ? 2 : 0;

    final totalPen = basePen + extremityPen + webbingPen;

    String status;
    if (totalPen == 0) {
      status = 'Не требуется (скрыто под обычной одеждой)';
    } else if (!anyNonConceal && totalPen <= 2) {
      status = 'Скрыто под курткой (Holdout -$totalPen при осмотре)';
    } else {
      status = 'Только под плащом/балахоном (Holdout -$totalPen)';
    }

    return (totalPen, false, status);
  }

  static ArmorCalculationResult calculateKit(List<ArmorLayer> layers, int campaignTl, {bool roundStats = false}) {
    double totalWeight = 0;
    double totalPrice = 0;
    double headWeight = 0;
    final bool anyTacticalWebbing = layers.any((l) => l.tacticalWebbing);

    final Map<(String, String), List<ZoneLayerEntry>> zoneMap = {};

    void addToZone(String zName, String zSub, ZoneLayerEntry entry) {
      final key = (zName, zSub);
      zoneMap.putIfAbsent(key, () => []).add(entry);
    }

    for (int i = 0; i < layers.length; i++) {
      final layer = layers[i];
      final layerNum = i + 1;

      for (final p in layer.parts) {
        final spec = bodyPartsMap[p.partName]!;
        final mat = p.material;
        final constType = p.construction;

        final (w, price) = calcPartStats(
          part: spec,
          mult: p.mult,
          dr: p.dr,
          mat: mat,
          constType: constType,
          campaignTl: campaignTl,
          hardened: p.hardened,
          roundStats: roundStats,
          areaOverride: effectiveAreaForPart(p, layer.parts),
        );
        totalWeight += w;
        totalPrice += price;

        if (p.partName == 'Skull' || p.partName == 'Face') {
          headWeight += w;
        }

        final thickIn = p.dr / mat.drPerInch;
        final isFlex = (mat.kind == 'flexible') && (p.dr <= mat.drPerInch * 0.25);
        final isConceal = thickIn <= (constType.maxInch * 0.5);
        int otherDr = mat.otherDiv != null ? max(1, (p.dr / mat.otherDiv!).floor()) : p.dr;
        if (mat.specialMode == 'lasers_only') otherDr = 0;

        final entry = ZoneLayerEntry(
          layerNum: layerNum,
          matName: mat.name,
          constName: constType.name,
          kind: mat.kind,
          drMain: p.dr,
          drOther: otherDr,
          specialMode: mat.specialMode,
          inch: thickIn,
          isFlex: isFlex,
          isConceal: isConceal,
          isInserted: layer.insertedInPrev,
        );

        if (p.partName == 'Full Suit (no H/F)') {
          for (final (szName, szSub) in fullSuitSubzones) {
            addToZone(szName, szSub, entry);
          }
        } else if (p.partName == 'Torso') {
          final sides = p.tag == 'Full' ? const ['Front', 'Back'] : [p.tag];
          for (final side in sides) {
            addToZone('Chest', side, entry);
            addToZone('Abdomen', side, entry);
            addToZone('Groin', side, entry);
          }
        } else if (spec.type == 'fb' && p.tag == 'Full') {
          addToZone(p.partName, 'Front', entry);
          addToZone(p.partName, 'Back', entry);
        } else {
          addToZone(p.partName, p.tag, entry);
        }
      }
    }

    // Наследование родительских слоёв вложенными зонами независимо от порядка слоёв
    void inheritParent(String parentZone, String parentSub, String childZone, String childSub) {
      final childKey = (childZone, childSub);
      final parentKey = (parentZone, parentSub);
      if (zoneMap.containsKey(childKey) && zoneMap.containsKey(parentKey)) {
        final existingLayerNums = zoneMap[childKey]!.map((e) => e.layerNum).toSet();
        final combined = <ZoneLayerEntry>[
          ...zoneMap[childKey]!,
          ...zoneMap[parentKey]!.where((e) => !existingLayerNums.contains(e.layerNum)),
        ]..sort((a, b) => a.layerNum.compareTo(b.layerNum));
        zoneMap[childKey] = combined;
      }
    }

    for (final side in const ['Front', 'Back']) {
      inheritParent('Chest', side, 'Vitals (Trauma Plate)', side);
    }
    for (final sub in const ['Pair', 'Single']) {
      inheritParent('Face', 'Full', 'Eyes', sub);
      for (final child in const ['Shoulders', 'Upper Arms', 'Elbows', 'Forearms']) {
        inheritParent('Arms', sub, child, sub);
      }
      for (final child in const ['Thighs', 'Knees', 'Shins']) {
        inheritParent('Legs', sub, child, sub);
      }
    }

    int maxDxPenalty = 0;
    int worstHoldoutPen = 0;
    String worstHoldoutStatus = 'Не требуется (скрыто под обычной одеждой)';
    bool unhideableKit = false;
    final List<ZoneSummary> summaries = [];

    zoneMap.forEach((key, entries) {
      final (zName, zSub) = key;
      int indLayers = entries.where((e) => !e.isInserted).length;
      if (indLayers == 0) indLayers = 1;

      final spec = bodyPartsMap[zName]!;
      final sumIn = entries.fold<double>(0.0, (s, e) => s + e.inch);
      final flexIn = entries
          .where((e) => e.kind != 'rigid')
          .fold<double>(0.0, (s, e) => s + e.inch);
      final rigidIn = entries
          .where((e) => e.kind == 'rigid')
          .fold<double>(0.0, (s, e) => s + e.inch);
      final comfortIn = spec.comfortFlexInch;
      final comfortRigidIn = spec.comfortRigidInch;

      final flexLoad = comfortIn > 0 ? flexIn / comfortIn : 0.0;
      final rigidLoad = comfortRigidIn > 0 ? rigidIn / comfortRigidIn : 0.0;
      final comfortLoad = flexLoad + rigidLoad;

      final layerPen = max(0, indLayers - 1);
      int overflowPen = 0;
      if (comfortLoad > 1.0) {
        final overflowRatio = comfortLoad - 1.0;
        overflowPen = (overflowRatio / 0.20).ceil();
      }

      final zoneDx = layerPen + overflowPen;
      if (zoneDx > maxDxPenalty) maxDxPenalty = zoneDx;

      final (hPen, isUnhide, hStatus) = _calcZoneHoldout(zName, entries, anyTacticalWebbing);
      if (isUnhide) unhideableKit = true;
      if (hPen > worstHoldoutPen) {
        worstHoldoutPen = hPen;
        worstHoldoutStatus = hStatus;
      }

      final extraDrByGroup = _calcExtraDrByGroup(entries);

      summaries.add(ZoneSummary(
        zoneName: zName,
        subZone: zSub,
        drMain: entries.fold<int>(0, (s, e) => s + e.drMain),
        drOther: entries.fold<int>(0, (s, e) => s + e.drOther),
        extraDrByGroup: extraDrByGroup,
        damageTypeNote: _buildDamageTypeNote(entries),
        totalInch: sumIn,
        flexInch: flexIn,
        rigidInch: rigidIn,
        comfortInch: comfortIn,
        comfortRigidInch: comfortRigidIn,
        comfortLoad: comfortLoad,
        dxPenalty: zoneDx,
        holdoutPenalty: hPen,
        isUnhideable: isUnhide,
        holdoutStatus: hStatus,
        layers: entries,
      ));
    });

    final headWeightPen = headWeight > 8.0 ? ((headWeight - 8.0) / 4.0).ceil() : 0;

    return ArmorCalculationResult(
      totalWeight: totalWeight,
      headWeight: headWeight,
      totalPrice: totalPrice,
      finalDxPenalty: maxDxPenalty + headWeightPen,
      headWeightPenalty: headWeightPen,
      worstHoldoutPenalty: worstHoldoutPen,
      worstHoldoutStatus: worstHoldoutStatus,
      unhideableKit: unhideableKit,
      zones: summaries,
    );
  }

  static String _mapZoneToGcsLocation(String zoneName) {
    switch (zoneName) {
      case 'Skull':
        return 'skull';
      case 'Face':
        return 'face';
      case 'Neck':
        return 'neck';
      case 'Chest':
        return 'chest';
      case 'Vitals (Trauma Plate)':
        return 'Vitals';
      case 'Abdomen':
        return 'abdomen';
      case 'Groin':
        return 'groin';
      case 'Arms':
        return 'arms';
      case 'Hands':
        return 'hands';
      case 'Legs':
        return 'legs';
      case 'Feet':
        return 'feet';
      case 'Eyes':
        return 'eyes';
      case 'Shoulders':
        return 'shoulders';
      case 'Upper Arms':
        return 'upper arms';
      case 'Elbows':
        return 'elbows';
      case 'Forearms':
        return 'forearms';
      case 'Thighs':
        return 'thighs';
      case 'Knees':
        return 'knees';
      case 'Shins':
        return 'shins';
      default:
        return zoneName.toLowerCase();
    }
  }

  static String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String exportToGcsXml({
    required List<ArmorLayer> layers,
    required int campaignTl,
    String itemName = 'Кастомный комплект брони',
    bool roundStats = false,
  }) {
    final result = calculateKit(layers, campaignTl, roundStats: roundStats);
    final buffer = StringBuffer();

    final maxTl = layers.isEmpty
        ? campaignTl
        : layers.map((l) => l.maxRequiredTl).reduce((a, b) => a > b ? a : b);

    // --- ФОРМИРУЕМ КРАСИВОЕ ОПИСАНИЕ С ТАБЛИЦАМИ ДЛЯ <description-loc> ---
    final descBuffer = StringBuffer();

    descBuffer.writeln('==Состав и стоимость элементов==');
    descBuffer.writeln('! Слой | Элемент | Материал | DR | Толщ. | Вес | Цена');

    for (int i = 0; i < layers.length; i++) {
      final layerNum = i + 1;
      final layer = layers[i];
      for (final p in layer.parts) {
        final spec = bodyPartsMap[p.partName]!;
        final (w, price) = calcPartStats(
          part: spec,
          mult: p.mult,
          dr: p.dr,
          mat: p.material,
          constType: p.construction,
          campaignTl: campaignTl,
          hardened: p.hardened,
          roundStats: roundStats,
        );
        final thickMm = (p.dr / p.material.drPerInch) * 25.4;
        final hardSuffix = p.hardened > 0 ? ' (H${p.hardened})' : '';
        descBuffer.writeln(
          '| #$layerNum | ${p.partName} [${p.tag}] | ${p.material.name} (${p.construction.name})$hardSuffix '
          '| ${p.dr} | ${thickMm.toStringAsFixed(1)} мм | ${formatWeight(w, roundStats: roundStats)} фнт | \$${formatPrice(price, roundStats: roundStats)}',
        );
      }
    }

    descBuffer.writeln('');
    descBuffer.writeln('==Сводка по зонам и Holdout==');
    descBuffer.writeln('! Зона | DR | Толщ. / Комф. | DX | Скрытность (Holdout)');

    for (final z in result.zones) {
      final drText = z.drOther != z.drMain ? '${z.drMain}/${z.drOther}' : '${z.drMain}';
      final flexMm = (z.flexInch * 25.4).toStringAsFixed(1);
      final flexLimMm = (z.comfortInch * 25.4).toStringAsFixed(1);
      final rigidMm = (z.rigidInch * 25.4).toStringAsFixed(1);
      final rigidLimMm = (z.comfortRigidInch * 25.4).toStringAsFixed(1);
      final loadPct = (z.comfortLoad * 100).round();
      descBuffer.writeln(
        '| ${z.zoneName} [${z.subZone}] | $drText${z.damageTypeNote} | $loadPct% (гибк. $flexMm/$flexLimMm, жёстк. $rigidMm/$rigidLimMm мм) | -${z.dxPenalty} | ${z.holdoutStatus}',
      );
    }

    descBuffer.writeln('');
    descBuffer.writeln('==Итоговые характеристики==');
    descBuffer.writeln('- Общий вес: ${formatWeight(result.totalWeight, roundStats: roundStats)} фнт (голова: ${formatWeight(result.headWeight, roundStats: roundStats)} фнт)');
    descBuffer.writeln('- Общая стоимость: \$${formatPrice(result.totalPrice, roundStats: roundStats)}');
    descBuffer.writeln('- Итоговый штраф DX: -${result.finalDxPenalty}');
    if (result.headWeightPenalty > 0) {
      descBuffer.writeln('- Штраф Per (вес головы): -${result.headWeightPenalty}');
    }
    descBuffer.writeln('- Худший Holdout: ${result.worstHoldoutStatus}');

    final singleLimbs = result.zones
        .where((z) => z.subZone == 'Single')
        .map((z) => _mapZoneToGcsLocation(z.zoneName))
        .toList();

    final notesList = <String>[
      result.worstHoldoutStatus,
      if (result.headWeight > 0) 'Вес головы: ${result.headWeight.toStringAsFixed(2)} фнт',
      if (singleLimbs.isNotEmpty) 'Только на одну конечность: ${singleLimbs.join(", ")}',
    ];

    buffer.writeln('<equipment>');
    buffer.writeln('\t<description>${_escapeXml(itemName)}</description>');
    buffer.writeln('\t<value>${result.totalPrice.round()}</value>');
    buffer.writeln('\t<weight>${formatWeight(result.totalWeight, roundStats: roundStats)}</weight>');
    buffer.writeln('\t<quantity>1</quantity>');
    buffer.writeln('\t<notes>${_escapeXml(notesList.join(" | "))}</notes>');

    final Map<String, List<ZoneSummary>> byZoneName = {};
    for (final z in result.zones) {
      byZoneName.putIfAbsent(z.zoneName, () => []).add(z);
    }

    final List<({String loc, int drOther, String sideSuffix, Map<String, int> extraDrByGroup})> mergedEntries = [];

    byZoneName.forEach((zoneName, list) {
      final gcsLoc = _mapZoneToGcsLocation(zoneName);
      final front = list.where((z) => z.subZone == 'Front').firstOrNull;
      final back = list.where((z) => z.subZone == 'Back').firstOrNull;

      if (front != null && back != null) {
        if (front.drOther == back.drOther &&
            _sameExtraDrMap(front.extraDrByGroup, back.extraDrByGroup)) {
          mergedEntries.add((
            loc: gcsLoc,
            drOther: front.drOther,
            sideSuffix: '',
            extraDrByGroup: front.extraDrByGroup,
          ));
        } else {
          mergedEntries.add((
            loc: gcsLoc,
            drOther: front.drOther,
            sideSuffix: 'F',
            extraDrByGroup: front.extraDrByGroup,
          ));
          mergedEntries.add((
            loc: gcsLoc,
            drOther: back.drOther,
            sideSuffix: 'B',
            extraDrByGroup: back.extraDrByGroup,
          ));
        }
      } else {
        for (final z in list) {
          final suffix = z.subZone == 'Front' ? 'F' : (z.subZone == 'Back' ? 'B' : '');
          mergedEntries.add((
            loc: gcsLoc,
            drOther: z.drOther,
            sideSuffix: suffix,
            extraDrByGroup: z.extraDrByGroup,
          ));
        }
      }
    });

    final chestIdx = mergedEntries.indexWhere((e) => e.loc == 'chest');
    final abdIdx = mergedEntries.indexWhere((e) => e.loc == 'abdomen');
    if (chestIdx != -1 && abdIdx != -1 &&
        mergedEntries.where((e) => e.loc == 'chest').length == 1 &&
        mergedEntries.where((e) => e.loc == 'abdomen').length == 1) {
      final c = mergedEntries[chestIdx];
      final a = mergedEntries[abdIdx];
      if (c.drOther == a.drOther &&
          c.sideSuffix == a.sideSuffix &&
          _sameExtraDrMap(c.extraDrByGroup, a.extraDrByGroup)) {
        mergedEntries.removeWhere((e) => e.loc == 'chest' || e.loc == 'abdomen');
        mergedEntries.insert(
          chestIdx < abdIdx ? chestIdx : abdIdx,
          (loc: 'torso', drOther: c.drOther, sideSuffix: c.sideSuffix, extraDrByGroup: c.extraDrByGroup),
        );
      }
    }

    for (final entry in mergedEntries) {
      if (entry.drOther > 0) {
        buffer.writeln('\t<dr_bonus>');
        buffer.writeln('\t\t<location>${entry.loc}</location>');
        buffer.writeln('\t\t<amount>${entry.drOther}${entry.sideSuffix}</amount>');
        buffer.writeln('\t</dr_bonus>');
      }

      for (final bonus in entry.extraDrByGroup.entries) {
        if (bonus.value <= 0) continue;
        final dmgTypes = _damageTypesForGroup(bonus.key);

        buffer.writeln('\t<dr_bonus>');
        buffer.writeln('\t\t<location>${entry.loc}</location>');
        buffer.writeln('\t\t<amount>${bonus.value}${entry.sideSuffix}</amount>');
        for (final dt in dmgTypes) {
          buffer.writeln('\t\t<damage-type>$dt</damage-type>');
        }
        buffer.writeln('\t</dr_bonus>');
      }
    }

    if (result.finalDxPenalty > 0) {
      buffer.writeln('\t<attribute_bonus>');
      buffer.writeln('\t\t<attribute>dx</attribute>');
      buffer.writeln('\t\t<amount>-${result.finalDxPenalty}</amount>');
      buffer.writeln('\t</attribute_bonus>');
    }

    if (result.headWeightPenalty > 0) {
      buffer.writeln('\t<attribute_bonus>');
      buffer.writeln('\t\t<attribute>per</attribute>');
      buffer.writeln('\t\t<amount>-${result.headWeightPenalty}</amount>');
      buffer.writeln('\t</attribute_bonus>');
    }

    buffer.writeln('\t<legality_class>3</legality_class>');
    buffer.writeln('\t<tech_level>$maxTl</tech_level>');
    buffer.writeln('\t<categories>');
    buffer.writeln('\t\t<category>Броня</category>');
    buffer.writeln('\t</categories>');
    buffer.writeln('\t<description-loc>${_escapeXml(descBuffer.toString().trim())}</description-loc>');
    buffer.writeln('</equipment>');

    return buffer.toString();
  }
}