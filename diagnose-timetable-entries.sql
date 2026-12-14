-- ---------------------------------------------------------------------------
-- READ-ONLY diagnostic (changes nothing). Run in Supabase -> SQL Editor.
--
-- Auto-fill saves rows into `timetable_entries`. If the app ever shows an error such as
--   "...refers to a record that is missing in the database: ... timetable_entries_room_id_fkey ..."
-- or "...already has a record in that place: ... timetable_entries_..._key ...",
-- this lists every rule the table enforces so the exact one can be named.
-- ---------------------------------------------------------------------------

-- 1. Every constraint on the table (p = primary key, f = foreign key, u = unique, c = check)
select conname as constraint_name,
       case contype when 'p' then 'primary key' when 'f' then 'foreign key'
                    when 'u' then 'unique' when 'c' then 'check' else contype::text end as kind,
       pg_get_constraintdef(oid) as definition
from pg_constraint
where conrelid = 'public.timetable_entries'::regclass
order by contype, conname;

-- 2. Unique indexes (a unique index acts like a unique constraint)
select indexname, indexdef
from pg_indexes
where schemaname = 'public' and tablename = 'timetable_entries';

-- 3. How many periods are really stored (compare with what the grid shows)
select class_section_id, count(*) as periods_stored
from public.timetable_entries
group by class_section_id
order by class_section_id;
