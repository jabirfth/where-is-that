import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../backup/export_format.dart';
import '../../backup/exporter.dart';

enum ExportStage { idle, running, done, failed }

enum ExportFailure { noSpace, cancelled, other }

/// Where the export stands; kept in memory only (data-model.md, "Export
/// job and import job").
@immutable
class ExportJobState {
  const ExportJobState._(
    this.stage, {
    this.done = 0,
    this.total = 1,
    this.file,
    this.protected = false,
    this.failure,
    this.needed = 0,
  });

  static const idle = ExportJobState._(ExportStage.idle);

  final ExportStage stage;
  final int done;
  final int total;

  /// The finished file, once [stage] is done.
  final File? file;

  /// The finished file is protected by a passphrase.
  final bool protected;
  final ExportFailure? failure;

  /// Free space needed, for [ExportFailure.noSpace].
  final int needed;

  int get percent => total == 0 ? 0 : (100 * done / total).floor();
}

/// Runs one export at a time, so that it goes on while the owner leaves the
/// screen; Settings shows its progress.
class ExportJob extends ValueNotifier<ExportJobState> {
  ExportJob(this._exporter) : super(ExportJobState.idle);

  final Exporter _exporter;
  CancelToken? _cancel;

  bool get running => value.stage == ExportStage.running;

  Future<ExportPlan> plan(PhotoChoice choice) => _exporter.plan(choice);

  /// Starts the export; does nothing while one runs. Never throws: the
  /// outcome is in [value]. The passphrase is not kept.
  Future<void> start(ExportPlan plan, {String? passphrase}) async {
    if (running) return;
    final cancel = _cancel = CancelToken();
    final protected = passphrase != null;
    value = const ExportJobState._(ExportStage.running);
    try {
      final file = await _exporter.run(
        plan,
        passphrase: passphrase,
        cancel: cancel,
        progress: (done, total) {
          if (!cancel.cancelled) {
            value = ExportJobState._(
              ExportStage.running,
              done: done,
              total: total,
            );
          }
        },
      );
      value = ExportJobState._(
        ExportStage.done,
        done: 1,
        file: file,
        protected: protected,
      );
    } on NotEnoughSpace catch (error) {
      value = ExportJobState._(
        ExportStage.failed,
        failure: ExportFailure.noSpace,
        needed: error.needed,
      );
    } on ExportCancelled {
      value = const ExportJobState._(
        ExportStage.failed,
        failure: ExportFailure.cancelled,
      );
    } on Object catch (error) {
      debugPrint('Export failed: $error');
      value = const ExportJobState._(
        ExportStage.failed,
        failure: ExportFailure.other,
      );
    } finally {
      _cancel = null;
    }
  }

  void cancel() => _cancel?.cancel();

  /// Back to the summary, once an export ended.
  void reset() {
    if (!running) value = ExportJobState.idle;
  }
}
