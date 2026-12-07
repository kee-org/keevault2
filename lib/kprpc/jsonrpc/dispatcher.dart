/// The KeePassRPC JSON-RPC dispatcher: one request string in, one response string out, in the shape Jayrock writes.
///
/// # Shape of the replies
///
/// Jayrock (`Jayrock/src/Jayrock/JsonRpc/JsonRpcDispatcher.cs`, `CreateResponse` and `JsonRpcError.cs`) writes:
///
/// * success: `{"id": <request id>, "result": <value>}`, with `"result":null` for a null value;
/// * error: `{"id": ID, "error": {"name": "JSONRPCError", "message": MESSAGE, "errors": [{"name": TYPE,
///   "message": ...}, ...]}}`, where MESSAGE is the base exception's message and TYPE the exception type name.
///   There is no `result` member.
///
/// A handler reports an error by throwing [KprpcMethodException] (`throw new Exception("...")` in C#). Its
/// [KprpcMethodException.typeName] is the `errors[0].name`, `Exception` by default.
///
/// # Requests that differ from a plain call
///
/// * **Batches are refused.** A JSON array is answered with an error whose id is null. Jayrock cannot read a
///   batch either: `ParseRequest` calls `reader.ReadToken(JsonTokenClass.Object)` (`JsonRpcDispatcher.cs:319`),
///   which throws a `JsonException` that becomes a `BadRequestException` (`:159`, `:392`). Plan V-P7: Kee Vault
///   never batches, and the extension never sends a batch to it.
/// * **Unknown method.** Jayrock looks the method up in `ParseRequest` (`:337`), so the `id` is only in the reply
///   when the `id` member came before the `method` member in the text. The error is `MethodNotFoundException`
///   with the message `Method not found.` (`ServiceClass.cs:137`). The lookup is case-sensitive first and then
///   case-insensitive (`ServiceClass.cs:107-130`); this dispatcher does the same.
/// * **Notification (no id, or a null id).** Jayrock throws `NotSupportedException` (`:200`) that is not caught,
///   so nothing is written. This dispatcher returns null and writes nothing too.
/// * **Missing method name.** Jayrock throws `JsonRpcException` (`:212`) that is not caught, so nothing is
///   written. This dispatcher returns null.
/// * **Named parameters** (`params` as an object). Jayrock maps them to the C# parameter names
///   (`ReadParameters`, `:431-`). This dispatcher has no parameter names, so it answers with an error. KeePassRPC
///   clients never send named parameters.
/// * **Fewer positional parameters than the method has.** Jayrock calls the method with the arguments it was
///   given, and reflection throws `TargetParameterCountException`, which becomes an `InvocationException` error
///   (`TypeMethodImpl.cs:155`). This dispatcher is different on purpose: when a handler is registered with a
///   `parameterCount`, missing trailing parameters are padded with null, so the handler sees the arity it
///   declares. Extra parameters are dropped, as Jayrock drops them (`ReadParameters` reads only as many values
///   as the method has). Browser clients always send every position (a JavaScript `undefined` is written as
///   null), so the padding only matters for a truncated request.
/// * **Non-JSON input.** Jayrock throws a `JsonException`, answered with an error whose id is null. The message
///   text is Jayrock's own and is not reproduced. The name `JsonException` is.
///
/// Any exception other than [KprpcMethodException] from a handler is answered with the generic Jayrock message
/// `The JSON-RPC request could not be completed due to an error.` and the Dart exception type name as
/// `errors[0].name`. The exception is logged with its type only, because it may carry parameter values.
///
/// # Signals and the event session
///
/// Signals are notifications for the method `KPRPCListener` with `params: [<signal number>]`. The C# signal
/// (`KeePassRPCClientConnection.Signal`) is `{"id": <counter>, "method": "KPRPCListener", "params": [n]}` with the
/// counter starting at 1. That is the WebSocket form, and it is what [KprpcSessionKind.websocket] produces.
///
/// The event session (Kee Vault 1 in a web page) uses jrpc 3.1.2 (`kprpc/node_modules/jrpc/jrpc.js`):
///
/// * `remote.notify("KPRPCListener", [signal])` (`kprpc/kprpc.ts:646-648`) is `call()` without a callback
///   (`jrpc.js:310-376`). It sends `{"jsonrpc":"2.0","method":"KPRPCListener","params":[n]}`: no id, and the
///   `jsonrpc` member is first (`jrpc.js:311-314`). `transmit()` (`:114-174`) sends a single object when one
///   message is queued and an array only when more than one is queued. That does not happen here: `transmit()`
///   runs after every push, and the transmitter is set in `init` (`kprpc.ts:444`, `:506`) before any message can
///   be sent. The `dual-batch` extension (`:134-146`) only applies after `system.listComponents`, which `kprpc.ts`
///   never calls.
/// * A response is `{"jsonrpc":"2.0","id":<id>,"result":<value>}` (`jrpc.js:549-` `sendResponse`, `:551`). jrpc
///   answers an incoming request only when it has `"jsonrpc":"2.0"` (`jrpc.js:479`). Requests the extension sends
///   always have it (`kprpcClient.ts:133`).
///
/// How the extension reads them:
///
/// * The page's message goes to `EventSession.messageReciever`, which marks it `encryptionNotRequired` and
///   passes it on (`browser-addon/src/background/EventSession.ts:177-180`). Then `kprpcClient.receive`
///   (`kprpcClient.ts:261-269`), `receiveJSONRPCUnencrypted` (`:681-689`) and `processJSONRPCresponse` (`:703`)
///   run, with no check on `jsonrpc`.
/// * A reply is matched by `id` (`:708-719` for a `result`, `:732-746` for an `error`). The extension ignores
///   members it does not read, so `"jsonrpc":"2.0"` is harmless. A `result` of `false` fails the
///   `"result" in obj && obj.result !== false` test (`:708`) and is dropped with no callback, on both sessions.
///   No DTO v2 method returns a bare boolean.
/// * A notification is recognised by `"method" in obj` (`:759`). `evalJson` turns `params` into the bare signal
///   text by a regex (`:191-203`), and `KPRPCListener` passes it to `KF.ts:803-860`, which refreshes on 4, 6, 8
///   and 11; 0 and 12 are only logged. Of the signals in `Models/DataExchange/Signal.cs`, 4, 6 and 8 are
///   DATABASE_OPEN, DATABASE_CLOSED and DATABASE_SAVED.
/// * No reply is sent for a method call from the server (`:759-775`); the `result` object is built and dropped.
///
/// So the event session gets the same reply bodies as WebSocket with `"jsonrpc":"2.0"` added first, and the
/// signal is `{"jsonrpc":"2.0","method":"KPRPCListener","params":[n]}` without an id.
library;

import 'dart:convert';

import 'package:keevault/kprpc/dto/json_support.dart';
import 'package:keevault/logging/logger.dart';

/// The kind of session a request came in on. It decides the envelope of the reply and the signal format.
enum KprpcSessionKind {
  /// The web event session (Kee Vault 1 style, jrpc on the page).
  event,

  /// The WebSocket session (KeePassRPC style, on desktop).
  websocket,
}

/// Facts about the caller that a handler may need.
class KprpcCallContext {
  const KprpcCallContext({required this.features, required this.sessionKind, this.clientName = ''});

  /// The client's features, as the extension sent them (`KPRPC_FEATURE_DTO_V2` and so on).
  final List<String> features;

  final KprpcSessionKind sessionKind;

  /// The client's display name, sanitised, or empty when the session does not know it. Only the passkey audit lines
  /// use it.
  final String clientName;

  bool hasFeature(String feature) => features.contains(feature);
}

/// A method implementation. [params] is the positional parameter list, already padded or truncated to the
/// registered `parameterCount` when there is one.
typedef KprpcMethod = Future<Object?> Function(List<Object?> params, KprpcCallContext context);

/// An error a method reports to the client, as `throw new Exception(message)` does in KeePassRPC.
class KprpcMethodException implements Exception {
  const KprpcMethodException(this.message, {this.typeName = 'Exception'});

  /// Shown as the error's message, and as the message of the one entry in `errors`. It must not contain secrets.
  final String message;

  /// The exception type name written as `errors[0].name`.
  final String typeName;

  @override
  String toString() => 'KprpcMethodException($typeName): $message';
}

class _Registration {
  const _Registration(this.handler, this.parameterCount);

  final KprpcMethod handler;
  final int? parameterCount;
}

/// Dispatches KeePassRPC JSON-RPC requests to registered methods, and writes the signals.
///
/// `KprpcController` creates one instance and shares it between the web event session and every WebSocket session.
/// The signal id counter is therefore shared by all WebSocket sessions, where KeePassRPC keeps one per connection
/// (`KeePassRPCClientConnection`). That is harmless, because the extension does not use the id of a signal.
class KprpcDispatcher {
  final Map<String, _Registration> _methods = {};
  int _lastCallbackId = 0;

  /// Registers [handler] under [name]. Pass [parameterCount] to pad or truncate the positional parameters.
  void register(String name, KprpcMethod handler, {int? parameterCount}) {
    _methods[name] = _Registration(handler, parameterCount);
  }

  /// The registered method names.
  Iterable<String> get methodNames => _methods.keys;

  /// Handles one request. Returns the reply text, or null when Jayrock would write nothing (a notification).
  Future<String?> handle(String request, KprpcCallContext context) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(request);
    } on FormatException {
      return _errorReply(null, 'JsonException', 'The request is not valid JSON.', context.sessionKind);
    }
    if (decoded is List) {
      // Never batch (plan V-P7). See the library comment.
      return _errorReply(null, 'JsonException', 'Batch requests are not supported.', context.sessionKind);
    }
    if (decoded is! Map<String, dynamic>) {
      return _errorReply(null, 'JsonException', 'The request must be a JSON object.', context.sessionKind);
    }

    // Jayrock reads the members in text order, so an id that comes after a bad method is not yet known.
    final memberNames = decoded.keys.toList();
    final idIndex = memberNames.indexOf('id');
    final methodIndex = memberNames.indexOf('method');
    final idIsKnownAtMethod = memberNames.contains('id') && (methodIndex == -1 || idIndex < methodIndex);
    final id = decoded['id'];
    final requestId = idIsKnownAtMethod ? id : null;

    final methodName = decoded['method'];
    if (methodName != null && methodName is! String) {
      return _errorReply(requestId, 'JsonException', 'The method name must be a string.', context.sessionKind);
    }
    _Registration? registration;
    if (methodName is String) {
      registration = _lookup(methodName);
      if (registration == null) {
        return _errorReply(requestId, 'MethodNotFoundException', 'Method not found.', context.sessionKind);
      }
    }

    if (id == null) {
      l.w('kprpc: a request without an id was not answered');
      return null;
    }
    if (registration == null || methodName is! String) {
      l.w('kprpc: a request without a method name was not answered');
      return null;
    }

    final List<Object?> params;
    final rawParams = decoded['params'];
    if (rawParams == null) {
      params = <Object?>[];
    } else if (rawParams is List) {
      params = List<Object?>.of(rawParams);
    } else if (rawParams is Map) {
      return _errorReply(id, 'NotSupportedException', 'Named parameters are not supported.', context.sessionKind);
    } else {
      return _errorReply(id, 'JsonRpcException', 'Parameters must be a JSON array.', context.sessionKind);
    }
    _fitToArity(params, registration.parameterCount);

    try {
      final result = await registration.handler(params, context);
      return jsonEncode(_envelope(context.sessionKind, {'id': id, 'result': _encodeResult(result)}));
    } on KprpcMethodException catch (e) {
      return _errorReply(id, e.typeName, e.message, context.sessionKind);
    } catch (e) {
      // Log the type and the method only: the parameters and the results contain passwords.
      l.e('kprpc: method $methodName failed with ${e.runtimeType}');
      return _errorReply(
        id,
        e.runtimeType.toString(),
        'The JSON-RPC request could not be completed due to an error.',
        context.sessionKind,
      );
    }
  }

  /// The text of a signal (`KPRPCListener` with one number), in the form the session kind expects.
  String buildSignal(int signal, {required KprpcSessionKind kind}) {
    switch (kind) {
      case KprpcSessionKind.websocket:
        _lastCallbackId++;
        return jsonEncode({
          'id': _lastCallbackId,
          'method': 'KPRPCListener',
          'params': [signal],
        });
      case KprpcSessionKind.event:
        return jsonEncode({
          'jsonrpc': '2.0',
          'method': 'KPRPCListener',
          'params': [signal],
        });
    }
  }

  _Registration? _lookup(String name) {
    final exact = _methods[name];
    if (exact != null) return exact;
    final wanted = name.toLowerCase();
    for (final entry in _methods.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  static void _fitToArity(List<Object?> params, int? arity) {
    if (arity == null) return;
    if (params.length > arity) {
      params.removeRange(arity, params.length);
    }
    while (params.length < arity) {
      params.add(null);
    }
  }

  static Object? _encodeResult(Object? value) {
    if (value == null || value is String || value is num || value is bool) return value;
    if (value is KprpcJsonObject) return value.toJson();
    if (value is List) return value.map(_encodeResult).toList();
    if (value is Map) {
      return {for (final entry in value.entries) entry.key.toString(): _encodeResult(entry.value)};
    }
    throw ArgumentError('A result of type ${value.runtimeType} cannot be encoded');
  }

  static Map<String, Object?> _envelope(KprpcSessionKind kind, Map<String, Object?> body) {
    // Kee Vault 1's jrpc writes "jsonrpc":"2.0" first on the event session. The extension ignores it.
    return kind == KprpcSessionKind.event ? {'jsonrpc': '2.0', ...body} : body;
  }

  static String _errorReply(Object? id, String typeName, String message, KprpcSessionKind kind) {
    return jsonEncode(
      _envelope(kind, {
        'id': id,
        'error': {
          'name': 'JSONRPCError',
          'message': message,
          'errors': [
            {'name': typeName, 'message': message},
          ],
        },
      }),
    );
  }
}
