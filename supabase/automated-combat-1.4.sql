-- 1.4: server-authoritative rolls, GM-approved combat proposals, private audit and undo.
alter table avatar_private.battles add column economy jsonb not null default '{}', add column effects jsonb not null default '[]';
create table avatar_private.combat_events(
 id uuid primary key default gen_random_uuid(), battle_id uuid not null references avatar_private.battles(id) on delete cascade,
 actor uuid not null, unit_id text, target_id text, kind text not null, status text not null,
 hidden boolean not null default false, round integer not null, turn_id text not null,
 payload jsonb not null default '{}', undo_data jsonb, applied_revision bigint,
 created_at timestamptz not null default now(), request_id uuid not null, unique(battle_id,actor,request_id)
);
create index combat_events_battle on avatar_private.combat_events(battle_id,created_at desc);
alter table avatar_private.combat_events enable row level security;
revoke all on avatar_private.combat_events from public,anon,authenticated;

-- Realtime emits only an opaque change counter to each approved account, never sheets or secret rolls.
create table public.avatar_campaign_signals(owner uuid primary key, version bigint not null default 0);
alter table public.avatar_campaign_signals enable row level security;
revoke all on public.avatar_campaign_signals from public,anon,authenticated;
grant select on public.avatar_campaign_signals to authenticated;
create policy avatar_signal_owner on public.avatar_campaign_signals for select to authenticated using ((select auth.uid())=owner);
alter publication supabase_realtime add table public.avatar_campaign_signals;
create function avatar_private.combat_signal(cid uuid) returns void language sql security definer set search_path='' as $$
 insert into public.avatar_campaign_signals(owner,version)
 select user_id,1 from avatar_private.members where campaign_id=cid and status='approved' order by user_id
 on conflict(owner) do update set version=public.avatar_campaign_signals.version+1
$$;
create function avatar_private.combat_signal_trigger() returns trigger language plpgsql security definer set search_path='' as $$
begin perform avatar_private.combat_signal(new.campaign_id);return new;end $$;
create trigger combat_signal_battle after insert or update on avatar_private.battles for each row execute function avatar_private.combat_signal_trigger();
create trigger combat_signal_npc after insert or update on avatar_private.campaign_npcs for each row execute function avatar_private.combat_signal_trigger();
create function avatar_private.combat_sheet_signal() returns trigger language plpgsql security definer set search_path='' as $$
declare c uuid;
begin
 if new.characters is distinct from old.characters then
  for c in select distinct b.campaign_id from avatar_private.battles b join avatar_private.members m on m.campaign_id=b.campaign_id where m.user_id=new.owner and m.status='approved' and b.status='active' order by b.campaign_id loop perform avatar_private.combat_signal(c);end loop;
 end if;return new;
end $$;
create trigger combat_signal_sheet after update of characters on public.avatar_character_sheets for each row execute function avatar_private.combat_sheet_signal();
create function avatar_private.combat_turn() returns trigger language plpgsql security invoker set search_path='' as $$
declare u jsonb; n jsonb; st jsonb;
begin
 if new.turn_id is distinct from old.turn_id or new.round is distinct from old.round or new.status is distinct from old.status then
  update avatar_private.combat_events set status='expired' where battle_id=new.id and status='pending';
  if new.turn_id='' then new.economy:='{}';
  else new.economy:=jsonb_set(new.economy,array[new.turn_id],jsonb_build_object('action',0,'bonus',0,'reaction',0,'move',0),true);
   if new.status='active' then
    select j into u from jsonb_array_elements(new.units) j where j->>'id'=new.turn_id and j->>'kind'='player';
    if u is not null then
     n:=avatar_private.combat_record(new.campaign_id,u);st:=n->'calcState';
     if jsonb_typeof(st)='object' then
      st:=st||jsonb_build_object('used',0,'fanUsed',false,'discountUsed',false,'metalDiscount',false,'lavaDiscount',false,'avFireUsed',0,'avFlash',null);
      if n->>'classId'='avatar' then st:=st||jsonb_build_object('avRounds',greatest(0,avatar_private.battle_int(st->'avRounds',0,0,100000)-1),'avSpiritRounds',greatest(0,avatar_private.battle_int(st->'avSpiritRounds',0,0,100000)-1));if st->>'avRounds'='0' then st:=st||jsonb_build_object('avForm','normal');end if;end if;
      perform avatar_private.combat_store(new.campaign_id,u,n||jsonb_build_object('calcState',st));
     end if;
    end if;
   end if;
  end if;
  if new.round>old.round then
   select coalesce(jsonb_agg(j),'[]') into new.effects from jsonb_array_elements(new.effects) j where (j->>'until_round')::integer>new.round;
  end if;
 end if;
 return new;
end $$;
create trigger combat_turn_reset before update on avatar_private.battles for each row execute function avatar_private.combat_turn();
create function avatar_private.combat_unit(cid uuid,u jsonb) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare n jsonb;
begin
 if u->>'kind'='player' then
  n:=avatar_private.battle_hero(cid,u);if n is null then raise exception 'INVALID_CHARACTER';end if;
  return avatar_private.battle_npc_stats(n)||jsonb_build_object('speed',avatar_private.battle_int(n->'speed',30,0,300));
 elsif u?'npc_id' then return avatar_private.battle_npc_live(cid,u)||jsonb_build_object('speed',avatar_private.battle_int(avatar_private.battle_npc_record(cid,u->>'npc_id')->'speed',30,0,300));
 else return u||jsonb_build_object('speed',avatar_private.battle_int(u->'speed',30,0,300));end if;
end $$;
create function avatar_private.combat_record(cid uuid,u jsonb) returns jsonb language sql stable security invoker set search_path='' as $$
 select case when u->>'kind'='player' then avatar_private.battle_hero(cid,u) when u?'npc_id' then avatar_private.battle_npc_record(cid,u->>'npc_id') else null end
$$;
create function avatar_private.combat_store(cid uuid,u jsonb,n jsonb) returns void language plpgsql security invoker set search_path='' as $$
declare own uuid; sh jsonb;
begin
 if u?'npc_id' then perform avatar_private.battle_npc_store(cid,u->>'npc_id',n);return;end if;
 if u->>'kind'<>'player' then return;end if;
 own:=(u->>'user_id')::uuid;
 select characters into sh from public.avatar_character_sheets where owner=own for update;
 if not exists(select 1 from jsonb_array_elements(coalesce(sh,'[]')) j where j->>'id'=u->>'character_id' and coalesce(j->>'recordKind','player')='player') then raise exception 'INVALID_CHARACTER';end if;
 update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=u->>'character_id' then n else j end order by pos) from jsonb_array_elements(sh) with ordinality x(j,pos)) where owner=own;
end $$;
create function avatar_private.combat_dice(spec text) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare cleaned text; parts text[]; grouptext text; n integer; faces integer; bonus integer:=0; rolls jsonb:='[]'; total integer:=0; r integer; i integer; count_dice integer:=0;
begin
 cleaned:=lower(replace(replace(coalesce(spec,''),'к','d'),' ',''));
 if length(cleaned)>100 or cleaned !~ '^[0-9]{1,2}d(4|6|8|10|12|20|100)(\+[0-9]{1,2}d(4|6|8|10|12|20|100))*([+-][0-9]{1,3})?$' then raise exception 'INVALID_DICE';end if;
 parts:=regexp_match(cleaned,'([+-][0-9]{1,3})$');
 if parts is not null then bonus:=parts[1]::integer;end if;
 if abs(bonus)>100 then raise exception 'INVALID_DICE';end if;
 for grouptext in select (regexp_matches(cleaned,'([0-9]{1,2}d(?:100|20|12|10|8|6|4))','g'))[1] loop
  n:=split_part(grouptext,'d',1)::integer;faces:=split_part(grouptext,'d',2)::integer;
  count_dice:=count_dice+n;if n<1 or count_dice>50 then raise exception 'INVALID_DICE';end if;
  for i in 1..n loop r:=1+floor(random()*faces)::integer;rolls:=rolls||jsonb_build_array(r);total:=total+r;end loop;
 end loop;
 return jsonb_build_object('dice',cleaned,'rolls',rolls,'total',total+bonus);
end $$;
create function avatar_private.combat_view(cid uuid,me uuid,gm boolean) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare b avatar_private.battles%rowtype; archive jsonb; ev jsonb; econ jsonb; effects jsonb;
begin
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc),'[]') into archive from
 (select id,name,location,round,created_at from avatar_private.battles ab where campaign_id=cid and status='finished' and (gm or exists(select 1 from jsonb_array_elements(ab.units) j where j->>'user_id'=me::text)) order by created_at desc limit 100)x;
 select * into b from avatar_private.battles where campaign_id=cid and status='active' order by created_at desc limit 1;
 if not found or (not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'user_id'=me::text)) then return jsonb_build_object('archive',archive);end if;
 select coalesce(jsonb_object_agg(key,value),'{}') into econ from jsonb_each(b.economy) where gm or key='p:'||me;
 select coalesce(jsonb_agg(j),'[]') into effects from jsonb_array_elements(b.effects) j where gm or j->>'unit_id'='p:'||me or j->'public'='true';
 select coalesce(jsonb_agg(x.v order by x.created_at desc),'[]') into ev from
 (select e.created_at,case when gm then to_jsonb(e)-'undo_data'-'actor'-'request_id'
  when e.kind='roll' and not e.hidden then jsonb_build_object('id',e.id,'kind','roll','status',e.status,'unit_id',e.unit_id,'round',e.round,'payload',e.payload)
  when e.actor=me then jsonb_build_object('id',e.id,'kind',e.kind,'status',e.status,'unit_id',e.unit_id,'target_id',e.target_id,'round',e.round,'payload',e.payload-'private_result'-'calc')
  else jsonb_build_object('id',e.id,'kind',e.kind,'status',e.status,'round',e.round,'payload','{}'::jsonb) end v
 from avatar_private.combat_events e where e.battle_id=b.id and (gm or (not e.hidden and (e.kind='roll' or e.actor=me or (e.kind='proposal' and e.status in ('approved','undone'))))) order by e.created_at desc limit 100)x;
 return jsonb_build_object('archive',archive,'battle_id',b.id,'economy',econ,'effects',effects,'events',ev);
end $$;
create function avatar_private.combat_action(cid uuid,me uuid,gm boolean,archived boolean,action text,args jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare b avatar_private.battles%rowtype; e avatar_private.combat_events%rowtype; u jsonb; t jsonb; a jsonb; z jsonb; original jsonb; rec jsonb; records jsonb:='[]'; before_units jsonb; before_economy jsonb; before_effects jsonb; delta integer; temp integer; hp integer; resource integer; cost integer; amount integer; typ text; slot text; req uuid; secret boolean; payload jsonb; k text; ec jsonb; item text; member uuid; r jsonb; ident text; amount_used integer; new_revision bigint; result jsonb; target_id text; actor_id text; calc jsonb; next_calc jsonb; recovery integer:=0; canonical jsonb;
begin
 if action='combat_archive' then
  select * into b from avatar_private.battles where campaign_id=cid and id=(args->>'battle_id')::uuid and status='finished';
  if not found or (not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'user_id'=me::text)) then raise exception 'ACCESS_DENIED';end if;
  select coalesce(jsonb_agg(v order by created_at desc),'[]') into result from (select created_at,case when gm then to_jsonb(ev)-'undo_data'-'actor'-'request_id' when ev.kind='roll' then jsonb_build_object('kind','roll','status',ev.status,'round',ev.round,'payload',ev.payload) else jsonb_build_object('kind',ev.kind,'status',ev.status,'round',ev.round,'payload',case when ev.actor=me then ev.payload-'private_result'-'calc' else '{}'::jsonb end) end v from avatar_private.combat_events ev where battle_id=b.id and (gm or (not ev.hidden and (ev.kind='roll' or ev.actor=me or (ev.kind='proposal' and ev.status in ('approved','undone'))))) order by created_at desc limit 200)x;
  return jsonb_build_object('id',b.id,'name',b.name,'round',b.round,'events',result,'log',case when gm then b.log else '[]'::jsonb end,'participants',case when gm then coalesce((select jsonb_agg(jsonb_build_object('user_id',j->>'user_id','name',coalesce(avatar_private.battle_hero(cid,j)->>'name','Игрок'))) from jsonb_array_elements(b.units) j where j->>'kind'='player'),'[]') else '[]'::jsonb end);
 end if;
 if archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 select * into b from avatar_private.battles where campaign_id=cid and id=(args->>'battle_id')::uuid for update;
 if not found or (not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'user_id'=me::text)) then raise exception 'ACCESS_DENIED';end if;
 if action='combat_reward' then
  if not gm or b.status<>'finished' then raise exception 'ACCESS_DENIED';end if;
  req:=(args->>'request_id')::uuid;if req is null then raise exception 'INVALID_REQUEST';end if;
  if exists(select 1 from avatar_private.combat_events where battle_id=b.id and actor=me and request_id=req) then return '{}'::jsonb;end if;
  member:=(args->>'user_id')::uuid;
  if not exists(select 1 from jsonb_array_elements(b.units) j where j->>'user_id'=member::text and j->>'kind'='player') then raise exception 'INVALID_RECIPIENT';end if;
  perform avatar_private.campaign_action('reward',jsonb_build_object('id',cid,'user_id',member,'xp',avatar_private.battle_int(args->'xp',0,0,1000000),'gold',avatar_private.battle_int(args->'gold',0,0,1000000)));
  if nullif(args->>'item_id','') is not null then perform avatar_private.campaign_action('grant_item',jsonb_build_object('id',cid,'user_id',member,'item_id',args->>'item_id','quantity',avatar_private.battle_int(args->'quantity',1,1,999),'request_id',req));end if;
  insert into avatar_private.combat_events(battle_id,actor,kind,status,hidden,round,turn_id,payload,request_id) values(b.id,me,'reward','approved',true,b.round,b.turn_id,jsonb_build_object('user_id',member,'xp',args->'xp','gold',args->'gold','item_id',args->'item_id','quantity',args->'quantity'),req);
  perform avatar_private.combat_signal(cid);return '{}'::jsonb;
 end if;
 if b.status<>'active' then raise exception 'BATTLE_NOT_ACTIVE';end if;
 if action in ('combat_roll','combat_propose') then
  req:=(args->>'request_id')::uuid;if req is null then raise exception 'INVALID_REQUEST';end if;
  select * into e from avatar_private.combat_events where battle_id=b.id and actor=me and request_id=req;if found then return jsonb_build_object('id',e.id,'roll',case when e.kind='roll' then e.payload else null end);end if;
  actor_id:=args->>'unit_id';if not gm then actor_id:='p:'||me;end if;
  select j into u from jsonb_array_elements(b.units) j where j->>'id'=actor_id;
  if u is null then raise exception 'ACCESS_DENIED';end if;
  secret:=gm and coalesce((args->>'hidden')::boolean,false);
  if action='combat_roll' then
   -- Roll text is intentionally generic for non-GM; secret monster identity is never included.
   payload:=avatar_private.combat_dice(args->>'dice');if nullif(args->>'label','') is not null and (not gm or secret) then payload:=payload||jsonb_build_object('label',left(args->>'label',120));end if;
   insert into avatar_private.combat_events(battle_id,actor,unit_id,kind,status,hidden,round,turn_id,payload,request_id) values(b.id,me,actor_id,'roll','approved',secret,b.round,b.turn_id,payload,req) returning * into e;
  else
   if b.paused or b.turn_id='' then raise exception 'BATTLE_NOT_RUNNING';end if;
   slot:=coalesce(args->>'slot','action');typ:=coalesce(args->>'effect','damage');
   if slot not in ('action','bonus','reaction','move','free') or typ not in ('damage','heal','effect','none') then raise exception 'INVALID_COMBAT_ACTION';end if;
   if not gm and slot not in ('reaction','free') and b.turn_id<>actor_id then raise exception 'NOT_YOUR_TURN';end if;
   if not gm and not avatar_private.battle_alive(cid,u) then raise exception 'INVALID_COMBAT_ACTION';end if;
   target_id:=nullif(args->>'target_id','');
   if typ<>'none' and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'id'=target_id) then raise exception 'INVALID_TARGET';end if;
   payload:=jsonb_build_object('name',left(coalesce(nullif(trim(args->>'name'),''),'Действие'),160),'slot',slot,'effect',typ,'cost',avatar_private.battle_int(args->'cost',0,0,9999),'amount',avatar_private.battle_int(args->'amount',0,0,9999),'move',avatar_private.battle_int(args->'move',0,0,300),'condition',left(coalesce(args->>'condition',''),160),'duration',avatar_private.battle_int(args->'duration',1,1,100),'public_effect',coalesce(args->'public_effect'='true',false));
   if args?'calc' then
    calc:=args->'calc';if u->>'kind'<>'player' or jsonb_typeof(calc) is distinct from 'object' or octet_length(calc::text)>50000 or jsonb_typeof(calc->'state') is distinct from 'object' or jsonb_typeof(calc->'expected_resource') is distinct from 'number' or jsonb_typeof(calc->'recovery') is distinct from 'number' then raise exception 'INVALID_COMBAT_ACTION';end if;
    canonical:=avatar_private.combat_record(cid,u);if canonical is null or calc->'expected_resource' is distinct from canonical->'resource' or coalesce(calc->'expected_state','null') is distinct from coalesce(canonical->'calcState','null') then raise exception 'SHEET_CONFLICT';end if;
    if calc#>>'{state,classId}' is distinct from canonical->>'classId' or avatar_private.battle_int(calc->'recovery',0,0,100)<>(calc->>'recovery')::numeric then raise exception 'INVALID_COMBAT_ACTION';end if;
    payload:=payload||jsonb_build_object('calc',calc,'recovery',calc->'recovery');
   end if;
   if nullif(args->>'attack_dice','') is not null then payload:=payload||jsonb_build_object('attack',avatar_private.combat_dice(args->>'attack_dice'));end if;
   if nullif(args->>'effect_dice','') is not null then payload:=payload||jsonb_build_object('effect_roll',avatar_private.combat_dice(args->>'effect_dice'));payload:=jsonb_set(payload,'{amount}',to_jsonb(greatest(0,least(9999,(payload#>>'{effect_roll,total}')::integer))));end if;
   insert into avatar_private.combat_events(battle_id,actor,unit_id,target_id,kind,status,hidden,round,turn_id,payload,request_id) values(b.id,me,actor_id,target_id,'proposal','pending',secret,b.round,b.turn_id,payload,req) returning * into e;
  end if;
  perform avatar_private.combat_signal(cid);return jsonb_build_object('id',e.id,'roll',case when e.kind='roll' then e.payload else null end);
 end if;
 if not gm then raise exception 'ACCESS_DENIED';end if;
 if action not in ('combat_approve','combat_reject','combat_undo','combat_remove_effect') then raise exception 'ACCESS_DENIED';end if;
 if (args->>'revision')::bigint is distinct from b.revision then raise exception 'BATTLE_CONFLICT';end if;
 if action='combat_remove_effect' then
  select coalesce(jsonb_agg(j),'[]') into b.effects from jsonb_array_elements(b.effects) j where j->>'id'<>args->>'effect_id';
  update avatar_private.battles set effects=b.effects,revision=revision+1 where id=b.id;return '{}'::jsonb;
 end if;
 select * into e from avatar_private.combat_events where battle_id=b.id and id=(args->>'event_id')::uuid for update;
 if not found or e.kind<>'proposal' then raise exception 'INVALID_COMBAT_ACTION';end if;
 if action='combat_reject' then
  if e.status<>'pending' then raise exception 'INVALID_COMBAT_ACTION';end if;
  update avatar_private.combat_events set status='rejected' where id=e.id;perform avatar_private.combat_signal(cid);return '{}'::jsonb;
 end if;
 -- Consistent lock order with other cross-account operations. Never replace an entire owner's collection from an old snapshot.
 perform 1 from public.avatar_character_sheets sh where sh.owner in(select user_id from avatar_private.members where campaign_id=cid and status='approved') order by owner for update;
 if action='combat_undo' then
  if e.status<>'approved' or e.applied_revision is distinct from b.revision or e.undo_data is null then raise exception 'UNDO_CONFLICT';end if;
  for r in select value from jsonb_array_elements(e.undo_data->'records') loop
   select j into u from jsonb_array_elements(b.units) j where j->>'id'=r->>'unit_id';
   if u is null or avatar_private.combat_record(cid,u) is distinct from r->'after' then raise exception 'UNDO_CONFLICT';end if;
   perform avatar_private.combat_store(cid,u,r->'before');
  end loop;
  update avatar_private.battles set units=e.undo_data->'units',economy=e.undo_data->'economy',effects=e.undo_data->'effects',revision=revision+1 where id=b.id;
  update avatar_private.combat_events set status='undone',undo_data=null where id=e.id;perform avatar_private.combat_signal(cid);return '{}'::jsonb;
 end if;
 if e.status<>'pending' or b.paused or e.round<>b.round or e.turn_id<>b.turn_id then raise exception 'STALE_COMBAT_ACTION';end if;
 select j into u from jsonb_array_elements(b.units) j where j->>'id'=e.unit_id;
 select j into t from jsonb_array_elements(b.units) j where j->>'id'=e.target_id;
 if u is null then raise exception 'INVALID_COMBAT_ACTION';end if;
 if e.payload->>'effect'<>'none' and t is null then raise exception 'INVALID_TARGET';end if;
 a:=avatar_private.combat_unit(cid,u);if t is not null then z:=avatar_private.combat_unit(cid,t);end if;
 slot:=e.payload->>'slot';typ:=e.payload->>'effect';cost:=avatar_private.battle_int(e.payload->'cost',0,0,9999);amount:=avatar_private.battle_int(args->'amount',avatar_private.battle_int(e.payload->'amount',0,0,9999),0,9999);
 if args->>'outcome'='miss' then amount:=0;typ:='none';elsif args->>'outcome'='auto' and e.payload?'attack' and t is not null then
  if e.payload#>>'{attack,dice}' like '1d20%' and (e.payload#>>'{attack,rolls,0}')::integer=20 then null;
  elsif (e.payload#>>'{attack,dice}' like '1d20%' and (e.payload#>>'{attack,rolls,0}')::integer=1) or (e.payload#>>'{attack,total}')::integer<(z->>'ac')::integer then amount:=0;typ:='none';end if;
 end if;
 if slot not in ('reaction','free') and e.actor<>me and b.turn_id<>e.unit_id then raise exception 'NOT_YOUR_TURN';end if;
 if (a->>'hp')::integer<=0 and e.actor<>me then raise exception 'INVALID_COMBAT_ACTION';end if;
 ec:=coalesce(b.economy->e.unit_id,'{"action":0,"bonus":0,"reaction":0,"move":0}');
 if slot in ('action','bonus','reaction') then
  if coalesce((ec->>slot)::integer,0)>=1 then raise exception 'ACTION_ALREADY_USED';end if;
  ec:=jsonb_set(ec,array[slot],'1'::jsonb,true);
 elsif slot='move' then amount_used:=coalesce((ec->>'move')::integer,0)+avatar_private.battle_int(e.payload->'move',0,0,300);if amount_used>(a->>'speed')::integer then raise exception 'MOVE_LIMIT';end if;ec:=jsonb_set(ec,'{move}',to_jsonb(amount_used),true);end if;
 if cost>(a->>'resource')::integer then raise exception 'INSUFFICIENT_RESOURCE';end if;
 if e.payload?'calc' then
  calc:=e.payload->'calc';canonical:=avatar_private.combat_record(cid,u);
  if canonical is null or calc->'expected_resource' is distinct from canonical->'resource' or coalesce(calc->'expected_state','null') is distinct from coalesce(canonical->'calcState','null') or calc#>>'{state,classId}' is distinct from canonical->>'classId' then raise exception 'SHEET_CONFLICT';end if;
  recovery:=avatar_private.battle_int(calc->'recovery',0,0,100);
  -- The full calculator is client-side; a GM must approve the proposed cost and class state. Never accept arbitrary sheet fields.
  next_calc:=calc->'state';
 end if;
 before_units:=b.units;before_economy:=b.economy;before_effects:=b.effects;
 b.economy:=jsonb_set(b.economy,array[e.unit_id],ec,true);
 -- Capture individual original records, then update only combat fields.
 for r in select j from jsonb_array_elements(b.units) j where j->>'id' in(e.unit_id,e.target_id) loop
  original:=avatar_private.combat_record(cid,r);a:=avatar_private.combat_unit(cid,r);z:=a;
  if r->>'id'=e.unit_id then z:=jsonb_set(z,'{resource}',to_jsonb(least((z->>'maxResource')::integer,(z->>'resource')::integer-cost+recovery)));end if;
  if r->>'id'=e.target_id then
   hp:=(z->>'hp')::integer;temp:=coalesce((z->>'temp')::integer,0);
   if typ='damage' then hp:=greatest(0,hp-greatest(0,amount-temp));temp:=greatest(0,temp-amount);
   elsif typ='heal' then hp:=least((z->>'maxHp')::integer,hp+amount);end if;
   z:=z||jsonb_build_object('hp',hp,'temp',temp);
   if typ='effect' then
    if length(trim(e.payload->>'condition'))=0 then raise exception 'INVALID_COMBAT_ACTION';end if;
    b.effects:=b.effects||jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'unit_id',r->>'id','name',e.payload->>'condition','until_round',b.round+(e.payload->>'duration')::integer,'public',coalesce(args->>'public_effect'='true',false) or e.payload->'public_effect'='true'));
   end if;
  end if;
  if original is not null then
   rec:=original||jsonb_build_object('resource',z->'resource','hp',z->'hp','temp',z->'temp');
   if r->>'id'=e.unit_id and next_calc is not null then rec:=rec||jsonb_build_object('calcState',next_calc);end if;
   if rec is distinct from original then perform avatar_private.combat_store(cid,r,rec);records:=records||jsonb_build_array(jsonb_build_object('unit_id',r->>'id','before',original,'after',rec));end if;
  else
   select jsonb_agg(case when j->>'id'=r->>'id' then j||jsonb_build_object('resource',z->'resource','hp',z->'hp','temp',z->'temp') else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
  end if;
 end loop;
 if jsonb_array_length(b.effects)>200 then raise exception 'BATTLE_LIMIT';end if;
 update avatar_private.battles set units=b.units,economy=b.economy,effects=b.effects,revision=revision+1 where id=b.id returning avatar_private.battles.revision into new_revision;
 update avatar_private.combat_events set status='approved',applied_revision=new_revision,undo_data=jsonb_build_object('units',before_units,'economy',before_economy,'effects',before_effects,'records',records),payload=e.payload||jsonb_build_object('private_result',jsonb_build_object('amount',amount,'effect',typ)) where id=e.id;
 perform avatar_private.combat_signal(cid);return '{}'::jsonb;
end $$;
revoke all on function avatar_private.combat_signal(uuid),avatar_private.combat_signal_trigger(),avatar_private.combat_sheet_signal(),avatar_private.combat_turn(),avatar_private.combat_unit(uuid,jsonb),avatar_private.combat_record(uuid,jsonb),avatar_private.combat_store(uuid,jsonb,jsonb),avatar_private.combat_dice(text),avatar_private.combat_view(uuid,uuid,boolean),avatar_private.combat_action(uuid,uuid,boolean,boolean,text,jsonb) from public,anon,authenticated;
create or replace function avatar_private.campaign_action(action text, args jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); camp avatar_private.campaigns%rowtype; member avatar_private.members%rowtype;
 other avatar_private.members%rowtype; trade avatar_private.trades%rowtype; cid uuid; gm boolean; label text;
 src jsonb; dst jsonb; hero jsonb; target jsonb; item jsonb; newinv jsonb; q integer; xp integer; gold integer; i text;
 assignees uuid[]; quest_scope text;
 npc_fields text[]; npc_facts jsonb; npc_visible boolean;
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
 if action like 'combat_%' then return avatar_private.combat_action(cid,me,gm,camp.archived,action,args);end if;
 if action like 'battle_%' then
  perform 1 from public.avatar_character_sheets sh where sh.owner in(select user_id from avatar_private.members where campaign_id=cid and status='approved') order by owner for update;
  return avatar_private.battle_action(cid,me,gm,camp.archived,action,args);
 end if;
 if action='view' then
  return jsonb_build_object('id',cid,'name',camp.name,'description',camp.description,'archived',camp.archived,'master',gm,'code',case when gm then camp.code end,
   'members',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'label',m.label,'status',m.status,'character_id',m.character_id,'self',m.user_id=me,
    'hero',case when j.value is null then null when gm or m.user_id=me then j.value else jsonb_build_object('id',j.value->>'id','name',j.value->>'name','classId',j.value->>'classId','level',j.value->'level','mainSub',j.value->>'mainSub','secondSub',j.value->>'secondSub','appearance',j.value->>'appearance','portrait',j.value->>'portrait') end))
    from avatar_private.members m left join public.avatar_character_sheets s on s.owner=m.user_id left join lateral (select value from jsonb_array_elements(coalesce(s.characters,'[]')) where value->>'id'=m.character_id limit 1) j on true where m.campaign_id=cid and (gm or m.status='approved')),'[]'),
   'battle',avatar_private.battle_view(cid,me,gm),
   'combat',avatar_private.combat_view(cid,me,gm),
   'npcs',coalesce((select jsonb_agg(case when gm then jsonb_build_object('id',n.id,'npc_id',n.npc_id,'visible',n.visible,'fields',n.fields,'facts',n.facts) else avatar_private.npc_public(n.id,j.value,n.fields,n.facts) end order by n.id) from avatar_private.campaign_npcs n join public.avatar_character_sheets sh on sh.owner=camp.owner join lateral (select value from jsonb_array_elements(sh.characters) where value->>'id'=n.npc_id and value->>'recordKind' in ('simple','detailed') limit 1) j on true where n.campaign_id=cid and (gm or n.visible)),'[]'::jsonb),
   'records',coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc) from avatar_private.records r where r.campaign_id=cid and (case when r.kind='quests' then gm or me=any(r.assigned_users) else r.visibility='public' or r.author=me end)),'[]'),
   'trades',coalesce((select jsonb_agg(to_jsonb(t) order by t.created_at desc) from avatar_private.trades t where t.campaign_id=cid and (gm or me in(t.sender,t.recipient))),'[]'),
   'history',coalesce((select jsonb_agg(to_jsonb(a) order by a.id desc) from (select * from avatar_private.activity where campaign_id=cid order by id desc limit 100) a),'[]'));
 end if;
 if action in ('sheet_read','sheet_update') then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=camp.owner or (not gm and other.user_id<>me) then raise exception 'ACCESS_DENIED';end if;
  if action='sheet_update' and camp.archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
  select characters into src from public.avatar_character_sheets where owner=other.user_id for update;
  select j into hero from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=other.character_id and coalesce(j->>'recordKind','player')='player';
  if hero is null then raise exception 'INVALID_CHARACTER';end if;
  if action='sheet_read' then return hero;end if;
  if hero is distinct from args->'expected' then raise exception 'SHEET_CONFLICT';end if;
  target:=args->'replacement';
  if jsonb_typeof(target) is distinct from 'object' or target->>'id' is distinct from other.character_id
   or coalesce(target->>'recordKind','player')<>'player' or octet_length(target::text)>4000000
   or jsonb_typeof(target->'stats') is distinct from 'object' or jsonb_typeof(target->'skills') is distinct from 'object'
   or jsonb_typeof(target->'inventory') is distinct from 'array' or jsonb_typeof(target->'custom') is distinct from 'array'
   or jsonb_typeof(target->'name') is distinct from 'string' or jsonb_typeof(target->'level') is distinct from 'number'
   or jsonb_typeof(target->'hp') is distinct from 'number' or jsonb_typeof(target->'resource') is distinct from 'number'
   or target->>'classId' not in ('water','earth','fire','air','martial','avatar') then raise exception 'INVALID_CHARACTER';end if;
  update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=other.character_id then target else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=other.user_id;
  return target;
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
 elsif action='npc_config' and gm then
  i:=args->>'npc_id';
  if i is null or length(i)>100 then raise exception 'INVALID_NPC';end if;
  select characters into src from public.avatar_character_sheets where owner=me for update;
  if not exists(select 1 from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=i and j->>'recordKind' in ('simple','detailed')) then raise exception 'INVALID_NPC';end if;
  if jsonb_typeof(args->'visible') is distinct from 'boolean' or jsonb_typeof(args->'fields') is distinct from 'array' or jsonb_typeof(args->'facts') is distinct from 'array' then raise exception 'INVALID_NPC_CONFIG';end if;
  if jsonb_array_length(args->'fields')>130 or jsonb_array_length(args->'facts')>100 then raise exception 'INVALID_NPC_CONFIG';end if;
  npc_visible:=(args->>'visible')::boolean;
  select coalesce(array_agg(distinct value order by value),'{}'::text[]) into npc_fields from jsonb_array_elements_text(args->'fields');
  if exists(select 1 from unnest(npc_fields) f where f is null or f not in ('name','portrait','health','class','level','appearance','nation','occupation','location','attitude','ac','resource','conditions','stat:str','stat:dex','stat:con','stat:int','stat:wis','stat:cha') and not exists(select 1 from jsonb_array_elements(coalesce((select case when jsonb_typeof(j->'npcCombatActions')='array' then j->'npcCombatActions' else '[]' end from jsonb_array_elements(src) j where j->>'id'=i),'[]')) a where f='action:'||(a->>'id'))) then raise exception 'INVALID_NPC_CONFIG';end if;
  if exists(select 1 from jsonb_array_elements(args->'facts') j where jsonb_typeof(j) is distinct from 'object' or jsonb_typeof(j->'title') is distinct from 'string' or jsonb_typeof(j->'text') is distinct from 'string' or jsonb_typeof(j->'visible') is distinct from 'boolean' or length(trim(j->>'title')) not between 1 and 160 or length(j->>'text')>20000) then raise exception 'INVALID_NPC_CONFIG';end if;
  select coalesce(jsonb_agg(jsonb_build_object('title',trim(j->>'title'),'text',j->>'text','visible',(j->>'visible')::boolean) order by ord),'[]'::jsonb) into npc_facts from jsonb_array_elements(args->'facts') with ordinality a(j,ord);
  insert into avatar_private.campaign_npcs(campaign_id,npc_id,visible,fields,facts) values(cid,i,npc_visible,npc_fields,npc_facts)
  on conflict(campaign_id,npc_id) do update set visible=excluded.visible,fields=excluded.fields,facts=excluded.facts;
 elsif action='npc_legacy_visibility' and gm then
  if args->>'visibility' is null or args->>'visibility' not in ('public','private') then raise exception 'INVALID_NPC_CONFIG';end if;
  update avatar_private.records set visibility=args->>'visibility' where campaign_id=cid and kind='npcs' and id=(args->>'record_id')::uuid and author=me;
  if not found then raise exception 'INVALID_NPC';end if;
 elsif action='npc_unlink' and gm then
  delete from avatar_private.campaign_npcs where campaign_id=cid and npc_id=args->>'npc_id';
 elsif action in ('quest_create','quest_assign') and gm then
  quest_scope:=args->>'scope';
  if quest_scope='all' then
   select coalesce(array_agg(m.user_id order by m.user_id),'{}'::uuid[]) into assignees from avatar_private.members m where m.campaign_id=cid and m.status='approved' and m.user_id<>camp.owner;
  elsif quest_scope='selected' then
   if jsonb_typeof(args->'assignees') is distinct from 'array' or jsonb_array_length(args->'assignees') not between 1 and 500 then raise exception 'INVALID_ASSIGNEES';end if;
   select array_agg(distinct value::uuid order by value::uuid) into assignees from jsonb_array_elements_text(args->'assignees');
   if exists(select 1 from unnest(assignees) a(user_id) where a.user_id is null or a.user_id=camp.owner or not exists(select 1 from avatar_private.members m where m.campaign_id=cid and m.user_id=a.user_id and m.status='approved')) then raise exception 'INVALID_ASSIGNEES';end if;
  elsif quest_scope='private' then assignees:='{}'::uuid[];
  else raise exception 'INVALID_ASSIGNEES';
  end if;
  if quest_scope<>'private' and cardinality(assignees)=0 then raise exception 'INVALID_ASSIGNEES';end if;
  if action='quest_create' then
   insert into avatar_private.records(campaign_id,author,kind,name,description,visibility,assigned_users)
   values(cid,me,'quests',trim(args->>'name'),left(coalesce(args->>'description',''),20000),case when quest_scope='private' then 'private' else 'public' end,assignees);
  else
   update avatar_private.records set assigned_users=assignees,visibility=case when quest_scope='private' then 'private' else 'public' end where id=(args->>'record_id')::uuid and campaign_id=cid and kind='quests' and author=me;
   if not found then raise exception 'INVALID_QUEST';end if;
  end if;
 elsif action='record' and (gm or args->>'kind'='notes') and args->>'kind'<>'quests' then
  insert into avatar_private.records(campaign_id,author,kind,name,description,visibility) values(cid,me,args->>'kind',trim(args->>'name'),left(coalesce(args->>'description',''),20000),args->>'visibility');
 elsif action='finish' then
  update avatar_private.records set status='done' where id=(args->>'record_id')::uuid and campaign_id=cid and author=me and (kind<>'quests' or gm);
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
 elsif action='grant_item' and gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=camp.owner then raise exception 'INVALID_RECIPIENT';end if;
  q:=(args->>'quantity')::integer;
  if q is null or q not between 1 and 999 then raise exception 'INVALID_QUANTITY';end if;
  if (args->>'request_id') is null then raise exception 'INVALID_REQUEST';end if;
  if exists(select 1 from avatar_private.item_grants where campaign_id=cid and request_id=(args->>'request_id')::uuid) then
   if exists(select 1 from avatar_private.item_grants where campaign_id=cid and request_id=(args->>'request_id')::uuid and recipient=other.user_id and item_id=args->>'item_id' and quantity=q) then return '{}'::jsonb;end if;
   raise exception 'INVALID_REQUEST';
  end if;
  perform 1 from public.avatar_character_sheets where owner in(me,other.user_id) order by owner for update;
  select characters into src from public.avatar_character_sheets where owner=me;
  select j into item from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=args->>'item_id' and j->>'recordKind'='items';
  if item is null then raise exception 'INVALID_ITEM';end if;
  select characters into dst from public.avatar_character_sheets where owner=other.user_id;
  select j into target from jsonb_array_elements(coalesce(dst,'[]')) j where j->>'id'=other.character_id and coalesce(j->>'recordKind','player')='player';
  if target is null then raise exception 'INVALID_CHARACTER';end if;
  if nullif(item->>'bookItemId','') is not null then
   newinv:=jsonb_build_object('id',gen_random_uuid()::text,'itemId',item->>'bookItemId','name',coalesce(item->>'name','Предмет'),'qty',q);
  else
   -- Only canonical public item fields; private GM notes and unknown keys never leave the source.
   newinv:=jsonb_build_object('id',gen_random_uuid()::text,'itemId',null,'name',coalesce(item->>'name','Предмет'),'qty',q,'customDefinition',
    (select coalesce(jsonb_object_agg(k,v),'{}'::jsonb) from jsonb_each(item) a(k,v) where k=any(array['id','recordKind','name','category','rarity','weight','price','attune','charges','damage','armor','properties','description','effect','source'])));
  end if;
  target:=jsonb_set(target,'{inventory}',coalesce(target->'inventory','[]')||jsonb_build_array(newinv),true);
  update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=other.character_id then target else j end order by ord) from jsonb_array_elements(dst) with ordinality a(j,ord)) where owner=other.user_id;
  insert into avatar_private.item_grants values(cid,(args->>'request_id')::uuid,other.user_id,item->>'id',q);
  insert into avatar_private.activity(campaign_id,message) values(cid,'Мастер выдал: '||coalesce(item->>'name','Предмет')||' ×'||q||' → '||coalesce(target->>'name','Герой'));
 elsif action='offer_gold' and not gm then
  select * into other from avatar_private.members where campaign_id=cid and user_id=(args->>'user_id')::uuid and status='approved' and character_id is not null;
  if not found or other.user_id=me or member.character_id is null then raise exception 'INVALID_RECIPIENT';end if;
  q:=(args->>'quantity')::integer;if q is null or q not between 1 and 999 then raise exception 'INVALID_QUANTITY';end if;
  select characters into src from public.avatar_character_sheets where owner=me;
  select j into hero from jsonb_array_elements(coalesce(src,'[]')) j where j->>'id'=member.character_id;
  if hero is null or coalesce((hero->>'gold')::numeric,0)<q then raise exception 'INSUFFICIENT_GOLD';end if;
  insert into avatar_private.trades(campaign_id,sender,recipient,source_id,target_id,item_id,item_name,quantity,transfer_kind) values(cid,me,other.user_id,member.character_id,other.character_id,'','Золотые монеты',q,'gold');
 elsif action='offer' and not gm then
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
   if trade.transfer_kind='gold' then
    if hero is null or target is null or coalesce((hero->>'gold')::numeric,0)<trade.quantity then raise exception 'INSUFFICIENT_GOLD';end if;
    hero:=jsonb_set(hero,'{gold}',to_jsonb(coalesce((hero->>'gold')::numeric,0)-trade.quantity),true);
    target:=jsonb_set(target,'{gold}',to_jsonb(coalesce((target->>'gold')::numeric,0)+trade.quantity),true);
   else
   select j into item from jsonb_array_elements(coalesce(hero->'inventory','[]')) j where j->>'id'=trade.item_id;
   if target is null or item is null or coalesce((item->>'qty')::integer,0)<trade.quantity then raise exception 'INSUFFICIENT_ITEMS';end if;
   newinv:=coalesce((select jsonb_agg(case when j->>'id'=trade.item_id then j||jsonb_build_object('qty',(j->>'qty')::integer-trade.quantity) else j end order by ord) from jsonb_array_elements(hero->'inventory') with ordinality a(j,ord) where j->>'id'<>trade.item_id or (j->>'qty')::integer>trade.quantity),'[]');
   hero:=jsonb_set(hero,'{inventory}',newinv);
   target:=jsonb_set(target,'{inventory}',coalesce(target->'inventory','[]')||jsonb_build_array(item||jsonb_build_object('id',gen_random_uuid()::text,'qty',trade.quantity)),true);
   end if;
   update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=trade.source_id then hero else j end order by ord) from jsonb_array_elements(src) with ordinality a(j,ord)) where owner=trade.sender;
   update public.avatar_character_sheets set characters=(select jsonb_agg(case when j->>'id'=trade.target_id then target else j end order by ord) from jsonb_array_elements(dst) with ordinality a(j,ord)) where owner=trade.recipient;
   update avatar_private.trades set status='accepted' where id=trade.id;
   insert into avatar_private.activity(campaign_id,message) values(cid,coalesce(hero->>'name','Герой')||' → '||coalesce(target->>'name','Герой')||': '||trade.item_name||' ×'||trade.quantity);
  end if;
 else raise exception 'ACCESS_DENIED';
 end if;
 return '{}'::jsonb;
end $$;
