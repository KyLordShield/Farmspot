import 'dart:async';
import 'dart:convert';

import 'package:cross_file/cross_file.dart';
import 'package:http/http.dart' as http;

import 'api_config.dart';
import 'auth_service.dart';

class FarmerPhotoAiService {
  static Future<Map<String, dynamic>> estimateHarvest(
    XFile photo,
    String crop,
  ) async {
    final token = await AuthService.getToken();
    if (token == null || token.isEmpty) {
      throw const FormatException('Sign in to estimate a harvest date.');
    }
    final length = await photo.length();
    if (length == 0 || length > 5 * 1024 * 1024) {
      throw const FormatException('Choose a readable photo up to 5 MB.');
    }
    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('${ApiConfig.apiBaseUrl}/ai/estimate-harvest'),
          )
          ..headers.addAll({
            'Accept': 'application/json',
            'Authorization': 'Bearer $token',
          })
          ..fields['crop_name'] = crop
          ..files.add(
            http.MultipartFile(
              'image',
              photo.openRead(),
              length,
              filename: photo.name,
            ),
          );

    final client = http.Client();
    final http.Response response;
    try {
      response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 50));
    } on TimeoutException {
      throw const FormatException('Analysis timed out. Please try again.');
    } on http.ClientException {
      throw const FormatException(
        'Could not reach FarmSpot. Check your connection and try again.',
      );
    } finally {
      client.close();
    }

    Object? payload;
    try {
      payload = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // A gateway or proxy can answer without JSON.
    }
    if (response.statusCode == 200 &&
        payload is Map<String, dynamic> &&
        payload['success'] == true &&
        payload['data'] is Map<String, dynamic>) {
      return payload['data'] as Map<String, dynamic>;
    }
    final error = switch (response.statusCode) {
      401 => 'Sign in to estimate a harvest date.',
      403 => 'Activate seller mode to estimate a harvest date.',
      413 => 'Choose a photo up to 5 MB.',
      429 => 'Too many requests. Please try again later.',
      422
          when payload is Map<String, dynamic> &&
              payload['success'] == false &&
              payload['message'] is String =>
        payload['message'] as String,
      _ => 'Photo-based harvest estimates are unavailable right now.',
    };
    throw FormatException(error);
  }
}
