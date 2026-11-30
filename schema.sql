-- 할머니 장부: 민애·민수·은혜 3인 지출 등록 + 월별 정산
-- Supabase SQL Editor에 통째로 붙여 넣고 실행하세요.
-- 마지막 줄의 가족 비밀번호는 꼭 바꾸세요.

create schema if not exists private;

-- 가족 비밀번호 (API로 노출되지 않는 private 스키마)
create table if not exists private.config (
  key text not null
);

-- 요청 헤더 x-family-key 가 가족 비밀번호와 같을 때만 true
-- (브라우저 헤더에는 한글을 못 넣어서 페이지는 "b64:" + base64(UTF-8) 로 보냄)
create or replace function private.family_ok()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  with h as (
    select coalesce(current_setting('request.headers', true)::json ->> 'x-family-key', '') as v
  )
  select exists (
    select 1 from private.config c, h
    where c.key = case
      when h.v like 'b64:%' then convert_from(decode(substr(h.v, 5), 'base64'), 'UTF8')
      else h.v
    end
  );
$$;

grant usage on schema private to anon, authenticated;
grant execute on function private.family_ok() to anon, authenticated;

-- 페이지에서 비밀번호 확인용 (true/false 만 돌려줌)
create or replace function public.family_check()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$ select private.family_ok(); $$;

grant execute on function public.family_check() to anon, authenticated;

-- 지출 내역
create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  payer text not null check (payer in ('민애', '민수', '은혜')),
  amount integer not null check (amount > 0 and amount < 100000000),
  item text not null check (char_length(item) between 1 and 100),
  spent_on date not null default current_date,
  created_at timestamptz not null default now()
);
create index if not exists expenses_spent_on_idx on public.expenses (spent_on);

-- 정산 송금 완료 기록 (월 + 보내는 사람 + 받는 사람)
create table if not exists public.settlements (
  month text not null check (month ~ '^\d{4}-\d{2}$'),
  from_name text not null check (from_name in ('민애', '민수', '은혜')),
  to_name text not null check (to_name in ('민애', '민수', '은혜')),
  amount integer not null,
  done_at timestamptz not null default now(),
  primary key (month, from_name, to_name)
);

alter table public.expenses enable row level security;
alter table public.settlements enable row level security;

create policy "family all expenses" on public.expenses
  for all to anon, authenticated
  using (private.family_ok()) with check (private.family_ok());

create policy "family all settlements" on public.settlements
  for all to anon, authenticated
  using (private.family_ok()) with check (private.family_ok());

-- ▼ 가족 비밀번호 설정 (원하는 값으로 바꾸기)
insert into private.config (key) values ('여기에-가족-비밀번호');

-- 공지사항 + 지출별 댓글
create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  author text not null check (author in ('민애', '민수', '은혜')),
  body text not null check (char_length(body) between 1 and 500),
  pinned boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.comments (
  id uuid primary key default gen_random_uuid(),
  expense_id uuid not null references public.expenses(id) on delete cascade,
  author text not null check (author in ('민애', '민수', '은혜')),
  body text not null check (char_length(body) between 1 and 300),
  created_at timestamptz not null default now()
);
create index if not exists comments_expense_idx on public.comments (expense_id);

alter table public.notices enable row level security;
alter table public.comments enable row level security;

create policy "family all notices" on public.notices
  for all to anon, authenticated
  using (private.family_ok()) with check (private.family_ok());

create policy "family all comments" on public.comments
  for all to anon, authenticated
  using (private.family_ok()) with check (private.family_ok());
