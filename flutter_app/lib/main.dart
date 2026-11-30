import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import 'platform_bridge.dart';
import 'bell_model.dart';
import 'version.dart';
export 'platform_bridge.dart' show nativeBridge;

const appName = '公車報站&導乘';
const categories = ['一般數字路線', '小型路線', '捷運接駁路線', '其他'];
int categoryOf(String label) {
  if (label.startsWith('小') || label.startsWith('市民小巴')) return 1;
  if (label.startsWith('紅') || label.startsWith('藍') || label.startsWith('棕')) {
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
  Map<String, dynamic> direction(int way) =>
      Map<String, dynamic>.from(json['directions']['$way']);
  List<String> stations(int way) =>
      List<String>.from(direction(way)['stations']);
}

final assetCache = <String, Future<Uint8List?>>{};
final routeBadgeCache = <String, Future<Uint8List?>>{};
Future<Uint8List?> asset(String name) => assetCache.putIfAbsent(
  name,
  () => bridge.invokeMethod<Uint8List>('asset', name),
);

const routeNumberBadgeIds = [
  '11350',
  '11352',
  '11550',
  '11552',
  '12270',
  '12270B',
  '12270C',
  '1290',
  '14200',
  '14200B',
  '21060',
  '21060A',
  '21070',
  '21070A',
  '21070B',
  '21070C',
  '21080',
  '21082',
  '21090',
  '21092',
  '21140',
  '21210',
  '21210A',
  '21220',
  '21230',
  '21250',
  '21250A',
  '21260',
  '21280',
  '21360',
  '21360A',
  '2162',
  '2180',
  '2182',
  '2183',
  '22016A',
  '22016B',
  '22020A',
  '22020B',
  '22032A',
  '22032B',
  '22110C',
  '22110D',
  '2230A',
  '2230C',
  '2300',
  '23020',
  '23060',
  '23060B',
  '23150',
  '254',
  '2652A',
  '2659',
  '2659A',
  '2660',
  '2660A',
  '2660B',
  '2882',
  '3020A',
  '3020B',
  '3022',
  '3022A',
  '5290',
  '5500',
  '5510',
  '5510A',
  '5510D',
  '5510E',
  '6020B',
  '6020D',
  '7310',
  '8390',
];

List<String> routeBadgeAssetCandidates({
  required String routeLabel,
  required String mapId,
  required String routeId,
}) {
  final ids = <String>{};
  if (mapId.isNotEmpty) ids.add(mapId);
  if (routeId.isNotEmpty) ids.add(routeId);
  if (routeLabel.isNotEmpty) ids.add(routeLabel);

  final digits = RegExp(r'^\d+').firstMatch(routeLabel.trim())?.group(0) ?? '';
  if (digits.length >= 3) {
    final matches =
        routeNumberBadgeIds.where((id) => id.startsWith(digits)).toList()
          ..sort((a, b) {
            final length = a.length.compareTo(b.length);
            return length != 0 ? length : a.compareTo(b);
          });
    ids.addAll(matches);
  }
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
  if (label.startsWith('紅')) return const Color(0xffed302e);
  if (label.startsWith('藍')) return const Color(0xff1688e8);
  if (label.startsWith('棕')) return const Color(0xffa56b38);
  if (label.startsWith('綠')) return const Color(0xff2d9c58);
  if (label.startsWith('橘')) return const Color(0xffff941f);
  if (label.startsWith('黃')) return const Color(0xffffc928);
  return const Color(0xffff3030);
}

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
      if (image != null) {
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

Widget assetImage(String path, {BoxFit fit = BoxFit.contain}) =>
    FutureBuilder<Uint8List?>(
      future: asset(path),
      builder: (c, s) => s.data == null
          ? const SizedBox.shrink()
          : Image.memory(s.data!, fit: fit, gaplessPlayback: true),
    );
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
  List<dynamic> catalog = [];
  List<Map<String, dynamic>> gpsRoutes = [];
  Map<String, dynamic> gpsAudioIndex = {};
  Map<String, dynamic> recordings = {},
      lihaoRecordings = {},
      baoluRecordings = {},
      external = {},
      prefs = {};
  String? baoluAudioForStation(String station) {
    final exact = stationAudioEntry(baoluRecordings, station);
    if (exact is String) return exact;
    final target = normalizeStationName(station);
    if (target.isEmpty) return null;
    final matches = <String>[];
    for (final entry in baoluRecordings.entries) {
      final key = normalizeStationName(entry.key.toString());
      if (key.isNotEmpty && (key.contains(target) || target.contains(key))) {
        matches.add(entry.key.toString());
      }
    }
    return matches.length == 1
        ? baoluRecordings[matches.single] as String?
        : null;
  }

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
      mapCategory = 0,
      extChoice = 0,
      extWay = 0,
      bellState = 0;
  int dynamicAccent = 0xffd0bcff;
  final gpsRouteController = TextEditingController(text: '999');
  BusRoute? gpsDisplayRoute;
  List<String> gpsDisplayStops = [];
  int gpsDisplayWay = 0, gpsDisplayIndex = 0, gpsOutsideCount = 0;
  bool loading = true,
      active = false,
      playing = false,
      speaking = false,
      announcementInProgress = false,
      automatic = false,
      baoluArrivalPhase = false;
  bool gpsMode = false;
  bool gpsDetectMode = false;
  StreamSubscription<Position>? gpsPositionSubscription;
  String? gpsDetectLastStopKey;
  String gpsDetectStatus = '';
  double? gpsSpeedKmh;
  String gpsStatus = '尚未開始定位';
  String? gpsLastAnnouncedKey;
  String query = '', status = '', error = '';
  Timer? advance;
  int audioGeneration = 0;
  Uint8List? background;
  String companyPackageStatus = '尚未匯入資源包';
  BusRoute get route => routes[choice];
  List<String> get stops => route.stations(way);
  int integer(String key, int fallback) =>
      (prefs[key] as num?)?.toInt() ?? fallback;
  bool boolean(String key, bool fallback) => prefs[key] as bool? ?? fallback;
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
      catalog = jsonDecode(data['catalog']);
      recordings = jsonDecode(data['audio']);
      lihaoRecordings = jsonDecode(
        await rootBundle.loadString('assets/phone/audio.json'),
      );
      final gpsData = jsonDecode(
        await rootBundle.loadString('assets/phone/gps_stops.json'),
      ) as Map<String, dynamic>;
      gpsRoutes = List<Map<String, dynamic>>.from(gpsData['routes']);
      gpsAudioIndex = Map<String, dynamic>.from(gpsData['audio']);
      baoluRecordings = jsonDecode(
        await rootBundle.loadString('assets/phone/baolu_audio.json'),
      );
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
    setState(() {
      gpsDisplayRoute = displayRoute;
      gpsDisplayWay = bestWay;
      gpsDisplayStops = stations.map((s) => s['name'].toString()).toList();
      gpsDisplayIndex = bestIndex;
      gpsStatus = '$rangeStatus：${bestStop!['name']} · 約 $distance 公尺';
    });
    if (key != gpsLastAnnouncedKey && !speaking) {
      gpsLastAnnouncedKey = key;
      unawaited(announceGpsStop(bestRoute, bestStop));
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
    final cosLatitude = math.cos(latitude * math.pi / 180);
    var closestIndex = -1;
    var closestDistance = double.infinity;
    final startIndex = index.clamp(0, officialStops.length - 1);
    for (var i = startIndex; i < officialStops.length; i++) {
      final stop = Map<String, dynamic>.from(officialStops[i] as Map);
      final lat = (stop['lat'] as num?)?.toDouble();
      final lon = (stop['lon'] as num?)?.toDouble();
      if (lat == null || lon == null) continue;
      final north = (lat - latitude) * 111320;
      final east = (lon - longitude) * 111320 * cosLatitude;
      final distance = math.sqrt(north * north + east * east);
      if (distance < closestDistance) {
        closestDistance = distance;
        closestIndex = i;
      }
    }
    if (closestIndex < 0 || closestDistance > 100) {
      if (gpsDetectStatus.isNotEmpty && mounted) {
        setState(() => gpsDetectStatus = 'GPS 偵測中 · 等待 100 公尺內站牌');
      }
      return;
    }
    final stop = Map<String, dynamic>.from(officialStops[closestIndex] as Map);
    final stopName = stop['name']?.toString() ?? stops[closestIndex];
    final key = '${route.id}/$way/${stop['stopId'] ?? stopName}';
    if (mounted) {
      setState(
        () => gpsDetectStatus = '$stopName · 約 ${closestDistance.round()} 公尺',
      );
    }
    if (key == gpsDetectLastStopKey || speaking) return;
    gpsDetectLastStopKey = key;
    setState(() {
      index = closestIndex.clamp(0, stops.length - 1);
      status = '';
      baoluArrivalPhase = false;
    });
    unawaited(publish());
    if (_hasAudioForStation(stops[index])) {
      unawaited(announce());
    } else if (mounted) {
      setState(() => status = '此站尚缺錄音，僅更新站名');
    }
  }

  bool _hasAudioForStation(String station) {
    final packaged = stationAudioEntry(recordings, station);
    if (packaged is Map &&
        packaged.values.any((value) => value is String && value.isNotEmpty)) {
      return true;
    }
    if (packaged is String && packaged.isNotEmpty) return true;
    final lihaoPath = stationAudioEntry(lihaoRecordings, station);
    if (lihaoPath is String && lihaoPath.isNotEmpty) return true;
    final baoluPath = baoluAudioForStation(station);
    return baoluPath != null && baoluPath.isNotEmpty;
  }

  Future<void> togglePlaybackGpsDetection(BuildContext context) async {
    if (gpsDetectMode) {
      await stopPlaybackGpsDetection();
      return;
    }
    gpsDetectLastStopKey = null;
    if (mounted) {
      setState(() {
        advance?.cancel();
        automatic = false;
        baoluArrivalPhase = false;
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
      if (mounted) setState(() => gpsDetectStatus = 'GPS 偵測中 · 等待 100 公尺內站牌');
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
    await gpsPositionSubscription?.cancel();
    gpsPositionSubscription = null;
    if (usesAndroid) {
      await bridge.invokeMethod('stopGpsTracking');
    }
    gpsDetectLastStopKey = null;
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
  ) async {
    final company = foundRoute['company'].toString();
    final station = foundStop['name'].toString();
    final companyIndex = Map<String, dynamic>.from(
      (gpsAudioIndex[company] as Map?) ?? const {},
    );
    final stationLanguages = stationAudioEntry(companyIndex, station);
    Uint8List? localCompanyAudio;
    if (stationLanguages is Map && stationLanguages['zh'] is String) {
      final source = stationLanguages['zh'] as String;
      final parts = source.split('/');
      final bundled = parts.length == 3 && parts.first == 'stations'
          ? 'audio/${parts[1]}_${parts[2]}'
          : 'audio/$source';
      localCompanyAudio = await bridge.invokeMethod<Uint8List>(
        'companyAssetForCompany',
        {'company': company, 'path': bundled},
      );
    }
    String? bundledPath;
    if (localCompanyAudio == null) {
      final baoluPath = baoluAudioForStation(station);
      final lihaoPath = stationAudioEntry(lihaoRecordings, station) as String?;
      final primaryPath = integer('audioBrand', 0) == 1
          ? (baoluPath == null ? null : 'phone/baolu_stations/$baoluPath')
          : (lihaoPath == null ? null : 'phone/audio/$lihaoPath');
      final fallbackPath = integer('audioBrand', 0) == 1
          ? (lihaoPath == null ? null : 'phone/audio/$lihaoPath')
          : (baoluPath == null ? null : 'phone/baolu_stations/$baoluPath');
      if (primaryPath != null && await asset(primaryPath) != null) {
        bundledPath = primaryPath;
      } else if (fallbackPath != null && await asset(fallbackPath) != null) {
        bundledPath = fallbackPath;
      }
    }
    if (localCompanyAudio == null && bundledPath == null) {
      if (mounted) setState(() => gpsStatus = '$station · 沒有音檔，僅顯示站名');
      return;
    }
    final useBaoluPrompt =
        integer('audioBrand', 0) == 1 &&
        (localCompanyAudio != null ||
            bundledPath?.startsWith('phone/baolu_stations/') == true);
    final useLihaoPrompt =
        integer('audioBrand', 0) == 0 &&
        (localCompanyAudio != null ||
            bundledPath?.startsWith('phone/audio/') == true);
    if (useBaoluPrompt) {
      await playFile('phone/baolu/approaching.mp3');
    } else if (useLihaoPrompt) {
      await playFile('phone/lihao_prompts/approaching.wav');
    }
    if (localCompanyAudio != null && stationLanguages is Map) {
      final source = stationLanguages['zh'] as String;
      final parts = source.split('/');
      final bundled = parts.length == 3 && parts.first == 'stations'
          ? 'audio/${parts[1]}_${parts[2]}'
          : 'audio/$source';
      await playCompanyPath(company, bundled);
    } else if (bundledPath != null) {
      await playFile(bundledPath);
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
      gpsDisplayRoute = null;
      gpsDisplayStops = [];
      gpsStatus = '正在取得定位…';
    });
    try {
      await bridge.invokeMethod<bool>('startGpsTracking');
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
    await bridge.invokeMethod('stopGpsTracking');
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
    const choices = {
      'danan': '大南',
      'dayou': '大有',
      'dadu': '大都會',
      'dongnan': '東南',
    };
    await showDialog<void>(
      context: c,
      builder: (d) => AlertDialog(
        title: const Text('選擇客運公司資源'),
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
            child: const Text('取消'),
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
    advance?.cancel();
    automatic = false;
    baoluArrivalPhase = false;
    audioGeneration++;
    await bridge.invokeMethod('stop');
    if (gpsMode) {
      await bridge.invokeMethod('stopGpsTracking');
      gpsMode = false;
    }
    if (mounted) setState(() => speaking = false);
  }

  Future<void> playFile(String path) async {
    if (speaking) return;
    final generation = ++audioGeneration;
    setState(() => speaking = true);
    try {
      final ok = await bridge.invokeMethod<bool>('play', path);
      if (ok == false && mounted) setState(() => status = '音檔無法播放，繼續運作');
    } on PlatformException {
      if (mounted) setState(() => status = '音檔無法播放，繼續運作');
    } finally {
      if (mounted && generation == audioGeneration) {
        setState(() => speaking = false);
      }
    }
  }

  Future<bool> announce() async {
    if (announcementInProgress) return false;
    announcementInProgress = true;
    try {
      final baolu = integer('audioBrand', 0) == 1;
      final station = stops[index];
      final packaged = stationAudioEntry(recordings, station);
      final audioPaths = <String>[];
      if (packaged is Map) {
        // Both recording brands use the order requested for every station.
        final order = const ['zh', 'tw', 'hk', 'en'];
        for (final language in order) {
          final path = packaged[language];
          if (path is String && path.isNotEmpty) {
            final bundled =
                'phone/company_resources/${(prefs['companyPackage'] as String?) ?? 'danan'}/audio/$path';
            if (await asset(bundled) != null) audioPaths.add(bundled);
          }
        }
      }
      if (audioPaths.isEmpty) {
        final lihao =
            stationAudioEntry(lihaoRecordings, station) as String? ??
            (packaged is String ? packaged : null);
        final baoluPath = baoluAudioForStation(station);
        final primary = baolu ? baoluPath : lihao;
        final fallback = baolu ? lihao : baoluPath;
        final primaryAsset = primary == null
            ? null
            : baolu
            ? 'phone/baolu_stations/$primary'
            : 'phone/audio/$primary';
        final fallbackAsset = fallback == null
            ? null
            : baolu
            ? 'phone/audio/$fallback'
            : 'phone/baolu_stations/$fallback';
        if (primaryAsset != null && await asset(primaryAsset) != null) {
          audioPaths.add(primaryAsset);
        } else if (fallbackAsset != null &&
            await asset(fallbackAsset) != null) {
          audioPaths.add(fallbackAsset);
          if (mounted) {
            setState(() => status = baolu ? '寶錄缺檔，改播立皓音檔' : '立皓缺檔，改播寶錄音檔');
          }
        }
      }
      if (audioPaths.isEmpty) {
        if (mounted) setState(() => status = '此站尚缺錄音，僅顯示站名');
      } else if (audioPaths.isNotEmpty) {
        // 每站固定播兩段：下一站 + 四語；即將抵達 + 四語。
        if (baolu) {
          await playFile(
            baoluArrivalPhase
                ? 'phone/baolu/approaching.mp3'
                : 'phone/baolu/next.mp3',
          );
        } else {
          final voice = lihaoVoiceForRoute(route.id);
          await playFile(
            baoluArrivalPhase
                ? 'phone/lihao_prompts/approaching.wav'
                : voice == null
                ? 'phone/lihao_prompts/voice13-next.wav'
                : 'phone/lihao_prompts/voice$voice-next.wav',
          );
        }
      }
      for (final path in audioPaths) {
        await playFile(path);
      }
      if (mounted && automatic) {
        if (!baoluArrivalPhase) {
          setState(() => baoluArrivalPhase = true);
          advance?.cancel();
          advance = Timer(
            Duration(seconds: integer('autoDelaySeconds', 1)),
            () => announce(),
          );
        } else if (index >= stops.length - 1) {
          setState(() => automatic = false);
          baoluArrivalPhase = false;
          if (baolu) {
            advance?.cancel();
            advance = Timer(
              const Duration(seconds: 10),
              () => playFile('phone/baolu/end-route.mp3'),
            );
          }
        } else {
          baoluArrivalPhase = false;
          advance?.cancel();
          advance = Timer(
            Duration(seconds: integer('autoDelaySeconds', 1)),
            () => move(1),
          );
        }
      }
      return audioPaths.isNotEmpty;
    } finally {
      announcementInProgress = false;
    }
  }

  Future<void> move(int delta) async {
    if (speaking || announcementInProgress) return;
    setState(() {
      index = (index + delta).clamp(0, stops.length - 1);
      bellState = 0;
      status = '';
      baoluArrivalPhase = false;
    });
    await bridge.invokeMethod('bellState', 0);
    await publish();
    if (delta > 0) {
      await announce();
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
    // 開啟路線時播放所選音檔品牌的提示語。
    final packagedWelcome = route.json['welcomeAudio'] as String?;
    if (packagedWelcome != null && packagedWelcome.isNotEmpty) {
      final company = (prefs['companyPackage'] as String?) ?? 'danan';
      await playFile('phone/company_resources/$company/audio/$packagedWelcome');
    } else if (integer('audioBrand', 0) == 1) {
      await playFile('phone/baolu/travel-safe.mp3');
    } else {
      // 立皓每個 voice 資料夾的 voc001 對應各路線；目前路線表的索引如下。
      final voice = lihaoVoiceForRoute(route.id);
      await playFile(
        voice == null
            ? 'phone/audio/lihao-welcome.wav'
            : 'phone/lihao_welcome/voice$voice.wav',
      );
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
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW')],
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
                                maps(context),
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
                      destinations: const [
                        NavigationDestination(
                          icon: Icon(Icons.play_circle_outline),
                          label: '播放',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.map_outlined),
                          label: '路線圖',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.tune),
                          label: '設備',
                        ),
                        NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          label: '設定',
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
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$appName  $appVersion',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(c).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 6),
              Text(title, style: Theme.of(c).textTheme.headlineLarge),
              const SizedBox(height: 4),
              Text(description, style: Theme.of(c).textTheme.bodyMedium),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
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
          '播放',
          '選擇路線與方向',
          trailing: SizedBox(
            width: 108,
            height: 66,
            child: routeNumberBadge(
              routeLabel: route.label,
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
                  '分類',
                  category,
                  List.generate(
                    4,
                    (i) =>
                        DropdownMenuItem(value: i, child: Text(categories[i])),
                  ),
                  (v) {
                    if (v == null) return;
                    setState(() {
                      category = v;
                      choice = routes.indexWhere(
                        (r) => categoryOf(r.label) == v,
                      );
                      way = 0;
                    });
                  },
                ),
                dropdown<int>(
                  '路線',
                  choice,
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
                  label: const Text('搜尋路線'),
                ),
                dropdown<int>(
                  '方向',
                  way,
                  List.generate(
                    2,
                    (i) => DropdownMenuItem(
                      value: i,
                      child: Text(
                        '${i == 0 ? '去程' : '返程'} · 往 ${route.direction(i)['to']}',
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
                  Text('GPS 自動報站', style: Theme.of(c).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  TextField(
                    controller: gpsRouteController,
                    keyboardType: TextInputType.text,
                    decoration: const InputDecoration(
                      labelText: '路線編號',
                      helperText: '預設 999，僅供顯示；站牌依 GPS 定位自動搜尋',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('優先偵測 100 公尺內站牌；範圍內沒有時，自動搜尋最近站牌並播報。有音檔才播報。'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () => startGps(c),
                    icon: const Icon(Icons.my_location),
                    label: const Text('開始 GPS 報站'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: stops.isEmpty ? null : start,
          child: const Text('確認'),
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
          title: const Text('搜尋路線'),
          content: SizedBox(
            width: 440,
            height: 340,
            child: Column(
              children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '輸入路線名稱',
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
              child: const Text('取消'),
            ),
          ],
        ),
      ),
    );
  }

  int catalogCategory(Map item) {
    final match = routes.where((r) => r.mapId == item['id']);
    return categoryOf(match.isNotEmpty ? match.first.label : item['label']);
  }

  Widget maps(BuildContext c) {
    final items = catalog
        .where(
          (e) =>
              catalogCategory(e) == mapCategory &&
              '${e['label']} ${e['id']}'.toLowerCase().contains(
                query.toLowerCase(),
              ),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header(c, '路線圖', '分類搜尋與查看路線圖'),
          Row(
            children: [
              Expanded(
                child: dropdown<int>(
                  '類別',
                  mapCategory,
                  List.generate(
                    4,
                    (i) =>
                        DropdownMenuItem(value: i, child: Text(categories[i])),
                  ),
                  (v) {
                    if (v != null) setState(() => mapCategory = v);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: '搜尋路線或檔案編號',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (s) => setState(() => query = s),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, i) => const Divider(height: 1),
              itemBuilder: (c, i) => ListTile(
                title: Text(items[i]['label']),
                subtitle: Text(items[i]['id']),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => viewMap(c, 'phone/catalog/${items[i]['file']}'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> viewMap(BuildContext c, String path) async {
    await showDialog<void>(
      context: c,
      useSafeArea: false,
      builder: (d) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Positioned.fill(
              child: InteractiveViewer(
                minScale: .5,
                maxScale: 8,
                child: Center(child: assetImage(path)),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: IconButton.filledTonal(
                  onPressed: () => Navigator.pop(d),
                  icon: const Icon(Icons.close),
                ),
              ),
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
      header(c, '設備', '下車鈴與對外廣播'),
      Card(
        child: ListTile(
          title: const Text('下車鈴'),
          subtitle: const Text('一般下車鈴與卡農下車鈴'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => bells(c),
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('對外廣播', style: Theme.of(c).textTheme.titleLarge),
              dropdown<int>(
                '廣播路線',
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
                '廣播方向',
                extWay,
                List.generate(
                  2,
                  (i) => DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${i == 0 ? '去程' : '返程'} · 往 ${routes[extChoice].direction(i)['to']}',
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
                child: const Text('對外廣播'),
              ),
            ],
          ),
        ),
      ),
    ],
  );
  Future<void> bells(BuildContext c) async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    if (!c.mounted) return;
    await Navigator.of(c).push(
      MaterialPageRoute<void>(
        builder: (page) => StatefulBuilder(
          builder: (c, update) => Scaffold(
            appBar: AppBar(
              title: const Text('下車鈴'),
              actions: [
                TextButton(
                  onPressed: () {
                    bellState = 0;
                    bridge.invokeMethod('bellState', 0);
                    update(() {});
                  },
                  child: const Text('重設'),
                ),
              ],
            ),
            body: LayoutBuilder(
              builder: (c, size) {
                final children = List.generate(
                  3,
                  (kind) => Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: kind == 0 || speaking
                                ? null
                                : () async {
                                    if (speaking) return;
                                    bellState = kind;
                                    await bridge.invokeMethod(
                                      'bellState',
                                      kind,
                                    );
                                    update(() {});
                                    await playFile(
                                      'phone/bells/${kind == 1 ? 'normal' : 'canon'}.m4a',
                                    );
                                    if (c.mounted) update(() {});
                                  },
                            child: Semantics(
                              label: ['下車鈴指示器', '按下一般下車鈴', '按下卡農下車鈴'][kind],
                              button: kind != 0,
                              child: usesAndroid
                                  ? AndroidView(
                                      viewType: 'bus/hardware',
                                      creationParams: {'kind': kind},
                                      creationParamsCodec:
                                          const StandardMessageCodec(),
                                    )
                                  : CustomPaint(
                                      painter: BellModel(kind, bellState),
                                      child: const SizedBox.expand(),
                                    ),
                            ),
                          ),
                        ),
                        Text(['下車鈴指示器', '一般下車鈴', '卡農下車鈴'][kind]),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                );
                return Row(children: children);
              },
            ),
          ),
        ),
      ),
    );
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  Future<void> numberDialog(BuildContext c, {bool begin = false}) async {
    final input = TextEditingController(
      text: '${integer('autoDelaySeconds', 1)}',
    );
    String? problem;
    await showDialog<void>(
      context: c,
      builder: (d) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(begin ? '自動播報設定' : '自動播放間隔'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('每站音檔播放完畢後，等待幾秒再切換下一站？'),
              TextField(
                controller: input,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  suffixText: '秒',
                  errorText: problem,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('取消'),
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
                  // 自動播報開始時先播放旅途提示，完成後立即接第一站。
                  if (integer('audioBrand', 0) == 1) {
                    await playFile('phone/baolu/travel-safe.mp3');
                  }
                  await announce();
                }
              },
              child: const Text('確認'),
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

  Widget settings(BuildContext c) {
    final titles = ['播放顯示', '音檔與自動播放', '應用程式外觀'];
    final hints = ['時鐘、秒數與播放畫面主題', '站名音檔與自動播放間隔', '主題、強調色與背景照片'];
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
      for (var i = 0; i < 3; i++) {
        final value = i;
        items.add(
          setting(titles[i], hints[i], () => setState(() => section = value)),
        );
      }
    }
    if (section == 0) {
      items.addAll([
        SwitchListTile(
          title: const Text('播放時顯示時鐘'),
          value: boolean('showClock', true),
          onChanged: (v) => save('showClock', v),
        ),
        SwitchListTile(
          title: const Text('時鐘顯示秒數'),
          value: boolean('showSeconds', true),
          onChanged: boolean('showClock', true)
              ? (v) => save('showSeconds', v)
              : null,
        ),
        setting(
          '播放畫面主題',
          ['原版黑底', '深藍', '明亮'][integer('playbackTheme', 0)],
          () => pick(c, '播放畫面主題', 'playbackTheme', ['原版黑底', '深藍', '明亮']),
        ),
      ]);
    }
    if (section == 1) {
      items.addAll([
        setting(
          '客運公司資源',
          const {
                'danan': '大南',
                'dayou': '大有',
                'dadu': '大都會',
                'dongnan': '東南',
              }[(prefs['companyPackage'] as String?) ?? 'danan'] ??
              '大南',
          () => chooseCompany(c),
        ),
        setting('內建資源', '已包含四家業者路線與站名音檔，安裝後即可使用', () {}),
        setting(
          '站名音檔廠牌',
          '立皓',
          () => pick(c, '站名音檔廠牌', 'audioBrand', ['立皓', '寶錄']),
        ),
        setting(
          '自動播放間隔',
          '${integer('autoDelaySeconds', 1)} 秒',
          () => numberDialog(c),
        ),
      ]);
    }
    if (section == 2) {
      items.addAll([
        setting(
          '應用程式主題',
          ['經典深色', '明亮', '深藍'][integer('appTheme', 0)],
          () => pick(c, '應用程式主題', 'appTheme', ['經典深色', '明亮', '深藍']),
        ),
        setting(
          '強調色',
          ['天空藍', '紫色', '綠色', '橙色', '紅色', '跟隨系統'][integer(
            'appAccent',
            0,
          ).clamp(0, 5)],
          () => pick(c, '強調色', 'appAccent', [
            '天空藍',
            '紫色',
            '綠色',
            '橙色',
            '紅色',
            '跟隨系統',
          ]),
        ),
        setting('跟隨系統', 'Android 12 以上使用系統動態強調色', () => save('appAccent', 5)),
        setting('背景照片', background == null ? '尚未設定' : '已使用自訂照片', () async {
          Uint8List? bytes;
          try {
            bytes = await bridge.invokeMethod<Uint8List>('pickBackground');
          } on PlatformException catch (e) {
            if (c.mounted) {
              ScaffoldMessenger.of(c)
                  .showSnackBar(SnackBar(content: Text(e.message ?? '圖片無法匯入')));
            }
            return;
          }
          if (bytes != null) {
            setState(() => background = bytes);
            save('customBackground', true);
          }
        }),
        setting('清除背景照片', '', () {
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
          section < 0 ? '設定' : titles[section],
          section < 0 ? '調整播放與應用程式偏好' : hints[section],
          trailing: section < 0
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
                            index: displayIndex,
                            route: displayRoute!,
                            way: displayWay,
                            theme: theme,
                            showClock: boolean('showClock', true),
                            seconds: boolean('showSeconds', true),
                            showMap: !gpsMode,
                            showSpeed: gpsMode || gpsDetectMode,
                            speedKmh: gpsSpeedKmh,
                            routeLabelOverride: gpsMode
                                ? gpsRouteController.text.trim()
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
                                      ('停止定位報站', () => leavePlayback()),
                                    ]
                                  : <(String, VoidCallback?)>[
                                      (
                                        '上一站',
                                        !speaking && !automatic && index > 0
                                            ? () => move(-1)
                                            : null,
                                      ),
                                      (
                                        '下一站',
                                        !speaking &&
                                                !automatic &&
                                                index < stops.length - 1
                                            ? () => move(1)
                                            : null,
                                      ),
                                      (
                                        automatic ? '停止' : '自動播報',
                                        automatic
                                            ? () => stop()
                                            : speaking
                                            ? null
                                            : () =>
                                                  numberDialog(c, begin: true),
                                      ),
                                      (
                                        gpsDetectMode ? '停止GPS' : 'GPS偵測',
                                        speaking && !gpsDetectMode
                                            ? null
                                            : () =>
                                                  togglePlaybackGpsDetection(c),
                                      ),
                                      (
                                        '選擇路線',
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
    WidgetsBinding.instance.removeObserver(this);
    advance?.cancel();
    if (gpsMode) unawaited(bridge.invokeMethod('stopGpsTracking'));
    unawaited(gpsPositionSubscription?.cancel());
    if (gpsDetectMode && usesAndroid) {
      unawaited(bridge.invokeMethod('stopGpsTracking'));
    }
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
  const StationDisplay({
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
    final t = ((watch.elapsedMilliseconds - changed) / 320).clamp(0.0, 1.0);
    return start + (target - start) * Curves.easeInOut.transform(t);
  }

  @override
  void didUpdateWidget(StationDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      start = column;
      target = math
          .max(0, math.min(widget.index - 2, widget.stops.length - 6))
          .toDouble();
      changed = watch.elapsedMilliseconds;
    }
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
        final routeLabel = widget.routeLabelOverride?.isNotEmpty == true
            ? widget.routeLabelOverride!
            : widget.route.label;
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
                    ),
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
  StopsPainter(this.data, this.column, this.millis);
  void text(
    Canvas c,
    String s,
    double x,
    double y,
    double font,
    Color color, {
    double? maxWidth,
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
    p.paint(c, Offset(x, y - p.height));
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
    text(c, '終點站：', 10, 330, 60, white);
    text(
      c,
      data.route.direction(data.way)['to'],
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
      text(c, '目前車速', 10, 505, 46, clockColor);
      text(
        c,
        '${data.speedKmh?.round() ?? '--'} km/h',
        10,
        555,
        48,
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
    c.drawRect(const Rect.fromLTWH(716, 27, 1144, 5), paint);
    const slot = 1144 / 6;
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
    c.restore();
    c.restore();
  }

  @override
  bool shouldRepaint(covariant StopsPainter old) => true;
}
