import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/web/connectivity_monitor.dart';

import 'tokens.dart';

// ignore: constant_identifier_names
enum HttpMethod { GET, POST, PUT }

enum Stage { dev, beta, prod }

typedef TokenRefreshFunction = Future<Tokens> Function();

const Map<Stage, Map<String, String>> endpoints = {
  Stage.dev: {
    'storage': 'https://s-dev.kee.pm/',
    'identity': 'https://id-dev.kee.pm/',
    'messages': 'https://msg-dev.kee.pm/',
    'reset': 'https://resetacc-dev.kee.pm/',
    'mailer': 'https://mailerapi-dev.kee.pm/',
    'subscriptions': 'https://subs-dev.kee.pm/',
    // Approve from your phone. The relay is not deployed yet, so these hosts are provisional. When it ships,
    // web_hosting/headers.js connect-src must gain the host for the stage (the web build cannot reach it otherwise).
    'deviceApproval': 'https://approve-dev.kee.pm/',
  },
  Stage.beta: {
    'storage': 'https://s-beta.kee.pm/',
    'identity': 'https://id-beta.kee.pm/',
    'messages': 'https://msg-beta.kee.pm/',
    'reset': 'https://resetacc-beta.kee.pm/',
    'mailer': 'https://mailerapi-beta.kee.pm/',
    'subscriptions': 'https://subs-beta.kee.pm/',
    // Approve from your phone. The relay is not deployed yet, so these hosts are provisional. When it ships,
    // web_hosting/headers.js connect-src must gain the host for the stage (the web build cannot reach it otherwise).
    'deviceApproval': 'https://approve-beta.kee.pm/',
  },
  Stage.prod: {
    'storage': 'https://s.kee.pm/',
    'identity': 'https://id.kee.pm/',
    'messages': 'https://msg.kee.pm/',
    'reset': 'https://resetacc.kee.pm/',
    'mailer': 'https://mailerapi.kee.pm/',
    'subscriptions': 'https://subs.kee.pm/',
    // Approve from your phone. The relay is not deployed yet, so these hosts are provisional. When it ships,
    // web_hosting/headers.js connect-src must gain the host for the stage (the web build cannot reach it otherwise).
    'deviceApproval': 'https://approve.kee.pm/',
  },
};

class RemoteService {
  final Dio _dio;
  final String _name;

  RemoteService._(this._name, this._dio);

  /// For tests: talks through the supplied [Dio] (for example one with a fake adapter) instead of the real endpoint.
  @visibleForTesting
  RemoteService.withDio(String name, Dio dio) : this._(name, dio);

  factory RemoteService(Stage? stage, String name) {
    var endpoint = endpoints[stage]![name]!;
    var options = BaseOptions(
      baseUrl: endpoint,
      // On web, Dio's XHR adapter registers an `xhr.upload` listener for any request with a body when connectTimeout
      // is set. That makes the request non-"simple" so the browser sends a CORS preflight (OPTIONS) first, which Kee
      // Vault 1 deliberately avoided (latency and cost). The XHR-wide timeout (connect + receive) still applies.
      connectTimeout: kIsWeb ? null : Duration(milliseconds: 20000),
      receiveTimeout: Duration(milliseconds: 30000),
      contentType: 'text/plain',
    );
    return RemoteService._(name, Dio(options));
  }

  Future<Response<T>> getRequest<T>(String path, [String? token, TokenRefreshFunction? tokenRefresh]) async {
    var config = Options(method: 'GET');
    return _doRequest<T>(config, path, token: token, tokenRefresh: tokenRefresh);
  }

  Future<Response<T>> postRequest<T>(String path, Object obj, [String? token, TokenRefreshFunction? tokenRefresh]) {
    var config = Options(method: 'POST');
    obj = json.encode(obj);
    return _doRequest<T>(config, path, token: token, tokenRefresh: tokenRefresh, obj: obj);
  }

  Future<Response<T>> putRequest<T>(String path, Object obj, [String? token, TokenRefreshFunction? tokenRefresh]) {
    var config = Options(method: 'PUT');
    obj = json.encode(obj);
    return _doRequest<T>(config, path, token: token, tokenRefresh: tokenRefresh, obj: obj);
  }

  /// Sends one request with [bearerToken] in the Authorization header, without retries, and returns the response
  /// whatever its status, so the caller can map each status itself. Throws [DioException] only when no response
  /// arrived (connection failure or timeout). For services whose protocol is not the one above (see
  /// lib/device_approval/http_device_approval_relay.dart).
  Future<Response<T>> sendSingleAttempt<T>(String method, String path, {Object? body, String? bearerToken}) {
    return _dio.request<T>(
      path,
      data: body == null ? null : json.encode(body),
      options: Options(
        method: method,
        contentType: 'text/plain',
        validateStatus: (_) => true,
        headers: {if (bearerToken != null && bearerToken.isNotEmpty) 'Authorization': 'Bearer $bearerToken'},
      ),
    );
  }

  String? _findRequestToken(Tokens tokens) {
    switch (_name) {
      case 'identity':
        return tokens.identity;
      case 'forms':
        return tokens.forms;
      case 'client':
        return tokens.client;
      case 'storage':
        return tokens.storage;
      case 'messages':
        return tokens.identity;
      case 'mailer':
        return null;
      case 'subscriptions':
        return tokens.identity;
      default:
        throw Exception('Invalid RemoteService configuration. $_name token not known.');
    }
  }

  Future<Response<T>> _doRequest<T>(
    Options config,
    String path, {
    String? token,
    TokenRefreshFunction? tokenRefresh,
    Object? obj,
  }) async {
    var shouldGetNewTokenIfRequired = tokenRefresh != null;
    var haveAToken = token?.isNotEmpty ?? false;
    if (shouldGetNewTokenIfRequired && !haveAToken) {
      // If this fails, the exception will flow up to whatever made the original request
      // Retries are handled within the refresh function
      var tokens = await tokenRefresh();
      token = _findRequestToken(tokens);
      haveAToken = token?.isNotEmpty ?? false;
      if (!haveAToken) {
        // Can happen if user's subscription has expired while signed-in to the app
        throw KeeSubscriptionExpiredException();
      }
    }
    var retriesRemaining = 3;
    do {
      retriesRemaining--;
      try {
        var response = await _dio.request<T>(
          path,
          queryParameters: {if (haveAToken) 't': token},
          options: config,
          data: obj,
        );
        ConnectivityMonitor.instance.noteSuccess();
        return response;
      } on DioException catch (e, s) {
        await e.handle(_name, s, retriesRemaining, () async {
          if (shouldGetNewTokenIfRequired && retriesRemaining == 2) {
            // We make one attempt to reauthenticate in case the token has
            // just expired since last used
            // Any exceptions thrown here won't be caught by the general
            // catch below so will be raised to the service caller
            var tokens = await tokenRefresh();
            token = _findRequestToken(tokens);
            haveAToken = token?.isNotEmpty ?? false;
            return;
          }
          throw KeeLoginRequiredException();
        });
      } on Exception {
        continue;
      }
    } while (retriesRemaining > 0);
    throw KeeUnexpectedException('Failed to send message for unknown reason');
  }
}
