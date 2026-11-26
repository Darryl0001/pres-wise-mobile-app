import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, listEquals;

const fields = [
  'Model',
  'Storage',
  'Asking price',
  'Battery health',
  'Network lock',
  'Listed condition',
  'Screen condition',
  'Warranty',
  'Repairs',
  'Known defects',
  'Inclusions',
  'Location',
  'Activation lock',
];
const models = [
  'iPhone 13',
  'iPhone 14',
  'iPhone 12',
  'iPhone 11',
  'iPhone 15',
  'iPhone 13 Pro',
  'iPhone X',
  'iPhone 11 Pro',
  'iPhone 11 Pro Max',
  'iPhone 12 Pro',
  'iPhone 13 Pro Max',
  'iPhone 14 Plus',
  'iPhone 14 Pro',
  'iPhone 14 Pro Max',
];
String pesos(num value) =>
    '₱${value.round().toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}';

typedef CustomDetail = ({String name, String value});
typedef ScreenshotValue = ({String value, int screenshot});
const maxListingScreenshots = 3;

class ListingExtraction {
  const ListingExtraction(
    this.values,
    this.confirmPrice,
    this.notes, {
    this.conflicts = const {},
    this.readings = const [],
  });

  final Map<String, String> values;
  final bool confirmPrice;
  final List<String> notes;
  final Map<String, List<ScreenshotValue>> conflicts;
  final List<ListingReading> readings;
}

class ListingReading {
  const ListingReading(this.field, this.meaning, {this.question});

  final String field, meaning;
  final String? question;

  static List<ListingReading> decode(List<dynamic>? rows) => [
    for (final row in (rows ?? const []).cast<Map<String, dynamic>>())
      if (const {
            'known_defects': 'Known defects',
            'screen_condition': 'Screen condition',
            'repairs': 'Repairs',
          }[row['field']]
          case final field?)
        ListingReading(
          field,
          row['meaning'] as String,
          question: row['question'] as String?,
        ),
  ];
}

class ListingUpdate {
  const ListingUpdate(
    this.field,
    this.value, {
    this.evidence,
    this.source = 'Seller, via chat',
  });

  final String field, value;
  final String? evidence;
  final String source;
}

class ListingChatReply {
  const ListingChatReply(this.text, this.updates);

  final String text;
  final List<ListingUpdate> updates;
}

class Listing {
  Listing({
    Map<String, String>? values,
    Map<String, String>? sources,
    List<CustomDetail> customDetails = const [],
    this.sample = false,
    this.shorthand = false,
    List<Uint8List> screenshots = const [],
    this.confirmed = true,
  }) : values = {...?values},
       sources = {...?sources},
       customDetails = [...customDetails],
       screenshots = List.unmodifiable(screenshots);
  final Map<String, String> values;
  final Map<String, String> sources;
  final List<CustomDetail> customDetails;
  bool sample;
  final bool shorthand;
  List<Uint8List> screenshots;
  Uint8List? get image => screenshots.firstOrNull;
  bool confirmed;
  bool get simulated => sources.values.contains('Demo data');
  String value(String field) =>
      values[field]?.isNotEmpty == true ? values[field]! : 'Unknown';
  String source(String field) => value(field) == 'Unknown'
      ? 'Not supplied'
      : sources[field] ?? 'Buyer entry';
  double get price => double.tryParse(values['Asking price'] ?? '') ?? 0;
  int? get battery => int.tryParse(values['Battery health'] ?? '');
  bool? get activationLocked => switch (values['Activation lock']) {
    'Enabled' => true,
    'Off' => false,
    _ => null,
  };
  Listing copy() => Listing(
    values: values,
    sources: sources,
    customDetails: customDetails,
    sample: sample,
    shorthand: shorthand,
    screenshots: screenshots,
    confirmed: confirmed,
  );
  void set(String field, String value, [String source = 'Buyer entry']) {
    values[field] = value.trim();
    sources[field] = source;
  }

  bool canApplyExtraction(String field) => switch (sources[field]) {
    null || 'Screenshot extraction' || 'Demo data' => true,
    _ => false,
  };

  void applyExtraction(
    ListingExtraction extraction, {
    bool keepMissing = false,
  }) {
    for (final field in fields) {
      if (!canApplyExtraction(field)) continue;
      final value = extraction.values[field];
      if (value == null) {
        if (keepMissing && !extraction.conflicts.containsKey(field)) continue;
        values.remove(field);
        sources.remove(field);
      } else {
        set(field, value, 'Screenshot extraction');
      }
      if (field == 'Asking price') {
        confirmed = value == null || !extraction.confirmPrice;
      }
    }
  }

  static Listing demo({bool shorthand = false}) => Listing(
    sample: true,
    shorthand: shorthand,
    confirmed: !shorthand,
    values: {
      'Model': 'iPhone 13',
      'Storage': '128 GB',
      'Asking price': '22000',
      'Network lock': 'Factory unlocked',
      'Listed condition': 'Used, good condition',
      'Location': 'Quezon City',
    },
    sources: {for (final f in fields) f: 'Sample screenshot'},
  );

  /// Simulated extraction for a selected local image; never inferred from it.
  static Listing uploadDemo() {
    const values = {
      'Model': 'iPhone 13',
      'Storage': '128 GB',
      'Asking price': '24500',
      'Battery health': '87',
      'Listed condition': 'Good condition',
      'Network lock': 'Factory unlocked',
    };
    return Listing(
      values: values,
      sources: {for (final field in values.keys) field: 'Demo data'},
    );
  }

  static Listing conditionDemo(int battery) => uploadDemo()
    ..set('Storage', '256 GB', 'Demo data')
    ..set('Battery health', '$battery', 'Demo data');
}

class Comparable {
  const Comparable(
    this.price,
    this.location,
    this.age,
    this.battery, {
    this.model = 'iPhone 13',
    this.storage = '128 GB',
    this.condition,
    this.repairs,
    this.id,
    this.source = 'sample',
  });
  final int price;
  final int? age;
  final String location, battery, model, storage, source;
  final String? condition, repairs;
  final String? id;
}

const comparables = [
  Comparable(18000, 'Manila', 3, '81%'),
  Comparable(19000, 'Pasig', 5, 'Unknown'),
  Comparable(20000, 'Quezon City', 2, '85%'),
  Comparable(20000, 'Makati', 8, '82%'),
  Comparable(21000, 'Cebu City', 4, '91%'),
  Comparable(22000, 'Taguig', 6, '86%'),
  Comparable(22000, 'Manila', 1, '87%'),
  Comparable(23000, 'Pasig', 9, '92%'),
  Comparable(24000, 'Makati', 7, '88%'),
  Comparable(24000, 'Quezon City', 2, '89%'),
  Comparable(25000, 'Davao City', 10, '89%'),
  Comparable(26000, 'Cebu City', 5, '100%'),
  Comparable(27000, 'Manila', 2, '88%', model: 'iPhone 14'),
  Comparable(28000, 'Pasig', 4, '90%', model: 'iPhone 14'),
  Comparable(29000, 'Makati', 6, '94%', model: 'iPhone 14'),
  Comparable(25000, 'Manila', 3, '90%', storage: '256 GB'),
  Comparable(25500, 'Pasig', 5, '91%', storage: '256 GB'),
  Comparable(26000, 'Quezon City', 2, '92%', storage: '256 GB'),
  Comparable(26000, 'Makati', 8, '94%', storage: '256 GB'),
  Comparable(26500, 'Cebu City', 4, '94%', storage: '256 GB'),
  Comparable(27000, 'Taguig', 6, '96%', storage: '256 GB'),
  Comparable(27500, 'Davao City', 7, '98%', storage: '256 GB'),
  Comparable(28000, 'Cebu City', 5, '100%', storage: '256 GB'),
  Comparable(18000, 'Manila', 4, '72%', storage: '256 GB'),
  Comparable(18500, 'Pasig', 7, '73%', storage: '256 GB'),
  Comparable(19000, 'Quezon City', 3, '74%', storage: '256 GB'),
  Comparable(19500, 'Makati', 6, '75%', storage: '256 GB'),
  Comparable(20000, 'Cebu City', 5, '76%', storage: '256 GB'),
  Comparable(20500, 'Taguig', 2, '77%', storage: '256 GB'),
  Comparable(21000, 'Davao City', 8, '78%', storage: '256 GB'),
  Comparable(21500, 'Manila', 6, '79%', storage: '256 GB'),
  Comparable(22000, 'Pasig', 4, '79%', storage: '256 GB'),
];
double percentile(List<int> sorted, double p) {
  final index = (sorted.length - 1) * p;
  final lo = index.floor(), hi = index.ceil();
  return sorted[lo] + (sorted[hi] - sorted[lo]) * (index - lo);
}

enum DealVerdict {
  goodDeal('Good Deal'),
  fairPrice('Fair Price'),
  pricedHigh('Priced High');

  const DealVerdict(this.label);
  final String label;
}

enum EvaluationVerdictKind {
  price('price'),
  verifyBeforeBuying('verify_before_buying'),
  reportedDefects('reported_defects'),
  activationLocked('activation_locked'),
  unavailable('unavailable');

  const EvaluationVerdictKind(this.apiValue);
  final String apiValue;
}

class EvaluationVerdict {
  const EvaluationVerdict(
    this.kind,
    this.headline, {
    this.summary,
    this.nextStep,
  });

  final EvaluationVerdictKind kind;
  final String headline;
  final String? summary, nextStep;

  bool get priceIsReference =>
      kind == EvaluationVerdictKind.verifyBeforeBuying ||
      kind == EvaluationVerdictKind.reportedDefects;

  bool get isBuyingCheck =>
      priceIsReference || kind == EvaluationVerdictKind.activationLocked;
}

class PriceAdjustment {
  const PriceAdjustment({
    required this.deduction,
    required this.referenceLow,
    required this.referenceHigh,
    this.samplePairs,
    this.sampleStart,
    this.sampleEnd,
    this.aiLines = const [],
  });

  final int deduction, referenceLow, referenceHigh;
  final int? samplePairs;
  final DateTime? sampleStart, sampleEnd;
  final List<AIDefectLine> aiLines;

  bool get usesAI => aiLines.isNotEmpty;
}

class AIDefectLine {
  const AIDefectLine(this.faults, this.amount, this.note);

  final List<String> faults;
  final int? amount;
  final String note;
}

class DefectComparison {
  const DefectComparison(this.defect, {this.adjustment});

  final String defect;
  final PriceAdjustment? adjustment;
}

enum DefectImpactStatus {
  matched('matched'),
  adjusted('adjusted'),
  includedInCondition('included_in_condition'),
  unknown('unknown');

  const DefectImpactStatus(this.apiValue);
  final String apiValue;
}

class DefectImpact {
  const DefectImpact(this.label, this.status);

  final String label;
  final DefectImpactStatus status;
}

enum RepairImpactStatus { matched, adjusted, verify }

class RepairImpact {
  const RepairImpact(
    this.label,
    this.status,
    this.note, {
    this.reason,
    this.amount,
    this.referenceLow,
    this.referenceHigh,
  });

  final String label, note;
  final String? reason;
  final RepairImpactStatus status;
  final int? amount, referenceLow, referenceHigh;
}

enum AccessoryValueStatus {
  included('included'),
  unestimated('unestimated'),
  estimated('estimated'),
  sellerStated('seller_stated'),
  optionalAddOn('optional_add_on'),
  aiEstimated('ai_estimated');

  const AccessoryValueStatus(this.apiValue);
  final String apiValue;
}

class AccessoryValue {
  const AccessoryValue(
    this.label, {
    this.status = AccessoryValueStatus.included,
    this.amount,
    this.low,
    this.high,
    this.observations,
    this.note,
  });

  final String label;
  final AccessoryValueStatus status;
  final int? amount, low, high, observations;
  final String? note;
}

class Evaluation {
  Evaluation(this.listing, {Iterable<Comparable> listings = comparables})
    : _comparison = null,
      _serverStopReason = null,
      _providedVerdict = null,
      defectComparison = null,
      _providedRepairImpact = null,
      _providedAccessoryValues = null,
      defectImpacts = const [],
      readings = const [],
      dataSource = null,
      aiEstimateUnavailable = false,
      recencyDays = 28,
      requiredMatches = minimumMatches,
      warnings = const [],
      sellerQuestions = const [],
      skippedFilters = const [] {
    if (stoppedReason != null) {
      matches = const [];
      matchedDetails = const {};
      return;
    }
    var selected = listings
        .where(
          (c) =>
              c.model == listing.value('Model') &&
              c.storage == listing.value('Storage') &&
              (c.age ?? 29) <= 28,
        )
        .toList();
    final details = <String, String>{};
    final repairs = _knownText(listing.value('Repairs'));
    final condition = _knownText(listing.value('Listed condition'));
    final batteryBand = _batteryBand(listing.battery);

    void narrow(
      String field,
      String description,
      bool Function(Comparable) test,
    ) {
      final closer = selected.where(test).toList();
      if (closer.length >= minimumMatches && closer.length < selected.length) {
        selected = closer;
        details[field] = description;
      }
    }

    if (repairs != null) {
      narrow(
        'Repairs',
        'the same repair history',
        (c) => _knownText(c.repairs) == repairs,
      );
    }
    if (condition != null) {
      narrow(
        'Listed condition',
        'the same listed condition',
        (c) => _knownText(c.condition) == condition,
      );
    }
    if (batteryBand != null) {
      narrow(
        'Battery health',
        batteryBand,
        (c) =>
            _batteryBand(
              int.tryParse(c.battery.replaceFirst('%', '').trim()),
            ) ==
            batteryBand,
      );
    }
    matches = List.unmodifiable(selected);
    matchedDetails = Map.unmodifiable(details);
  }

  Evaluation.fromBackend(
    this.listing, {
    required List<Comparable> matches,
    required Map<String, String> matchedDetails,
    required this.recencyDays,
    required this.requiredMatches,
    required String? stoppedReason,
    required this.warnings,
    required this.sellerQuestions,
    required this.skippedFilters,
    required this._comparison,
    this._providedVerdict,
    this.defectComparison,
    this.defectImpacts = const [],
    this.readings = const [],
    this.dataSource,
    this._providedRepairImpact,
    List<AccessoryValue>? providedAccessoryValues,
    this.aiEstimateUnavailable = false,
  }) : _serverStopReason = stoppedReason,
       _providedAccessoryValues = providedAccessoryValues == null
           ? null
           : List.unmodifiable(providedAccessoryValues) {
    this.matches = List.unmodifiable(matches);
    this.matchedDetails = Map.unmodifiable(matchedDetails);
  }

  static const minimumMatches = 8;
  final Listing listing;
  final int recencyDays, requiredMatches;
  final String? _serverStopReason;
  final EvaluationVerdict? _providedVerdict;
  late final EvaluationVerdict? verdict =
      _providedVerdict ?? _offlineBuyingVerdict();
  String? get stoppedReason =>
      _serverStopReason ??
      (verdict?.kind == EvaluationVerdictKind.activationLocked
          ? verdict?.summary
          : null);
  final DefectComparison? defectComparison;
  final List<DefectImpact> defectImpacts;
  final List<ListingReading> readings;
  final String? dataSource;
  bool get usesCollectedDataset =>
      dataSource == 'collected_data' || dataSource == 'supplemented_data';
  String? get comparisonSourceLabel {
    if (matches.isEmpty || dataSource == null) return null;
    if (!usesCollectedDataset) return 'Demo sample data';
    final collected = matches.where((row) => row.source == 'collected').length;
    final generated = matches.where((row) => row.source == 'generated').length;
    return [
      if (collected > 0)
        '$collected collected ${collected == 1 ? 'listing' : 'listings'}',
      if (generated > 0)
        '$generated generated ${generated == 1 ? 'example' : 'examples'}',
    ].join(' · ');
  }

  final RepairImpact? _providedRepairImpact;
  final List<AccessoryValue>? _providedAccessoryValues;
  late final List<AccessoryValue> accessoryValues =
      _providedAccessoryValues ?? _reportedAccessories();
  late final RepairImpact? repairImpact =
      _providedRepairImpact ?? _repairFromMatches();
  final bool aiEstimateUnavailable;
  PriceAdjustment? get adjustment => defectComparison?.adjustment;
  bool get hasPriceAdjustment =>
      adjustment != null || repairImpact?.amount != null;
  int get totalDeduction =>
      (adjustment?.deduction ?? 0) + (repairImpact?.amount ?? 0);
  (int, int)? get adjustmentBase {
    if (adjustment case final defect?) {
      return (defect.referenceLow, defect.referenceHigh);
    }
    if (repairImpact case RepairImpact(
      :final referenceLow?,
      :final referenceHigh?,
    )) {
      return (referenceLow, referenceHigh);
    }
    return null;
  }

  Iterable<String> get unpricedDefects => defectImpacts
      .where((impact) => impact.status == DefectImpactStatus.unknown)
      .map((impact) => impact.label);
  Iterable<String> get defectsIncludedInCondition => defectImpacts
      .where(
        (impact) => impact.status == DefectImpactStatus.includedInCondition,
      )
      .map((impact) => impact.label);
  bool get partialEstimate => hasPriceAdjustment && unpricedDefects.isNotEmpty;
  bool get priceIsReference =>
      defectComparison == null &&
      (defectImpacts.isEmpty
          ? (verdict?.priceIsReference ?? false)
          : unpricedDefects.isNotEmpty);
  final List<String> warnings, sellerQuestions, skippedFilters;
  final ({double low, double high, double median, double difference})?
  _comparison;
  late final List<Comparable> matches;
  late final Map<String, String> matchedDetails;
  bool get enough => stoppedReason == null && matches.length >= requiredMatches;
  bool get conditionMatched => matchedDetails.isNotEmpty;

  RepairImpact? _repairFromMatches() {
    final label = listing.value('Repairs');
    final repair = _knownText(label);
    if (repair == null ||
        const {
          'no',
          'none',
          'no repairs',
          'never repaired',
          'no repair history',
        }.contains(repair)) {
      return null;
    }
    if (enough &&
        matches.every((match) => _knownText(match.repairs) == repair)) {
      return RepairImpact(
        label,
        RepairImpactStatus.matched,
        'Compared with listings reporting the same repair history.',
      );
    }
    return RepairImpact(
      label,
      RepairImpactStatus.verify,
      'Ask for the Parts and Service History and test the repaired feature.',
      reason: _comparison == null
          ? 'AI repair estimates require a connection to the evaluation server.'
          : 'A repair estimate is unavailable for this comparison.',
    );
  }

  List<AccessoryValue> _reportedAccessories() {
    final inclusions = listing.value('Inclusions');
    final text = _knownText(inclusions);
    if (text == null ||
        {'none', 'unit only', 'phone only'}.contains(text) ||
        text.startsWith('no ') ||
        text.startsWith('without ')) {
      return const [];
    }
    return [AccessoryValue(inclusions)];
  }

  static String? _knownText(String? value) {
    final normalized = value
        ?.trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'^used,\s*'), '');
    return switch (normalized) {
      null ||
      '' ||
      'unknown' ||
      'n/a' ||
      'not sure' ||
      'not disclosed' ||
      'not reported' ||
      'not supplied' => null,
      _ => normalized,
    };
  }

  static final _setupRestriction = RegExp(
    r"\b(?:no(?: to)?|cannot|can not|can't|won't|refuses to|do not|don't|must not|should not|never|avoid|"
    r"bawal|huwag|wag|(?:hindi|di) (?:puwede|pwede)) (?:be )?(?:factory )?(?:(?:i|mag) ?)?"
    r"(?:reset(?:ting)?|updat(?:e|ed|ing)|eras(?:e|ed|ing))\b"
    r"(?! (?:needs? |any |(?:(?:and|or) (?:reset|update|erase) )?)"
    r"(?:issues?|problems?|restrictions?|needed|required)\b)"
    r"|\b(?:reset|update|erase)(?: (?:and|or) (?:reset|update|erase))? "
    r"(?:(?:is|are) )?(?:not allowed|prohibited|bawal)\b",
  );
  static final _faceIdFault = RegExp(
    r"\b(?:no|without) face\s*id\b(?! (?:issues?|problems?))|"
    r"\bface\s*id (?:is )?(?:broken|unavailable|not working|doesn't work|does not work|fails)\b",
  );
  static final _screenFault = RegExp(
    r"(?<!no )(?<!without )\b(?:cracked (?:screen|glass|display)|(?:screen|glass|display) (?:is )?cracked|"
    r"dead pixels|ghost touch|unresponsive touch(?:screen)?)\b",
  );
  static final _unknownParts = RegExp(r'(?<!no )\bunknown parts?\b');
  static final _networkRestriction = RegExp(
    r'(?<!no )(?<!without )\b(?:gpp|carrier locked|sim interposer)\b',
  );

  EvaluationVerdict? _offlineBuyingVerdict() {
    String text(String field) =>
        _knownText(
          listing
              .value(field)
              .replaceAll('-', ' ')
              .replaceAll('’', "'")
              .replaceAll('&', ' and '),
        ) ??
        '';

    const lockedClaims = {
      'icloud locked',
      'activation locked',
      'activation lock enabled',
      'activation lock is enabled',
      'locked to owner',
      'iphone locked to owner',
    };
    const noDefectClaims = {
      '',
      'unknown',
      'none',
      'no',
      'no issues',
      'no known issues',
      'no defects',
      'no known defects',
      'no reported defects',
      'all working',
      'everything works',
      'no unknown parts',
      'no reset issues',
      'no reset or update issues',
      'no reset or update restrictions',
      'no activation lock',
      'no icloud lock',
      'can reset and update',
      'can be reset and updated',
      'reset and activation verified',
      'no face id issues',
      'face id works',
      'face id works fine',
      'face id working',
      'face id is working',
      'n/a',
      'not sure',
      'not disclosed',
      'not reported',
      'not supplied',
    };
    final defects = text('Known defects');
    final network = text('Network lock');
    final claims = defects.split(RegExp(r'[,;.]')).map((part) => part.trim());
    if (listing.activationLocked == true ||
        (listing.activationLocked == null &&
            (claims.any(lockedClaims.contains) ||
                lockedClaims.contains(network)))) {
      return const EvaluationVerdict(
        EvaluationVerdictKind.activationLocked,
        'Activation Lock reported',
        summary: 'The phone is reported locked to its current owner.',
        nextStep: 'Ask the seller to remove Activation Lock and demonstrate setup before paying.',
      );
    }
    final setupRestricted = _setupRestriction.hasMatch(defects);
    final networkRestricted = _networkRestriction.hasMatch(network);
    final faceIdFault = _faceIdFault.hasMatch(defects);
    if (setupRestricted || networkRestricted) {
      final summary = [
        if (setupRestricted)
          'The listing reports a reset or update restriction.'
        else
          'The listing reports a carrier lock or SIM interposer.',
        if (setupRestricted && networkRestricted)
          'A carrier restriction is also reported.',
        if (faceIdFault) 'Face ID is also reported unavailable.',
      ].join(' ');
      return EvaluationVerdict(
        EvaluationVerdictKind.verifyBeforeBuying,
        'Verify before buying',
        summary: summary,
        nextStep: setupRestricted
            ? 'Ask the seller to demonstrate that the phone can be reset and activated before paying.'
            : 'Ask to test your SIM in the phone before paying.',
      );
    }
    final repairs = text('Repairs');
    final screen = text('Screen condition');
    final repairNoteReportsUnknownParts = _unknownParts.hasMatch(repairs);
    final unknownParts =
        repairNoteReportsUnknownParts || _unknownParts.hasMatch(defects);
    final screenFault = _screenFault.hasMatch(screen);
    final defectNotes = [
      if (claims.any((claim) => !noDefectClaims.contains(claim)))
        listing.value('Known defects'),
      if (screenFault && !claims.contains(screen))
        listing.value('Screen condition'),
      if (repairNoteReportsUnknownParts && !claims.contains(repairs))
        listing.value('Repairs'),
    ];
    if (defectNotes.isNotEmpty) {
      return EvaluationVerdict(
        EvaluationVerdictKind.reportedDefects,
        'Reported defects',
        summary: defectNotes.join('\n'),
        nextStep: unknownParts
            ? 'Ask the seller for the phone’s Parts and Service History.'
            : screenFault
            ? 'Ask to inspect the display and test its touch response before paying.'
            : 'Ask the seller to demonstrate the affected features before paying.',
      );
    }
    return null;
  }

  static String? _batteryBand(int? battery) => switch (battery) {
    null => null,
    < 1 || > 100 => null,
    < 80 => 'battery health below 80%',
    < 90 => 'battery health from 80% to 89%',
    _ => 'battery health of 90% or higher',
  };

  String get rangeVerdict {
    if (dealVerdict case final deal?) return deal.label;
    if (verdict case final result?
        when result.kind != EvaluationVerdictKind.price) {
      return result.headline;
    }
    if (stoppedReason != null) return 'Comparison unavailable';
    return 'Not enough listings to compare';
  }

  DealVerdict? get dealVerdict => switch (verdict?.kind) {
    null ||
    EvaluationVerdictKind.price ||
    EvaluationVerdictKind.reportedDefects => priceVerdict,
    _ => null,
  };

  DealVerdict? get priceVerdict {
    if (!enough) return null;
    return switch (rangeDifference) {
      < 0 => DealVerdict.goodDeal,
      > 0 => DealVerdict.pricedHigh,
      _ => DealVerdict.fairPrice,
    };
  }

  String? get explanation {
    if (!enough) return null;
    if (conditionMatched) {
      final details = matchedDetails.values.toList();
      final description = details.length == 1
          ? details.single
          : '${details.take(details.length - 1).join(', ')} and ${details.last}';
      return 'Compared with listings reporting $description.';
    }
    return sellerCheck;
  }

  String get sellerCheck {
    if (verdict?.nextStep case final step?) return step;
    if (repairImpact case RepairImpact(
      status: RepairImpactStatus.verify,
      :final note,
    )) {
      return note;
    }
    if (sellerQuestions.isNotEmpty) return sellerQuestions.first;
    if (_batteryBand(listing.battery) == null) {
      return 'Ask the seller for a Battery Health screenshot.';
    }
    if (_knownText(listing.value('Repairs')) == null) {
      return 'Ask the seller whether any parts were repaired or replaced.';
    }
    return 'Ask the seller for clear photos of the screen and frame.';
  }

  bool uses(String field) =>
      enough &&
      (['Model', 'Storage', 'Asking price'].contains(field) ||
          (field == 'Known defects' && defectComparison != null) ||
          (field == 'Repairs' &&
              (repairImpact?.status == RepairImpactStatus.matched ||
                  repairImpact?.status == RepairImpactStatus.adjusted)) ||
          matchedDetails.containsKey(field));

  double get rangeDifference {
    if (!enough) return 0;
    if (_comparison case final comparison?) return comparison.difference;
    final price = listing.price;
    return price - price.clamp(low, high);
  }

  String? get rangeDifferenceText {
    final difference = rangeDifference;
    if (difference == 0) return null;
    final side = difference < 0 ? 'below' : 'above';
    return '${pesos(difference.abs())} $side the $rangeDescription';
  }

  String get rangeDescription => partialEstimate
      ? 'partial estimate'
      : hasPriceAdjustment
      ? 'estimated range'
      : defectComparison != null
      ? 'matched range'
      : priceIsReference
      ? 'reference range'
      : 'usual range';

  List<int> get prices => matches.map((c) => c.price).toList()..sort();
  double get medianAskingPrice => percentile(prices, .5);
  double get median => _comparison?.median ?? medianAskingPrice;
  double get low => _comparison?.low ?? percentile(prices, .25).roundToDouble();
  double get high =>
      _comparison?.high ?? percentile(prices, .75).roundToDouble();
}

typedef EvaluationLoader = Future<Evaluation> Function(Listing listing);

class Message {
  Message(
    this.text, {
    this.buyer = false,
    this.proposal = false,
    this.reply = '',
  });
  String text;
  final bool buyer, proposal;
  final String reply;
  String? sendError;
}

class Session {
  Session(this.listing, {this._evaluate, this._result});
  static const sellerQuestion = 'What should I ask the seller?';
  static const fairOfferQuestion = 'What’s a fair offer?';

  Listing listing;
  final EvaluationLoader? _evaluate;
  Evaluation? _result;
  final List<Message> messages = [];
  final _replyingTo = ValueNotifier<Message?>(null);
  ValueListenable<Message?> get replyingTo => _replyingTo;
  final _pending = <String, ListingUpdate>{};
  List<ListingUpdate> get pendingUpdates => List.unmodifiable(_pending.values);
  int? get pendingBattery =>
      int.tryParse(_pending['Battery health']?.value ?? '');
  Message? get pendingMessage =>
      _pending.isEmpty ? null : messages.lastWhere((m) => m.proposal);
  String? change;
  void editPending(String field, String value) {
    final pending = _pending[field];
    if (pending == null) return;
    if (value.isEmpty || value == listing.value(field)) {
      _pending.remove(field);
    } else {
      _pending[field] = ListingUpdate(
        field,
        value,
        evidence: pending.evidence,
        source: 'Buyer edit',
      );
    }
    if (pendingMessage case final message?) {
      message.text = _proposalSummary(message.reply);
    }
  }

  String _proposalSummary(String reply) => [
    if (reply.isNotEmpty) reply,
    for (final update in _pending.values)
      '${update.field} · ${_formatUpdate(update.field, listing.value(update.field))} → ${_formatUpdate(update.field, update.value)}',
  ].join('\n');

  String _formatUpdate(String field, String value) {
    if (field == 'Battery health' && value != 'Unknown') return '$value%';
    final price = field == 'Asking price' ? double.tryParse(value) : null;
    return price == null ? value : pesos(price);
  }

  bool startChat(Message message) {
    if (_replyingTo.value != null) return false;
    messages.remove(message);
    messages.add(message);
    message.sendError = null;
    _replyingTo.value = message;
    return true;
  }

  void finishChat(ListingChatReply? reply, {String? error}) {
    if (reply != null) {
      _receive(reply);
    } else {
      _replyingTo.value?.sendError = error ?? 'Could not get a reply.';
    }
    _replyingTo.value = null;
  }

  void _receive(ListingChatReply reply) {
    final updates = reply.updates.where(
      (update) => fields.contains(update.field),
    );
    for (final update in updates) {
      if (listing.value(update.field) == update.value) {
        _pending.remove(update.field);
      } else {
        _pending[update.field] = update;
      }
    }
    if (_pending.isNotEmpty && updates.isNotEmpty) {
      messages.add(
        Message(
          _proposalSummary(reply.text),
          proposal: true,
          reply: reply.text,
        ),
      );
    } else if (reply.text.isNotEmpty) {
      messages.add(Message(reply.text));
    }
  }

  Evaluation get evaluation => _result ?? Evaluation(listing);

  Future<Evaluation>? requestEvaluation(Listing draft) =>
      _evaluate?.call(draft);

  String get comparisonQuestion {
    final result = evaluation;
    final buyingQuestion = switch (result.verdict?.kind) {
      EvaluationVerdictKind.verifyBeforeBuying => 'Why verify before buying?',
      EvaluationVerdictKind.reportedDefects =>
        'How do these defects affect the evaluation?',
      EvaluationVerdictKind.activationLocked =>
        'What does Activation Lock mean?',
      _ => null,
    };
    if (buyingQuestion != null) return buyingQuestion;
    if (result.stoppedReason != null) {
      return 'Why is the comparison unavailable?';
    }
    if (!result.enough) return 'Why are there too few matches?';
    return switch (result.rangeDifference) {
      > 0 => 'Why is the price high?',
      < 0 => 'Why is the price low?',
      _ => 'How does this price compare?',
    };
  }

  String _comparisonReply() {
    final result = evaluation;
    final verdict = result.verdict;
    if (verdict != null && verdict.isBuyingCheck) {
      return [verdict.summary, verdict.nextStep].whereType<String>().join(' ');
    }
    if (result.stoppedReason case final reason?) return reason;
    if (!result.enough) {
      return 'I found ${result.matches.length} listings for this model and storage. '
          'A comparison needs at least ${result.requiredMatches}.';
    }
    final range = '${pesos(result.low)}–${pesos(result.high)}';
    final difference = result.rangeDifferenceText ?? 'within the usual range';
    final comparison =
        'The ${pesos(listing.price)} asking price is $difference of $range.';
    return [
      if (result.priceVerdict case final verdict?) '**${verdict.label}**',
      comparison,
      if (result.conditionMatched) result.explanation!,
    ].join('\n');
  }

  String _fairOfferReply() {
    final result = evaluation;
    if (!result.enough ||
        result.verdict?.kind == EvaluationVerdictKind.verifyBeforeBuying) {
      return _comparisonReply();
    }
    if (result.priceIsReference || result.partialEstimate) {
      return 'Some issues could still affect a fair offer. ${result.sellerCheck}';
    }
    if (listing.price < result.low) {
      return 'The ${pesos(listing.price)} asking price is already below the '
          '${result.rangeDescription}. ${result.sellerCheck}';
    }
    return '**${pesos(result.low)} is a starting offer if the phone checks out.**\n'
        'The ${result.rangeDescription} is ${pesos(result.low)}–${pesos(result.high)}.';
  }

  void commit(Listing draft, {Evaluation? result}) {
    final before = evaluation;
    final changed = fields
        .where((f) => listing.value(f) != draft.value(f))
        .toList();
    change = listEquals(listing.customDetails, draft.customDetails)
        ? null
        : 'Listing details updated.';
    listing = draft.copy();
    _result = result;
    final after = evaluation;
    if (changed.isNotEmpty) {
      final beforeVerdict = before.verdict;
      final afterVerdict = after.verdict;
      final guidanceChanged =
          (beforeVerdict?.isBuyingCheck == true ||
              afterVerdict?.isBuyingCheck == true) &&
          (beforeVerdict?.kind != afterVerdict?.kind ||
              beforeVerdict?.summary != afterVerdict?.summary ||
              beforeVerdict?.nextStep != afterVerdict?.nextStep);
      final previousMatches = {
        for (final match in before.matches) match.id ?? match,
      };
      final comparison = after.stoppedReason != null
          ? 'Comparison unavailable.'
          : !after.enough
          ? 'Not enough listings to compare.'
          : before.conditionMatched && !after.conditionMatched
          ? 'Now comparing by model and storage only.'
          : !before.enough ||
                before.listing.price != after.listing.price ||
                before.matches.length != after.matches.length ||
                after.matches.any(
                  (match) => !previousMatches.contains(match.id ?? match),
                ) ||
                before.low != after.low ||
                before.high != after.high
          ? 'Comparison updated.'
          : 'No change to the price comparison.';
      final guidance = guidanceChanged ? 'Buying guidance updated. ' : '';
      change = '${changed.join(', ')} updated. $guidance$comparison';
    }
  }

  void send(String input) {
    messages.add(Message(input, buyer: true));
    final text = input.toLowerCase();
    final number = RegExp(r'\b(\d{1,3})\s*%').firstMatch(text);
    if (text == sellerQuestion.toLowerCase()) {
      messages.add(Message(evaluation.sellerCheck));
    } else if (text == fairOfferQuestion.toLowerCase() ||
        text == "what's a fair offer?") {
      messages.add(Message(_fairOfferReply()));
    } else if (text == comparisonQuestion.toLowerCase()) {
      messages.add(Message(_comparisonReply()));
    } else if (text.contains('what if') ||
        text.contains('suppose') ||
        text.contains('hypothetical')) {
      messages.add(
        Message(
          'A different battery percentage can change which listings are compared when enough report similar battery health. A hypothetical does not update your listing.',
        ),
      );
    } else if (text.contains('battery') &&
        number != null &&
        (text.contains('seller') ||
            text.contains('battery health is') ||
            text.contains('battery is'))) {
      final n = int.parse(number[1]!);
      if (n < 1 || n > 100) {
        messages.add(
          Message(
            'Battery health must be a whole percentage from 1 to 100. Check the value with the seller.',
          ),
        );
      } else {
        _receive(ListingChatReply('', [ListingUpdate('Battery health', '$n')]));
      }
    } else if (text.contains('battery')) {
      messages.add(
        Message(
          'Battery health can change which listings support the result when enough report a similar percentage. Ask the seller for a Battery Health screenshot.',
        ),
      );
    } else {
      messages.add(
        Message(
          'I can explain the price comparison or help you check the battery health.',
        ),
      );
    }
  }

  Listing? get pendingDraft {
    if (_pending.isEmpty) return null;
    final draft = listing.copy();
    for (final update in _pending.values) {
      draft.set(update.field, update.value, update.source);
    }
    return draft;
  }

  void applyPending({Evaluation? result}) {
    final draft = pendingDraft;
    if (draft == null) return;
    commit(draft, result: result);
    _pending.clear();
  }
}
