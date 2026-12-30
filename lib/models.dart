import 'armor_data.dart';

class ConstructionType {
  final String name;
  final double cw;
  final double cc;
  final String kind; // 'flexible' | 'rigid'
  final double maxInch;

  const ConstructionType({
    required this.name,
    required this.cw,
    required this.cc,
    required this.kind,
    required this.maxInch,
  });
}

class ArmorMaterial {
  final String name;
  final int tl;
  final double wm;
  final double cm;
  final (int, double)? cmHighTl;
  final int drPerInch;
  final String kind; // 'flexible' | 'rigid'
  final bool solidOnly;
  final double? otherDiv;
  final String? specialMode;
  final int? minDrOverride;
  final bool canHardened;
  final bool semiAblative;
  final String notes;

  const ArmorMaterial({
    required this.name,
    required this.tl,
    required this.wm,
    required this.cm,
    this.cmHighTl,
    required this.drPerInch,
    required this.kind,
    this.solidOnly = false,
    this.otherDiv,
    this.specialMode,
    this.minDrOverride,
    this.canHardened = false,
    this.semiAblative = false,
    required this.notes,
  });

  double effectiveCm(int campaignTl) {
    if (cmHighTl != null && campaignTl >= cmHighTl!.$1) {
      return cmHighTl!.$2;
    }
    return cm;
  }
}

class BodyPartSpec {
  final String name;
  final double area;
  final String type; // 'fb' | 'pair' | 'full'
  final double maxInchMult;
  final double comfortMaxInch; // Лимит комфорта для гибких слоёв (дюймы)
  final double comfortRigidInch; // Лимит комфорта для жёстких слоёв (дюймы)
  final Set<String> allowedConst;

  const BodyPartSpec({
    required this.name,
    required this.area,
    required this.type,
    required this.maxInchMult,
    required this.comfortMaxInch,
    required this.comfortRigidInch,
    required this.allowedConst,
  });

  double get comfortFlexInch => comfortMaxInch;
  double comfortInchForKind(String kind) =>
      kind == 'rigid' ? comfortRigidInch : comfortMaxInch;
}

class ConfiguredPart {
  final String partName;
  final double mult;
  final String tag; // 'Front', 'Back', 'Full', 'Single', 'Pair'
  final int dr;
  final ArmorMaterial material;
  final ConstructionType construction;
  final int hardened;
  final bool isOverridden;

  const ConfiguredPart({
    required this.partName,
    required this.mult,
    required this.tag,
    required this.dr,
    required this.material,
    required this.construction,
    this.hardened = 0,
    this.isOverridden = false,
  });

  ConfiguredPart copyWith({
    int? dr,
    double? mult,
    String? tag,
    ArmorMaterial? material,
    ConstructionType? construction,
    int? hardened,
    bool? isOverridden,
  }) {
    return ConfiguredPart(
      partName: partName,
      mult: mult ?? this.mult,
      tag: tag ?? this.tag,
      dr: dr ?? this.dr,
      material: material ?? this.material,
      construction: construction ?? this.construction,
      hardened: hardened ?? this.hardened,
      isOverridden: isOverridden ?? this.isOverridden,
    );
  }

  Map<String, dynamic> toJson() => {
        'partName': partName,
        'mult': mult,
        'tag': tag,
        'dr': dr,
        'materialName': material.name,
        'constructionName': construction.name,
        'hardened': hardened,
        'isOverridden': isOverridden,
      };

  factory ConfiguredPart.fromJson(Map<String, dynamic> json) {
    final mat = allMaterials.firstWhere(
      (m) => m.name == json['materialName'],
      orElse: () => allMaterials.first,
    );
    final cType = constructionsMap[json['constructionName']] ?? constructionsMap.values.first;
    return ConfiguredPart(
      partName: json['partName'] as String,
      mult: (json['mult'] as num).toDouble(),
      tag: json['tag'] as String,
      dr: json['dr'] as int,
      material: mat,
      construction: cType,
      hardened: (json['hardened'] as int?) ?? 0,
      isOverridden: (json['isOverridden'] as bool?) ?? false,
    );
  }
}

class ArmorLayer {
  final String id;
  final bool isUniformMaterial;
  final bool tacticalWebbing;
  final bool insertedInPrev;
  final List<ConfiguredPart> parts;

  const ArmorLayer({
    required this.id,
    this.isUniformMaterial = true,
    this.tacticalWebbing = false,
    this.insertedInPrev = false,
    required this.parts,
  });

  String get titleSummary {
    if (parts.isEmpty) return 'Пустой слой';
    if (isUniformMaterial) {
      return '${parts.first.material.name} (${parts.first.construction.name})';
    }
    final uniqueMats = parts.map((p) => p.material.name).toSet();
    if (uniqueMats.length == 1) {
      return '${uniqueMats.first} (разные конструкции)';
    }
    return 'Комбинированный (${uniqueMats.join(", ")})';
  }

  int get maxRequiredTl {
    if (parts.isEmpty) return 0;
    return parts.map((p) => p.material.tl).reduce((a, b) => a > b ? a : b);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUniformMaterial': isUniformMaterial,
        'tacticalWebbing': tacticalWebbing,
        'insertedInPrev': insertedInPrev,
        'parts': parts.map((p) => p.toJson()).toList(),
      };

  factory ArmorLayer.fromJson(Map<String, dynamic> json) => ArmorLayer(
        id: json['id'] as String,
        isUniformMaterial: (json['isUniformMaterial'] as bool?) ?? true,
        tacticalWebbing: (json['tacticalWebbing'] as bool?) ?? false,
        insertedInPrev: (json['insertedInPrev'] as bool?) ?? false,
        parts: (json['parts'] as List)
            .map((e) => ConfiguredPart.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ArmorPreset {
  final String name;
  final int campaignTl;
  final List<ArmorLayer> layers;

  const ArmorPreset({
    required this.name,
    required this.campaignTl,
    required this.layers,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'campaignTl': campaignTl,
        'layers': layers.map((l) => l.toJson()).toList(),
      };

  factory ArmorPreset.fromJson(Map<String, dynamic> json) => ArmorPreset(
        name: json['name'] as String,
        campaignTl: json['campaignTl'] as int,
        layers: (json['layers'] as List)
            .map((e) => ArmorLayer.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ZoneLayerEntry {
  final int layerNum;
  final String matName;
  final String constName;
  final String kind;
  final int drMain;
  final int drOther;
  final String? specialMode;
  final double inch;
  final bool isFlex;
  final bool isConceal;
  final bool isInserted;

  const ZoneLayerEntry({
    required this.layerNum,
    required this.matName,
    required this.constName,
    required this.kind,
    required this.drMain,
    required this.drOther,
    this.specialMode,
    required this.inch,
    required this.isFlex,
    required this.isConceal,
    required this.isInserted,
  });
}

class ZoneSummary {
  final String zoneName;
  final String subZone;
  final int drMain;
  final int drOther;
  final Map<String, int> extraDrByGroup;
  final String damageTypeNote;
  final double totalInch;
  final double flexInch;
  final double rigidInch;
  final double comfortInch; // Лимит комфорта для гибких слоёв (дюймы)
  final double comfortRigidInch; // Лимит комфорта для жёстких слоёв (дюймы)
  final double comfortLoad; // Нормированная нагрузка: flex/flexLimit + rigid/rigidLimit
  final int dxPenalty;
  final int holdoutPenalty;
  final bool isUnhideable;
  final String holdoutStatus;
  final List<ZoneLayerEntry> layers;

  const ZoneSummary({
    required this.zoneName,
    required this.subZone,
    required this.drMain,
    required this.drOther,
    this.extraDrByGroup = const {},
    required this.damageTypeNote,
    required this.totalInch,
    this.flexInch = 0.0,
    this.rigidInch = 0.0,
    required this.comfortInch,
    this.comfortRigidInch = 0.0,
    this.comfortLoad = 0.0,
    required this.dxPenalty,
    required this.holdoutPenalty,
    required this.isUnhideable,
    required this.holdoutStatus,
    required this.layers,
  });
}

class ArmorCalculationResult {
  final double totalWeight;
  final double headWeight;
  final double totalPrice;
  final int finalDxPenalty;
  final int headWeightPenalty;
  final int worstHoldoutPenalty;
  final String worstHoldoutStatus;
  final bool unhideableKit;
  final List<ZoneSummary> zones;

  const ArmorCalculationResult({
    required this.totalWeight,
    required this.headWeight,
    required this.totalPrice,
    required this.finalDxPenalty,
    required this.headWeightPenalty,
    required this.worstHoldoutPenalty,
    required this.worstHoldoutStatus,
    required this.unhideableKit,
    required this.zones,
  });
}