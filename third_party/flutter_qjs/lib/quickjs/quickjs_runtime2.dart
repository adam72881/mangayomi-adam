/* START PARTS IMPORT QJS ENGINE */
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_qjs/javascript_runtime.dart';
import 'package:flutter_qjs/js_eval_result.dart';

import 'ffi.dart';

export 'ffi.dart' show JSEvalFlag, JSRef;

part 'isolate.dart';
part 'object.dart';
part 'wrapper.dart';

/// Handler function to manage js module.
typedef _JsModuleHandler = String Function(String name);

/// Handler to manage unhandled promise rejection.
typedef _JsHostPromiseRejectionHandler = void Function(dynamic reason);

/// Quickjs engine for flutter.
class QuickJsRuntime2 extends JavascriptRuntime {
  Pointer<JSRuntime>? _rt;
  Pointer<JSContext>? _ctx;

  /// Max stack size for quickjs.
  int stackSize;

  /// Max stack size for quickjs.
  final int? timeout;

  /// Max memory for quickjs.
  final int? memoryLimit;

  /// Message Port for event loop. Close it to stop dispatching event loop.
  ReceivePort port = ReceivePort();

  /// Channel setter installed by [initChannelFunctions]. Freed before the
  /// runtime closes, otherwise QuickJS reports it as a reference leak.
  JSRef? _channelSetter;

  /// Handler function to manage js module.
  final _JsModuleHandler? moduleHandler;

  /// Handler function to manage js module.
  final _JsHostPromiseRejectionHandler? hostPromiseRejectionHandler;

  QuickJsRuntime2({
    this.moduleHandler,
    this.stackSize = 1024 * 1024,
    this.timeout,
    this.memoryLimit,
    this.hostPromiseRejectionHandler,
  }) {
    this.init();
  }

  _ensureEngine() {
    if (_rt != null) return;
    final rt = jsNewRuntime(
      (ctx, type, ptr) {
        try {
          switch (type) {
            case JSChannelType.METHON:
              final pdata = ptr.cast<Pointer<JSValue>>();
              final argc = (pdata + 1).value.cast<Int32>().value;
              final pargs = [];
              for (var i = 0; i < argc; ++i) {
                pargs.add(
                  _jsToDart(
                    ctx,
                    Pointer.fromAddress(
                      (pdata + 2).value.address + sizeOfJSValue * i,
                    ),
                  ),
                );
              }
              final JSInvokable func = _jsToDart(ctx, (pdata + 3).value);
              return _dartToJs(
                ctx,
                func.invoke(pargs, _jsToDart(ctx, (pdata + 0).value)),
              );
            case JSChannelType.MODULE:
              if (moduleHandler == null) throw JSError('No ModuleHandler');
              final ret = moduleHandler!(
                ptr.cast<Utf8>().toDartString(),
              ).toNativeUtf8();
              Future.microtask(() {
                malloc.free(ret);
              });
              return ret.cast();
            case JSChannelType.PROMISE_TRACK:
              final err = _parseJSException(ctx, ptr);
              if (hostPromiseRejectionHandler != null) {
                hostPromiseRejectionHandler!(err);
              } else {
                print('unhandled promise rejection: $err');
              }
              return nullptr;
            case JSChannelType.FREE_OBJECT:
              final rt = ctx.cast<JSRuntime>();
              _DartObject.fromAddress(rt, ptr.address)?.free();
              return nullptr;
          }
          throw JSError('call channel with wrong type');
        } catch (e) {
          if (type == JSChannelType.FREE_OBJECT) {
            print('DartObject release error: $e');
            return nullptr;
          }
          if (type == JSChannelType.MODULE) {
            print('host Promise Rejection Handler error: $e');
            return nullptr;
          }
          final throwObj = _dartToJs(ctx, e);
          final err = jsThrow(ctx, throwObj);
          jsFreeValue(ctx, throwObj);
          if (type == JSChannelType.MODULE) {
            jsFreeValue(ctx, err);
            return nullptr;
          }
          return err;
        }
      },
      timeout ?? 0,
      port,
    );
    final stackSize = this.stackSize;
    if (stackSize > 0) jsSetMaxStackSize(rt, stackSize);
    final memoryLimit = this.memoryLimit ?? 0;
    if (memoryLimit > 0) jsSetMemoryLimit(rt, memoryLimit);
    _rt = rt;
    _ctx = jsNewContext(rt);
  }

  /// Free Runtime and Context which can be recreate when evaluate again.
  close() {
    final setter = _channelSetter;
    _channelSetter = null;
    setter?.free();
    final promiseHelper = localContext.remove('makeQuerablePromise');
    if (promiseHelper is JSRef) promiseHelper.free();
    final rt = _rt;
    final ctx = _ctx;
    if (rt != null) markJsRuntimeDead(rt);
    _rt = null;
    _ctx = null;
    if (ctx != null) jsFreeContext(ctx);
    if (rt == null) return;
    _executePendingJob();
    try {
      jsFreeRuntime(rt);
    } on String catch (e) {
      throw JSError(e);
    }
  }

  void _executePendingJob() {
    final rt = _rt;
    final ctx = _ctx;
    if (rt == null || ctx == null) return;
    while (true) {
      int err = jsExecutePendingJob(rt);
      if (err <= 0) {
        if (err < 0) print(_parseJSException(ctx));
        break;
      }
    }
  }

  /// Dispatch JavaScript Event loop.
  Future<void> dispatch() async {
    //await for (final _ in port) {
    _executePendingJob();
    //}
  }

  @override
  void setInspectable(bool inspectable) {
    // Nothing to do.
  }

  /// Evaluate js script.
  JsEvalResult evaluate(
    String command, {
    String? name,
    int? evalFlags,
    String? sourceUrl,
  }) {
    _ensureEngine();
    final ctx = _ctx!;
    final jsval = jsEval(
      ctx,
      command,
      name ?? '<eval>',
      evalFlags ?? JSEvalFlag.GLOBAL,
    );

    if (jsIsException(jsval) != 0) {
      jsFreeValue(ctx, jsval);
      JSError exception = _parseJSException(ctx);
      return JsEvalResult(exception.toString(), exception, isError: true);
    }
    final result = _jsToDart(ctx, jsval);
    jsFreeValue(ctx, jsval);
    return JsEvalResult(result?.toString() ?? "null", result);
  }

  JsEvalResult evaluateBytecode(Uint8List bytecode) {
    _ensureEngine();
    final ctx = _ctx!;
    final Pointer<Uint8> pointer = calloc<Uint8>(bytecode.length);
    pointer.asTypedList(bytecode.length).setAll(0, bytecode);

    final value = evaluateBytecodeFn(ctx, bytecode.length, pointer);

    calloc.free(pointer);

    if (jsIsException(value) != 0) {
      jsFreeValue(ctx, value);
      JSError exception = _parseJSException(ctx);
      return JsEvalResult(exception.toString(), exception, isError: true);
    }

    final result = _jsToDart(ctx, value);
    jsFreeValue(ctx, value);
    return JsEvalResult(result?.toString() ?? "null", result);
  }

  Uint8List compile(String script, String fileName) {
    final ctx = _ctx!;
    final scriptPtr = script.toNativeUtf8().cast<Char>();
    final fileNamePtr = fileName.toNativeUtf8().cast<Char>();
    final lengthPtr = calloc<IntPtr>();
    final value = compileFn(ctx, scriptPtr, fileNamePtr, lengthPtr);
    final length = lengthPtr.value;
    final data = Uint8List.fromList(value.asTypedList(length));

    calloc.free(scriptPtr);
    calloc.free(fileNamePtr);
    calloc.free(lengthPtr);
    calloc.free(value);

    return data;
  }

  @override
  Future<JsEvalResult> evaluateAsyncBytecode(Uint8List bytecode) {
    return Future.value(evaluateBytecode(bytecode));
  }

  @override
  JsEvalResult callFunction(Pointer<NativeType> fn, Pointer<NativeType> obj) {
    throw UnimplementedError();
  }

  @override
  T? convertValue<T>(JsEvalResult jsValue) {
    return true as T;
  }

  @override
  void markDead() {
    final rt = _rt;
    if (rt != null) markJsRuntimeDead(rt);
  }

  @override
  Future<void> waitForPendingHostFutures() => waitForJsHostFutures(_rt);

  @override
  void dispose() {
    markDead();
    try {
      port.close(); // stop dispatch loop
    } catch (_) {}
    final rt = _rt;
    if (rt != null && pendingJsHostFutures(rt) > 0) {
      // Freeing the context while a host future is still outstanding lets the
      // later completion invoke JS on freed memory. Close after they settle.
      unawaited(
        waitForJsHostFutures(rt).whenComplete(() {
          try {
            close();
          } on JSError catch (e) {
            print(e);
          }
        }),
      );
      return;
    }
    try {
      close(); // close engine
    } on JSError catch (e) {
      print(e); // catch reference leak exception
    }
  }

  @override
  Future<JsEvalResult> evaluateAsync(String code, {String? sourceUrl}) {
    return Future.value(evaluate(code, sourceUrl: sourceUrl));
  }

  @override
  int executePendingJob() {
    this.dispatch();
    return 0;
  }

  @override
  String getEngineInstanceId() {
    return this.hashCode.toString();
  }

  @override
  void initChannelFunctions() {
    JavascriptRuntime.channelFunctionsRegistered[getEngineInstanceId()] = {};
    final setToGlobalObject = evaluate(
      "(key, val) => { this[key] = val; }",
    ).rawResult;
    if (setToGlobalObject is JSRef) _channelSetter = setToGlobalObject;
    (setToGlobalObject as JSInvokable).invoke([
      'sendMessage',
      (String channelName, String message) {
        final channelFunctions = JavascriptRuntime
            .channelFunctionsRegistered[getEngineInstanceId()]!;

        if (channelFunctions.containsKey(channelName)) {
          return channelFunctions[channelName]!.call(jsonDecode(message));
        } else {
          print('No channel $channelName registered');
        }
        if (JavascriptRuntime.debugEnabled) {
          print('CHANNEL: $channelName - Message: $message');
        }
      },
    ]);
  }

  @override
  String jsonStringify(JsEvalResult jsValue) {
    throw UnimplementedError();
  }

  @override
  bool setupBridge(String channelName, void Function(dynamic args) fn) {
    final channelFunctionCallbacks =
        JavascriptRuntime.channelFunctionsRegistered[getEngineInstanceId()]!;

    if (channelFunctionCallbacks.keys.contains(channelName)) return false;

    channelFunctionCallbacks[channelName] = fn;

    return true;
  }
}

final _pendingJsHostFutures = <int, int>{};
final _jsHostFutureWaiters = <int, List<Completer<void>>>{};

void markJsRuntimeDead(Pointer<JSRuntime> rt) {
  deadJsRuntimeAddresses.add(rt.address);
}

bool jsRuntimeAlive(Pointer<JSRuntime> rt) {
  return !deadJsRuntimeAddresses.contains(rt.address) &&
      runtimeOpaques.containsKey(rt);
}

int pendingJsHostFutures(Pointer<JSRuntime> rt) =>
    _pendingJsHostFutures[rt.address] ?? 0;

void trackHostFuture(Pointer<JSRuntime> rt) {
  final key = rt.address;
  _pendingJsHostFutures[key] = (_pendingJsHostFutures[key] ?? 0) + 1;
}

void releaseHostFuture(Pointer<JSRuntime> rt) {
  final key = rt.address;
  final next = (_pendingJsHostFutures[key] ?? 1) - 1;
  if (next <= 0) {
    _pendingJsHostFutures.remove(key);
    final waiters = _jsHostFutureWaiters.remove(key);
    if (waiters != null) {
      for (final waiter in waiters) {
        if (!waiter.isCompleted) waiter.complete();
      }
    }
  } else {
    _pendingJsHostFutures[key] = next;
  }
}

Future<void> waitForJsHostFutures(Pointer<JSRuntime>? rt) {
  if (rt == null) return Future.value();
  if (pendingJsHostFutures(rt) <= 0) return Future.value();
  final waiter = Completer<void>();
  _jsHostFutureWaiters.putIfAbsent(rt.address, () => []).add(waiter);
  return waiter.future.timeout(
    const Duration(seconds: 5),
    onTimeout: () {},
  );
}
