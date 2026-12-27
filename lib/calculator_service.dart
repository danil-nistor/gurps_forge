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

  static (double weight, double price) calcPartStats({
    required BodyPartSpec part,
    required double mult,
    required int dr,
    required ArmorMaterial mat,
    required ConstructionType constType,
    required int campaignTl,
    required int hardened,
  }) {
    final area = part.area * mult;
    final w = area * mat.wm * constType.cw * dr;
    final effHardened = mat.canHardened ? hardened : 0;
    final p = w * mat.effectiveCm(campaignTl) * constType.cc * (1 + 0.5 * effHardened);
    return (w, p);
  }

  static (double weight, double price) calcLayerTotals(ArmorLayer layer, int campaignTl) {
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
      );
      wTotal += w;
      pTotal += price;
    }
    return (wTotal, pTotal);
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

  static ArmorCalculationResult calculateKit(List<ArmorLayer> layers, int campaignTl) {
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
        } else if (p.partName == 'Vitals (Trauma Plate)') {
          final sides = p.tag == 'Full' ? ['Front', 'Back'] : [p.tag];
          for (final side in sides) {
            final vitalsKey = ('Vitals (Trauma Plate)', side);
            final chestKey = ('Chest', side);
            if (!zoneMap.containsKey(vitalsKey) && zoneMap.containsKey(chestKey)) {
              for (final existing in zoneMap[chestKey]!) {
                addToZone('Vitals (Trauma Plate)', side, existing);
              }
            }
            addToZone('Vitals (Trauma Plate)', side, entry);
          }
        } else if (spec.type == 'fb' && p.tag == 'Full') {
          addToZone(p.partName, 'Front', entry);
          addToZone(p.partName, 'Back', entry);
        } else {
          addToZone(p.partName, p.tag, entry);
        }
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

      final sumIn = entries.fold<double>(0.0, (s, e) => s + e.inch);
      final comfortIn = bodyPartsMap[zName]!.comfortMaxInch;

      final layerPen = max(0, indLayers - 1);
      int overflowPen = 0;
      if (sumIn > comfortIn) {
        final overflowRatio = (sumIn - comfortIn) / comfortIn;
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

      summaries.add(ZoneSummary(
        zoneName: zName,
        subZone: zSub,
        drMain: entries.fold<int>(0, (s, e) => s + e.drMain),
        drOther: entries.fold<int>(0, (s, e) => s + e.drOther),
        damageTypeNote: _buildDamageTypeNote(entries),
        totalInch: sumIn,
        comfortInch: comfortIn,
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
  }) {
    final result = calculateKit(layers, campaignTl);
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
        );
        final thickMm = (p.dr / p.material.drPerInch) * 25.4;
        final hardSuffix = p.hardened > 0 ? ' (H${p.hardened})' : '';
        descBuffer.writeln(
          '| #$layerNum | ${p.partName} [${p.tag}] | ${p.material.name} (${p.construction.name})$hardSuffix '
          '| ${p.dr} | ${thickMm.toStringAsFixed(1)} мм | ${w.toStringAsFixed(2)} фнт | \$${price.toStringAsFixed(0)}',
        );
      }
    }

    descBuffer.writeln('');
    descBuffer.writeln('==Сводка по зонам и Holdout==');
    descBuffer.writeln('! Зона | DR | Толщ. / Комф. | DX | Скрытность (Holdout)');

    for (final z in result.zones) {
      final drText = z.drOther != z.drMain ? '${z.drMain}/${z.drOther}' : '${z.drMain}';
      final sumMm = (z.totalInch * 25.4).toStringAsFixed(1);
      final comfMm = (z.comfortInch * 25.4).toStringAsFixed(1);
      descBuffer.writeln(
        '| ${z.zoneName} [${z.subZone}] | $drText${z.damageTypeNote} | $sumMm / $comfMm мм | -${z.dxPenalty} | ${z.holdoutStatus}',
      );
    }

    descBuffer.writeln('');
    descBuffer.writeln('==Итоговые характеристики==');
    descBuffer.writeln('- Общий вес: ${result.totalWeight.toStringAsFixed(2)} фнт (голова: ${result.headWeight.toStringAsFixed(2)} фнт)');
    descBuffer.writeln('- Общая стоимость: \$${result.totalPrice.toStringAsFixed(0)}');
    descBuffer.writeln('- Итоговый штраф DX: -${result.finalDxPenalty}');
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
    buffer.writeln('\t<weight>${result.totalWeight.toStringAsFixed(2)}</weight>');
    buffer.writeln('\t<quantity>1</quantity>');
    buffer.writeln('\t<notes>${_escapeXml(notesList.join(" | "))}</notes>');

    final Map<String, List<ZoneSummary>> byZoneName = {};
    for (final z in result.zones) {
      byZoneName.putIfAbsent(z.zoneName, () => []).add(z);
    }

    final List<({String loc, int drMain, int drOther, String sideSuffix, Set<String> modes})> mergedEntries = [];

    byZoneName.forEach((zoneName, list) {
      final gcsLoc = _mapZoneToGcsLocation(zoneName);
      final front = list.where((z) => z.subZone == 'Front').firstOrNull;
      final back = list.where((z) => z.subZone == 'Back').firstOrNull;

      if (front != null && back != null) {
        final frontModes = front.layers.map((l) => l.specialMode).whereType<String>().toSet();
        final backModes = back.layers.map((l) => l.specialMode).whereType<String>().toSet();

        if (front.drMain == back.drMain &&
            front.drOther == back.drOther &&
            frontModes.length == backModes.length &&
            frontModes.containsAll(backModes)) {
          mergedEntries.add((
            loc: gcsLoc,
            drMain: front.drMain,
            drOther: front.drOther,
            sideSuffix: '',
            modes: frontModes,
          ));
        } else {
          mergedEntries.add((
            loc: gcsLoc,
            drMain: front.drMain,
            drOther: front.drOther,
            sideSuffix: 'F',
            modes: frontModes,
          ));
          mergedEntries.add((
            loc: gcsLoc,
            drMain: back.drMain,
            drOther: back.drOther,
            sideSuffix: 'B',
            modes: backModes,
          ));
        }
      } else {
        for (final z in list) {
          final suffix = z.subZone == 'Front' ? 'F' : (z.subZone == 'Back' ? 'B' : '');
          final modes = z.layers.map((l) => l.specialMode).whereType<String>().toSet();
          mergedEntries.add((
            loc: gcsLoc,
            drMain: z.drMain,
            drOther: z.drOther,
            sideSuffix: suffix,
            modes: modes,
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
      if (c.drMain == a.drMain &&
          c.drOther == a.drOther &&
          c.sideSuffix == a.sideSuffix &&
          c.modes.length == a.modes.length &&
          c.modes.containsAll(a.modes)) {
        mergedEntries.removeWhere((e) => e.loc == 'chest' || e.loc == 'abdomen');
        mergedEntries.insert(
          chestIdx < abdIdx ? chestIdx : abdIdx,
          (loc: 'torso', drMain: c.drMain, drOther: c.drOther, sideSuffix: c.sideSuffix, modes: c.modes),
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

      final extraDr = entry.drMain - entry.drOther;
      if (extraDr > 0) {
        final List<String> dmgTypes;
        if (entry.modes.contains('lasers_only') || entry.modes.contains('burn_only')) {
          dmgTypes = ['burn'];
        } else if (entry.modes.contains('cr_only')) {
          dmgTypes = ['cr'];
        } else {
          dmgTypes = ['pi', 'cut', 'imp'];
        }

        buffer.writeln('\t<dr_bonus>');
        buffer.writeln('\t\t<location>${entry.loc}</location>');
        buffer.writeln('\t\t<amount>$extraDr${entry.sideSuffix}</amount>');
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
