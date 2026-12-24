import 'dart:async';
import 'dart:isolate';

/// Runs work on another isolate and returns its result.
typedef Apart = Future<R> Function<R>(FutureOr<R> Function() work);

/// How sync runs its long steps: on another isolate, so that the screen
/// keeps drawing. Widget tests, whose clock is fake, run them in place.
Apart runApart = Isolate.run;

/// Runs work in place: for widget tests only.
Future<R> runInPlace<R>(FutureOr<R> Function() work) async => work();
