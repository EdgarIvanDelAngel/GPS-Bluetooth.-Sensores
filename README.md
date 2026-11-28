# Aplicación 03 — Monitoreo de Recorridos GPS, Sensores y BLE (`gps_ble_sensors_app`)

Aplicación móvil Flutter (`flutter_bloc` + `go_router` + `sqflite` + `geolocator` + `flutter_map` + `sensors_plus` + `flutter_blue_plus`) que registra rutas GPS, analiza lecturas físicas reales de acelerómetro y giroscopio, y realiza escaneo y seguimiento de dispositivos Bluetooth Low Energy cercanos.

## Funcionalidades implementadas

- **Geolocalización y mapa interactivo (`/`):**
  - Obtención de posición GPS real (rechazando posiciones simuladas `isMocked` y saltos anómalos `> 1000 m` o velocidades `> 200 km/h`).
  - Trazo de polilínea en vivo sobre `FlutterMap`, marcadores de inicio, posición actual y detecciones BLE.
  - Cálculo en tiempo real de distancia (`km`), duración (`mm:ss`), velocidad aproximada (`km/h`) y aviso de señal GPS débil (`> 35 m`).
- **Sensores físicos reales:**
  - Lectura de `userAccelerometerEventStream` y `gyroscopeEventStream` con manejo seguro de ausencia de hardware (`onError` → `Acel. N/D` / `Giroscopio N/D`).
  - Registro temporal de transiciones de movimiento y cambios relevantes de orientación asociados al recorrido activo.
- **Escaneo y seguimiento Bluetooth BLE:**
  - Inicio y detención manual con límite de `15 s` por barrido para proteger batería, sin duplicar dispositivos en la misma sesión.
  - Estimación cualitativa de proximidad por RSSI (`Muy cerca`, `Cerca`, `Distancia intermedia`, `Lejos`), diferenciando dispositivos con y sin nombre.
  - Selección de dispositivos objetivo para registrar automáticamente fecha, hora, coordenadas GPS disponibles, RSSI y proximidad durante el recorrido.
- **Persistencia SQLite y reconstrucción de rutas (`/history`, `/history/:id`):**
  - Esquema SQLite v2 (`tracks.db`, con migración desde v1) que conserva coordenadas, velocidad media/máxima, eventos de sensores y detecciones BLE.
  - Pantalla de reconstrucción completa del recorrido sobre el mapa.

## Guía de validación en dispositivo físico

Los emuladores carecen de radio Bluetooth BLE físico y de sensores inerciales reales. Para comprobar todos los módulos en teléfono físico Android:

1. Instalar `build/app/outputs/flutter-apk/app-debug.apk` en un teléfono con GPS y Bluetooth habilitados.
2. Conceder permisos de **Ubicación precisa** y **Dispositivos cercanos (Bluetooth)**.
3. Pulsar **Escanear BLE**, seleccionar un periférico cercano con el icono de marcador (seguimiento) e **Iniciar recorrido**.
4. Caminar al exterior durante 1–2 minutos moviendo y girando el teléfono; pulsar **Finalizar recorrido** y abrir `/history` para verificar la ruta reconstruida, eventos de sensores y detecciones BLE georreferenciadas.
