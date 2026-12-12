-- Avatar 1.3 network preview. Apply only to an isolated database first.
begin;
create schema if not exists avatar_private;
revoke all on schema avatar_private from public, anon, authenticated;
grant usage on schema avatar_private to authenticated;
create table avatar_private.campaigns (
 id uuid primary key default gen_random_uuid(), owner uuid not null references auth.users(id) on delete cascade,
 name text not null check(length(name) between 1 and 120), description text not null default '',
 code text unique not null default upper(replace(gen_random_uuid()::text,'-','')),
 archived boolean not null default false, created_at timestamptz not null default now()
);
create table avatar_private.members (
 campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,
 user_id uuid not null references auth.users(id) on delete cascade,
 label text not null, status text not null check(status in ('pending','approved')), character_id text,
 primary key(campaign_id,user_id)
);
create index on avatar_private.members(user_id);
create unique index avatar_member_character_unique on avatar_private.members(user_id,character_id) where character_id is not null;
create table avatar_private.records (
 id uuid primary key default gen_random_uuid(), campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,
 author uuid not null references auth.users(id) on delete cascade,
 kind text not null check(kind in ('quests','sessions','npcs','notes','encounters')),
 name text not null check(length(name) between 1 and 160), description text not null default '',
 visibility text not null check(visibility in ('public','private')), status text not null default 'active',
 created_at timestamptz not null default now()
);
create table avatar_private.trades (
 id uuid primary key default gen_random_uuid(), campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,
 sender uuid not null, recipient uuid not null, source_id text not null, target_id text not null,
 item_id text not null, item_name text not null, quantity integer not null check(quantity between 1 and 999),
 status text not null default 'pending' check(status in ('pending','accepted','cancelled')),
 created_at timestamptz not null default now(), check(sender<>recipient)
);
create table avatar_private.activity (
 id bigint generated always as identity primary key,campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,
 message text not null,created_at timestamptz not null default now()
);
alter table avatar_private.campaigns enable row level security;
alter table avatar_private.members enable row level security;
alter table avatar_private.records enable row level security;
alter table avatar_private.trades enable row level security;
alter table avatar_private.activity enable row level security;
revoke all on all tables in schema avatar_private from public,anon,authenticated;
-- All reads and mutations go through explicitly authorized RPCs; no direct table access.
create function avatar_private.sheet_save(expected jsonb, replacement jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); current_data jsonb;
begin
 if me is null then raise exception 'AUTH_REQUIRED'; end if;
 if jsonb_typeof(replacement) is distinct from 'array' then raise exception 'INVALID_SHEET'; end if;
 if exists(select 1 from jsonb_array_elements(replacement) j where jsonb_typeof(j)<>'object' or coalesce(j->>'id','')='')
 or (select count(*) from jsonb_array_elements(replacement))<>(select count(distinct j->>'id') from jsonb_array_elements(replacement) j) then raise exception 'INVALID_SHEET'; end if;
 insert into public.avatar_character_sheets(owner,characters) values(me,'[]') on conflict(owner) do nothing;
 select characters into current_data from public.avatar_character_sheets where owner=me for update;
 if current_data is distinct from expected then raise exception 'SHEET_CONFLICT'; end if;
 if exists(select 1 from avatar_private.members m where m.user_id=me and m.character_id is not null and not exists(select 1 from jsonb_array_elements(replacement) j where j->>'id'=m.character_id and coalesce(j->>'recordKind','player')='player')) then raise exception 'CHARACTER_IN_CAMPAIGN'; end if;
 update public.avatar_character_sheets set characters=replacement where owner=me;
 return replacement;
end $$;
create function public.avatar_save_sheets(expected jsonb,replacement jsonb) returns jsonb language sql security invoker set search_path='' as $$ select avatar_private.sheet_save(expected,replacement) $$;
-- Guest claiming uses a locked merge, preserving the existing behavior even after direct writes are disabled.
create function avatar_private.claim_guest(guest_characters jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); result jsonb;
begin
 if me is null then raise exception 'AUTH_REQUIRED'; end if;
 if jsonb_typeof(guest_characters) is distinct from 'array' or exists(select 1 from jsonb_array_elements(guest_characters) j where jsonb_typeof(j)<>'object' or coalesce(j->>'id','')='') then raise exception 'INVALID_SHEET'; end if;
 insert into public.avatar_character_sheets(owner,characters) values(me,'[]') on conflict(owner) do nothing;
 select characters into result from public.avatar_character_sheets where owner=me for update;
 result:=result||coalesce((select jsonb_agg(d.value order by d.ordinality) from (select distinct on(g.value->>'id') g.value,g.ordinality from jsonb_array_elements(guest_characters) with ordinality g(value,ordinality) where not exists(select 1 from jsonb_array_elements(result) c where c->>'id'=g.value->>'id') order by g.value->>'id',g.ordinality) d),'[]'::jsonb);
 update public.avatar_character_sheets set characters=result where owner=me;return result;
end $$;
create or replace function public.avatar_claim_guest(guest_characters jsonb) returns jsonb language sql security invoker set search_path='' as $$ select avatar_private.claim_guest(guest_characters) $$;
create function avatar_private.campaign_action(action text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); camp avatar_private.campaigns%rowtype; member avatar_private.members%rowtype;
 other avatar_private.members%rowtype; trade avatar_private.trades%rowtype; cid uuid; gm boolean; label text;
 src jsonb; dst jsonb; hero jsonb; target jsonb; item jsonb; newinv jsonb; q integer; xp integer; gold integer; i text;
begin
 if me is null then raise exception 'AUTH_REQUIRED'; end if;
 args:=coalesce(args,'{}'::jsonb);
 if action='list' then
  return coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'description',c.description,'archived',c.archived,'role',case when c.owner=me then 'master' else 'player' end,'status',m.status) order by c.created_at desc) from avatar_private.members m join avatar_private.campaigns c on c.id=m.campaign_id where m.user_id=me),'[]');
 elsif action='create' then
  insert into avatar_private.campaigns(owner,name,description) values(me,trim(args->>'name'),left(coalesce(args->>'description',''),20000)) returning * into camp;
  select left(coalesce(nullif(raw_user_meta_data->>'name',''),'Игрок'),80) into label from auth.users where id=me;
  insert into avatar_private.members values(camp.id,me,coalesce(label,'Мастер'),'approved',null);
  return jsonb_build_object('id',camp.id);
 elsif action='join' then
  select * into camp from avatar_private.campaigns where code=upper(trim(args->>'code')) and not archived for update;
  if not found then raise exception 'CAMPAIGN_NOT_FOUND';end if;
  select left(coalesce(nullif(raw_user_meta_data->>'name',''),'Игрок'),80) into label from auth.users where id=me;
  insert into avatar_private.members values(camp.id,me,coalesce(label,'Игрок'),'pending',null) on conflict do nothing;
  return jsonb_build_object('id',camp.id);
 end if;
 cid:=(args->>'id')::uuid;
 select * into camp from avatar_private.campaigns where id=cid for update;
 if not found then raise exception 'CAMPAIGN_NOT_FOUND';end if;
 select * into member from avatar_private.members where campaign_id=cid and user_id=me and status='approved';
 if not found then raise exception 'ACCESS_DENIED';end if;
 gm:=camp.owner=me;
 if action='view' then
  return jsonb_build_object('id',cid,'name',camp.name,'description',camp.description,'archived',camp.archived,'master',gm,'code',case when gm then camp.code end,
   'members',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'label',m.label,'status',m.status,'character_id',m.character_id,'self',m.user_id=me,
    'hero',case when gm or m.user_id=me then j.value else jsonb_build_object('id',j.value->>'id','name',j.value->>'name','classId',j.value->>'classId','level',j.value->'level','hp',j.value->'hp') end))
    from avatar_private.members m left join public.avatar_character_sheets s on s.owner=m.user_id left join lateral (select value from jsonb_array_elements(coalesce(s.characters,'[]')) where value->>'id'=m.character_id limit 1) j on true where m.campaign_id=cid and (gm or m.status='approved')),'[]'),
   'records',coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc) from avatar_private.records r where r.campaign_id=cid and (r.visibility='public' or r.author=me)),'[]'),
   'trades',coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at desc) from avatar_private.trades t where t.campaign_id=cid and (gm or me in(t.sender,t.recipient))),'[]'),
   'history',coalesce((select jsonb_agg(to_jsonb(a) order by a.id desc) from (select * from avatar_private.activity where campaign_id=cid order by id desc limit 100) a),'[]'));
 end if;
 if action='archive' and gm then update avatar_private.campaigns set archived=not archived where id=cid;return '{}'::jsonb;end if;
 if camp.archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 if action in ('approve','deny') and gm then
  if action='approve' then update avatar_private.members set status='approved' where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='pending';
  else delete from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='pending';end if;
 elsif action='bind' and not gm then
  select characters into src from public.avatar_character_sheets where owner=me for update;
  if member.character_id is not null then raise exception 'CHARACTER_ALREADY_BOUND';end if;
  i:=args->>'character_id';
  if not exists(select 1 from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=i and coalesce(j->>'recordKind','player')='player') then raise exception 'INVALID_CHARACTER';end if;
  update avatar_private.members set character_id=i where campaign_id=cid and user_id=me;
 elsif action='record' and (gm or args->>'kind'='notes') then
  insert into avatar_private.records(campaign_id,author,kind,name,description,visibility) values(cid,me,args->>'kind',trim(args->>'name'),left(coalesce(args->>'description',''),20000),args->>'visibility');
 elsif action='finish' then
  update avatar_private.records set status='done' where id=(args->>'record_id')::uuid and campaign_id=cid and author=me;
 elsif action='reward' and gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found then raise exception 'INVALID_CHARACTER';end if;
  xp:=(args->>'xp')::integer;gold:=(args->>'gold')::integer;
  if xp is null or gold is null or xp not between 0 and 1000000 or gold not between 0 and 1000000 then raise exception 'INVALID_REWARD';end if;
  select characters into src from public.avatar_character_sheets where owner=other.user_id for update;
  select j into hero from jsonb_array_elements(src) j where j->>'id'=other.character_id;
  if hero is null then raise exception 'INVALID_CHARACTER';end if;
  hero:=hero||jsonb_build_object('xp',coalesce((hero->>'xp')::numeric,0)+xp,'gold',coalesce((hero->>'gold')::numeric,0)+gold);
  update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=other.character_id then hero else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=other.user_id;
  insert into avatar_private.activity(campaign_id,message) values(cid,coalesce(hero->>'name','Герой')||': +'||xp||' XP, +'||gold||' монет');
 elsif action='offer' then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=me or member.character_id is null then raise exception 'INVALID_RECIPIENT';end if;
  q:=(args->>'quantity')::integer;if q is null or q not between 1 and 999 then raise exception 'INVALID_QUANTITY';end if;
  select characters into src from public.avatar_character_sheets where owner=me;
  select j into hero from jsonb_array_elements(src) j where j->>'id'=member.character_id;
  select j into item from jsonb_array_elements(coalesce(hero->'inventory','[]')) j where j->>'id'=args->>'item_id';
  if item is null or coalesce((item->>'qty')::integer,0)<q then raise exception 'INSUFFICIENT_ITEMS';end if;
  insert into avatar_private.trades(campaign_id,sender,recipient,source_id,target_id,item_id,item_name,quantity) values(cid,me,other.user_id,member.character_id,other.character_id,item->>'id',coalesce(item->>'name','Предмет'),q);
 elsif action in ('accept','cancel') then
  select * into trade from avatar_private.trades where id=(args->>'trade_id')::uuid and campaign_id=cid and status='pending' for update;
  if not found or me not in(trade.sender,trade.recipient) then raise exception 'TRADE_UNAVAILABLE';end if;
  if action='cancel' then update avatar_private.trades set status='cancelled' where id=trade.id;
  else
   if me<>trade.recipient then raise exception 'ACCESS_DENIED';end if;
   if not exists(select 1 from avatar_private.members where campaign_id=cid and user_id=trade.sender and character_id=trade.source_id and status='approved') or member.character_id is distinct from trade.target_id then raise exception 'INVALID_CHARACTER';end if;
   perform 1 from public.avatar_character_sheets where owner in(trade.sender,trade.recipient) order by owner for update;
   select characters into src from public.avatar_character_sheets where owner=trade.sender;
   select characters into dst from public.avatar_character_sheets where owner=trade.recipient;
   select j into hero from jsonb_array_elements(src) j where j->>'id'=trade.source_id;
   select j into target from jsonb_array_elements(dst) j where j->>'id'=trade.target_id;
   select j into item from jsonb_array_elements(coalesce(hero->'inventory','[]')) j where j->>'id'=trade.item_id;
   if target is null or item is null or coalesce((item->>'qty')::integer,0)<trade.quantity then raise exception 'INSUFFICIENT_ITEMS';end if;
   newinv:=coalesce((select jsonb_agg(case when j->>'id'=trade.item_id then j||jsonb_build_object('qty',(j->>'qty')::integer-trade.quantity) else j end order by ord) from jsonb_array_elements(hero->'inventory') with ordinality a(j,ord) where j->>'id'<>trade.item_id or (j->>'qty')::integer>trade.quantity),'[]');
   hero:=jsonb_set(hero,'{inventory}',newinv);
   target:=jsonb_set(target,'{inventory}',coalesce(target->'inventory','[]')||jsonb_build_array(item||jsonb_build_object('id',gen_random_uuid()::text,'qty',trade.quantity)),true);
   update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=trade.source_id then hero else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=trade.sender;
   update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=trade.target_id then target else j end order by ord) from jsonb_array_elements(dst) with ordinality a(j,ord)) where owner=trade.recipient;
   update avatar_private.trades set status='accepted' where id=trade.id;
   insert into avatar_private.activity(campaign_id,message) values(cid,coalesce(hero->>'name','Герой')||' → '||coalesce(target->>'name','Герой')||': '||trade.item_name||' ×'||trade.quantity);
  end if;
 else raise exception 'ACCESS_DENIED';
 end if;
 return '{}'::jsonb;
end $$;
create function public.avatar_campaign(action text,args jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$ select avatar_private.campaign_action(action,args) $$;
revoke execute on all functions in schema avatar_private from public,anon,authenticated;
grant execute on function avatar_private.campaign_action(text,jsonb),avatar_private.sheet_save(jsonb,jsonb),avatar_private.claim_guest(jsonb) to authenticated;
revoke execute on function public.avatar_campaign(text,jsonb),public.avatar_save_sheets(jsonb,jsonb),public.avatar_claim_guest(jsonb) from public,anon,authenticated;
grant execute on function public.avatar_campaign(text,jsonb),public.avatar_save_sheets(jsonb,jsonb),public.avatar_claim_guest(jsonb) to authenticated;
-- Prevent older cached clients from overwriting a reward or trade. Old clients will report an unsaved change instead.
revoke insert,update,delete,truncate,references,trigger on public.avatar_character_sheets from public,anon,authenticated;
commit;
