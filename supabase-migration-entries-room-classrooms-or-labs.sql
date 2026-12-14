-- ---------------------------------------------------------------------------
-- Migration: let a timetable period use a LAB room as well as a classroom (NON-DESTRUCTIVE).
--
-- Why: `timetable_entries.room_id` has a foreign key (`timetable_entries_room_id_fkey`) that only
-- accepts ids from `classrooms`. But the app keeps labs in a separate `labs` table and puts a lab
-- block (Lab, and the 2 lab periods of Theory + Lab) in a lab room. So the first lab period made
-- the database refuse the WHOLE Auto-fill batch:
--   insert or update on table "timetable_entries" violates foreign key constraint
--   "timetable_entries_room_id_fkey"  Key (room_id)=(...) is not present in table "classrooms"
--
-- What it does (no rows are changed, copied or deleted):
--   1. drops that one foreign key (only if it points at classrooms alone), and
--   2. puts the same two protections back with triggers that understand BOTH tables:
--        - a period's room_id must exist in classrooms OR labs
--        - a classroom / lab that periods still use cannot be deleted
--      (same error code 23503, so the app's messages behave as before).
--
-- Stops without changing anything if that foreign key was set to cascade / set null on delete.
-- Safe to re-run. Run once: Supabase Dashboard -> SQL Editor -> New query -> paste -> Run.
-- ---------------------------------------------------------------------------

do $$
declare
  fk record;
begin
  for fk in
    select con.conname, con.confdeltype
    from pg_constraint con
    where con.conrelid = 'public.timetable_entries'::regclass
      and con.contype = 'f'
      and con.confrelid = 'public.classrooms'::regclass
      and (select array_agg(att.attname) from pg_attribute att
           where att.attrelid = con.conrelid and att.attnum = any (con.conkey)) = array['room_id']::name[]
  loop
    if fk.confdeltype not in ('a', 'r') then
      raise exception 'Constraint % deletes/clears periods when a classroom is deleted (ON DELETE %). Not changing it automatically - tell me and we will keep that behaviour.', fk.conname, fk.confdeltype;
    end if;
    execute format('alter table public.timetable_entries drop constraint %I', fk.conname);
  end loop;
end $$;

-- A period's room must be a classroom or a lab.
create or replace function public.timetable_entries_check_room() returns trigger
language plpgsql as $$
begin
  if new.room_id is not null
     and not exists (select 1 from public.classrooms where id = new.room_id)
     and not exists (select 1 from public.labs where id = new.room_id) then
    raise foreign_key_violation using
      message = 'insert or update on table "timetable_entries" violates foreign key constraint "timetable_entries_room_id_fkey"',
      detail  = format('Key (room_id)=(%s) is not present in table "classrooms" or "labs".', new.room_id);
  end if;
  return new;
end $$;

drop trigger if exists timetable_entries_room_check on public.timetable_entries;
create trigger timetable_entries_room_check
  before insert or update of room_id on public.timetable_entries
  for each row execute function public.timetable_entries_check_room();

-- A classroom / lab that periods still use cannot be deleted (what the foreign key used to do).
create or replace function public.room_in_use_guard() returns trigger
language plpgsql as $$
begin
  if exists (select 1 from public.timetable_entries where room_id = old.id) then
    raise foreign_key_violation using
      message = format('update or delete on table "%s" violates foreign key constraint "timetable_entries_room_id_fkey" on table "timetable_entries"', tg_table_name),
      detail  = format('Key (id)=(%s) is still referenced from table "timetable_entries".', old.id);
  end if;
  return old;
end $$;

drop trigger if exists classrooms_room_in_use on public.classrooms;
create trigger classrooms_room_in_use before delete on public.classrooms
  for each row execute function public.room_in_use_guard();

drop trigger if exists labs_room_in_use on public.labs;
create trigger labs_room_in_use before delete on public.labs
  for each row execute function public.room_in_use_guard();
