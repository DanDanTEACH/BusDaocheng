import 'dart:convert';

import 'package:http/http.dart' as http;

class BusArrivalInfo {
  final String plateNumber;
  final Set<String> stopIds;
  final String stopName;
  final int? estimateSeconds;
  final DateTime? nextBusTime;
  final int? stopStatus;

  const BusArrivalInfo({
    required this.plateNumber,
    this.stopIds = const {},
    this.stopName = '',
    required this.estimateSeconds,
    required this.nextBusTime,
    required this.stopStatus,
  });

  String get arrivalText {
    switch (stopStatus) {
      case 1:
        return '尚未發車';
      case 2:
        return '交通管制不停靠';
      case 3:
        return '末班車已過';
      case 4:
        return '今日未營運';
    }
    final seconds = estimateSeconds;
    if (seconds != null) {
      if (seconds <= 30) return '即將進站';
      return '${(seconds / 60).ceil()} 分鐘後';
    }
    final next = nextBusTime;
    if (next != null) {
      final local = next.toLocal();
      final hour = local.hour.toString().padLeft(2, '0');
      final minute = local.minute.toString().padLeft(2, '0');
      return '預計 $hour:$minute';
    }
    return '到站時間未提供';
  }

  String get displayText =>
      '${plateNumber.isEmpty ? '車牌未提供' : plateNumber}  ·  $arrivalText';
}

class TdxBusVehicle {
  final String plateNumber;
  final double latitude;
  final double longitude;

  const TdxBusVehicle({
    required this.plateNumber,
    required this.latitude,
    required this.longitude,
  });
}

class TdxBusService {
  TdxBusService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  String? _accessToken;
  DateTime? _tokenExpiresAt;
  String? _tokenClientId;

  void close() => _client.close();

  Future<void> validateCredentials(String clientId, String clientSecret) async {
    await _token(clientId, clientSecret, forceRefresh: true);
  }

  Future<String> _token(
    String clientId,
    String clientSecret, {
    bool forceRefresh = false,
  }) async {
    final cached = _accessToken;
    final expiry = _tokenExpiresAt;
    if (!forceRefresh &&
        _tokenClientId == clientId &&
        cached != null &&
        expiry != null &&
        DateTime.now().isBefore(expiry)) {
      return cached;
    }
    final response = await _client
        .post(
          Uri.https(
            'tdx.transportdata.tw',
            '/auth/realms/TDXConnect/protocol/openid-connect/token',
          ),
          headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'grant_type': 'client_credentials',
            'client_id': clientId,
            'client_secret': clientSecret,
          },
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('TDX API 金鑰驗證失敗（${response.statusCode}）');
    }
    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final token = body['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw Exception('TDX 未回傳存取權杖');
    }
    final lifetime = (body['expires_in'] as num?)?.toInt() ?? 3600;
    _accessToken = token;
    _tokenClientId = clientId;
    _tokenExpiresAt = DateTime.now().add(
      Duration(seconds: (lifetime - 90).clamp(60, lifetime).toInt()),
    );
    return token;
  }

  Future<List<BusArrivalInfo>> arrivalsForStop({
    required String clientId,
    required String clientSecret,
    required String routeId,
    required String routeName,
    required String city,
    required bool intercity,
    required int direction,
    required String stopId,
    required String stopName,
    bool retryAuth = true,
  }) async {
    final token = await _token(clientId, clientSecret);
    final path = intercity
        ? '/api/basic/v2/Bus/EstimatedTimeOfArrival/InterCity/$routeName'
        : '/api/basic/v2/Bus/EstimatedTimeOfArrival/City/$city/$routeName';
    final response = await _client
        .get(
          Uri.https('tdx.transportdata.tw', path, {r'$format': 'JSON'}),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 401 && retryAuth) {
      _accessToken = null;
      _tokenExpiresAt = null;
      await _token(clientId, clientSecret, forceRefresh: true);
      return arrivalsForStop(
        clientId: clientId,
        clientSecret: clientSecret,
        routeId: routeId,
        routeName: routeName,
        city: city,
        intercity: intercity,
        direction: direction,
        stopId: stopId,
        stopName: stopName,
        retryAuth: false,
      );
    }
    if (response.statusCode != 200) {
      throw Exception('TDX 即時資料讀取失敗（${response.statusCode}）');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const [];
    final normalizedStop = _normalize(stopName);
    final entries = <BusArrivalInfo>[];
    for (final value in decoded) {
      if (value is! Map) continue;
      final item = Map<String, dynamic>.from(value);
      final itemDirection = (item['Direction'] as num?)?.toInt();
      if (itemDirection != null && itemDirection != direction) continue;
      final itemStopIds = {
        (item['StopUID'] ?? '').toString(),
        (item['StopID'] ?? '').toString(),
      }..remove('');
      final itemStopName = _localizedName(item['StopName']);
      final matchesStop = stopId.isNotEmpty && itemStopIds.isNotEmpty
          ? itemStopIds.contains(stopId)
          : _normalize(itemStopName) == normalizedStop;
      if ((stopId.isNotEmpty || stopName.isNotEmpty) && !matchesStop) continue;
      final plate = (item['PlateNumb'] ?? '').toString().trim();
      final estimate = (item['EstimateTime'] as num?)?.toInt();
      final nextBus = DateTime.tryParse((item['NextBusTime'] ?? '').toString());
      entries.add(
        BusArrivalInfo(
          stopIds: itemStopIds,
          stopName: itemStopName,
          plateNumber: plate == '－' || plate == '-' ? '' : plate,
          estimateSeconds: estimate,
          nextBusTime: nextBus,
          stopStatus: (item['StopStatus'] as num?)?.toInt(),
        ),
      );
    }
    entries.sort((a, b) {
      final left = a.estimateSeconds ?? 1 << 30;
      final right = b.estimateSeconds ?? 1 << 30;
      return left.compareTo(right);
    });
    return entries;
  }

  /// Returns live vehicle positions (A1) for the selected route and direction.
  /// TDX publishes these points about once per minute.
  Future<List<TdxBusVehicle>> vehiclesForRoute({
    required String clientId,
    required String clientSecret,
    required String routeName,
    required String city,
    required bool intercity,
    required int direction,
  }) async {
    final token = await _token(clientId, clientSecret);
    final path = intercity
        ? '/api/basic/v2/Bus/RealTimeByFrequency/InterCity/$routeName'
        : '/api/basic/v2/Bus/RealTimeByFrequency/City/$city/$routeName';
    final response = await _client
        .get(
          Uri.https('tdx.transportdata.tw', path, {r'$format': 'JSON'}),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 401) {
      _accessToken = null;
      _tokenExpiresAt = null;
      final refreshed = await _token(
        clientId,
        clientSecret,
        forceRefresh: true,
      );
      final retry = await _client
          .get(
            Uri.https('tdx.transportdata.tw', path, {r'$format': 'JSON'}),
            headers: {'Authorization': 'Bearer $refreshed'},
          )
          .timeout(const Duration(seconds: 20));
      if (retry.statusCode != 200) {
        throw Exception('TDX 車輛位置讀取失敗（${retry.statusCode}）');
      }
      return _vehiclesFromJson(retry.body, direction);
    }
    if (response.statusCode != 200) {
      throw Exception('TDX 車輛位置讀取失敗（${response.statusCode}）');
    }
    return _vehiclesFromJson(response.body, direction);
  }

  List<TdxBusVehicle> _vehiclesFromJson(String body, int direction) {
    final decoded = jsonDecode(body);
    if (decoded is! List) return const [];
    final vehicles = <TdxBusVehicle>[];
    for (final value in decoded) {
      if (value is! Map) continue;
      final item = Map<String, dynamic>.from(value);
      final itemDirection = (item['Direction'] as num?)?.toInt();
      if (itemDirection != null && itemDirection != direction) continue;
      final position = item['BusPosition'];
      if (position is! Map) continue;
      final latitude = (position['PositionLat'] as num?)?.toDouble();
      final longitude = (position['PositionLon'] as num?)?.toDouble();
      if (latitude == null ||
          longitude == null ||
          !latitude.isFinite ||
          !longitude.isFinite ||
          latitude == 0 ||
          longitude == 0) {
        continue;
      }
      final plate = (item['PlateNumb'] ?? '').toString().trim();
      vehicles.add(
        TdxBusVehicle(
          plateNumber: plate == '－' || plate == '-' ? '' : plate,
          latitude: latitude,
          longitude: longitude,
        ),
      );
    }
    return vehicles;
  }

  static String _localizedName(dynamic value) {
    if (value is String) return value;
    if (value is Map) {
      return (value['Zh_tw'] ?? value['En'] ?? '').toString();
    }
    return '';
  }

  static String _normalize(String value) => value
      .replaceAll('台', '臺')
      .replaceAll(RegExp(r'[\s　（）()\[\]【】\-—–·．。，、,./／]'), '')
      .toLowerCase();
}
