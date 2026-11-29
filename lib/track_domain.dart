import 'dart:convert';
import 'dart:math' as math;

import 'package:equatable/equatable.dart';

class TrackPoint extends Equatable {
  const TrackPoint(this.latitude, this.longitude, this.at, this.accuracy);

  final double latitude;
  final double longitude;
  final DateTime at;
  final double accuracy;

  bool get valid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180 &&
      accuracy >= 0 &&
      accuracy < 100;

  Map<String, Object> toJson() => {
    'lat': latitude,
    'lon': longitude,
    'at': at.toUtc().toIso8601String(),
    'accuracy': accuracy,
  };

  factory TrackPoint.fromJson(Map<String, Object?> json) => TrackPoint(
    (json['lat'] as num).toDouble(),
    (json['lon'] as num).toDouble(),
    DateTime.parse(json['at']! as String).toLocal(),
    (json['accuracy'] as num?)?.toDouble() ?? 10,
  );

  @override
  List<Object?> get props => [latitude, longitude, at, accuracy];
}

class NearbyDevice extends Equatable {
  const NearbyDevice({
    required this.id,
    required this.name,
    required this.rssi,
    this.lastSeenAt,
  });

  final String id;
  final String name;
  final int rssi;
  final DateTime? lastSeenAt;

  bool get hasName => name.trim().isNotEmpty;

  String get displayName => hasName ? name.trim() : 'Dispositivo sin nombre';

  String get proximity => proximityForRssi(rssi);

  @override
  List<Object?> get props => [id, name, rssi, lastSeenAt];
}

class MotionSensorEvent extends Equatable {
  const MotionSensorEvent({
    required this.kind,
    required this.description,
    required this.magnitude,
    required this.recordedAt,
  });

  final String kind; // 'motion_start' | 'motion_stop' | 'orientation_turn'
  final String description;
  final double magnitude;
  final DateTime recordedAt;

  Map<String, Object?> toJson() => {
    'kind': kind,
    'description': description,
    'magnitude': magnitude,
    'recorded_at': recordedAt.toUtc().toIso8601String(),
  };

  factory MotionSensorEvent.fromJson(Map<String, Object?> json) =>
      MotionSensorEvent(
        kind: (json['kind'] as String?) ?? 'motion',
        description: (json['description'] as String?) ?? '',
        magnitude: (json['magnitude'] as num?)?.toDouble() ?? 0,
        recordedAt: DateTime.parse(json['recorded_at']! as String).toLocal(),
      );

  @override
  List<Object?> get props => [kind, description, magnitude, recordedAt];
}

class BleDetectionLog extends Equatable {
  const BleDetectionLog({
    required this.deviceId,
    required this.deviceName,
    required this.rssi,
    required this.proximity,
    required this.detectedAt,
    this.latitude,
    this.longitude,
  });

  final String deviceId;
  final String deviceName;
  final int rssi;
  final String proximity;
  final DateTime detectedAt;
  final double? latitude;
  final double? longitude;

  Map<String, Object?> toJson() => {
    'device_id': deviceId,
    'device_name': deviceName,
    'rssi': rssi,
    'proximity': proximity,
    'detected_at': detectedAt.toUtc().toIso8601String(),
    'lat': latitude,
    'lon': longitude,
  };

  factory BleDetectionLog.fromJson(Map<String, Object?> json) =>
      BleDetectionLog(
        deviceId: (json['device_id'] as String?) ?? '',
        deviceName:
            (json['device_name'] as String?) ?? 'Dispositivo sin nombre',
        rssi: (json['rssi'] as num?)?.toInt() ?? -90,
        proximity: (json['proximity'] as String?) ?? 'Lejos',
        detectedAt: DateTime.parse(json['detected_at']! as String).toLocal(),
        latitude: (json['lat'] as num?)?.toDouble(),
        longitude: (json['lon'] as num?)?.toDouble(),
      );

  @override
  List<Object?> get props => [
    deviceId,
    deviceName,
    rssi,
    proximity,
    detectedAt,
    latitude,
    longitude,
  ];
}

class SavedTrackRecord extends Equatable {
  const SavedTrackRecord({
    this.id,
    required this.startedAt,
    required this.endedAt,
    required this.distanceMeters,
    required this.averageSpeedKmh,
    required this.maxSpeedKmh,
    required this.points,
    this.motionEvents = const [],
    this.bleDetections = const [],
  });

  final int? id;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceMeters;
  final double averageSpeedKmh;
  final double maxSpeedKmh;
  final List<TrackPoint> points;
  final List<MotionSensorEvent> motionEvents;
  final List<BleDetectionLog> bleDetections;

  Duration get duration {
    final diff = endedAt.difference(startedAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  Map<String, Object?> toMap() => {
    if (id != null) 'id': id,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt.toUtc().toIso8601String(),
    'duration_s': duration.inSeconds,
    'distance_m': distanceMeters,
    'avg_speed_kmh': averageSpeedKmh,
    'max_speed_kmh': maxSpeedKmh,
    'points_json': jsonEncode(points.map((p) => p.toJson()).toList()),
    'motion_events_json': jsonEncode(
      motionEvents.map((e) => e.toJson()).toList(),
    ),
    'ble_detections_json': jsonEncode(
      bleDetections.map((d) => d.toJson()).toList(),
    ),
  };

  factory SavedTrackRecord.fromMap(Map<String, Object?> row) {
    List<T> decodeList<T>(
      String? raw,
      T Function(Map<String, Object?>) parser,
    ) {
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => parser(m.map((k, v) => MapEntry(k.toString(), v))))
          .toList(growable: false);
    }

    final started = DateTime.parse(row['started_at']! as String).toLocal();
    final ended = DateTime.parse(row['ended_at']! as String).toLocal();
    final distance = (row['distance_m'] as num?)?.toDouble() ?? 0;
    final durSec = ended.difference(started).inSeconds;
    final fallbackAvg = durSec > 0 && distance > 0
        ? (distance / durSec) * 3.6
        : 0.0;

    return SavedTrackRecord(
      id: (row['id'] as num?)?.toInt(),
      startedAt: started,
      endedAt: ended,
      distanceMeters: distance,
      averageSpeedKmh:
          (row['avg_speed_kmh'] as num?)?.toDouble() ?? fallbackAvg,
      maxSpeedKmh: (row['max_speed_kmh'] as num?)?.toDouble() ?? fallbackAvg,
      points: decodeList(row['points_json'] as String?, TrackPoint.fromJson),
      motionEvents: decodeList(
        row['motion_events_json'] as String?,
        MotionSensorEvent.fromJson,
      ),
      bleDetections: decodeList(
        row['ble_detections_json'] as String?,
        BleDetectionLog.fromJson,
      ),
    );
  }

  @override
  List<Object?> get props => [
    id,
    startedAt,
    endedAt,
    distanceMeters,
    averageSpeedKmh,
    maxSpeedKmh,
    points,
    motionEvents,
    bleDetections,
  ];
}

double haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const radius = 6371000.0;
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return radius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

double _rad(double value) => value * math.pi / 180;

double segmentSpeedKmh(TrackPoint previous, TrackPoint current) {
  final millis = current.at.difference(previous.at).inMilliseconds;
  if (millis <= 0) return 0;
  final meters = haversineMeters(
    previous.latitude,
    previous.longitude,
    current.latitude,
    current.longitude,
  );
  final metersPerSecond = meters / (millis / 1000.0);
  return metersPerSecond * 3.6;
}

double averageSpeedKmh(double distanceMeters, Duration elapsed) {
  final seconds = elapsed.inMilliseconds / 1000.0;
  if (seconds <= 0 || distanceMeters <= 0) return 0;
  return (distanceMeters / seconds) * 3.6;
}

bool motionDetected(double x, double y, double z, {double threshold = 1.2}) =>
    math.sqrt(x * x + y * y + z * z) > threshold;

/// Filtro pasa-altas de primer orden para estimar aceleración lineal sin gravedad
/// a partir del acelerómetro crudo (`TYPE_ACCELEROMETER`) en equipos sin giroscopio.
class LinearAccelerationFilter {
  LinearAccelerationFilter({this.alpha = 0.8});

  final double alpha;
  double _gx = 0;
  double _gy = 0;
  double _gz = 0;
  bool _initialized = false;

  (double, double, double) filter(double x, double y, double z) {
    if (!_initialized) {
      _gx = x;
      _gy = y;
      _gz = z;
      _initialized = true;
      return (0, 0, 0);
    }
    _gx = alpha * _gx + (1 - alpha) * x;
    _gy = alpha * _gy + (1 - alpha) * y;
    _gz = alpha * _gz + (1 - alpha) * z;
    return (x - _gx, y - _gy, z - _gz);
  }
}

bool significantRotation(
  double x,
  double y,
  double z, {
  double thresholdRadPerSec = 1.5,
}) => math.sqrt(x * x + y * y + z * z) > thresholdRadPerSec;

const double weakGpsAccuracyThresholdMeters = 35;
const double maxRouteGpsAccuracyMeters = 50;

String proximityForRssi(int rssi) => rssi >= -55
    ? 'Muy cerca'
    : rssi >= -68
    ? 'Cerca'
    : rssi >= -82
    ? 'Distancia intermedia'
    : 'Lejos';

List<TrackPoint> filterTrackPoints(
  Iterable<TrackPoint> points, {
  double maxAccuracyMeters = maxRouteGpsAccuracyMeters,
  double maxJumpMeters = 1000,
  double maxPlausibleSpeedKmh = 200,
}) {
  final accepted = <TrackPoint>[];
  for (final point in points) {
    if (!point.valid || point.accuracy > maxAccuracyMeters) continue;
    if (accepted.isNotEmpty) {
      final dist = haversineMeters(
        accepted.last.latitude,
        accepted.last.longitude,
        point.latitude,
        point.longitude,
      );
      if (dist > maxJumpMeters) continue;
      final dtMs = point.at.difference(accepted.last.at).inMilliseconds;
      if (dtMs > 0) {
        final kmh = (dist / (dtMs / 1000.0)) * 3.6;
        if (kmh > maxPlausibleSpeedKmh) continue;
      }
    }
    accepted.add(point);
  }
  return List.unmodifiable(accepted);
}
