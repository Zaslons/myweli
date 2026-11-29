-- The salon purge's before/after fingerprint (B0.24,
-- docs/design/deleted-owner-salon-purge.md §6.6 steps 3 and 5).
--
-- READ-ONLY. Run it twice around one maintenance run and compare the two
-- outputs with `salon_purge_fingerprint_compare.py`. It prints hashes, counts,
-- the newest created/updated time, and salon KEYS — `left(md5(id), 10)` —
-- never an id, a name, an address or a phone.
--
-- psql only (it uses \gexec and \if), through `salon_purge_fingerprint.sh`
-- for production. Lines, `|`-separated:
--   meta|now|<the server's now()>
--   guard|read_only|on            the transaction cannot write
--   guard|probe|25006             a probe UPDATE was refused
--   guard|uncovered|<table>       a table reaches a salon by a foreign key and
--                                 is not hashed: the compare refuses the read
--   A|targets|<keys>              the salons the purge takes tonight, by its own
--                                 predicate (not active, ownerless), sorted
--   A|<what>|*|<rows>|<md5>       what the purge reaches outside a salon
--   S|<table>|<key>|<rows>|<md5>|<newest>   one salon's rows in one table
--   G|<table>|*|<rows>|<md5>|<newest>       the whole table
-- The compare also refuses a read with no `meta|end` line (cut short).

\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
\pset fieldsep '|'
\pset null ''

SET TimeZone = 'UTC';
SET statement_timeout = '60s';
BEGIN READ ONLY;

SELECT 'meta', 'now', now();
SELECT 'guard', 'read_only', current_setting('transaction_read_only');

-- The probe: a write that would change nothing even if it ran. Refused with
-- 25006 in a read-only transaction; anything else stops the read here.
SAVEPOINT probe;
\set ON_ERROR_STOP off
UPDATE providers SET id = id WHERE false;
\set probe_failed :ERROR
\set probe_state :LAST_ERROR_SQLSTATE
\set ON_ERROR_STOP on
ROLLBACK TO SAVEPOINT probe;
\if :probe_failed
SELECT 'guard', 'probe', :'probe_state';
\else
\echo 'guard|probe|WRITE ALLOWED — stopping'
SELECT 1 / 0;
\endif

-- The salons the purge would take: its rehearsal predicate
-- (postgres_salon_purge_repository.dart `_ownerless`, not `active`).
SELECT 'A', 'targets', coalesce(string_agg(k, ',' ORDER BY k), '')
FROM (
  SELECT left(md5(p.id), 10) AS k FROM providers p
  WHERE p.status <> 'active'
    AND NOT EXISTS (SELECT 1 FROM provider_users u WHERE u.provider_id = p.id)
    AND NOT EXISTS (SELECT 1 FROM provider_members m WHERE m.provider_id = p.id
                    AND m.role = 'owner' AND m.status = 'active')
    AND NOT EXISTS (SELECT 1 FROM demo_snapshot d WHERE d.provider_id = p.id)
) t;

-- Every table with a provider_id, per salon and whole. The table list comes
-- from the catalogue, so a new one is hashed without an edit here.
SELECT format(
  $q$SELECT 'S', %L, left(md5(x.provider_id), 10), count(*), md5(string_agg(x::text, ',' ORDER BY x::text)), %s FROM %I x GROUP BY x.provider_id ORDER BY 3$q$,
  t.table_name, t.newest, t.table_name)
FROM (
  SELECT c.table_name,
    CASE
      WHEN bool_or(c2.column_name = 'created_at') AND bool_or(c2.column_name = 'updated_at')
        THEN 'max(greatest(x.created_at, x.updated_at))'
      WHEN bool_or(c2.column_name = 'created_at') THEN 'max(x.created_at)'
      WHEN bool_or(c2.column_name = 'updated_at') THEN 'max(x.updated_at)'
      ELSE 'NULL' END AS newest
  FROM information_schema.columns c
  JOIN information_schema.columns c2
    ON c2.table_schema = c.table_schema AND c2.table_name = c.table_name
  JOIN information_schema.tables tb
    ON tb.table_schema = c.table_schema AND tb.table_name = c.table_name
   AND tb.table_type = 'BASE TABLE'
  WHERE c.table_schema = 'public' AND c.column_name = 'provider_id'
  GROUP BY c.table_name
) t ORDER BY t.table_name
\gexec

-- The children that reach a salon through a booking, a review or a client
-- card: the purge's own joins (its per-salon counts).
SELECT 'S', 'review_reports', left(md5(r.provider_id), 10), count(*),
  md5(string_agg(rr::text, ',' ORDER BY rr::text)), max(rr.created_at)
FROM review_reports rr JOIN reviews r ON r.id = rr.review_id
GROUP BY r.provider_id ORDER BY 3;
SELECT 'S', 'appointment_reminders', left(md5(a.provider_id), 10), count(*),
  md5(string_agg(ar::text, ',' ORDER BY ar::text)), NULL
FROM appointment_reminders ar JOIN appointments a ON a.id = ar.appointment_id
GROUP BY a.provider_id ORDER BY 3;
SELECT 'S', 'disputes', left(md5(a.provider_id), 10), count(*),
  md5(string_agg(d::text, ',' ORDER BY d::text)), max(d.created_at)
FROM disputes d JOIN appointments a ON a.id = d.appointment_id
GROUP BY a.provider_id ORDER BY 3;
SELECT 'S', 'salon_client_notes', left(md5(c.provider_id), 10), count(*),
  md5(string_agg(n::text, ',' ORDER BY n::text)), max(n.created_at)
FROM salon_client_notes n JOIN salon_clients c ON c.id = n.client_id
GROUP BY c.provider_id ORDER BY 3;

-- The team's feed rows about a salon: its id is the route's last parameter,
-- matched as an exact suffix, as the purge does (ids hold `_`).
SELECT 'S', 'notifications', left(md5(p.id), 10), count(*),
  md5(string_agg(n::text, ',' ORDER BY n::text)), max(n.created_at)
FROM notifications n
JOIN providers p ON right(n.route, length('?salon=' || p.id)) = '?salon=' || p.id
GROUP BY p.id ORDER BY 3;

-- MyWeli's decision log about a salon, its bookings, disputes and reviews.
SELECT 'S', 'audit_log', left(md5(k.pid), 10), count(*),
  md5(string_agg(l::text, ',' ORDER BY l::text)), max(l.created_at)
FROM audit_log l
JOIN (
  SELECT p.id AS tid, 'provider' AS tt, p.id AS pid FROM providers p
  UNION ALL SELECT a.id, 'appointment', a.provider_id FROM appointments a
  UNION ALL SELECT d.id, 'dispute', a.provider_id
            FROM disputes d JOIN appointments a ON a.id = d.appointment_id
  UNION ALL SELECT r.id, 'review', r.provider_id FROM reviews r
) k ON l.target_type = k.tt AND l.target_id = k.tid
GROUP BY k.pid ORDER BY 3;

-- What the purge reaches outside any one salon (§6.3 steps 7–8): every written
-- reason in MyWeli's log, and every Clients search text still kept.
SELECT 'A', 'audit_reasons', '*', count(*),
  md5(coalesce(string_agg(l::text, ',' ORDER BY l::text), ''))
FROM audit_log l WHERE l.reason IS NOT NULL;
SELECT 'A', 'search_text', '*', count(*),
  md5(coalesce(string_agg(l::text, ',' ORDER BY l::text), ''))
FROM provider_audit_log l
WHERE l.action = 'clients.list' AND jsonb_typeof(l.meta) = 'object'
  AND l.meta ? 'query';

-- Every hashed table, whole.
SELECT format(
  $q$SELECT 'G', %L, '*', count(*), md5(coalesce(string_agg(x::text, ',' ORDER BY x::text), '')), %s FROM %I x$q$,
  t.table_name, t.newest, t.table_name)
FROM (
  SELECT tb.table_name,
    CASE
      WHEN bool_or(c.column_name = 'created_at') AND bool_or(c.column_name = 'updated_at')
        THEN 'max(greatest(x.created_at, x.updated_at))'
      WHEN bool_or(c.column_name = 'created_at') THEN 'max(x.created_at)'
      WHEN bool_or(c.column_name = 'updated_at') THEN 'max(x.updated_at)'
      ELSE 'NULL' END AS newest
  FROM information_schema.tables tb
  JOIN information_schema.columns c
    ON c.table_schema = tb.table_schema AND c.table_name = tb.table_name
  WHERE tb.table_schema = 'public' AND tb.table_type = 'BASE TABLE'
    AND (tb.table_name IN ('review_reports', 'appointment_reminders', 'disputes',
                           'salon_client_notes', 'notifications', 'audit_log')
         OR EXISTS (SELECT 1 FROM information_schema.columns p
                    WHERE p.table_schema = 'public' AND p.table_name = tb.table_name
                      AND p.column_name = 'provider_id'))
  GROUP BY tb.table_name
) t ORDER BY t.table_name
\gexec

-- The guard: any table a foreign key ties to a salon, a booking, a review, a
-- client card or a dispute, and that nothing above hashes.
WITH RECURSIVE reach(tbl) AS (
  SELECT unnest(ARRAY['providers', 'appointments', 'reviews', 'salon_clients',
                      'disputes'])::text
  UNION
  SELECT c.conrelid::regclass::text FROM pg_constraint c
  JOIN reach r ON c.confrelid::regclass::text = r.tbl
  WHERE c.contype = 'f'
)
SELECT 'guard', 'uncovered', r.tbl FROM reach r
WHERE r.tbl NOT IN ('review_reports', 'appointment_reminders', 'disputes',
                    'salon_client_notes', 'notifications', 'audit_log')
  AND NOT EXISTS (SELECT 1 FROM information_schema.columns p
                  WHERE p.table_schema = 'public' AND p.table_name = r.tbl
                    AND p.column_name = 'provider_id')
  AND r.tbl NOT IN ('providers')
ORDER BY 3;

-- providers itself: no provider_id column, keyed by its id.
SELECT 'S', 'providers', left(md5(p.id), 10), 1, md5(p::text), NULL
FROM providers p ORDER BY 3;
SELECT 'G', 'providers', '*', count(*),
  md5(coalesce(string_agg(p::text, ',' ORDER BY p::text), '')), NULL
FROM providers p;

SELECT 'meta', 'end', clock_timestamp();
ROLLBACK;
