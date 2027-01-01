alter table avatar_private.map_scenes add column zones176 jsonb not null default '[]', add column zrev bigint not null default 0;

create function avatar_private.zone_hp(cid uuid,t avatar_private.map_tokens,delta int,restore jsonb default null) returns jsonb language plpgsql set search_path='' as $$
declare uid uuid;hero jsonb;u jsonb;h jsonb;st jsonb;beforehp jsonb;afterhp jsonb;hp int;tmp int;
begin
 uid:=case when t.kind='npc' then (select owner from avatar_private.campaigns where id=cid) else split_part(t.subject,':',1)::uuid end;
 perform 1 from public.avatar_character_sheets where owner=uid for update;
 h:=avatar_private.map_subject(cid,t.kind,t.subject);
 if h is null then return null;end if;
 if t.kind='npc' then u:=jsonb_build_object('npc_id',t.subject);
 else
 hero:=avatar_private.map_subject(cid,'player',uid::text);
 u:=jsonb_build_object('kind','player','user_id',uid,'character_id',hero->>'id');
 end if;
 st:=case when t.kind='companion' then h else avatar_private.battle_npc_stats(h) end;
 if st->>'maxHp' is null then return null;end if;
 hp:=coalesce((st->>'hp')::int,(st->>'maxHp')::int);tmp:=coalesce((st->>'temp')::int,0);
 beforehp:=jsonb_build_object('hp',hp,'temp',tmp);
 if restore is not null then
  if beforehp is distinct from restore->'after' then raise exception 'BATTLE_CONFLICT';end if;
  afterhp:=restore->'before';
 else
  afterhp:=jsonb_build_object('hp',greatest(0,least((st->>'maxHp')::int,hp+case when delta<0 then least(0,delta+tmp) else delta end)),'temp',greatest(0,tmp+least(delta,0)));
 end if;
 if beforehp=afterhp then return null;end if;
 if t.kind='companion' then
 hero:=jsonb_set(hero,'{companions}',(select jsonb_agg(case when j->>'id'=h->>'id' then j||afterhp else j end order by ord) from jsonb_array_elements(hero->'companions') with ordinality a(j,ord)));
 else hero:=h||afterhp;end if;
 perform avatar_private.combat_store(cid,u,hero);
 return jsonb_build_object('id',t.id,'before',beforehp,'after',afterhp);
end $$;

create function avatar_private.zone_run(cid uuid,sid uuid,phase text,turn176 text default null,wrap176 boolean default false) returns jsonb language plpgsql set search_path='' as $$
declare sc avatar_private.map_scenes%rowtype;fb avatar_private.battles%rowtype;t avatar_private.map_tokens%rowtype;src avatar_private.map_tokens%rowtype;
 z jsonb;outz jsonb:='[]';members176 jsonb;hits jsonb:='[]';hit jsonb;stamp text;cx numeric;cy numeric;dx numeric;dy numeric;w numeric;same boolean;roster jsonb;row176 jsonb;
begin
 select * into sc from avatar_private.map_scenes where id=sid and campaign_id=cid for update;
 if not found or sc.zones176='[]' then return hits;end if;
 if sc.active then select * into fb from avatar_private.battles where campaign_id=cid and status='active';end if;
 stamp:=coalesce(fb.id::text||':'||(fb.round+wrap176::int)::text,'free');
 select jsonb_agg(jsonb_build_object('id',mt.id,'w',avatar_private.size_width(avatar_private.size_rank(mt,avatar_private.map_subject(cid,mt.kind,mt.subject)))/2.0)) into roster from avatar_private.map_tokens mt where mt.scene_id=sid;
 for z in select value from jsonb_array_elements(sc.zones176) loop
  select * into src from avatar_private.map_tokens where scene_id=sid and id=(z->>'src')::uuid;
  if not found and (z->>'aura')::boolean then continue;end if;
  if (z->>'off')::boolean then outz:=outz||z;continue;end if;
  if wrap176 and z->>'left' is not null then
   if (z->>'left')::int<=1 then continue;end if;
   z:=jsonb_set(z,'{left}',to_jsonb((z->>'left')::int-1));
  end if;
  cx:=case when (z->>'aura')::boolean then src.x else (z->>'x')::numeric end;
  cy:=case when (z->>'aura')::boolean then src.y else (z->>'y')::numeric end;
  members176:='[]';
  for row176 in select value from jsonb_array_elements(roster) loop
   select * into t from avatar_private.map_tokens where id=(row176->>'id')::uuid and scene_id=sid;
   same:=(t.kind='npc')=(z->>'npc')::boolean;
   if (case z->>'group' when 'ally' then not same when 'enemy' then same when 'others' then t.id::text=z->>'src' else false end) then continue;end if;
   w:=(row176->>'w')::numeric;
   dx:=greatest(0,abs(t.x-cx)-w);dy:=greatest(0,abs(t.y-cy)-w);
   if (case when (z->>'square')::boolean then greatest(dx,dy) else sqrt(dx*dx+dy*dy) end)>=(z->>'r')::numeric then continue;end if;
   members176:=members176||to_jsonb(t.id);
   if phase=z->>'at' and (z->>'hp')::int<>0 and not coalesce(fb.paused,false) and
    (case when phase='entry' then not ((z->'members')?t.id::text) else avatar_private.fx_unit(t.kind,t.subject,fb.units)=turn176 end)
    and (fb.id is null or z->'last'->>t.id::text is distinct from stamp) then
    hit:=avatar_private.zone_hp(cid,t,(z->>'hp')::int);
    if hit is not null then hits:=hits||hit;end if;
    if fb.id is not null then z:=jsonb_set(z,array['last',t.id::text],to_jsonb(stamp));end if;
   end if;
  end loop;
  outz:=outz||jsonb_set(z,'{members}',members176);
 end loop;
 if outz<>sc.zones176 then update avatar_private.map_scenes set zones176=outz,zrev=zrev+1 where id=sid;end if;
 return hits;
end $$;
revoke all on function avatar_private.zone_run(uuid,uuid,text,text,boolean),avatar_private.zone_hp(uuid,avatar_private.map_tokens,int,jsonb) from public,anon,authenticated;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_scene_view';
if strpos(src,$old$ return v;$old$)=0 then raise exception 'Conflict map_scene_view';end if;src:=replace(src,$old$ return v;$old$,$new$ v:=v||jsonb_build_object('zrev',sc.zrev,'zones',coalesce((select jsonb_agg(z-'last'-'members') from jsonb_array_elements(sc.zones176) z where gm or
 (exists(select from jsonb_array_elements(result) j where j->>'id'=z->>'src') and ((z->>'aura')::boolean or
 (avatar_private.map_fog_visible(sc.fog_enabled,sc.fog,(z->>'x')::numeric,(z->>'y')::numeric) and avatar_private.lighting_point(world,segments,(z->>'x')::numeric,(z->>'y')::numeric))))),'[]'));
 return v;$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='map_action';
if strpos(src,$old$ if action in ('map_fx_set'$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$ if action in ('map_fx_set'$old$,$new$ if action in ('map_zone','map_size','map_move','map_place','map_remove') then
  select * into fb from avatar_private.battles where campaign_id=cid and status='active' for update;
  select * into strict sc from avatar_private.map_scenes where campaign_id=cid and id=sid for update;
 end if;
 if action='map_zone' then
  if not gm then raise exception 'ACCESS_DENIED';end if;
  if sc.zrev is distinct from (args->>'zrev')::bigint then raise exception 'MAP_CONFLICT';end if;
  fo:=args->'zone';fk:=coalesce(fo->>'id',gen_random_uuid()::text);
  select j into fr from jsonb_array_elements(sc.zones176) j where j->>'id'=fk;
  if fr is null and fo?'id' then raise exception 'MAP_CONFLICT';end if;
  select coalesce(jsonb_agg(j),'[]') into fl from jsonb_array_elements(sc.zones176) j where j->>'id'<>fk;
  if args->>'op'='delete' then null;
  elsif args->>'op'='toggle' and fr is not null then
   fl:=fl||(fr||jsonb_build_object('off',not (fr->>'off')::boolean));
  else
   select * into t from avatar_private.map_tokens where scene_id=sid and id=(fo->>'src')::uuid;
   if not found or jsonb_array_length(fl)>=32 or not coalesce(
     fo->>'group' in ('ally','enemy','others','all') and fo->>'at' in ('start','end','entry')
     and fo->>'color' ~ '^#[a-fA-F0-9]{6}$' and (fo->>'k'='' or avatar_private.fx_name(fo->>'k') is not null)
     and (fo->>'hp')::integer between -999 and 999 and (fo->>'r')::integer between 1 and 12
     and coalesce((fo->>'left')::int,1) between 1 and 99 and length(trim(fo->>'name')) between 1 and 30,false)
   then raise exception 'INVALID_MAP_EFFECT';end if;
   fl:=fl||jsonb_build_object('id',fk,'name',fo->>'name','src',t.id,'npc',t.kind='npc','aura',coalesce(fo->'aura'='true',false),'square',coalesce(fo->'square'='true',false),
   'x',avatar_private.map_coord(coalesce(fo->'x','0'),-5000,5000),'y',avatar_private.map_coord(coalesce(fo->'y','0'),-5000,5000),
   'color',fo->>'color','k',fo->>'k','group',fo->>'group','at',fo->>'at','hp',(fo->>'hp')::int,'r',(fo->>'r')::int,'left',(fo->>'left')::int,
   'off',coalesce(fr->'off','false'),'members',coalesce(fr->'members','[]'),'last',coalesce(fr->'last','{}'));
  end if;
  update avatar_private.map_scenes set zones176=fl,zrev=zrev+1 where id=sid;
  perform avatar_private.zone_run(cid,sid,'entry');
  perform avatar_private.combat_signal(cid);
  return avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');
 end if;
 if action in ('map_fx_set'$new$);
if strpos(src,$old$  update avatar_private.map_tokens set size_override=case when size_i<>size_b then size_i end,size_source=case when size_i<>size_b then avatar_private.size_source(t.kind,size_h) end,revision=revision+1 where id=t.id;$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$  update avatar_private.map_tokens set size_override=case when size_i<>size_b then size_i end,size_source=case when size_i<>size_b then avatar_private.size_source(t.kind,size_h) end,revision=revision+1 where id=t.id;$old$,$new$  update avatar_private.map_tokens set size_override=case when size_i<>size_b then size_i end,size_source=case when size_i<>size_b then avatar_private.size_source(t.kind,size_h) end,revision=revision+1 where id=t.id;
  perform avatar_private.zone_run(cid,sid,'entry');$new$);
if strpos(src,$old$ snapshot:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');if not gm then$old$)=0 then raise exception 'Conflict map_action';end if;src:=replace(src,$old$ snapshot:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');if not gm then$old$,$new$ if action in ('map_move','map_place','map_remove') then perform avatar_private.zone_run(cid,sid,'entry');end if;
 snapshot:=avatar_private.map_scene_view(cid,sid,me,gm,args->>'image_version');if not gm then$new$);
execute src;end $patch$;
do $patch$ declare src text;begin select pg_get_functiondef(oid) into strict src from pg_proc where pronamespace='avatar_private'::regnamespace and proname='battle_action';
if strpos(src,$old$declare prev jsonb;$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$declare prev jsonb;$old$,$new$declare scene176 avatar_private.map_scenes%rowtype;hp176 jsonb;prev jsonb;$new$);
if strpos(src,$old$  for fx in select value from jsonb_array_elements(prev->'tokens')$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$  for fx in select value from jsonb_array_elements(prev->'tokens')$old$,$new$  if prev?'zones' then
   update avatar_private.map_scenes set zones176=prev->'zones',zrev=zrev+1 where id=(prev->>'scene')::uuid and campaign_id=cid and zrev=(prev->>'zrev')::bigint;
   if not found then raise exception 'BATTLE_CONFLICT';end if;
   for fx in select j from jsonb_array_elements(prev->'hits') with ordinality h(j,i) order by i desc loop
    select * into strict ft from avatar_private.map_tokens where id=(fx->>'id')::uuid and scene_id=(prev->>'scene')::uuid;
    perform avatar_private.zone_hp(cid,ft,0,fx);
   end loop;
  end if;
  for fx in select value from jsonb_array_elements(prev->'tokens')$new$);
if strpos(src,$old$ event:=case action$old$)=0 then raise exception 'Conflict battle_action';end if;src:=replace(src,$old$ event:=case action$old$,$new$ if action in ('battle_begin','battle_next','battle_end_turn') then
  select * into scene176 from avatar_private.map_scenes where campaign_id=cid and active for update;
  if found and scene176.zones176<>'[]' then
   hp176:=avatar_private.zone_run(cid,scene176.id,'end',old175.turn_id,false)||avatar_private.zone_run(cid,scene176.id,'start',b.turn_id,b.round>old175.round);
   prev:=prev||jsonb_build_object('zones',scene176.zones176,'zrev',(select zrev from avatar_private.map_scenes where id=scene176.id),'hits',hp176);
  end if;
 end if;
 event:=case action$new$);
execute src;end $patch$;
