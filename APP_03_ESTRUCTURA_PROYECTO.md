# Propuesta de Actualización — Sección 9. Estructura del Proyecto (`gps_ble_sensors_app`)

## 1. Diagnóstico de la sección actual

La lista simplificada actual en el documento académico (`android/`, `lib/`, `main.dart`, `track_domain.dart`, `track_store.dart`, `test/`, `track_domain_test.dart`, `pubspec.yaml`, `pubspec.lock`, `README.md`) **omite** elementos reales relevantes para comprender la aplicación:

- La configuración nativa de permisos y compilación en Android (`android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`, `android/gradle.properties`).
- La plataforma iOS (`ios/Runner/Info.plist`), que incluye permisos equivalentes de ubicación, Bluetooth y movimiento.
- La configuración del analizador estático (`analysis_options.yaml`).
- La aclaración de cómo se organizan realmente las responsabilidades dentro de `lib/` (no existen subcarpetas `bloc/`, `pages/` o `services/` separadas; toda la lógica de presentación, `TrackBloc` y acceso a plugins reside en `lib/main.dart`, mientras el dominio puro está en `lib/track_domain.dart` y la persistencia SQLite en `lib/track_store.dart`).

---

## 2. Nueva versión propuesta para la Sección 9

### 9. Estructura del proyecto

El proyecto `gps_ble_sensors_app` sigue una organización compacta en tres módulos principales dentro de `lib/` (dominio puro, persistencia local y capa de presentación/BLoC/servicios nativos), acompañada de pruebas unitarias y configuración nativa para Android e iOS:

```text
gps_ble_sensors_app/
├── android/
│   ├── app/
│   │   ├── build.gradle.kts              # Configuración de compilación Android y SDK
│   │   └── src/main/
│   │       ├── AndroidManifest.xml       # Permisos GPS, INTERNET y Bluetooth BLE (Android <=11 y 12+)
│   │       └── kotlin/.../MainActivity.kt
│   ├── build.gradle.kts
│   ├── gradle.properties                 # Parámetros JVM/Gradle para compilación
│   └── settings.gradle.kts
├── ios/
│   └── Runner/
│       └── Info.plist                    # Descripciones de uso (ubicación, Bluetooth y movimiento)
├── lib/
│   ├── main.dart                         # Punto de entrada, GoRouter, TrackBloc, suscripciones GPS/sensores/BLE y pantallas (TrackHome, TrackHistoryPage, TrackDetailPage)
│   ├── track_domain.dart                 # Modelos (TrackPoint, NearbyDevice, MotionSensorEvent, BleDetectionLog, SavedTrackRecord), cálculos Haversine/velocidad, filtro de gravedad y bandas RSSI
│   └── track_store.dart                  # Persistencia local SQLite v2 (tracks.db) y migración desde v1
├── test/
│   └── track_domain_test.dart            # Pruebas unitarias de dominio, TrackBloc (anti-fantasma BLE, reposo) y migración/persistencia SQLite con sqflite_common_ffi
├── analysis_options.yaml                 # Reglas de análisis estático (flutter_lints)
├── pubspec.yaml                          # Declaración de dependencias (flutter_bloc, go_router, geolocator, flutter_map, flutter_blue_plus, sensors_plus, sqflite)
├── pubspec.lock                          # Versiones exactas resueltas de paquetes
└── README.md                             # Resumen técnico y guía de validación en dispositivo físico
```

#### Responsabilidad de los componentes principales
- **Dominio puro (`lib/track_domain.dart`):** Define las entidades inmutables (`Equatable`), el cálculo de distancia geodésica (`haversineMeters`), velocidades por segmento y promedio, filtrado de saltos GPS (`filterTrackPoints`), umbrales de movimiento/giro, filtro de gravedad (`LinearAccelerationFilter`) y clasificación cualitativa de proximidad BLE por RSSI (`proximityForRssi`).
- **Persistencia SQLite (`lib/track_store.dart`):** Administra `tracks.db` (esquema versión 2 y migración incremental desde versión 1) para guardar y consultar recorridos completos junto con sus puntos GPS, eventos de sensores y detecciones BLE serializados en JSON.
- **Estado, navegación, servicios e interfaz (`lib/main.dart`):** Concentra `TrackApp` (`GoRouter` con `/`, `/history` y `/history/:id`), `TrackBloc` (gestión de estado del recorrido activo, sensores y dispositivos BLE seguidos) y las pantallas `TrackHome`, `TrackHistoryPage` y `TrackDetailPage`, integrando directamente los streams de `geolocator`, `sensors_plus` y `flutter_blue_plus`.
- **Configuración nativa (`android/`, `ios/`):** Declara los permisos de ubicación precisa y Bluetooth necesarios en Android 12+ (`BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, `ACCESS_FINE_LOCATION`) y sus equivalentes en iOS.
- **Pruebas automatizadas (`test/track_domain_test.dart`):** Verifica la lógica de dominio, la estabilidad de `TrackBloc` sin hardware real y la persistencia SQLite en memoria mediante `sqflite_common_ffi`.

---

## 3. Justificación de inclusiones y exclusiones

- **Incluidos:** `android/app/src/main/AndroidManifest.xml`, `android/app/build.gradle.kts`, `android/gradle.properties`, `ios/Runner/Info.plist` y `analysis_options.yaml`, porque explican los permisos reales de GPS/BLE, la configuración de compilación y las reglas de calidad estática sin inventar carpetas inexistentes.
- **Aclaración arquitectónica incluida:** Se especifica explícitamente que `TrackBloc`, `GoRouter` y los listeners de plugins viven en `lib/main.dart`, evitando presentar una separación en subcarpetas (`bloc/`, `pages/`, `services/`) que no existe en el código actual.
- **Excluidos:** `build/`, `.dart_tool/`, `.idea/`, `.gradle/`, `.kotlin/`, `*.iml`, `.metadata` y `.flutter-plugins-dependencies`, por ser artefactos generados o metadatos de IDE/herramientas irrelevantes para la comprensión técnica del proyecto.
