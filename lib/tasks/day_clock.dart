import 'dart:async';

import 'package:flutter/foundation.dart';

import 'deadlines.dart' show dayOf;

/// The local day, as a notifier that fires only when it changes. [start] looks once a minute: a
/// timer set for midnight would come late after the machine slept through it.
class DayClock extends ValueNotifier<DateTime> {
  DayClock({DateTime Function()? now}) : this._(now ?? DateTime.now);

  DayClock._(this._now) : super(dayOf(_now()));

  final DateTime Function() _now;
  Timer? _timer;

  static const every = Duration(minutes: 1);

  void start() => _timer ??= Timer.periodic(every, (_) => check());

  void check() => value = dayOf(_now());

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
