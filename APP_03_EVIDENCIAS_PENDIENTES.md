# Evidencias Pendientes — App 03 (`gps_ble_sensors_app`)

**Propósito:** Checklist de capturas en dispositivo físico Android para completar la **Sección 10. Evidencias del sistema** del documento académico, cubriendo las funcionalidades que actualmente no cuentan con respaldo visual.  
*(Las capturas ya existentes cubren mapa en vivo, estadísticas del recorrido, indicadores de movimiento y listado inicial de dispositivos BLE.)*

---

## Lista de capturas pendientes

### 1. Solicitud / concesión de permisos en Android (`Ubicación precisa` y `Dispositivos cercanos`)
- **Funcionalidad que demuestra:** Gestión real de permisos en tiempo de ejecución (`ACCESS_FINE_LOCATION`, `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`) y manejo de `Ubicación aproximada` (`LocationAccuracyStatus.reduced`).
- **Pasos para obtenerla:**
  1. Instalar la app desde cero (o limpiar datos de la app en Ajustes de Android).
  2. Abrir la app y capturar el diálogo del sistema solicitando **Ubicación precisa** y posteriormente el permiso de **Dispositivos cercanos** al pulsar **Escanear BLE**.
  3. *(Opcional)* Si se prueba con ubicación aproximada, capturar el banner amarillo con el botón **Ajustes**.

### 2. Hoja de detalle de dispositivo BLE y activación de seguimiento (`_showDeviceDetails`)
- **Funcionalidad que demuestra:** Visualización completa de nombre, MAC/UUID, RSSI en dBm, banda cualitativa de proximidad, nota orientativa de RSSI y selección del dispositivo como objetivo de seguimiento (`ToggleTrackedDevice`).
- **Pasos para obtenerla:**
  1. Con Bluetooth activo y periféricos BLE cercanos, pulsar **Escanear BLE**.
  2. Tocar un dispositivo de la lista para abrir el `ModalBottomSheet`.
  3. Tomar captura mostrando la ficha completa y el botón **Seguir dispositivo durante recorridos** (y/o el icono de marcador activo en la lista).

### 3. Recorrido activo con eventos en ruta y velocidad volviendo a `0.0 km/h` en reposo
- **Funcionalidad que demuestra:** Registro de trayectoria GPS en movimiento, actualización del contador `Detecciones BLE en ruta: N`, detección de cambio de movimiento/giro y restablecimiento de velocidad a `~0.0 km/h` al detenerse (`RefreshRestingSpeed`).
- **Pasos para obtenerla:**
  1. Con al menos un dispositivo BLE seleccionado para seguimiento, pulsar **Iniciar recorrido**.
  2. Caminar al exterior 1–2 minutos pasando cerca del dispositivo BLE seguido y girando el teléfono.
  3. Detenerse 5 segundos y capturar la pantalla principal mostrando la polilínea en el mapa, el marcador de inicio (`Icons.flag_circle`), marcadores BLE (`Icons.bluetooth_connected`), `Detecciones BLE en ruta >= 1` y velocidad `~0.0 km/h`.

### 4. Finalización de recorrido y confirmación real de guardado en SQLite
- **Funcionalidad que demuestra:** Cierre del recorrido activo, estado transitorio `Guardando...`, confirmación de almacenamiento local en SQLite (`tracks.db`) emitida únicamente tras completar `saveRecord` y navegación hacia el historial.
- **Pasos para obtenerla:**
  1. Pulsar **Finalizar recorrido**.
  2. Capturar el `SnackBar` inferior con el mensaje **`Recorrido guardado en SQLite.`** y la acción **`Ver historial`** una vez finalizada la escritura.

### 5. Lista del historial de recorridos (`/history` — `TrackHistoryPage`)
- **Funcionalidad que demuestra:** Consulta persistente en SQLite (`TrackStore.listRecords`) mostrando distancia, velocidad media, duración y conteos (`pts GPS`, `ev. sensores`, `det. BLE`).
- **Pasos para obtenerla:**
  1. Pulsar **Ver historial** en el `SnackBar` o el icono de historial en la barra superior.
  2. Capturar la lista con al menos un recorrido guardado mostrando sus contadores de GPS, sensores y BLE.

### 6. Reconstrucción del recorrido en detalle (`/history/:id` — `TrackDetailPage`)
- **Funcionalidad que demuestra:** Reconstrucción offline completa de la ruta sobre `FlutterMap`, marcadores de inicio/fin/BLE, resumen estadístico (`media` y `máxima`), lista de detecciones BLE georreferenciadas y lista de eventos de sensores (`motion_start`, `motion_stop`, `orientation_turn`).
- **Pasos para obtenerla:**
  1. Tocar el recorrido recién guardado en `/history`.
  2. Capturar la parte superior (mapa reconstruido + **Resumen estadístico**).
  3. Desplazar hacia abajo y tomar una segunda captura mostrando **Dispositivos BLE registrados en el recorrido** (con hora, RSSI y coordenadas) y **Eventos de sensores físicos**.

### 7. *(Opcional según hardware)* Tolerancia a ausencia de giroscopio o Bluetooth apagado
- **Funcionalidad que demuestra:** Degradación segura (`Giroscopio N/D`, `Bluetooth desactivado; se detuvo el escaneo BLE` o banner `Señal GPS débil`).
- **Pasos para obtenerla:**
  1. Desactivar Bluetooth durante un escaneo o probar en un equipo sin giroscopio físico.
  2. Capturar el indicador `Giroscopio N/D` o el aviso correspondiente en pantalla.
