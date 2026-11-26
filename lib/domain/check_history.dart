import 'package:flutter/foundation.dart';

import 'evaluation.dart';

class CompletedCheck {
  CompletedCheck(this.session, this.completedAt);
  final Session session;
  final DateTime completedAt;
}

/// Checks live for this app session, including their applied edits and chat.
class CheckHistory extends ChangeNotifier {
  final List<CompletedCheck> _checks = [];
  List<CompletedCheck> get checks => List.unmodifiable(_checks.reversed);

  void complete(Session session) {
    if (!_checks.any((check) => identical(check.session, session))) {
      _checks.add(CompletedCheck(session, DateTime.now()));
    }
    notifyListeners();
  }
}
