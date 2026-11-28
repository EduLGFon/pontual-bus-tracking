-- 0007_learning_passages.sql: typical stop passage minutes.
-- Aggregate-only minute-of-day histograms: one row per (stop, weekday,
-- minute) with the number of observed passes. No device id, no trip id, no
-- vehicle id, no raw timestamp and no coordinates. The stop FK is the only
-- link to the learning graph. See ARCHITECTURE.md 6.5 and D124.
-- Forward-only; never edit after merge.

-- migrate:up

create table if not exists learning_passage_bins (
  line_id integer not null,
  direction smallint not null check (direction in (0,1)),
  stop_id uuid not null references learned_stops(id) on delete cascade,
  day_of_week smallint not null check (day_of_week between 0 and 6),
  minute_of_day smallint not null check (minute_of_day between 0 and 1439),
  sample_count integer not null default 0 check (sample_count >= 0),
  primary key (stop_id, day_of_week, minute_of_day)
);
comment on table learning_passage_bins is
  'aggregate-only typical stop passage minutes; no device, trip or per-passage rows';
comment on column learning_passage_bins.minute_of_day is
  'wall-clock minute since midnight in America/Sao_Paulo, 0..1439';
comment on column learning_passage_bins.sample_count is
  'observed passes in this minute bin; never a device or trip id';

grant select, insert, update, delete on learning_passage_bins to pontual_app;

-- migrate:down

drop table if exists learning_passage_bins;
