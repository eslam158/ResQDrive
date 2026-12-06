-- 0002 - reference_code is non-null in the Dart model
--
-- Accident.referenceCode is a non-nullable String that the constructor always
-- fills via Accident.referenceCodeFor(id). 0001 shipped the column as nullable;
-- this forward migration tightens it without editing the applied migration.
--
-- Safe to run on the existing live project: every mapped insert already sends a
-- reference code. If a manual row was inserted without one, backfill it first.

alter table public.accidents
  alter column reference_code set not null;
