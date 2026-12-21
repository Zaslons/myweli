import 'dart:convert';

import 'package:postgres/postgres.dart';

import '../appointments/booking_window.dart';
import '../providers_repository.dart';
import '../salon_time.dart';
import '../search_text.dart';
import '../slug.dart' show isReservedSlug;
import 'migrations.dart' show insertProviderAvailability;

/// The `providers` columns `updateProfile` syncs from the changes it is
/// given, in the same UPDATE as `data`, so a filter never disagrees with what
/// `updateProfile` wrote to the salon's page. Not every column that copies a
/// document field: `slug` never changes after creation, and `rating` has its
/// own writer, [PostgresProvidersRepository.updateRatings].
///
/// A column added here needs its case in
/// `test/providers/profile_filters_contract.dart`, which fails until it has
/// one. docs/design/provider-category-column.md §5.1 (decision 224).
///
/// `category` joined in B16.1: before it, a salon that changed its category
/// stayed listed under the old one (`query(category:)` reads the column).
const kProviderDocumentColumns = [
  'name',
  'description',
  'address',
  'commune',
  'category',
];

/// A search's text as a `LIKE` pattern: folded with `lower(unaccent(…))`
/// FIRST, its `\`, `%` and `_` escaped AFTER. The other order is a defect:
/// unaccent turns a full-width ＿ or ％ into `_` or `%`, which an escape run
/// before it never saw, and `q=＿` would list every salon. An uncorrelated
/// subquery, so Postgres builds it once per query, not once per row.
/// docs/design/consumer-search.md §3 (A4-api, decision 228).
const _searchPattern =
    r"(SELECT '%' || replace(replace(replace(lower(unaccent("
    r"CAST(@q AS text))), '\', '\\'), '%', '\%'), '_', '\_') || '%')";

/// One searched field against [_searchPattern]: its white space collapsed
/// with the class the search text was cleaned with (`@spaces`,
/// [kSearchSpaces]), then folded — the in-memory twin's [searchableText].
String _searchField(String column) =>
    "lower(unaccent(regexp_replace($column, CAST(@spaces AS text), ' ', 'g'))) "
    "LIKE $_searchPattern ESCAPE '\\'";

/// What `q` matches on Postgres: the salon's name, description, address and
/// commune columns, or the name of one of its active services, each on its
/// own, ignoring case and accents. The in-memory twin's
/// [salonMatchesSearch] is the same rule; `test/providers/search_contract.dart`
/// holds the two to it. Needs the `unaccent` extension (migration `0051`).
final kProviderSearchCondition =
    '(${_searchField('name')} OR ${_searchField('description')} '
    'OR ${_searchField('address')} OR ${_searchField('commune')} '
    'OR EXISTS (SELECT 1 FROM provider_services s '
    'WHERE s.provider_id = providers.id AND s.active '
    'AND ${_searchField('s.name')}))';

/// Discovery's order on Postgres: featured first, then rating, then the id
/// in byte order (`COLLATE "C"`), so equal salons never swap places between
/// two pages and the in-memory twin's `String.compareTo` agrees. A constant
/// so the Postgres suite can sort rows of its own choosing with it: the
/// tiebreak only shows when ties arrive out of id order, which salons
/// created through the repository never reliably do.
/// docs/design/consumer-search.md §3.1 (A4-api).
const kProviderDiscoveryOrder = 'featured DESC, rating DESC, id COLLATE "C"';

/// The admin Salons list's order on Postgres: rating first, then the id in
/// byte order, descending. Most salons are drafts with the same rating, and
/// Postgres promises no order among equals between two queries: without the
/// id, a salon could show on two pages of the list or on none. Descending,
/// so salons the app created (`provider_<microseconds>`) come newest first.
/// `COLLATE "C"` is the order Dart's `String.compareTo` gives, so the
/// in-memory twin agrees. A constant for the same reason as
/// [kProviderDiscoveryOrder]: the Postgres suite sorts rows of its own with
/// it. docs/design/admin-salons-list-owner.md §3.3.
const kProviderAdminListOrder = 'rating DESC, id COLLATE "C" DESC';

/// Postgres-backed [ProvidersRepository].
///
/// The provider core lives as a `jsonb` document (+ indexed columns for
/// filter/sort), but **services and availability are normalized** into their own
/// tables (migration `0005`). This repository **reassembles** the full provider
/// DTO — core `data` + `services` + `availability` — on every read, so the
/// contract, the slot engine, and the booking service are unchanged at their
/// boundary. List reads batch the catalogue lookups (`IN (…)`) → no N+1.
/// (Design: docs/design/provider-services-availability-backend.md.)
class PostgresProvidersRepository implements ProvidersRepository {
  PostgresProvidersRepository(this._pool);

  final Pool<void> _pool;

  /// Placeholder date for reconstructed `TimeSlot`s — only the time-of-day is
  /// significant (Abidjan is UTC+0; the slot engine uses hour/minute).
  static const _canonicalDate = '2024-01-01';

  @override
  Future<List<Map<String, dynamic>>> query({
    String? q,
    String? commune,
    String? category,
  }) async {
    // Discovery hides suspended providers AND unpublished drafts (T51),
    // and surfaces featured ones first.
    final conditions = <String>["status NOT IN ('suspended', 'draft')"];
    final parameters = <String, Object?>{};
    if (category != null && category.isNotEmpty) {
      conditions.add('category = @category');
      parameters['category'] = category;
    }
    if (commune != null && commune.isNotEmpty) {
      conditions.add('commune = @commune');
      parameters['commune'] = commune;
    }
    final text = cleanSearchText(q);
    if (text != null) {
      conditions.add(kProviderSearchCondition);
      parameters['q'] = text;
      parameters['spaces'] = kSearchSpaces;
    }
    final where = 'WHERE ${conditions.join(' AND ')}';
    final rows = await _pool.execute(
      Sql.named(
        'SELECT data, featured, status FROM providers $where '
        'ORDER BY $kProviderDiscoveryOrder',
      ),
      parameters: parameters,
    );
    final docs = rows.map(_withFlags).toList();
    if (docs.isEmpty) return docs;

    final ids = [for (final d in docs) d['id'] as String];
    final services = await _servicesByProvider(ids);
    final availability = await _availabilityByProvider(ids, {
      for (final d in docs) d['id'] as String: d['timezone'] as String?,
    });
    for (final d in docs) {
      final id = d['id'] as String;
      d['services'] = services[id] ?? const <Map<String, dynamic>>[];
      d['availability'] = availability[id] ?? _emptyAvailability(id);
    }
    return docs;
  }

  @override
  Future<List<Map<String, dynamic>>> byIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    // `= ANY` rather than a loop of [byId]: the hydration this serves resolves
    // a handful of salons at once, and looping would move the N+1 the clients
    // are shedding into the backend. No status filter — same as [byId]; the
    // callers that serve an anonymous caller ask `isPublicSalon`.
    final rows = await _pool.execute(
      Sql.named(
        'SELECT data, featured, status FROM providers WHERE id = ANY(@ids)',
      ),
      parameters: {'ids': ids.toSet().toList()},
    );
    final docs = rows.map(_withFlags).toList();
    if (docs.isEmpty) return docs;

    final found = [for (final d in docs) d['id'] as String];
    final services = await _servicesByProvider(found);
    final availability = await _availabilityByProvider(found, {
      for (final d in docs) d['id'] as String: d['timezone'] as String?,
    });
    for (final d in docs) {
      final id = d['id'] as String;
      d['services'] = services[id] ?? const <Map<String, dynamic>>[];
      d['availability'] = availability[id] ?? _emptyAvailability(id);
    }
    return docs;
  }

  @override
  Future<Map<String, dynamic>?> byId(String id) async {
    final result = await _pool.execute(
      Sql.named('SELECT data, featured, status FROM providers WHERE id = @id'),
      parameters: {'id': id},
    );
    if (result.isEmpty) return null;
    final doc = _withFlags(result.first);
    final services = await _servicesByProvider([id]);
    final availability = await _availabilityByProvider(
      [id],
      {id: doc['timezone'] as String?},
    );
    doc['services'] = services[id] ?? const <Map<String, dynamic>>[];
    doc['availability'] = availability[id] ?? _emptyAvailability(id);
    return doc;
  }

  @override
  Future<Map<String, dynamic>?> bySlug(String slug) async {
    final result = await _pool.execute(
      Sql.named(
        'SELECT id, data, featured, status FROM providers WHERE slug = @slug',
      ),
      parameters: {'slug': slug},
    );
    if (result.isEmpty) return null;
    final id = result.first.toColumnMap()['id'] as String;
    final doc = _withFlags(result.first);
    final services = await _servicesByProvider([id]);
    final availability = await _availabilityByProvider(
      [id],
      {id: doc['timezone'] as String?},
    );
    doc['services'] = services[id] ?? const <Map<String, dynamic>>[];
    doc['availability'] = availability[id] ?? _emptyAvailability(id);
    return doc;
  }

  // ---- writes (PR 2) --------------------------------------------------------

  @override
  Future<Map<String, dynamic>?> addService(
    String providerId,
    Map<String, dynamic> service,
  ) async {
    final rows = await _pool.execute(
      Sql.named(
        'INSERT INTO provider_services '
        '(id, provider_id, name, description, price, price_max, '
        'duration_minutes, duration_variants, artist_ids, active) '
        'VALUES (@id, @pid, @name, @desc, @price, @price_max, @dur, '
        '@variants:jsonb, @artists:jsonb, @active) RETURNING *',
      ),
      parameters: _serviceParams(providerId, service),
    );
    return _serviceDto(rows.first.toColumnMap());
  }

  /// The columns a service is written with, by [addService] and
  /// [replaceServices] alike.
  Map<String, Object?> _serviceParams(
    String providerId,
    Map<String, dynamic> service,
  ) => {
    'id': service['id'],
    'pid': providerId,
    'name': service['name'],
    'desc': service['description'] ?? '',
    'price': (service['price'] as num).toDouble(),
    'price_max': (service['priceMax'] as num?)?.toDouble(),
    'dur': (service['durationMinutes'] as num).toInt(),
    'variants': jsonEncode(service['durationVariants'] ?? const {}),
    'artists': jsonEncode(service['artistIds'] ?? const []),
    'active': service['active'] as bool? ?? true,
  };

  @override
  Future<Map<String, dynamic>?> updateService(
    String providerId,
    String serviceId,
    Map<String, dynamic> changes,
  ) async {
    final sets = <String>[];
    final params = <String, Object?>{'sid': serviceId, 'pid': providerId};
    void put(String key, String column, Object? value, {String cast = ''}) {
      sets.add('$column = @$key$cast');
      params[key] = value;
    }

    if (changes.containsKey('name')) put('name', 'name', changes['name']);
    if (changes.containsKey('description')) {
      put('desc', 'description', changes['description']);
    }
    if (changes.containsKey('price')) {
      put('price', 'price', (changes['price'] as num).toDouble());
    }
    if (changes.containsKey('priceMax')) {
      put('price_max', 'price_max', (changes['priceMax'] as num?)?.toDouble());
    }
    if (changes.containsKey('durationMinutes')) {
      put(
        'dur',
        'duration_minutes',
        (changes['durationMinutes'] as num).toInt(),
      );
    }
    if (changes.containsKey('durationVariants')) {
      put(
        'variants',
        'duration_variants',
        jsonEncode(changes['durationVariants']),
        cast: ':jsonb',
      );
    }
    if (changes.containsKey('artistIds')) {
      put(
        'artists',
        'artist_ids',
        jsonEncode(changes['artistIds']),
        cast: ':jsonb',
      );
    }
    if (changes.containsKey('active')) {
      put('active', 'active', changes['active']);
    }

    final sql = sets.isEmpty
        ? 'SELECT * FROM provider_services WHERE id = @sid AND provider_id = @pid'
        : 'UPDATE provider_services SET ${sets.join(', ')} '
              'WHERE id = @sid AND provider_id = @pid RETURNING *';
    final rows = await _pool.execute(Sql.named(sql), parameters: params);
    if (rows.isEmpty) return null;
    return _serviceDto(rows.first.toColumnMap());
  }

  @override
  Future<bool> deleteService(String providerId, String serviceId) async {
    final res = await _pool.execute(
      Sql.named(
        'DELETE FROM provider_services WHERE id = @sid AND provider_id = @pid',
      ),
      parameters: {'sid': serviceId, 'pid': providerId},
    );
    return res.affectedRows > 0;
  }

  /// One transaction: the salon's row locked, its services deleted, the
  /// given list inserted in order. docs/design/demo-reset-restore.md §5.2.
  ///
  /// **A plain `INSERT`, never an upsert.** `provider_services.id` is a
  /// global primary key, so an id another salon owns fails with 23505 and the
  /// whole transaction rolls back. An upsert would let a snapshot carrying
  /// another salon's service id take that service over (§6).
  ///
  /// **`created_at` keeps the given order:** strictly increasing, one
  /// microsecond apart, all before this transaction's `now()`, so a service
  /// added afterwards sorts after them (reads order by `created_at`).
  @override
  Future<List<Map<String, dynamic>>?> replaceServices(
    String providerId,
    List<Map<String, dynamic>> services,
  ) async {
    final found = await _pool.runTx<bool>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT 1 FROM providers WHERE id = @pid FOR UPDATE'),
        parameters: {'pid': providerId},
      );
      if (rows.isEmpty) return false;
      await tx.execute(
        Sql.named('DELETE FROM provider_services WHERE provider_id = @pid'),
        parameters: {'pid': providerId},
      );
      for (final (i, service) in services.indexed) {
        await tx.execute(
          Sql.named(
            'INSERT INTO provider_services '
            '(id, provider_id, name, description, price, price_max, '
            'duration_minutes, duration_variants, artist_ids, active, '
            'created_at) '
            'VALUES (@id, @pid, @name, @desc, @price, @price_max, @dur, '
            '@variants:jsonb, @artists:jsonb, @active, now() - @back:interval)',
          ),
          parameters: {
            ..._serviceParams(providerId, service),
            'back': Duration(microseconds: services.length - i),
          },
        );
      }
      return true;
    });
    if (!found) return null;
    // After the commit, through the pool, as [replaceAvailability] reads.
    return (await _servicesByProvider([providerId]))[providerId] ??
        <Map<String, dynamic>>[];
  }

  @override
  Future<Map<String, dynamic>?> replaceAvailability(
    String providerId,
    Map<String, dynamic> availability,
  ) async {
    // The salon's zone decides which calendar day a blocked instant names, on
    // the way in and on the way out. It rides `data`, not a column.
    final tzName = (await byId(providerId))?['timezone'] as String?;
    await _pool.runTx((tx) async {
      for (final t in const [
        'provider_working_hours',
        'provider_breaks',
        'provider_blocked_dates',
        'provider_availability',
      ]) {
        await tx.execute(
          Sql.named('DELETE FROM $t WHERE provider_id = @pid'),
          parameters: {'pid': providerId},
        );
      }
      await insertProviderAvailability(
        tx,
        providerId,
        availability,
        tzName: tzName,
      );
    });
    return (await _availabilityByProvider(
      [providerId],
      {providerId: tzName},
    ))[providerId];
  }

  @override
  Future<List<String>?> updateGallery(
    String providerId,
    List<String> imageUrls,
  ) {
    // `imageUrls` lives in the core `data` document; read-modify-write the whole
    // blob (it's stored as a JSON-string scalar, so jsonb operators don't
    // apply), atomically under a row lock.
    return _pool.runTx<List<String>?>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT data FROM providers WHERE id = @id FOR UPDATE'),
        parameters: {'id': providerId},
      );
      if (rows.isEmpty) return null;
      final data = _data(rows.first);
      data['imageUrls'] = imageUrls;
      await tx.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @id'),
        parameters: {'id': providerId, 'data': jsonEncode(data)},
      );
      return List<String>.from(imageUrls);
    });
  }

  @override
  Future<List<Map<String, dynamic>>?> updateBeforeAfters(
    String providerId,
    List<Map<String, dynamic>> beforeAfters,
  ) {
    // `beforeAfters` lives in the core `data` document; read-modify-write the
    // whole blob atomically under a row lock (same pattern as updateGallery).
    return _pool.runTx<List<Map<String, dynamic>>?>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT data FROM providers WHERE id = @id FOR UPDATE'),
        parameters: {'id': providerId},
      );
      if (rows.isEmpty) return null;
      final data = _data(rows.first);
      data['beforeAfters'] = beforeAfters;
      await tx.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @id'),
        parameters: {'id': providerId, 'data': jsonEncode(data)},
      );
      return [for (final e in beforeAfters) Map<String, dynamic>.from(e)];
    });
  }

  @override
  Future<Map<String, dynamic>?> updateDepositPolicy(
    String providerId,
    Map<String, dynamic> fields,
  ) {
    // Deposit-policy fields live in the core `data` document; merge them in via
    // an atomic read-modify-write (same pattern as updateGallery).
    return _pool.runTx<Map<String, dynamic>?>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT data FROM providers WHERE id = @id FOR UPDATE'),
        parameters: {'id': providerId},
      );
      if (rows.isEmpty) return null;
      final data = _data(rows.first);
      data.addAll(fields);
      await tx.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @id'),
        parameters: {'id': providerId, 'data': jsonEncode(data)},
      );
      return Map<String, dynamic>.from(fields);
    });
  }

  @override
  Future<Map<String, dynamic>?> updateProfile(
    String providerId,
    Map<String, dynamic> changes,
  ) {
    // Editable profile fields live in `data`; the columns of
    // [kProviderDocumentColumns] copy some of them for the filters and the
    // indexes → keep both in sync, in one UPDATE.
    return _pool.runTx<Map<String, dynamic>?>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT data FROM providers WHERE id = @id FOR UPDATE'),
        parameters: {'id': providerId},
      );
      if (rows.isEmpty) return null;
      final data = _data(rows.first);
      data.addAll(changes);
      final sets = <String>['data = @data:jsonb'];
      final params = <String, dynamic>{
        'id': providerId,
        'data': jsonEncode(data),
      };
      for (final col in kProviderDocumentColumns) {
        if (changes.containsKey(col)) {
          sets.add('$col = @$col');
          params[col] = changes[col];
        }
      }
      await tx.execute(
        Sql.named('UPDATE providers SET ${sets.join(', ')} WHERE id = @id'),
        parameters: params,
      );
      return data;
    });
  }

  @override
  Future<bool> updateRatings(
    String providerId, {
    required double rating,
    required int reviewCount,
    Map<String, ({double rating, int count})> artists = const {},
  }) {
    // Denormalized ratings live in `data` (+ the indexed `rating` column);
    // read-modify-write the whole blob atomically (like updateGallery).
    return _pool.runTx<bool>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT data FROM providers WHERE id = @id FOR UPDATE'),
        parameters: {'id': providerId},
      );
      if (rows.isEmpty) return false;
      final data = _data(rows.first);
      data['rating'] = rating;
      data['reviewCount'] = reviewCount;
      for (final a in (data['artists'] as List?) ?? const []) {
        final m = a as Map<String, dynamic>;
        final agg = artists[m['id']];
        if (agg != null) {
          m['rating'] = agg.rating;
          m['reviewCount'] = agg.count;
        }
      }
      await tx.execute(
        Sql.named(
          'UPDATE providers SET data = @data:jsonb, rating = @rating '
          'WHERE id = @id',
        ),
        parameters: {
          'id': providerId,
          'data': jsonEncode(data),
          'rating': rating,
        },
      );
      return true;
    });
  }

  @override
  Future<Map<String, dynamic>?> addArtist(
    String providerId,
    Map<String, dynamic> artist,
  ) => _mutateArtists(providerId, (artists) {
    artists.add(artist);
    return artist;
  });

  @override
  Future<Map<String, dynamic>?> updateArtist(
    String providerId,
    String artistId,
    Map<String, dynamic> changes,
  ) => _mutateArtists(providerId, (artists) {
    for (final a in artists) {
      if ((a as Map)['id'] == artistId) {
        a.addAll(changes);
        return Map<String, dynamic>.from(a);
      }
    }
    return null;
  });

  @override
  Future<bool> deleteArtist(String providerId, String artistId) async {
    final removed = await _mutateArtists(providerId, (artists) {
      final before = artists.length;
      artists.removeWhere((a) => (a as Map)['id'] == artistId);
      return artists.length < before ? <String, dynamic>{} : null;
    });
    return removed != null;
  }

  /// Read-modify-write `data.artists` atomically; [mutate] returns the result
  /// (or null = "not found", which aborts as a no-op).
  Future<Map<String, dynamic>?> _mutateArtists(
    String providerId,
    Map<String, dynamic>? Function(List<dynamic> artists) mutate,
  ) {
    return _pool.runTx<Map<String, dynamic>?>((tx) async {
      final rows = await tx.execute(
        Sql.named('SELECT data FROM providers WHERE id = @id FOR UPDATE'),
        parameters: {'id': providerId},
      );
      if (rows.isEmpty) return null;
      final data = _data(rows.first);
      final artists = (data['artists'] as List?) ?? <dynamic>[];
      final result = mutate(artists);
      if (result == null) return null;
      data['artists'] = artists;
      await tx.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @id'),
        parameters: {'id': providerId, 'data': jsonEncode(data)},
      );
      return result;
    });
  }

  // ---- assembly -------------------------------------------------------------

  Future<Map<String, List<Map<String, dynamic>>>> _servicesByProvider(
    List<String> ids,
  ) async {
    final (clause, params) = _inClause(ids);
    final rows = await _pool.execute(
      Sql.named(
        'SELECT * FROM provider_services WHERE provider_id IN $clause '
        'ORDER BY created_at',
      ),
      parameters: params,
    );
    final out = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      final m = r.toColumnMap();
      (out[m['provider_id'] as String] ??= []).add(_serviceDto(m));
    }
    return out;
  }

  Map<String, dynamic> _serviceDto(Map<String, dynamic> m) => {
    'id': m['id'],
    'name': m['name'],
    'description': m['description'],
    'price': (m['price'] as num).toDouble(),
    'priceMax': (m['price_max'] as num?)?.toDouble(),
    'durationMinutes': (m['duration_minutes'] as num).toInt(),
    'durationVariants': _json(m['duration_variants']) ?? const {},
    'providerId': m['provider_id'],
    'artistIds': _json(m['artist_ids']) ?? const [],
    'active': m['active'],
  };

  Future<Map<String, Map<String, dynamic>>> _availabilityByProvider(
    List<String> ids, [
    Map<String, String?> tzById = const {},
  ]) async {
    final (clause, params) = _inClause(ids);
    final buffers = await _pool.execute(
      Sql.named(
        'SELECT provider_id, buffer_minutes, booking_horizon_days, '
        'minimum_notice_minutes FROM provider_availability '
        'WHERE provider_id IN $clause',
      ),
      parameters: params,
    );
    final schedule = await _windows('provider_working_hours', clause, params);
    final breaks = await _windows('provider_breaks', clause, params);
    final blocked = await _blockedDates(clause, params, tzById);

    final out = <String, Map<String, dynamic>>{};
    for (final r in buffers) {
      final m = r.toColumnMap();
      final pid = m['provider_id'] as String;
      out[pid] = {
        'providerId': pid,
        'bufferMinutes': (m['buffer_minutes'] as num).toInt(),
        // A14d. Tolerant of a row written before migration 0031 backfilled it
        // — a NULL column must read as the default, not throw.
        'bookingHorizonDays':
            (m['booking_horizon_days'] as num?)?.toInt() ??
            kDefaultBookingHorizonDays,
        'minimumNoticeMinutes':
            (m['minimum_notice_minutes'] as num?)?.toInt() ??
            kDefaultMinimumNoticeMinutes,
        'weeklySchedule': schedule[pid] ?? const <String, dynamic>{},
        'breaks': breaks[pid] ?? const <String, dynamic>{},
        'blockedDates': blocked[pid] ?? const <String>[],
      };
    }
    return out;
  }

  /// `{providerId: {weekday: [TimeSlot]}}` for a working-hours / breaks table.
  Future<Map<String, Map<String, List<Map<String, dynamic>>>>> _windows(
    String table,
    String clause,
    Map<String, Object?> params,
  ) async {
    final withAvail = table == 'provider_working_hours';
    final rows = await _pool.execute(
      Sql.named(
        "SELECT provider_id, weekday, to_char(start_time, 'HH24:MI') AS s, "
        "to_char(end_time, 'HH24:MI') AS e"
        '${withAvail ? ', is_available' : ''} '
        'FROM $table WHERE provider_id IN $clause',
      ),
      parameters: params,
    );
    final out = <String, Map<String, List<Map<String, dynamic>>>>{};
    for (final r in rows) {
      final m = r.toColumnMap();
      final pid = m['provider_id'] as String;
      final wd = (m['weekday'] as num).toInt().toString();
      ((out[pid] ??= {})[wd] ??= []).add(
        _slot(
          m['s'] as String,
          m['e'] as String,
          (m['is_available'] as bool?) ?? true,
        ),
      );
    }
    return out;
  }

  /// The stored value is a calendar DAY (`blocked_date` is a `date`); the wire
  /// format is a `date-time`. So it is emitted as **salon midnight** for that
  /// day, which is what every reader converts back through `salonWallClock`.
  ///
  /// Emitting `<day>T00:00:00.000Z` — a UTC midnight — was correct only for a
  /// UTC+0 salon: at UTC-5 it converts back to 19:00 the PREVIOUS day, so the
  /// mirror image of the write bug this method's write half fixes.
  Future<Map<String, List<String>>> _blockedDates(
    String clause,
    Map<String, Object?> params,
    Map<String, String?> tzById,
  ) async {
    final rows = await _pool.execute(
      Sql.named(
        "SELECT provider_id, to_char(blocked_date, 'YYYY-MM-DD') AS d "
        'FROM provider_blocked_dates WHERE provider_id IN $clause',
      ),
      parameters: params,
    );
    final out = <String, List<String>>{};
    for (final r in rows) {
      final m = r.toColumnMap();
      final pid = m['provider_id'] as String;
      final day = DateTime.parse(m['d'] as String);
      (out[pid] ??= []).add(
        salonWallClockToUtc(
          day.year,
          day.month,
          day.day,
          0,
          tzById[pid],
        ).toIso8601String(),
      );
    }
    return out;
  }

  Map<String, dynamic> _slot(String start, String end, bool isAvailable) => {
    'startTime': '${_canonicalDate}T$start:00.000Z',
    'endTime': '${_canonicalDate}T$end:00.000Z',
    'isAvailable': isAvailable,
  };

  Map<String, dynamic> _emptyAvailability(String id) => {
    'providerId': id,
    'bufferMinutes': 0,
    // The read above iterates the provider_availability rowset, so a salon
    // with no row never reaches it and lands here instead. Without these two
    // the SAME salon would answer with a window or without one depending on
    // whether it had ever saved availability.
    'bookingHorizonDays': kDefaultBookingHorizonDays,
    'minimumNoticeMinutes': kDefaultMinimumNoticeMinutes,
    'weeklySchedule': const <String, dynamic>{},
    'breaks': const <String, dynamic>{},
    'blockedDates': const <String>[],
  };

  /// `(IN-clause, params)` with one placeholder per id (avoids array-typing).
  (String, Map<String, Object?>) _inClause(List<String> ids) {
    final names = <String>[];
    final params = <String, Object?>{};
    for (var i = 0; i < ids.length; i++) {
      names.add('@p$i');
      params['p$i'] = ids[i];
    }
    return ('(${names.join(', ')})', params);
  }

  /// `jsonb` decodes to a Map/List via the driver; tolerate a String too.
  Map<String, dynamic> _data(ResultRow row) {
    final data = row.toColumnMap()['data'];
    if (data is String) return jsonDecode(data) as Map<String, dynamic>;
    return Map<String, dynamic>.from(data as Map);
  }

  /// The provider `data` doc with the real `featured`/`status` columns merged in.
  Map<String, dynamic> _withFlags(ResultRow row) {
    final doc = _data(row);
    final m = row.toColumnMap();
    doc['featured'] = m['featured'] ?? false;
    doc['status'] = m['status'] ?? 'active';
    return doc;
  }

  Object? _json(Object? v) => v is String ? jsonDecode(v) : v;

  @override
  Future<Map<String, dynamic>> createSalon({
    required String name,
    required String category,
    required String phoneNumber,
    String? address,
  }) async {
    final id = 'provider_${DateTime.now().microsecondsSinceEpoch}';
    var slug = slugifySalonName(name);
    var n = 2;
    // Reserved slugs (multi-pays MP1): taxonomy roots / city slugs / web
    // routes are never claimable — « Coiffure » becomes coiffure-2.
    while (isReservedSlug(slug) || await bySlug(slug) != null) {
      slug = '${slugifySalonName(name)}-${n++}';
    }
    final salon = draftSalonDocument(
      id: id,
      slug: slug,
      name: name,
      category: category,
      phoneNumber: phoneNumber,
      address: address,
    );
    await _pool.execute(
      Sql.named(
        'INSERT INTO providers '
        '(id, slug, category, commune, rating, name, description, address, '
        'status, data) '
        "VALUES (@id, @slug, @category, NULL, 0, @name, '', @address, "
        "'draft', @data:jsonb)",
      ),
      parameters: {
        'id': id,
        'slug': slug,
        'category': category,
        'name': name,
        'address': address ?? '',
        'data': jsonEncode(salon),
      },
    );
    return salon;
  }

  @override
  Future<Map<String, dynamic>?> setStatus(
    String providerId,
    String status,
  ) async {
    // One statement each, so the status and its `suspended_from` can never
    // disagree. In an UPDATE every right-hand side reads the row as it was,
    // so the CASE sees the status BEFORE this write: a salon already
    // suspended keeps the first value (§3.4), anything else records itself.
    // Under a concurrent suspension, Postgres re-reads the row it waited for
    // and re-evaluates the CASE on it, so the second of two suspensions keeps
    // the first one's value there too.
    final r = await _pool.execute(
      Sql.named(
        status == 'suspended'
            ? 'UPDATE providers SET suspended_from = CASE '
                  "WHEN status = 'suspended' THEN suspended_from "
                  'ELSE status END, '
                  "status = 'suspended' "
                  'WHERE id = @id RETURNING id'
            : 'UPDATE providers SET status = @s, suspended_from = NULL '
                  'WHERE id = @id RETURNING id',
      ),
      parameters: {'id': providerId, if (status != 'suspended') 's': status},
    );
    if (r.isEmpty) return null;
    return byId(providerId);
  }

  @override
  Future<Map<String, dynamic>?> compareAndSetStatus(
    String providerId, {
    required String from,
    required String to,
  }) async {
    checkStatusSwap(from, to);
    // The WHERE carries the status the caller expects: under a concurrent
    // writer, Postgres re-reads the row it waited for, the WHERE no longer
    // matches, and nothing is written. Neither status is `suspended`, so
    // `suspended_from` has nothing to remember.
    final r = await _pool.execute(
      Sql.named(
        'UPDATE providers SET status = @to, suspended_from = NULL '
        'WHERE id = @id AND status = @from RETURNING id',
      ),
      parameters: {'id': providerId, 'from': from, 'to': to},
    );
    if (r.isEmpty) return null;
    return byId(providerId);
  }

  @override
  Future<String?> suspendedFrom(String providerId) async {
    // Read through the status: an older image (a rollback) lifting a
    // suspension never heard of the column and leaves it set. Only a running
    // suspension's value means anything.
    final r = await _pool.execute(
      Sql.named(
        "SELECT CASE WHEN status = 'suspended' THEN suspended_from END "
        'AS f FROM providers WHERE id = @id',
      ),
      parameters: {'id': providerId},
    );
    if (r.isEmpty) return null;
    return r.first.toColumnMap()['f'] as String?;
  }

  @override
  Future<Map<String, dynamic>?> liftSuspension(
    String providerId, {
    required String to,
  }) async {
    checkLiftTarget(to);
    final r = await _pool.execute(
      Sql.named(
        'UPDATE providers SET status = @to, suspended_from = NULL '
        "WHERE id = @id AND status = 'suspended' RETURNING id",
      ),
      parameters: {'id': providerId, 'to': to},
    );
    if (r.isEmpty) return null;
    return byId(providerId);
  }

  @override
  Future<Map<String, dynamic>?> setFeatured(
    String providerId,
    bool featured,
  ) async {
    final r = await _pool.execute(
      Sql.named(
        'UPDATE providers SET featured = @f WHERE id = @id RETURNING id',
      ),
      parameters: {'id': providerId, 'f': featured},
    );
    if (r.isEmpty) return null;
    return byId(providerId);
  }

  @override
  Future<({List<Map<String, dynamic>> items, int total})> listForAdmin({
    String? status,
    String? q,
    int page = 1,
    int pageSize = 20,
  }) async {
    final conditions = <String>[];
    final params = <String, Object?>{};
    if (status != null && status.isNotEmpty) {
      conditions.add('status = @status');
      params['status'] = status;
    }
    if (q != null && q.isNotEmpty) {
      conditions.add('(name ILIKE @q OR address ILIKE @q)');
      params['q'] = '%$q%';
    }
    final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
    final count = await _pool.execute(
      Sql.named('SELECT COUNT(*)::int AS n FROM providers $where'),
      parameters: params,
    );
    final rows = await _pool.execute(
      Sql.named(
        'SELECT data, featured, status FROM providers $where '
        'ORDER BY $kProviderAdminListOrder LIMIT @ps OFFSET @off',
      ),
      parameters: {...params, 'ps': pageSize, 'off': (page - 1) * pageSize},
    );
    return (
      items: rows.map(_withFlags).toList(),
      total: count.first.toColumnMap()['n'] as int,
    );
  }
}
