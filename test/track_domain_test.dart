import 'package:flutter_test/flutter_test.dart';
import 'package:gps_ble_sensors_app/main.dart'
    show
        TrackBloc,
        DevicesChanged,
        StartTrack,
        ToggleTrackedDevice,
        NewPosition,
        RefreshRestingSpeed;
import 'package:gps_ble_sensors_app/track_domain.dart';
import 'package:gps_ble_sensors_app/track_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('haversine calculates realistic distance and rejects invalid or implausible GPS jumps', () {
    expect(haversineMeters(0, 0, 0, 0.001), closeTo(111.2, 1));
    final points = [
      TrackPoint(0, 0, DateTime.utc(2026, 1, 1, 0, 0, 0), 4),
      TrackPoint(0, 0.001, DateTime.utc(2026, 1, 1, 0, 1, 0), 5),
      TrackPoint(80, 100, DateTime.utc(2026, 1, 1, 0, 2, 0), 4), // huge jump
      TrackPoint(91, 0, DateTime.utc(2026, 1, 1, 0, 3, 0), 3), // invalid lat
    ];
    expect(filterTrackPoints(points), hasLength(2));
  });

  test('calculates segment and average approximate speeds in km/h', () {
    final p0 = TrackPoint(0, 0, DateTime.utc(2026, 1, 1, 12, 0, 0), 4);
    final p1 = TrackPoint(0, 0.001, DateTime.utc(2026, 1, 1, 12, 1, 0), 4);
    // ~111.2 m in 60s => ~6.67 km/h
    expect(segmentSpeedKmh(p0, p1), closeTo(6.67, 0.15));
    expect(
      averageSpeedKmh(1000, const Duration(minutes: 10)),
      closeTo(6.0, 0.01),
    );
  });

  test('movement, rotation, and qualitative RSSI bands are stable', () {
    expect(motionDetected(0.1, 0.2, 0.1), isFalse);
    expect(motionDetected(2, 0, 0), isTrue);
    expect(significantRotation(0.2, 0.1, 0.2), isFalse);
    expect(significantRotation(1.8, 0, 0), isTrue);
    expect(proximityForRssi(-40), 'Muy cerca');
    expect(proximityForRssi(-60), 'Cerca');
    expect(proximityForRssi(-75), 'Distancia intermedia');
    expect(proximityForRssi(-90), 'Lejos');
  });

  test(
    'stale BLE devices are not logged as detections; fresh tracked ones are',
    () async {
      final bloc = TrackBloc(store: TrackStore(customDatabase: null));
      // Prepara recorrido activo con un dispositivo seguido (sin necesidad de hardware).
      bloc.add(const StartTrack());
      bloc.add(const ToggleTrackedDevice('AA:01'));
      bloc.add(const ToggleTrackedDevice('AA:02'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final now = DateTime.now();
      bloc.add(
        DevicesChanged([
          NearbyDevice(
            id: 'AA:01',
            name: 'Reciente',
            rssi: -60,
            lastSeenAt: now,
          ),
          NearbyDevice(
            id: 'AA:02',
            name: 'Fantasma',
            rssi: -60,
            lastSeenAt: now.subtract(const Duration(seconds: 40)),
          ),
        ]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bloc.state.bleDetections.map((d) => d.deviceId), ['AA:01']);
      await bloc.close();
    },
  );

  test('SQLite TrackStore migrates v1->v2 and persists route, sensors, and BLE detections', () async {
    final rawDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE tracks(id INTEGER PRIMARY KEY AUTOINCREMENT,started_at TEXT NOT NULL,ended_at TEXT NOT NULL,distance_m REAL NOT NULL,points_json TEXT NOT NULL)',
          );
        },
      ),
    );
    await TrackStore.migrateSchema(rawDb, 1, 2);
    final store = TrackStore(customDatabase: rawDb);

    final saved = await store.saveRecord(
      SavedTrackRecord(
        startedAt: DateTime.utc(2026, 5, 1, 8, 0, 0),
        endedAt: DateTime.utc(2026, 5, 1, 8, 10, 0),
        distanceMeters: 850,
        averageSpeedKmh: 5.1,
        maxSpeedKmh: 7.4,
        points: [
          TrackPoint(19.4326, -99.1332, DateTime.utc(2026, 5, 1, 8, 0), 5),
          TrackPoint(19.4335, -99.1325, DateTime.utc(2026, 5, 1, 8, 10), 5),
        ],
        motionEvents: [
          MotionSensorEvent(
            kind: 'motion_start',
            description: 'Inicio de movimiento',
            magnitude: 2.1,
            recordedAt: DateTime.utc(2026, 5, 1, 8, 0, 5),
          ),
        ],
        bleDetections: [
          BleDetectionLog(
            deviceId: 'AA:BB:CC:11:22:33',
            deviceName: 'Beacon Lab',
            rssi: -62,
            proximity: 'Cerca',
            detectedAt: DateTime.utc(2026, 5, 1, 8, 4),
            latitude: 19.4330,
            longitude: -99.1329,
          ),
        ],
      ),
    );

    final loaded = await store.getById(saved.id!);
    expect(loaded, isNotNull);
    expect(loaded!.points, hasLength(2));
    expect(loaded.motionEvents, hasLength(1));
    expect(loaded.bleDetections.first.deviceName, 'Beacon Lab');
    expect(loaded.averageSpeedKmh, closeTo(5.1, 0.01));

    await rawDb.close();
  });

  test('LinearAccelerationFilter removes constant gravity and RefreshRestingSpeed resets speed to zero when idle', () async {
    final filter = LinearAccelerationFilter();
    filter.filter(0, 0, 9.81);
    final (lx, ly, lz) = filter.filter(0, 0, 9.81);
    expect(motionDetected(lx, ly, lz), isFalse);

    final (mx, my, mz) = filter.filter(3.5, 0, 9.81);
    expect(motionDetected(mx, my, mz), isTrue);

    final bloc = TrackBloc(store: TrackStore(customDatabase: null));
    addTearDown(bloc.close);
    final t0 = DateTime.now().subtract(const Duration(seconds: 20));
    final t1 = t0.add(const Duration(seconds: 10));
    bloc.add(const StartTrack());
    bloc.add(NewPosition(TrackPoint(19.4326, -99.1332, t0, 5)));
    bloc.add(NewPosition(TrackPoint(19.4332, -99.1332, t1, 5)));
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(bloc.state.currentSpeedKmh, greaterThan(0));

    // Tras >5 segundos sin nuevos puntos GPS (en reposo), la velocidad vuelve a 0
    bloc.add(RefreshRestingSpeed(t1.add(const Duration(seconds: 7))));
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(bloc.state.currentSpeedKmh, equals(0));
  });
}
