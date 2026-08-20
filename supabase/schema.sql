-- ============================================================
--  아이온2 백아 레기온 공대관리 매니저 — Supabase 스키마
--  Supabase 대시보드 > SQL Editor 에 전체 붙여넣고 실행하세요.
-- ============================================================

create extension if not exists "pgcrypto";

-- ------------------------------------------------------------
-- 멤버: plaync 캐릭터 정보 스냅샷 + 가능시간
-- available_slots 는 (요일*24 + 시작시각) 정수 배열.
--   요일 0=월 ... 6=일,  시작시각은 2시간 격자 0,2,4,…,22
--   예) 화요일 20시~22시 칸 = 1*24 + 20 = 44
-- ------------------------------------------------------------
create table if not exists public.members (
  id               uuid primary key default gen_random_uuid(),
  character_id     text        not null unique,          -- plaync characterId (디코딩된 원본)
  server_id        integer     not null default 1001,
  server_name      text        not null default '시엘',
  nickname         text        not null,
  class_name       text        not null default '',
  region_name      text,                                 -- 레기온명 (백아)
  level            integer,
  combat_power     integer,
  item_level       integer,
  profile_image    text,
  note             text,
  region_override  boolean     not null default false,   -- 관리자 예외 허용 여부
  available_slots  smallint[]  not null default '{}',
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  synced_at        timestamptz not null default now()
);

create index if not exists members_nickname_idx on public.members (nickname);
create index if not exists members_combat_power_idx on public.members (combat_power desc);

-- ------------------------------------------------------------
-- 파티: 관리자가 자유롭게 추가/삭제
-- ------------------------------------------------------------
create table if not exists public.parties (
  id          uuid primary key default gen_random_uuid(),
  code        text        not null,                      -- A, B, C ...
  name        text,                                      -- 새벽공대 등 라벨
  memo        text,
  sort_order  integer     not null default 0,
  created_at  timestamptz not null default now()
);

create index if not exists parties_sort_idx on public.parties (sort_order, created_at);

-- ------------------------------------------------------------
-- 지원: 확정 절차 없음. 지원 = 참여.
-- ------------------------------------------------------------
create table if not exists public.applications (
  id          uuid primary key default gen_random_uuid(),
  party_id    uuid        not null references public.parties(id) on delete cascade,
  member_id   uuid        not null references public.members(id) on delete cascade,
  created_at  timestamptz not null default now(),
  unique (party_id, member_id)
);

create index if not exists applications_party_idx on public.applications (party_id);
create index if not exists applications_member_idx on public.applications (member_id);

-- ------------------------------------------------------------
-- updated_at 자동 갱신
-- ------------------------------------------------------------
create or replace function public.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists members_touch_updated_at on public.members;
create trigger members_touch_updated_at
  before update on public.members
  for each row execute function public.touch_updated_at();

-- ------------------------------------------------------------
-- RLS: 모든 접근은 Next.js 서버(service_role)를 경유한다.
-- 정책을 두지 않으므로 anon/authenticated 키로는 아무것도 못 읽고 못 쓴다.
-- ------------------------------------------------------------
alter table public.members      enable row level security;
alter table public.parties      enable row level security;
alter table public.applications enable row level security;

-- ------------------------------------------------------------
-- 초기 파티 A~F 시드 (이미 있으면 건너뜀)
-- ------------------------------------------------------------
insert into public.parties (code, name, sort_order)
select v.code, v.name, v.ord
from (values
  ('A', null, 0), ('B', null, 1), ('C', null, 2),
  ('D', null, 3), ('E', null, 4), ('F', null, 5)
) as v(code, name, ord)
where not exists (select 1 from public.parties);

-- ------------------------------------------------------------
-- 권한: service_role 에 테이블 접근 권한 부여
-- 최근 생성된 Supabase 프로젝트는 public 스키마 기본 권한이 막혀 있어서
-- 이 구문 없이는 서버에서 "permission denied for table members" 가 난다.
-- ------------------------------------------------------------
grant usage on schema public to service_role;
grant all privileges on all tables    in schema public to service_role;
grant all privileges on all sequences in schema public to service_role;
grant all privileges on all functions in schema public to service_role;

alter default privileges in schema public grant all on tables    to service_role;
alter default privileges in schema public grant all on sequences to service_role;
alter default privileges in schema public grant all on functions to service_role;
