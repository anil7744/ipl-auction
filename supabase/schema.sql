-- IPL Auction Arena: run this entire file in Supabase SQL Editor.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 display_name text,
 created_at timestamptz default now()
);
create table if not exists public.auction_rooms (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 room_code text not null unique,
 host_id uuid not null references auth.users(id),
 type text not null default 'mega' check(type in ('mega','mini')),
 budget numeric(8,2) not null default 120,
 team_limit int not null default 10,
 squad_limit int not null default 25,
 min_bid numeric(8,2) not null default .2,
 increment numeric(8,2) not null default .2,
 retention_enabled boolean not null default true,
 retention_slots int not null default 4,
 retention_values text not null default '18,14,11,18',
 rtm_enabled boolean not null default true,
 rtm_cards int not null default 1,
 overseas_limit int not null default 8,
 bid_seconds int not null default 20,
 status text not null default 'lobby' check(status in ('lobby','live','paused','complete')),
 current_lot_id uuid,
 bid_deadline timestamptz,
 parent_room_id uuid references public.auction_rooms(id),
 season int not null default 1,
 auction_version int not null default 1,
 shortlists_locked boolean not null default false,
 created_at timestamptz default now()
);
create table if not exists public.room_members (
 room_id uuid references public.auction_rooms(id) on delete cascade,
 user_id uuid references auth.users(id) on delete cascade,
 display_name text,
 is_host boolean default false,
 joined_at timestamptz default now(),
 primary key(room_id,user_id)
);
create table if not exists public.auction_teams (
 id uuid primary key default gen_random_uuid(),
 room_id uuid references public.auction_rooms(id) on delete cascade,
 franchise text not null,
 owner_id uuid references auth.users(id),
 owner_name text,
 budget numeric(8,2) not null,
 spent numeric(8,2) not null default 0,
 squad jsonb not null default '[]',
 retentions jsonb not null default '[]',
 rtm_left int not null default 0,
 shortlist_submitted boolean not null default false,
 created_at timestamptz default now(),
 unique(room_id,franchise)
);
create table if not exists public.auction_lots (
 id uuid primary key default gen_random_uuid(),
 room_id uuid references public.auction_rooms(id) on delete cascade,
 name text not null,
 role text not null,
 country text not null default 'India',
 base_price numeric(8,2) not null default .2,
 status text not null default 'available' check(status in ('available','live','sold','unsold','retained')),
 sold_team_id uuid references public.auction_teams(id),
 sold_price numeric(8,2),
 sort_order int default 0,
 previous_team text,
 player_type text not null default 'Unclassified',
 capped_status text not null default 'Unknown',
 is_shortlisted boolean not null default false,
 created_at timestamptz default now()
);
-- Team-owned private shortlists: each franchise selects independently.
alter table public.auction_rooms add column if not exists shortlists_locked boolean not null default false;
alter table public.auction_teams add column if not exists shortlist_submitted boolean not null default false;
create table if not exists public.team_shortlists (
 id uuid primary key default gen_random_uuid(),
 room_id uuid not null references public.auction_rooms(id) on delete cascade,
 team_id uuid not null references public.auction_teams(id) on delete cascade,
 player_id uuid not null references public.auction_lots(id) on delete cascade,
 created_at timestamptz default now(),
 unique(team_id,player_id)
);

-- Safe migrations for rooms created with an earlier version of Auction Arena.
alter table public.auction_lots add column if not exists player_type text not null default 'Unclassified';
alter table public.auction_lots add column if not exists capped_status text not null default 'Unknown';
alter table public.auction_lots add column if not exists is_shortlisted boolean not null default false;

alter table public.auction_rooms drop constraint if exists auction_rooms_current_lot_id_fkey;
alter table public.auction_rooms add constraint auction_rooms_current_lot_id_fkey foreign key(current_lot_id) references public.auction_lots(id) on delete set null;
create table if not exists public.auction_bids (
 id uuid primary key default gen_random_uuid(),
 room_id uuid references public.auction_rooms(id) on delete cascade,
 lot_id uuid references public.auction_lots(id) on delete cascade,
 team_id uuid references public.auction_teams(id),
 bidder_id uuid references auth.users(id),
 amount numeric(8,2) not null,
 created_at timestamptz default now()
);
create table if not exists public.auction_awards (
 id uuid primary key default gen_random_uuid(),
 room_id uuid references public.auction_rooms(id) on delete cascade,
 award_key text not null,
 winner_team_id uuid references public.auction_teams(id),
 player_id uuid references public.auction_lots(id),
 details jsonb default '{}',
 unique(room_id,award_key)
);

create or replace function public.is_room_member(rid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from room_members where room_id=rid and user_id=auth.uid()) $$;
create or replace function public.is_room_host(rid uuid)
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from auction_rooms where id=rid and host_id=auth.uid()) $$;

-- Join by unguessable room code without exposing a room directory to non-members.
create or replace function public.join_room_by_code(p_code text,p_display_name text)
returns public.auction_rooms language plpgsql security definer set search_path=public
as $$
declare r public.auction_rooms;
begin
 if auth.uid() is null then raise exception 'Sign in before joining a room'; end if;
 select * into r from public.auction_rooms where room_code=upper(trim(p_code));
 if r.id is null then raise exception 'Room code not found'; end if;
 if r.status='complete' then raise exception 'This auction is complete'; end if;
 insert into public.room_members(room_id,user_id,display_name,is_host)
 values(r.id,auth.uid(),p_display_name,false)
 on conflict(room_id,user_id) do update set display_name=excluded.display_name;
 return r;
end $$;

alter table profiles enable row level security;
alter table auction_rooms enable row level security;
alter table room_members enable row level security;
alter table auction_teams enable row level security;
alter table auction_lots enable row level security;
alter table auction_bids enable row level security;
alter table auction_awards enable row level security;
alter table team_shortlists enable row level security;

create policy "profile self read" on profiles for select using(id=auth.uid());
create policy "profile self insert" on profiles for insert with check(id=auth.uid());
create policy "profile self update" on profiles for update using(id=auth.uid());
create policy "room member read" on auction_rooms for select using(is_room_member(id) or host_id=auth.uid());
create policy "signed in create room" on auction_rooms for insert to authenticated with check(host_id=auth.uid());
create policy "host update room" on auction_rooms for update using(host_id=auth.uid()) with check(host_id=auth.uid());
create policy "member read members" on room_members for select using(is_room_member(room_id) or exists(select 1 from auction_rooms r where r.id=room_id and r.host_id=auth.uid()));
create policy "self join room" on room_members for insert to authenticated with check(user_id=auth.uid());
create policy "self leave room" on room_members for delete using(user_id=auth.uid() or is_room_host(room_id));
create policy "team read members" on auction_teams for select using(is_room_member(room_id));
create policy "claim team self" on auction_teams for insert to authenticated with check(owner_id=auth.uid() and is_room_member(room_id));
create policy "owner team update" on auction_teams for update using(owner_id=auth.uid() or is_room_host(room_id));
create policy "lots read members" on auction_lots for select using(is_room_member(room_id));
create policy "host manages lots" on auction_lots for all using(is_room_host(room_id)) with check(is_room_host(room_id));
create policy "bids read members" on auction_bids for select using(is_room_member(room_id));
create policy "bid insert via rpc only" on auction_bids for insert with check(false);
create policy "awards read members" on auction_awards for select using(is_room_member(room_id));
create policy "host award manage" on auction_awards for all using(is_room_host(room_id)) with check(is_room_host(room_id));
create policy "team owner or host reads shortlists" on team_shortlists for select using(
 is_room_host(team_shortlists.room_id) or exists(select 1 from auction_teams t where t.id=team_shortlists.team_id and t.owner_id=auth.uid())
);
create policy "team owner adds shortlist before submit" on team_shortlists for insert with check(
 exists(select 1 from auction_teams t join auction_rooms r on r.id=t.room_id where t.id=team_shortlists.team_id and t.room_id=team_shortlists.room_id and t.owner_id=auth.uid() and not t.shortlist_submitted and not r.shortlists_locked
   and exists(select 1 from auction_lots l where l.id=team_shortlists.player_id and l.room_id=team_shortlists.room_id and l.status='available'))
);
create policy "team owner edits shortlist before submit" on team_shortlists for delete using(
 exists(select 1 from auction_teams t join auction_rooms r on r.id=t.room_id where t.id=team_shortlists.team_id and t.room_id=team_shortlists.room_id and t.owner_id=auth.uid() and not t.shortlist_submitted and not r.shortlists_locked)
);

create or replace function public.place_auction_bid(p_room_id uuid,p_lot_id uuid,p_team_id uuid,p_amount numeric)
returns void language plpgsql security definer set search_path=public
as $$
declare r auction_rooms; t auction_teams; l auction_lots; last_bid numeric;
begin
 select * into r from auction_rooms where id=p_room_id for update;
 if r.status<>'live' or r.current_lot_id<>p_lot_id then raise exception 'Auction is not accepting bids for this player'; end if;
 if not exists(select 1 from auction_teams where id=p_team_id and room_id=p_room_id and owner_id=auth.uid()) then raise exception 'You do not own this franchise'; end if;
 select * into t from auction_teams where id=p_team_id for update;
 select * into l from auction_lots where id=p_lot_id for update;
 if l.status not in ('available','live') then raise exception 'Player is no longer available'; end if;
 select max(amount) into last_bid from auction_bids where lot_id=p_lot_id;
 if p_amount < coalesce(last_bid,l.base_price)+case when last_bid is null then 0 else r.increment end then raise exception 'Bid is below the next valid amount'; end if;
 if t.budget<p_amount then raise exception 'Insufficient purse'; end if;
 if jsonb_array_length(t.squad)>=r.squad_limit then raise exception 'Squad limit reached'; end if;
 if r.bid_deadline is not null and r.bid_deadline<now() then raise exception 'Bid timer expired'; end if;
 insert into auction_bids(room_id,lot_id,team_id,bidder_id,amount) values(p_room_id,p_lot_id,p_team_id,auth.uid(),p_amount);
 update auction_rooms set bid_deadline=now()+make_interval(secs=>bid_seconds) where id=p_room_id;
end $$;

create or replace function public.close_auction_lot(p_room_id uuid,p_lot_id uuid,p_sold boolean)
returns void language plpgsql security definer set search_path=public
as $$
declare r auction_rooms; l auction_lots; b auction_bids; t auction_teams;
begin
 select * into r from auction_rooms where id=p_room_id for update;
 if r.host_id<>auth.uid() then raise exception 'Only host can close the lot'; end if;
 select * into l from auction_lots where id=p_lot_id for update;
 if r.current_lot_id<>p_lot_id then raise exception 'This player is not on the block'; end if;
 if p_sold then
  select * into b from auction_bids where lot_id=p_lot_id order by amount desc,created_at desc limit 1;
  if b.id is null then raise exception 'No bids for this player'; end if;
  update auction_teams set budget=budget-b.amount,spent=spent+b.amount,squad=squad||jsonb_build_array(jsonb_build_object('player_id',l.id,'name',l.name,'role',l.role,'country',l.country,'price',b.amount)) where id=b.team_id;
  update auction_lots set status='sold',sold_team_id=b.team_id,sold_price=b.amount where id=p_lot_id;
 else update auction_lots set status='unsold' where id=p_lot_id;
 end if;
 update auction_rooms set status='paused',current_lot_id=null,bid_deadline=null where id=p_room_id;
end $$;

create or replace function public.retain_player(p_room_id uuid,p_team_id uuid,p_player_id uuid,p_slot int,p_price numeric)
returns void language plpgsql security definer set search_path=public
as $$
declare r auction_rooms; t auction_teams; l auction_lots; expected_price numeric;
begin
 select * into r from auction_rooms where id=p_room_id for update;
 if r.host_id<>auth.uid() then raise exception 'Only admin can finalize retentions'; end if;
 if not r.retention_enabled then raise exception 'Retention disabled'; end if;
 if p_slot<1 or p_slot>r.retention_slots then raise exception 'Invalid retention slot'; end if;
 expected_price := split_part(r.retention_values, ',', p_slot)::numeric;
 if p_price<>expected_price then raise exception 'Retention price does not match the admin-configured slot'; end if;
 select * into t from auction_teams where id=p_team_id and room_id=p_room_id for update;
 select * into l from auction_lots where id=p_player_id and room_id=p_room_id for update;
 if l.status<>'available' then raise exception 'Player is unavailable'; end if;
 if l.previous_team is null or trim(l.previous_team)<>trim(t.franchise) then raise exception 'Retention denied: this player is not registered to this franchise'; end if;
 if exists(select 1 from auction_lots where room_id=p_room_id and name=l.name and status='retained') then raise exception 'This player has already been retained'; end if;
 if t.budget<p_price then raise exception 'Insufficient purse'; end if;
 if jsonb_array_length(t.retentions)>=r.retention_slots then raise exception 'Retention limit reached'; end if;
 if exists(select 1 from jsonb_array_elements(t.retentions) x where (x->>'slot')::int=p_slot) then raise exception 'This retention slot is already used'; end if;
 update auction_teams set budget=budget-p_price,spent=spent+p_price,retentions=retentions||jsonb_build_array(jsonb_build_object('player_id',l.id,'name',l.name,'slot',p_slot,'price',p_price)),squad=squad||jsonb_build_array(jsonb_build_object('player_id',l.id,'name',l.name,'role',l.role,'country',l.country,'price',p_price,'retained',true)) where id=p_team_id;
 update auction_lots set status='retained',sold_team_id=p_team_id,sold_price=p_price where id=p_player_id;
end $$;

-- Enable Realtime for the tables the client subscribes to.
do $$ begin
 alter publication supabase_realtime add table auction_rooms;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
 alter publication supabase_realtime add table room_members;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
 alter publication supabase_realtime add table auction_teams;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
 alter publication supabase_realtime add table auction_lots;
exception when duplicate_object then null; when undefined_object then null; end $$;
do $$ begin
 alter publication supabase_realtime add table auction_bids;
exception when duplicate_object then null; when undefined_object then null; end $$;

do $$ begin
 alter publication supabase_realtime add table team_shortlists;
exception when duplicate_object then null; when undefined_object then null; end $$;
