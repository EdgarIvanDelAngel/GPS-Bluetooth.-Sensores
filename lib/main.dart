import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'track_domain.dart';
import 'track_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TrackApp());
}

sealed class TrackEvent {
  const TrackEvent();
}

class StartTrack extends TrackEvent {
  const StartTrack();
}

class StopTrack extends TrackEvent {
  const StopTrack();
}

class NewPosition extends TrackEvent {
  const NewPosition(this.point);
  final TrackPoint point;
}

class AccelerometerReading extends TrackEvent {
  const AccelerometerReading(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;
}

class GyroscopeReading extends TrackEvent {
  const GyroscopeReading(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;
}

class SensorUnavailable extends TrackEvent {
  const SensorUnavailable({this.accelerometer, this.gyroscope});
  final bool? accelerometer;
  final bool? gyroscope;
}

class DevicesChanged extends TrackEvent {
  const DevicesChanged(this.devices);
  final List<NearbyDevice> devices;
}

class ToggleTrackedDevice extends TrackEvent {
  const ToggleTrackedDevice(this.deviceId);
  final String deviceId;
}

class RefreshRestingSpeed extends TrackEvent {
  const RefreshRestingSpeed(this.now);
  final DateTime now;
}

class TrackState {
  const TrackState({
    this.active = false,
    this.startedAt,
    this.points = const [],
    this.distanceMeters = 0,
    this.currentSpeedKmh = 0,
    this.maxSpeedKmh = 0,
    this.current,
    this.moving = false,
    this.accelMagnitude = 0,
    this.rotationRadPerSec = 0,
    this.accelerometerAvailable = true,
    this.gyroscopeAvailable = true,
    this.devices = const [],
    this.trackedDeviceIds = const {},
    this.motionEvents = const [],
    this.bleDetections = const [],
    this.isSaving = false,
    this.lastSavedId,
    this.saveError,
  });

  final bool active;
  final DateTime? startedAt;
  final List<TrackPoint> points;
  final double distanceMeters;
  final double currentSpeedKmh;
  final double maxSpeedKmh;
  final TrackPoint? current;
  final bool moving;
  final double accelMagnitude;
  final double rotationRadPerSec;
  final bool accelerometerAvailable;
  final bool gyroscopeAvailable;
  final List<NearbyDevice> devices;
  final Set<String> trackedDeviceIds;
  final List<MotionSensorEvent> motionEvents;
  final List<BleDetectionLog> bleDetections;
  final bool isSaving;
  final int? lastSavedId;
  final String? saveError;

  bool get weakGpsSignal =>
      current != null && current!.accuracy > weakGpsAccuracyThresholdMeters;

  TrackState copyWith({
    bool? active,
    DateTime? startedAt,
    bool clearStartedAt = false,
    List<TrackPoint>? points,
    double? distanceMeters,
    double? currentSpeedKmh,
    double? maxSpeedKmh,
    TrackPoint? current,
    bool? moving,
    double? accelMagnitude,
    double? rotationRadPerSec,
    bool? accelerometerAvailable,
    bool? gyroscopeAvailable,
    List<NearbyDevice>? devices,
    Set<String>? trackedDeviceIds,
    List<MotionSensorEvent>? motionEvents,
    List<BleDetectionLog>? bleDetections,
    bool? isSaving,
    int? lastSavedId,
    bool clearLastSavedId = false,
    String? saveError,
    bool clearSaveError = false,
  }) {
    return TrackState(
      active: active ?? this.active,
      startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      points: points ?? this.points,
      distanceMeters: distanceMeters ?? this.distanceMeters,
      currentSpeedKmh: currentSpeedKmh ?? this.currentSpeedKmh,
      maxSpeedKmh: maxSpeedKmh ?? this.maxSpeedKmh,
      current: current ?? this.current,
      moving: moving ?? this.moving,
      accelMagnitude: accelMagnitude ?? this.accelMagnitude,
      rotationRadPerSec: rotationRadPerSec ?? this.rotationRadPerSec,
      accelerometerAvailable:
          accelerometerAvailable ?? this.accelerometerAvailable,
      gyroscopeAvailable: gyroscopeAvailable ?? this.gyroscopeAvailable,
      devices: devices ?? this.devices,
      trackedDeviceIds: trackedDeviceIds ?? this.trackedDeviceIds,
      motionEvents: motionEvents ?? this.motionEvents,
      bleDetections: bleDetections ?? this.bleDetections,
      isSaving: isSaving ?? this.isSaving,
      lastSavedId: clearLastSavedId ? null : (lastSavedId ?? this.lastSavedId),
      saveError: clearSaveError ? null : (saveError ?? this.saveError),
    );
  }
}

class TrackBloc extends Bloc<TrackEvent, TrackState> {
  TrackBloc({TrackStore? store})
    : _store = store ?? TrackStore.instance,
      super(const TrackState()) {
    on<StartTrack>(_onStart);
    on<NewPosition>(_onPosition);
    on<AccelerometerReading>(_onAccel);
    on<GyroscopeReading>(_onGyro);
    on<SensorUnavailable>(_onSensorUnavailable);
    on<DevicesChanged>(_onDevices);
    on<ToggleTrackedDevice>(_onToggleTracked);
    on<RefreshRestingSpeed>(_onRefreshRestingSpeed);
    on<StopTrack>(_onStop);
  }

  final TrackStore _store;
  final Map<String, DateTime> _lastBleLoggedAt = {};
  DateTime _lastOrientationLoggedAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastMotionFlipAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _onStart(StartTrack event, Emitter<TrackState> emit) {
    _lastBleLoggedAt.clear();
    // Solo se reutiliza la ultima lectura si es reciente y precisa (<= 50 m);
    // de lo contrario se sumaria al recorrido la distancia hasta una posicion antigua.
    final cur = state.current;
    final fresh =
        cur != null &&
        DateTime.now().difference(cur.at).inSeconds <= 15 &&
        cur.accuracy <= maxRouteGpsAccuracyMeters;
    final initialPoints = fresh ? <TrackPoint>[cur] : const <TrackPoint>[];
    emit(
      state.copyWith(
        active: true,
        startedAt: DateTime.now(),
        points: initialPoints,
        distanceMeters: 0,
        currentSpeedKmh: 0,
        maxSpeedKmh: 0,
        motionEvents: const [],
        bleDetections: const [],
        clearLastSavedId: true,
        clearSaveError: true,
      ),
    );
  }

  void _onPosition(NewPosition event, Emitter<TrackState> emit) {
    if (!event.point.valid) return;
    if (!state.active) {
      emit(state.copyWith(current: event.point));
      return;
    }

    // Lecturas entre 50 m y < 100 m actualizan `current` para mostrar alerta de
    // señal debil, pero no se integran al trazo ni a la distancia del recorrido.
    if (event.point.accuracy > maxRouteGpsAccuracyMeters) {
      emit(state.copyWith(current: event.point));
      return;
    }

    final pts = List<TrackPoint>.of(state.points);
    var dist = state.distanceMeters;
    var speedKmh = state.currentSpeedKmh;
    var maxKmh = state.maxSpeedKmh;
    var accepted = true;

    if (pts.isEmpty) {
      pts.add(event.point);
    } else {
      final segment = haversineMeters(
        pts.last.latitude,
        pts.last.longitude,
        event.point.latitude,
        event.point.longitude,
      );
      final candidateKmh = segmentSpeedKmh(pts.last, event.point);
      if (segment <= 1000 && candidateKmh <= 200) {
        dist += segment;
        speedKmh = candidateKmh;
        if (candidateKmh > maxKmh) {
          maxKmh = candidateKmh;
        }
        pts.add(event.point);
        accepted = true;
      } else {
        // Salto implausible: no se mueve el marcador al punto espurio.
        // Si la señal se perdio un buen rato y la velocidad media entre ambos
        // puntos es plausible, se reancla para no bloquear el recorrido.
        final gap = event.point.at.difference(pts.last.at).inSeconds;
        if (gap > 60 && segment / gap * 3.6 <= 200) {
          pts.add(event.point);
          accepted = true;
        }
      }
    }

    emit(
      state.copyWith(
        points: List.unmodifiable(pts),
        distanceMeters: dist,
        currentSpeedKmh: speedKmh,
        maxSpeedKmh: maxKmh,
        current: accepted ? event.point : state.current,
      ),
    );
  }

  void _onAccel(AccelerometerReading event, Emitter<TrackState> emit) {
    final magnitude = math.sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    final nowMoving = motionDetected(event.x, event.y, event.z);
    final now = DateTime.now();

    var events = state.motionEvents;
    if (state.active &&
        nowMoving != state.moving &&
        now.difference(_lastMotionFlipAt).inSeconds >= 2) {
      _lastMotionFlipAt = now;
      events = [
        ...events,
        MotionSensorEvent(
          kind: nowMoving ? 'motion_start' : 'motion_stop',
          description: nowMoving
              ? 'Inicio de movimiento detectado por acelerómetro'
              : 'Dispositivo en reposo',
          magnitude: magnitude,
          recordedAt: now,
        ),
      ];
    }

    emit(
      state.copyWith(
        moving: nowMoving,
        accelMagnitude: magnitude,
        motionEvents: events,
      ),
    );
  }

  void _onGyro(GyroscopeReading event, Emitter<TrackState> emit) {
    final rot = math.sqrt(
      event.x * event.x + event.y * event.y + event.z * event.z,
    );
    final now = DateTime.now();
    var events = state.motionEvents;
    if (state.active &&
        significantRotation(event.x, event.y, event.z) &&
        now.difference(_lastOrientationLoggedAt).inSeconds >= 4) {
      _lastOrientationLoggedAt = now;
      events = [
        ...events,
        MotionSensorEvent(
          kind: 'orientation_turn',
          description:
              'Cambio de orientación (${rot.toStringAsFixed(2)} rad/s)',
          magnitude: rot,
          recordedAt: now,
        ),
      ];
    }
    emit(state.copyWith(rotationRadPerSec: rot, motionEvents: events));
  }

  void _onSensorUnavailable(SensorUnavailable event, Emitter<TrackState> emit) {
    emit(
      state.copyWith(
        accelerometerAvailable: event.accelerometer,
        gyroscopeAvailable: event.gyroscope,
      ),
    );
  }

  void _onDevices(DevicesChanged event, Emitter<TrackState> emit) {
    var detections = state.bleDetections;
    if (state.active && state.trackedDeviceIds.isNotEmpty) {
      final now = DateTime.now();
      final nextLogs = List<BleDetectionLog>.of(detections);
      for (final d in event.devices) {
        if (!state.trackedDeviceIds.contains(d.id)) continue;
        // Evita registrar "detecciones fantasma" de dispositivos ya fuera de alcance.
        final seen = d.lastSeenAt;
        if (seen == null || now.difference(seen).inSeconds > 8) continue;
        final lastAt = _lastBleLoggedAt[d.id];
        if (lastAt == null || now.difference(lastAt).inSeconds >= 6) {
          _lastBleLoggedAt[d.id] = now;
          nextLogs.add(
            BleDetectionLog(
              deviceId: d.id,
              deviceName: d.displayName,
              rssi: d.rssi,
              proximity: d.proximity,
              detectedAt: now,
              latitude: state.current?.latitude,
              longitude: state.current?.longitude,
            ),
          );
        }
      }
      detections = List.unmodifiable(nextLogs);
    }
    emit(state.copyWith(devices: event.devices, bleDetections: detections));
  }

  void _onToggleTracked(ToggleTrackedDevice event, Emitter<TrackState> emit) {
    final next = Set<String>.of(state.trackedDeviceIds);
    if (!next.remove(event.deviceId)) {
      next.add(event.deviceId);
    }
    emit(state.copyWith(trackedDeviceIds: Set.unmodifiable(next)));
  }

  void _onRefreshRestingSpeed(
    RefreshRestingSpeed event,
    Emitter<TrackState> emit,
  ) {
    if (!state.active || state.currentSpeedKmh == 0) return;
    final lastAt = state.points.isNotEmpty
        ? state.points.last.at
        : state.startedAt;
    if (lastAt == null) return;
    final idleSeconds = event.now.difference(lastAt).inSeconds;
    if (idleSeconds >= 5 || (!state.moving && idleSeconds >= 3)) {
      emit(state.copyWith(currentSpeedKmh: 0));
    }
  }

  Future<void> _onStop(StopTrack event, Emitter<TrackState> emit) async {
    if (!state.active || state.startedAt == null || state.isSaving) return;
    emit(state.copyWith(isSaving: true, clearSaveError: true));

    final ended = DateTime.now();
    final elapsed = ended.difference(state.startedAt!);
    final avgKmh = averageSpeedKmh(state.distanceMeters, elapsed);
    try {
      final saved = await _store.saveRecord(
        SavedTrackRecord(
          startedAt: state.startedAt!,
          endedAt: ended,
          distanceMeters: state.distanceMeters,
          averageSpeedKmh: avgKmh,
          maxSpeedKmh: state.maxSpeedKmh,
          points: state.points,
          motionEvents: state.motionEvents,
          bleDetections: state.bleDetections,
        ),
      );
      emit(
        state.copyWith(
          active: false,
          isSaving: false,
          clearStartedAt: true,
          currentSpeedKmh: 0,
          lastSavedId: saved.id,
          clearSaveError: true,
        ),
      );
    } catch (error) {
      // Mantiene el recorrido visible/activo para permitir reintentar sin perder datos.
      emit(
        state.copyWith(
          isSaving: false,
          clearLastSavedId: true,
          saveError: 'No se pudo guardar el recorrido en SQLite: $error',
        ),
      );
    }
  }
}

class TrackApp extends StatelessWidget {
  const TrackApp({super.key});

  static final GoRouter _router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const TrackHome()),
      GoRoute(path: '/history', builder: (_, _) => const TrackHistoryPage()),
      GoRoute(
        path: '/history/:id',
        builder: (_, state) => TrackDetailPage(
          trackId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => TrackBloc(),
      child: MaterialApp.router(
        title: 'Recorridos GPS, Sensores y BLE',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal.shade700),
          useMaterial3: true,
        ),
        routerConfig: _router,
      ),
    );
  }
}

class TrackHome extends StatefulWidget {
  const TrackHome({super.key});

  @override
  State<TrackHome> createState() => _TrackHomeState();
}

class _TrackHomeState extends State<TrackHome> {
  final MapController _mapController = MapController();
  StreamSubscription<Position>? _gpsSub;
  StreamSubscription<UserAccelerometerEvent>? _accelSub;
  StreamSubscription<AccelerometerEvent>? _rawAccelSub;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  StreamSubscription<List<ScanResult>>? _bleScanSub;
  StreamSubscription<bool>? _bleScanningSub;
  StreamSubscription<BluetoothAdapterState>? _bleAdapterSub;
  Timer? _elapsedTicker;
  final LinearAccelerationFilter _gravityFilter = LinearAccelerationFilter();

  final Map<String, NearbyDevice> _nearby = {};
  bool _bleScanning = false;
  String? _statusBanner;

  @override
  void initState() {
    super.initState();
    _elapsedTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final bloc = context.read<TrackBloc>();
      if (bloc.state.active) {
        bloc.add(RefreshRestingSpeed(DateTime.now()));
        setState(() {});
      }
    });
    _startSensors();
    _watchBluetoothAdapter();
    _locateOnce();
  }

  @override
  void dispose() {
    _elapsedTicker?.cancel();
    _gpsSub?.cancel();
    _accelSub?.cancel();
    _rawAccelSub?.cancel();
    _gyroSub?.cancel();
    _bleScanSub?.cancel();
    _bleScanningSub?.cancel();
    _bleAdapterSub?.cancel();
    _mapController.dispose();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  void _watchBluetoothAdapter() {
    try {
      _bleAdapterSub = FlutterBluePlus.adapterState.listen((state) {
        if (!mounted) return;
        if (state != BluetoothAdapterState.on && _bleScanning) {
          _bleScanSub?.cancel();
          setState(() => _bleScanning = false);
          _showSnack('Bluetooth desactivado; se detuvo el escaneo BLE.');
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  void _startSensors() {
    final bloc = context.read<TrackBloc>();
    _accelSub?.cancel();
    _rawAccelSub?.cancel();
    _gyroSub?.cancel();
    _accelSub =
        userAccelerometerEventStream(
          samplingPeriod: SensorInterval.uiInterval,
        ).listen(
          (e) => bloc.add(AccelerometerReading(e.x, e.y, e.z)),
          onError: (_) {
            // Fallback para teléfonos sin giroscopio donde TYPE_LINEAR_ACCELERATION falla.
            _accelSub?.cancel();
            _accelSub = null;
            _rawAccelSub =
                accelerometerEventStream(
                  samplingPeriod: SensorInterval.uiInterval,
                ).listen(
                  (raw) {
                    final (lx, ly, lz) = _gravityFilter.filter(
                      raw.x,
                      raw.y,
                      raw.z,
                    );
                    bloc.add(AccelerometerReading(lx, ly, lz));
                  },
                  onError: (_) =>
                      bloc.add(const SensorUnavailable(accelerometer: false)),
                );
          },
        );
    _gyroSub = gyroscopeEventStream(samplingPeriod: SensorInterval.uiInterval)
        .listen(
          (e) => bloc.add(GyroscopeReading(e.x, e.y, e.z)),
          onError: (_) => bloc.add(const SensorUnavailable(gyroscope: false)),
        );
  }

  Future<bool> _ensureLocationPermission() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      setState(() => _statusBanner = 'Activa el GPS del dispositivo.');
      return false;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      setState(
        () => _statusBanner =
            'Permiso de ubicación denegado. Habilítalo para registrar rutas.',
      );
      return false;
    }
    try {
      final accuracy = await Geolocator.getLocationAccuracy();
      if (accuracy == LocationAccuracyStatus.reduced) {
        setState(
          () => _statusBanner = 'Ubicación aproximada activa: habilita "Ubicación precisa" en Ajustes para trazar la ruta.',
        );
        return true;
      }
    } catch (_) {}
    setState(() => _statusBanner = null);
    return true;
  }

  Future<void> _locateOnce() async {
    if (!await _ensureLocationPermission()) return;
    try {
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted || pos.isMocked) return;
      final pt = TrackPoint(
        pos.latitude,
        pos.longitude,
        pos.timestamp,
        pos.accuracy,
      );
      context.read<TrackBloc>().add(NewPosition(pt));
      _mapController.move(LatLng(pt.latitude, pt.longitude), 16);
    } catch (_) {}
  }

  Future<void> _startRoute() async {
    if (!await _ensureLocationPermission() || !mounted) return;
    final bloc = context.read<TrackBloc>();
    bloc.add(const StartTrack());
    await _gpsSub?.cancel();
    _gpsSub =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            distanceFilter: 4,
          ),
        ).listen(
          (pos) {
            if (pos.isMocked) return;
            final pt = TrackPoint(
              pos.latitude,
              pos.longitude,
              pos.timestamp,
              pos.accuracy,
            );
            bloc.add(NewPosition(pt));
            if (mounted) {
              _mapController.move(LatLng(pt.latitude, pt.longitude), 16);
            }
          },
          onError: (Object err) {
            if (mounted) {
              setState(() => _statusBanner = 'Señal GPS interrumpida: $err');
            }
          },
        );
  }

  Future<void> _stopRoute() async {
    await _gpsSub?.cancel();
    _gpsSub = null;
    if (!mounted) return;
    context.read<TrackBloc>().add(const StopTrack());
  }

  Future<void> _startBleScan() async {
    final bloc = context.read<TrackBloc>();
    try {
      if (await FlutterBluePlus.isSupported == false) {
        _showSnack('Este dispositivo no cuenta con soporte Bluetooth BLE.');
        return;
      }
      final adapter = await FlutterBluePlus.adapterState.first;
      if (adapter != BluetoothAdapterState.on) {
        _showSnack('Activa Bluetooth en el sistema para escanear BLE.');
        return;
      }
      setState(() => _bleScanning = true);
      await _bleScanSub?.cancel();
      _bleScanSub = FlutterBluePlus.scanResults.listen(
        (results) {
          final now = DateTime.now();
          for (final r in results) {
            final id = r.device.remoteId.str;
            final prev = _nearby[id];
            final advName = r.advertisementData.advName;
            final resolvedName = r.device.platformName.isNotEmpty
                ? r.device.platformName
                : (advName.isNotEmpty ? advName : (prev?.name ?? ''));
            _nearby[id] = NearbyDevice(
              id: id,
              name: resolvedName,
              rssi: r.rssi,
              lastSeenAt: now,
            );
          }
          // Descarta dispositivos no vistos recientemente.
          _nearby.removeWhere(
            (_, d) =>
                d.lastSeenAt != null &&
                now.difference(d.lastSeenAt!).inSeconds > 20,
          );
          final sorted = _nearby.values.toList()
            ..sort((a, b) => b.rssi.compareTo(a.rssi));
          bloc.add(DevicesChanged(sorted));
        },
        onError: (Object err) {
          if (mounted) {
            setState(() => _bleScanning = false);
            _showSnack('Error en el escaneo BLE: $err');
          }
        },
      );
      await _bleScanningSub?.cancel();
      _bleScanningSub = FlutterBluePlus.isScanning.listen((scanning) {
        if (mounted && !scanning && _bleScanning) {
          setState(() => _bleScanning = false);
        }
      }, onError: (_) {});
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 15),
        continuousUpdates: true,
        androidUsesFineLocation: true,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _bleScanning = false);
        _showSnack(
          'No se pudo escanear BLE (revisa permisos BLUETOOTH_SCAN / ubicación): $e',
        );
      }
    }
  }

  Future<void> _stopBleScan() async {
    await FlutterBluePlus.stopScan();
    await _bleScanSub?.cancel();
    await _bleScanningSub?.cancel();
    if (mounted) setState(() => _bleScanning = false);
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _formatElapsed(DateTime? startedAt) {
    if (startedAt == null) return '00:00';
    final d = DateTime.now().difference(startedAt);
    final mins = d.inMinutes.toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  void _showDeviceDetails(NearbyDevice d, bool isTracked) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.displayName,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text('Identificador MAC/UUID: ${d.id}'),
              Text('Intensidad RSSI: ${d.rssi} dBm'),
              Text('Proximidad estimada (orientativa): ${d.proximity}'),
              const SizedBox(height: 6),
              const Text(
                'Nota: el RSSI varía por obstáculos, paredes e interferencias; no representa una distancia exacta en metros.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  context.read<TrackBloc>().add(ToggleTrackedDevice(d.id));
                  Navigator.pop(ctx);
                },
                icon: Icon(
                  isTracked ? Icons.visibility_off : Icons.my_location_outlined,
                ),
                label: Text(
                  isTracked
                      ? 'Dejar de seguir en el recorrido'
                      : 'Seguir dispositivo durante recorridos',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<TrackBloc, TrackState>(
      listenWhen: (previous, current) => previous.isSaving && !current.isSaving,
      listener: (context, state) {
        if (state.saveError != null) {
          _showSnack(state.saveError!);
        } else if (state.lastSavedId != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Recorrido guardado en SQLite.'),
              action: SnackBarAction(
                label: 'Ver historial',
                onPressed: () => context.push('/history'),
              ),
            ),
          );
        }
      },
      builder: (context, state) {
        final elapsed = state.startedAt == null
            ? Duration.zero
            : DateTime.now().difference(state.startedAt!);
        final avgKmh = averageSpeedKmh(state.distanceMeters, elapsed);
        final displaySpeed = state.active ? state.currentSpeedKmh : avgKmh;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Monitoreo GPS, Sensores y BLE'),
            actions: [
              IconButton(
                onPressed: _locateOnce,
                icon: const Icon(Icons.my_location),
                tooltip: 'Centrar en ubicación actual',
              ),
              IconButton(
                onPressed: () => context.push('/history'),
                icon: const Icon(Icons.history),
                tooltip: 'Historial de recorridos',
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                if (_statusBanner != null || state.weakGpsSignal)
                  Container(
                    width: double.infinity,
                    color: Colors.amber.shade100,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _statusBanner ??
                                'Señal GPS débil (±${state.current!.accuracy.round()} m). Sal al exterior para mayor precisión.',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (_statusBanner != null)
                          TextButton(
                            onPressed: Geolocator.openAppSettings,
                            child: const Text('Ajustes'),
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  flex: 5,
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: state.current == null
                          ? const LatLng(19.4326, -99.1332)
                          : LatLng(
                              state.current!.latitude,
                              state.current!.longitude,
                            ),
                      initialZoom: 15,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.example.gps_ble_sensors_app',
                      ),
                      if (state.points.length > 1)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: state.points
                                  .map((p) => LatLng(p.latitude, p.longitude))
                                  .toList(),
                              color: Colors.teal.shade700,
                              strokeWidth: 4.5,
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          if (state.points.isNotEmpty)
                            Marker(
                              point: LatLng(
                                state.points.first.latitude,
                                state.points.first.longitude,
                              ),
                              child: const Icon(
                                Icons.flag_circle,
                                color: Colors.green,
                                size: 28,
                              ),
                            ),
                          for (final det in state.bleDetections)
                            if (det.latitude != null && det.longitude != null)
                              Marker(
                                point: LatLng(det.latitude!, det.longitude!),
                                child: const Icon(
                                  Icons.bluetooth_connected,
                                  color: Colors.indigo,
                                  size: 22,
                                ),
                              ),
                          if (state.current != null)
                            Marker(
                              point: LatLng(
                                state.current!.latitude,
                                state.current!.longitude,
                              ),
                              child: const Icon(
                                Icons.navigation,
                                color: Colors.teal,
                                size: 32,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 6,
                  child: ListView(
                    padding: const EdgeInsets.all(12),
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Chip(
                            avatar: const Icon(Icons.straighten, size: 16),
                            label: Text(
                              '${(state.distanceMeters / 1000).toStringAsFixed(2)} km',
                            ),
                          ),
                          Chip(
                            avatar: const Icon(Icons.timer_outlined, size: 16),
                            label: Text(_formatElapsed(state.startedAt)),
                          ),
                          Chip(
                            avatar: const Icon(Icons.speed, size: 16),
                            label: Text(
                              '~${displaySpeed.toStringAsFixed(1)} km/h',
                            ),
                          ),
                          Chip(
                            avatar: Icon(
                              state.moving
                                  ? Icons.directions_walk
                                  : Icons.accessibility_new,
                              size: 16,
                            ),
                            label: Text(
                              !state.accelerometerAvailable
                                  ? 'Acel. N/D'
                                  : (state.moving
                                        ? 'En movimiento'
                                        : 'Detenido'),
                            ),
                          ),
                          Chip(
                            avatar: const Icon(
                              Icons.screen_rotation_alt,
                              size: 16,
                            ),
                            label: Text(
                              !state.gyroscopeAvailable
                                  ? 'Giroscopio N/D'
                                  : '${state.rotationRadPerSec.toStringAsFixed(2)} rad/s',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (state.current != null)
                        Text(
                          'GPS actual: ${state.current!.latitude.toStringAsFixed(5)}, '
                          '${state.current!.longitude.toStringAsFixed(5)} (±${state.current!.accuracy.round()} m) · '
                          'Detecciones BLE en ruta: ${state.bleDetections.length}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            style: state.active
                                ? FilledButton.styleFrom(
                                    backgroundColor: Colors.redAccent,
                                  )
                                : null,
                            onPressed: state.isSaving
                                ? null
                                : (state.active ? _stopRoute : _startRoute),
                            icon: Icon(
                              state.active ? Icons.stop : Icons.play_arrow,
                            ),
                            label: Text(
                              state.isSaving
                                  ? 'Guardando...'
                                  : (state.active
                                        ? 'Finalizar recorrido'
                                        : 'Iniciar recorrido'),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _bleScanning
                                ? _stopBleScan
                                : _startBleScan,
                            icon: Icon(
                              _bleScanning
                                  ? Icons.bluetooth_disabled
                                  : Icons.bluetooth_searching,
                            ),
                            label: Text(
                              _bleScanning ? 'Detener BLE' : 'Escanear BLE',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Dispositivos BLE cercanos (${state.devices.length}) — toca el marcador para seguir en ruta:',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: 4),
                      if (state.devices.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'Pulsa "Escanear BLE" en un dispositivo físico con Bluetooth activo para listar periféricos cercanos.',
                            style: TextStyle(fontSize: 12),
                          ),
                        )
                      else
                        ...state.devices.map((d) {
                          final isTracked = state.trackedDeviceIds.contains(
                            d.id,
                          );
                          return Card(
                            child: ListTile(
                              dense: true,
                              leading: Icon(
                                isTracked
                                    ? Icons.bluetooth_connected
                                    : Icons.bluetooth,
                                color: isTracked ? Colors.teal : null,
                              ),
                              title: Text(d.displayName),
                              subtitle: Text(
                                '${d.proximity} · RSSI ${d.rssi} dBm · ${d.id}',
                              ),
                              trailing: IconButton(
                                icon: Icon(
                                  isTracked
                                      ? Icons.bookmark
                                      : Icons.bookmark_border,
                                  color: isTracked ? Colors.teal : null,
                                ),
                                tooltip: 'Seleccionar para seguimiento en ruta',
                                onPressed: () => context.read<TrackBloc>().add(
                                  ToggleTrackedDevice(d.id),
                                ),
                              ),
                              onTap: () => _showDeviceDetails(d, isTracked),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class TrackHistoryPage extends StatefulWidget {
  const TrackHistoryPage({super.key});

  @override
  State<TrackHistoryPage> createState() => _TrackHistoryPageState();
}

class _TrackHistoryPageState extends State<TrackHistoryPage> {
  late final Future<List<SavedTrackRecord>> _recordsFuture = TrackStore.instance
      .listRecords();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Historial de recorridos')),
      body: FutureBuilder<List<SavedTrackRecord>>(
        future: _recordsFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'No se pudo leer el historial: ${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final records = snapshot.data!;
          if (records.isEmpty) {
            return const Center(
              child: Text('Aún no hay recorridos finalizados en SQLite.'),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: records.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final r = records[index];
              final dateLabel = r.startedAt.toString().substring(0, 16);
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.route)),
                  title: Text(
                    '${(r.distanceMeters / 1000).toStringAsFixed(2)} km · ~${r.averageSpeedKmh.toStringAsFixed(1)} km/h',
                  ),
                  subtitle: Text(
                    '$dateLabel · ${r.duration.inMinutes}m ${r.duration.inSeconds.remainder(60)}s\n'
                    '${r.points.length} pts GPS · ${r.motionEvents.length} ev. sensores · ${r.bleDetections.length} det. BLE',
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: r.id == null
                      ? null
                      : () => context.push('/history/${r.id}'),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class TrackDetailPage extends StatelessWidget {
  const TrackDetailPage({super.key, required this.trackId});
  final int trackId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Recorrido #$trackId')),
      body: FutureBuilder<SavedTrackRecord?>(
        future: TrackStore.instance.getById(trackId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final record = snapshot.data;
          if (snapshot.hasError) {
            return Center(
              child: Text('Error al leer el recorrido: ${snapshot.error}'),
            );
          }
          if (record == null) {
            return const Center(child: Text('Recorrido no encontrado.'));
          }

          final center = record.points.isNotEmpty
              ? LatLng(
                  record.points.first.latitude,
                  record.points.first.longitude,
                )
              : const LatLng(19.4326, -99.1332);

          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              SizedBox(
                height: 240,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: FlutterMap(
                    options: MapOptions(initialCenter: center, initialZoom: 15),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.example.gps_ble_sensors_app',
                      ),
                      if (record.points.length > 1)
                        PolylineLayer(
                          polylines: [
                            Polyline(
                              points: record.points
                                  .map((p) => LatLng(p.latitude, p.longitude))
                                  .toList(),
                              color: Colors.teal.shade700,
                              strokeWidth: 4.5,
                            ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          if (record.points.isNotEmpty)
                            Marker(
                              point: LatLng(
                                record.points.first.latitude,
                                record.points.first.longitude,
                              ),
                              child: const Icon(
                                Icons.play_circle_fill,
                                color: Colors.green,
                                size: 28,
                              ),
                            ),
                          if (record.points.length > 1)
                            Marker(
                              point: LatLng(
                                record.points.last.latitude,
                                record.points.last.longitude,
                              ),
                              child: const Icon(
                                Icons.stop_circle,
                                color: Colors.red,
                                size: 28,
                              ),
                            ),
                          for (final b in record.bleDetections)
                            if (b.latitude != null && b.longitude != null)
                              Marker(
                                point: LatLng(b.latitude!, b.longitude!),
                                child: const Icon(
                                  Icons.bluetooth_connected,
                                  color: Colors.indigo,
                                  size: 22,
                                ),
                              ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Resumen estadístico',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Inicio: ${record.startedAt.toString().substring(0, 19)}',
                      ),
                      Text(
                        'Fin: ${record.endedAt.toString().substring(0, 19)}',
                      ),
                      Text(
                        'Duración: ${record.duration.inMinutes} min ${record.duration.inSeconds.remainder(60)} s',
                      ),
                      Text(
                        'Distancia: ${record.distanceMeters.toStringAsFixed(1)} m (${(record.distanceMeters / 1000).toStringAsFixed(3)} km)',
                      ),
                      Text(
                        'Velocidad media aprox.: ${record.averageSpeedKmh.toStringAsFixed(2)} km/h · Máx.: ${record.maxSpeedKmh.toStringAsFixed(2)} km/h',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Dispositivos BLE registrados en el recorrido (${record.bleDetections.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              if (record.bleDetections.isEmpty)
                const Text('No hubo detecciones de dispositivos seleccionados.')
              else
                ...record.bleDetections.map(
                  (d) => Card(
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.bluetooth_connected),
                      title: Text('${d.deviceName} (${d.proximity})'),
                      subtitle: Text(
                        'Hora: ${d.detectedAt.toString().substring(11, 19)} · RSSI ${d.rssi} dBm\n'
                        'Ubicación: ${d.latitude?.toStringAsFixed(5) ?? "sin fix"}, ${d.longitude?.toStringAsFixed(5) ?? "sin fix"}',
                      ),
                      isThreeLine: true,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                'Eventos de sensores físicos (${record.motionEvents.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              if (record.motionEvents.isEmpty)
                const Text('Sin transiciones registradas durante el trayecto.')
              else
                ...record.motionEvents.map(
                  (ev) => ListTile(
                    dense: true,
                    leading: Icon(
                      ev.kind == 'orientation_turn'
                          ? Icons.screen_rotation_alt
                          : Icons.sensors,
                    ),
                    title: Text(ev.description),
                    subtitle: Text(ev.recordedAt.toString().substring(11, 19)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
