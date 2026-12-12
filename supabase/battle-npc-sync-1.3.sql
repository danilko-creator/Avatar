-- Canonical NPCs are linked by record ID, never by name. Only campaign owners can link or mutate them.
create function avatar_private.battle_npc_record(cid uuid,npc_id text) returns jsonb language sql stable security invoker set search_path='' as $$
 select j.value from avatar_private.campaigns c join public.avatar_character_sheets sh on sh.owner=c.owner
 cross join lateral jsonb_array_elements(sh.characters) j
 where c.id=cid and j.value->>'id'=npc_id and j.value->>'recordKind' in ('simple','detailed') limit 1
$$;
create function avatar_private.battle_npc_stats(n jsonb) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare simple boolean:=n->>'recordKind'='simple'; lvl integer; hit integer; con integer; dex integer; wis integer; mh integer; mr integer; armor integer; r integer[]:=array[4,5,6,7,9,10,11,12,14,15,16,17,19,20,21,22,24,26,28,30]; st jsonb;
begin
 lvl:=avatar_private.battle_int(n->'level',1,1,20);
 hit:=case when n->>'classId' in ('earth','martial') then 10 else 8 end;
 select jsonb_object_agg(k,avatar_private.battle_int(n->'stats'->k,10,1,30)) into st from unnest(array['str','dex','con','int','wis','cha']) k;
 con:=floor(((st->>'con')::integer-10)/2.0);dex:=floor(((st->>'dex')::integer-10)/2.0);wis:=floor(((st->>'wis')::integer-10)/2.0);
 mh:=case when simple then avatar_private.battle_int(n->'maxHp',10,1,9999) else greatest(1,least(9999,hit+con+(lvl-1)*greatest(1,hit/2+1+con)+avatar_private.battle_int(n->'hpBonus',0,-99999,99999))) end;
 mr:=case when simple then avatar_private.battle_int(n->'maxResource',0,0,9999) else greatest(0,least(9999,r[lvl]+avatar_private.battle_int(n->'resBonus',0,-99999,99999))) end;
 armor:=case when simple then avatar_private.battle_int(n->'ac',10,0,99) when coalesce(n->>'acOverride','')~'^[0-9]{1,2}$' then least(99,(n->>'acOverride')::integer) else greatest(0,least(99,10+dex+case when n->>'classId'='air' then wis when n->>'classId'='martial' then con else 0 end)) end;
 return jsonb_build_object('name',left(coalesce(n->>'name','NPC'),100),'portrait',coalesce(n->>'portrait',''),'description',coalesce(case when simple then n->>'description' else n->>'appearance' end,''),'classId',case when simple then '' else coalesce(n->>'classId','water') end,'level',case when simple then null else lvl end,'stats',st,'hp',avatar_private.battle_int(n->'hp',mh,0,mh),'maxHp',mh,'temp',avatar_private.battle_int(n->'temp',0,0,9999),'resource',avatar_private.battle_int(n->'resource',mr,0,mr),'maxResource',mr,'ac',armor,'initMod',avatar_private.battle_int(n->'battleInitMod',dex,-30,30),'conditions',coalesce(n->>'conditions',''),'notes',coalesce(n->>'notes',''),'nation',coalesce(n->>'nation',''),'occupation',coalesce(case when simple then n->>'occupation' else n->>'background' end,''),'location',coalesce(n->>'location',''),'attitude',coalesce(n->>'attitude',''));
end $$;
create function avatar_private.battle_npc_fields(fields text[]) returns jsonb language sql immutable security invoker set search_path='' as $$
 select coalesce(jsonb_agg(case f when 'appearance' then 'description' when 'class' then 'classId' else f end),'[]') from unnest(coalesce(fields,'{}'::text[])) f
$$;
create function avatar_private.battle_npc_live(cid uuid,u jsonb) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare n jsonb; cfg avatar_private.campaign_npcs%rowtype; fields jsonb; extras jsonb; a jsonb;
begin
 if coalesce(u->>'npc_id','')='' then return u;end if;
 n:=avatar_private.battle_npc_record(cid,u->>'npc_id');
 if n is null then return (u-'npc_id'-'npc_version'-'npc_linked'-'npc_visible'-'facts')||jsonb_build_object('revealed','[]'::jsonb,'npc_missing',true);end if;
 select * into cfg from avatar_private.campaign_npcs where campaign_id=cid and npc_id=u->>'npc_id';
 fields:=case when cfg.visible then avatar_private.battle_npc_fields(cfg.fields) else '[]'::jsonb end;
 -- Initiative is specific to this fight, not part of the permanent NPC profile.
 if u->'revealed'?'initiative' then fields:=fields||jsonb_build_array('initiative');end if;
 a:=case when jsonb_typeof(n->'npcCombatActions')='array' then n->'npcCombatActions' else coalesce(u->'actions','[]') end;
 return u||avatar_private.battle_npc_stats(n)||jsonb_build_object('npc_id',n->>'id','npc_linked',true,'npc_visible',coalesce(cfg.visible,false),'npc_version',md5(n::text||coalesce(cfg.visible::text,'false')||coalesce(cfg.fields::text,'{}')||coalesce(cfg.facts::text,'[]')),'revealed',fields,'actions',a,'facts',coalesce(cfg.facts,'[]'::jsonb));
end $$;
create function avatar_private.battle_npc_store(cid uuid,npc_id text,n jsonb) returns void language plpgsql volatile security invoker set search_path='' as $$
declare own uuid; sh jsonb;
begin
 select owner into own from avatar_private.campaigns where id=cid;
 select characters into sh from public.avatar_character_sheets where owner=own for update;
 if not exists(select 1 from jsonb_array_elements(coalesce(sh,'[]')) j where j->>'id'=npc_id and j->>'recordKind' in ('simple','detailed')) then raise exception 'INVALID_NPC';end if;
 select jsonb_agg(case when j->>'id'=npc_id then n else j end order by pos) into sh from jsonb_array_elements(sh) with ordinality x(j,pos);
 update public.avatar_character_sheets set characters=sh where owner=own;
end $$;
create function avatar_private.battle_npc_link(cid uuid,u jsonb,npc_id text,other_units jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare n jsonb; own uuid;
begin
 if coalesce(npc_id,'')='' then return u;end if;
 if exists(select 1 from jsonb_array_elements(other_units) j where j->>'npc_id'=npc_id and j->>'id'<>u->>'id') then raise exception 'NPC_ALREADY_IN_BATTLE';end if;
 select owner into own from avatar_private.campaigns where id=cid;
 perform 1 from public.avatar_character_sheets where owner=own for update;
 n:=avatar_private.battle_npc_record(cid,npc_id);
 if n is null then raise exception 'INVALID_NPC';end if;
 -- Preserve stable ability IDs so disclosure is reusable across future fights.
 if jsonb_typeof(n->'npcCombatActions') is distinct from 'array' then
  n:=n||jsonb_build_object('npcCombatActions',coalesce(u->'actions','[]'));
  perform avatar_private.battle_npc_store(cid,npc_id,n);
 end if;
 return avatar_private.battle_npc_live(cid,u||jsonb_build_object('npc_id',npc_id));
end $$;
create function avatar_private.battle_npc_write(cid uuid,before_unit jsonb,u jsonb,action text) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare n jsonb; prior jsonb; base jsonb; cfg avatar_private.campaign_npcs%rowtype; k text; changed_fields text[]; simple boolean; st jsonb; desired integer; saved_facts jsonb;
begin
 if coalesce(u->>'npc_id','')='' then return u;end if;
 n:=avatar_private.battle_npc_record(cid,u->>'npc_id');if n is null then raise exception 'INVALID_NPC';end if;
 prior:=n;simple:=n->>'recordKind'='simple';
 -- Only changed combat values are written; biography, inventory and unrelated NPC data stay intact.
 if action in ('battle_update','battle_damage') then
  for k in select unnest(array['name','hp','temp','resource','conditions','notes','battleInitMod']) loop
   if k='battleInitMod' then if u->'initMod' is distinct from before_unit->'initMod' then n:=n||jsonb_build_object(k,u->'initMod');end if;
   elsif u->k is distinct from before_unit->k then n:=n||jsonb_build_object(k,u->k);end if;
  end loop;
  if u->'description' is distinct from before_unit->'description' then n:=n||jsonb_build_object(case when simple then 'description' else 'appearance' end,u->'description');end if;
  if u->'stats' is distinct from before_unit->'stats' then
   select jsonb_object_agg(key,avatar_private.battle_int(value,10,1,30)) into st from jsonb_each(u->'stats');
   n:=n||jsonb_build_object('stats',coalesce(n->'stats','{}')||coalesce(st,'{}'));
  end if;
  if simple then
   for k in select unnest(array['maxHp','maxResource','ac']) loop if u->k is distinct from before_unit->k then n:=n||jsonb_build_object(k,u->k);end if;end loop;
  else
   if u->'classId' is distinct from before_unit->'classId' then
    if u->>'classId' not in ('water','earth','fire','air','martial','avatar') then raise exception 'INVALID_BATTLE_UNIT';end if;
    n:=n||jsonb_build_object('classId',u->'classId','mainSub','','secondSub','','style','');n:=n-'calcState';
   end if;
   if u->'level' is distinct from before_unit->'level' then n:=n||jsonb_build_object('level',u->'level');end if;
   if u->'ac' is distinct from before_unit->'ac' then n:=n||jsonb_build_object('acOverride',u->'ac');end if;
   base:=avatar_private.battle_npc_stats(n);
   if u->'maxHp' is distinct from before_unit->'maxHp' then
    desired:=(u->>'maxHp')::integer;
    n:=n||jsonb_build_object('hpBonus',avatar_private.battle_int(n->'hpBonus',0,-99999,99999)+desired-(base->>'maxHp')::integer);
   end if;
   if u->'maxResource' is distinct from before_unit->'maxResource' then
    desired:=(u->>'maxResource')::integer;
    n:=n||jsonb_build_object('resBonus',avatar_private.battle_int(n->'resBonus',0,-99999,99999)+desired-(base->>'maxResource')::integer);
   end if;
  end if;
  base:=avatar_private.battle_npc_stats(n);
  n:=n||jsonb_build_object('hp',base->'hp','resource',base->'resource');
 end if;
 if action in ('battle_ability_add','battle_ability_remove') then n:=n||jsonb_build_object('npcCombatActions',u->'actions');end if;
 if n is distinct from prior then perform avatar_private.battle_npc_store(cid,u->>'npc_id',n);end if;
 if (action='battle_update' and (u->'revealed' is distinct from before_unit->'revealed' or u->'facts' is distinct from before_unit->'facts' or u?'npcFactSubmitted')) or action='battle_ability_remove' then
  select * into cfg from avatar_private.campaign_npcs where campaign_id=cid and npc_id=u->>'npc_id';
  select coalesce(array_agg(distinct case j when 'description' then 'appearance' when 'classId' then 'class' else j end),'{}') into changed_fields from jsonb_array_elements_text(u->'revealed') j where j<>'initiative';
  -- Removal of a hidden ability must not reveal or reset a hidden NPC.
  if action='battle_ability_remove' then
   select coalesce(array_agg(f),'{}') into changed_fields from unnest(coalesce(cfg.fields,'{}')) f where f not like 'action:%' or exists(select 1 from jsonb_array_elements(u->'actions') j where f='action:'||(j->>'id'));
  end if;
  saved_facts:=case when action='battle_update' and (coalesce(cfg.visible,false) or u?'npcFactSubmitted' or u->'facts' is distinct from before_unit->'facts') then coalesce(u->'facts','[]') when action='battle_update' then coalesce((select jsonb_agg(j||jsonb_build_object('visible',false) order by pos) from jsonb_array_elements(coalesce(u->'facts','[]')) with ordinality x(j,pos)),'[]') else coalesce(cfg.facts,'[]') end;
  insert into avatar_private.campaign_npcs(campaign_id,npc_id,visible,fields,facts)
  values(cid,u->>'npc_id',case when action='battle_ability_remove' then coalesce(cfg.visible,false) else coalesce(cfg.visible,false) or cardinality(changed_fields)>0 or exists(select 1 from jsonb_array_elements(saved_facts) j where j->'visible'='true'::jsonb) end,changed_fields,saved_facts)
  on conflict(campaign_id,npc_id) do update set fields=excluded.fields,visible=excluded.visible,facts=excluded.facts;
 end if;
 return avatar_private.battle_npc_live(cid,u-'npcFactSubmitted');
end $$;
revoke all on function avatar_private.battle_npc_record(uuid,text),avatar_private.battle_npc_stats(jsonb),avatar_private.battle_npc_fields(text[]),avatar_private.battle_npc_live(uuid,jsonb),avatar_private.battle_npc_store(uuid,text,jsonb),avatar_private.battle_npc_link(uuid,jsonb,text,jsonb),avatar_private.battle_npc_write(uuid,jsonb,jsonb,text) from public,anon,authenticated;
create or replace function avatar_private.npc_public(public_id uuid,npc jsonb,fields text[],facts jsonb) returns jsonb
language plpgsql stable security invoker set search_path='' as $$
declare result jsonb:=jsonb_build_object('id',public_id); k text; v jsonb; con numeric; hit numeric; lvl numeric; bonus numeric; mh numeric; combat jsonb:=avatar_private.battle_npc_stats(npc); abilities jsonb;
begin
 foreach k in array fields loop
  v:=null;
  case k
   when 'name' then v:=npc->'name';
   when 'portrait' then v:=npc->'portrait';
   when 'appearance' then v:=case when npc->>'recordKind'='simple' then npc->'description' else npc->'appearance' end;
   when 'nation' then v:=npc->'nation';
   when 'occupation' then v:=case when npc->>'recordKind'='simple' then npc->'occupation' else npc->'background' end;
   when 'location' then v:=npc->'location';
   when 'attitude' then v:=npc->'attitude';
   when 'class' then if npc->>'recordKind'='detailed' then v:=npc->'classId';end if;
   when 'level' then if npc->>'recordKind'='detailed' then v:=npc->'level';end if;
   when 'health' then
    if npc->>'recordKind'='simple' then
     mh:=case when jsonb_typeof(npc->'maxHp')='number' then greatest(1,(npc->>'maxHp')::numeric) else null end;
    else
     hit:=case when npc->>'classId' in ('earth','martial') then 10 else 8 end;
     con:=case when jsonb_typeof(npc#>'{stats,con}')='number' then floor((greatest(1,least(30,(npc#>>'{stats,con}')::numeric))-10)/2) else 0 end;
     lvl:=case when jsonb_typeof(npc->'level')='number' then greatest(1,least(20,(npc->>'level')::numeric)) else 1 end;
     bonus:=case when jsonb_typeof(npc->'hpBonus')='number' then (npc->>'hpBonus')::numeric else 0 end;
     mh:=greatest(1,hit+con+(lvl-1)*greatest(1,hit/2+1+con)+bonus);
    end if;
    v:=jsonb_build_object('hp',combat->'hp','max',combat->'maxHp','temp',combat->'temp');
   when 'ac' then v:=combat->'ac';
   when 'resource' then v:=jsonb_build_object('current',combat->'resource','max',combat->'maxResource');
   when 'conditions' then v:=combat->'conditions';
   else null;
  end case;
  if v is not null then result:=result||jsonb_build_object(k,v);end if;
  if k like 'stat:%' and combat->'stats'?(substr(k,6)) then result:=jsonb_set(result,'{stats}',coalesce(result->'stats','{}')||jsonb_build_object(substr(k,6),combat->'stats'->substr(k,6)),true);end if;
 end loop;
 select coalesce(jsonb_agg(j),'[]') into abilities from jsonb_array_elements(case when jsonb_typeof(npc->'npcCombatActions')='array' then npc->'npcCombatActions' else '[]' end) j where ('action:'||(j->>'id'))=any(fields);
 if abilities<>'[]' then result:=result||jsonb_build_object('actions',abilities);end if;
 return result||jsonb_build_object('facts',coalesce((select jsonb_agg(jsonb_build_object('title',j->>'title','text',j->>'text') order by ord) from jsonb_array_elements(facts) with ordinality a(j,ord) where j->'visible'='true'::jsonb),'[]'::jsonb));
end $$;
create or replace function avatar_private.battle_view(cid uuid,me uuid,gm boolean) returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare b avatar_private.battles%rowtype; u jsonb; v jsonb; result jsonb:='[]'; fields jsonb; acts jsonb; st jsonb; idx integer:=0;
begin
 select * into b from avatar_private.battles where campaign_id=cid order by (status='active') desc,created_at desc,id desc limit 1;
 if not found then return null;end if;
 if not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'kind'='player' and j->>'user_id'=me::text) then return null;end if;
 for u in select value from jsonb_array_elements(avatar_private.battle_order(cid,b.units)) loop
  if b.status='active' then u:=avatar_private.battle_npc_live(cid,u);end if;
  if u->>'kind'='player' then
   v:=jsonb_build_object('id',u->>'id','kind','player','user_id',u->>'user_id','initiative',u->'initiative');
  elsif gm then v:=u;
  else
   idx:=avatar_private.battle_int(u->'publicNumber',1,1,99999);
   fields:=coalesce(u->'revealed','[]');
   v:=jsonb_build_object('id',u->>'id','kind','enemy','side',u->>'side','label',case when u->>'side'='ally' then 'Союзник ' when u->>'side'='neutral' then 'Нейтральный участник ' else 'Противник ' end||idx);
   select coalesce(jsonb_object_agg(key,value),'{}') into st from jsonb_each(u) where key in ('name','portrait','description','classId','level','ac','initiative','conditions','nation','occupation','location','attitude') and fields?key;
   v:=v||st;
   if fields?'health' then v:=v||jsonb_build_object('hp',u->'hp','maxHp',u->'maxHp','temp',u->'temp');end if;
   if fields?'resource' then v:=v||jsonb_build_object('resource',u->'resource','maxResource',u->'maxResource');end if;
   select coalesce(jsonb_object_agg(key,value),'{}') into st from jsonb_each(coalesce(u->'stats','{}')) where fields?('stat:'||key);
   if st<>'{}' then v:=v||jsonb_build_object('stats',st);end if;
   select coalesce(jsonb_agg(j),'[]') into acts from jsonb_array_elements(coalesce(u->'actions','[]')) j where fields?('action:'||(j->>'id'));
   if acts<>'[]' then v:=v||jsonb_build_object('actions',acts);end if;
   if u->'npc_visible'='true'::jsonb then v:=v||jsonb_build_object('facts',coalesce((select jsonb_agg(jsonb_build_object('title',j->>'title','text',j->>'text')) from jsonb_array_elements(coalesce(u->'facts','[]')) j where j->'visible'='true'::jsonb),'[]'));end if;
  end if;
  result:=result||jsonb_build_array(v);
 end loop;
 return jsonb_build_object('id',b.id,'name',b.name,'location',b.location,'status',b.status,'round',b.round,'turn_id',b.turn_id,'paused',b.paused,'revision',b.revision,'units',result,'log',case when gm then b.log else '[]'::jsonb end);
end $$;
create or replace function avatar_private.battle_action(cid uuid,me uuid,gm boolean,archived boolean,action text,args jsonb) returns jsonb language plpgsql volatile security invoker set search_path='' as $$
declare b avatar_private.battles%rowtype; u jsonb; e jsonb; h jsonb; arr jsonb:='[]'; p jsonb; chosen uuid[]; m avatar_private.members%rowtype; k text; n integer; ord jsonb; next_id text; seen boolean; wrapped boolean; wanted text; patch jsonb; rev bigint; num_players integer:=0; a jsonb; fields jsonb; event text; actor_label text; before_unit jsonb; npc_id text;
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
   p:=avatar_private.battle_enemy(u)||jsonb_build_object('publicNumber',jsonb_array_length(arr)-num_players+1);
   p:=avatar_private.battle_npc_link(cid,p,u->>'npcId',arr);
   arr:=arr||jsonb_build_array(p);
  end loop;
  if jsonb_array_length(arr)>100 or octet_length(arr::text)>12000000 then raise exception 'BATTLE_LIMIT';end if;
  insert into avatar_private.battles(campaign_id,name,location,units,log) values(cid,left(coalesce(e->>'name','Сражение'),100),left(coalesce(e->>'location',''),200),arr,jsonb_build_array('Сражение подготовлено')) returning * into b;
  return jsonb_build_object('id',b.id);
 end if;
 select * into b from avatar_private.battles where campaign_id=cid and id=(args->>'battle_id')::uuid and status='active' for update;
 if not found then raise exception 'BATTLE_NOT_ACTIVE';end if;
 if not gm and not exists(select 1 from jsonb_array_elements(b.units) j where j->>'kind'='player' and j->>'user_id'=me::text) then raise exception 'ACCESS_DENIED';end if;
 if (args->>'revision')::bigint is distinct from b.revision then raise exception 'BATTLE_CONFLICT';end if;
 if gm then perform 1 from public.avatar_character_sheets where owner=me for update;end if;
 select coalesce(jsonb_agg(avatar_private.battle_npc_live(cid,j) order by pos),'[]') into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
 wanted:=args->>'unit_id';
 select value into u from jsonb_array_elements(b.units) where value->>'id'=wanted;
 before_unit:=u;
 if gm and u?'npc_id' and args?'npc_version' and args->>'npc_version' is distinct from u->>'npc_version' then raise exception 'NPC_BATTLE_CONFLICT';end if;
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
  p:=avatar_private.battle_npc_link(cid,p,args->'unit'->>'npcId',b.units);
  if b.turn_id<>'' then p:=p||jsonb_build_object('orderMod',avatar_private.battle_int(p->'initMod',0,-30,30),'initiative',1+floor(random()*20)::integer+avatar_private.battle_int(p->'initMod',0,-30,30));end if;
  b.units:=b.units||jsonb_build_array(p);
 elsif action='battle_link_npc' and gm then
  if u is null or u->>'kind'<>'enemy' or u?'npc_id' then raise exception 'INVALID_NPC';end if;
  npc_id:=args->>'npc_id';if coalesce(npc_id,'')='' then raise exception 'INVALID_NPC';end if;
  u:=avatar_private.battle_npc_link(cid,u,npc_id,b.units);
  select jsonb_agg(case when j->>'id'=wanted then u else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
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
   elsif k='factVisibility' and u?'npc_id' and jsonb_typeof(patch->k)='array' then
    if jsonb_array_length(patch->k)<>jsonb_array_length(coalesce(u->'facts','[]')) or exists(select 1 from jsonb_array_elements(patch->k) j where jsonb_typeof(j)<>'boolean') then raise exception 'INVALID_NPC_CONFIG';end if;
    select coalesce(jsonb_agg(j||jsonb_build_object('visible',patch->k->((pos-1)::integer)) order by pos),'[]') into fields from jsonb_array_elements(coalesce(u->'facts','[]')) with ordinality x(j,pos);
    u:=jsonb_set(u,'{facts}',fields,true)||jsonb_build_object('npcFactSubmitted',true);
   elsif k='revealed' and jsonb_typeof(patch->k)='array' then
    if jsonb_array_length(patch->k)>130 then raise exception 'INVALID_BATTLE_UNIT';end if;
    select coalesce(jsonb_agg(distinct j),'[]') into fields from jsonb_array_elements_text(patch->k) j where j in ('name','portrait','description','classId','level','health','resource','ac','initiative','conditions','stat:str','stat:dex','stat:con','stat:int','stat:wis','stat:cha','nation','occupation','location','attitude') or exists(select 1 from jsonb_array_elements(u->'actions') acts(value) where j='action:'||(acts.value->>'id'));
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
 if gm and before_unit?'npc_id' and action in ('battle_update','battle_damage','battle_ability_add','battle_ability_remove') then
  u:=avatar_private.battle_npc_write(cid,before_unit,u,action);
  select jsonb_agg(case when j->>'id'=wanted then u else j end order by pos) into b.units from jsonb_array_elements(b.units) with ordinality x(j,pos);
 end if;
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
