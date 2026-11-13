import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/remote_service.dart';
import 'package:keevault/vault_backend/subscription_service.dart' show TokenRefreshFunctionForUser;
import 'package:keevault/vault_backend/user.dart';

/// Support profile of a person who has messaged Kee Vault support.
class SupportUser {
  const SupportUser({required this.firstname, required this.lastname, required this.useEmail});

  final String firstname;
  final String lastname;
  final bool useEmail;

  factory SupportUser.fromJson(Map<String, dynamic> json) => SupportUser(
    firstname: _stringOf(json['firstname']),
    lastname: _stringOf(json['lastname']),
    useEmail: json['useEmail'] == true,
  );

  Map<String, dynamic> toJson() => {'firstname': firstname, 'lastname': lastname, 'useEmail': useEmail};
}

/// A single message in a support conversation. [from] is `me` for messages the user sent.
class SupportMessage {
  const SupportMessage({required this.at, required this.from, required this.body});

  final String at;
  final String from;
  final String body;

  bool get isFromMe => from == 'me';

  factory SupportMessage.fromJson(Map<String, dynamic> json) =>
      SupportMessage(at: _stringOf(json['at']), from: _stringOf(json['from']), body: _stringOf(json['body']));
}

class SupportConversation {
  const SupportConversation({required this.user, required this.messages});

  /// Null when the person has never messaged support, so there is no support account yet.
  final SupportUser? user;
  final List<SupportMessage> messages;

  bool get hasSupportAccount => user != null;
}

/// Client for the Kee Vault customer support messages backend (ported from the Kee Vault 1 JS client).
///
/// Privacy: message bodies, names and response payloads are never logged.
class MessagesService {
  MessagesService(this._stage, this._userRefresh, {RemoteService? service}) {
    _service = service ?? RemoteService(_stage, 'messages');
  }

  static const maxMessageLength = 102400;

  // Path of the messages endpoint (all requests use the same path, the method selects the operation).
  static const _path = 'v1/';

  late final RemoteService _service;
  final Stage? _stage;
  final TokenRefreshFunctionForUser _userRefresh;

  Future<SupportConversation> list(User user) async {
    final token = _identityToken(user);
    final response = await _send(() => _service.getRequest<String>(_path, token, () => _userRefresh(user, false)));
    if (response.statusCode != 200) {
      throw KeeUnexpectedException('Listing support messages failed with status ${response.statusCode}');
    }
    final root = _decodeMap(response.data);

    final userJson = root['user'];
    final SupportUser? supportUser = userJson is Map && userJson.isNotEmpty
        ? SupportUser.fromJson(Map<String, dynamic>.from(userJson))
        : null;

    final messagesJson = root['messages'];
    final messages = <SupportMessage>[];
    if (messagesJson != null) {
      if (messagesJson is! List) {
        throw KeeUnexpectedException('Support messages response had an unexpected format');
      }
      for (final item in messagesJson) {
        if (item is! Map) {
          throw KeeUnexpectedException('Support message entry had an unexpected format');
        }
        messages.add(SupportMessage.fromJson(Map<String, dynamic>.from(item)));
      }
    }

    return SupportConversation(user: supportUser, messages: messages);
  }

  /// Creates the support account together with the first message.
  Future<bool> create(User user, SupportUser supportUser, String body) async {
    final token = _identityToken(user);
    final response = await _send(
      () => _service.postRequest<String>(
        _path,
        {
          'user': supportUser.toJson(),
          'message': {'body': _truncate(body)},
        },
        token,
        () => _userRefresh(user, false),
      ),
    );
    return response.statusCode == 200;
  }

  /// Adds a message and/or updates the profile. [changes] holds only the changed user fields (or null),
  /// [body] is null when only the details are being updated.
  Future<bool> add(User user, {Map<String, dynamic>? changes, String? body}) async {
    final token = _identityToken(user);
    final response = await _send(
      () => _service.putRequest<String>(
        _path,
        {
          'user': changes,
          'message': body == null ? null : {'body': _truncate(body)},
        },
        token,
        () => _userRefresh(user, false),
      ),
    );
    return response.statusCode == 200;
  }

  static String _identityToken(User user) {
    final identity = user.tokens?.identity;
    if (identity == null || identity.isEmpty) {
      throw KeeLoginRequiredException();
    }
    return identity;
  }

  static Future<Response<String>> _send(Future<Response<String>> Function() request) async {
    try {
      return await request();
    } on KeeExceededQuotaException {
      throw KeeSubscriptionExpiredException();
    }
  }

  static String _truncate(String body) {
    if (body.length <= maxMessageLength) return body;
    // The limit counts UTF-16 code units (as Kee Vault 1's substring did); step back one if the cut would split a
    // surrogate pair.
    var end = maxMessageLength;
    final last = body.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--;
    return body.substring(0, end);
  }

  static Map<String, dynamic> _decodeMap(Object? data) {
    Object? decoded = data;
    if (data is String) {
      try {
        decoded = json.decode(data);
      } on FormatException catch (e, s) {
        throw KeeUnexpectedException('Support messages response was not valid JSON', e, s);
      }
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    throw KeeUnexpectedException('Support messages response had an unexpected format');
  }
}

String _stringOf(Object? value) => value == null ? '' : value.toString();
