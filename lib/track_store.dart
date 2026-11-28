import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'track_domain.dart';

class TrackStore {
  TrackStore({Database? customDatabase}) : _database = customDatabase;

  static final TrackStore instance = TrackStore();
  Database? _database;

  static Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tracks(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        started_at TEXT NOT NULL,
        ended_at TEXT NOT NULL,
        duration_s INTEGER NOT NULL DEFAULT 0,
        distance_m REAL NOT NULL,
        avg_speed_kmh REAL NOT NULL DEFAULT 0,
        max_speed_kmh REAL NOT NULL DEFAULT 0,
        points_json TEXT NOT NULL,
        motion_events_json TEXT NOT NULL DEFAULT '[]',
        ble_detections_json TEXT NOT NULL DEFAULT '[]'
      )
    ''');
  }

  static Future<void> migrateSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      final cols = await db.rawQuery('PRAGMA table_info(tracks)');
      final names = cols.map((r) => r['name'] as String? ?? '').toSet();
      Future<void> addCol(String col, String ddl) async {
        if (!names.contains(col)) {
          await db.execute('ALTER TABLE tracks ADD COLUMN $col $ddl');
        }
      }

      await addCol('duration_s', 'INTEGER NOT NULL DEFAULT 0');
      await addCol('avg_speed_kmh', 'REAL NOT NULL DEFAULT 0');
      await addCol('max_speed_kmh', 'REAL NOT NULL DEFAULT 0');
      await addCol('motion_events_json', "TEXT NOT NULL DEFAULT '[]'");
      await addCol('ble_detections_json', "TEXT NOT NULL DEFAULT '[]'");
    }
  }

  Future<Database> get db async {
    if (_database != null) return _database!;
    final dir = await getApplicationDocumentsDirectory();
    _database = await openDatabase(
      p.join(dir.path, 'tracks.db'),
      version: 2,
      onCreate: (database, _) => createSchema(database),
      onUpgrade: migrateSchema,
    );
    return _database!;
  }

  Future<SavedTrackRecord> saveRecord(SavedTrackRecord record) async {
    final database = await db;
    final map = record.toMap()..remove('id');
    final id = await database.insert('tracks', map);
    return SavedTrackRecord(
      id: id,
      startedAt: record.startedAt,
      endedAt: record.endedAt,
      distanceMeters: record.distanceMeters,
      averageSpeedKmh: record.averageSpeedKmh,
      maxSpeedKmh: record.maxSpeedKmh,
      points: record.points,
      motionEvents: record.motionEvents,
      bleDetections: record.bleDetections,
    );
  }

  Future<List<SavedTrackRecord>> listRecords() async {
    final rows = await (await db).query('tracks', orderBy: 'id DESC');
    return rows.map(SavedTrackRecord.fromMap).toList(growable: false);
  }

  Future<SavedTrackRecord?> getById(int id) async {
    final rows = await (await db).query(
      'tracks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return SavedTrackRecord.fromMap(rows.first);
  }
}
