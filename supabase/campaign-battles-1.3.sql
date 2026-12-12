-- Campaign battles: private state, canonical player sheets, separately copied NPC/creature units.
create table avatar_private.battles (
 id uuid primary key default gen_random_uuid(),
 campaign_id uuid not null references avatar_private.campaigns(id) on delete cascade,
 name text not null, location text not null default '',
 status text not null default 'active' check(status in ('active','finished')),
 round integer not null default 1, turn_id text not null default '',
 paused boolean not null default false, log jsonb not null default '[]'::jsonb,
 units jsonb not null default '[]'::jsonb,
 revision bigint not null default 0,
 created_at timestamptz not null default now()
);
create unique index avatar_one_active_battle on avatar_private.battles(campaign_id) where status='active';
alter table avatar_private.battles enable row level security;
revoke all on avatar_private.battles from public,anon,authenticated;
create function avatar_private.battle_hero(cid uuid, u jsonb) returns jsonb language sql stable security invoker set search_path='' as $$
 select j.value from avatar_private.members m join public.avatar_character_sheets sh on sh.owner=m.user_id
 cross join lateral jsonb_array_elements(sh.characters) j
 where m.campaign_id=cid and m.status='approved' and m.user_id::text=u->>'user_id' and m.character_id=u->>'character_id'
 and j.value->>'id'=m.character_id and coalesce(j.value->>'recordKind','player')='player' limit 1
$$;
create function avatar_private.battle_int(v jsonb, fallback integer, lo integer, hi integer) returns integer language sql immutable security invoker set search_path='' as $$
 select case when jsonb_typeof(v)='number' then greatest(lo,least(hi,trunc((v#>>'{}')::numeric)))::integer else fallback end
$$;
create function avatar_private.battle_enemy(raw jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare mh integer; mr integer; actions jsonb; a jsonb; stats jsonb;
begin
 if jsonb_typeof(raw) is distinct from 'object' or octet_length(raw::text)>1000000 then raise exception 'INVALID_BATTLE_UNIT';end if;
 mh:=avatar_private.battle_int(raw->'maxHp',10,1,9999);
 mr:=avatar_private.battle_int(raw->'maxResource',0,0,9999);
 select coalesce(jsonb_object_agg(k,avatar_private.battle_int(raw->'stats'->k,10,1,40)),'{}') into stats from unnest(array['str','dex','con','int','wis','cha']) k where raw->'stats'?k;
 select coalesce(jsonb_agg(jsonb_build_object('id',gen_random_uuid()::text,'name',left(coalesce(j->>'name','Приём'),120),'kind',left(coalesce(j->>'kind','Действие'),60),'text',left(coalesce(j->>'text',''),20000),'bonus',avatar_private.battle_int(j->'bonus',0,-30,30),'dice',left(coalesce(j->>'dice',''),50),'dc',avatar_private.battle_int(j->'dc',0,0,40))),'[]') into actions from (select j from jsonb_array_elements(case when jsonb_typeof(raw->'actions')='array' then raw->'actions' else '[]' end) j where jsonb_typeof(j)='object' limit 100) a;
 return jsonb_build_object('id',gen_random_uuid()::text,'kind','enemy','name',left(coalesce(nullif(trim(raw->>'name'),''),'Существо'),100),'side',case when raw->>'side' in ('ally','enemy','neutral') then raw->>'side' else 'enemy' end,'source',left(coalesce(raw->>'source',''),180),'portrait',left(coalesce(raw->>'portrait',''),1000000),'description',left(coalesce(raw->>'description',''),20000),'classId',left(coalesce(raw->>'classId',''),100),'level',case when jsonb_typeof(raw->'level')='number' then avatar_private.battle_int(raw->'level',1,1,20) else null end,'stats',stats,'hp',avatar_private.battle_int(raw->'hp',mh,0,mh),'maxHp',mh,'temp',avatar_private.battle_int(raw->'temp',0,0,9999),'ac',avatar_private.battle_int(raw->'ac',10,0,99),'initMod',avatar_private.battle_int(raw->'initMod',0,-30,30),'initiative',null,'resource',avatar_private.battle_int(raw->'resource',mr,0,mr),'maxResource',mr,'conditions',left(coalesce(raw->>'conditions',''),1000),'notes',left(coalesce(raw->>'notes',''),20000),'actions',actions,'revealed','[]'::jsonb);
end $$;
create function avatar_private.battle_order(cid uuid, units jsonb) returns jsonb language sql stable security invoker set search_path='' as $$
 select coalesce(jsonb_agg(u order by avatar_private.battle_int(u->'initiative',-1000,-100,100) desc,avatar_private.battle_int(u->'orderMod',avatar_private.battle_int(u->'initMod',0,-30,30),-30,30) desc,ord),'[]')
 from jsonb_array_elements(units) with ordinality a(u,ord)
$$;
create function avatar_private.battle_alive(cid uuid,u jsonb) returns boolean language sql stable security invoker set search_path='' as $$
 select case when u->>'kind'='player' then avatar_private.battle_hero(cid,u) is not null and avatar_private.battle_int(avatar_private.battle_hero(cid,u)->'hp',1,0,99999)>0 else avatar_private.battle_int(u->'hp',0,0,9999)>0 end
$$;
create function avatar_private.battle_view(cid uuid,me uuid,gm boolean) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare b avatar_private.battles%rowtype; u jsonb; v jsonb; result jsonb:='[]'; fields jsonb; acts jsonb; st jsonb; idx integer:=0;
begin
 select * into b from avatar_private.battles where campaign_id=cid order by (status='active') desc,created_at desc,id desc limit 1;
 if not found then return null;end if;
 if not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'kind'='player' and j->>'user_id'=me::text) then return null;end if;
 for u in select value from jsonb_array_elements(avatar_private.battle_order(cid,b.units)) loop
  if u->>'kind'='player' then
   v:=jsonb_build_object('id',u->>'id','kind','player','user_id',u->>'user_id','initiative',u->'initiative');
  elsif gm then v:=u;
  else
   idx:=avatar_private.battle_int(u->'publicNumber',1,1,99999);
   fields:=coalesce(u->'revealed','[]');
   v:=jsonb_build_object('id',u->>'id','kind','enemy','side',u->>'side','label',case when u->>'side'='ally' then 'Союзник ' when u->>'side'='neutral' then 'Нейтральный участник ' else 'Противник ' end||idx);
   select coalesce(jsonb_object_agg(key,value),'{}') into st from jsonb_each(u) where key in ('name','portrait','description','classId','level','ac','initiative','conditions') and fields?key;
   v:=v||st;
   if fields?'health' then v:=v||jsonb_build_object('hp',u->'hp','maxHp',u->'maxHp','temp',u->'temp');end if;
   if fields?'resource' then v:=v||jsonb_build_object('resource',u->'resource','maxResource',u->'maxResource');end if;
   select coalesce(jsonb_object_agg(key,value),'{}') into st from jsonb_each(coalesce(u->'stats','{}')) where fields?('stat:'||key);
   if st<>'{}' then v:=v||jsonb_build_object('stats',st);end if;
   select coalesce(jsonb_agg(j),'[]') into acts from jsonb_array_elements(coalesce(u->'actions','[]')) j where fields?('action:'||(j->>'id'));
   if acts<>'[]' then v:=v||jsonb_build_object('actions',acts);end if;
  end if;
  result:=result||jsonb_build_array(v);
 end loop;
 return jsonb_build_object('id',b.id,'name',b.name,'location',b.location,'status',b.status,'round',b.round,'turn_id',b.turn_id,'paused',b.paused,'revision',b.revision,'units',result,'log',case when gm then b.log else '[]'::jsonb end);
end $$;
create function avatar_private.battle_action(cid uuid,me uuid,gm boolean,archived boolean,action text,args jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare b avatar_private.battles%rowtype; u jsonb; e jsonb; h jsonb; arr jsonb:='[]'; p jsonb; chosen uuid[]; m avatar_private.members%rowtype; k text; n integer; ord jsonb; next_id text; seen boolean; wrapped boolean; wanted text; patch jsonb; rev bigint; num_players integer:=0; a jsonb; fields jsonb; event text; actor_label text;
begin
 if archived then raise exception 'CAMPAIGN_ARCHIVED';end if;
 if action='battle_start' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if exists(select 1 from avatar_private.battles where campaign_id=cid and status='active') then raise exception 'BATTLE_ALREADY_ACTIVE';end if;
  select j into e from public.avatar_character_sheets sh cross join lateral jsonb_array_elements(sh.characters) j where sh.owner=me and j->>'id'=args->>'template_id' and j->>'recordKind'='encounters' limit 1;
  if e is null then raise exception 'INVALID_BATTLE_TEMPLATE';end if;
  if args->>'scope'='all' then
   select coalesce(array_agg(user_id),'{}') into chosen from avatar_private.members where campaign_id=cid and status='approved' and user_id<>me and character_id is not null;
  elsif args->>'scope'='selected' and jsonb_typeof(args->'players')='array' then
   if jsonb_array_length(args->'players') not between 1 and 100 then raise exception 'INVALID_BATTLE_PLAYERS';end if;
   select array_agg(distinct value::uuid) into chosen from jsonb_array_elements_text(args->'players');
  else raise exception 'INVALID_BATTLE_PLAYERS';end if;
  if cardinality(chosen) not between 1 and 100 then raise exception 'INVALID_BATTLE_PLAYERS';end if;
  for m in select * from avatar_private.members where campaign_id=cid and user_id=any(chosen) and user_id<>me and status='approved' and character_id is not null order by user_id loop
   u:=jsonb_build_object('id','p:'||m.user_id,'kind','player','user_id',m.user_id,'character_id',m.character_id,'initiative',null);
   h:=avatar_private.battle_hero(cid,u);
   if h is null then raise exception 'INVALID_BATTLE_PLAYERS';end if;
   arr:=arr||jsonb_build_array(u);num_players:=num_players+1;
  end loop;
  if num_players<>cardinality(chosen) then raise exception 'INVALID_BATTLE_PLAYERS';end if;
  -- Previously copied player templates are never used instead of selected live sheets.
  for u in select value from jsonb_array_elements(case when jsonb_typeof(e->'participants')='array' then e->'participants' else '[]' end) loop
   if coalesce(u->>'source','') like 'Игрок ·%' then continue;end if;
   arr:=arr||jsonb_build_array(avatar_private.battle_enemy(u)||jsonb_build_object('publicNumber',jsonb_array_length(arr)-num_players+1));
  end loop;
  if jsonb_array_length(arr)>100 or octet_length(arr::text)>12000000 then raise exception 'BATTLE_LIMIT';end if;
  insert into avatar_private.battles(campaign_id,name,location,units,log) values(cid,left(coalesce(e->>'name','Сражение'),100),left(coalesce(e->>'location',''),200),arr,jsonb_build_array('Сражение подготовлено')) returning * into b;
  return jsonb_build_object('id',b.id);
 end if;
 select * into b from avatar_private.battles where campaign_id=cid and id=(args->>'battle_id')::uuid and status='active' for update;
 if not found then raise exception 'BATTLE_NOT_ACTIVE';end if;
 if not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'kind'='player' and j->>'user_id'=me::text) then raise exception 'ACCESS_DENIED';end if;
 if (args->>'revision')::bigint is distinct from b.revision then raise exception 'BATTLE_CONFLICT';end if;
 wanted:=args->>'unit_id';
 select value into u from jsonb_array_elements(b.units) where value->>'id'=wanted;
 if action='battle_initiative' then
  if not gm and (u is null or u->>'kind'<>'player' or u->>'user_id'<>me::text) then raise exception 'ACCESS_DENIED';end if;
  if b.turn_id<>'' then raise exception 'BATTLE_ALREADY_RUNNING';end if;
  for p in select value from jsonb_array_elements(b.units) loop
   if (gm and wanted is null) or p->>'id'=wanted then
    n:=case when p->>'kind'='player' then floor((avatar_private.battle_int(avatar_private.battle_hero(cid,p)#>'{stats,dex}',10,1,30)-10)/2.0)::integer else avatar_private.battle_int(p->'initMod',0,-30,30) end;
    p:=p||jsonb_build_object('orderMod',n);
    p:=jsonb_set(p,'{initiative}',to_jsonb(case when jsonb_typeof(args->'value')='number' and wanted is not null then avatar_private.battle_int(args->'value',0,-100,100) else 1+floor(random()*20)::integer+n end));
   end if;
   arr:=arr||jsonb_build_array(p);
  end loop;
  b.units:=arr;
 elsif action in ('battle_begin','battle_next') then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if b.paused then raise exception 'BATTLE_PAUSED';end if;
  if action='battle_begin' and b.turn_id<>'' then raise exception 'BATTLE_ALREADY_RUNNING';end if;
  if action='battle_next' and b.turn_id='' then raise exception 'BATTLE_NOT_RUNNING';end if;
  if exists(select 1 from jsonb_array_elements(b.units) j where jsonb_typeof(j->'initiative') is distinct from 'number') then raise exception 'BATTLE_NEEDS_INITIATIVE';end if;
  ord:=avatar_private.battle_order(cid,b.units);seen:=b.turn_id='';wrapped:=false;next_id:=null;
  for p in select value from jsonb_array_elements(ord) loop
   if seen and avatar_private.battle_alive(cid,p) then next_id:=p->>'id';exit;end if;
   if p->>'id'=b.turn_id then seen:=true;end if;
  end loop;
  if next_id is null then
   select j->>'id' into next_id from jsonb_array_elements(ord) j where avatar_private.battle_alive(cid,j) limit 1;
   wrapped:=b.turn_id<>'';
  end if;
  if next_id is null then raise exception 'BATTLE_NO_LIVING';end if;
  b.turn_id:=next_id;if wrapped then b.round:=b.round+1;end if;
 elsif action='battle_pause' and gm then
  if b.turn_id='' then raise exception 'BATTLE_NOT_RUNNING';end if;b.paused:=not b.paused;
 elsif action='battle_reset' and gm then
  select coalesce(jsonb_agg((j-'orderMod')||jsonb_build_object('initiative',null) order by pos),'[]') into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
  b.turn_id:='';b.round:=1;b.paused:=false;
 elsif action='battle_finish' then
  if not gm then raise exception 'ACCESS_DENIED';end if;b.status:='finished';
 elsif action='battle_add' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if jsonb_array_length(b.units)>=100 then raise exception 'BATTLE_LIMIT';end if;
  select coalesce(max(avatar_private.battle_int(j->'publicNumber',0,0,99999)),0)+1 into n from jsonb_array_elements(b.units) j;
  p:=avatar_private.battle_enemy(args->'unit')||jsonb_build_object('publicNumber',n);
  if b.turn_id<>'' then p:=p||jsonb_build_object('orderMod',avatar_private.battle_int(p->'initMod',0,-30,30),'initiative',1+floor(random()*20)::integer+avatar_private.battle_int(p->'initMod',0,-30,30));end if;
  b.units:=b.units||jsonb_build_array(p);
 elsif action='battle_update' then
  if not gm or u is null or u->>'kind'<>'enemy' then raise exception 'ACCESS_DENIED';end if;
  patch:=args->'patch';
  if jsonb_typeof(patch) is distinct from 'object' then raise exception 'INVALID_BATTLE_UNIT';end if;
  for k in select jsonb_object_keys(patch) loop
   if k in ('hp','maxHp','temp','ac','resource','maxResource','initMod','level') then
    n:=case k when 'maxHp' then avatar_private.battle_int(patch->k,10,1,9999) when 'ac' then avatar_private.battle_int(patch->k,10,0,99) when 'initMod' then avatar_private.battle_int(patch->k,0,-30,30) when 'level' then avatar_private.battle_int(patch->k,1,1,20) else avatar_private.battle_int(patch->k,0,0,9999) end;
    u:=jsonb_set(u,array[k],to_jsonb(n),true);
   elsif k in ('name','conditions','description','notes','classId') and jsonb_typeof(patch->k)='string' then
    u:=jsonb_set(u,array[k],to_jsonb(left(patch->>k,case when k='name' then 100 when k='conditions' then 1000 when k='classId' then 100 else 20000 end)),true);
   elsif k='stats' and jsonb_typeof(patch->k)='object' then
    select coalesce(jsonb_object_agg(key,avatar_private.battle_int(value,10,1,40)),'{}') into a from jsonb_each(patch->k) where key in ('str','dex','con','int','wis','cha');
    u:=jsonb_set(u,'{stats}',a,true);
   elsif k='revealed' and jsonb_typeof(patch->k)='array' then
    if jsonb_array_length(patch->k)>120 then raise exception 'INVALID_BATTLE_UNIT';end if;
    select coalesce(jsonb_agg(distinct j),'[]') into fields from jsonb_array_elements_text(patch->k) j where j in ('name','portrait','description','classId','level','health','resource','ac','initiative','conditions','stat:str','stat:dex','stat:con','stat:int','stat:wis','stat:cha') or exists(select 1 from jsonb_array_elements(u->'actions') acts(value) where j='action:'||(acts.value->>'id'));
    u:=jsonb_set(u,'{revealed}',fields,true);
   else raise exception 'INVALID_BATTLE_UNIT';end if;
  end loop;
  u:=jsonb_set(u,'{hp}',to_jsonb(least((u->>'hp')::integer,(u->>'maxHp')::integer)));
  u:=jsonb_set(u,'{resource}',to_jsonb(least((u->>'resource')::integer,(u->>'maxResource')::integer)));
  select jsonb_agg(case when j->>'id'=wanted then u else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
 elsif action='battle_ability_add' and gm then
  if u is null or u->>'kind'<>'enemy' or jsonb_array_length(u->'actions')>=100 then raise exception 'INVALID_BATTLE_UNIT';end if;
  patch:=args->'ability';
  if jsonb_typeof(patch) is distinct from 'object' or jsonb_typeof(patch->'name') is distinct from 'string' or length(trim(patch->>'name'))=0 then raise exception 'INVALID_BATTLE_UNIT';end if;
  a:=jsonb_build_object('id',gen_random_uuid()::text,'name',left(trim(patch->>'name'),120),'kind',left(coalesce(patch->>'kind','Действие'),60),'text',left(coalesce(patch->>'text',''),20000),'bonus',avatar_private.battle_int(patch->'bonus',0,-30,30),'dice',left(coalesce(patch->>'dice',''),50),'dc',avatar_private.battle_int(patch->'dc',0,0,40));
  u:=jsonb_set(u,'{actions}',u->'actions'||jsonb_build_array(a));
  select jsonb_agg(case when j->>'id'=wanted then u else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
 elsif action='battle_ability_remove' and gm then
  if u is null or u->>'kind'<>'enemy' then raise exception 'INVALID_BATTLE_UNIT';end if;
  k:=args->>'ability_id';
  u:=jsonb_set(u,'{actions}',coalesce((select jsonb_agg(j order by pos) from jsonb_array_elements(u->'actions') with ordinality x(j,pos) where j->>'id'<>k),'[]'));
  u:=jsonb_set(u,'{revealed}',coalesce((select jsonb_agg(j) from jsonb_array_elements_text(u->'revealed') j where j<>'action:'||k),'[]'));
  select jsonb_agg(case when j->>'id'=wanted then u else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
 elsif action='battle_remove' and gm then
  if u is null or u->>'kind'<>'enemy' or b.turn_id=wanted then raise exception 'INVALID_BATTLE_UNIT';end if;
  select coalesce(jsonb_agg(j order by pos),'[]') into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos) where j->>'id'<>wanted;
 elsif action='battle_damage' then
  if not gm or u is null or u->>'kind'<>'enemy' then raise exception 'ACCESS_DENIED';end if;
  n:=avatar_private.battle_int(args->'amount',0,0,9999);
  if args->>'mode'='heal' then u:=jsonb_set(u,'{hp}',to_jsonb(least((u->>'maxHp')::integer,(u->>'hp')::integer+n)));
  elsif args->>'mode'='damage' then
   u:=jsonb_set(u,'{hp}',to_jsonb(greatest(0,(u->>'hp')::integer-greatest(0,n-(u->>'temp')::integer))));
   u:=jsonb_set(u,'{temp}',to_jsonb(greatest(0,(u->>'temp')::integer-n)));
  else raise exception 'INVALID_BATTLE_UNIT';end if;
  select jsonb_agg(case when j->>'id'=wanted then u else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
 elsif action='battle_end_turn' then
  if gm then raise exception 'ACCESS_DENIED';end if;
  if b.paused then raise exception 'BATTLE_PAUSED';end if;
  if not exists(select 1 from jsonb_array_elements(b.units) j where j->>'id'=b.turn_id and j->>'kind'='player' and j->>'user_id'=me::text) then raise exception 'ACCESS_DENIED';end if;
  ord:=avatar_private.battle_order(cid,b.units);seen:=false;wrapped:=false;next_id:=null;
  for p in select value from jsonb_array_elements(ord) loop
   if seen and avatar_private.battle_alive(cid,p) then next_id:=p->>'id';exit;end if;
   if p->>'id'=b.turn_id then seen:=true;end if;
  end loop;
  if next_id is null then select j->>'id' into next_id from jsonb_array_elements(ord) j where avatar_private.battle_alive(cid,j) limit 1;wrapped:=true;end if;
  if next_id is null then raise exception 'BATTLE_NO_LIVING';end if;
  b.turn_id:=next_id;if wrapped then b.round:=b.round+1;end if;
 else raise exception 'ACCESS_DENIED';end if;
 if octet_length(b.units::text)>12000000 then raise exception 'BATTLE_LIMIT';end if;
 event:=case action when 'battle_initiative' then 'Инициатива обновлена' when 'battle_begin' then 'Начало боя' when 'battle_next' then 'Следующий ход' when 'battle_end_turn' then 'Игрок завершил ход' when 'battle_pause' then case when b.paused then 'Пауза' else 'Бой продолжен' end when 'battle_reset' then 'Инициатива сброшена' when 'battle_finish' then 'Сражение завершено' when 'battle_add' then 'Добавлен участник' when 'battle_remove' then 'Участник удалён' when 'battle_ability_add' then 'Добавлена способность' when 'battle_ability_remove' then 'Удалена способность' when 'battle_damage' then case when args->>'mode'='heal' then 'Лечение ' else 'Урон ' end||coalesce(args->>'amount','') when 'battle_update' then 'Параметры / видимость обновлены' else 'Изменение' end;
 if u is not null then
  actor_label:=case when u->>'kind'='player' then avatar_private.battle_hero(cid,u)->>'name' else u->>'name' end;
 end if;
 b.log:=jsonb_build_array('Раунд '||b.round||' · '||event||case when actor_label is not null then ' · '||actor_label else '' end)||b.log;
 select coalesce(jsonb_agg(j order by pos),'[]') into b.log from (select j,pos from jsonb_array_elements(b.log) with ordinality x(j,pos) order by pos limit 200) l;
 update avatar_private.battles set units=b.units,round=b.round,turn_id=b.turn_id,status=b.status,paused=b.paused,log=b.log,revision=b.revision+1 where id=b.id;
 return '{}'::jsonb;
end $$;
revoke all on function avatar_private.battle_hero(uuid,jsonb),avatar_private.battle_int(jsonb,integer,integer,integer),avatar_private.battle_enemy(jsonb),avatar_private.battle_order(uuid,jsonb),avatar_private.battle_alive(uuid,jsonb),avatar_private.battle_view(uuid,uuid,boolean),avatar_private.battle_action(uuid,uuid,boolean,boolean,text,jsonb) from public,anon,authenticated;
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
 if action like 'battle_%' then return avatar_private.battle_action(cid,me,gm,camp.archived,action,args);end if;
 if action='view' then
  return jsonb_build_object('id',cid,'name',camp.name,'description',camp.description,'archived',camp.archived,'master',gm,'code',case when gm then camp.code end,
   'members',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'label',m.label,'status',m.status,'character_id',m.character_id,'self',m.user_id=me,
    'hero',case when j.value is null then null when gm or m.user_id=me then j.value else jsonb_build_object('id',j.value->>'id','name',j.value->>'name','classId',j.value->>'classId','level',j.value->'level','mainSub',j.value->>'mainSub','secondSub',j.value->>'secondSub','appearance',j.value->>'appearance','portrait',j.value->>'portrait') end))
    from avatar_private.members m left join public.avatar_character_sheets s on s.owner=m.user_id left join lateral (select value from jsonb_array_elements(coalesce(s.characters,'[]')) where value->>'id'=m.character_id limit 1) j on true where m.campaign_id=cid and (gm or m.status='approved')),'[]'),
   'battle',avatar_private.battle_view(cid,me,gm),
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
  if jsonb_array_length(args->'fields')>10 or jsonb_array_length(args->'facts')>100 then raise exception 'INVALID_NPC_CONFIG';end if;
  npc_visible:=(args->>'visible')::boolean;
  select coalesce(array_agg(distinct value order by value),'{}'::text[]) into npc_fields from jsonb_array_elements_text(args->'fields');
  if exists(select 1 from unnest(npc_fields) f where f is null or f not in ('name','portrait','health','class','level','appearance','nation','occupation','location','attitude')) then raise exception 'INVALID_NPC_CONFIG';end if;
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
