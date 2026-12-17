import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../core/errors/app_exceptions.dart' as app;
import '../models/business_card.dart';

/// Локальная БД визиток (sqflite).
/// Все данные остаются в песочнице приложения: /data/data/<pkg>/databases.
class CardDatabase {
  CardDatabase({DatabaseFactory? factory})
      : _factory = factory ?? databaseFactory;

  final DatabaseFactory _factory;

  static const String dbName = 'vc_contacts.db';
  static const int dbVersion = 13;

  Database? _db;

  Future<Database> get database async {
    final existing = _db;
    if (existing != null && existing.isOpen) return existing;
    try {
      final path = p.join(await getDatabasesPath(), dbName);
      final db = await _factory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: dbVersion,
          onCreate: _onCreate,
          onUpgrade: (db, oldVersion, newVersion) async {
            // Миграции добавляются последовательно: v1 -> v2 -> ...
            if (oldVersion < 2) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN otherText TEXT NOT NULL '
                "DEFAULT ''",
              );
            }
            if (oldVersion < 4) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN extraPhones TEXT NOT NULL '
                "DEFAULT '[]'",
              );
              await db.execute(
                'ALTER TABLE cards ADD COLUMN telegram TEXT NOT NULL '
                "DEFAULT ''",
              );
            }
            if (oldVersion < 3) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN event TEXT NOT NULL '
                "DEFAULT ''",
              );
              await db.execute(
                'ALTER TABLE cards ADD COLUMN ocrText TEXT NOT NULL '
                "DEFAULT ''",
              );
              await db
                  .execute('ALTER TABLE cards ADD COLUMN cardImagePath TEXT');
              await db
                  .execute('ALTER TABLE cards ADD COLUMN ownerImagePath TEXT');
              await db.execute(
                'ALTER TABLE cards ADD COLUMN verified INTEGER NOT NULL '
                'DEFAULT 0',
              );
            }
            if (oldVersion < 5) {
              await db
                  .execute('ALTER TABLE cards ADD COLUMN voiceNotePath TEXT');
              await db.execute(
                'ALTER TABLE cards ADD COLUMN voiceNoteDurationMs INTEGER '
                'NOT NULL DEFAULT 0',
              );
            }
            if (oldVersion < 6) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN tags TEXT NOT NULL '
                "DEFAULT '[]'",
              );
            }
            if (oldVersion < 7) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN myVcard INTEGER NOT NULL '
                'DEFAULT 0',
              );
            }
            if (oldVersion < 8) {
              await _createDuplicateBlocksTable(db);
            }
            if (oldVersion < 9) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN extraEmails TEXT NOT NULL '
                "DEFAULT '[]'",
              );
              await db.execute(
                'ALTER TABLE cards ADD COLUMN extraCompanies TEXT NOT NULL '
                "DEFAULT '[]'",
              );
            }
            if (oldVersion < 10) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN isDeleted INTEGER NOT NULL '
                'DEFAULT 0',
              );
              await db.execute(
                'CREATE INDEX IF NOT EXISTS idx_cards_deleted '
                'ON cards(isDeleted)',
              );
            }
            if (oldVersion < 11) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN rootId TEXT',
              );
              await db.execute(
                'ALTER TABLE cards ADD COLUMN versionNumber INTEGER NOT NULL '
                'DEFAULT 1',
              );
              await db.execute(
                'ALTER TABLE cards ADD COLUMN validFrom INTEGER',
              );
              await db.execute(
                'ALTER TABLE cards ADD COLUMN validTo INTEGER',
              );
              await db.execute('''
                UPDATE cards
                SET rootId = id,
                    versionNumber = 1,
                    validFrom = createdAt,
                    validTo = CASE
                      WHEN isDeleted = 1 THEN updatedAt
                      ELSE NULL
                    END
              ''');
              await _createVersionIndexes(db);
            }
            if (oldVersion < 12) {
              await db.execute(
                'ALTER TABLE cards ADD COLUMN favorite INTEGER NOT NULL '
                'DEFAULT 0',
              );
            }
            if (oldVersion < 13) {
              // Старые частичные/одноколоночные индексы не давали SQLite
              // читать только текущие версии в нужном порядке: план запроса
              // выбирал idx_cards_deleted и сортировал все строки (включая
              // историю) во временном B-дереве. Пересоздаём индексы под
              // реальные запросы списка, выверки и удалённых.
              await db.execute('DROP INDEX IF EXISTS idx_cards_current');
              await db.execute('DROP INDEX IF EXISTS idx_cards_deleted');
              await _createVersionIndexes(db);
              await db.execute(
                'CREATE INDEX IF NOT EXISTS idx_cards_deleted '
                'ON cards(isDeleted, updatedAt)',
              );
            }
          },
        ),
      );
      _db = db;
      return db;
    } on Exception catch (e) {
      // StateError — Error, кубиты ловят только Exception: бросаем
      // наше AppException-исключение, иначе сбой БД уронит приложение.
      throw app.DatabaseException(
        'Не удалось открыть локальную БД: $e',
        userMessage: 'Ошибка локального хранилища',
        cause: e,
      );
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE cards (
        id        TEXT PRIMARY KEY,
        rootId    TEXT,
        versionNumber INTEGER NOT NULL DEFAULT 1,
        validFrom INTEGER,
        validTo   INTEGER,
        fullName  TEXT NOT NULL DEFAULT '',
        position  TEXT NOT NULL DEFAULT '',
        company   TEXT NOT NULL DEFAULT '',
        phone     TEXT NOT NULL DEFAULT '',
        phoneRaw  TEXT NOT NULL DEFAULT '',
        extraPhones TEXT NOT NULL DEFAULT '[]',
        telegram  TEXT NOT NULL DEFAULT '',
        email     TEXT NOT NULL DEFAULT '',
        extraEmails TEXT NOT NULL DEFAULT '[]',
        extraCompanies TEXT NOT NULL DEFAULT '[]',
        website   TEXT NOT NULL DEFAULT '',
        address   TEXT NOT NULL DEFAULT '',
        notes     TEXT NOT NULL DEFAULT '',
        voiceNotePath TEXT,
        voiceNoteDurationMs INTEGER NOT NULL DEFAULT 0,
        tags TEXT NOT NULL DEFAULT '[]',
        otherText TEXT NOT NULL DEFAULT '',
        event     TEXT NOT NULL DEFAULT '',
        ocrText   TEXT NOT NULL DEFAULT '',
        photoPath TEXT,
        cardImagePath TEXT,
        ownerImagePath TEXT,
        verified  INTEGER NOT NULL DEFAULT 0,
        myVcard   INTEGER NOT NULL DEFAULT 0,
        favorite  INTEGER NOT NULL DEFAULT 0,
        isDeleted INTEGER NOT NULL DEFAULT 0,
        createdAt INTEGER NOT NULL,
        updatedAt INTEGER NOT NULL
      )
    ''');
    // Индексы под штатные сценарии: быстрый поиск и сортировка
    await db.execute('CREATE INDEX idx_cards_name ON cards(fullName)');
    await db.execute('CREATE INDEX idx_cards_updated ON cards(updatedAt)');
    await db.execute(
      'CREATE INDEX idx_cards_deleted ON cards(isDeleted, updatedAt)',
    );
    await _createVersionIndexes(db);
    await _createDuplicateBlocksTable(db);
  }

  Future<void> _createVersionIndexes(Database db) async {
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS ux_cards_current_root
      ON cards(rootId) WHERE validTo IS NULL
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS ux_cards_root_version
      ON cards(rootId, versionNumber)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_cards_history
      ON cards(rootId, validFrom)
    ''');
    // Основной список: только текущие неудалённые версии, уже
    // упорядоченные по updatedAt — без временной сортировки SQLite.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_cards_current
      ON cards(isDeleted, validTo, updatedAt)
    ''');
    // Режим выверки: тот же запрос с дополнительным фильтром verified.
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_cards_current_verified
      ON cards(isDeleted, validTo, verified, updatedAt)
    ''');
  }

  /// Пары карточек, которые пользователь явно пометил как «не дубли».
  /// Хранятся канонические пары: cardA < cardB.
  Future<void> _createDuplicateBlocksTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS duplicate_blocks (
        cardA     TEXT NOT NULL,
        cardB     TEXT NOT NULL,
        createdAt INTEGER NOT NULL,
        PRIMARY KEY (cardA, cardB)
      )
    ''');
  }

  /// Ключ пары для сравнения в памяти: порядок id не важен.
  static String duplicatePairKey(String first, String second) {
    final ids = [first, second]..sort();
    return '${ids[0]}\u0000${ids[1]}';
  }

  Future<int> insertCard(BusinessCard card, {bool clearMyVcard = false}) async {
    final db = await database;
    if (!clearMyVcard) {
      return db.insert(
        'cards',
        card.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    // Флаг MyVcard уникален: снимаем его со всех и ставим текущей карточке
    // в одной транзакции, чтобы не осталось двух «моих» визиток.
    return db.transaction((txn) async {
      await txn.update('cards', {'myVcard': 0});
      return txn.insert(
        'cards',
        card.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<int> updateCard(
    BusinessCard card, {
    bool clearMyVcard = false,
  }) async {
    final db = await database;
    if (!clearMyVcard) {
      return db.update(
        'cards',
        card.toMap(),
        where: 'id = ?',
        whereArgs: [card.id],
      );
    }
    return db.transaction((txn) async {
      await txn.update('cards', {'myVcard': 0});
      return txn.update(
        'cards',
        card.toMap(),
        where: 'id = ?',
        whereArgs: [card.id],
      );
    });
  }

  /// Закрывает текущую версию и атомарно вставляет новую.
  Future<void> replaceWithNewVersion({
    required String oldId,
    required DateTime replacedAt,
    required BusinessCard next,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      final updated = await txn.update(
        'cards',
        {
          'validTo': replacedAt.millisecondsSinceEpoch,
          'myVcard': 0,
        },
        where: 'id = ? AND validTo IS NULL AND isDeleted = 0',
        whereArgs: [oldId],
      );
      if (updated != 1) {
        throw const app.DatabaseException(
          'Карточка уже изменена или удалена',
          userMessage: 'Карточка уже изменена в другой операции',
        );
      }
      if (next.myVcard) {
        await txn.update('cards', {'myVcard': 0});
      }
      await txn.insert('cards', next.toMap());
    });
  }

  /// Soft-delete: закрывает интервал текущей версии и ставит isDeleted.
  /// Строка и медиа остаются в БД/данных приложения.
  Future<int> deleteCard(String id) async {
    final db = await database;
    return db.update(
      'cards',
      {
        'isDeleted': 1,
        'myVcard': 0,
        'validTo': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ? AND validTo IS NULL',
      whereArgs: [id],
    );
  }

  /// Текущие удалённые карточки (для экрана «Показать удалённые»).
  Future<List<BusinessCard>> getDeletedCards() async {
    final db = await database;
    final rows = await db.query(
      'cards',
      where: 'isDeleted = 1',
      orderBy: 'updatedAt DESC',
    );
    return rows.map(BusinessCard.fromMap).toList();
  }

  /// Восстанавливает удалённую карточку: снимает isDeleted и снова
  /// открывает интервал текущей версии.
  Future<int> restoreDeletedCard(String id) async {
    final db = await database;
    return db.update(
      'cards',
      {
        'isDeleted': 0,
        'validTo': null,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ? AND isDeleted = 1',
      whereArgs: [id],
    );
  }

  /// Запоминает, что пара карточек — не дубли.
  Future<void> addDuplicateBlock(String first, String second) async {
    final db = await database;
    final ids = [first, second]..sort();
    await db.insert(
      'duplicate_blocks',
      {
        'cardA': ids[0],
        'cardB': ids[1],
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// Все пары, помеченные пользователем как «не дубли».
  Future<Set<String>> duplicateBlockKeys() async {
    final db = await database;
    final rows = await db.query('duplicate_blocks');
    return {
      for (final row in rows)
        duplicatePairKey(row['cardA'] as String, row['cardB'] as String),
    };
  }

  Future<BusinessCard?> getCardById(String id) async {
    final db = await database;
    final rows = await db.query('cards', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return BusinessCard.fromMap(rows.first);
  }

  Future<BusinessCard?> getCurrentCardById(String id) async {
    final db = await database;
    final rows = await db.query(
      'cards',
      where: 'id = ? AND validTo IS NULL AND isDeleted = 0',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return BusinessCard.fromMap(rows.first);
  }

  Future<List<BusinessCard>> getHistory(String rootId) async {
    final db = await database;
    final rows = await db.query(
      'cards',
      where: 'rootId = ?',
      whereArgs: [rootId],
      orderBy: 'versionNumber ASC',
    );
    return rows.map(BusinessCard.fromMap).toList();
  }

  /// Список с необязательным поиском по имени, компании, должности,
  /// мероприятию, телефонам, Telegram, email, сайту и адресу.
  Future<List<BusinessCard>> getCards({
    String? query,
    bool? verified,
    bool includeDeleted = false,
    bool includeHistory = false,
  }) async {
    final db = await database;
    final where = <String>[];
    if (!includeDeleted) where.add('isDeleted = 0');
    if (!includeHistory) where.add('validTo IS NULL');
    final args = <Object?>[];
    if (verified != null) {
      where.add('verified = ?');
      args.add(verified ? 1 : 0);
    }
    final rows = await db.query(
      'cards',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updatedAt DESC',
    );
    final cards = rows.map(BusinessCard.fromMap).toList();
    final q = query?.trim() ?? '';
    if (q.isEmpty) return cards;
    // Фильтруем в Dart: SQLite LIKE без ICU не приводит регистр кириллицы,
    // а поиск должен одинаково находить «Конференция» и «конференция».
    return cards.where((c) => c.matchesQuery(q)).toList();
  }

  Future<int> count() async {
    final db = await database;
    final res = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM cards '
      'WHERE isDeleted = 0 AND validTo IS NULL',
    );
    return Sqflite.firstIntValue(res) ?? 0;
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
