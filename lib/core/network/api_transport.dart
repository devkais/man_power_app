import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Petición HTTP ya resuelta (ruta relativa a la URL base + cabeceras).
@immutable
class ApiRequest {
  const ApiRequest({
    required this.method,
    required this.path,
    this.query = const {},
    this.body,
    this.headers = const {},
  });

  final String method;

  /// Ruta relativa a la URL base, p. ej. `/auth/login`.
  final String path;
  final Map<String, String> query;

  /// Cuerpo serializable a JSON, o `null` si no lleva body.
  final Object? body;
  final Map<String, String> headers;

  /// Sin cuerpo ni cabeceras: pueden contener contraseñas, firmas o tokens.
  @override
  String toString() => 'ApiRequest($method $path)';
}

/// Respuesta cruda: código, cuerpo (texto JSON o vacío) y cabeceras (en
/// minúsculas; p. ej. `retry-after`).
@immutable
class ApiResponse {
  const ApiResponse(this.statusCode, [this.body = '', this.headers = const {}]);

  final int statusCode;
  final String body;
  final Map<String, String> headers;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

/// Referencia temporal del servidor tomada de la cabecera HTTP `Date` de una
/// respuesta. Quien calcule el reloj sincronizado recibe además cuándo se envió
/// y recibió la petición en el teléfono (hora local, solo para medir).
@immutable
class ServerDateSample {
  const ServerDateSample({
    required this.serverUtc,
    required this.sentAt,
    required this.receivedAt,
    required this.latency,
  });

  /// Instante del servidor (UTC, precisión de segundos).
  final DateTime serverUtc;

  /// Momentos locales (UTC) de envío y de recepción.
  final DateTime sentAt;
  final DateTime receivedAt;

  /// Duración medida con reloj monotónico: no cambia si el usuario ajusta la
  /// hora del teléfono durante la petición.
  final Duration latency;
}

/// Envía peticiones. La app usa [HttpApiTransport]; las pruebas lo
/// sustituyen por un backend falso en memoria.
abstract interface class ApiTransport {
  Future<ApiResponse> send(ApiRequest request);
}

/// Transporte real sobre `package:http`.
class HttpApiTransport implements ApiTransport {
  HttpApiTransport({
    required this.baseUrl,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  // [timeout] es el plazo TOTAL de la petición (conexión, cabeceras y
  // cuerpo). Al vencer se aborta para liberar la conexión.

  /// URL base con el prefijo `/api`, sin barra final.
  final String baseUrl;
  final Duration timeout;
  final http.Client _client;

  Uri _uri(ApiRequest r) {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final uri = Uri.parse('$base${r.path}');
    return r.query.isEmpty ? uri : uri.replace(queryParameters: r.query);
  }

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    final abortar = Completer<void>();
    final req = http.AbortableRequest(
      request.method,
      _uri(request),
      abortTrigger: abortar.future,
    )..headers.addAll(request.headers);
    if (request.body != null) req.body = jsonEncode(request.body);

    Future<ApiResponse> enviar() async {
      final streamed = await _client.send(req);
      final res = await http.Response.fromStream(streamed);
      return ApiResponse(
        res.statusCode,
        utf8.decode(res.bodyBytes),
        res.headers,
      );
    }

    try {
      return await enviar().timeout(timeout);
    } on TimeoutException {
      abortar.complete();
      rethrow;
    }
  }

  void close() => _client.close();
}
