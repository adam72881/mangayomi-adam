import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// User work (opening a title, switching Popular / Latest, a listing the
/// reader is waiting on) always goes ahead of background cover fills.
enum IsolateCallPriority { user, background }

/// Cancelled when the browse page is left, reloaded, or the chip changes.
class IsolateCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final listeners = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in listeners) {
      listener();
    }
  }

  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }
}

class IsolateCallCancelled implements Exception {
  const IsolateCallCancelled();

  @override
  String toString() => 'Richiesta alla fonte annullata.';
}

/// Admission control for the isolate pool.
///
/// Background cover fetches may use at most [backgroundLimit] workers and
/// never start while a user call is waiting. User calls may use the whole
/// pool.
class IsolatePoolScheduler {
  IsolatePoolScheduler({this.poolSize = 4, this.backgroundLimit = 2});

  final int poolSize;
  final int backgroundLimit;

  int _busy = 0;
  int _backgroundBusy = 0;
  final List<Completer<void>> _userWaiters = [];
  final List<Completer<void>> _backgroundWaiters = [];

  int get busy => _busy;
  int get backgroundBusy => _backgroundBusy;
  int get userWaiting => _userWaiters.length;
  int get backgroundWaiting => _backgroundWaiters.length;

  bool _canRun(IsolateCallPriority priority) {
    if (_busy >= poolSize) return false;
    if (priority == IsolateCallPriority.background) {
      if (_userWaiters.isNotEmpty) return false;
      if (_backgroundBusy >= backgroundLimit) return false;
    }
    return true;
  }

  Future<void> acquire(
    IsolateCallPriority priority, {
    IsolateCancelToken? cancelToken,
  }) {
    if (cancelToken?.isCancelled ?? false) {
      return Future.error(const IsolateCallCancelled());
    }
    if (_canRun(priority)) {
      _busy++;
      if (priority == IsolateCallPriority.background) _backgroundBusy++;
      return Future.value();
    }
    final waiter = Completer<void>();
    if (priority == IsolateCallPriority.user) {
      _userWaiters.add(waiter);
    } else {
      _backgroundWaiters.add(waiter);
    }
    cancelToken?.onCancel(() {
      if (waiter.isCompleted) return;
      _userWaiters.remove(waiter);
      _backgroundWaiters.remove(waiter);
      waiter.completeError(const IsolateCallCancelled());
    });
    return waiter.future;
  }

  void release(IsolateCallPriority priority) {
    if (_busy > 0) _busy--;
    if (priority == IsolateCallPriority.background && _backgroundBusy > 0) {
      _backgroundBusy--;
    }
    _pump();
  }

  void _pump() {
    while (_userWaiters.isNotEmpty && _canRun(IsolateCallPriority.user)) {
      final next = _userWaiters.removeAt(0);
      if (next.isCompleted) continue;
      _busy++;
      next.complete();
    }
    while (_backgroundWaiters.isNotEmpty &&
        _canRun(IsolateCallPriority.background)) {
      final next = _backgroundWaiters.removeAt(0);
      if (next.isCompleted) continue;
      _busy++;
      _backgroundBusy++;
      next.complete();
    }
  }
}

/// Keeps an auto-dispose provider alive while its source call is pending.
///
/// `ref.read(provider.future)` does not keep listening to the provider, so an
/// auto-dispose provider read that way is disposed at the end of the event
/// loop and [Ref.onDispose] cancelled the call before the source answered
/// ("Source call cancelled" on detail pages and library updates).
///
/// The returned callback must be called when the call finishes, so the
/// provider can be disposed once nobody listens to it. A provider that
/// a screen was watching is still cancelled when that screen leaves, switches
/// chip, or reloads it: losing the last listener cancels the call, and
/// disposing or invalidating the provider cancels it too.
void Function() keepSourceCallAlive(Ref ref, IsolateCancelToken token) {
  final link = ref.keepAlive();
  // `ref.read(provider.future)` ascolta il provider e smette subito, quindi
  // onCancel scatta anche per una semplice lettura. Si considera "osservato"
  // solo se dopo il turno sincrono corrente c'e' ancora un ascoltatore: solo
  // allora la perdita dell'ultimo ascoltatore (schermata chiusa, chip cambiato)
  // annulla la chiamata.
  var watched = false;
  scheduleMicrotask(() {
    if (ref.mounted && !ref.isPaused) watched = true;
  });
  // Una prima lettura senza osservatori non impedisce di annullare una
  // richiesta che la schermata ha iniziato ad osservare successivamente.
  ref.onResume(() => watched = true);
  var released = false;
  void release() {
    if (released) return;
    released = true;
    link.close();
  }

  // onCancel scatta anche se una route copre la pagina (ad esempio la
  // verifica). Il listener è in pausa, non è stato rimosso. Lasciamo che
  // Riverpod distingua i due casi: solo la rimozione effettiva dell'ultimo
  // listener o l'invalidazione provocano onDispose e annullano il lavoro.
  ref.onCancel(() {
    if (watched) release();
  });
  ref.onDispose(token.cancel);
  // Nelle letture senza listener consegnare prima il risultato.
  return () => Timer.run(release);
}
