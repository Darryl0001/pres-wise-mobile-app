import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/evaluation.dart';

class EvaluationRequestFailed implements Exception {
  const EvaluationRequestFailed(this.message);

  final String message;
}

class EvaluationApi {
  const EvaluationApi(this.baseUrl, {this._client});

  static const configuredUrl = String.fromEnvironment('SECOND_LOOK_API_URL');
  final String baseUrl;
  final http.Client? _client;

  static const _fieldNames = {
    'repairs': 'Repairs',
    'listed_condition': 'Listed condition',
    'battery_health': 'Battery health',
  };

  static Map<String, Object?> listingPayload(Listing listing) {
    String? optional(String field) {
      final value = listing.value(field);
      return value == 'Unknown' ? null : value;
    }

    return {
      'model': listing.value('Model'),
      'storage': listing.value('Storage'),
      'asking_price': listing.price,
      'battery_health': listing.battery,
      'listed_condition': optional('Listed condition'),
      'screen_condition': ?optional('Screen condition'),
      'repairs': optional('Repairs'),
      'known_defects': optional('Known defects'),
      'inclusions': ?optional('Inclusions'),
      'network_lock': optional('Network lock'),
      'activation_locked': ?listing.activationLocked,
    };
  }

  Future<Evaluation> evaluate(Listing listing) async {
    try {
      final base = Uri.parse(baseUrl);
      final url = base.replace(
        path: '${base.path.replaceFirst(RegExp(r'/+$'), '')}/v1/evaluations',
      );
      final payload = listingPayload(listing);
      final mayHaveDefects = [
        'known_defects',
        'screen_condition',
        'repairs',
      ].any((field) => payload[field] != null);
      final post = _client?.post ?? http.post;
      final response = await post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(Duration(seconds: mayHaveDefects ? 42 : 8));
      if (response.statusCode == 422) {
        throw const EvaluationRequestFailed(
          'The server could not use these listing details. Check them and try again.',
        );
      }
      if (response.statusCode != 200) {
        throw const EvaluationRequestFailed(
          'The comparison server is unavailable. Try again.',
        );
      }
      return _decode(
        listing,
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>,
      );
    } on TimeoutException {
      throw const EvaluationRequestFailed('The request timed out. Try again.');
    } on http.ClientException {
      throw const EvaluationRequestFailed(
        'Could not reach the comparison server. Try again.',
      );
    } on FormatException {
      throw const EvaluationRequestFailed(
        'The server returned an invalid response.',
      );
    } on TypeError {
      throw const EvaluationRequestFailed(
        'The server returned an invalid response.',
      );
    } on ArgumentError {
      throw const EvaluationRequestFailed(
        'Check the comparison server address.',
      );
    }
  }

  Evaluation _decode(Listing listing, Map<String, dynamic> data) {
    final status = data['status'] as String;
    final comparison = data['comparison'] as Map<String, dynamic>?;
    final minimum = data['minimum_matches'] as int;
    final matches = [
      for (final row in (data['matches'] as List).cast<Map<String, dynamic>>())
        Comparable(
          row['asking_price'] as int,
          row['location'] as String,
          row['age_days'] as int?,
          row['battery_health'] == null
              ? 'Unknown'
              : '${row['battery_health']}%',
          model: row['model'] as String,
          storage: row['storage'] as String,
          condition: row['listed_condition'] as String?,
          repairs: row['repairs'] as String?,
          id: row['id'] as String,
          source: row['source'] as String? ?? 'sample',
        ),
    ];
    if (!['compared', 'insufficient_data', 'stopped'].contains(status) ||
        minimum < 1 ||
        matches.length != data['matched_count'] ||
        (status == 'compared') != (comparison != null) ||
        (status == 'compared') != (matches.length >= minimum)) {
      throw const FormatException('Inconsistent evaluation response');
    }
    final matchedDetails = <String, String>{};
    final skippedFilters = <String>[];
    for (final filter
        in (data['filters'] as List).cast<Map<String, dynamic>>()) {
      final field = filter['field'] as String;
      final label = _fieldNames[field]!;
      final value = filter['value'] as String;
      final count = filter['matching_count'] as int;
      if (filter['applied'] as bool) {
        matchedDetails[label] = switch (field) {
          'repairs' => 'the same repair history',
          'listed_condition' => 'the same listed condition',
          _ => value,
        };
      } else if (count < minimum) {
        skippedFilters.add('$label was skipped. Only $count matched.');
      }
    }
    final verdict = data['verdict'] as Map<String, dynamic>?;
    final repairImpact = _decodeRepairImpact(
      data['repair_impact'] as Map<String, dynamic>?,
    );
    final repairDeduction = repairImpact?.amount ?? 0;
    final defectComparison = _decodeDefectComparison(
      data['defect_comparison'] as Map<String, dynamic>?,
      comparison,
      repairDeduction,
    );
    if (repairDeduction > 0) {
      final total =
          repairDeduction + (defectComparison?.adjustment?.deduction ?? 0);
      final baseLow = repairImpact!.referenceLow!;
      final baseHigh = repairImpact.referenceHigh!;
      if (baseLow <= total ||
          baseHigh < baseLow ||
          baseLow - total != comparison?['low'] ||
          baseHigh - total != comparison?['high']) {
        throw const FormatException('Invalid repair adjustment');
      }
    }
    return Evaluation.fromBackend(
      listing,
      matches: matches,
      matchedDetails: matchedDetails,
      recencyDays: data['recency_days'] as int,
      requiredMatches: minimum,
      stoppedReason: status == 'stopped' ? data['reason'] as String : null,
      defectComparison: defectComparison,
      providedRepairImpact: repairImpact,
      providedAccessoryValues: _decodeAccessoryValues(
        data['accessory_values'] as List?,
      ),
      aiEstimateUnavailable: data['ai_estimate_unavailable'] as bool? ?? false,
      readings: ListingReading.decode(data['readings'] as List?),
      dataSource: data['source'] as String?,
      defectImpacts: [
        for (final impact
            in (data['defect_impacts'] as List? ?? const [])
                .cast<Map<String, dynamic>>())
          DefectImpact(
            impact['label'] as String,
            DefectImpactStatus.values.firstWhere(
              (status) => status.apiValue == impact['status'],
              orElse: () =>
                  throw const FormatException('Unknown defect impact'),
            ),
          ),
      ],
      providedVerdict: verdict == null
          ? null
          : EvaluationVerdict(
              EvaluationVerdictKind.values.firstWhere(
                (kind) => kind.apiValue == verdict['kind'],
                orElse: () => throw const FormatException(
                  'Unrecognized evaluation verdict',
                ),
              ),
              verdict['headline'] as String,
              summary: verdict['summary'] as String?,
              nextStep: verdict['next_step'] as String?,
            ),
      warnings: (data['warnings'] as List).cast<String>(),
      sellerQuestions: (data['seller_questions'] as List).cast<String>(),
      skippedFilters: skippedFilters,
      comparison: comparison == null
          ? null
          : (
              low: (comparison['low'] as num).toDouble(),
              high: (comparison['high'] as num).toDouble(),
              median: (comparison['median'] as num).toDouble(),
              difference: (comparison['difference'] as num).toDouble(),
            ),
    );
  }

  List<AccessoryValue>? _decodeAccessoryValues(List<dynamic>? rows) {
    if (rows == null) return null;
    return [
      for (final row in rows.cast<Map<String, dynamic>>())
        AccessoryValue(
          row['label'] as String,
          status: AccessoryValueStatus.values.firstWhere(
            (status) => status.apiValue == row['status'],
            orElse: () =>
                throw const FormatException('Unknown accessory value'),
          ),
          amount: row['amount'] as int?,
          low: row['low'] as int?,
          high: row['high'] as int?,
          observations: row['observations'] as int?,
          note: row['note'] as String?,
        ),
    ];
  }

  RepairImpact? _decodeRepairImpact(Map<String, dynamic>? data) {
    if (data == null) return null;
    final status = RepairImpactStatus.values.firstWhere(
      (value) => value.name == data['status'],
      orElse: () => throw const FormatException('Unknown repair impact'),
    );
    final label = data['label'] as String;
    final note = data['note'] as String;
    final amount = data['amount'] as int?;
    final baseLow = data['reference_low'] as int?;
    final baseHigh = data['reference_high'] as int?;
    if (label.trim().isEmpty ||
        note.trim().isEmpty ||
        (status == RepairImpactStatus.adjusted
            ? amount == null ||
                  amount <= 0 ||
                  baseLow == null ||
                  baseHigh == null
            : amount != null || baseLow != null || baseHigh != null)) {
      throw const FormatException('Invalid repair impact');
    }
    return RepairImpact(
      label,
      status,
      note,
      reason: data['reason'] as String?,
      amount: amount,
      referenceLow: baseLow,
      referenceHigh: baseHigh,
    );
  }

  DefectComparison? _decodeDefectComparison(
    Map<String, dynamic>? data,
    Map<String, dynamic>? comparison,
    int repairDeduction,
  ) {
    if (data == null) return null;
    final method = data['method'] as String;
    final ai = method == 'ai_adjusted';
    final defect = data['defect'] as String;
    final adjustment = data['adjustment'] as Map<String, dynamic>?;
    if (comparison == null ||
        !['same_defect', 'adjusted', 'ai_adjusted'].contains(method) ||
        (method != 'same_defect') != (adjustment != null)) {
      throw const FormatException('Inconsistent defect comparison');
    }
    if (adjustment == null) return DefectComparison(defect);
    final deduction = adjustment['deduction'] as int;
    final referenceLow = adjustment['reference_low'] as int;
    final referenceHigh = adjustment['reference_high'] as int;
    final samplePairs = ai ? null : adjustment['sample_pairs'] as int;
    final aiLines = ai
        ? [
            for (final entry
                in (adjustment['lines'] as List).cast<Map<String, dynamic>>())
              AIDefectLine(
                (entry['faults'] as List).cast<String>(),
                entry['amount'] as int?,
                entry['note'] as String,
              ),
          ]
        : const <AIDefectLine>[];
    if (deduction < 0 ||
        (!ai && (deduction == 0 || samplePairs! <= 0)) ||
        (ai &&
            (!aiLines.any((line) => line.amount != null) ||
                aiLines.any(
                  (line) =>
                      line.faults.isEmpty ||
                      line.faults.any((fault) => fault.trim().isEmpty) ||
                      (line.amount ?? 0) < 0 ||
                      line.note.trim().isEmpty,
                ) ||
                aiLines.fold(0, (sum, line) => sum + (line.amount ?? 0)) !=
                    deduction)) ||
        referenceLow <= deduction + repairDeduction ||
        referenceHigh < referenceLow ||
        referenceLow - deduction - repairDeduction != comparison['low'] ||
        referenceHigh - deduction - repairDeduction != comparison['high']) {
      throw const FormatException('Invalid price adjustment');
    }
    return DefectComparison(
      defect,
      adjustment: PriceAdjustment(
        deduction: deduction,
        referenceLow: referenceLow,
        referenceHigh: referenceHigh,
        samplePairs: samplePairs,
        sampleStart: DateTime.tryParse(
          adjustment['sample_start'] as String? ?? '',
        ),
        sampleEnd: DateTime.tryParse(adjustment['sample_end'] as String? ?? ''),
        aiLines: aiLines,
      ),
    );
  }
}
