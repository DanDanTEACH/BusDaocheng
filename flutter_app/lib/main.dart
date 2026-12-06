import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'platform_bridge.dart';
import 'tdx_bus_service.dart';
import 'version.dart';
export 'platform_bridge.dart' show nativeBridge;

const appName = '公車報站&導乘';
const categories = ['一般數字路線', '小型路線', '捷運接駁路線', '其他'];
int categoryOf(String label) {
  if (label.startsWith('小') || label.startsWith('市民小巴')) return 1;
  if (const [
    '紅',
    '藍',
    '棕',
    '綠',
    '橘',
    '黃',
  ].any((prefix) => label.startsWith(prefix))) {
    return 2;
  }
  if (label.contains('幹線') || label.contains('通勤') || label.contains('快線')) {
    return 3;
  }
  return 0;
}

int? lihaoVoiceForRoute(String id) => const {
  '3020A': 11,
  '2230A': 15,
  '3022': 71,
  'EB0111003500': 9,
  'EB0111005500': 75,
  'EB0111005520': 76,
  'EB0112002700': 1,
  'EB0114002000': 37,
  'EB0100012900': 53,
  'EB0151000600': 13,
  'EB0151000700': 40,
  'EB0151000800': 35,
  'EB0151000900': 22,
  'EB0151001400': 50,
  'EB0151002100': 30,
  'EB0151002200': 26,
  'EB0151002300': 10,
  'EB0151002500': 25,
  'EB0151002600': 39,
  'EB0151002800': 61,
  'EB0151003600': 28,
  'EB0100021600': 16,
  'EB0100021800': 23,
  'EB0100021820': 24,
  'EB0100021830': 29,
  'EB0152001600': 33,
  'EB0152002000': 63,
  'EB0152003200': 67,
  'EB0152000B00': 32,
  'EB0100023000': 10,
  'EB0153000600': 19,
  'EB0153001500': 62,
  'EB0100026590': 3,
  'EB0100026520': 4,
  'EB0161000900': 5,
  'EB0100028800': 14,
  'EB0100052900': 44,
  'EB0100055000': 51,
  'EB0100055100': 6,
  'EB0100060200': 18,
  'EB0400083900': 45,
}[id];

class BusRoute {
  final Map<String, dynamic> json;
  BusRoute(this.json);
  String get id => json['id'];
  String get label => json['label'];
  String get mapId => json['mapId'];
  String get officialId => (json['officialId'] ?? '').toString();
  Map<String, dynamic> direction(int way) =>
      Map<String, dynamic>.from(json['directions']['$way']);
  List<String> stations(int way) =>
      List<String>.from(direction(way)['stations']);
}

/// Keeps the route's identifying number and service type while hiding long
/// itinerary/dispatch notes from the passenger-facing route badge.
String playbackRouteLabel(String label) {
  const keepFullNames = <String>{
    '223繞駛青年社宅',
    '302狗狗公車',
    '302區狗狗公車',
    '265經明德路',
    '257狗狗公車',
    '685不經吉林',
    '685經吉林',
    '260區經花鐘',
    '260區經花鐘預約公車',
    '260區預',
    '0東狗狗公車',
    '12狗狗公車',
    '262區狗狗公車',
    '297預約公車',
    '297預',
    '207狗狗公車',
  };
  if (keepFullNames.contains(label)) return label;
  var result = label;
  final suffixes = <RegExp>[
    RegExp(r'(?:往程|返程)?改道.*$'),
    RegExp(r'(?:去程|返程)經.*$'),
    RegExp(r'(?:不繞駛|繞駛|不經|經).*$'),
    RegExp(r'狗狗公車$'),
    RegExp(r'預約公車$'),
    RegExp(r'預$'),
    RegExp(r'\(山豬\)(?:大南|大都會)?$'),
    RegExp(r'(?:大南|大都會)$'),
    RegExp(r'\(台灣好行[^)]*\)$'),
  ];
  var changed = true;
  while (changed) {
    changed = false;
    for (final suffix in suffixes) {
      final shortened = result.replaceFirst(suffix, '');
      if (shortened != result) {
        result = shortened;
        changed = true;
      }
    }
  }
  return result;
}

final assetCache = <String, Future<Uint8List?>>{};
final routeBadgeCache = <String, Future<Uint8List?>>{};
Future<Map<String, dynamic>>? _audioAliases;
Future<String> _bundledAssetPath(String name) async {
  if (!RegExp(
    r'\.(mp3|wav|m4a|ogg|aac|flac)$',
    caseSensitive: false,
  ).hasMatch(name)) {
    return name;
  }
  final aliases = await (_audioAliases ??= rootBundle
      .loadString('assets/phone/audio_aliases.json')
      .then((value) => jsonDecode(value) as Map<String, dynamic>));
  return aliases[name] as String? ?? name;
}

Future<Uint8List?> asset(String name) => assetCache.putIfAbsent(
  name,
  () async =>
      bridge.invokeMethod<Uint8List>('asset', await _bundledAssetPath(name)),
);

List<String> routeBadgeAssetCandidates({
  required String routeLabel,
  required String mapId,
  required String routeId,
}) {
  final ids = <String>{};
  if (mapId.isNotEmpty) ids.add(mapId);
  if (routeId.isNotEmpty) ids.add(routeId);
  if (routeLabel.isNotEmpty) ids.add(routeLabel);
  return ids.map((id) => 'phone/maps/${id}_1.png').toList();
}

Future<Uint8List?> firstAvailableAsset(Iterable<String> paths) async {
  for (final path in paths) {
    final bytes = await asset(path);
    if (bytes != null) return bytes;
  }
  return null;
}

Color routeNumberColor(String label) {
  if (label.contains('區間')) return const Color(0xff00a651);
  if (label.contains('副')) return const Color(0xff1688e8);
  if (label.contains('紅')) return const Color(0xffe3002c);
  if (label.contains('藍')) return const Color(0xff0070bd);
  if (label.contains('棕')) return const Color(0xffa56b38);
  if (label.contains('綠')) return const Color(0xff008659);
  if (label.contains('橘')) return const Color(0xffff7f00);
  if (label.contains('黃')) return const Color(0xffffd400);
  return const Color(0xffff3030);
}

bool needsGeneratedRouteBadge(String label) =>
    label.contains('區間') || label.contains('副');

Widget routeNumberBadge({
  required String routeLabel,
  required String mapId,
  required String routeId,
  BoxFit fit = BoxFit.contain,
  double fallbackFontSize = 150,
}) {
  final candidates = routeBadgeAssetCandidates(
    routeLabel: routeLabel,
    mapId: mapId,
    routeId: routeId,
  );
  final cacheKey = candidates.join('\u0000');
  final badgeFuture = routeBadgeCache.putIfAbsent(
    cacheKey,
    () => firstAvailableAsset(candidates),
  );
  return FutureBuilder<Uint8List?>(
    future: badgeFuture,
    builder: (context, snapshot) {
      final image = snapshot.data;
      if (image != null && !needsGeneratedRouteBadge(routeLabel)) {
        return Image.memory(image, fit: fit, gaplessPlayback: true);
      }
      return ColoredBox(
        color: Colors.black,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                routeLabel,
                maxLines: 1,
                style: TextStyle(
                  color: routeNumberColor(routeLabel),
                  fontSize: fallbackFontSize,
                  fontWeight: FontWeight.w900,
                  height: 1,
                  letterSpacing: -3,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BusApp());
}

class BusApp extends StatefulWidget {
  const BusApp({super.key});
  @override
  State<BusApp> createState() => BusAppState();
}

class BusAppState extends State<BusApp> with WidgetsBindingObserver {
  List<BusRoute> routes = [];
  List<Map<String, dynamic>> gpsRoutes = [];
  Map<String, dynamic> gpsAudioIndex = {};
  Map<String, Map<String, dynamic>> gpsRouteAudio = {};
  Map<String, dynamic> recordings = {},
      lihaoRecordings = {},
      external = {},
      prefs = {};
  String normalizeStationName(String value) => value
      .replaceAll('台', '臺')
      .replaceAll(RegExp(r'[\s　（）()\[\]【】\-—–·．。，、,./／]'), '')
      .toLowerCase();

  dynamic stationAudioEntry(Map<String, dynamic> source, String station) {
    if (source.containsKey(station)) return source[station];
    final target = normalizeStationName(station);
    if (target.isEmpty) return null;
    final matches = source.entries
        .where((entry) => normalizeStationName(entry.key) == target)
        .toList();
    return matches.length == 1 ? matches.single.value : null;
  }

  int tab = 0,
      section = -1,
      category = 0,
      choice = 0,
      way = 0,
      index = 0,
      extChoice = 0,
      extWay = 0,
      bellState = 0;
  int dynamicAccent = 0xffd0bcff;
  final gpsRouteController = TextEditingController(text: '999');
  BusRoute? gpsDisplayRoute;
  String? gpsFirstPassedStop;
  List<String> gpsDisplayStops = [];
  int gpsDisplayWay = 0, gpsDisplayIndex = 0, gpsOutsideCount = 0;
  bool loading = true,
      active = false,
      playing = false,
      speaking = false,
      announcementInProgress = false,
      automatic = false;
  int announcementGeneration = 0;
  int? approachingStationIndex;
  bool gpsMode = false;
  bool gpsAnnouncementInProgress = false;
  bool gpsDetectMode = false;
  StreamSubscription<Position>? gpsPositionSubscription;
  Timer? gpsDepartureTimer;
  int gpsLegGeneration = 0;
  int? gpsPreviousStop;
  bool gpsObservedPreviousStop = false;
  bool gpsNextAnnounced = false;
  bool gpsApproachPending = false;

  void resetPlaybackGpsLeg([int? station]) {
    gpsDepartureTimer?.cancel();
    gpsDepartureTimer = null;
    gpsLegGeneration++;
    gpsPreviousStop = station;
    gpsObservedPreviousStop = false;
    gpsNextAnnounced = false;
    gpsApproachPending = false;
  }

  String gpsDetectStatus = '';
  double? gpsSpeedKmh;
  String gpsStatus = '尚未開始定位';
  String? gpsLastAnnouncedKey;
  String status = '', error = '';
  Timer? advance;
  Timer? busRealtimeTimer;
  Timer? busRealtimeRetryTimer;
  bool busRealtimeRequestInFlight = false;
  final tdxBusService = TdxBusService();
  List<double> busVehiclePositions = [];
  List<String> busVehiclePlates = [];
  Map<int, String> busStopEtas = {};
  int audioGeneration = 0;
  Uint8List? background;
  String companyPackageStatus = '尚未匯入資源包';
  BusRoute get route => routes[choice];
  List<String> get stops => route.stations(way);
  int integer(String key, int fallback) =>
      (prefs[key] as num?)?.toInt() ?? fallback;
  bool boolean(String key, bool fallback) => prefs[key] as bool? ?? fallback;
  bool get isEnglish => integer('appLanguage', 0) == 1;
  String ui(String chinese, String english) => isEnglish ? english : chinese;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bridge.setMethodCallHandler((call) async {
      if (call.method == 'hardwareTap' && !speaking) {
        final kind = call.arguments as int;
        setState(() => bellState = kind);
        await bridge.invokeMethod('bellState', kind);
        await playFile('phone/bells/${kind == 1 ? 'normal' : 'canon'}.m4a');
      } else if (call.method == 'gpsLocation') {
        final point = Map<String, dynamic>.from(call.arguments as Map);
        onGpsLocation(point);
      }
    });
    load();
  }

  Future<void> load() async {
    try {
      final data = await bridge.invokeMapMethod<String, dynamic>('init') ?? {};
      routes = (jsonDecode(data['routes']) as List)
          .map((r) => BusRoute(Map<String, dynamic>.from(r)))
          .toList();
      recordings = jsonDecode(data['audio']);
      lihaoRecordings = jsonDecode(
        await rootBundle.loadString('assets/phone/audio.json'),
      );
      final gpsData = jsonDecode(
        await rootBundle.loadString('assets/phone/gps_stops.json'),
      ) as Map<String, dynamic>;
      gpsRoutes = List<Map<String, dynamic>>.from(gpsData['routes']);
      gpsAudioIndex = Map<String, dynamic>.from(gpsData['audio']);
      gpsRouteAudio = {};
      for (final company in gpsAudioIndex.keys) {
        final bundledRoutes = jsonDecode(
          await rootBundle.loadString(
            'assets/phone/company_resources/$company/routes.json',
          ),
        ) as List;
        for (final bundledRoute in bundledRoutes) {
          final entry = Map<String, dynamic>.from(bundledRoute as Map);
          gpsRouteAudio['$company/${entry['id']}'] = entry;
        }
      }
      external = jsonDecode(data['external']);
      prefs = Map<String, dynamic>.from(data['preferences']);
      companyPackageStatus = '已內建大南、大有、大都會、東南路線與音檔';
      dynamicAccent = data['accent'];
      choice = math.max(
        0,
        routes.indexWhere((r) => r.id == prefs['lastRoute']),
      );
      way = integer('lastDirection', 0).clamp(0, 1);
      category = categoryOf(route.label);
      extChoice = math.max(
        0,
        routes.indexWhere((r) => r.id == prefs['externalRoute']),
      );
      extWay = integer('externalDirection', 0).clamp(0, 1);
      index = (data['index'] as int? ?? 0).clamp(0, stops.length - 1);
      if (boolean('customBackground', false)) {
        background = await bridge.invokeMethod<Uint8List>('background');
      }
      setState(() => loading = false);
    } catch (e) {
      setState(() => error = '無法讀取資料：$e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      stop();
      if (gpsDetectMode) unawaited(stopPlaybackGpsDetection());
    } else {
      refreshNative();
    }
  }

  Future<void> refreshNative() async {
    if (loading) return;
    final snapshot = await bridge.invokeMapMethod<String, dynamic>('snapshot');
    if (!mounted || snapshot == null) return;
    setState(() {
      dynamicAccent = snapshot['accent'];
      if (active) {
        index = (snapshot['index'] as int? ?? index).clamp(0, stops.length - 1);
      }
    });
  }

  void onGpsLocation(Map<String, dynamic> point) {
    final speed = (point['speed'] as num?)?.toDouble();
    if (speed != null && speed.isFinite && speed >= 0) {
      final speedKmh = speed * 3.6;
      if (gpsSpeedKmh == null || (gpsSpeedKmh! - speedKmh).abs() >= .1) {
        gpsSpeedKmh = speedKmh;
        if (mounted) setState(() {});
      }
    }
    if (gpsDetectMode && !gpsMode) {
      onPlaybackGpsLocation(point);
      return;
    }
    if (!gpsMode) return;
    final latitude = (point['latitude'] as num?)?.toDouble();
    final longitude = (point['longitude'] as num?)?.toDouble();
    if (latitude == null || longitude == null) return;
    final cosLatitude = math.cos(latitude * math.pi / 180);
    Map<String, dynamic>? bestRoute;
    Map<String, dynamic>? bestStop;
    var bestWay = 0;
    var bestIndex = 0;
    var bestDistance = double.infinity;
    for (final candidateRoute in gpsRoutes) {
      final directions = Map<String, dynamic>.from(
        candidateRoute['directions'] as Map,
      );
      for (final entry in directions.entries) {
        final candidateStops = List<Map<String, dynamic>>.from(
          (entry.value as Map)['stations'] as List,
        );
        for (var i = 0; i < candidateStops.length; i++) {
          final stop = candidateStops[i];
          final lat = (stop['lat'] as num).toDouble();
          final lon = (stop['lon'] as num).toDouble();
          final north = (lat - latitude) * 111320;
          final east = (lon - longitude) * 111320 * cosLatitude;
          final distance = north * north + east * east;
          if (distance < bestDistance) {
            bestDistance = distance;
            bestRoute = candidateRoute;
            bestStop = stop;
            bestWay = int.tryParse(entry.key) ?? 0;
            bestIndex = i;
          }
        }
      }
    }
    if (bestRoute == null || bestStop == null) {
      gpsOutsideCount++;
      if (gpsOutsideCount >= 3) gpsLastAnnouncedKey = null;
      if (mounted) setState(() => gpsStatus = '目前選擇的路線沒有可定位的站牌');
      return;
    }
    gpsOutsideCount = 0;
    final direction = Map<String, dynamic>.from(
      (bestRoute['directions'] as Map)['$bestWay'] as Map,
    );
    final stations = List<Map<String, dynamic>>.from(
      direction['stations'] as List,
    );
    final displayRoute = BusRoute({
      'id': bestRoute['id'],
      'label': bestRoute['label'],
      'mapId': bestRoute['mapId'] ?? '',
      'directions': {
        '$bestWay': {
          'from': direction['from'],
          'to': direction['to'],
          'stations': stations.map((s) => s['name'].toString()).toList(),
        },
      },
    });
    final stopId =
        bestStop['stopId']?.toString() ?? bestStop['name'].toString();
    final key = '${bestRoute['company']}/${bestRoute['id']}/$bestWay/$stopId';
    final distance = math.sqrt(bestDistance).round();
    final rangeStatus = distance <= 100 ? '附近站牌' : '最近站牌';
    gpsFirstPassedStop ??= bestStop['name'].toString();
    setState(() {
      gpsDisplayRoute = displayRoute;
      gpsDisplayWay = bestWay;
      gpsDisplayStops = stations.map((s) => s['name'].toString()).toList();
      gpsDisplayIndex = bestIndex;
      gpsStatus = '$rangeStatus：${bestStop!['name']} · 約 $distance 公尺';
    });
    if (key != gpsLastAnnouncedKey && !speaking && !gpsAnnouncementInProgress) {
      gpsLastAnnouncedKey = key;
      unawaited(announceGpsStop(bestRoute, bestStop, bestWay, bestIndex));
    }
  }

  void onPlaybackGpsLocation(Map<String, dynamic> point) {
    if (!gpsDetectMode || !active || !playing) return;
    final latitude = (point['latitude'] as num?)?.toDouble();
    final longitude = (point['longitude'] as num?)?.toDouble();
    if (latitude == null || longitude == null) return;
    final officialStops = route.direction(way)['officialStops'];
    if (officialStops is! List || officialStops.isEmpty) {
      if (mounted) setState(() => gpsDetectStatus = '此路線沒有站牌 GPS 資料');
      return;
    }
    final previous = gpsPreviousStop ??= index;
    final next = previous + 1;
    if (next >= officialStops.length || next >= stops.length) return;
    final cosLatitude = math.cos(latitude * math.pi / 180);
    double? distanceTo(int i) {
      final stop = officialStops[i] as Map;
      final lat = (stop['lat'] as num?)?.toDouble();
      final lon = (stop['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) return null;
      final north = (lat - latitude) * 111320;
      final east = (lon - longitude) * 111320 * cosLatitude;
      return math.sqrt(north * north + east * east);
    }

    final previousDistance = distanceTo(previous);
    final nextDistance = distanceTo(next);
    if (previousDistance == null || nextDistance == null) return;
    if (!gpsNextAnnounced &&
        (gpsDepartureTimer?.isActive ?? true) &&
        previousDistance <= 50) {
      gpsObservedPreviousStop = true;
      gpsDepartureTimer?.cancel();
      gpsDepartureTimer = null;
      gpsApproachPending = false;
    }
    if (gpsObservedPreviousStop &&
        previousDistance >= 65 &&
        gpsDepartureTimer == null &&
        !gpsNextAnnounced) {
      final leg = gpsLegGeneration;
      gpsDepartureTimer = Timer(const Duration(seconds: 10), () async {
        if (!mounted || !gpsDetectMode || leg != gpsLegGeneration) return;
        await selectPlaybackStop(next, fromGps: true);
        if (!mounted || !gpsDetectMode || leg != gpsLegGeneration) return;
        gpsDepartureTimer = null;
        gpsNextAnnounced = true;
        if (gpsApproachPending) unawaited(announceGpsApproach(next));
      });
    }
    if ((gpsDepartureTimer != null || gpsNextAnnounced) &&
        nextDistance <= 100) {
      gpsApproachPending = true;
      if (gpsNextAnnounced) unawaited(announceGpsApproach(next));
    }
  }

  Future<void> announceGpsApproach(int station) async {
    resetPlaybackGpsLeg(station);
    gpsObservedPreviousStop = true;
    await selectPlaybackStop(station, fromGps: true, approaching: true);
  }

  Future<void> togglePlaybackGpsDetection(BuildContext context) async {
    if (gpsDetectMode) {
      await stopPlaybackGpsDetection();
      return;
    }
    resetPlaybackGpsLeg();
    if (mounted) {
      setState(() {
        advance?.cancel();
        automatic = false;
        approachingStationIndex = null;
        gpsDetectMode = true;
        gpsDetectStatus = 'GPS 偵測啟動中';
      });
    }
    try {
      if (usesAndroid) {
        await bridge.invokeMethod<bool>('startGpsTracking');
      } else {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw PlatformException(code: 'location', message: '請先開啟裝置定位服務');
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          throw PlatformException(code: 'permission', message: '請允許網頁使用定位');
        }
        gpsPositionSubscription =
            Geolocator.getPositionStream(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 5,
              ),
            ).listen(
              (position) => onGpsLocation({
                'latitude': position.latitude,
                'longitude': position.longitude,
                'speed': position.speed,
              }),
              onError: (Object error) {
                if (mounted) {
                  setState(() => gpsDetectStatus = 'GPS 定位失敗：$error');
                }
              },
            );
      }
      if (mounted) setState(() => gpsDetectStatus = 'GPS 偵測中 · 依路線站序播報');
    } on PlatformException catch (error) {
      await stopPlaybackGpsDetection();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.message ?? '無法啟動 GPS 偵測')));
      }
    } catch (error) {
      await stopPlaybackGpsDetection();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('無法啟動 GPS 偵測：$error')));
      }
    }
  }

  Future<void> stopPlaybackGpsDetection() async {
    resetPlaybackGpsLeg();
    await gpsPositionSubscription?.cancel();
    gpsPositionSubscription = null;
    if (usesAndroid) {
      await bridge.invokeMethod('stopGpsTracking');
    }
    resetPlaybackGpsLeg();
    if (mounted) {
      setState(() {
        gpsDetectMode = false;
        gpsDetectStatus = '';
      });
    }
  }

  Future<void> announceGpsStop(
    Map<String, dynamic> foundRoute,
    Map<String, dynamic> foundStop,
    int direction,
    int stationIndex,
  ) async {
    gpsAnnouncementInProgress = true;
    try {
      final company = foundRoute['company'].toString();
      final station = foundStop['name'].toString();
      final paths = <String, String>{};
      final routeData = gpsRouteAudio['$company/${foundRoute['id']}'];
      final routeDirection = (routeData?['directions'] as Map?)?['$direction'];
      if (routeDirection is Map) {
        final officialStops = routeDirection['officialStops'];
        final stationAudio = routeDirection['stationAudio'];
        if (officialStops is List && stationAudio is List) {
          final stopId = foundStop['stopId']?.toString();
          var matchedIndex = stationIndex;
          if (matchedIndex >= officialStops.length ||
              (officialStops[matchedIndex] as Map)['stopId']?.toString() !=
                  stopId) {
            matchedIndex = officialStops.indexWhere(
              (stop) =>
                  stopId != null &&
                  (stop as Map)['stopId']?.toString() == stopId,
            );
          }
          if (matchedIndex >= 0 && matchedIndex < stationAudio.length) {
            final raw = stationAudio[matchedIndex];
            if (raw is Map) {
              for (final language in const ['zh', 'tw', 'hk', 'en']) {
                final file = raw[language];
                if (file is! String || file.isEmpty) continue;
                final path = 'phone/company_resources/$company/audio/$file';
                if (await asset(path) != null) paths[language] = path;
              }
            }
          }
        }
      }
      // The GPS name index covers routes without a raw station recording.
      // Check the selected operator first, then the same named stop elsewhere.
      for (final candidate in [
        company,
        ...gpsAudioIndex.keys.where((c) => c != company),
      ]) {
        if (paths.length == 4) break;
        final index = Map<String, dynamic>.from(
          (gpsAudioIndex[candidate] as Map?) ?? const {},
        );
        final languages = stationAudioEntry(index, station);
        if (languages is! Map) continue;
        for (final language in const ['zh', 'tw', 'hk', 'en']) {
          if (paths.containsKey(language)) continue;
          final source = languages[language];
          if (source is! String || source.isEmpty) continue;
          final parts = source.split('/');
          final file = parts.length == 3 && parts.first == 'stations'
              ? '${parts[1]}_${parts[2]}'
              : source;
          final path = 'phone/company_resources/$candidate/audio/$file';
          if (await asset(path) != null) paths[language] = path;
        }
      }
      if (!paths.containsKey('zh')) {
        final lihao = stationAudioEntry(lihaoRecordings, station);
        if (lihao is String && await asset('phone/audio/$lihao') != null) {
          paths['zh'] = 'phone/audio/$lihao';
        }
      }
      if (paths.isEmpty) {
        if (mounted) setState(() => gpsStatus = '$station · 沒有音檔，僅顯示站名');
        return;
      }
      if (!gpsMode) return;
      await playFile('phone/lihao_prompts/approaching.mp3');
      for (final language in const ['zh', 'tw', 'hk', 'en']) {
        if (!gpsMode) break;
        final path = paths[language];
        if (path != null) await playFile(path);
      }
    } finally {
      gpsAnnouncementInProgress = false;
    }
  }

  Future<void> playCompanyPath(String company, String path) async {
    await playFile('phone/company_resources/$company/$path');
  }

  Future<void> startGps(BuildContext c) async {
    await stop();
    gpsLastAnnouncedKey = null;
    gpsOutsideCount = 0;
    setState(() {
      gpsMode = true;
      active = true;
      playing = true;
      gpsFirstPassedStop = null;
      gpsDisplayRoute = null;
      gpsDisplayStops = [];
      gpsStatus = '正在取得定位…';
    });
    try {
      if (usesAndroid) {
        await bridge.invokeMethod<bool>('startGpsTracking');
      } else {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw PlatformException(code: 'location', message: '請先開啟裝置定位服務');
        }
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.denied ||
            permission == LocationPermission.deniedForever) {
          throw PlatformException(code: 'permission', message: '請允許使用定位');
        }
        gpsPositionSubscription =
            Geolocator.getPositionStream(
              locationSettings: const LocationSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 5,
              ),
            ).listen(
              (position) => onGpsLocation({
                'latitude': position.latitude,
                'longitude': position.longitude,
                'speed': position.speed,
              }),
              onError: (Object error) {
                if (mounted) setState(() => gpsStatus = 'GPS 定位失敗：$error');
              },
            );
      }
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await bridge.invokeMethod('keepScreen', true);
      if (mounted) setState(() => gpsStatus = '定位啟動中，搜尋最近站牌');
    } on PlatformException catch (e) {
      if (c.mounted) {
        setState(() {
          gpsMode = false;
          active = false;
          playing = false;
          gpsStatus = '尚未開始定位';
        });
        ScaffoldMessenger.of(c)
            .showSnackBar(SnackBar(content: Text(e.message ?? '無法啟動定位報站')));
      }
    }
  }

  Future<void> stopGps() async {
    if (usesAndroid) {
      await bridge.invokeMethod('stopGpsTracking');
    } else {
      await gpsPositionSubscription?.cancel();
      gpsPositionSubscription = null;
    }
    gpsMode = false;
    gpsLastAnnouncedKey = null;
  }

  Future<void> save(String key, dynamic value) async {
    setState(() => prefs[key] = value);
    await bridge.invokeMethod('save', {'key': key, 'value': value});
    if (key == 'appTheme' || key == 'appAccent') {
      final color = await bridge.invokeMethod<int>('accent');
      if (color != null && mounted) setState(() => dynamicAccent = color);
    }
  }

  Future<void> refreshCompanyPackage([BuildContext? c]) async {
    if (mounted) {
      setState(() => companyPackageStatus = '已內建大南、大有、大都會、東南路線與音檔');
    }
  }

  Future<void> chooseCompany(BuildContext c) async {
    final choices = isEnglish
        ? const {
            'danan': 'Danan',
            'dayou': 'Dayou',
            'dadu': 'Metropolitan',
            'dongnan': 'Dongnan',
          }
        : const {'danan': '大南', 'dayou': '大有', 'dadu': '大都會', 'dongnan': '東南'};
    await showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(ui('選擇客運公司資源', 'Choose bus operator resources')),
        content: RadioGroup<String>(
          groupValue: (prefs['companyPackage'] as String?) ?? 'danan',
          onChanged: (value) async {
            if (value == null) return;
            await save('companyPackage', value);
            if (d.mounted) Navigator.pop(d);
            if (mounted) await load();
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: choices.entries
                .map(
                  (entry) => RadioListTile<String>(
                    value: entry.key,
                    title: Text(entry.value),
                  ),
                )
                .toList(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: Text(ui('取消', 'Cancel')),
          ),
        ],
      ),
    );
  }

  Future<void> publish() async {
    await bridge.invokeMethod('state', {
      'route': route.id,
      'direction': way,
      'index': index,
    });
  }

  Future<void> stop() async {
    resetPlaybackGpsLeg();
    announcementGeneration++;
    announcementInProgress = false;
    advance?.cancel();
    automatic = false;
    approachingStationIndex = null;
    audioGeneration++;
    await bridge.invokeMethod('stop');
    if (gpsMode) {
      await stopGps();
    }
    if (mounted) setState(() => speaking = false);
  }

  Future<void> playFile(String path) async {
    if (speaking) return;
    final generation = ++audioGeneration;
    setState(() => speaking = true);
    try {
      final bundled = await _bundledAssetPath(path);
      if (generation != audioGeneration) return;
      final ok = await bridge.invokeMethod<bool>('play', bundled);
      if (ok == false && mounted) setState(() => status = '音檔無法播放，繼續運作');
    } on PlatformException {
      if (mounted) setState(() => status = '音檔無法播放，繼續運作');
    } finally {
      if (mounted && generation == audioGeneration) {
        setState(() => speaking = false);
      }
    }
  }

  Future<bool> announce({bool tapped = false}) async {
    if (announcementInProgress) return false;
    announcementInProgress = true;
    final generation = announcementGeneration;
    final stationIndex = index;
    final routeId = route.id;
    final isApproaching = tapped || approachingStationIndex == stationIndex;
    try {
      final station = stops[index];
      final packaged = stationAudioEntry(recordings, station);
      final audioPaths = <String>[];
      final resolvedLanguages = <String>{};
      final rawStationAudio = route.direction(way)['stationAudio'];
      final rawEntry =
          rawStationAudio is List &&
              index < rawStationAudio.length &&
              rawStationAudio[index] is Map
          ? Map<String, dynamic>.from(rawStationAudio[index] as Map)
          : null;
      if (rawEntry != null) {
        for (final language in const ['zh', 'tw', 'hk', 'en']) {
          final path = rawEntry[language];
          if (path is String && path.isNotEmpty) {
            final bundled =
                'phone/company_resources/${(prefs['companyPackage'] as String?) ?? 'danan'}/audio/$path';
            if (await asset(bundled) != null) {
              audioPaths.add(bundled);
              resolvedLanguages.add(language);
            }
          }
        }
      }
      // Fill each language independently. A raw route WAV may exist in Chinese
      // while one of the other language directories has a gap.
      if (packaged is Map) {
        for (final language in const ['zh', 'tw', 'hk', 'en']) {
          if (resolvedLanguages.contains(language)) continue;
          final path = packaged[language];
          if (path is String && path.isNotEmpty) {
            final bundled =
                'phone/company_resources/${(prefs['companyPackage'] as String?) ?? 'danan'}/audio/$path';
            if (await asset(bundled) != null && !audioPaths.contains(bundled)) {
              audioPaths.add(bundled);
              resolvedLanguages.add(language);
            }
          }
        }
      }
      if (audioPaths.isEmpty) {
        final lihao =
            stationAudioEntry(lihaoRecordings, station) as String? ??
            (packaged is String ? packaged : null);
        if (lihao != null && await asset('phone/audio/$lihao') != null) {
          audioPaths.add('phone/audio/$lihao');
        }
      }
      if (generation != announcementGeneration ||
          stationIndex != index ||
          routeId != route.id) {
        return audioPaths.isNotEmpty;
      }
      if (audioPaths.isEmpty && tapped) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('$station · 沒有站名音檔')));
        }
        return false;
      }
      if (audioPaths.isEmpty && mounted) {
        setState(() => status = '此站尚缺站名錄音，仍播放提示音');
      }
      // Play the prompt even when this stop has no station-language recording.
      {
        final voice = lihaoVoiceForRoute(route.id);
        final package = (prefs['companyPackage'] as String?) ?? 'danan';
        final routePrompts = route.json['announcementPrompts'];
        final companyPrompt = routePrompts is Map
            ? routePrompts[isApproaching ? 'approaching' : 'next']
            : null;
        if (companyPrompt is String) {
          await playCompanyPath(package, 'audio/$companyPrompt');
        } else if (package == 'danan' && voice != null) {
          await playFile(
            isApproaching
                ? 'phone/lihao_prompts/approaching.mp3'
                : 'phone/lihao_prompts/voice$voice-next.mp3',
          );
        } else {
          await playFile(
            isApproaching
                ? 'phone/lihao_prompts/approaching.mp3'
                : 'phone/lihao_prompts/voice1-next.mp3',
          );
        }
      }
      if (generation != announcementGeneration ||
          stationIndex != index ||
          routeId != route.id) {
        return audioPaths.isNotEmpty;
      }
      for (final path in audioPaths) {
        await playFile(path);
        if (generation != announcementGeneration ||
            stationIndex != index ||
            routeId != route.id) {
          return audioPaths.isNotEmpty;
        }
      }
      if (mounted &&
          automatic &&
          generation == announcementGeneration &&
          stationIndex == index &&
          routeId == route.id) {
        if (!isApproaching) {
          approachingStationIndex = stationIndex;
          advance?.cancel();
          advance = Timer(
            Duration(seconds: integer('autoDelaySeconds', 1)),
            () {
              if (mounted &&
                  automatic &&
                  generation == announcementGeneration) {
                unawaited(announce());
              }
            },
          );
        } else if (index >= stops.length - 1) {
          setState(() => automatic = false);
          approachingStationIndex = null;
        } else {
          approachingStationIndex = null;
          advance?.cancel();
          advance = Timer(
            Duration(seconds: integer('autoDelaySeconds', 1)),
            () {
              if (mounted &&
                  automatic &&
                  generation == announcementGeneration) {
                unawaited(move(1));
              }
            },
          );
        }
      }
      return audioPaths.isNotEmpty;
    } finally {
      if (generation == announcementGeneration) announcementInProgress = false;
    }
  }

  Future<void> move(int delta) async {
    await selectPlaybackStop(
      (index + delta).clamp(0, stops.length - 1),
      play: delta > 0,
    );
  }

  Future<void> selectPlaybackStop(
    int station, {
    bool play = true,
    bool tapped = false,
    bool fromGps = false,
    bool approaching = false,
  }) async {
    if (!fromGps) resetPlaybackGpsLeg(station);
    final generation = ++announcementGeneration;
    announcementInProgress = false;
    audioGeneration++;
    advance?.cancel();
    await bridge.invokeMethod('stop');
    if (!mounted || !playing || generation != announcementGeneration) return;
    approachingStationIndex = approaching ? station : null;
    setState(() {
      index = station;
      speaking = false;
      bellState = 0;
      status = '';
    });
    await bridge.invokeMethod('bellState', 0);
    await publish();
    if (boolean('tdxEnabled', false)) unawaited(refreshBusRealtime());
    if (play && generation == announcementGeneration) {
      await announce(tapped: tapped);
    }
  }

  Future<void> start() async {
    await stop();
    setState(() {
      active = true;
      playing = true;
      index = 0;
    });
    await publish();
    if (boolean('tdxEnabled', false)) startBusRealtimeUpdates();
    // 開啟路線時播放所選音檔品牌的提示語。
    final packagedWelcome = route.json['welcomeAudio'] as String?;
    if (packagedWelcome != null && packagedWelcome.isNotEmpty) {
      final company = (prefs['companyPackage'] as String?) ?? 'danan';
      await playFile('phone/company_resources/$company/audio/$packagedWelcome');
    } else {
      // 立皓每個 voice 資料夾的 voc001 對應各路線；目前路線表的索引如下。
      final voice = lihaoVoiceForRoute(route.id);
      if (voice != null) {
        await playFile('phone/lihao_welcome/voice$voice.mp3');
      }
    }
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await bridge.invokeMethod('keepScreen', true);
  }

  Future<void> leavePlayback() async {
    await stop();
    busRealtimeTimer?.cancel();
    busRealtimeRetryTimer?.cancel();
    busRealtimeTimer = null;
    await stopPlaybackGpsDetection();
    setState(() => playing = false);
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await bridge.invokeMethod('keepScreen', false);
  }

  Future<void> back() async {
    if (playing) {
      await leavePlayback();
      setState(() => active = false);
    } else if (section >= 0) {
      setState(() => section = -1);
    } else if (tab != 0) {
      setState(() => tab = 0);
    } else {
      SystemNavigator.pop();
    }
  }

  Color get seed => integer('appAccent', 0) == 5
      ? Color(dynamicAccent)
      : [
          const Color(0xff6aadbd),
          const Color(0xffb699e8),
          const Color(0xff79b890),
          const Color(0xffffb46d),
          const Color(0xffe5858c),
        ][integer('appAccent', 0).clamp(0, 4)];
  @override
  Widget build(BuildContext context) {
    final light = integer('appTheme', 0) == 1;
    return MaterialApp(
      title: '$appName $appVersion',
      debugShowCheckedModeBanner: false,
      locale: isEnglish ? const Locale('en') : const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: light ? Brightness.light : Brightness.dark,
        ),
        dialogTheme: DialogThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: BorderSide(color: seed.withValues(alpha: .6)),
          ),
        ),
        scaffoldBackgroundColor: light
            ? const Color(0xfff9f5ff)
            : integer('appTheme', 0) == 2
            ? const Color(0xff101c30)
            : const Color(0xff141218),
      ),
      home: Builder(
        builder: (context) {
          if (error.isNotEmpty) {
            return Scaffold(body: Center(child: Text(error)));
          }
          if (loading) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) back();
            },
            child: Scaffold(
              body: playing
                  ? playback(context)
                  : Stack(
                      children: [
                        if (background != null)
                          Positioned.fill(
                            child: Opacity(
                              opacity: .18,
                              child: Image.memory(
                                background!,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        SafeArea(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: KeyedSubtree(
                              key: ValueKey('$tab/$section'),
                              child: [
                                selection(context),
                                equipment(context),
                                settings(context),
                              ][tab],
                            ),
                          ),
                        ),
                      ],
                    ),
              bottomNavigationBar: playing
                  ? null
                  : NavigationBar(
                      selectedIndex: tab,
                      onDestinationSelected: (v) {
                        setState(() {
                          tab = v;
                          section = -1;
                        });
                      },
                      destinations: [
                        NavigationDestination(
                          icon: Icon(Icons.play_circle_outline),
                          label: ui('播放', 'Play'),
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.tune),
                          label: ui('設備', 'Devices'),
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          label: ui('設定', 'Settings'),
                        ),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  Widget header(
    BuildContext c,
    String title,
    String description, {
    Widget? navigation,
    Widget? trailing,
  }) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${ui(appName, 'Bus Announcements & Guide')}  $appVersion',
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(c).colorScheme.primary,
          ),
        ),
        const SizedBox(height: 6),
        Text(title, style: Theme.of(c).textTheme.headlineLarge),
        if (navigation == null) ...[
          const SizedBox(height: 4),
          Text(description, style: Theme.of(c).textTheme.bodyMedium),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: navigation == null
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: heading),
                ?trailing,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        description,
                        textAlign: TextAlign.left,
                        style: Theme.of(c).textTheme.bodyMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    navigation,
                  ],
                ),
                Align(alignment: Alignment.centerLeft, child: heading),
              ],
            ),
    );
  }

  Widget dropdown<T>(
    String label,
    T value,
    List<DropdownMenuItem<T>> items,
    ValueChanged<T?> changed,
  ) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: DropdownButtonFormField<T>(
      key: ValueKey("$label/$value"),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: items,
      onChanged: changed,
    ),
  );
  Widget selection(BuildContext c) {
    final choices = routes
        .asMap()
        .entries
        .where((r) => categoryOf(r.value.label) == category)
        .toList();
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        header(
          c,
          ui('播放', 'Play'),
          ui('選擇路線與方向', 'Choose a route and direction'),
          trailing: SizedBox(
            width: 108,
            height: 66,
            child: routeNumberBadge(
              routeLabel: playbackRouteLabel(route.label),
              mapId: route.mapId,
              routeId: route.id,
              fallbackFontSize: 56,
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                dropdown<int>(
                  ui('分類', 'Category'),
                  category,
                  List.generate(
                    4,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                        isEnglish
                            ? [
                                'Regular routes',
                                'Minibus routes',
                                'MRT shuttle routes',
                                'Other',
                              ][i]
                            : categories[i],
                      ),
                    ),
                  ),
                  (v) {
                    if (v == null) return;
                    final firstChoice = routes.indexWhere(
                      (r) => categoryOf(r.label) == v,
                    );
                    setState(() {
                      category = v;
                      if (firstChoice >= 0) {
                        choice = firstChoice;
                        way = 0;
                      }
                    });
                  },
                ),
                if (choices.isEmpty)
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: ui('路線', 'Route'),
                      border: const OutlineInputBorder(),
                    ),
                    child: Text(ui('此分類目前沒有路線', 'No routes in this category')),
                  )
                else
                  dropdown<int>(
                    ui('路線', 'Route'),
                    choices.any((entry) => entry.key == choice)
                        ? choice
                        : choices.first.key,
                    choices
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.key,
                            child: Text(e.value.label),
                          ),
                        )
                        .toList(),
                    (v) {
                      if (v != null) {
                        setState(() {
                          choice = v;
                          way = 0;
                        });
                      }
                    },
                  ),
                TextButton.icon(
                  onPressed: () => searchRoute(c),
                  icon: const Icon(Icons.search),
                  label: Text(ui('搜尋路線', 'Search routes')),
                ),
                dropdown<int>(
                  ui('方向', 'Direction'),
                  way,
                  List.generate(
                    2,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${i == 0 ? ui('去程', 'Outbound') : ui('返程', 'Return')} · ${ui('往', 'To')} ${route.direction(i)['to']}',
                      ),
                    ),
                  ),
                  (v) {
                    if (v != null) setState(() => way = v);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (usesAndroid)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    ui('GPS 自動報站', 'GPS stop announcements'),
                    style: Theme.of(c).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: gpsRouteController,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                      labelText: ui(
                        '路線（中文、英文或數字）',
                        'Route (Chinese, English, or numbers)',
                      ),
                      helperText: ui(
                        '預設 999，僅供顯示；站牌依 GPS 定位自動搜尋',
                        'Default 999; display only. GPS finds stops automatically.',
                      ),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => startGps(c),
                    icon: const Icon(Icons.my_location),
                    label: Text(ui('開始 GPS 報站', 'Start GPS announcements')),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: stops.isEmpty ? null : start,
          child: Text(ui('確認', 'Confirm')),
        ),
      ],
    );
  }

  Future<void> searchRoute(BuildContext c) async {
    String q = '';
    await showDialog<void>(
      context: c,
      builder: (d) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(ui('搜尋路線', 'Search routes')),
          content: SizedBox(
            width: 440,
            height: 340,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: ui('輸入路線名稱', 'Enter a route name'),
                  ),
                  onChanged: (s) => update(() => q = s),
                ),
                Expanded(
                  child: ListView(
                    children: routes
                        .asMap()
                        .entries
                        .where(
                          (e) => e.value.label.toLowerCase().contains(
                            q.toLowerCase(),
                          ),
                        )
                        .map(
                          (e) => ListTile(
                            title: Text(e.value.label),
                            onTap: () {
                              setState(() {
                                choice = e.key;
                                category = categoryOf(route.label);
                                way = 0;
                              });
                              Navigator.pop(d);
                            },
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: Text(ui('取消', 'Cancel')),
            ),
          ],
        ),
      ),
    );
  }

  Map get externalInfo => external[routes[extChoice].id]?['$extWay'] ?? {};
  Widget equipment(BuildContext c) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      header(c, ui('設備', 'Devices'), ui('對外廣播', 'External announcements')),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ui('對外廣播', 'External announcement'),
                style: Theme.of(c).textTheme.titleLarge,
              ),
              dropdown<int>(
                ui('廣播路線', 'Route'),
                extChoice,
                List.generate(
                  routes.length,
                  (i) =>
                      DropdownMenuItem(value: i, child: Text(routes[i].label)),
                ),
                (v) {
                  if (v != null) {
                    setState(() => extChoice = v);
                    save('externalRoute', routes[v].id);
                  }
                },
              ),
              dropdown<int>(
                ui('廣播方向', 'Direction'),
                extWay,
                List.generate(
                  2,
                  (i) => DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${i == 0 ? ui('去程', 'Outbound') : ui('返程', 'Return')} · ${ui('往', 'To')} ${routes[extChoice].direction(i)['to']}',
                    ),
                  ),
                ),
                (v) {
                  if (v != null) {
                    setState(() => extWay = v);
                    save('externalDirection', v);
                  }
                },
              ),
              FilledButton(
                onPressed: speaking || externalInfo['available'] != true
                    ? null
                    : () => playFile('phone/external/${externalInfo['file']}'),
                child: Text(ui('對外廣播', 'External announcement')),
              ),
            ],
          ),
        ),
      ),
    ],
  );
  Future<void> numberDialog(BuildContext c, {bool begin = false}) async {
    final input = TextEditingController(
      text: '${integer('autoDelaySeconds', 1)}',
    );
    String? problem;
    await showDialog<void>(
      context: c,
      builder: (d) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(
            begin
                ? ui('自動播報設定', 'Autoplay settings')
                : ui('自動播放間隔', 'Autoplay interval'),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ui(
                  '每站音檔播放完畢後，等待幾秒再切換下一站？',
                  'How many seconds should the app wait after each stop announcement?',
                ),
              ),
              TextField(
                controller: input,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  suffixText: ui('秒', 'sec'),
                  errorText: problem,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: Text(ui('取消', 'Cancel')),
            ),
            TextButton(
              onPressed: () async {
                final n = int.tryParse(input.text);
                if (n == null || n < 0 || n > 3600) {
                  update(() => problem = '請輸入 0～3600 的整數');
                  return;
                }
                await save('autoDelaySeconds', n);
                if (d.mounted) Navigator.pop(d);
                if (begin) {
                  setState(() => automatic = true);
                  await announce();
                }
              },
              child: Text(ui('確認', 'Confirm')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> pick(
    BuildContext c,
    String title,
    String key,
    List<String> options, {
    Set<int> disabled = const {},
  }) async {
    await showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 400,
          child: RadioGroup<int>(
            groupValue: integer(key, 0),
            onChanged: (v) {
              if (v != null && !disabled.contains(v)) {
                save(key, v);
                Navigator.pop(d);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(
                options.length,
                (i) => RadioListTile<int>(
                  title: Text(options[i]),
                  value: i,
                  enabled: !disabled.contains(i),
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  Future<Map<String, String>?> editTdxCredentials(BuildContext c) async {
    final clientId = TextEditingController(
      text: prefs['tdxClientId'] as String? ?? '',
    );
    final clientSecret = TextEditingController(
      text: prefs['tdxClientSecret'] as String? ?? '',
    );
    var obscureSecret = true;
    final result = await showDialog<Map<String, String>>(
      context: c,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, updateDialog) => AlertDialog(
          title: const Text('公車動態系統設定'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '輸入 TDX 平台的 Client ID 與 Client Secret。金鑰會儲存在此裝置或瀏覽器，直接用來向交通部 TDX 查詢。',
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: clientId,
                  decoration: const InputDecoration(
                    labelText: 'Client ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: clientSecret,
                  obscureText: obscureSecret,
                  decoration: InputDecoration(
                    labelText: 'Client Secret',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          updateDialog(() => obscureSecret = !obscureSecret),
                      icon: Icon(
                        obscureSecret ? Icons.visibility : Icons.visibility_off,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final id = clientId.text.trim();
                final secret = clientSecret.text.trim();
                if (id.isEmpty || secret.isEmpty) return;
                Navigator.pop(dialogContext, {
                  'clientId': id,
                  'clientSecret': secret,
                });
              },
              child: const Text('儲存並驗證'),
            ),
          ],
        ),
      ),
    );
    clientId.dispose();
    clientSecret.dispose();
    if (result == null) return null;
    try {
      await tdxBusService.validateCredentials(
        result['clientId']!,
        result['clientSecret']!,
      );
    } catch (_) {
      if (c.mounted) {
        ScaffoldMessenger.of(c).showSnackBar(
          const SnackBar(content: Text('TDX 金鑰驗證失敗，請檢查 ID 與 Secret')),
        );
      }
      return null;
    }
    await save('tdxClientId', result['clientId']);
    await save('tdxClientSecret', result['clientSecret']);
    return result;
  }

  Future<void> toggleBusRealtime(BuildContext c, bool enabled) async {
    if (!enabled) {
      await save('tdxEnabled', false);
      busRealtimeTimer?.cancel();
      busRealtimeRetryTimer?.cancel();
      if (mounted) {
        setState(() {
          busVehiclePositions = [];
          busVehiclePlates = [];
          busStopEtas = {};
        });
      }
      return;
    }
    var clientId = prefs['tdxClientId'] as String? ?? '';
    var clientSecret = prefs['tdxClientSecret'] as String? ?? '';
    if (clientId.isEmpty || clientSecret.isEmpty) {
      final credentials = await editTdxCredentials(c);
      if (credentials == null) return;
      clientId = credentials['clientId']!;
      clientSecret = credentials['clientSecret']!;
    } else {
      try {
        await tdxBusService.validateCredentials(clientId, clientSecret);
      } catch (_) {
        if (c.mounted) {
          ScaffoldMessenger.of(c).showSnackBar(
            const SnackBar(content: Text('TDX 金鑰驗證失敗，請重新設定公車動態系統金鑰')),
          );
        }
        return;
      }
    }
    await save('tdxEnabled', true);
    if (playing) startBusRealtimeUpdates();
  }

  static String tdxCityForRoute(String officialId) {
    if (officialId.startsWith('THB')) return 'InterCity';
    const cities = <String, String>{
      'TPE': 'Taipei',
      'NWT': 'NewTaipei',
      'TAO': 'Taoyuan',
      'TXG': 'Taichung',
      'TNN': 'Tainan',
      'KHH': 'Kaohsiung',
      'KEE': 'Keelung',
      'HSZ': 'Hsinchu',
      'HCC': 'HsinchuCounty',
      'MIA': 'MiaoliCounty',
      'CHA': 'ChanghuaCounty',
      'NAN': 'NantouCounty',
      'YUN': 'YunlinCounty',
      'CYI': 'Chiayi',
      'CYQ': 'ChiayiCounty',
      'PIF': 'PingtungCounty',
      'ILA': 'YilanCounty',
      'HUA': 'HualienCounty',
      'TTT': 'TaitungCounty',
      'PEN': 'PenghuCounty',
      'KIN': 'KinmenCounty',
      'LIE': 'LienchiangCounty',
    };
    for (final entry in cities.entries) {
      if (officialId.startsWith(entry.key)) return entry.value;
    }
    // The original Taipei route catalog uses the city's numeric RouteID.
    return 'Taipei';
  }

  void startBusRealtimeUpdates() {
    busRealtimeTimer?.cancel();
    busRealtimeRetryTimer?.cancel();
    if (!playing || !boolean('tdxEnabled', false)) return;
    unawaited(refreshBusRealtime());
    // TDX's published ETA feed updates about once per minute.
    busRealtimeTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(refreshBusRealtime()),
    );
  }

  Future<void> refreshBusRealtime() async {
    if (!playing || !boolean('tdxEnabled', false) || gpsMode) return;
    if (busRealtimeRequestInFlight) return;
    busRealtimeRequestInFlight = true;
    try {
      await _loadBusRealtime();
    } finally {
      busRealtimeRequestInFlight = false;
    }
  }

  void scheduleBusRealtimeRetry() {
    if (!playing || !boolean('tdxEnabled', false) || gpsMode) return;
    busRealtimeRetryTimer?.cancel();
    busRealtimeRetryTimer = Timer(
      const Duration(seconds: 15),
      () => unawaited(refreshBusRealtime()),
    );
  }

  Future<void> _loadBusRealtime() async {
    final routeAtRequest = route;
    final wayAtRequest = way;
    final indexAtRequest = index;
    final direction = route.direction(way);
    final officialStops = direction['officialStops'];
    if (officialStops is! List || index >= officialStops.length) {
      if (mounted) {
        setState(() {
          busVehiclePositions = [];
          busVehiclePlates = [];
          busStopEtas = {};
        });
      }
      return;
    }
    final officialId = route.officialId.isEmpty ? route.id : route.officialId;
    final intercity = officialId.startsWith('THB');
    try {
      final clientId = prefs['tdxClientId'] as String? ?? '';
      final clientSecret = prefs['tdxClientSecret'] as String? ?? '';
      final routeName = (route.json['tdxRouteName'] ?? route.label).toString();
      final arrivals = await tdxBusService.arrivalsForStop(
        clientId: clientId,
        clientSecret: clientSecret,
        routeId: officialId,
        routeName: routeName,
        city: tdxCityForRoute(officialId),
        intercity: intercity,
        direction: wayAtRequest,
        stopId: '',
        stopName: '',
      );
      final byId = <String, BusArrivalInfo>{};
      final byName = <String, BusArrivalInfo>{};
      for (final arrival in arrivals) {
        for (final id in arrival.stopIds) {
          byId.putIfAbsent(id, () => arrival);
        }
        if (arrival.stopName.isNotEmpty) {
          byName.putIfAbsent(
            normalizeStationName(arrival.stopName),
            () => arrival,
          );
        }
      }
      final labels = <int, String>{};
      for (var i = 0; i < officialStops.length; i++) {
        final stop = officialStops[i] as Map;
        final id = (stop['stopId'] ?? stop['StopUID'] ?? '').toString();
        final name = normalizeStationName((stop['name'] ?? '').toString());
        final arrival = byId[id] ?? byName[name];
        if (arrival == null) continue;
        final seconds = arrival.estimateSeconds;
        labels[i] = seconds == null || (arrival.stopStatus ?? 0) != 0
            ? arrival.arrivalText
            : seconds <= 30
            ? '進站中'
            : '約${(seconds / 60).ceil()}分';
      }
      var projected = <(String, double)>[];
      try {
        final vehicles = await tdxBusService.vehiclesForRoute(
          clientId: clientId,
          clientSecret: clientSecret,
          routeName: routeName,
          city: tdxCityForRoute(officialId),
          intercity: intercity,
          direction: wayAtRequest,
        );
        projected = _mapVehiclesToRoute(vehicles, direction);
      } catch (_) {
        // Arrival estimates remain useful even when this operator has no live
        // vehicle positions in the TDX feed.
      }
      if (!mounted ||
          !playing ||
          route.id != routeAtRequest.id ||
          way != wayAtRequest ||
          index != indexAtRequest ||
          !boolean('tdxEnabled', false)) {
        return;
      }
      setState(() {
        busVehiclePositions = projected.map((entry) => entry.$2).toList();
        busVehiclePlates = projected.map((entry) => entry.$1).toList();
        busStopEtas = labels.isEmpty
            ? {for (var i = 0; i < officialStops.length; i++) i: '暫無動態'}
            : labels;
      });
      if (labels.isEmpty) {
        scheduleBusRealtimeRetry();
      } else {
        busRealtimeRetryTimer?.cancel();
      }
    } catch (_) {
      if (mounted &&
          route.id == routeAtRequest.id &&
          way == wayAtRequest &&
          index == indexAtRequest) {
        setState(() {
          busVehiclePositions = [];
          busVehiclePlates = [];
          busStopEtas = {
            for (var i = 0; i < officialStops.length; i++) i: '動態連線失敗',
          };
        });
        scheduleBusRealtimeRetry();
      }
    }
  }

  List<(String, double)> _mapVehiclesToRoute(
    List<TdxBusVehicle> vehicles,
    Map<String, dynamic> direction,
  ) {
    final stops = direction['officialStops'];
    if (stops is! List || stops.length < 2) return const [];
    final points = stops.map((value) {
      final stop = Map<String, dynamic>.from(value as Map);
      return (
        (stop['lat'] as num?)?.toDouble(),
        (stop['lon'] as num?)?.toDouble(),
      );
    }).toList();
    final result = <(String, double)>[];
    for (final vehicle in vehicles) {
      var bestDistance = double.infinity;
      var progress = 0.0;
      for (var i = 0; i < points.length - 1; i++) {
        final (lat1, lon1) = points[i];
        final (lat2, lon2) = points[i + 1];
        if (lat1 == null || lon1 == null || lat2 == null || lon2 == null) {
          continue;
        }
        final cosLat = math.cos(vehicle.latitude * math.pi / 180);
        final ax = (lon1 - vehicle.longitude) * 111320 * cosLat;
        final ay = (lat1 - vehicle.latitude) * 111320;
        final bx = (lon2 - vehicle.longitude) * 111320 * cosLat;
        final by = (lat2 - vehicle.latitude) * 111320;
        final dx = bx - ax, dy = by - ay;
        final lengthSquared = dx * dx + dy * dy;
        final fraction = lengthSquared == 0
            ? 0.0
            : (-(ax * dx + ay * dy) / lengthSquared).clamp(0.0, 1.1);
        final x = ax + dx * fraction, y = ay + dy * fraction;
        final distance = x * x + y * y;
        if (distance < bestDistance) {
          bestDistance = distance;
          progress = i + fraction;
        }
      }
      // Reject feed points far away from this route, avoiding false markers
      // when TDX returns a same-name branch from a neighbouring service.
      if (bestDistance <= 1600 * 1600) {
        result.add((vehicle.plateNumber, progress));
      }
    }
    result.sort((a, b) => a.$1.compareTo(b.$1));
    return result;
  }

  Widget settings(BuildContext c) {
    final titles = [
      ui('音檔與自動播放', 'Audio and autoplay'),
      ui('個人化設定', 'Personalization'),
    ];
    final hints = [
      ui('站名音檔與自動播放間隔', 'Stop announcements and autoplay timing'),
      ui('語言、播放顯示與應用程式外觀', 'Language, playback display, and appearance'),
    ];
    final companyNames = isEnglish
        ? {
            'danan': 'Danan',
            'dayou': 'Dayou',
            'dadu': 'Metropolitan',
            'dongnan': 'Dongnan',
          }
        : {'danan': '大南', 'dayou': '大有', 'dadu': '大都會', 'dongnan': '東南'};
    final items = <Widget>[];
    Widget setting(String name, String summary, VoidCallback action) =>
        ListTile(
          minVerticalPadding: 16,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 4,
          ),
          title: Text(name, style: const TextStyle(fontSize: 17)),
          subtitle: Text(summary, style: const TextStyle(fontSize: 14)),
          onTap: action,
        );
    if (section < 0) {
      for (var i = 0; i < titles.length; i++) {
        final value = i;
        items.add(
          setting(titles[i], hints[i], () => setState(() => section = value)),
        );
      }
    }
    if (section == 0) {
      items.addAll([
        setting(
          ui('客運公司資源', 'Bus operator resources'),
          companyNames[(prefs['companyPackage'] as String?) ?? 'danan'] ??
              companyNames['danan']!,
          () => chooseCompany(c),
        ),
        setting(
          ui('內建資源', 'Built-in resources'),
          ui(
            '已包含四家業者路線與站名音檔，安裝後即可使用',
            'Routes and stop audio for four operators are included.',
          ),
          () {},
        ),
        setting(
          ui('自動播放間隔', 'Autoplay interval'),
          isEnglish
              ? '${integer('autoDelaySeconds', 1)} sec'
              : '${integer('autoDelaySeconds', 1)} 秒',
          () => numberDialog(c),
        ),
        SwitchListTile(
          title: Text(ui('公車動態系統', 'Live bus information')),
          subtitle: Text(
            ui(
              '播放時顯示本站車牌與預估到站時間',
              'Show vehicle plates and arrival estimates for the current stop',
            ),
          ),
          value: boolean('tdxEnabled', false),
          onChanged: (value) => toggleBusRealtime(c, value),
        ),
        setting(
          ui('TDX API 金鑰', 'TDX API credentials'),
          (prefs['tdxClientId'] as String?)?.isNotEmpty == true
              ? ui('已設定', 'Configured')
              : ui('尚未設定', 'Not configured'),
          () async {
            final credentials = await editTdxCredentials(c);
            if (credentials != null &&
                playing &&
                boolean('tdxEnabled', false)) {
              unawaited(refreshBusRealtime());
            }
          },
        ),
      ]);
    }
    if (section == 1) {
      items.addAll([
        setting(
          ui('語言', 'Language'),
          integer('appLanguage', 0) == 1 ? 'English' : '中文',
          () => pick(c, ui('語言', 'Language'), 'appLanguage', ['中文', 'English']),
        ),
        SwitchListTile(
          title: Text(ui('播放時顯示時鐘', 'Show clock during playback')),
          value: boolean('showClock', true),
          onChanged: (v) => save('showClock', v),
        ),
        SwitchListTile(
          title: Text(ui('時鐘顯示秒數', 'Show seconds')),
          value: boolean('showSeconds', true),
          onChanged: boolean('showClock', true)
              ? (v) => save('showSeconds', v)
              : null,
        ),
        setting(
          ui('播放畫面主題', 'Playback theme'),
          [
            ui('原版黑底', 'Classic black'),
            ui('深藍', 'Deep blue'),
            ui('明亮', 'Light'),
          ][integer('playbackTheme', 0)],
          () => pick(c, ui('播放畫面主題', 'Playback theme'), 'playbackTheme', [
            ui('原版黑底', 'Classic black'),
            ui('深藍', 'Deep blue'),
            ui('明亮', 'Light'),
          ]),
        ),
        setting(
          ui('應用程式主題', 'App theme'),
          [
            ui('經典深色', 'Classic dark'),
            ui('明亮', 'Light'),
            ui('深藍', 'Deep blue'),
          ][integer('appTheme', 0)],
          () => pick(c, ui('應用程式主題', 'App theme'), 'appTheme', [
            ui('經典深色', 'Classic dark'),
            ui('明亮', 'Light'),
            ui('深藍', 'Deep blue'),
          ]),
        ),
        setting(
          ui('強調色', 'Accent color'),
          [
            ui('天空藍', 'Sky blue'),
            ui('紫色', 'Purple'),
            ui('綠色', 'Green'),
            ui('橙色', 'Orange'),
            ui('紅色', 'Red'),
            ui('跟隨系統', 'Follow system'),
          ][integer('appAccent', 0).clamp(0, 5)],
          () => pick(c, ui('強調色', 'Accent color'), 'appAccent', [
            ui('天空藍', 'Sky blue'),
            ui('紫色', 'Purple'),
            ui('綠色', 'Green'),
            ui('橙色', 'Orange'),
            ui('紅色', 'Red'),
            ui('跟隨系統', 'Follow system'),
          ]),
        ),
        setting(
          ui('跟隨系統', 'Follow system'),
          ui('Android 12 以上使用系統動態強調色', 'Use Android 12+ system colors'),
          () => save('appAccent', 5),
        ),
        setting(
          ui('背景照片', 'Background photo'),
          background == null
              ? ui('尚未設定', 'Not set')
              : ui('已使用自訂照片', 'Custom photo active'),
          () async {
            Uint8List? bytes;
            try {
              bytes = await bridge.invokeMethod<Uint8List>('pickBackground');
            } on PlatformException catch (e) {
              if (c.mounted) {
                ScaffoldMessenger.of(c).showSnackBar(
                  SnackBar(
                    content: Text(
                      e.message ?? ui('圖片無法匯入', 'Could not import image'),
                    ),
                  ),
                );
              }
              return;
            }
            if (bytes != null) {
              setState(() => background = bytes);
              save('customBackground', true);
            }
          },
        ),
        setting(ui('清除背景照片', 'Remove background photo'), '', () {
          setState(() => background = null);
          save('customBackground', false);
        }),
      ]);
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        header(
          c,
          section < 0 ? ui('設定', 'Settings') : titles[section],
          section < 0
              ? ui('調整播放與應用程式偏好', 'Adjust playback and app preferences')
              : hints[section],
          navigation: section < 0
              ? null
              : IconButton(
                  onPressed: () => setState(() => section = -1),
                  icon: const Icon(Icons.arrow_back),
                ),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (int i = 0; i < items.length; i++) ...[
                items[i],
                if (i < items.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget playback(BuildContext c) => LayoutBuilder(
    builder: (c, size) {
      final theme = integer('playbackTheme', 0);
      final displayRoute = gpsMode ? gpsDisplayRoute : route;
      final displayStops = gpsMode ? gpsDisplayStops : stops;
      final displayIndex = gpsMode ? gpsDisplayIndex : index;
      final displayWay = gpsMode ? gpsDisplayWay : way;
      return ColoredBox(
        // 預覽／播放顯示區沿用原版純黑底，避免外層主題色滲入站牌畫面。
        color: Colors.black,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: gpsMode && displayRoute == null
                        ? Center(
                            child: Text(
                              gpsStatus,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                              ),
                            ),
                          )
                        : StationDisplay(
                            stops: displayStops,
                            onStopTap: gpsMode
                                ? null
                                : (i) => selectPlaybackStop(i, tapped: true),
                            index: displayIndex,
                            route: displayRoute!,
                            way: displayWay,
                            theme: theme,
                            showClock: boolean('showClock', true),
                            seconds: boolean('showSeconds', true),
                            showMap: !gpsMode,
                            showSpeed: gpsMode || gpsDetectMode,
                            speedKmh: gpsSpeedKmh,
                            busVehiclePositions:
                                !gpsMode && boolean('tdxEnabled', false)
                                ? busVehiclePositions
                                : const [],
                            busVehiclePlates: gpsMode
                                ? const []
                                : busVehiclePlates,
                            busStopEtas: gpsMode ? const {} : busStopEtas,
                            routeLabelOverride: gpsMode
                                ? gpsRouteController.text.trim()
                                : null,
                            endpointLabelOverride: gpsMode
                                ? ui('起點站：', 'First stop:')
                                : null,
                            endpointNameOverride: gpsMode
                                ? gpsFirstPassedStop
                                : null,
                          ),
                  ),
                  if (gpsMode && displayRoute != null)
                    Positioned(
                      top: 10,
                      left: 14,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .72),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Text(
                            '${gpsRouteController.text.trim().isEmpty ? displayRoute.label : gpsRouteController.text.trim()}  ·  $gpsStatus',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    bottom: 0,
                    right: 8,
                    child: SizedBox(
                      width: math.min(470, size.maxWidth - 16),
                      height: 42,
                      child: Row(
                        children: [
                          for (final entry
                              in gpsMode
                                  ? <(String, VoidCallback?)>[
                                      (
                                        ui('停止定位報站', 'Stop GPS announcements'),
                                        () => leavePlayback(),
                                      ),
                                    ]
                                  : <(String, VoidCallback?)>[
                                      (
                                        ui('上一站', 'Previous stop'),
                                        index > 0 ? () => move(-1) : null,
                                      ),
                                      (
                                        ui('下一站', 'Next stop'),
                                        index < stops.length - 1
                                            ? () => move(1)
                                            : null,
                                      ),
                                      (
                                        automatic
                                            ? ui('停止', 'Stop')
                                            : ui('自動播報', 'Autoplay'),
                                        automatic
                                            ? () => stop()
                                            : speaking || gpsDetectMode
                                            ? null
                                            : () =>
                                                  numberDialog(c, begin: true),
                                      ),
                                      (
                                        gpsDetectMode
                                            ? ui('停止GPS', 'Stop GPS')
                                            : ui('GPS偵測', 'GPS detection'),
                                        speaking && !gpsDetectMode
                                            ? null
                                            : () =>
                                                  togglePlaybackGpsDetection(c),
                                      ),
                                      (
                                        ui('選擇路線', 'Choose route'),
                                        () async {
                                          await leavePlayback();
                                          setState(() => active = false);
                                        },
                                      ),
                                    ])
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                child: FilledButton.tonal(
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                  ),
                                  onPressed: entry.$2,
                                  child: FittedBox(
                                    child: Text(entry.$1, maxLines: 1),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (!gpsMode && gpsDetectMode)
                    Positioned(
                      top: 10,
                      left: 14,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .72),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          child: Text(
                            'GPS 偵測 · $gpsDetectStatus',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 64),
          ],
        ),
      );
    },
  );
  @override
  void dispose() {
    gpsDepartureTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    advance?.cancel();
    if (gpsMode) unawaited(bridge.invokeMethod('stopGpsTracking'));
    unawaited(gpsPositionSubscription?.cancel());
    if (gpsDetectMode && usesAndroid) {
      unawaited(bridge.invokeMethod('stopGpsTracking'));
    }
    busRealtimeTimer?.cancel();
    busRealtimeRetryTimer?.cancel();
    tdxBusService.close();
    gpsRouteController.dispose();
    super.dispose();
  }
}

class StationDisplay extends StatefulWidget {
  final List<String> stops;
  final int index, way, theme;
  final BusRoute route;
  final bool showClock, seconds, showMap, showSpeed;
  final double? speedKmh;
  final String? routeLabelOverride;
  final String? endpointLabelOverride;
  final String? endpointNameOverride;
  final List<double> busVehiclePositions;
  final List<String> busVehiclePlates;
  final Map<int, String> busStopEtas;
  final ValueChanged<int>? onStopTap;
  const StationDisplay({
    this.onStopTap,
    super.key,
    required this.stops,
    required this.index,
    required this.route,
    required this.way,
    required this.theme,
    required this.showClock,
    required this.seconds,
    this.showMap = true,
    this.showSpeed = false,
    this.speedKmh,
    this.routeLabelOverride,
    this.endpointLabelOverride,
    this.endpointNameOverride,
    this.busVehiclePositions = const [],
    this.busVehiclePlates = const [],
    this.busStopEtas = const {},
  });
  @override
  State<StationDisplay> createState() => StationDisplayState();
}

class StationDisplayState extends State<StationDisplay>
    with SingleTickerProviderStateMixin {
  late final AnimationController ticker = AnimationController(
    vsync: this,
    duration: const Duration(days: 1),
  )..repeat();
  double start = 0, target = 0;
  int changed = 0;
  final watch = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    target = math
        .max(0, math.min(widget.index - 2, widget.stops.length - 6))
        .toDouble();
    start = target;
  }

  double get column {
    final t = ((watch.elapsedMilliseconds - changed) / 320).clamp(0.0, 1.1);
    return start + (target - start) * Curves.easeInOut.transform(t);
  }

  @override
  void didUpdateWidget(StationDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.route.id != widget.route.id ||
        oldWidget.way != widget.way ||
        oldWidget.busVehiclePositions.length !=
            widget.busVehiclePositions.length ||
        oldWidget.busVehiclePositions.toString() !=
            widget.busVehiclePositions.toString()) {
      vehicleStartPositions = List.generate(
        widget.busVehiclePositions.length,
        (i) =>
            oldWidget.route.id == widget.route.id && oldWidget.way == widget.way
            ? _vehiclePositionAt(
                oldWidget.busVehiclePlates.indexOf(
                  widget.busVehiclePlates.elementAtOrNull(i) ?? '',
                ),
                watch.elapsedMilliseconds,
                widget.busVehiclePositions[i],
              )
            : widget.busVehiclePositions[i],
      );
      vehicleTargetPositions = List<double>.from(widget.busVehiclePositions);
      vehicleChanged = watch.elapsedMilliseconds;
    }
    if (oldWidget.index != widget.index) {
      start = column;
      target = math
          .max(0, math.min(widget.index - 2, widget.stops.length - 6))
          .toDouble();
      changed = watch.elapsedMilliseconds;
    }
  }

  List<double> vehicleStartPositions = [], vehicleTargetPositions = [];
  int vehicleChanged = 0;
  double _vehiclePositionAt(int index, int now, [double? fallback]) {
    if (index < 0 ||
        index >= vehicleTargetPositions.length ||
        index >= vehicleStartPositions.length) {
      return fallback ?? widget.busVehiclePositions[index];
    }
    final t = ((now - vehicleChanged) / 30000).clamp(0.0, 1.1);
    return vehicleStartPositions[index] +
        (vehicleTargetPositions[index] - vehicleStartPositions[index]) * t;
  }

  @override
  Widget build(BuildContext c) => AnimatedBuilder(
    animation: ticker,
    builder: (c, child) => LayoutBuilder(
      builder: (c, size) {
        final scale = math.min(
          size.maxWidth / 1920,
          math.max(1, size.maxHeight - 42) / 560,
        );
        final w = 1920 * scale, h = 560 * scale;
        final fullRouteLabel = widget.routeLabelOverride?.isNotEmpty == true
            ? widget.routeLabelOverride!
            : widget.route.label;
        final routeLabel = playbackRouteLabel(fullRouteLabel);
        String map = widget.routeLabelOverride == null
            ? widget.route.mapId
            : '';
        if (widget.way == 1 && map.endsWith('0A')) {
          map = '${map.substring(0, map.length - 1)}B';
        }
        return Center(
          child: SizedBox(
            width: w,
            height: h,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: StopsPainter(
                      widget,
                      column,
                      watch.elapsedMilliseconds,
                      List.generate(
                        widget.busVehiclePositions.length,
                        (i) => _vehiclePositionAt(i, watch.elapsedMilliseconds),
                      ),
                    ),
                  ),
                ),
                if (widget.onStopTap != null && scale > 0)
                  Positioned(
                    left: 716 * scale,
                    width: 1144 * scale,
                    top: 0,
                    bottom: 0,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (event) {
                        final next =
                            (column - event.delta.dx / (1144 * scale / 6))
                                .clamp(
                                  0.0,
                                  math
                                      .max(0, widget.stops.length - 6)
                                      .toDouble(),
                                );
                        setState(() {
                          start = next;
                          target = next;
                        });
                      },
                      onTapUp: (event) {
                        final at =
                            (column +
                                    event.localPosition.dx / (1144 * scale / 6))
                                .floor();
                        if (at >= 0 && at < widget.stops.length) {
                          widget.onStopTap!(at);
                        }
                      },
                    ),
                  ),
                if (widget.showMap || widget.showSpeed)
                  Positioned(
                    left: 0,
                    top: 60 * scale,
                    width: 700 * scale,
                    height: 190 * scale,
                    child: routeNumberBadge(
                      routeLabel: routeLabel,
                      mapId: map,
                      routeId: widget.routeLabelOverride == null
                          ? widget.route.id
                          : '',
                      fit: BoxFit.fill,
                      fallbackFontSize: 150 * scale,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
  @override
  void dispose() {
    ticker.dispose();
    super.dispose();
  }
}

class StopsPainter extends CustomPainter {
  final StationDisplay data;
  final double column;
  final int millis;
  final List<double> busVehiclePositions;
  StopsPainter(
    this.data,
    this.column,
    this.millis, [
    this.busVehiclePositions = const [],
  ]);
  void text(
    Canvas c,
    String s,
    double x,
    double y,
    double font,
    Color color, {
    double? maxWidth,
    bool centered = false,
  }) {
    var p = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: font,
          color: color,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    if (maxWidth != null && p.width > maxWidth) {
      p = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            fontSize: font * maxWidth / p.width,
            color: color,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    p.paint(c, Offset(centered ? x - p.width / 2 : x, y - p.height));
  }

  // Station text uses a top coordinate, not a font-dependent bottom/baseline.
  // This keeps the first glyph entirely inside the clipping area on every platform.
  void stationGlyph(
    Canvas canvas,
    String value,
    double centerX,
    double top,
    double font,
    Color color,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontSize: font,
          height: 1,
          color: color,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, Offset(centerX - painter.width / 2, top));
  }

  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.width / 1920, size.height / 560);
    final light = data.theme == 2;
    final white = light ? const Color(0xff18202c) : Colors.white;
    final paint = Paint()
      ..color = light ? const Color(0xff267b9b) : const Color(0xff6aadbd);
    text(c, data.endpointLabelOverride ?? '終點站：', 10, 330, 60, white);
    text(
      c,
      data.endpointNameOverride ?? data.route.direction(data.way)['to'],
      310,
      330,
      60,
      white,
      maxWidth: 380,
    );
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final clockColor = light
        ? const Color(0xff14745a)
        : const Color(0xff3fab8b);
    if (data.showSpeed) {
      text(c, '目前車速', 10, 485, 58, clockColor);
      text(
        c,
        '${data.speedKmh?.round() ?? '--'} km/h',
        10,
        545,
        62,
        clockColor,
      );
    } else {
      text(
        c,
        '${now.year}年${two(now.month)}月${two(now.day)}日',
        10,
        505,
        60,
        clockColor,
      );
      if (data.showClock) {
        text(
          c,
          '${two(now.hour)}:${two(now.minute)}${data.seconds ? ':${two(now.second)}' : ''}',
          10,
          555,
          48,
          clockColor,
        );
      }
    }
    c.save();
    c.clipRect(const Rect.fromLTRB(716, 0, 1860, 560));
    const slot = 1144 / 6;
    final markers = <(double, int, String)>[];
    final lanes = <List<double>>[];
    if (data.showMap) {
      for (var i = 0; i < busVehiclePositions.length; i++) {
        final x = 716 + slot * (busVehiclePositions[i] - column + .5);
        if (x < 716 || x > 1860) continue;
        final labelX = x.clamp(755.0, 1821.0);
        var lane = lanes.indexWhere(
          (positions) =>
              positions.every((other) => (other - labelX).abs() >= 82),
        );
        if (lane < 0) {
          lane = lanes.length;
          lanes.add([]);
        }
        lanes[lane].add(labelX);
        markers.add((
          labelX,
          lane,
          data.busVehiclePlates.elementAtOrNull(i) ?? '',
        ));
      }
    }
    final headerHeight = data.busStopEtas.isEmpty ? 0.0 : 34.0;
    c.translate(0, headerHeight + 42.0 * lanes.length);
    c.drawRect(const Rect.fromLTWH(716, 27, 1144, 5), paint);
    for (
      int at = math.max(0, column.floor());
      at < math.min(data.stops.length, (column + 6).ceil());
      at++
    ) {
      final x = 716 + slot * (at - column + .5),
          color = at == data.index
              ? (data.theme == 1
                    ? const Color(0xffffb34d)
                    : const Color(0xffbd629d))
              : white;
      paint
        ..color = Colors.black
        ..style = PaintingStyle.fill;
      c.drawCircle(Offset(x, 29), 12.5, paint);
      paint
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      c.drawCircle(Offset(x, 29), 12.5, paint);
      paint.style = PaintingStyle.fill;
      final chars = data.stops[at]
          .replaceAll('(', '︵')
          .replaceAll(')', '︶')
          .replaceAll('（', '︵')
          .replaceAll('）', '︶')
          .replaceAll('-', '｜')
          .runes
          .map((r) => String.fromCharCode(r))
          .toList();
      const font = 42.0;
      final height = chars.length * font,
          cycle = height + font,
          offset = height > 504 ? (millis * .06) % cycle : 0.0;
      c.save();
      c.clipRect(Rect.fromLTRB(x - slot / 2, 46, x + slot / 2, 550));
      for (int j = 0; j < chars.length; j++) {
        stationGlyph(c, chars[j], x, 50 + j * font - offset, font, color);
        if (height > 504) {
          stationGlyph(
            c,
            chars[j],
            x,
            50 + j * font - offset + cycle,
            font,
            color,
          );
        }
      }
      c.restore();
    }
    for (final (x, lane, plate) in markers) {
      _drawBus(c, x, 8 - lane * 42 + math.sin(millis / 180) * 1.5, plate);
    }
    for (final entry in data.busStopEtas.entries) {
      final x = 716 + slot * (entry.key - column + .5);
      if (x >= 716 && x <= 1860) {
        text(
          c,
          entry.value,
          x,
          markers.isEmpty ? 2 : 2 - 42.0 * lanes.length - headerHeight,
          28,
          Colors.white,
          maxWidth: slot - 8,
          centered: true,
        );
      }
    }
    c.restore();
    c.restore();
  }

  void _drawBus(Canvas canvas, double x, double y, String plate) {
    if (plate.isNotEmpty) {
      final label = TextPainter(
        text: TextSpan(
          text: plate,
          style: const TextStyle(
            color: Color(0xfff5e886),
            fontSize: 13,
            fontWeight: FontWeight.w600,
            shadows: [Shadow(color: Colors.black, blurRadius: 2)],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: 78);
      label.paint(canvas, Offset(x - label.width / 2, y - 15 - label.height));
    }
    final body = Paint()..color = const Color(0xffffc247);
    final outline = Paint()
      ..color = const Color(0xff15232c)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final glass = Paint()..color = const Color(0xff164c66);
    final tire = Paint()..color = const Color(0xff111820);
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(x, y), width: 32, height: 18),
      const Radius.circular(5),
    );
    canvas.drawRRect(rect, body);
    canvas.drawRRect(rect, outline);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x - 10, y - 6, 12, 7),
        const Radius.circular(2),
      ),
      glass,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x + 4, y - 6, 7, 7),
        const Radius.circular(2),
      ),
      glass,
    );
    canvas.drawCircle(Offset(x - 9, y + 8), 3, tire);
    canvas.drawCircle(Offset(x + 9, y + 8), 3, tire);
  }

  @override
  bool shouldRepaint(covariant StopsPainter old) => true;
}
