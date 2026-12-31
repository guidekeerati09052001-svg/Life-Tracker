-- 1) ตารางตั้งค่าผู้ใช้ & กติการอบลงข้อมูล
create table if not exists public.user_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  proxy_url text default '',
  usd_thb_micro bigint default 34000000,
  updated_utc timestamptz default now()
);

create table if not exists public.categories (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  slug text not null,
  sub_slug text,
  name text not null,
  cadence_type text not null default 'weekly',
  cadence_day int not null default 0,
  updated_utc timestamptz default now(),
  primary key (user_id, id)
);

-- 2) บันทึกเช็กอินรายวัน/สัปดาห์/เดือน (ทำกราฟรายปี)
create table if not exists public.checkins (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  category_id text not null,
  score int not null,
  progress_pct int not null,
  note text default '',
  local_date date not null,
  year_key text not null,
  period_key text not null,
  utc_timestamp timestamptz not null default now(),
  primary key (user_id, id)
);

-- 3) ปฏิทินมาร์คแผน + เช็ค % ความสำเร็จ
create table if not exists public.plan_events (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  category_slug text not null,
  local_date date not null,
  completion_pct int not null default 0,
  year_key text not null,
  period_key text not null,
  utc_timestamp timestamptz not null default now(),
  primary key (user_id, id)
);

-- 4) เงินออม & เงินสำรองฉุกเฉิน (หน่วยสตางค์ integer)
create table if not exists public.savings_entries (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  bucket text not null check (bucket in ('savings', 'emergency')),
  amount_minor bigint not null,
  note text default '',
  slip_path text,
  year_key text not null,
  period_key text not null,
  utc_timestamp timestamptz not null default now(),
  primary key (user_id, id)
);

-- 5) พอร์ตลงทุน (US / หุ้นไทย / ทอง / คริปโต)
create table if not exists public.positions (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  asset_class text not null,
  symbol text not null,
  qty double precision not null,
  cost_minor bigint not null,
  last_price double precision default 0,
  currency text default 'USD',
  fx_to_thb double precision default 34.0,
  updated_utc timestamptz not null default now(),
  primary key (user_id, id)
);

-- 6) Price Snapshots ย้อนหลัง
create table if not exists public.price_snapshots (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  symbol text not null,
  asset_class text not null,
  price_minor bigint not null,
  currency text not null,
  fx_to_thb_micro bigint not null,
  source text not null,
  year_key text not null,
  period_key text not null,
  fetched_utc timestamptz not null default now(),
  primary key (user_id, id)
);

-- 7) เป้าหมายในอนาคต (หลักเดือน / 1 ปี / 5 ปี / 10 ปี)
create table if not exists public.future_goals (
  id text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  horizon_type text not null,
  target_year text not null,
  progress_pct int not null default 0,
  note text default '',
  updated_utc timestamptz not null default now(),
  primary key (user_id, id)
);

-- เปิด Row Level Security (RLS) ทุกตาราง
alter table public.user_settings enable row level security;
alter table public.categories enable row level security;
alter table public.checkins enable row level security;
alter table public.plan_events enable row level security;
alter table public.savings_entries enable row level security;
alter table public.positions enable row level security;
alter table public.price_snapshots enable row level security;
alter table public.future_goals enable row level security;

create policy "own_user_settings" on public.user_settings for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_categories" on public.categories for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_checkins" on public.checkins for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_plan_events" on public.plan_events for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_savings_entries" on public.savings_entries for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_positions" on public.positions for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_price_snapshots" on public.price_snapshots for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "own_future_goals" on public.future_goals for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- Storage Bucket สำหรับสลิปเงินออม (Private)
insert into storage.buckets (id, name, public)
values ('slips', 'slips', false)
on conflict (id) do nothing;

create policy "own_slips_read" on storage.objects for select
using (bucket_id = 'slips' and auth.uid()::text = (storage.foldername(name))[1]);

create policy "own_slips_write" on storage.objects for insert
with check (bucket_id = 'slips' and auth.uid()::text = (storage.foldername(name))[1]);

create policy "own_slips_delete" on storage.objects for delete
using (bucket_id = 'slips' and auth.uid()::text = (storage.foldername(name))[1]);
