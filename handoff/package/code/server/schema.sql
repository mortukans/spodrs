-- Spodrs — Supabase (Postgres 15 + PostGIS) schema. Written without running; review before applying.
create extension if not exists postgis;

create type wash_type as enum ('tunnel','portal','touchless','self_service','hand','detailing','mobile');
create type data_source as enum ('osm','google','brand_site','manual','user');
create type report_kind as enum ('closed','wrong_data','new_place');
create type report_status as enum ('new','accepted','rejected');

create table brand (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  logo_path text,                 -- storage path, SVG or 512 px PNG
  website text, app_url text, description text,
  created_at timestamptz default now()
);

create table location (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  brand_id uuid references brand(id),
  offers jsonb not null,          -- [{"type":"tunnel","indoor":true}, {"type":"self_service","indoor":false}]
  address text not null, city text not null,
  geom geography(point, 4326) not null,
  hours jsonb not null,           -- {"always_open":false,"days":{"1":[{"open":"07:00","close":"22:00"}], ...}}
  payments text[] not null default '{}',   -- card,cash,coins,mobilly,circle_k_app,neste_app
  services text[] not null default '{}',   -- vacuum,underbody,wax,interior,vans
  max_height_m numeric(3,2),
  photo_path text, phone text, website text,
  source data_source not null,
  source_ref text,                -- e.g. OSM node id "node/123456"
  verified boolean not null default false,
  verified_at date,
  active boolean not null default true,     -- false = closed permanently, hidden
  cell_id text not null,          -- weather grid cell, see below
  updated_at timestamptz default now()
);
create index location_geom_idx on location using gist (geom);
create index location_cell_idx on location (cell_id);

-- Weather grid: 0.1° latitude × 0.15° longitude ≈ 11 × 9.5 km in Latvia.
-- cell_id = floor(lat/0.1) || '_' || floor(lon/0.15)   e.g. Rīga centre 56.95,24.11 -> '569_160'
create or replace function cell_of(lat double precision, lon double precision) returns text
language sql immutable as $$ select floor(lat/0.1)::int || '_' || floor(lon/0.15)::int $$;

create table weather_cell (
  cell_id text primary key,
  lat double precision not null, lon double precision not null,   -- cell centre used for the forecast call
  hourly jsonb not null,          -- [Hour] from code/server/washIndex.ts, past 72 h + next 72 h
  days jsonb not null,            -- [DayResult] x3 (x7 for Pro later)
  raining_now boolean not null, current_temp numeric(4,1) not null,
  updated_at timestamptz not null
);

create table report (
  id uuid primary key default gen_random_uuid(),
  location_id uuid references location(id),
  kind report_kind not null,
  fields text[] not null default '{}',
  comment text, photo_path text,
  geom geography(point,4326),     -- for new_place
  device_id text not null,        -- anonymous install id, for rate limiting (max 10 / day)
  status report_status not null default 'new',
  created_at timestamptz default now()
);

create table favourite (                   -- optional server copy; MVP can keep favourites on device only
  device_id text not null, location_id uuid references location(id),
  created_at timestamptz default now(), primary key (device_id, location_id)
);

create table push_subscription (
  device_id text primary key,
  apns_token text not null,
  cell_id text not null,
  threshold int not null default 75 check (threshold between 1 and 100),
  language text not null default 'lv',
  last_sent_on date,              -- enforce max 1 push per day
  updated_at timestamptz default now()
);

-- Map/list query. Filters other than distance run on the device (dataset is small: < 1 500 rows for Latvia).
create or replace function nearby_locations(lat double precision, lon double precision, radius_km double precision default 25)
returns table (id uuid, name text, brand_id uuid, brand_name text, offers jsonb, address text, city text,
               latitude double precision, longitude double precision, hours jsonb, payments text[], services text[],
               max_height_m numeric, photo_path text, phone text, website text, source data_source,
               verified boolean, verified_at date, distance_m double precision)
language sql stable as $$
  select l.id, l.name, l.brand_id, b.name, l.offers, l.address, l.city,
         st_y(l.geom::geometry), st_x(l.geom::geometry), l.hours, l.payments, l.services,
         l.max_height_m, l.photo_path, l.phone, l.website, l.source, l.verified, l.verified_at,
         st_distance(l.geom, st_makepoint(lon, lat)::geography)
  from location l left join brand b on b.id = l.brand_id
  where l.active and st_dwithin(l.geom, st_makepoint(lon, lat)::geography, radius_km * 1000)
  order by 20 asc
$$;

-- RLS: public read on brand, location, weather_cell; insert-only on report/push_subscription via anon key.
alter table brand enable row level security;          create policy read_brand on brand for select using (true);
alter table location enable row level security;       create policy read_location on location for select using (active);
alter table weather_cell enable row level security;   create policy read_cell on weather_cell for select using (true);
alter table report enable row level security;         create policy insert_report on report for insert with check (true);
alter table push_subscription enable row level security;
create policy upsert_push on push_subscription for insert with check (true);
-- Updating a subscription goes through an Edge Function that checks device_id; no anon update policy.
