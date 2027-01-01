alter table avatar_private.map_scenes add column strikes jsonb not null default '[]', add column qlog jsonb not null default '[]';
alter table avatar_private.map_tokens add column quick_undo jsonb, add column quick_slots jsonb not null default '{}';

create function avatar_private.quick177(cid uuid,sid uuid,me uuid,gm boolean,args jsonb) returns void language plpgsql set search_path='' as $$
declare
 sc avatar_private.map_scenes%rowtype; b avatar_private.battles%rowtype;
 a avatar_private.map_tokens%rowtype;t avatar_private.map_tokens%rowtype;
 op text:=args->>'op';slot text:=args->>'slot';mode text:=args->>'mode';uid text;ec jsonb;shown jsonb;
 calc boolean:=args?'expected';pool jsonb:='{}';g jsonb;r jsonb;req jsonb;decision jsonb;ev jsonb;fx jsonb;fl jsonb;
 rows177 jsonb:='[]';d text;n int;bonus int;total int;x int;y int;rolls jsonb;msg text;target text;recipient text;seen text[]:='{}';
begin
 select * into b from avatar_private.battles where campaign_id=cid and status='active' for update;
 select * into strict sc from avatar_private.map_scenes where campaign_id=cid and id=sid for update;
 if not sc.active then b:=null;end if;
 if op='resolve' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  select j into req from jsonb_array_elements(sc.strikes) j where j->>'id'=args->>'request';
  if req is null then raise exception 'MAP_CONFLICT';end if;
  recipient:=req->>'owner';
  msg:='Итог · '||(req->>'name');
  for r in select value from jsonb_array_elements(req->'rows') loop
   select j into decision from jsonb_array_elements(args->'decisions') j where j->>'id'=r->>'id';
   if decision is null then raise exception 'MAP_CONFLICT';end if;
   if decision->>'amount' is null then msg:=msg||' · '||(r->>'name')||' — промах';continue;end if;
   n:=(decision->>'amount')::int;
   if n not between 0 and 9999 then raise exception 'INVALID_BATTLE_UNIT';end if;
   select * into t from avatar_private.map_tokens where scene_id=sid and id=(r->>'id')::uuid for update;
   if not found or avatar_private.map_subject(cid,t.kind,t.subject) is null then raise exception 'MAP_CONFLICT';end if;
   if n>0 then perform avatar_private.zone_hp(cid,t,-n);end if;
   fx:=req->'effect';
   if jsonb_typeof(fx)='object' then
    select coalesce(jsonb_agg(j),'[]') into fl from jsonb_array_elements(avatar_private.fx_list(t)) j where j->>'k'<>fx->>'k';
    fl:=fl||fx;
    update avatar_private.map_tokens set effects=avatar_private.fx_keys(fl),fx175=fl where id=t.id;
   end if;
   update avatar_private.map_tokens set revision=revision+1 where id=t.id;
   msg:=msg||' · '||(r->>'name')||' −'||n;
  end loop;
  select coalesce(jsonb_agg(j),'[]') into sc.strikes from jsonb_array_elements(sc.strikes) j where j->>'id'<>req->>'id';
 else
  select * into a from avatar_private.map_tokens where scene_id=sid and id=(args->>'token_id')::uuid for update;
  if not found or not gm and (a.layer='gm' or a.kind not in ('player','companion') or split_part(a.subject,':',1)<>me::text) then raise exception 'ACCESS_DENIED';end if;
  if a.revision is distinct from (args->>'revision')::bigint then raise exception 'MAP_CONFLICT';end if;
  recipient:=me::text;
  shown:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version')->'tokens';
  select j->>'name' into msg from jsonb_array_elements(shown) j where j->>'id'=a.id::text;
  if msg is null then raise exception 'ACCESS_DENIED';end if;
  uid:=avatar_private.fx_unit(a.kind,a.subject,b.units);
  ec:=case when uid is null then a.quick_slots else coalesce(b.economy->uid,'{}') end;
  if op='undo' then
   if not gm or a.quick_undo is null or (a.quick_undo->>'rev')::bigint is distinct from a.revision or a.quick_undo->>'turn' is distinct from b.turn_id or (a.quick_undo->>'round')::int is distinct from b.round or a.quick_undo->>'battle' is distinct from b.id::text then raise exception 'MAP_CONFLICT';end if;
   perform avatar_private.zone_hp(cid,a,0,a.quick_undo);
   msg:=msg||' · отменено изменение хитов';
  elsif op in ('hurt','heal','temp') then
   n:=(args->>'amount')::int;
   if n is null or n not between 1 and 999 then raise exception 'INVALID_BATTLE_UNIT';end if;
   ev:=avatar_private.zone_hp(cid,a,case op when 'hurt' then -n when 'heal' then n else 0 end,case when op='temp' then jsonb_build_object('grantTemp',n) end);
   msg:=msg||case op when 'hurt' then ' · урон ' when 'heal' then ' · лечение ' else ' · временные ХП ' end||n;
  elsif op='slot' then
   if slot is null or slot not in ('action','bonus','reaction') then raise exception 'ACCESS_DENIED';end if;
   ec:=jsonb_set(ec,array[slot],to_jsonb(case when coalesce((ec->>slot)::int,0)=0 then 1 else 0 end));msg:=null;
  elsif op in ('attack','roll') then
   bonus:=coalesce((args->>'mod')::int,0);
   if bonus not between -99 and 99 then raise exception 'INVALID_BATTLE_UNIT';end if;
   if op='roll' then
    x:=1+floor(random()*20)::int;y:=1+floor(random()*20)::int;
    msg:=msg||' · к20 '||x||case when mode in ('best','worst') then ' / '||y else '' end||' → '||(bonus+case mode when 'best' then greatest(x,y) when 'worst' then least(x,y) else x end);
   else
    if b.paused or coalesce((ec->>'action')::int,0)>0 then raise exception 'ACTION_ALREADY_USED';end if;
    if jsonb_array_length(sc.strikes)>=40 or exists(select from jsonb_array_elements(sc.strikes) j where j->>'src'=a.id::text) then raise exception 'MAP_CONFLICT';end if;
    if jsonb_typeof(args->'strikes') is distinct from 'array' or jsonb_array_length(args->'strikes') not between 1 and 40 then raise exception 'INVALID_BATTLE_UNIT';end if;
    if calc then
     if args->>'operation' is distinct from 'apply' or coalesce(args->>'tech','') not in ('attack','area') then raise exception 'RESERVE_CONFLICT';end if;
     for g in select value from jsonb_array_elements(args#>'{report,ds}') loop
      d:=g->>'die';pool:=jsonb_set(pool,array[d],to_jsonb(coalesce((pool->>d)::int,0)+(g->>'count')::int));
     end loop;
     if args?'effect' then fx:=avatar_private.fx_clean(args->'effect',a.id);if not fx?'left' or (fx->>'left')::int>99 then raise exception 'INVALID_MAP_EFFECT';end if;end if;
    end if;
    for r in select value from jsonb_array_elements(args->'strikes') loop
     target:=r->>'id';
     select j->>'name' into d from jsonb_array_elements(shown) j where j->>'id'=target and j->'revision'=r->'revision';
     if d is null or target=a.id::text or target=any(seen) or calc and not exists(select from jsonb_array_elements(args->'targets') j where j->>'id'=target) then raise exception 'MAP_CONFLICT';end if;
     seen:=array_append(seen,target);
     x:=1+floor(random()*20)::int;y:=1+floor(random()*20)::int;
     total:=coalesce((r->>'plus')::int,0);
     if total not between -99 and 99 or calc and total<>(case when jsonb_array_length(rows177)=0 then coalesce((args#>>'{report,bonus}')::int,0) else 0 end) then raise exception 'INVALID_BATTLE_UNIT';end if;
     ev:=jsonb_build_object('id',target,'name',d,'plus',total,'check',case when calc and args->>'tech'='area' then 'Ловкость · Сл '||left(args#>>'{report,dc}',4) else 'к20 '||x||case when mode in ('best','worst') then ' / '||y else '' end||' → '||(bonus+case mode when 'best' then greatest(x,y) when 'worst' then least(x,y) else x end) end);
     rolls:='[]';
     for d,n in select key,value::int from jsonb_each_text(r->'counts') loop
      if n=0 then continue;end if;
      if d not in ('4','6','8','10','12','20') or n is null or n not between 1 and 50 then raise exception 'INVALID_BATTLE_UNIT';end if;
      if calc then
       if coalesce((pool->>d)::int,0)<n then raise exception 'RESERVE_CONFLICT';end if;
       pool:=jsonb_set(pool,array[d],to_jsonb((pool->>d)::int-n));
      end if;
      for i in 1..n loop
       x:=1+floor(random()*d::int)::int;total:=total+x;rolls:=rolls||jsonb_build_object('die',d,'roll',x);
      end loop;
     end loop;
     if jsonb_array_length(rolls) not between 1 and 100 then raise exception 'INVALID_BATTLE_UNIT';end if;
     rows177:=rows177||(ev||jsonb_build_object('rolls',rolls,'damage',greatest(0,total)));
    end loop;
    if calc then
     if exists(select from jsonb_each_text(pool) where value::int<>0) then raise exception 'RESERVE_CONFLICT';end if;
     perform avatar_private.use_reserve(cid,sid,me,gm,args-'effect');
    end if;
    sc.strikes:=sc.strikes||jsonb_build_object('id',gen_random_uuid(),'src',a.id,'owner',me,'name',msg,'rows',rows177,'effect',fx,'calc',calc);
    ec:=ec||'{"action":1}';
    msg:=msg||' · '||(select string_agg((j->>'name')||' · '||(j->>'check')||' · урон '||(j->>'damage'),' / ') from jsonb_array_elements(rows177) j);
   end if;
  else raise exception 'ACCESS_DENIED';end if;
  if uid is not null and op in ('slot','attack') then
   update avatar_private.battles set economy=jsonb_set(economy,array[uid],ec),revision=revision+1,previous_turn=null where id=b.id;
  end if;
  update avatar_private.map_tokens set revision=revision+1,quick_undo=case when op in ('hurt','heal','temp') and ev is not null then ev||jsonb_build_object('rev',a.revision+1,'turn',b.turn_id,'round',b.round,'battle',b.id) end,quick_slots=case when uid is null then ec else quick_slots end where id=a.id;
 end if;
 if msg is not null then sc.qlog:=jsonb_build_array(jsonb_build_object('owner',recipient,'text',left(msg,2500)))||(sc.qlog-49);end if;
 update avatar_private.map_scenes set strikes=sc.strikes,qlog=sc.qlog where id=sid;
 perform avatar_private.combat_signal(cid);
end $$;
revoke all on function avatar_private.quick177(uuid,uuid,uuid,boolean,jsonb) from public,anon,authenticated;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_action';
if strpos(src,$old$ if action in ('map_zone','map_size'$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$ if action in ('map_zone','map_size'$old$,$new$ if action='map_quick' then
  perform avatar_private.quick177(cid,sid,me,gm,args);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action in ('map_zone','map_size'$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_scene_view';
if strpos(src,$old$  if gm then v:=v||jsonb_build_object('fxRequests'$old$)=0 then raise exception 'Conflict map_scene_view';end if;src:=replace(src,$old$  if gm then v:=v||jsonb_build_object('fxRequests'$old$,$new$  if gm or own then v:=v||jsonb_build_object('canUndoHp',gm and t.quick_undo is not null and (t.quick_undo->>'rev')::bigint=t.revision and (t.quick_undo->>'round')::int is not distinct from fb.round and t.quick_undo->>'turn' is not distinct from fb.turn_id and t.quick_undo->>'battle' is not distinct from fb.id::text,'tmp',coalesce(stats->'temp','0'),'slots',case when avatar_private.fx_unit(t.kind,t.subject,fb.units) is null then t.quick_slots else coalesce(fb.economy->avatar_private.fx_unit(t.kind,t.subject,fb.units),'{}') end);end if;
  if gm then v:=v||jsonb_build_object('fxRequests'$new$);
if strpos(src,$old$ return v;$old$)=0 then raise exception 'Conflict map_scene_view';end if;src:=replace(src,$old$ return v;$old$,$new$ v:=v||jsonb_build_object('strikes',coalesce((select jsonb_agg(j-'owner') from jsonb_array_elements(sc.strikes) j where gm or j->>'owner'=me::text),'[]'),'qlog',coalesce((select jsonb_agg(j->>'text') from jsonb_array_elements(sc.qlog) j where gm or j->>'owner'=me::text),'[]'));
 return v;$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='zone_hp';
if strpos(src,$old$ if restore is not null then$old$)=0 then raise exception 'Conflict zone_hp';end if;src:=replace(src,$old$ if restore is not null then$old$,$new$ if restore?'grantTemp' then
  afterhp:=beforehp||jsonb_build_object('temp',greatest(tmp,(restore->>'grantTemp')::int));
 elsif restore is not null then$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='battle_action';
if strpos(src,$old$ old175:=b;$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$ old175:=b;$old$,$new$ if action in ('battle_end_turn','battle_next') and exists(select from avatar_private.map_scenes where campaign_id=cid and active and strikes<>'[]') then raise exception 'PENDING_STRIKE';end if;
 old175:=b;$new$);
execute src;end $patch$;
